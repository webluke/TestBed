-- Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
--
-- Approach: Lua's standard library has no JSON support, so this file contains a small RFC 8259
-- parser (recursive descent over the whole document held in one string) and serializer.
-- Tokens are located with anchored string.find patterns (`^` anchors at the init position),
-- which keeps the per-character work inside Lua's C pattern matcher. Strings are decoded to UTF-8:
-- `\uXXXX` escapes go through utf8.char, and a surrogate pair is combined into one code point.
-- JSON objects and arrays become Lua tables; `null` becomes the unique sentinel `null` so that a
-- key holding null is still present (a Lua nil would erase it).
--
-- Numbers: tonumber keeps integers as Lua integers and anything with `.`/exponent as a float.
-- Code points are counted with utf8.len. String `<` uses strcoll, which is byte (code point)
-- order in the "C" locale the standalone interpreter runs in. Needs Lua 5.3+.

local find, sub, byte = string.find, string.sub, string.byte
local utf8char = utf8.char

local null = setmetatable({}, { __tostring = function() return "null" end })

-- Parser -------------------------------------------------------------------------------------

local text, pos

local function fail(what)
  error(string.format("JSON error at byte %d: %s", pos, what), 0)
end

local function skip_ws()
  pos = select(2, find(text, "^[ \t\r\n]*", pos)) + 1
end

local ESC = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function parse_string()
  -- pos is at the opening quote
  local i = pos + 1
  local parts, n = nil, 0
  while true do
    local j = find(text, '["\\%z\1-\31]', i)
    if not j then fail("unterminated string") end
    local c = byte(text, j)
    if c == 34 then                               -- closing quote
      local s = sub(text, i, j - 1)
      pos = j + 1
      if not parts then return s end
      n = n + 1; parts[n] = s
      return table.concat(parts)
    elseif c ~= 92 then
      fail("control character in string")
    end
    parts = parts or {}
    n = n + 1; parts[n] = sub(text, i, j - 1)
    local e = sub(text, j + 1, j + 1)
    if e == "u" then
      local hex = text:match("^%x%x%x%x", j + 2)
      if not hex then fail("bad \\u escape") end
      local cp = tonumber(hex, 16)
      i = j + 6
      if cp >= 0xD800 and cp <= 0xDBFF then     -- high surrogate: combine with the low one
        local lo = text:match("^\\u([dD][c-fC-F]%x%x)", i)
        if lo then
          cp = 0x10000 + ((cp - 0xD800) << 10) + (tonumber(lo, 16) - 0xDC00)
          i = i + 6
        else
          cp = 0xFFFD                             -- lone surrogate: not representable in UTF-8
        end
      elseif cp >= 0xDC00 and cp <= 0xDFFF then
        cp = 0xFFFD
      end
      n = n + 1; parts[n] = utf8char(cp)
    else
      local r = ESC[e]
      if not r then fail("bad escape") end
      n = n + 1; parts[n] = r
      i = j + 2
    end
  end
end

local parse_value

-- number = -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][-+]?[0-9]+)?, checked piece by piece
local function parse_number()
  local start = pos
  if byte(text, pos) == 45 then pos = pos + 1 end
  local e
  if byte(text, pos) == 48 then e = pos else e = select(2, find(text, "^[1-9]%d*", pos)) end
  if not e then fail("bad number") end
  pos = e + 1
  if byte(text, pos) == 46 then
    e = select(2, find(text, "^%d+", pos + 1))
    if not e then fail("bad fraction") end
    pos = e + 1
  end
  local c = byte(text, pos)
  if c == 101 or c == 69 then
    e = select(2, find(text, "^[-+]?%d+", pos + 1))
    if not e then fail("bad exponent") end
    pos = e + 1
  end
  return tonumber(sub(text, start, pos - 1))
end

local function parse_array()
  pos = pos + 1
  local arr, n = {}, 0
  skip_ws()
  if byte(text, pos) == 93 then pos = pos + 1; return arr end
  while true do
    n = n + 1
    arr[n] = parse_value()
    skip_ws()
    local c = byte(text, pos)
    pos = pos + 1
    if c == 93 then return arr end
    if c ~= 44 then pos = pos - 1; fail("expected , or ]") end
  end
end

local function parse_object()
  pos = pos + 1
  local obj = {}
  skip_ws()
  if byte(text, pos) == 125 then pos = pos + 1; return obj end
  while true do
    skip_ws()
    if byte(text, pos) ~= 34 then fail("expected string key") end
    local key = parse_string()
    skip_ws()
    if byte(text, pos) ~= 58 then fail("expected :") end
    pos = pos + 1
    obj[key] = parse_value()
    skip_ws()
    local c = byte(text, pos)
    pos = pos + 1
    if c == 125 then return obj end
    if c ~= 44 then pos = pos - 1; fail("expected , or }") end
  end
end

function parse_value()
  skip_ws()
  local c = byte(text, pos)
  if c == 34 then return parse_string()
  elseif c == 123 then return parse_object()
  elseif c == 91 then return parse_array()
  elseif c == 116 and sub(text, pos, pos + 3) == "true" then pos = pos + 4; return true
  elseif c == 102 and sub(text, pos, pos + 4) == "false" then pos = pos + 5; return false
  elseif c == 110 and sub(text, pos, pos + 3) == "null" then pos = pos + 4; return null
  elseif c == 45 or (c and c >= 48 and c <= 57) then return parse_number()
  end
  fail("unexpected character")
end

local function decode(s)
  text, pos = s, 1
  if sub(s, 1, 3) == "\239\187\191" then pos = 4 end     -- tolerate a UTF-8 BOM
  local v = parse_value()
  skip_ws()
  if pos <= #s then fail("trailing data") end
  return v
end

-- Serializer (only what the output needs: arrays as sequences, objects with ordered keys) -----

local ENC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f",
              ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function encode_string(s)
  return '"' .. s:gsub('["\\%z\1-\31]', function(c)
    return ENC[c] or string.format("\\u%04x", byte(c))
  end) .. '"'
end

local function encode_number(x)
  if math.type(x) == "integer" then return string.format("%d", x) end
  for digits = 15, 17 do                          -- shortest form that reads back exactly
    local s = string.format("%." .. digits .. "g", x)
    if tonumber(s) == x then return s end
  end
end

-- Main ---------------------------------------------------------------------------------------

local f = assert(io.open(arg[1], "rb"))
local doc = decode(f:read("a"))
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
local items = {}
for i, r in ipairs(picked) do
  items[i] = string.format('{"id":%s,"name":%s,"city":%s,"score":%s}', encode_number(r.id),
    encode_string(r.name), encode_string(r.address.city), encode_number(r.score))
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
