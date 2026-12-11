/*
 * Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
 *
 * Approach: FileInputStream/FileOutputStream with one reusable 64 KiB buffer; each chunk is fed
 * through a hand-written CRC-32 (java.util.zip.CRC32 is deliberately not used, per the spec).
 *
 * Kotlin notes: the CRC is kept in a plain Int and shifted with `ushr` (logical shift). UInt
 * would read more naturally, but UIntArray is still an experimental API. Bytes are signed, so
 * they are masked with 0xFF before indexing the table.
 */
import java.io.FileInputStream
import java.io.FileOutputStream

private const val CHUNK = 65536

private val CRC_TABLE = IntArray(256) { n ->
    var c = n
    repeat(8) { c = if (c and 1 != 0) 0xEDB88320.toInt() xor (c ushr 1) else c ushr 1 }
    c
}

fun main(args: Array<String>) {
    var crc = -1                               // 0xFFFFFFFF
    var total = 0L
    val buf = ByteArray(CHUNK)
    FileInputStream(args[0]).use { input ->
        FileOutputStream(args[1]).use { output ->
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                for (i in 0 until n) crc = CRC_TABLE[(crc xor buf[i].toInt()) and 0xFF] xor (crc ushr 8)
                output.write(buf, 0, n)
                total += n
            }
        }
    }
    crc = crc.inv()
    print("bytes=$total\ncrc32=%08x\n".format(crc))      // %x prints an Int as unsigned hex
}
