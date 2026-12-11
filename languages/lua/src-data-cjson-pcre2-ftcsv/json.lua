-- Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
--
-- Third-party variant "data-cjson-pcre2-ftcsv": lua-cjson 2.1.0.10 (OpenResty's C module) instead
-- of the standard-library row's hand-written parser. cjson.decode turns the document into Lua
-- tables; strings come back as UTF-8 (\uXXXX escapes and surrogate pairs are decoded by the
-- module), null is the sentinel cjson.null. Code points are counted with utf8.len. Each output
-- object is written with cjson.encode (key order is free: the harness compares semantically) and
-- the array brackets are written here, so an empty result is still "[]". String `<` is byte
-- (code point) order in the "C" locale the interpreter runs in.

local cjson = require("cjson")
local null = cjson.null

local f = assert(io.open(arg[1], "rb"))
local doc = cjson.decode(f:read("a"))
f:close()
local records = doc.records

local active, score_sum, note_cp = 0, 0, 0
local tags, ntags = {}, 0
local cities = {}
local picked = {}
for _, r in ipairs(records) do
  if r.active == true then active = active + 1 end
  score_sum = score_sum + r.score
  for _, t in ipairs(r.tags) do
    if not tags[t] then tags[t] = true; ntags = ntags + 1 end
  end
  if r.notes ~= null then note_cp = note_cp + utf8.len(r.notes) end
  local city = r.address.city
  cities[city] = (cities[city] or 0) + 1
  if r.active == true and r.score >= 90 then picked[#picked + 1] = r end
end

local top = {}
for city, n in pairs(cities) do top[#top + 1] = { city, n } end
table.sort(top, function(a, b)
  if a[2] ~= b[2] then return a[2] > b[2] end
  return a[1] < b[1]
end)

table.sort(picked, function(a, b)
  if a.score ~= b.score then return a.score > b.score end
  return a.id < b.id
end)
cjson.encode_number_precision(16)                 -- the module's maximum (default 14)
local items = {}
for i, r in ipairs(picked) do
  items[i] = cjson.encode({ id = r.id, name = r.name, city = r.address.city, score = r.score })
end
local out = assert(io.open(arg[2], "wb"))
out:write("[", table.concat(items, ","), "]")
out:close()

local lines = {
  "records=" .. #records,
  "active=" .. active,
  string.format("score_sum=%.2f", score_sum),
  "unique_tags=" .. ntags,
  "note_codepoints=" .. note_cp,
}
for i = 1, math.min(5, #top) do lines[#lines + 1] = string.format("city=%s %d", top[i][1], top[i][2]) end
io.write(table.concat(lines, "\n"), "\n")
