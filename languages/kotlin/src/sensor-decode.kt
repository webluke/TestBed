/*
 * Task: sensor-decode - decode a binary stream of sensor packets (sync byte, type, length,
 * payload, CRC-16/CCITT-FALSE), resynchronising after corrupt, truncated and garbage regions.
 *
 * Approach: the file is read in 65,536-byte chunks into one buffer that also holds a carry-over of
 * fewer than 13 bytes (the longest packet) from the previous chunk; before each candidate packet
 * the buffer is topped up so a packet crossing a chunk boundary is seen whole. The scan rule is
 * the spec's, byte by byte: a candidate that fails a check costs one byte, and runs of non-sync
 * bytes are skipped with a tight loop. The CRC is table-driven (256 entries, built at start-up).
 * Per-type statistics are integer min/max/sum per field; means are rounded half away from zero in
 * integer maths.
 *
 * Kotlin notes: the JDK's InputStream.readNBytes fills a whole chunk (or what is left at the end
 * of the file). Byte is signed on the JVM, so bytes are read with toInt() and 0xFF; the
 * little-endian payload fields are assembled by hand (toShort() gives the int16 sign).
 */
import java.io.File

const val CHUNK = 65536
const val MAX_PACKET = 3 + 8 + 2
const val SYNC = 0xA5
val PAYLOAD_LENGTH = intArrayOf(0, 2, 6, 8, 2)   // by type 1..4

val CRC_TABLE = IntArray(256) { i ->
    var crc = i shl 8
    repeat(8) { crc = if (crc and 0x8000 != 0) (crc shl 1) xor 0x1021 else crc shl 1 }
    crc and 0xFFFF
}

/** min / max / exact sum of one payload field. */
class Field {
    var min = Long.MAX_VALUE
    var max = Long.MIN_VALUE
    var sum = 0L
    var count = 0L

    fun add(v: Long) {
        if (v < min) min = v
        if (v > max) max = v
        sum += v
        count++
    }

    /** sum / count rounded half away from zero. */
    val mean: Long
        get() {
            val q = (2 * Math.abs(sum) + count) / (2 * count)
            return if (sum < 0) -q else q
        }

    override fun toString() = "$min/$max/$mean"
}

/** The scan rule over a chunked stream, with its counters. */
class Decoder {
    val temperature = Field()
    val ax = Field(); val ay = Field(); val az = Field()
    val lat = Field(); val lon = Field()
    val battery = Field()
    val count = LongArray(5)
    var packets = 0L; var badHeader = 0L; var badCrc = 0L; var truncated = 0L
    var gaps = 0L; var skipped = 0L
    private var inGap = false

    /** Counts n skipped bytes (a new gap if the previous byte was not skipped); returns the new position. */
    private fun skip(pos: Int, n: Int): Int {
        if (!inGap) gaps++
        inGap = true
        skipped += n
        return pos + n
    }

    fun decode(file: File) {
        val buf = ByteArray(CHUNK + MAX_PACKET)
        var len = 0
        var pos = 0
        var eof = false
        file.inputStream().use { input ->
            while (true) {
                if (len - pos < MAX_PACKET && !eof) {         // top up: carry-over to the front, read a chunk
                    buf.copyInto(buf, 0, pos, len)
                    len -= pos
                    pos = 0
                    val n = input.readNBytes(buf, len, CHUNK)
                    len += n
                    eof = n < CHUNK
                }
                if (pos >= len) break

                if (buf.u8(pos) != SYNC) {
                    // Skip to the next sync byte in the buffer (or to its end).
                    var next = pos + 1
                    while (next < len && buf.u8(next) != SYNC) next++
                    pos = skip(pos, next - pos)
                    continue
                }
                val rest = len - pos
                if (rest < 3) {
                    truncated++
                    pos = skip(pos, 1)
                    continue
                }
                val type = buf.u8(pos + 1)
                if (type !in 1..4 || buf.u8(pos + 2) != PAYLOAD_LENGTH[type]) {
                    badHeader++
                    pos = skip(pos, 1)
                    continue
                }
                val l = PAYLOAD_LENGTH[type]
                if (rest < 3 + l + 2) {
                    truncated++
                    pos = skip(pos, 1)
                    continue
                }
                var crc = 0xFFFF
                for (i in pos + 1 until pos + 3 + l) crc = ((crc shl 8) and 0xFFFF) xor CRC_TABLE[(crc ushr 8) xor buf.u8(i)]
                if (crc != (buf.u8(pos + 3 + l) shl 8) or buf.u8(pos + 4 + l)) {   // big-endian
                    badCrc++
                    pos = skip(pos, 1)
                    continue
                }

                val p = pos + 3
                when (type) {
                    1 -> temperature.add(buf.int16(p).toLong())
                    2 -> {
                        ax.add(buf.int16(p).toLong())
                        ay.add(buf.int16(p + 2).toLong())
                        az.add(buf.int16(p + 4).toLong())
                    }
                    3 -> {
                        lat.add(buf.int32(p).toLong())
                        lon.add(buf.int32(p + 4).toLong())
                    }
                    else -> battery.add((buf.int16(p) and 0xFFFF).toLong())
                }
                count[type]++
                packets++
                inGap = false
                pos += 3 + l + 2
            }
        }
    }
}

fun ByteArray.u8(i: Int) = this[i].toInt() and 0xFF
fun ByteArray.int16(i: Int) = (u8(i) or (u8(i + 1) shl 8)).toShort().toInt()
fun ByteArray.int32(i: Int) = u8(i) or (u8(i + 1) shl 8) or (u8(i + 2) shl 16) or (u8(i + 3) shl 24)

/** Integer v in units of 10^-d, printed with d decimals: sign, |v| div 10^d, '.', |v| mod 10^d. */
fun fixed(v: Long, d: Int): String {
    val scale = if (d == 2) 100L else 10_000_000L
    val a = Math.abs(v)
    return "${if (v < 0) "-" else ""}${a / scale}.${(a % scale).toString().padStart(d, '0')}"
}

fun main(args: Array<String>) {
    val file = File(args[0])
    val d = Decoder()
    d.decode(file)
    print(buildString {
        append("bytes=${file.length()}\npackets=${d.packets}\n")
        val t = d.temperature
        append(if (d.count[1] == 0L) "temperature count=0\n"
               else "temperature count=${d.count[1]} min=${fixed(t.min, 2)} max=${fixed(t.max, 2)} mean=${fixed(t.mean, 2)}\n")
        append(if (d.count[2] == 0L) "accel count=0\n" else "accel count=${d.count[2]} x=${d.ax} y=${d.ay} z=${d.az}\n")
        append(if (d.count[3] == 0L) "gps count=0\n"
               else "gps count=${d.count[3]} lat=${fixed(d.lat.min, 7)}/${fixed(d.lat.max, 7)}/${fixed(d.lat.mean, 7)} " +
                    "lon=${fixed(d.lon.min, 7)}/${fixed(d.lon.max, 7)}/${fixed(d.lon.mean, 7)}\n")
        val b = d.battery
        append(if (d.count[4] == 0L) "battery count=0\n" else "battery count=${d.count[4]} min=${b.min} max=${b.max} mean=${b.mean}\n")
        append("bad_header=${d.badHeader}\nbad_crc=${d.badCrc}\ntruncated=${d.truncated}\ngaps=${d.gaps}\nskipped_bytes=${d.skipped}\n")
    })
    System.out.flush()
}
