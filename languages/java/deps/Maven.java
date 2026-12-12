/*
 * Build helper for the Java variants that need a framework build plugin (Quarkus); not a task.
 *
 * Quarkus does part of its work at build time (its Maven plugin indexes the classes, generates the
 * bootstrap code and writes quarkus-app/quarkus-run.jar), so a Quarkus app cannot be built with
 * javac alone. The benchmark does not want a system-wide Maven, so this single-file program (run as
 * `java Maven.java ...`, JDK only) downloads one pinned Apache Maven release into a project-local
 * folder once, checks its SHA-512 against the value published on Maven Central, unpacks it, and runs
 * it through its plexus-classworlds launcher with the same JDK, on every OS (no mvn/mvn.cmd script).
 *
 * Usage:
 *   java Maven.java <dist-dir> <maven argument...>
 *     <dist-dir>/apache-maven-<version>/ is created on first use; the arguments go to Maven as they
 *     are (pass -Dmaven.repo.local=... to keep the downloaded artifacts project-local too).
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
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

public class Maven {
    static final String VERSION = "3.9.16";
    static final String URL = "https://repo1.maven.org/maven2/org/apache/maven/apache-maven/" + VERSION
            + "/apache-maven-" + VERSION + "-bin.zip";
    // apache-maven-3.9.16-bin.zip.sha512 as published next to the zip on Maven Central
    static final String SHA512 = "ed41650d42485cfc243fad22158caf9cbb5dc408ce7a09ddb94dd42a019de929"
            + "ca43065bfa450612cf12bf78b5cafa3884b96c090de326ff590448c933454af3";

    public static void main(String[] args) throws Exception {
        Path dist = Path.of(args[0]).toAbsolutePath();
        Path home = dist.resolve("apache-maven-" + VERSION);
        if (!Files.exists(home.resolve("bin/m2.conf"))) install(dist, home);

        Path classworlds;
        try (var s = Files.list(home.resolve("boot"))) {
            classworlds = s.filter(p -> p.getFileName().toString().startsWith("plexus-classworlds-")).findFirst().orElseThrow();
        }
        String java = ProcessHandle.current().info().command().orElse("java");
        List<String> cmd = new ArrayList<>(List.of(java, "--enable-native-access=ALL-UNNAMED",
                "-classpath", classworlds.toString(),
                "-Dclassworlds.conf=" + home.resolve("bin/m2.conf"),
                "-Dmaven.home=" + home,
                "-Dlibrary.jansi.path=" + home.resolve("lib/jansi-native"),
                "-Dmaven.multiModuleProjectDirectory=" + Path.of("").toAbsolutePath(),
                "org.codehaus.plexus.classworlds.launcher.Launcher"));
        cmd.addAll(List.of(args).subList(1, args.length));
        System.exit(new ProcessBuilder(cmd).inheritIO().start().waitFor());
    }

    static void install(Path dist, Path home) throws Exception {
        Files.createDirectories(dist);
        Path zip = dist.resolve("apache-maven-" + VERSION + "-bin.zip.part");
        var http = HttpClient.newBuilder().followRedirects(HttpClient.Redirect.NORMAL).build();
        var resp = http.send(HttpRequest.newBuilder(URI.create(URL)).build(), HttpResponse.BodyHandlers.ofFile(zip));
        if (resp.statusCode() != 200) throw new IOException("HTTP " + resp.statusCode() + " for " + URL);
        String got = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-512").digest(Files.readAllBytes(zip)));
        if (!got.equals(SHA512)) { Files.delete(zip); throw new IOException("SHA-512 mismatch for " + URL); }

        Path tmp = dist.resolve("unpack.tmp");
        deleteTree(tmp);
        try (var in = new ZipInputStream(Files.newInputStream(zip))) {
            for (ZipEntry e; (e = in.getNextEntry()) != null; ) {
                Path out = tmp.resolve(e.getName()).normalize();
                if (!out.startsWith(tmp)) throw new IOException("bad zip entry " + e.getName());
                if (e.isDirectory()) { Files.createDirectories(out); continue; }
                Files.createDirectories(out.getParent());
                Files.copy(in, out, StandardCopyOption.REPLACE_EXISTING);
            }
        }
        deleteTree(home);
        Files.move(tmp.resolve("apache-maven-" + VERSION), home);
        deleteTree(tmp);
        Files.delete(zip);
    }

    static void deleteTree(Path p) throws IOException {
        if (!Files.exists(p)) return;
        try (var s = Files.walk(p)) {
            for (Path q : s.sorted((a, b) -> b.getNameCount() - a.getNameCount()).toList()) Files.delete(q);
        }
    }
}
