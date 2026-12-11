-- Task: invoice - an invoice run with exact money arithmetic.
--
-- Reads customers, products, tax rates, discount tiers and order lines (simple CSV files without
-- quoting, so splitting each line on ',' with string.find is correct), prices every accepted
-- order line, groups the lines into one invoice per customer and writes the invoices file.
-- Money is integers only, using Lua 5.3+'s 64-bit integer subtype and floor division `//`:
-- unit prices in ten-thousandths (parsed from the digit strings, never through a float),
-- everything after the line discount in cents. Files are opened in binary mode, so names pass
-- through as UTF-8 bytes and Windows text mode can't touch them. String `<` (table.sort) is byte
-- order in the "C" locale the standalone interpreter runs in.

local find, sub, format = string.find, string.sub, string.format

local customers_path, products_path, orders_path, tax_path, discounts_path, out_path =
  arg[1], arg[2], arg[3], arg[4], arg[5], arg[6]
assert(out_path, "usage: invoice.lua customers products orders tax discounts output")

-- Splits a line on ','.
local function split(line)
  local fields, n, pos = {}, 0, 1
  while true do
    local comma = find(line, ",", pos, true)
    n = n + 1
    if not comma then
      fields[n] = sub(line, pos)
      return fields
    end
    fields[n] = sub(line, pos, comma - 1)
    pos = comma + 1
  end
end

-- Calls fn with the fields of every data row (the header line is skipped).
local function each_row(path, fn)
  local f = assert(io.open(path, "rb"))
  local first = true
  for line in f:lines() do
    if first then first = false else fn(split(line)) end
  end
  f:close()
end

local function price4(text)
  local whole, frac = text:match("^(%d+)%.(%d%d%d%d)$")
  return tonumber(whole) * 10000 + tonumber(frac)
end

local function cents(c)
  return format("%d.%02d", c // 100, c % 100)
end

local customers, n_customers = {}, 0          -- id -> {name, region}
each_row(customers_path, function(r) customers[r[1]] = { r[2], r[3] }; n_customers = n_customers + 1 end)
local products = {}                           -- sku -> {price4, class}
each_row(products_path, function(r) products[r[1]] = { price4(r[3]), r[4] } end)
local rates = {}                              -- "region|class" -> basis points
each_row(tax_path, function(r) rates[r[1] .. "|" .. r[2]] = tonumber(r[3]) end)
local tiers = {}                              -- {min_qty, bp}, largest threshold first
each_row(discounts_path, function(r) tiers[#tiers + 1] = { tonumber(r[1]), tonumber(r[2]) } end)
table.sort(tiers, function(a, b) return a[1] > b[1] end)

local function discount_bp(qty)
  for i = 1, #tiers do
    if qty >= tiers[i][1] then return tiers[i][2] end
  end
  return 0
end

-- customer id -> list of {order_id, sku, qty, price4, bp, amount_cents, tax class}
local lines, ids = {}, {}
local rejected = 0
each_row(orders_path, function(r)
  local cid, sku, qty = r[3], r[4], tonumber(r[5])
  local product = products[sku]
  if not customers[cid] or not product or qty < 1 or qty > 999 then
    rejected = rejected + 1
    return
  end
  local p4, cls = product[1], product[2]
  local bp = discount_bp(qty)
  local gross4 = qty * p4
  local net4 = gross4 - (gross4 * bp + 5000) // 10000     -- discount rounded half-up to 1/10000
  local amount = (net4 + 50) // 100                       -- line amount rounded half-up to cents
  local list = lines[cid]
  if not list then
    list = {}
    lines[cid] = list
    ids[#ids + 1] = cid
  end
  list[#list + 1] = { r[1], sku, qty, p4, bp, amount, cls }
end)
table.sort(ids)                                           -- byte order (fixed-width ids)

local out = assert(io.open(out_path, "wb"))
local n_invoices, n_lines, g_sub, g_tax = 0, 0, 0, 0
local largest_id, largest_total = "", -1
for _, cid in ipairs(ids) do
  local c = customers[cid]
  local name, region = c[1], c[2]
  n_invoices = n_invoices + 1
  local text = { format("INVOICE|%d|%s|%s|%s", n_invoices, cid, name, region) }
  local taxable = { S = 0, R = 0 }
  local list = lines[cid]
  for i = 1, #list do
    local l = list[i]
    text[#text + 1] = format("LINE|%s|%s|%d|%d.%04d|%d|%s", l[1], l[2], l[3], l[4] // 10000, l[4] % 10000, l[5], cents(l[6]))
    taxable[l[7]] = taxable[l[7]] + l[6]
  end
  n_lines = n_lines + #list
  local subtotal = taxable.S + taxable.R
  text[#text + 1] = "SUBTOTAL|" .. cents(subtotal)
  local tax = 0
  for _, cls in ipairs({ "S", "R" }) do
    local rate = rates[region .. "|" .. cls]
    local t = (taxable[cls] * rate + 5000) // 10000       -- tax per class rounded half-up to cents
    tax = tax + t
    text[#text + 1] = format("TAX|%s|%d|%s|%s", cls, rate, cents(taxable[cls]), cents(t))
  end
  local total = subtotal + tax
  text[#text + 1] = "TOTAL|" .. cents(total)
  text[#text + 1] = "END\n"
  out:write(table.concat(text, "\n"))                     -- one write per invoice
  g_sub = g_sub + subtotal
  g_tax = g_tax + tax
  if total > largest_total then                           -- lowest id wins ties
    largest_id, largest_total = cid, total
  end
end
out:write(format("GRAND|%d|%d|%s|%s|%s\n", n_invoices, n_lines, cents(g_sub), cents(g_tax), cents(g_sub + g_tax)))
out:close()

io.write(table.concat({
  "customers=" .. n_customers,
  "invoices=" .. n_invoices,
  "lines=" .. n_lines,
  "rejected=" .. rejected,
  "subtotal=" .. cents(g_sub),
  "tax=" .. cents(g_tax),
  "total=" .. cents(g_sub + g_tax),
  "largest=" .. largest_id .. "|" .. cents(largest_total),
}, "\n"), "\n")
