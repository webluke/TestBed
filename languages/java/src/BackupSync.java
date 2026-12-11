/*
 * Task: backup-sync - hash a source and a destination folder tree, print a sync plan and copy the
 * new and changed files into an output folder.
 *
 * Approach: list every regular file of both trees recursively, hash each one with SHA-256, merge
 * the two path -> hash maps into COPY / DELETE / SAME plan lines sorted by path, then copy the
 * COPY files (creating folders as needed). Single-threaded.
 *
 * Java notes: java.nio.file.Files.walkFileTree visits every file with its BasicFileAttributes
 * (isRegularFile), hidden and dot-files included. java.security.MessageDigest "SHA-256" is the
 * JDK's own implementation (a provider every JDK must ship); the file is fed to it in 64 KiB
 * chunks, and java.util.HexFormat writes the lower-case hex. Relative paths come from
 * Path.relativize with '/' separators; a TreeMap sorts them by String.compareTo (UTF-16 order,
 * equal to UTF-8 byte order since the names have no characters above U+D7FF). Files.copy copies
 * the content. System.out uses the platform encoding on Windows, so the output is written as
 * UTF-8 bytes.
 */
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileVisitResult;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.SimpleFileVisitor;
import java.nio.file.attribute.BasicFileAttributes;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.Map;
import java.util.TreeSet;

public class BackupSync {
    public static void main(String[] args) throws Exception {
        Path srcRoot = Path.of(args[0]), dstRoot = Path.of(args[1]), outRoot = Path.of(args[2]);
        Map<String, String> src = hashTree(srcRoot), dst = hashTree(dstRoot);

        var paths = new TreeSet<String>(src.keySet());
        paths.addAll(dst.keySet());

        var plan = new StringBuilder();
        int copy = 0, delete = 0, same = 0;
        long copiedBytes = 0;
        Files.createDirectories(outRoot);
        for (String path : paths) {
            String srcHash = src.get(path), dstHash = dst.get(path);
            if (srcHash != null && srcHash.equals(dstHash)) {
                same++;
                plan.append("SAME\t").append(path).append('\t').append(srcHash).append('\n');
            } else if (srcHash != null) {
                copy++;
                plan.append("COPY\t").append(path).append('\t').append(srcHash).append('\n');
                Path from = srcRoot.resolve(path), to = outRoot.resolve(path);
                Files.createDirectories(to.getParent());
                Files.copy(from, to);
                copiedBytes += Files.size(from);
            } else {
                delete++;
                plan.append("DELETE\t").append(path).append('\t').append(dstHash).append('\n');
            }
        }

        String summary = "src_files=" + src.size() + "\ndst_files=" + dst.size() + "\ncopy=" + copy + "\ndelete=" + delete
                + "\nsame=" + same + "\ncopied_bytes=" + copiedBytes + "\n";
        System.out.writeBytes((summary + plan).getBytes(StandardCharsets.UTF_8));
        System.out.flush();
    }

    /** Relative path ('/' separators) -> SHA-256 (lower-case hex) of every regular file under root. */
    static Map<String, String> hashTree(Path root) throws IOException {
        var hashes = new HashMap<String, String>();
        byte[] buffer = new byte[1 << 16];
        Files.walkFileTree(root, new SimpleFileVisitor<>() {
            @Override
            public FileVisitResult visitFile(Path file, BasicFileAttributes attrs) throws IOException {
                if (attrs.isRegularFile()) {
                    String rel = root.relativize(file).toString().replace(File.separatorChar, '/');
                    hashes.put(rel, sha256(file, buffer));
                }
                return FileVisitResult.CONTINUE;
            }
        });
        return hashes;
    }

    static String sha256(Path file, byte[] buffer) throws IOException {
        MessageDigest digest;
        try {
            digest = MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);               // every JDK must provide SHA-256
        }
        try (InputStream in = Files.newInputStream(file)) {
            for (int n; (n = in.read(buffer)) > 0; ) digest.update(buffer, 0, n);
        }
        return HexFormat.of().formatHex(digest.digest());
    }
}
