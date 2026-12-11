/*
 * Task: http - minimal HTTP server using the JDK's built-in com.sun.net.httpserver.HttpServer.
 *
 * Approach: one context on "/" routes by path. Handlers run on virtual threads
 * (Executors.newVirtualThreadPerTaskExecutor), so concurrent clients don't queue behind each
 * other. /shutdown sends "bye", then releases a latch; the main thread stops the server (waiting
 * for in-flight exchanges to finish) and exits with code 0.
 *
 * Java notes: com.sun.net.httpserver lives in the jdk.httpserver module, which ships with every
 * standard JDK and is an exported, supported API (not an internal sun.* class), so it counts as
 * the standard library here. sendResponseHeaders(status, length) sets Content-Length.
 */
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;

public class Http {
    static final CountDownLatch stopRequested = new CountDownLatch(1);

    static String jsonBody(int n) {
        var items = new StringBuilder();
        long sum = 0;
        for (int i = 0; i < n; i++) {
            if (i > 0) items.append(',');
            items.append("{\"id\":").append(i).append(",\"sq\":").append((long) i * i).append('}');
            sum += (long) i * i;
        }
        return "{\"n\":" + n + ",\"sum\":" + sum + ",\"items\":[" + items + "]}";
    }

    /** Reads the integer value of the "n" query parameter, or 0 if it is missing. */
    static int queryN(String query) {
        if (query == null) return 0;
        for (String pair : query.split("&"))
            if (pair.startsWith("n=")) return Integer.parseInt(pair.substring(2));
        return 0;
    }

    static void reply(HttpExchange ex, int status, String contentType, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", contentType);
        ex.sendResponseHeaders(status, bytes.length);
        try (var os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }

    static void handle(HttpExchange ex) throws IOException {
        var uri = ex.getRequestURI();
        switch (uri.getPath()) {
            case "/" -> reply(ex, 200, "text/plain", "Hello, World!");
            case "/json" -> reply(ex, 200, "application/json", jsonBody(queryN(uri.getRawQuery())));
            case "/shutdown" -> {
                reply(ex, 200, "text/plain", "bye");
                stopRequested.countDown();
            }
            default -> reply(ex, 404, "text/plain", "Not Found");
        }
    }

    public static void main(String[] args) throws Exception {
        int port = Integer.parseInt(args[0]);
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 0);
        server.createContext("/", Http::handle);
        server.setExecutor(Executors.newVirtualThreadPerTaskExecutor());
        server.start();

        stopRequested.await();
        server.stop(1);         // returns as soon as in-flight exchanges are done (max 1 s)
        System.exit(0);
    }
}
