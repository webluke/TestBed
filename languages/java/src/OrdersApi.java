/*
 * Task: orders-api - JSON REST service for orders with an append-only journal that is replayed on
 * start-up (create, read, list per customer, status workflow new -> paid -> shipped / cancelled).
 *
 * Approach: com.sun.net.httpserver.HttpServer (the JDK's jdk.httpserver module) with one context on
 * "/" that routes by exact path and method; handlers run on virtual threads. All state (orders by
 * id, order lists per customer, the next id) and the journal are guarded by one lock: a change
 * takes the id, updates memory, appends its journal line and writes it to the OS (an unbuffered
 * FileOutputStream.write is one write() call; no fsync) before the response is sent, so the journal
 * order equals the order the changes were applied in. Responses are serialized while the lock is
 * held, so they show a consistent snapshot.
 *
 * Java notes: the JDK has no JSON API, so a small RFC 8259 parser is part of the program. It keeps
 * a number written without fraction or exponent as an integer (Long, or BigInteger if it does not
 * fit), and anything else as Double, so the spec's strict "integer" check ("2" yes, "2.0", "2e0",
 * "\"2\"" and true no) is a type test. Responses and journal lines are built with StringBuilder in
 * the spec's field order. Request bodies are always read to the end before replying.
 */
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.FileOutputStream;
import java.io.IOException;
import java.math.BigInteger;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;

public class OrdersApi {
    static final String JSON = "application/json";
    static final Set<String> STATUSES = Set.of("new", "paid", "shipped", "cancelled");
    static final CountDownLatch stopRequested = new CountDownLatch(1);

    record OrderLine(String sku, int qty) {}

    static final class Order {
        final long id, customerId;
        final List<OrderLine> lines;
        String status;

        Order(long id, long customerId, String status, List<OrderLine> lines) {
            this.id = id;
            this.customerId = customerId;
            this.status = status;
            this.lines = lines;
        }

        /** {"id":..,"customer_id":..,"status":..,"lines":[{"sku":..,"qty":..}],"total_qty":..} */
        void appendJson(StringBuilder sb) {
            sb.append("{\"id\":").append(id).append(",\"customer_id\":").append(customerId)
              .append(",\"status\":\"").append(status).append("\",\"lines\":[");
            int total = 0;
            for (int i = 0; i < lines.size(); i++) {
                OrderLine l = lines.get(i);
                if (i > 0) sb.append(',');
                sb.append("{\"sku\":\"").append(l.sku()).append("\",\"qty\":").append(l.qty()).append('}');
                total += l.qty();
            }
            sb.append("],\"total_qty\":").append(total).append('}');
        }

        String json() {
            var sb = new StringBuilder();
            appendJson(sb);
            return sb.toString();
        }
    }

    // State, guarded by LOCK.
    static final Object LOCK = new Object();
    static final Set<Long> customers = new HashSet<>();
    static final List<Order> orders = new ArrayList<>();                 // orders.get(id - 1)
    static final Map<Long, List<Order>> byCustomer = new HashMap<>();    // ascending id
    static FileOutputStream journal;

    public static void main(String[] args) throws Exception {
        int port = Integer.parseInt(args[0]);
        var file = (Map<?, ?>) Json.parse(Files.readString(Path.of(args[1]), StandardCharsets.UTF_8));
        for (Object c : (List<?>) file.get("customers")) customers.add((Long) ((Map<?, ?>) c).get("id"));
        Path journalPath = Path.of(args[2]);
        if (Files.exists(journalPath)) replay(journalPath);
        journal = new FileOutputStream(journalPath.toFile(), true);

        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 512);
        server.createContext("/", OrdersApi::handle);
        server.setExecutor(Executors.newVirtualThreadPerTaskExecutor());
        server.start();

