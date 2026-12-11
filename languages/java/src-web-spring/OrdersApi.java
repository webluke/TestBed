/*
 * Task: orders-api - JSON REST service for orders with an append-only journal that is replayed on
 * start-up (create, read, list per customer, status workflow new -> paid -> shipped / cancelled).
 * Third-party variant web-spring: Spring Boot 4.2 (Spring MVC on embedded Tomcat) and its Jackson 3
 * instead of com.sun.net.httpserver and a hand-written JSON parser.
 *
 * Approach: a @SpringBootApplication with one @RestController: @PostMapping("/orders"),
 * @GetMapping / @PatchMapping("/orders/{id}"), @GetMapping("/customers/{id}/orders") and
 * @GetMapping("/shutdown"). Request bodies arrive as byte[] and are parsed into Jackson's tree
 * (JsonNode), so the spec's checks run in the spec's order: a number without fraction or exponent
 * is an integral node ("2" yes; "2.0", "2e0", "\"2\"" and true no). Responses and journal lines are
 * records with @JsonProperty names, written by Jackson in component order (the spec's field
 * order). All state and the journal are guarded by one lock: a change takes the id, updates memory,
 * appends its journal line and writes it to the OS (an unbuffered FileOutputStream.write; no fsync)
 * before the response is sent. Unknown paths and other methods (Spring's 405) become 404
 * {"error":"not_found"} in a @RestControllerAdvice.
 *
 * Java notes: bodies are returned as byte[] so Spring sets Content-Length (Spring's streaming
 * Jackson converter switches to chunked encoding above Tomcat's 8 KB buffer). Configuration is in
 * code; classes live in package "bench" for component scanning. /shutdown answers "bye" and starts
 * a thread that closes the context (graceful: the in-flight response finishes) and exits with 0.
 */
package bench;

import com.fasterxml.jackson.annotation.JsonProperty;
import jakarta.servlet.http.HttpServletRequest;
import java.io.FileOutputStream;
import java.io.IOException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.HttpRequestMethodNotSupportedException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.servlet.NoHandlerFoundException;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.DeserializationFeature;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

@SpringBootApplication
public class OrdersApi {
    static final Set<String> STATUSES = Set.of("new", "paid", "shipped", "cancelled");
    static final JsonMapper JSON = JsonMapper.builder().enable(DeserializationFeature.FAIL_ON_TRAILING_TOKENS).build();

    record OrderLine(String sku, int qty) {}

    /** The order as the API shows it: {"id","customer_id","status","lines","total_qty"}. */
    record OrderView(long id, @JsonProperty("customer_id") long customerId, String status, List<OrderLine> lines,
                     @JsonProperty("total_qty") int totalQty) {}

    record CustomerOrders(@JsonProperty("customer_id") long customerId, List<OrderView> orders) {}

    record CreateEntry(String op, OrderView order) {}

    record StatusEntry(String op, long id, String status) {}

    record ErrorBody(String error) {}

    static final class Order {
        final long id, customerId;
        final List<OrderLine> lines;
        final int totalQty;
        String status;

        Order(long id, long customerId, String status, List<OrderLine> lines) {
            this.id = id;
            this.customerId = customerId;
            this.status = status;
            this.lines = lines;
            this.totalQty = lines.stream().mapToInt(OrderLine::qty).sum();
        }

        OrderView view() { return new OrderView(id, customerId, status, lines, totalQty); }
    }

    // State, guarded by LOCK.
    static final Object LOCK = new Object();
    static final Set<Long> customers = new HashSet<>();
    static final List<Order> orders = new ArrayList<>();                 // orders.get(id - 1)
    static final Map<Long, List<Order>> byCustomer = new HashMap<>();    // ascending id
    static FileOutputStream journal;

    public static void main(String[] args) throws IOException {
        for (JsonNode c : JSON.readTree(Path.of(args[1]).toFile()).get("customers")) customers.add(c.get("id").longValue());
        Path journalPath = Path.of(args[2]);
        if (Files.exists(journalPath)) replay(journalPath);
        journal = new FileOutputStream(journalPath.toFile(), true);

        var app = new SpringApplication(OrdersApi.class);
        app.setDefaultProperties(Map.of(
                "server.port", args[0],
                "server.address", "127.0.0.1",
                "spring.main.banner-mode", "off",
                "logging.level.root", "warn",
                "spring.web.resources.add-mappings", "false"));
        app.run(args);
    }

