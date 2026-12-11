-- Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
--
-- Approach: the file is read as one string and the header parsed with a single Lua pattern;
-- the empty capture "()" returns the position right after the one whitespace byte that
-- ends the header. Pixels are flat 1-based arrays indexed y*w + x + 1. string.byte(data,
-- p, p + 2) fetches the three channels of a pixel at once. The blur is separable: a
-- horizontal 3-tap sum per row, then a vertical 3-tap sum of those, then // 9 (integer
-- floor division), which equals summing the 9 neighbours directly. Each output row is
-- turned into a string with string.char(table.unpack(...)) and the rows are joined with
-- table.concat.

local data
do
  local f = assert(io.open(arg[1], "rb"))
  data = f:read("a")
  f:close()
end

local magic, ws, hs, maxval, pos = data:match("^(%w+)%s+(%d+)%s+(%d+)%s+(%d+)%s()")
assert(magic == "P6", "not a binary PPM")
local w, h = math.tointeger(tonumber(ws)), math.tointeger(tonumber(hs))
local npix = w * h

-- grayscale: g = (299R + 587G + 114B) // 1000
local byte = string.byte
local gray = {}
for i = 1, npix do
  local r, g, b = byte(data, pos, pos + 2)
  gray[i] = (299 * r + 587 * g + 114 * b) // 1000
  pos = pos + 3
end

-- horizontal pass with clamped edges
local hsum = {}
for y = 0, h - 1 do
  local row = y * w
  for x = 1, w do
    local l = x > 1 and x - 1 or 1
    local r = x < w and x + 1 or w
    hsum[row + x] = gray[row + l] + gray[row + x] + gray[row + r]
  end
end

-- vertical pass with clamped edges, then / 9; one string per output row
local out = {}
local rows = {}
local char, unpack = string.char, table.unpack
local sum, weighted = 0, 0
for y = 0, h - 1 do
  local up = (y > 0 and y - 1 or 0) * w
  local mid = y * w
  local down = (y < h - 1 and y + 1 or h - 1) * w
  for x = 1, w do
    local v = (hsum[up + x] + hsum[mid + x] + hsum[down + x]) // 9
    out[x] = v
    sum = sum + v
    weighted = weighted + v * ((mid + x - 1) % 251 + 1)   -- mid + x - 1 = zero-based index
  end
  rows[y + 1] = char(unpack(out, 1, w))
end

local f = assert(io.open(arg[2], "wb"))
f:write(string.format("P5\n%d %d\n255\n", w, h), table.concat(rows))
f:close()

io.write(string.format("width=%d\nheight=%d\nsum=%d\nweighted=%d\n", w, h, sum, weighted))
