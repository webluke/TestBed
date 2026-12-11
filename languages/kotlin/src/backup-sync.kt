/*
 * Task: backup-sync - hash a source and a destination folder tree, print a sync plan and copy the
 * new and changed files into an output folder.
 *
 * Approach: list every regular file of both trees recursively, hash each one with SHA-256, merge
 * the two path -> hash maps into COPY / DELETE / SAME plan lines sorted by path, then copy the
 * COPY files (creating folders as needed). Single-threaded.
 *
 * Kotlin notes: kotlin.io.path's Path.walk() (a lazy Sequence over the JDK's Files.walk) lists
 * the tree, hidden and dot-files included; isRegularFile() keeps the files. The JDK's
 * java.security.MessageDigest "SHA-256" hashes each file in 64 KiB chunks and HexFormat writes
 * lower-case hex. Relative paths come from relativeTo with '/' separators (invariantSeparators-
 * PathString); a sorted set orders them by String.compareTo (UTF-16 order, equal to UTF-8 byte
 * order since the names have no characters above U+D7FF). copyTo copies the content.
 * System.out uses the platform encoding on Windows, so the output is written as UTF-8 bytes.
 */
import java.nio.file.Path
import java.security.MessageDigest
import java.util.HexFormat
import kotlin.io.path.copyTo
import kotlin.io.path.createDirectories
import kotlin.io.path.fileSize
import kotlin.io.path.inputStream
import kotlin.io.path.invariantSeparatorsPathString
import kotlin.io.path.isRegularFile
import kotlin.io.path.relativeTo
import kotlin.io.path.walk

/** SHA-256 (lower-case hex) of one file, fed to the digest in 64 KiB chunks. */
fun sha256(file: Path, buffer: ByteArray): String {
    val digest = MessageDigest.getInstance("SHA-256")
    file.inputStream().use { input ->
        while (true) {
            val n = input.read(buffer)
            if (n <= 0) break
            digest.update(buffer, 0, n)
        }
    }
    return HexFormat.of().formatHex(digest.digest())
}

/** Relative path ('/' separators) -> SHA-256 of every regular file under root. */
fun hashTree(root: Path): Map<String, String> {
    val buffer = ByteArray(1 shl 16)
    return root.walk().filter { it.isRegularFile() }
        .associate { it.relativeTo(root).invariantSeparatorsPathString to sha256(it, buffer) }
}

fun main(args: Array<String>) {
    val srcRoot = Path.of(args[0])
    val dstRoot = Path.of(args[1])
    val outRoot = Path.of(args[2])
    val src = hashTree(srcRoot)
    val dst = hashTree(dstRoot)

    var copy = 0
    var delete = 0
    var same = 0
    var copiedBytes = 0L
    outRoot.createDirectories()
    val plan = buildString {
        for (path in (src.keys + dst.keys).toSortedSet()) {
            val srcHash = src[path]
            val dstHash = dst[path]
            when {
                srcHash != null && srcHash == dstHash -> {
                    same++
                    append("SAME\t$path\t$srcHash\n")
                }
                srcHash != null -> {
                    copy++
                    append("COPY\t$path\t$srcHash\n")
                    val from = srcRoot.resolve(path)
                    val to = outRoot.resolve(path)
                    to.parent.createDirectories()
                    from.copyTo(to)
                    copiedBytes += from.fileSize()
                }
                else -> {
                    delete++
                    append("DELETE\t$path\t$dstHash\n")
                }
            }
        }
    }

    val summary = "src_files=${src.size}\ndst_files=${dst.size}\ncopy=$copy\ndelete=$delete\nsame=$same\ncopied_bytes=$copiedBytes\n"
    System.out.writeBytes((summary + plan).toByteArray(Charsets.UTF_8))
    System.out.flush()
}