    /** Applies every complete line of the journal (a last line without '\n' is ignored). */
    static void replay(Path path) throws IOException {
        String text = Files.readString(path, StandardCharsets.UTF_8);
        int end = text.lastIndexOf('\n');
        for (String line : text.substring(0, end + 1).split("\n")) {
            if (line.isEmpty()) continue;
            JsonNode entry = JSON.readTree(line);
            if (entry.get("op").stringValue().equals("create")) {
                JsonNode o = entry.get("order");
                var lines = new ArrayList<OrderLine>();
                for (JsonNode l : o.get("lines")) lines.add(new OrderLine(l.get("sku").stringValue(), l.get("qty").intValue()));
                add(new Order(o.get("id").longValue(), o.get("customer_id").longValue(), o.get("status").stringValue(), lines));
            } else {
                orders.get(entry.get("id").intValue() - 1).status = entry.get("status").stringValue();
            }
        }
    }

    static void add(Order order) {
        orders.add(order);
        byCustomer.computeIfAbsent(order.customerId, k -> new ArrayList<>()).add(order);
    }

    /** One journal line, written to the OS before the caller replies (caller holds LOCK). */
    static void append(Object entry) {
        try {
            byte[] json = JSON.writeValueAsBytes(entry);
            byte[] line = new byte[json.length + 1];
            System.arraycopy(json, 0, line, 0, json.length);
            line[json.length] = '\n';
            journal.write(line);
        } catch (IOException e) {
            throw new IllegalStateException("journal write failed", e);
        }
    }

    @RestController
    static class Routes {
        private final ConfigurableApplicationContext context;

        Routes(ConfigurableApplicationContext context) { this.context = context; }

        // POST /orders: checks in the spec's order, the first failure decides the answer.
        @PostMapping("/orders")
        ResponseEntity<byte[]> create(@RequestBody(required = false) byte[] body) {
            JsonNode root = parse(body);
            if (root == null || !root.isObject() || !isInteger(root.get("customer_id")) || root.get("lines") == null
                    || !root.get("lines").isArray())
                return error(HttpStatus.BAD_REQUEST, "bad_request");
            JsonNode lines = root.get("lines");
            for (JsonNode l : lines) {
                if (!l.isObject() || l.get("sku") == null || !l.get("sku").isString() || !isInteger(l.get("qty")))
                    return error(HttpStatus.BAD_REQUEST, "bad_request");
            }
            JsonNode cidNode = root.get("customer_id");
            if (!cidNode.canConvertToLong() || !customers.contains(cidNode.longValue()))
                return error(HttpStatus.UNPROCESSABLE_CONTENT, "unknown_customer");
            if (lines.isEmpty() || lines.size() > 50) return error(HttpStatus.UNPROCESSABLE_CONTENT, "invalid_lines");
            var orderLines = new ArrayList<OrderLine>();
            for (JsonNode l : lines) {
                String sku = l.get("sku").stringValue();
                if (!isSku(sku)) return error(HttpStatus.UNPROCESSABLE_CONTENT, "invalid_sku");
                JsonNode qty = l.get("qty");
                if (!qty.canConvertToInt() || qty.intValue() < 1 || qty.intValue() > 999)
                    return error(HttpStatus.UNPROCESSABLE_CONTENT, "invalid_qty");
                orderLines.add(new OrderLine(sku, qty.intValue()));
            }
            OrderView view;
            synchronized (LOCK) {
                var order = new Order(orders.size() + 1, cidNode.longValue(), "new", orderLines);
                add(order);
                view = order.view();
                append(new CreateEntry("create", view));
            }
            return ResponseEntity.status(HttpStatus.CREATED).location(URI.create("/orders/" + view.id()))
                    .contentType(MediaType.APPLICATION_JSON).body(JSON.writeValueAsBytes(view));
        }

