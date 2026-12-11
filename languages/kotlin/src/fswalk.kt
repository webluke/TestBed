/*
 * Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
 *
 * Approach: java.nio.file.Files.walkFileTree with a FileVisitor object. It does not follow
 * symbolic links by default and hands each entry's BasicFileAttributes to the visitor (on Windows
 * they come straight from the directory listing, so there is no extra stat call per file). A
 * stack of per-directory entry counters gives each entry's depth and detects empty folders.
 *
 * Kotlin notes: kotlin.io.path also offers Path.walk(), but it neither reports empty folders nor
 * hands out the attributes it already read, so the JDK visitor API is the better fit here. NIO
 * paths are Unicode on every OS (UTF-16 W APIs on Windows). stdout is written as UTF-8 bytes
 * because System.out uses the platform encoding on Windows.
 */
import java.io.IOException
import java.nio.file.FileVisitResult
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.SimpleFileVisitor
import java.nio.file.attribute.BasicFileAttributes

private fun extension(name: String): String {
    val dot = name.lastIndexOf('.')
    return if (dot <= 0 || dot == name.length - 1) "(none)" else name.substring(dot + 1).lowercase()
}

private class TreeStats(val root: Path) : SimpleFileVisitor<Path>() {
    var dirs = 0L
    var files = 0L
    var bytes = 0L
    var emptyDirs = 0L
    var nonAscii = 0L
    var maxDepth = 0
    var largestPath = ""
    var largestSize = -1L
    val byExt = HashMap<String, LongArray>()                 // ext -> files, bytes
    private val open = ArrayDeque<IntArray>()               // entry count per open folder

    /** Counts an entry of the innermost open folder. */
    private fun entry(p: Path) {
        open.last()[0]++
        maxDepth = maxOf(maxDepth, open.size)
        if (p.fileName.toString().any { it.code > 0x7F }) nonAscii++
    }

    override fun preVisitDirectory(dir: Path, attrs: BasicFileAttributes): FileVisitResult {
        if (open.isNotEmpty()) {                            // the root itself is not counted
            entry(dir)
            dirs++
        }
        open.addLast(IntArray(1))
        return FileVisitResult.CONTINUE
    }

    override fun postVisitDirectory(dir: Path, exc: IOException?): FileVisitResult {
        if (exc != null) throw exc
        val count = open.removeLast()[0]
        if (count == 0 && open.isNotEmpty()) emptyDirs++
        return FileVisitResult.CONTINUE
    }

    override fun visitFile(file: Path, attrs: BasicFileAttributes): FileVisitResult {
        entry(file)
        val size = attrs.size()
        files++
        bytes += size
        byExt.getOrPut(extension(file.fileName.toString())) { LongArray(2) }.let { it[0]++; it[1] += size }
        if (size > largestSize) {
            largestSize = size
            largestPath = root.relativize(file).joinToString("/")
        }
        return FileVisitResult.CONTINUE
    }

    override fun visitFileFailed(file: Path, exc: IOException): FileVisitResult = throw exc
}

fun main(args: Array<String>) {
    val stats = TreeStats(Path.of(args[0]))
    Files.walkFileTree(stats.root, stats)

    val out = buildString {
        with(stats) {
            append("dirs=$dirs\nfiles=$files\nbytes=$bytes\nempty_dirs=$emptyDirs\n")
            append("non_ascii=$nonAscii\nmax_depth=$maxDepth\nlargest=$largestPath $largestSize\n")
            byExt.entries
                .sortedWith(compareByDescending<Map.Entry<String, LongArray>> { it.value[1] }.thenBy { it.key })
                .take(10)
                .forEach { (ext, agg) -> append("ext=$ext ${agg[0]} ${agg[1]}\n") }
        }
    }
    System.out.writeBytes(out.toByteArray(Charsets.UTF_8))
    System.out.flush()
}
