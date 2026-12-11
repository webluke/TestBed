-- Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
--
-- Approach: read the file in one go, lower-case it with string.lower, and iterate the words
-- with string.gmatch over the pattern "[a-z]+" (an explicit class rather than %a, whose
-- meaning depends on the C locale). Words are counted in a table used as a hash map. The
-- distinct words are then copied into an array and sorted with table.sort using a
-- comparator: count descending, then word ascending. Lua compares strings with strcoll(),
-- which is plain byte order in the "C" locale that the standalone interpreter runs in.

local f = assert(io.open(arg[1], "rb"))
local text = f:read("a"):lower()
f:close()

local counts = {}
local total = 0
for word in text:gmatch("[a-z]+") do
  counts[word] = (counts[word] or 0) + 1
  total = total + 1
end

local words = {}
for word in pairs(counts) do words[#words + 1] = word end
table.sort(words, function(x, y)
  local cx, cy = counts[x], counts[y]
  if cx ~= cy then return cx > cy end
  return x < y
end)

local out = { string.format("total=%d", total), string.format("unique=%d", #words) }
for i = 1, math.min(10, #words) do
  out[#out + 1] = words[i] .. " " .. counts[words[i]]
end
io.write(table.concat(out, "\n"), "\n")
