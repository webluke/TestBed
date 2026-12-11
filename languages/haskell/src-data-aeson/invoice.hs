{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE ScopedTypeVariables #-}
-- Task: invoice - an invoice run with exact integer money.
--
-- Third-party variant data-aeson: the five input files are read with cassava 0.5.4.1 (Hackage;
-- last release 2025-09, over a year ago) instead of splitting lines on ','. The small files are
-- decoded whole with Data.Csv.decode HasHeader into tuples; the order lines stream through
-- Data.Csv.Streaming. cassava converts the integer columns (rate_bp, min_qty, discount_bp, qty);
-- unit prices stay bytes and become ten-thousandths by hand, never through a float or a
-- decimal type. Everything after parsing (the maps, the pricing fold, the invoices rendered with
-- a ByteString Builder) is the standard-library version unchanged.
--
-- Money: unit prices and line amounts before rounding are Ints in ten-thousandths, everything
-- after in cents; `div` is floor division, so the spec's half-up steps are written as given:
-- (x + d/2) `div` d. Int is 64-bit.
--
-- Uses cassava plus `base`, `bytestring`, `containers` and `vector`.
module Main (main) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import Data.Csv (FromRecord, HasHeader (..))
import qualified Data.Csv as Csv
import qualified Data.Csv.Streaming as CS
import Data.List (foldl', sortBy)
import qualified Data.Map.Strict as M
import Data.Ord (Down (..), comparing)
import qualified Data.Vector as V
import System.Environment (getArgs)
import System.IO (IOMode (WriteMode), hSetBinaryMode, stdout, withFile)

-- | Every data row of a small file (the header line is skipped).
rows :: FromRecord a => FilePath -> IO [a]
rows path = either (error . ((path ++ ": ") ++)) V.toList . Csv.decode HasHeader <$> BL.readFile path

readInt :: BS.ByteString -> Int
readInt b = case BC.readInt b of
  Just (n, rest) | BS.null rest -> n
  _ -> error ("bad integer: " ++ BC.unpack b)

-- | "1907.4015" -> 19074015: digits before the point * 10000 + the four digits after it.
price4 :: BS.ByteString -> Int
price4 t = case BC.split '.' t of
  [whole, frac] -> readInt whole * 10000 + readInt frac
  _ -> error ("bad price: " ++ BC.unpack t)

-- | Cents as <c div 100>.<c mod 100, 2 digits>.
cents :: Int -> B.Builder
cents c = B.intDec q <> B.char7 '.' <> (if r < 10 then B.char7 '0' else mempty) <> B.intDec r
  where
    (q, r) = c `divMod` 100

-- | price4 as <p div 10000>.<p mod 10000, 4 digits>.
money4 :: Int -> B.Builder
money4 p = B.intDec q <> B.char7 '.' <> B.string7 (replicate (4 - length (show r)) '0') <> B.intDec r
  where
    (q, r) = p `divMod` 10000

-- | One accepted order line.
data Line = Line !BS.ByteString !BS.ByteString !Int !Int !Int !Int !Bool -- order id, sku, qty, price4, bp, amount, standard class?

data Acc = Acc !Int !(M.Map BS.ByteString [Line]) -- rejected count, lines per customer (newest first)

data Invoice = Invoice !Int !Int !Int !Int -- subtotal, tax, total, line count

main :: IO ()
main = do
  [customersPath, productsPath, ordersPath, taxPath, discountsPath, outPath] <- getArgs
  customers <- M.fromList . map (\(cid, name, region) -> (cid :: BS.ByteString, (name :: BS.ByteString, region :: BS.ByteString))) <$> rows customersPath
  products <- M.fromList . map (\(sku, _ :: BS.ByteString, price, cls) -> (sku :: BS.ByteString, (price4 price, cls == BC.pack "S"))) <$> rows productsPath
  rates <- M.fromList . map (\(region, cls, bp) -> ((region :: BS.ByteString, cls :: BS.ByteString), bp :: Int)) <$> rows taxPath
  tiers <- sortBy (comparing (Down . fst)) . map (\(q, bp) -> (q :: Int, bp :: Int)) <$> rows discountsPath
  orders <- CS.decode HasHeader <$> BL.readFile ordersPath

  let discountBp qty = case [bp | (minQty, bp) <- tiers, qty >= minQty] of
        (bp : _) -> bp -- largest threshold first
        [] -> 0
      price (Acc rej acc) (orderId, _ :: BS.ByteString, cid, sku, qty :: Int) =
        case M.lookup sku products of
              Just (p4, standard)
                | M.member cid customers && qty >= 1 && qty <= 999 ->
                    let bp = discountBp qty
                        gross4 = qty * p4
                        discount4 = (gross4 * bp + 5000) `div` 10000 -- half-up to 1/10000
                        amount = (gross4 - discount4 + 50) `div` 100 -- half-up to cents
                        line = Line orderId sku qty p4 bp amount standard
                     in Acc rej (M.insertWith (\_ old -> line : old) cid [line] acc)
              _ -> Acc (rej + 1) acc
      fold !a (CS.Cons (Right r) more) = fold (price a r) more
      fold _ (CS.Cons (Left err) _) = error ("bad order row: " ++ err)
      fold _ (CS.Nil (Just err) _) = error ("bad orders file: " ++ err)
      fold a (CS.Nil Nothing _) = a
      Acc rejected perCustomer = fold (Acc 0 M.empty) orders

      -- one invoice: its text and totals
      invoice :: Int -> BS.ByteString -> [Line] -> (B.Builder, Invoice)
      invoice no cid newestFirst =
        let (name, region) = customers M.! cid
            ls = reverse newestFirst
            taxableS = sum [a | Line _ _ _ _ _ a True <- ls]
            taxableR = sum [a | Line _ _ _ _ _ a False <- ls]
            subtotal = taxableS + taxableR
            rateS = rates M.! (region, BC.pack "S")
            rateR = rates M.! (region, BC.pack "R")
            taxS = (taxableS * rateS + 5000) `div` 10000 -- half-up to cents, per class
            taxR = (taxableR * rateR + 5000) `div` 10000
            total = subtotal + taxS + taxR
            bar = B.char7 '|'
            nl = B.char7 '\n'
            text =
              B.string7 "INVOICE|" <> B.intDec no <> bar <> B.byteString cid <> bar <> B.byteString name <> bar <> B.byteString region <> nl
                <> mconcat
                  [ B.string7 "LINE|" <> B.byteString oid <> bar <> B.byteString sku <> bar <> B.intDec qty <> bar
                      <> money4 p4 <> bar <> B.intDec bp <> bar <> cents amount <> nl
                  | Line oid sku qty p4 bp amount _ <- ls
                  ]
                <> B.string7 "SUBTOTAL|" <> cents subtotal <> nl
                <> B.string7 "TAX|S|" <> B.intDec rateS <> bar <> cents taxableS <> bar <> cents taxS <> nl
                <> B.string7 "TAX|R|" <> B.intDec rateR <> bar <> cents taxableR <> bar <> cents taxR <> nl
                <> B.string7 "TOTAL|" <> cents total <> nl
                <> B.string7 "END\n"
         in (text, Invoice subtotal (taxS + taxR) total (length ls))

      invoices = zipWith (\no (cid, ls) -> (cid, invoice no cid ls)) [1 ..] (M.toAscList perCustomer)
      nInvoices = length invoices
      nLines = sum [n | (_, (_, Invoice _ _ _ n)) <- invoices]
      gSub = sum [s | (_, (_, Invoice s _ _ _)) <- invoices]
      gTax = sum [t | (_, (_, Invoice _ t _ _)) <- invoices]
      -- largest total; ids ascend, so keeping the first on ties gives the lowest id
      (largestId, largestTotal) =
        foldl' (\best@(_, bt) (cid, (_, Invoice _ _ t _)) -> if t > bt then (cid, t) else best) (BS.empty, -1) invoices

  withFile outPath WriteMode $ \h -> do
    hSetBinaryMode h True
    B.hPutBuilder h (mconcat [text | (_, (text, _)) <- invoices])
    B.hPutBuilder h $
      B.string7 "GRAND|" <> B.intDec nInvoices <> B.char7 '|' <> B.intDec nLines <> B.char7 '|'
        <> cents gSub <> B.char7 '|' <> cents gTax <> B.char7 '|' <> cents (gSub + gTax) <> B.char7 '\n'

  hSetBinaryMode stdout True
  B.hPutBuilder stdout $
    B.string7 "customers=" <> B.intDec (M.size customers) <> B.char7 '\n'
      <> B.string7 "invoices=" <> B.intDec nInvoices <> B.char7 '\n'
      <> B.string7 "lines=" <> B.intDec nLines <> B.char7 '\n'
      <> B.string7 "rejected=" <> B.intDec rejected <> B.char7 '\n'
      <> B.string7 "subtotal=" <> cents gSub <> B.char7 '\n'
      <> B.string7 "tax=" <> cents gTax <> B.char7 '\n'
      <> B.string7 "total=" <> cents (gSub + gTax) <> B.char7 '\n'
      <> B.string7 "largest=" <> B.byteString largestId <> B.char7 '|' <> cents largestTotal <> B.char7 '\n'
