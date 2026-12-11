/*
 * Build helper for the Java and Kotlin third-party variants (not a benchmark task).
 *
 * The JDK has no dependency manager, and the benchmark does not want a Maven or Gradle install on
 * every machine just to copy a few jars. This single-file program (run as `java Fetch.java ...`,
 * JDK only) reads a lockfile of exact Maven coordinates with their SHA-256, downloads each jar once
 * into a project-local cache (build/maven), verifies the hash, and copies the jars this OS needs
 * into the build's lib/ folder. The lockfiles were generated once with Coursier / Gradle (see
 * languages/java/README.md); after that, the build is reproducible from the lockfile alone.
 *
 * Lockfile lines:  <repo> <group>:<artifact>:<version>[:<classifier>] <sha256> [os=a,b] [arch=a,b]
 *   repo = central (repo1.maven.org) or google (dl.google.com/android/maven2)
 *
 * Usage:
 *   java Fetch.java fetch <lockfile> <cache-dir> <lib-dir> <os> <arch> [compiler-option...]
 *     also writes <lib-dir>.args: `-cp "<jar>{pathsep}<jar>..."` plus the extra options, an @argfile
 *     for compilers (kotlinc) that do not expand a lib/* classpath wildcard the way java and javac
 *     do. Options such as -Xplugin=<jar> go through the argfile because kotlinc.cmd on Windows
 *     (a batch file) splits command-line arguments at '='.
 *   java Fetch.java lock  <coords-file> <cache-dir>      (prints a lockfile for "coord [os=..]" lines)
 */
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;

public class Fetch {
    static final Map<String, String> REPOS = Map.of(
            "central", "https://repo1.maven.org/maven2/",
            "google", "https://dl.google.com/android/maven2/");
    static final HttpClient HTTP = HttpClient.newBuilder().followRedirects(HttpClient.Redirect.NORMAL).build();

    record Coord(String group, String artifact, String version, String classifier) {
        static Coord parse(String s) {
            String[] p = s.split(":");
            if (p.length < 3 || p.length > 4) throw new IllegalArgumentException("bad coordinate " + s);
            return new Coord(p[0], p[1], p[2], p.length == 4 ? p[3] : null);
        }
        String fileName() { return artifact + "-" + version + (classifier == null ? "" : "-" + classifier) + ".jar"; }
        String path() { return group.replace('.', '/') + "/" + artifact + "/" + version + "/" + fileName(); }
    }

    public static void main(String[] args) throws Exception {
        switch (args[0]) {
            case "fetch" -> fetch(Path.of(args[1]), Path.of(args[2]), Path.of(args[3]), args[4], args[5],
                    List.of(args).subList(6, args.length));
            case "lock" -> lock(Path.of(args[1]), Path.of(args[2]));
            default -> throw new IllegalArgumentException("usage: fetch|lock ...");
        }
    }

    static void fetch(Path lockfile, Path cache, Path lib, String os, String arch, List<String> options) throws Exception {
        Files.createDirectories(lib);
        var jars = new java.util.ArrayList<String>();
        int n = 0;
        for (String raw : Files.readAllLines(lockfile)) {
            String line = raw.strip();
            if (line.isEmpty() || line.startsWith("#")) continue;
            String[] f = line.split("\\s+");
            if (!matches(f, "os=", os) || !matches(f, "arch=", arch)) continue;
            Coord c = Coord.parse(f[1]);
            Path jar = cached(f[0], c, cache, f[2]);
            // group-qualified name: two artifacts with the same name from different groups can coexist
            Path dest = lib.resolve(c.group() + "." + c.fileName());
            Files.copy(jar, dest, StandardCopyOption.REPLACE_EXISTING);
            jars.add(dest.toAbsolutePath().toString().replace('\\', '/'));
            n++;
        }
        var argfile = new StringBuilder("-cp \"" + String.join(java.io.File.pathSeparator, jars) + "\"\n");
        for (String o : options) argfile.append('"').append(o.replace('\\', '/')).append("\"\n");
        Files.writeString(lib.resolveSibling(lib.getFileName() + ".args"), argfile);
        System.out.println("fetch: " + n + " jars into " + lib);
    }

    static boolean matches(String[] fields, String key, String value) {
        for (int i = 3; i < fields.length; i++)
            if (fields[i].startsWith(key)) return List.of(fields[i].substring(key.length()).split(",")).contains(value);
        return true;
    }

    /** The cached jar for a coordinate, downloaded first if needed; its SHA-256 must match. */
    static Path cached(String repo, Coord c, Path cache, String sha256) throws Exception {
        Path jar = cache.resolve(c.path());
        if (Files.exists(jar) && sha256(jar).equals(sha256)) return jar;
        download(REPOS.get(repo) + c.path(), jar);
        String got = sha256(jar);
        if (!got.equals(sha256)) {
            Files.delete(jar);
            throw new IOException("SHA-256 mismatch for " + c.path() + ": expected " + sha256 + ", got " + got);
        }
        return jar;
    }

    static boolean download(String url, Path to) throws Exception {
        Files.createDirectories(to.getParent());
        Path tmp = to.resolveSibling(to.getFileName() + ".part");
        HttpResponse<InputStream> r = HTTP.send(HttpRequest.newBuilder(URI.create(url)).build(),
                HttpResponse.BodyHandlers.ofInputStream());
        try (InputStream in = r.body()) {
            if (r.statusCode() != 200) return false;
            Files.copy(in, tmp, StandardCopyOption.REPLACE_EXISTING);
        }
        Files.move(tmp, to, StandardCopyOption.REPLACE_EXISTING);
        return true;
    }

    static String sha256(Path p) throws Exception {
        var md = MessageDigest.getInstance("SHA-256");
        try (InputStream in = Files.newInputStream(p)) {
            byte[] buf = new byte[1 << 16];
            for (int k; (k = in.read(buf)) > 0; ) md.update(buf, 0, k);
        }
        return HexFormat.of().formatHex(md.digest());
    }

    /** Lockfile generation: finds each coordinate on Maven Central or Google Maven and hashes it. */
    static void lock(Path coords, Path cache) throws Exception {
        for (String raw : Files.readAllLines(coords)) {
            String line = raw.strip();
            if (line.isEmpty() || line.startsWith("#")) { System.out.println(line); continue; }
            String[] f = line.split("\\s+", 2);
            Coord c = Coord.parse(f[0]);
            Path jar = cache.resolve(c.path());
            String repo = null;
            for (String r : List.of("central", "google")) {
                if (Files.exists(jar) || download(REPOS.get(r) + c.path(), jar)) { repo = r; break; }
            }
            if (repo == null) throw new IOException("not found: " + f[0]);
            // a jar already in the cache: find out which repository serves it
            if (Files.exists(jar) && !headOk(REPOS.get("central") + c.path())) repo = "google";
            System.out.println(repo + " " + f[0] + " " + sha256(jar) + (f.length > 1 ? " " + f[1] : ""));
        }
    }

    static boolean headOk(String url) throws Exception {
        var r = HTTP.send(HttpRequest.newBuilder(URI.create(url)).method("HEAD", HttpRequest.BodyPublishers.noBody()).build(),
                HttpResponse.BodyHandlers.discarding());
        return r.statusCode() == 200;
    }
}
