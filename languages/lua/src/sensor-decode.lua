-- Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.
--
-- The file is read with f:read(65536) and kept in a small rolling buffer string: before each
-- read the consumed bytes are cut off, so at most one chunk plus one packet is held. The scan
-- follows the spec's rule exactly: at each position a 0xA5 byte starts a candidate that is
-- either valid (taken whole) or rejected as bad header / truncated / bad CRC (skip one byte).
-- A plain string.find jumps over runs without a sync byte. The CRC-16/CCITT-FALSE is
-- hand-written and table-driven with Lua 5.3+'s native bit operators; payload fields are read
-- with string.unpack's little-endian formats (<h int16, <i4 int32, <I2 uint16). Statistics use
-- 64-bit integers and floor division only.

local byte, find, sub, unpack, format = string.byte, string.find, string.sub, string.unpack, string.format

local CHUNK = 65536
local MAX_PACKET = 3 + 8 + 2
local PAYLOAD_LEN = { [1] = 2, [2] = 6, [3] = 8, [4] = 2 }

local TABLE = {}
for n = 0, 255 do
  local c = n << 8
  for _ = 1, 8 do
    if c & 0x8000 ~= 0 then c = (c << 1) ~ 0x1021 else c = c << 1 end
  end
  TABLE[n] = c & 0xFFFF
end

-- A field's statistics: {min, max, sum}.
local function new_stat() return { math.maxinteger, math.mininteger, 0 } end
local function add(s, v)
  if v < s[1] then s[1] = v end
  if v > s[2] then s[2] = v end
  s[3] = s[3] + v
end
local function mean(s, n)                  -- sum / count rounded half away from zero
  local q = (2 * math.abs(s[3]) + n) // (2 * n)
  return s[3] < 0 and -q or q
end
local function fixed(v, d)                 -- integer in units of 10^-d as text: (-5, 2) -> "-0.05"
  local scale = math.tointeger(10 ^ d)
  local a = math.abs(v)
  return format("%s%d.%0" .. d .. "d", v < 0 and "-" or "", a // scale, a % scale)
end

local count = { 0, 0, 0, 0 }
local temp, battery = new_stat(), new_stat()
local accel = { new_stat(), new_stat(), new_stat() }
local gps = { new_stat(), new_stat() }
local total, bad_header, bad_crc, truncated, gaps, skipped = 0, 0, 0, 0, 0, 0
local in_gap = false

local f = assert(io.open(assert(arg[1], "usage: sensor-decode.lua input"), "rb"))
local buf, pos, eof = "", 1, false
while true do
  local len = #buf
  -- Keep at least one whole packet of look-ahead unless the file has ended.
  if not eof and len - pos + 1 < MAX_PACKET then
    local chunk = f:read(CHUNK)
    if chunk then
      total = total + #chunk
      buf = sub(buf, pos) .. chunk
      pos = 1
      goto continue
    end
    eof = true
  end
  if pos > len then break end
  if byte(buf, pos) ~= 0xA5 then
    local nxt = find(buf, "\xA5", pos, true) or len + 1
    if not in_gap then gaps, in_gap = gaps + 1, true end
    skipped = skipped + (nxt - pos)
    pos = nxt
    goto continue
  end
  do
    -- Candidate packet at pos.
    local avail = len - pos + 1
    local ok, ptype, plen = false, nil, nil
    if avail < 3 then
      truncated = truncated + 1
    else
      ptype, plen = byte(buf, pos + 1, pos + 2)
      if PAYLOAD_LEN[ptype] ~= plen then
        bad_header = bad_header + 1
      elseif avail < 3 + plen + 2 then
        truncated = truncated + 1
      else
        local crc = 0xFFFF
        for i = pos + 1, pos + 2 + plen do
          crc = ((crc << 8) & 0xFFFF) ~ TABLE[(crc >> 8) ~ byte(buf, i)]
        end
        local hi, lo = byte(buf, pos + 3 + plen, pos + 4 + plen)
        if crc ~= (hi << 8 | lo) then
          bad_crc = bad_crc + 1
        else
          ok = true
        end
      end
    end
    if not ok then
      if not in_gap then gaps, in_gap = gaps + 1, true end
      skipped = skipped + 1
      pos = pos + 1
      goto continue
    end
    count[ptype] = count[ptype] + 1
    local p = pos + 3
    if ptype == 1 then
      add(temp, (unpack("<h", buf, p)))
    elseif ptype == 2 then
      local x, y, z = unpack("<hhh", buf, p)
      add(accel[1], x)
      add(accel[2], y)
      add(accel[3], z)
    elseif ptype == 3 then
      local lat, lon = unpack("<i4i4", buf, p)
      add(gps[1], lat)
      add(gps[2], lon)
    else
      add(battery, (unpack("<I2", buf, p)))
    end
    pos = pos + 3 + plen + 2
    in_gap = false
  end
  ::continue::
end
f:close()

local function triple(s, n, conv)
  return conv(s[1]) .. "/" .. conv(s[2]) .. "/" .. conv(mean(s, n))
end
local function plain(v) return tostring(v) end
local function deg7(v) return fixed(v, 7) end

local out = { "bytes=" .. total, "packets=" .. (count[1] + count[2] + count[3] + count[4]) }
local n = count[1]
out[#out + 1] = "temperature count=" .. n .. (n > 0 and
  format(" min=%s max=%s mean=%s", fixed(temp[1], 2), fixed(temp[2], 2), fixed(mean(temp, n), 2)) or "")
n = count[2]
out[#out + 1] = "accel count=" .. n .. (n > 0 and
  format(" x=%s y=%s z=%s", triple(accel[1], n, plain), triple(accel[2], n, plain), triple(accel[3], n, plain)) or "")
n = count[3]
out[#out + 1] = "gps count=" .. n .. (n > 0 and
  format(" lat=%s lon=%s", triple(gps[1], n, deg7), triple(gps[2], n, deg7)) or "")
n = count[4]
out[#out + 1] = "battery count=" .. n .. (n > 0 and
  format(" min=%d max=%d mean=%d", battery[1], battery[2], mean(battery, n)) or "")
out[#out + 1] = "bad_header=" .. bad_header
out[#out + 1] = "bad_crc=" .. bad_crc
out[#out + 1] = "truncated=" .. truncated
out[#out + 1] = "gaps=" .. gaps
out[#out + 1] = "skipped_bytes=" .. skipped
io.write(table.concat(out, "\n"), "\n")
