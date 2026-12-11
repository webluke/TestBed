-- Task: sort - generate N LCG integers, sort them with table.sort, print statistics.
--
-- Approach: Lua's one growable container is the table; values are appended at #t + 1
-- (tracked in a counter instead of recomputing the length). table.sort is the standard
-- library sort (a quicksort in C); with no comparator it uses the built-in `<`.
-- All arithmetic is on Lua's 64-bit integers, so the checksum is exact.

local n = math.tointeger(tonumber(arg[1]))
local MOD = 2147483647

local values = {}
local state = 12345
for i = 1, n do
  state = state * 48271 % MOD
  values[i] = state
end
table.sort(values)

local checksum = 0
for i = 1, n do
  checksum = checksum + (values[i] % 1000) * ((i - 1) % 1000)   -- i - 1 = zero-based index
end

io.write(string.format("min=%d\nmax=%d\nmedian=%d\nchecksum=%d\n",
  values[1], values[n], values[n // 2 + 1], checksum))
