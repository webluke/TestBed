/*
 * Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
 *
 * Approach: java.nio.file.Files.walkFileTree with a SimpleFileVisitor. It does not follow
 * symbolic links by default and hands each entry's BasicFileAttributes to the visitor (on Windows
 * they come straight from the directory listing, so there is no extra stat call per file). A
 * stack of per-directory entry counters gives each entry's depth and detects empty folders.
 *
 * Java notes: NIO paths are Unicode on every OS (UTF-16 W APIs on Windows). Output is written as
 * UTF-8 bytes because System.out uses the platform encoding on Windows.
 */
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileVisitResult;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.SimpleFileVisitor;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.ArrayDeque;
import java.util.Comparator;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

public class Fswalk {

    static String extension(String name) {
        int dot = name.lastIndexOf('.');
        if (dot <= 0 || dot == name.length() - 1) return "(none)";
        return name.substring(dot + 1).toLowerCase(Locale.ROOT);
    }

    static boolean hasNonAscii(String s) {
        for (int i = 0; i < s.length(); i++) if (s.charAt(i) > 0x7F) return true;
        return false;
    }

    public static void main(String[] args) throws IOException {
        Path root = Path.of(args[0]);

        var walker = new SimpleFileVisitor<Path>() {
            long dirs, files, bytes, emptyDirs, nonAscii, maxDepth;
            String largestPath = "";
            long largestSize = -1;
            final Map<String, long[]> byExt = new HashMap<>();          // ext -> files, bytes
            final ArrayDeque<long[]> open = new ArrayDeque<>();         // entry count per open folder

            /** Counts an entry of the innermost open folder; returns its depth. */
            int entry(Path p) {
                open.peek()[0]++;
                int depth = open.size();
                maxDepth = Math.max(maxDepth, depth);
                if (hasNonAscii(p.getFileName().toString())) nonAscii++;
                return depth;
            }

            @Override
            public FileVisitResult preVisitDirectory(Path dir, BasicFileAttributes attrs) {
                if (!open.isEmpty()) {                                   // the root itself is not counted
                    entry(dir);
                    dirs++;
                }
                open.push(new long[1]);
                return FileVisitResult.CONTINUE;
            }

            @Override
            public FileVisitResult postVisitDirectory(Path dir, IOException e) throws IOException {
                if (e != null) throw e;
                long count = open.pop()[0];
                if (count == 0 && !open.isEmpty()) emptyDirs++;
                return FileVisitResult.CONTINUE;
            }

            @Override
            public FileVisitResult visitFile(Path file, BasicFileAttributes attrs) {
                entry(file);
                long size = attrs.size();
                String name = file.getFileName().toString();
                files++;
                bytes += size;
                long[] agg = byExt.computeIfAbsent(extension(name), k -> new long[2]);
                agg[0]++;
                agg[1] += size;
                if (size > largestSize) {
                    largestSize = size;
                    largestPath = root.relativize(file).toString().replace('\\', '/');
                }
                return FileVisitResult.CONTINUE;
            }

            @Override
            public FileVisitResult visitFileFailed(Path file, IOException e) throws IOException {
                throw e;
            }
        };
        Files.walkFileTree(root, walker);

        var out = new StringBuilder();
        out.append("dirs=").append(walker.dirs).append('\n');
        out.append("files=").append(walker.files).append('\n');
        out.append("bytes=").append(walker.bytes).append('\n');
        out.append("empty_dirs=").append(walker.emptyDirs).append('\n');
        out.append("non_ascii=").append(walker.nonAscii).append('\n');
        out.append("max_depth=").append(walker.maxDepth).append('\n');
        out.append("largest=").append(walker.largestPath).append(' ').append(walker.largestSize).append('\n');
        walker.byExt.entrySet().stream()
                .sorted(Comparator.<Map.Entry<String, long[]>>comparingLong(e -> -e.getValue()[1])
                        .thenComparing(Map.Entry::getKey))
                .limit(10)
                .forEach(e -> out.append("ext=").append(e.getKey()).append(' ')
                        .append(e.getValue()[0]).append(' ').append(e.getValue()[1]).append('\n'));
        System.out.writeBytes(out.toString().getBytes(StandardCharsets.UTF_8));
        System.out.flush();
    }
}
