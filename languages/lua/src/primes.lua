-- Task: primes - Sieve of Eratosthenes up to N.
--
-- Approach: a Lua table used as an array of N booleans, sieve[k] = "k is prime" (Lua
-- arrays are 1-based, so the number 0 needs no slot). The table is created with
-- table.create (Lua 5.5) when available so the array part is allocated once; otherwise it
-- grows while being filled. Lua 5.3+ has a 64-bit integer subtype, so the sum of the
-- primes (~1.2e13 for the default size) is exact and is printed with %d.

local n = math.tointeger(tonumber(arg[1]))

local sieve = table.create and table.create(n) or {}
for k = 1, n do sieve[k] = true end
if n >= 1 then sieve[1] = false end

local i = 2
while i * i <= n do
  if sieve[i] then
    for m = i * i, n, i do sieve[m] = false end
  end
  i = i + 1
end

local count, sum, last = 0, 0, 0
for k = 2, n do
  if sieve[k] then
    count = count + 1
    sum = sum + k
    last = k
  end
end

io.write(string.format("count=%d\nsum=%d\nlast=%d\n", count, sum, last))
