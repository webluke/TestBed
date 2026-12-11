-- Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
--
-- Approach: Lua's standard library has no compression at all, so this file contains a complete
-- hand-written inflate (RFC 1951: stored, fixed-Huffman and dynamic-Huffman blocks) plus the gzip
-- header/trailer handling of RFC 1952. The whole .gz file is read into one string; bits are taken
-- LSB-first from an integer bit buffer refilled with string.byte.
--
-- Huffman decoding uses one flat lookup table per code, indexed by the next `maxbits` input bits
-- (bit-reversed codes, as deflate stores them): each entry holds symbol * 16 + code length, so a
-- symbol costs one table read instead of a bit-by-bit tree walk.
--
-- Output goes into a table of byte values (Lua has no mutable byte array). When it grows past
-- FLUSH bytes, the finished part is run through the CRC-32 and the newline count and dropped,
-- keeping the last 32 KiB as the back-reference window. Needs Lua 5.3+ (integer bit operators).

local byte = string.byte

local data
do
  local f = assert(io.open(arg[1], "rb"))
  data = f:read("a")
  f:close()
end

local function fail(msg)
  io.stderr:write("gunzip: ", msg, "\n")
  os.exit(1)
end

-- gzip header (RFC 1952, section 2.3)
local FHCRC, FEXTRA, FNAME, FCOMMENT = 2, 4, 8, 16
if byte(data, 1) ~= 0x1f or byte(data, 2) ~= 0x8b or byte(data, 3) ~= 8 then
  fail("not a gzip/deflate file")
end
local flags = byte(data, 4)
local ip = 11                                     -- 1-based position of the next input byte
if flags & FEXTRA ~= 0 then
  local lo, hi = byte(data, ip, ip + 1)
  ip = ip + 2 + lo + hi * 256
end
local name = ""
if flags & FNAME ~= 0 then
  local z = assert(data:find("\0", ip, true), "unterminated FNAME")
  name = data:sub(ip, z - 1)
  ip = z + 1
end
if flags & FCOMMENT ~= 0 then
  ip = assert(data:find("\0", ip, true), "unterminated FCOMMENT") + 1
end
if flags & FHCRC ~= 0 then ip = ip + 2 end

-- CRC-32 table (same algorithm as the fileio task)
local crctab = {}
for n = 0, 255 do
  local c = n
  for _ = 1, 8 do
    if c & 1 == 1 then c = 0xEDB88320 ~ (c >> 1) else c = c >> 1 end
  end
  crctab[n] = c
end

-- Output buffer, window handling, CRC and newline counting.
local FLUSH = 1 << 20
local out, op = {}, 0                             -- out[1..op] = bytes not yet counted + window
local total, lines, crc = 0, 0, 0xFFFFFFFF

-- Counts out[1..upto] and drops it, keeping the 32 KiB after it as the window.
local function flush(upto)
  local c, nl = crc, lines
  for i = 1, upto do
    local b = out[i]
    c = crctab[(c ~ b) & 0xFF] ~ (c >> 8)
    if b == 10 then nl = nl + 1 end
  end
  crc, lines, total = c, nl, total + upto
  local keep = op - upto
  table.move(out, upto + 1, op, 1)
  for i = keep + 1, op do out[i] = nil end
  op = keep
end

-- Bit reader. Past the end of the data, zero bytes are supplied (the trailer check catches it).
local bitbuf, bitcnt = 0, 0

local function need(n)
  while bitcnt < n do
    bitbuf = bitbuf | ((byte(data, ip) or 0) << bitcnt)
    ip = ip + 1
    bitcnt = bitcnt + 8
  end
end

local function bits(n)
  need(n)
  local v = bitbuf & ((1 << n) - 1)
  bitbuf = bitbuf >> n
  bitcnt = bitcnt - n
  return v
end

-- Builds a decoding table from code lengths lens[0..n-1] (canonical Huffman, RFC 1951 3.2.2).
-- Returns the table (indexed by the next maxbits input bits) and maxbits.
local function build(lens, n)
  local maxbits = 0
  local count = {}
  for l = 0, 15 do count[l] = 0 end
  for s = 0, n - 1 do
    local l = lens[s]
    count[l] = count[l] + 1
    if l > maxbits then maxbits = l end
  end
  local nextcode, code = {}, 0
  count[0] = 0
  for l = 1, 15 do
    code = (code + count[l - 1]) << 1
    nextcode[l] = code
  end
  local tab = {}
  for s = 0, n - 1 do
    local l = lens[s]
    if l > 0 then
      local c = nextcode[l]
      nextcode[l] = c + 1
      local rev = 0                               -- deflate sends codes MSB first
      for _ = 1, l do rev = (rev << 1) | (c & 1); c = c >> 1 end
      local entry = s * 16 + l
      for i = rev, (1 << maxbits) - 1, 1 << l do tab[i] = entry end
    end
  end
  return tab, maxbits
end

