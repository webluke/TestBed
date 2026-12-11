-- Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
--
-- Approach: io.open(..., "rb") and f:read(65536) return each chunk as a Lua string, which is
-- written unchanged to the output. The CRC uses Lua 5.3+'s native bitwise operators on
-- 64-bit integers (`>>` is a logical shift, so a 32-bit CRC stays non-negative).
-- Speed note: fetching bytes 4 KiB at a time with string.byte (see update) is about twice as
-- fast as calling string.byte once per byte.
-- The table is indexed 1..256 (Lua arrays are 1-based), hence the "+ 1".

local CHUNK = 65536

local tbl = {}
for n = 0, 255 do
  local c = n
  for _ = 1, 8 do
    if c & 1 == 1 then c = 0xEDB88320 ~ (c >> 1) else c = c >> 1 end
  end
  tbl[n + 1] = c
end

-- Updates crc with every byte of s. string.byte(s, i, j) returns the bytes as multiple
-- values; packing BLOCK of them into a table at a time replaces one C call per byte with one
-- per block, while the CRC update itself stays the classic byte-at-a-time loop.
local BLOCK = 4096
local byte = string.byte
local function update(crc, s)
  for i = 1, #s, BLOCK do
    local bytes = { byte(s, i, i + BLOCK - 1) }
    for j = 1, #bytes do
      crc = tbl[((crc ~ bytes[j]) & 0xFF) + 1] ~ (crc >> 8)
    end
  end
  return crc
end

local fin = assert(io.open(arg[1], "rb"))
local fout = assert(io.open(arg[2], "wb"))
local crc, total = 0xFFFFFFFF, 0
while true do
  local chunk = fin:read(CHUNK)
  if not chunk then break end
  crc = update(crc, chunk)
  fout:write(chunk)
  total = total + #chunk
end
fin:close()
fout:close()
crc = crc ~ 0xFFFFFFFF

io.write(string.format("bytes=%d\ncrc32=%08x\n", total, crc))
