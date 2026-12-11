/*
 * Task: biz-web - server-rendered customer records web app: a paged list, an edit form, form posts
 * with validation, 303 after a save, 422 with the error list after a failed one.
 *
 * Approach: com.sun.net.httpserver.HttpServer, the HTTP server that ships with the JDK (module
 * jdk.httpserver), with one context on "/" that routes by exact path and method, so a trailing '/',
 * another case or another method is a 404. Handlers run on virtual threads. Pages are built with a
 * StringBuilder; every value from the data goes through a small HTML escaper (the JDK has none):
 * & < > " ' become &amp; &lt; &gt; &quot; &#39;, everything else stays raw UTF-8. Form bodies are
 * split on '&' and the first '=', then decoded with java.net.URLDecoder ('+' -> space, %XX -> UTF-8
 * bytes). Customers are immutable records in an AtomicReferenceArray indexed by id - 1: a save
 * replaces one element, so pages render from consistent records without a lock and every thread
 * sees the newest record.
 *
 * Java notes: the JDK has no JSON API, so the customers file is read by a small hand-written
 * RFC 8259 parser (Json below). sendResponseHeaders(status, length) sets Content-Length (-1 = no
 * body, sent as Content-length: 0). Request bodies are always read to the end before replying.
 * GET /shutdown answers "bye", then the main thread stops the server and exits with status 0.
 */
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicReferenceArray;

public class BizWeb {
    static final int PAGE_SIZE = 50;
    static final String HTML = "text/html; charset=utf-8";
    static final CountDownLatch stopRequested = new CountDownLatch(1);

    record Customer(int id, String name, String email, String phone, int creditLimit, boolean active, String notes) {}

    /** The six editable values as text, as shown in (or submitted from) the edit form. */
    record FormValues(String name, String email, String phone, String creditLimit, boolean active, String notes) {
        static FormValues of(Customer c) {
            return new FormValues(c.name(), c.email(), c.phone(), Integer.toString(c.creditLimit()), c.active(), c.notes());
        }
    }

    static AtomicReferenceArray<Customer> customers;
    static int pages;

    public static void main(String[] args) throws Exception {
        int port = Integer.parseInt(args[0]);
        var file = (Map<?, ?>) Json.parse(Files.readString(Path.of(args[1]), StandardCharsets.UTF_8));
        var list = (List<?>) file.get("customers");
        customers = new AtomicReferenceArray<>(list.size());
        for (int i = 0; i < list.size(); i++) {
            var c = (Map<?, ?>) list.get(i);
            customers.set(i, new Customer(((Long) c.get("id")).intValue(), (String) c.get("name"), (String) c.get("email"),
                    (String) c.get("phone"), ((Long) c.get("credit_limit")).intValue(), (Boolean) c.get("active"),
                    (String) c.get("notes")));
        }
        pages = (customers.length() + PAGE_SIZE - 1) / PAGE_SIZE;

        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 512);
        server.createContext("/", BizWeb::handle);
        server.setExecutor(Executors.newVirtualThreadPerTaskExecutor());
        server.start();

