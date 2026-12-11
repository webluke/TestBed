-- Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
--
-- Approach: Lua has no CSV reader, so this is a small hand-written RFC 4180 parser over the whole
-- file held in one string. Each field is found with string.find: an unquoted field runs to the
-- next `,`, CR or LF; a quoted field runs to the next `"` that is not doubled, and `""` inside it
-- is turned back into `"`. A record ends at CRLF (a lone LF or CR is accepted too).
--
-- Money is kept in integer cents (Lua 5.3+ integers are 64-bit). String `<` uses strcoll, which
-- is byte order in the "C" locale the standalone interpreter starts in.

local find, sub, gsub = string.find, string.sub, string.gsub

local text
do
  local f = assert(io.open(arg[1], "rb"))
  text = f:read("a")
  f:close()
end
local len = #text

-- Parses one record starting at pos. Returns the fields and the position after the record.
local function record(pos)
  local fields, n = {}, 0
  while true do
    local value
    if sub(text, pos, pos) == '"' then
      local i = pos + 1
      local doubled = false
      while true do
        local q = find(text, '"', i, true)
        if not q then error("unterminated quoted field") end
        if sub(text, q + 1, q + 1) == '"' then
          doubled = true
          i = q + 2
        else
          value = sub(text, pos + 1, q - 1)
          pos = q + 1
          break
        end
      end
      if doubled then value = gsub(value, '""', '"') end
    else
      local e = find(text, "[,\r\n]", pos) or len + 1
      value = sub(text, pos, e - 1)
      pos = e
    end
    n = n + 1
    fields[n] = value
    local c = sub(text, pos, pos)
    if c == "," then
      pos = pos + 1
    elseif c == "\r" then
      if sub(text, pos + 1, pos + 1) == "\n" then pos = pos + 2 else pos = pos + 1 end
      return fields, pos
    elseif c == "\n" then
      return fields, pos + 1
    elseif c == "" then
      return fields, pos
    else
      error("unexpected character after quoted field at byte " .. pos)
    end
  end
end

local function cents(price)
  local whole, frac = price:match("^(%d+)%.(%d%d)$")
  return tonumber(whole) * 100 + tonumber(frac)
end

local function money(c)
  return string.format("%d.%02d", c // 100, c % 100)
end

local header, pos = record(1)
local col = {}
for i, name in ipairs(header) do col[name] = i end
local ci, qi, pi, ui, mi = col.category, col.quantity, col.unit_price, col.customer, col.comment

local rows, multiline = 0, 0
local by_cat, by_customer = {}, {}
while pos <= len do
  local rec
  rec, pos = record(pos)
  rows = rows + 1
  if find(rec[mi], "[\r\n]") then multiline = multiline + 1 end
  local qty = math.tointeger(tonumber(rec[qi]))
  local revenue = qty * cents(rec[pi])
  local agg = by_cat[rec[ci]]
  if not agg then
    agg = { 0, 0, 0 }
    by_cat[rec[ci]] = agg
  end
  agg[1] = agg[1] + 1
  agg[2] = agg[2] + qty
  agg[3] = agg[3] + revenue
  local cust = rec[ui]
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
