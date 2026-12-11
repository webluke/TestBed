-- Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
--
-- Approach: matrices are tables of row tables (1-based). The loop order is i-k-j: the
-- innermost loop walks a row of B and a row of C, which is both cache-friendly and lets
-- the row tables be cached in locals (fewer table lookups per multiply-add).
-- The LCG uses Lua integers (state * 48271 < 2^47 fits easily in 64 bits); `/` always
-- yields a float, which is what the matrix stores.

local n = math.tointeger(tonumber(arg[1]))
local MOD = 2147483647
local state = 42

local function lcg_matrix()
  local m = {}
  for i = 1, n do
    local row = {}
    for j = 1, n do
      state = state * 48271 % MOD
      row[j] = state / MOD
    end
    m[i] = row
  end
  return m
end

local a = lcg_matrix()
local b = lcg_matrix()

local trace, total = 0.0, 0.0
for i = 1, n do
  local arow = a[i]
  local crow = {}
  for j = 1, n do crow[j] = 0.0 end
  for k = 1, n do
    local aik, brow = arow[k], b[k]
    for j = 1, n do
      crow[j] = crow[j] + aik * brow[j]
    end
  end
  trace = trace + crow[i]
  for j = 1, n do total = total + crow[j] end
end

io.write(string.format("trace=%.6f\nsum=%.6f\n", trace, total))