        stopRequested.await();
        server.stop(1);         // returns as soon as in-flight exchanges are done (max 1 s)
        System.exit(0);
    }

    static void handle(HttpExchange ex) throws IOException {
        byte[] body = ex.getRequestBody().readAllBytes();     // always drain the body first
        String method = ex.getRequestMethod(), path = ex.getRequestURI().getRawPath();
        Map<String, String> query = decodePairs(ex.getRequestURI().getRawQuery());
        String[] seg = path.split("/", -1);                   // "/customers/7/edit" -> "", customers, 7, edit

        if (method.equals("GET") && path.equals("/")) {
            Long page = digits(query.getOrDefault("page", "1"));
            if (page != null && page >= 1 && page <= pages) reply(ex, 200, HTML, listPage(page.intValue()));
            else notFound(ex);
        } else if (method.equals("GET") && seg.length == 4 && seg[1].equals("customers") && seg[3].equals("edit")) {
            Customer c = find(seg[2]);
            if (c == null) notFound(ex);
            else reply(ex, 200, HTML, editPage(c.id(), FormValues.of(c), "1".equals(query.get("saved")), List.of()));
        } else if (method.equals("POST") && seg.length == 3 && seg[1].equals("customers")) {
            Customer current = find(seg[2]);
            if (current == null) {
                notFound(ex);
                return;
            }
            Map<String, String> form = decodePairs(new String(body, StandardCharsets.UTF_8));
            var v = new FormValues(form.getOrDefault("name", ""), form.getOrDefault("email", ""), form.getOrDefault("phone", ""),
                    form.getOrDefault("credit_limit", ""), form.containsKey("active"), form.getOrDefault("notes", ""));
            List<String> errors = validate(v);
            if (!errors.isEmpty()) {
                reply(ex, 422, HTML, editPage(current.id(), v, false, errors));
                return;
            }
            customers.set(current.id() - 1, new Customer(current.id(), v.name(), v.email(), v.phone(),
                    Integer.parseInt(v.creditLimit()), v.active(), v.notes()));
            ex.getResponseHeaders().set("Location", "/customers/" + current.id() + "/edit?saved=1");
            ex.sendResponseHeaders(303, -1);
            ex.close();
        } else if (method.equals("GET") && path.equals("/shutdown")) {
            reply(ex, 200, "text/plain", "bye");
            stopRequested.countDown();
        } else {
            notFound(ex);
        }
    }

    static void reply(HttpExchange ex, int status, String contentType, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", contentType);
        ex.sendResponseHeaders(status, bytes.length);
        try (var os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }

    static void notFound(HttpExchange ex) throws IOException {
        reply(ex, 404, "text/plain", "Not Found");
    }

    /** The customer with this path id, or null (not digits, or no such id -> 404). */
    static Customer find(String id) {
        Long n = digits(id);
        return n != null && n >= 1 && n <= customers.length() ? customers.get(n.intValue() - 1) : null;
    }

    /** Decimal digits only (no sign, no spaces, 1-18 of them), else null. */
    static Long digits(String text) {
        if (text.isEmpty() || text.length() > 18) return null;
        for (int i = 0; i < text.length(); i++)
            if (text.charAt(i) < '0' || text.charAt(i) > '9') return null;
        return Long.parseLong(text);
    }

    /** Query string or urlencoded form: pairs split on '&', key and value on the first '='; the last value wins. */
    static Map<String, String> decodePairs(String raw) {
        var pairs = new HashMap<String, String>();
        if (raw == null) return pairs;
        for (String pair : raw.split("&")) {
            if (pair.isEmpty()) continue;
            int eq = pair.indexOf('=');
            String key = eq < 0 ? pair : pair.substring(0, eq), value = eq < 0 ? "" : pair.substring(eq + 1);
            pairs.put(URLDecoder.decode(key, StandardCharsets.UTF_8), URLDecoder.decode(value, StandardCharsets.UTF_8));
        }
        return pairs;
    }

    static String listPage(int page) {
        var sb = new StringBuilder("<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n<h1>Customers</h1>\n");
        sb.append("<table data-page=\"").append(page).append("\" data-pages=\"").append(pages)
          .append("\" data-total=\"").append(customers.length()).append("\">\n");
        sb.append("<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n");
        for (int i = (page - 1) * PAGE_SIZE; i < Math.min(page * PAGE_SIZE, customers.length()); i++) {
            Customer c = customers.get(i);
            sb.append("<tr data-id=\"").append(c.id()).append("\"><td data-field=\"name\">").append(esc(c.name()))
              .append("</td><td data-field=\"email\">").append(esc(c.email()))
              .append("</td><td data-field=\"credit_limit\">").append(c.creditLimit())
              .append("</td><td data-field=\"active\">").append(c.active() ? "yes" : "no")
              .append("</td><td><a href=\"/customers/").append(c.id()).append("/edit\">Edit</a></td></tr>\n");
        }
        sb.append("</table>\n<p>");
        if (page > 1) sb.append("<a href=\"/?page=").append(page - 1).append("\">Previous</a> ");
        if (page < pages) sb.append("<a href=\"/?page=").append(page + 1).append("\">Next</a>");
        sb.append("</p>\n</body></html>\n");
        return sb.toString();
    }

    static String editPage(int id, FormValues v, boolean saved, List<String> errors) {
        var sb = new StringBuilder("<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customer " + id
                + "</title></head><body>\n<h1>Customer " + id + "</h1>\n");
        if (saved) sb.append("<p data-saved=\"1\">Saved</p>\n");
        if (!errors.isEmpty()) {
            sb.append("<ul data-errors=\"").append(errors.size()).append("\">\n");
            for (String field : errors)
                sb.append("<li data-error=\"").append(field).append("\">").append(errorText(field)).append("</li>\n");
            sb.append("</ul>\n");
        }
        sb.append("<form method=\"post\" action=\"/customers/").append(id).append("\">\n");
        sb.append("<label>Name <input type=\"text\" name=\"name\" value=\"").append(esc(v.name())).append("\"></label><br>\n");
        sb.append("<label>Email <input type=\"text\" name=\"email\" value=\"").append(esc(v.email())).append("\"></label><br>\n");
        sb.append("<label>Phone <input type=\"text\" name=\"phone\" value=\"").append(esc(v.phone())).append("\"></label><br>\n");
        sb.append("<label>Credit limit <input type=\"text\" name=\"credit_limit\" value=\"").append(esc(v.creditLimit()))
          .append("\"></label><br>\n");
        sb.append(v.active() ? "<label><input type=\"checkbox\" name=\"active\" value=\"1\" checked> Active</label><br>\n"
                             : "<label><input type=\"checkbox\" name=\"active\" value=\"1\"> Active</label><br>\n");
        sb.append("<label>Notes <textarea name=\"notes\">").append(esc(v.notes())).append("</textarea></label><br>\n");
        sb.append("<button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n");
        return sb.toString();
    }

    static String errorText(String field) {
        return switch (field) {
            case "name" -> "Name must be 1 to 100 characters.";
            case "email" -> "Email must look like name@example.com.";
            default -> "Credit limit must be a whole number from 0 to 1000000.";
        };
    }

    /** HTML escaping for text and attribute values. */
    static String esc(String s) {
        var sb = new StringBuilder(s.length() + 16);
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            switch (c) {
                case '&' -> sb.append("&amp;");
                case '<' -> sb.append("&lt;");
                case '>' -> sb.append("&gt;");
                case '"' -> sb.append("&quot;");
                case '\'' -> sb.append("&#39;");
                default -> sb.append(c);
            }
        }
        return sb.toString();
    }

    /** The shared validation rules (biz-desktop README); returns the failing fields in order. */
    static List<String> validate(FormValues v) {
        var errors = new ArrayList<String>();
        int codePoints = v.name().codePointCount(0, v.name().length());
        if (codePoints < 1 || codePoints > 100) errors.add("name");
        String email = v.email();
        int at = email.indexOf('@');
        String domain = at < 0 ? "" : email.substring(at + 1);
        if (!(at > 0 && email.lastIndexOf('@') == at && domain.length() >= 3 && domain.substring(1, domain.length() - 1).contains(".")))
            errors.add("email");
        Long limit = v.creditLimit().length() <= 7 ? digits(v.creditLimit()) : null;
        if (limit == null || limit > 1_000_000) errors.add("credit_limit");
        return errors;
    }

    /** Minimal RFC 8259 parser into LinkedHashMap / ArrayList / String / Long / Double / Boolean / null. */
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
                        sb.append((char) Integer.parseInt(s, pos, pos + 4, 16));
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
            if (integer) return Long.valueOf(text);           // (not a ?: , which would widen Long to Double)
            return Double.valueOf(text);
        }

        private boolean digits() {
            int start = pos;
            while (pos < s.length() && s.charAt(pos) >= '0' && s.charAt(pos) <= '9') pos++;
            return pos > start;
        }
    }
}