local function decode(tab, maxbits)
  need(maxbits)
  local e = tab[bitbuf & ((1 << maxbits) - 1)]
  if not e then fail("invalid Huffman code") end
  local l = e & 15
  bitbuf = bitbuf >> l
  bitcnt = bitcnt - l
  return e >> 4
end

-- Length and distance bases/extra bits for symbols 257..285 and 0..29.
local LBASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
local LEXTRA = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DBASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
                1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
local DEXTRA = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8,
                 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }

-- Decodes one Huffman-compressed block's symbols until end-of-block (256).
local function inflate_codes(ltab, lbits, dtab, dbits)
  while true do
    local sym = decode(ltab, lbits)
    if sym < 256 then
      op = op + 1
      out[op] = sym
    elseif sym == 256 then
      return
    else
      sym = sym - 256
      local len = LBASE[sym] + bits(LEXTRA[sym])
      local d = decode(dtab, dbits) + 1
      local dist = DBASE[d] + bits(DEXTRA[d])
      if dist > op then fail("distance too far back") end
      local from = op - dist
      for i = 1, len do out[op + i] = out[from + i] end  -- may overlap: copy byte by byte
      op = op + len
    end
    if op > FLUSH + 32768 then flush(op - 32768) end
  end
end

-- Fixed Huffman tables (RFC 1951 3.2.6)
local fixed_l, fixed_lbits, fixed_d, fixed_dbits
do
  local lens = {}
  for s = 0, 143 do lens[s] = 8 end
  for s = 144, 255 do lens[s] = 9 end
  for s = 256, 279 do lens[s] = 7 end
  for s = 280, 287 do lens[s] = 8 end
  fixed_l, fixed_lbits = build(lens, 288)
  local dl = {}
  for s = 0, 29 do dl[s] = 5 end
  fixed_d, fixed_dbits = build(dl, 30)
end

local ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

local function dynamic_tables()
  local hlit, hdist, hclen = bits(5) + 257, bits(5) + 1, bits(4) + 4
  local cl = {}
  for s = 0, 18 do cl[s] = 0 end
  for i = 1, hclen do cl[ORDER[i]] = bits(3) end
  local ctab, cbits = build(cl, 19)
  local lens, n = {}, 0
  while n < hlit + hdist do
    local sym = decode(ctab, cbits)
    if sym < 16 then
      lens[n] = sym; n = n + 1
    else
      local val, rep = 0, 0
      if sym == 16 then
        if n == 0 then fail("repeat with no previous length") end
        val, rep = lens[n - 1], 3 + bits(2)
      elseif sym == 17 then
        rep = 3 + bits(3)
      else
        rep = 11 + bits(7)
      end
      for _ = 1, rep do lens[n] = val; n = n + 1 end
    end
  end
  local ll, dl = {}, {}
  for s = 0, hlit - 1 do ll[s] = lens[s] end
  for s = 0, hdist - 1 do dl[s] = lens[hlit + s] end
  local ltab, lbits = build(ll, hlit)
  local dtab, dbits = build(dl, hdist)
  return ltab, lbits, dtab, dbits
end

-- Block loop
repeat
  local final = bits(1)
  local btype = bits(2)
  if btype == 0 then
    -- Stored block: drop to the byte boundary; whole bytes still in the bit buffer go back.
    bitbuf = bitbuf >> (bitcnt & 7)
    bitcnt = bitcnt - (bitcnt & 7)
    ip = ip - bitcnt // 8
    bitbuf, bitcnt = 0, 0
    local l0, l1, n0, n1 = byte(data, ip, ip + 3)
    local len = l0 + l1 * 256
    if len ~ (n0 + n1 * 256) ~= 0xFFFF then fail("stored block length check failed") end
    ip = ip + 4
    if ip + len - 1 > #data then fail("stored block past end of data") end
    for i = ip, ip + len - 1, 4096 do
      local chunk = { byte(data, i, math.min(i + 4095, ip + len - 1)) }
      table.move(chunk, 1, #chunk, op + 1, out)
      op = op + #chunk
      if op > FLUSH + 32768 then flush(op - 32768) end
    end
    ip = ip + len
  elseif btype == 1 then
    inflate_codes(fixed_l, fixed_lbits, fixed_d, fixed_dbits)
  elseif btype == 2 then
    inflate_codes(dynamic_tables())
  else
    fail("invalid block type")
  end
until final == 1
flush(op)
crc = crc ~ 0xFFFFFFFF

-- Trailer: CRC-32 and ISIZE, little-endian, starting at the next byte boundary.
ip = ip - bitcnt // 8
local want_crc, want_size = string.unpack("<I4I4", data, ip)
if want_crc ~= crc or want_size ~= total & 0xFFFFFFFF then fail("gzip trailer mismatch") end

io.write(string.format("name=%s\nbytes=%d\nlines=%d\ncrc32=%08x\n", name, total, lines, want_crc))
