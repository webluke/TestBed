# Task 24: `sensor-decode` (binary packet stream)

**Group:** apps · **Runs as:** device / gateway batch job · **Profiles:** embedded

**Arguments:** `input-path`. The input is `data/sensor-small.bin` (200 KB, about 20,000 packets) or
`data/sensor-default.bin` (150 MB, about 15.7 million packets), created by `bench gen`.

A telemetry gateway reading the byte stream of a sensor board (serial line, radio link, recorded
file): fixed-format packets, a sync byte to find packet starts, a CRC to reject corrupt ones, and
runs of noise in between. The decoder must survive anything and give the same counts as every
other implementation, so the scan rule below is exact.

## Reading

Read the file **in chunks of 65,536 bytes** (the last one may be shorter) with the language's
ordinary binary read, and keep only a small carry-over between chunks; don't read the whole file
at once or memory-map it. Packets cross chunk boundaries: the data has one packet straddling the
first 64 KiB boundary and one whose sync byte is the last byte of the second chunk.

## Packet format

| Offset | Size | Field |
|---|---|---|
| 0 | 1 | sync byte `0xA5` |
| 1 | 1 | type |
| 2 | 1 | payload length *L* |
| 3 | *L* | payload |
| 3+*L* | 2 | CRC, **big-endian** (high byte first) |

Types and their payloads (all payload fields **little-endian**):

| Type | Name | *L* | Payload |
|---|---|---|---|
| 1 | temperature | 2 | int16: hundredths of a degree Celsius (`-150` = −1.50 °C) |
| 2 | accelerometer | 6 | int16 x, int16 y, int16 z: milli-g |
| 3 | GPS | 8 | int32 latitude, int32 longitude: 1e-7 degrees |
| 4 | battery | 2 | uint16: millivolts |

**CRC-16/CCITT-FALSE** (polynomial 0x1021, initial value 0xFFFF, no reflection, no final XOR) over
the type, length and payload bytes (not the sync byte). Implement it by hand (a 256-entry table is
the usual way); don't call a built-in CRC function:

```
crc = 0xFFFF
for each byte b:
    crc = crc XOR (b << 8)
    repeat 8 times: crc = (crc & 0x8000) ? ((crc << 1) XOR 0x1021) : (crc << 1)
    crc = crc & 0xFFFF
```

Check value: the CRC of the ASCII string `123456789` is `0x29B1`.

## Scan rule

Let `pos` be the current byte offset in the stream, starting at 0. Until `pos` reaches the end:

1. If the byte at `pos` is not `0xA5`, **skip** it (`pos += 1`).
2. Otherwise it starts a candidate packet. Check, in this order:
   1. fewer than 3 bytes left from `pos` → **truncated**;
   2. the type is not 1–4, or the length byte is not that type's *L* → **bad header**;
   3. fewer than `3 + L + 2` bytes left from `pos` → **truncated**;
   4. the CRC does not match → **bad CRC**;
   5. otherwise the packet is **valid**: record it and continue at `pos + 3 + L + 2`.

   A candidate that fails a check is counted once, under the first check it fails; then its first
   byte is **skipped** (`pos += 1`) and scanning continues. So a corrupt packet costs one byte, and
   a real packet that starts inside it is still found.

Every byte of the stream is either part of a valid packet or skipped. A **gap** is a maximal run of
consecutive skipped bytes (between valid packets, or before the first / after the last one).

## What to compute

* `bytes`: the file size; `packets`: the number of valid packets.
* Per type, over its valid packets: the count, and for each field the minimum, maximum and mean.
  The mean is the field's exact integer sum divided by the count, **rounded half away from zero** to
  an integer of the field's unit: `q = (2 × |sum| + count) div (2 × count)`, negated if the sum is
  negative. (Sums fit in 64-bit integers and stay below 2^53.)
* `bad_header`, `bad_crc`, `truncated`: candidate counts as above; `gaps`; `skipped_bytes`.

## Output

Temperatures are printed in degrees with 2 decimals and GPS coordinates in degrees with 7
decimals, by integer formatting: the sign (`-` only if the value is negative), then `|v| div 10^d`,
`.`, then `|v| mod 10^d` padded to `d` digits (`-5` hundredths → `-0.05`; `-12407` → `-0.0012407`).
Accelerometer and battery values are plain integers. A field triple is `min/max/mean`.

```
bytes=<n>
packets=<n>
temperature count=<n> min=<°C> max=<°C> mean=<°C>
accel count=<n> x=<min>/<max>/<mean> y=<min>/<max>/<mean> z=<min>/<max>/<mean>
gps count=<n> lat=<min>/<max>/<mean> lon=<min>/<max>/<mean>
battery count=<n> min=<mV> max=<mV> mean=<mV>
bad_header=<n>
bad_crc=<n>
truncated=<n>
gaps=<n>
skipped_bytes=<n>
```

If a type has no valid packets its line is just `<name> count=0` (doesn't happen with this data).
Example: `temperature count=7162 min=-39.74 max=83.87 mean=12.60`.