        @GetMapping("/orders/{id}")
        ResponseEntity<byte[]> get(@PathVariable String id) {
            Long n = digits(id);
            OrderView view = null;
            synchronized (LOCK) {
                if (n != null && n >= 1 && n <= orders.size()) view = orders.get(n.intValue() - 1).view();
            }
            return view == null ? error(HttpStatus.NOT_FOUND, "not_found") : json(HttpStatus.OK, view);
        }

        // PATCH /orders/<id>: unknown order (404) before the body (400), then the transition (409).
        @PatchMapping("/orders/{id}")
        ResponseEntity<byte[]> patch(@PathVariable String id, @RequestBody(required = false) byte[] body) {
            Long n = digits(id);
            synchronized (LOCK) {
                if (n == null || n < 1 || n > orders.size()) return error(HttpStatus.NOT_FOUND, "not_found");
            }
            JsonNode root = parse(body);
            JsonNode statusNode = root != null && root.isObject() ? root.get("status") : null;
            if (statusNode == null || !statusNode.isString() || !STATUSES.contains(statusNode.stringValue()))
                return error(HttpStatus.BAD_REQUEST, "bad_request");
            String status = statusNode.stringValue();
            OrderView view = null;
            synchronized (LOCK) {
                Order order = orders.get(n.intValue() - 1);
                String from = order.status;
                boolean allowed = (from.equals("new") && (status.equals("paid") || status.equals("cancelled")))
                                  || (from.equals("paid") && status.equals("shipped"));
                if (allowed) {
                    order.status = status;
                    append(new StatusEntry("status", order.id, status));
                    view = order.view();
                }
            }
            return view == null ? error(HttpStatus.CONFLICT, "invalid_transition") : json(HttpStatus.OK, view);
        }

        // GET /customers/<id>/orders?limit=N: unknown customer (404) before a bad limit (400).
        @GetMapping("/customers/{id}/orders")
        ResponseEntity<byte[]> list(@PathVariable String id, HttpServletRequest request) {
            Long cid = digits(id);
            if (cid == null || !customers.contains(cid)) return error(HttpStatus.NOT_FOUND, "not_found");
            String[] values = request.getParameterValues("limit");             // the last "limit" wins
            Long limit = digits(values == null ? "10" : values[values.length - 1]);
            if (limit == null || limit < 1 || limit > 100) return error(HttpStatus.BAD_REQUEST, "bad_request");
            var views = new ArrayList<OrderView>();
            synchronized (LOCK) {
                List<Order> list = byCustomer.getOrDefault(cid, List.of());
                for (int i = list.size() - 1; i >= 0 && views.size() < limit; i--) views.add(list.get(i).view());   // highest id first
            }
            return json(HttpStatus.OK, new CustomerOrders(cid, views));
        }

        @GetMapping("/shutdown")
        ResponseEntity<String> shutdown() {
            Thread.ofPlatform().start(() -> {
                int code = SpringApplication.exit(context);
                try {
                    journal.close();
                } catch (IOException ignored) {
                    // exiting anyway; every line was already written
                }
                System.exit(code);
            });
            return ResponseEntity.ok().contentType(MediaType.TEXT_PLAIN).body("bye");
        }
    }

    /** Unknown paths and other methods: 404 {"error":"not_found"} (Spring's own answers would be 404 / 405). */
    @RestControllerAdvice
    static class NotFound {
        @ExceptionHandler({NoHandlerFoundException.class, HttpRequestMethodNotSupportedException.class})
        ResponseEntity<byte[]> notFound() { return error(HttpStatus.NOT_FOUND, "not_found"); }
    }

    static ResponseEntity<byte[]> json(HttpStatus status, Object body) {
        return ResponseEntity.status(status).contentType(MediaType.APPLICATION_JSON).body(JSON.writeValueAsBytes(body));
    }

    static ResponseEntity<byte[]> error(HttpStatus status, String code) {
        return json(status, new ErrorBody(code));
    }

    /** The request body as a JSON tree, or null if it is missing or not valid JSON. */
    static JsonNode parse(byte[] body) {
        if (body == null || body.length == 0) return null;
        try {
            return JSON.readTree(body);
        } catch (JacksonException e) {
            return null;
        }
    }

    /** A JSON number written without fraction or exponent. */
    static boolean isInteger(JsonNode v) {
        return v != null && v.isIntegralNumber();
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
}
