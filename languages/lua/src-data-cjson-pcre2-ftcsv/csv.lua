-- Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
--
-- Third-party variant "data-cjson-pcre2-ftcsv": ftcsv 1.5.0 (pure Lua) instead of the
-- standard-library row's hand-written parser. ftcsv.parseLine streams the file in 1 MiB buffers
-- and yields one record at a time, keyed by the header names; quoted fields keep their commas,
-- doubled quotes and line breaks, and records end at CRLF.
--
-- Money is kept in integer cents (Lua 5.3+ integers are 64-bit). String `<` uses strcoll, which
-- is byte order in the "C" locale the standalone interpreter starts in.

local ftcsv = require("ftcsv")
local find = string.find

local function cents(price)
  local whole, frac = price:match("^(%d+)%.(%d%d)$")
  return tonumber(whole) * 100 + tonumber(frac)
end

local function money(c)
  return string.format("%d.%02d", c // 100, c % 100)
end

local rows, multiline = 0, 0
local by_cat, by_customer = {}, {}
for _, rec in ftcsv.parseLine(arg[1], ",", { bufferSize = 2 ^ 20 }) do
  rows = rows + 1
  if find(rec.comment, "[\r\n]") then multiline = multiline + 1 end
  local qty = math.tointeger(tonumber(rec.quantity))
  local revenue = qty * cents(rec.unit_price)
  local cat = rec.category
  local agg = by_cat[cat]
  if not agg then
    agg = { 0, 0, 0 }
    by_cat[cat] = agg
  end
  agg[1] = agg[1] + 1
  agg[2] = agg[2] + qty
  agg[3] = agg[3] + revenue
  local cust = rec.customer
  by_customer[cust] = (by_customer[cust] or 0) + revenue
end

local out = { "rows=" .. rows, "multiline=" .. multiline }
local cats = {}
for cat in pairs(by_cat) do cats[#cats + 1] = cat end
table.sort(cats)
for _, cat in ipairs(cats) do
  local a = by_cat[cat]
  out[#out + 1] = string.format("%s|%d|%d|%s", cat, a[1], a[2], money(a[3]))
end
local best, best_rev
for cust, rev in pairs(by_customer) do
  if not best or rev > best_rev or (rev == best_rev and cust < best) then best, best_rev = cust, rev end
end
out[#out + 1] = string.format("top_customer=%s|%s", best, money(best_rev))
io.write(table.concat(out, "\n"), "\n")
