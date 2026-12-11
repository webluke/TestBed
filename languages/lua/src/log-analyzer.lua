-- Task: log-analyzer - web access log analysis (combined log format + response time).
--
-- Lua has no regular expressions, so this is the spec's "hand-written parser" path, written as
-- one anchored Lua pattern per line (string.match), piece for piece the spec's expression:
-- \d{1,3} -> %d%d?%d?, [A-Z][a-z]{2} -> %u%l%l (the "C" locale), \S -> %S, [^"]* -> [^"]*. The
-- one construct Lua patterns lack, the alternation (\d+|-) of the bytes field, is matched as
-- [%d%-]+ and then checked to be all digits or a single '-'. A line that doesn't match, or whose
-- month is not a month name, is malformed.
--
-- The file is streamed with f:lines() in binary mode. Per-URL response times are kept in arrays
-- (needed for the exact nearest-rank p95); everything else is counters in tables. String `<` is
-- byte order in the "C" locale; all arithmetic is on 64-bit integers with floor division `//`.

local match, find, sub, format = string.match, string.find, string.sub, string.format

local LINE = '^(%d%d?%d?%.%d%d?%d?%.%d%d?%d?%.%d%d?%d?) %- %S+ %[(%d%d)/(%u%l%l)/(%d%d%d%d):(%d%d):%d%d:%d%d [%+%-]%d%d%d%d%] "%u+ (%S+) HTTP/%d%.%d" ([1-5])%d%d ([%d%-]+) "[^"]*" "[^"]*" (%d+)$'
local MONTHS = { Jan = "01", Feb = "02", Mar = "03", Apr = "04", May = "05", Jun = "06",
                 Jul = "07", Aug = "08", Sep = "09", Oct = "10", Nov = "11", Dec = "12" }
local MIN_P95_REQUESTS = 20

local lines, malformed, total_bytes, n_ips = 0, 0, 0, 0
local ips, hours, times, urls = {}, {}, {}, {}
local status = { 0, 0, 0, 0, 0 }

local f = assert(io.open(assert(arg[1], "usage: log-analyzer.lua access.log"), "rb"))
for line in f:lines() do
  lines = lines + 1
  local ip, dd, mon, yyyy, hh, target, class, size, us = match(line, LINE)
  local mm = mon and MONTHS[mon]
  if not mm or (size ~= "-" and find(size, "^%d+$") == nil) then
    malformed = malformed + 1
  else
    if not ips[ip] then
      ips[ip] = true
      n_ips = n_ips + 1
    end
    local c = tonumber(class)
    status[c] = status[c] + 1
    if size ~= "-" then total_bytes = total_bytes + tonumber(size) end
    local key = yyyy .. "-" .. mm .. "-" .. dd .. "T" .. hh
    hours[key] = (hours[key] or 0) + 1
    local q = find(target, "?", 1, true)
    local url = q and sub(target, 1, q - 1) or target
    local bucket = times[url]
    if not bucket then
      bucket = {}
      times[url] = bucket
      urls[#urls + 1] = url
    end
    bucket[#bucket + 1] = tonumber(us)
  end
end
f:close()

-- count/total as a percentage with two decimals, rounded half-up, in integer arithmetic.
local function pct(count, total)
  local h = total > 0 and (count * 20000 + total) // (2 * total) or 0
  return format("%d.%02d", h // 100, h % 100)
end

local requests = lines - malformed
local out = { "lines=" .. lines, "requests=" .. requests, "malformed=" .. malformed,
              "unique_ips=" .. n_ips, "bytes=" .. total_bytes }
for c = 1, 5 do
  out[#out + 1] = format("status %dxx %d %s", c, status[c], pct(status[c], requests))
end
local keys = {}
for key in pairs(hours) do keys[#keys + 1] = key end
table.sort(keys)
for _, key in ipairs(keys) do
  out[#out + 1] = "hour " .. key .. " " .. hours[key]
end

table.sort(urls, function(a, b)
  local na, nb = #times[a], #times[b]
  if na ~= nb then return na > nb end
  return a < b
end)
for rank = 1, math.min(10, #urls) do
  out[#out + 1] = format("top_count %d %d %s", rank, #times[urls[rank]], urls[rank])
end

local p95 = {}
for _, url in ipairs(urls) do
  local ts = times[url]
  local n = #ts
  if n >= MIN_P95_REQUESTS then
    table.sort(ts)
    p95[#p95 + 1] = { ts[(95 * n + 99) // 100], n, url }    -- nearest rank: ceil(0.95 n), 1-based
  end
end
table.sort(p95, function(a, b)
  if a[1] ~= b[1] then return a[1] > b[1] end
  return a[3] < b[3]
end)
for rank = 1, math.min(10, #p95) do
  local p = p95[rank]
  out[#out + 1] = format("top_p95 %d %d %d %s", rank, p[1], p[2], p[3])
end
io.write(table.concat(out, "\n"), "\n")