        stopRequested.await();
        server.stop(1);         // returns as soon as in-flight exchanges are done (max 1 s)
        journal.close();
        System.exit(0);
    }

    /** Applies every complete line of the journal (a last line without '\n' is ignored). */
    static void replay(Path path) throws IOException {
        String text = Files.readString(path, StandardCharsets.UTF_8);
        int end = text.lastIndexOf('\n');
        for (String line : text.substring(0, end + 1).split("\n")) {
            if (line.isEmpty()) continue;
            var entry = (Map<?, ?>) Json.parse(line);
            if (entry.get("op").equals("create")) {
                var o = (Map<?, ?>) entry.get("order");
                var lines = new ArrayList<OrderLine>();
                for (Object l : (List<?>) o.get("lines")) {
                    var m = (Map<?, ?>) l;
                    lines.add(new OrderLine((String) m.get("sku"), ((Long) m.get("qty")).intValue()));
                }
                add(new Order((Long) o.get("id"), (Long) o.get("customer_id"), (String) o.get("status"), lines));
            } else {
                orders.get(((Long) entry.get("id")).intValue() - 1).status = (String) entry.get("status");
            }
        }
    }

    static void add(Order order) {
        orders.add(order);
        byCustomer.computeIfAbsent(order.customerId, k -> new ArrayList<>()).add(order);
    }

    /** One journal line, written to the OS before the caller replies (caller holds LOCK). */
    static void append(String json) throws IOException {
        journal.write((json + "\n").getBytes(StandardCharsets.UTF_8));
    }

    static void handle(HttpExchange ex) throws IOException {
        byte[] body = ex.getRequestBody().readAllBytes();     // always drain the body first
        String method = ex.getRequestMethod(), path = ex.getRequestURI().getRawPath();
        String[] seg = path.split("/", -1);                   // "/orders/7" -> "", orders, 7

        if (method.equals("POST") && path.equals("/orders")) {
            createOrder(ex, body);
        } else if (seg.length == 3 && seg[1].equals("orders") && (method.equals("GET") || method.equals("PATCH"))) {
            Long id = digits(seg[2]);
            String reply = null;
            synchronized (LOCK) {
                if (id != null && id >= 1 && id <= orders.size() && method.equals("GET")) reply = orders.get(id.intValue() - 1).json();
            }
            if (method.equals("PATCH") && id != null) patchOrder(ex, id, body);
            else if (reply != null) reply(ex, 200, reply);
            else error(ex, 404, "not_found");
        } else if (method.equals("GET") && seg.length == 4 && seg[1].equals("customers") && seg[3].equals("orders")) {
            listOrders(ex, digits(seg[2]));
        } else if (method.equals("GET") && path.equals("/shutdown")) {
            byte[] bye = "bye".getBytes(StandardCharsets.UTF_8);
            ex.getResponseHeaders().set("Content-Type", "text/plain");
            ex.sendResponseHeaders(200, bye.length);
            try (var os = ex.getResponseBody()) {
                os.write(bye);
            }
            stopRequested.countDown();
        } else {
            error(ex, 404, "not_found");
        }
    }

    // POST /orders: checks in the spec's order, the first failure decides the answer.
    static void createOrder(HttpExchange ex, byte[] body) throws IOException {
        Object root;
        try {
            root = Json.parse(new String(body, StandardCharsets.UTF_8));
        } catch (IllegalArgumentException e) {
            error(ex, 400, "bad_request");
            return;
        }
        if (!(root instanceof Map<?, ?> obj) || !isInteger(obj.get("customer_id")) || !(obj.get("lines") instanceof List<?> lines)) {
            error(ex, 400, "bad_request");
            return;
        }
        for (Object l : lines) {
            if (!(l instanceof Map<?, ?> line) || !(line.get("sku") instanceof String) || !isInteger(line.get("qty"))) {
                error(ex, 400, "bad_request");
                return;
            }
        }
        if (!(obj.get("customer_id") instanceof Long cid) || !customers.contains(cid)) {
            error(ex, 422, "unknown_customer");
            return;
        }
        if (lines.isEmpty() || lines.size() > 50) {
            error(ex, 422, "invalid_lines");
            return;
        }
        var orderLines = new ArrayList<OrderLine>();
        for (Object l : lines) {
            var line = (Map<?, ?>) l;
            String sku = (String) line.get("sku");
            if (!isSku(sku)) {
                error(ex, 422, "invalid_sku");
                return;
            }
            if (!(line.get("qty") instanceof Long qty) || qty < 1 || qty > 999) {
                error(ex, 422, "invalid_qty");
                return;
            }
            orderLines.add(new OrderLine(sku, qty.intValue()));
        }
        String json;
        long id;
        synchronized (LOCK) {
            id = orders.size() + 1;
            var order = new Order(id, cid, "new", orderLines);
            add(order);
            json = order.json();
            append("{\"op\":\"create\",\"order\":" + json + "}");
        }
        ex.getResponseHeaders().set("Location", "/orders/" + id);
        reply(ex, 201, json);
    }

    // PATCH /orders/<id>: unknown order (404) before the body (400), then the transition (409).
    static void patchOrder(HttpExchange ex, long id, byte[] body) throws IOException {
        synchronized (LOCK) {
            if (id < 1 || id > orders.size()) {
                error(ex, 404, "not_found");
                return;
            }
        }
        String status = null;
        try {
            if (Json.parse(new String(body, StandardCharsets.UTF_8)) instanceof Map<?, ?> obj && obj.get("status") instanceof String s)
                status = s;
        } catch (IllegalArgumentException e) {
            // not JSON: bad_request below
        }
        if (status == null || !STATUSES.contains(status)) {
            error(ex, 400, "bad_request");
            return;
        }
        String json = null;
        synchronized (LOCK) {
            Order order = orders.get((int) id - 1);
            String from = order.status;
            boolean allowed = (from.equals("new") && (status.equals("paid") || status.equals("cancelled")))
                              || (from.equals("paid") && status.equals("shipped"));
            if (allowed) {
                order.status = status;
                append("{\"op\":\"status\",\"id\":" + id + ",\"status\":\"" + status + "\"}");
                json = order.json();
            }
        }
        if (json != null) reply(ex, 200, json);
        else error(ex, 409, "invalid_transition");
    }

    // GET /customers/<id>/orders?limit=N: unknown customer (404) before a bad limit (400).
    static void listOrders(HttpExchange ex, Long cid) throws IOException {
        if (cid == null || !customers.contains(cid)) {
            error(ex, 404, "not_found");
            return;
        }
        String limitText = "10";
        String rawQuery = ex.getRequestURI().getRawQuery();
        if (rawQuery != null) {
            for (String pair : rawQuery.split("&")) {                   // the last "limit" wins
                int eq = pair.indexOf('=');
                String key = URLDecoder.decode(eq < 0 ? pair : pair.substring(0, eq), StandardCharsets.UTF_8);
                if (key.equals("limit")) limitText = URLDecoder.decode(eq < 0 ? "" : pair.substring(eq + 1), StandardCharsets.UTF_8);
            }
        }
        Long limit = digits(limitText);
        if (limit == null || limit < 1 || limit > 100) {
            error(ex, 400, "bad_request");
            return;
        }
        var sb = new StringBuilder("{\"customer_id\":").append(cid).append(",\"orders\":[");
        synchronized (LOCK) {
            List<Order> list = byCustomer.getOrDefault(cid, List.of());
            for (int i = list.size() - 1, n = 0; i >= 0 && n < limit; i--, n++) {   // highest id first
                if (n > 0) sb.append(',');
                list.get(i).appendJson(sb);
            }
        }
        reply(ex, 200, sb.append("]}").toString());
    }

    static void reply(HttpExchange ex, int status, String json) throws IOException {
        byte[] bytes = json.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", JSON);
        ex.sendResponseHeaders(status, bytes.length);
        try (var os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }

    static void error(HttpExchange ex, int status, String code) throws IOException {
        reply(ex, status, "{\"error\":\"" + code + "\"}");
    }

    /** A JSON number written without fraction or exponent. */
    static boolean isInteger(Object v) {
        return v instanceof Long || v instanceof BigInteger;
    }

    /** ^[A-Z]{3}-[0-9]{4}$, ASCII only. */
    static boolean isSku(String s) {
        if (s.length() != 8 || s.charAt(3) != '-') return false;
        for (int i = 0; i < 8; i++) {
            char c = s.charAt(i);
            if (i < 3 && (c < 'A' || c > 'Z')) return false;
            if (i > 3 && (c < '0' || c > '9')) return false;
        }
        return true;
    }

    /** Decimal digits only (no sign, no spaces, 1-18 of them), else null. */
    static Long digits(String text) {
        if (text.isEmpty() || text.length() > 18) return null;
        for (int i = 0; i < text.length(); i++)
            if (text.charAt(i) < '0' || text.charAt(i) > '9') return null;
        return Long.parseLong(text);
    }

    /** Minimal RFC 8259 parser into LinkedHashMap / ArrayList / String / Long / BigInteger / Double / Boolean / null. */
    static final class Json {
        private final String s;
        private int pos;

        private Json(String s) { this.s = s; }

        static Object parse(String text) {
            var p = new Json(text);
            Object value = p.value();
            p.ws();
            if (p.pos != text.length()) throw p.error("trailing characters");
            return value;
        }

        private IllegalArgumentException error(String what) {
            return new IllegalArgumentException("JSON: " + what + " at offset " + pos);
        }

        private void ws() {
            while (pos < s.length() && " \t\r\n".indexOf(s.charAt(pos)) >= 0) pos++;
        }

        private char next() {
            if (pos >= s.length()) throw error("unexpected end");
            return s.charAt(pos++);
        }

        private Object value() {
            ws();
            char c = next();
            switch (c) {
                case '{' -> {
                    var map = new LinkedHashMap<String, Object>();
                    ws();
                    if (pos < s.length() && s.charAt(pos) == '}') { pos++; return map; }
                    while (true) {
                        ws();
                        if (next() != '"') throw error("expected a key");
                        String key = string();
                        ws();
                        if (next() != ':') throw error("expected ':'");
                        map.put(key, value());
                        ws();
                        char d = next();
                        if (d == '}') return map;
                        if (d != ',') throw error("expected ',' or '}'");
                    }
                }
                case '[' -> {
                    var list = new ArrayList<Object>();
                    ws();
                    if (pos < s.length() && s.charAt(pos) == ']') { pos++; return list; }
                    while (true) {
                        list.add(value());
                        ws();
                        char d = next();
                        if (d == ']') return list;
                        if (d != ',') throw error("expected ',' or ']'");
                    }
                }
                case '"' -> { return string(); }
                case 't' -> { return literal("rue", Boolean.TRUE); }
                case 'f' -> { return literal("alse", Boolean.FALSE); }
                case 'n' -> { return literal("ull", null); }
                default -> {
                    pos--;
                    return number();
                }
            }
        }

        private Object literal(String rest, Object value) {
            if (!s.startsWith(rest, pos)) throw error("bad literal");
            pos += rest.length();
            return value;
        }

        private String string() {
            var sb = new StringBuilder();
            while (true) {
                char c = next();
                if (c == '"') return sb.toString();
                if (c < 0x20) throw error("control character in string");
                if (c != '\\') {
                    sb.append(c);
                    continue;
                }
                char e = next();
                switch (e) {
                    case '"', '\\', '/' -> sb.append(e);
                    case 'b' -> sb.append('\b');
                    case 'f' -> sb.append('\f');
                    case 'n' -> sb.append('\n');
                    case 'r' -> sb.append('\r');
                    case 't' -> sb.append('\t');
                    case 'u' -> {
                        if (pos + 4 > s.length()) throw error("bad \\u escape");
                        try {
                            sb.append((char) Integer.parseInt(s, pos, pos + 4, 16));
                        } catch (NumberFormatException x) {
                            throw error("bad \\u escape");
                        }
                        pos += 4;
                    }
                    default -> throw error("bad escape");
                }
            }
        }

        private Object number() {
            int start = pos;
            if (pos < s.length() && s.charAt(pos) == '-') pos++;
            if (pos < s.length() && s.charAt(pos) == '0') pos++;
            else if (!digits()) throw error("bad number");
            boolean integer = true;
            if (pos < s.length() && s.charAt(pos) == '.') {
                pos++;
                if (!digits()) throw error("bad fraction");
                integer = false;
            }
            if (pos < s.length() && (s.charAt(pos) == 'e' || s.charAt(pos) == 'E')) {
                pos++;
                if (pos < s.length() && (s.charAt(pos) == '+' || s.charAt(pos) == '-')) pos++;
                if (!digits()) throw error("bad exponent");
                integer = false;
            }
            String text = s.substring(start, pos);
            if (!integer) return Double.valueOf(text);
            var big = new BigInteger(text);
            if (big.bitLength() < 64) return big.longValue();   // fits a long
            return big;
        }

        private boolean digits() {
            int start = pos;
            while (pos < s.length() && s.charAt(pos) >= '0' && s.charAt(pos) <= '9') pos++;
            return pos > start;
        }
    }
}
