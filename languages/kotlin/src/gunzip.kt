/*
 * Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
 *
 * Approach: java.util.zip.GZIPInputStream (the JDK is Kotlin/JVM's platform library) does the
 * work. It parses the header, inflates the deflate stream and, at the end of the member, checks
 * the trailer's CRC-32 and size itself (a mismatch throws ZipException), so no CRC is computed
 * here. GZIPInputStream skips the FNAME field without exposing it, so the 10-byte header and its
 * optional fields are also parsed by hand to get the original file name; the trailer CRC is read
 * from the last 8 bytes for printing. The output is streamed through a 64 KiB buffer and counted.
 *
 * Kotlin notes: bytes are signed, so header fields are masked with 0xFF; the FNAME field is
 * ISO-8859-1 per RFC 1952.
 */
import java.io.File
import java.util.zip.GZIPInputStream
import kotlin.system.exitProcess

private const val FHCRC = 2
private const val FEXTRA = 4
private const val FNAME = 8
private const val FCOMMENT = 16

private fun ByteArray.u8(i: Int) = this[i].toInt() and 0xFF

/** Index just past the zero byte that ends the string starting at pos. */
private fun ByteArray.skipCString(pos: Int): Int {
    var p = pos
    while (this[p] != 0.toByte()) p++
    return p + 1
}

fun main(args: Array<String>) {
    val data = File(args[0]).readBytes()
    if (data.size < 18 || data.u8(0) != 0x1F || data.u8(1) != 0x8B || data.u8(2) != 8) {
        System.err.println("not a gzip/deflate file")
        exitProcess(1)
    }
    val flags = data.u8(3)
    var pos = 10
    if (flags and FEXTRA != 0) pos += 2 + (data.u8(pos) or (data.u8(pos + 1) shl 8))
    var name = ""
    if (flags and FNAME != 0) {
        val end = data.skipCString(pos)
        name = String(data, pos, end - 1 - pos, Charsets.ISO_8859_1)
        pos = end
    }
    if (flags and FCOMMENT != 0) pos = data.skipCString(pos)
    if (flags and FHCRC != 0) pos += 2                     // header parsed only for the name

    var size = 0L
    var lines = 0L
    val buf = ByteArray(65536)
    GZIPInputStream(data.inputStream(), 65536).use { input ->
        while (true) {
            val n = input.read(buf)
            if (n <= 0) break
            size += n
            for (i in 0 until n) if (buf[i] == '\n'.code.toByte()) lines++
        }
    }                                                       // trailer CRC and size verified by the stream

    val t = data.size - 8
    val crc = data.u8(t) or (data.u8(t + 1) shl 8) or (data.u8(t + 2) shl 16) or (data.u8(t + 3) shl 24)
    print("name=$name\nbytes=$size\nlines=$lines\ncrc32=${"%08x".format(crc)}\n")
}
