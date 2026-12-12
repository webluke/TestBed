/*
 * Task: orders-api - JSON REST service for orders with an append-only journal that is replayed on
 * start-up (create, read, list per customer, status workflow new -> paid -> shipped / cancelled).
 * Third-party variant web-quarkus: Quarkus 4.0 with Quarkus REST (Jakarta REST resources on
 * Vert.x) and Jackson 3 instead of com.sun.net.httpserver and a hand-written JSON parser.
 *
 * Approach: the @QuarkusMain class loads the customers, replays the journal, sets the port and host
 * as system properties and starts Quarkus. One @Path resource class has @POST "orders",
 * @GET / @PATCH "orders/{id}", @GET "customers/{id}/orders" and @GET "shutdown". Request bodies
 * arrive as byte[] and are parsed into Jackson's tree (JsonNode), so the spec's checks run in the
 * spec's order: a number without fraction or exponent is an integral node ("2" yes; "2.0", "2e0",
 * "\"2\"" and true no). Responses and journal lines are records written by Jackson in the spec's
 * field order and returned as bytes (so Quarkus REST sends a Content-Length). One lock guards the
 * state and the journal (Quarkus runs handlers on several worker threads): a change takes the id,
 * updates memory, appends its journal line and writes it to the OS (an unbuffered
 * FileOutputStream.write; no fsync) before the response is sent. Unknown paths and other methods
 * are mapped to 404 {"error":"not_found"} by an ExceptionMapper. The Location header is set as a
 * plain string (ResponseBuilder.location() would make it absolute). /shutdown answers "bye" and
 * exits once the response has been written; run() then closes the journal.
 * The build goes through Quarkus's Maven plugin (build-time augmentation): see pom.xml.
 */
package bench;

import com.fasterxml.jackson.annotation.JsonProperty;
import io.quarkus.runtime.Quarkus;
import io.quarkus.runtime.QuarkusApplication;
import io.quarkus.runtime.annotations.QuarkusMain;
import io.vertx.core.http.HttpServerResponse;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.NotAllowedException;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.PATCH;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.DeserializationFeature;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

@QuarkusMain
public class OrdersApi implements QuarkusApplication {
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
        for (JsonNode c : JSON.readTree(java.nio.file.Path.of(args[1]).toFile()).get("customers")) customers.add(c.get("id").longValue());
        java.nio.file.Path journalPath = java.nio.file.Path.of(args[2]);
        if (Files.exists(journalPath)) replay(journalPath);
        journal = new FileOutputStream(journalPath.toFile(), true);

        System.setProperty("quarkus.http.port", args[0]);
        System.setProperty("quarkus.http.host", "127.0.0.1");
        System.setProperty("quarkus.banner.enabled", "false");
        System.setProperty("quarkus.log.level", "WARN");
        Quarkus.run(OrdersApi.class, args);
    }

    @Override
    public int run(String... args) throws IOException {
        Quarkus.waitForExit();
        journal.close();
        return 0;
    }

    /** Applies every complete line of the journal (a last line without '\n' is ignored). */
    static void replay(java.nio.file.Path path) throws IOException {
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

    @Path("/")
    @Produces(MediaType.APPLICATION_JSON)
    public static class Routes {
        // POST /orders: checks in the spec's order, the first failure decides the answer.
        @POST
        @Path("orders")
        public Response create(byte[] body) {
            JsonNode root = parse(body);
            if (root == null || !root.isObject() || !isInteger(root.get("customer_id")) || root.get("lines") == null
                    || !root.get("lines").isArray())
                return error(400, "bad_request");
            JsonNode lines = root.get("lines");
            for (JsonNode l : lines) {
                if (!l.isObject() || l.get("sku") == null || !l.get("sku").isString() || !isInteger(l.get("qty")))
                    return error(400, "bad_request");
            }
            JsonNode cidNode = root.get("customer_id");
            if (!cidNode.canConvertToLong() || !customers.contains(cidNode.longValue()))
                return error(422, "unknown_customer");
            if (lines.isEmpty() || lines.size() > 50) return error(422, "invalid_lines");
            var orderLines = new ArrayList<OrderLine>();
            for (JsonNode l : lines) {
                String sku = l.get("sku").stringValue();
                if (!isSku(sku)) return error(422, "invalid_sku");
                JsonNode qty = l.get("qty");
                if (!qty.canConvertToInt() || qty.intValue() < 1 || qty.intValue() > 999)
                    return error(422, "invalid_qty");
                orderLines.add(new OrderLine(sku, qty.intValue()));
            }
            OrderView view;
            synchronized (LOCK) {
                var order = new Order(orders.size() + 1, cidNode.longValue(), "new", orderLines);
                add(order);
                view = order.view();
                append(new CreateEntry("create", view));
            }
            return Response.status(201).header("Location", "/orders/" + view.id())
                    .type(MediaType.APPLICATION_JSON).entity(JSON.writeValueAsBytes(view)).build();
        }

        @GET
        @Path("orders/{id}")
        public Response get(@PathParam("id") String id) {
            Long n = digits(id);
            OrderView view = null;
            synchronized (LOCK) {
                if (n != null && n >= 1 && n <= orders.size()) view = orders.get(n.intValue() - 1).view();
            }
            return view == null ? error(404, "not_found") : json(200, view);
        }

        // PATCH /orders/<id>: unknown order (404) before the body (400), then the transition (409).
        @PATCH
        @Path("orders/{id}")
        public Response patch(@PathParam("id") String id, byte[] body) {
            Long n = digits(id);
            synchronized (LOCK) {
                if (n == null || n < 1 || n > orders.size()) return error(404, "not_found");
            }
            JsonNode root = parse(body);
            JsonNode statusNode = root != null && root.isObject() ? root.get("status") : null;
            if (statusNode == null || !statusNode.isString() || !STATUSES.contains(statusNode.stringValue()))
                return error(400, "bad_request");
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
            return view == null ? error(409, "invalid_transition") : json(200, view);
        }

        // GET /customers/<id>/orders?limit=N: unknown customer (404) before a bad limit (400).
        @GET
        @Path("customers/{id}/orders")
        public Response list(@PathParam("id") String id, @Context UriInfo uri) {
            Long cid = digits(id);
            if (cid == null || !customers.contains(cid)) return error(404, "not_found");
            List<String> values = uri.getQueryParameters().get("limit");        // the last "limit" wins
            Long limit = digits(values == null || values.isEmpty() ? "10" : values.get(values.size() - 1));
            if (limit == null || limit < 1 || limit > 100) return error(400, "bad_request");
            var views = new ArrayList<OrderView>();
            synchronized (LOCK) {
                List<Order> list = byCustomer.getOrDefault(cid, List.of());
                for (int i = list.size() - 1; i >= 0 && views.size() < limit; i--) views.add(list.get(i).view());   // highest id first
            }
            return json(200, new CustomerOrders(cid, views));
        }

        @GET
        @Path("shutdown")
        @Produces(MediaType.TEXT_PLAIN)
        public String shutdown(@Context HttpServerResponse response) {
            response.endHandler(v -> Quarkus.asyncExit(0));
            return "bye";
        }
    }

    /** Unknown paths and other methods: 404 {"error":"not_found"} (Jakarta REST would answer 404 / 405). */
    @Provider
    public static class NotFound implements ExceptionMapper<RuntimeException> {
        @Override
        public Response toResponse(RuntimeException e) {
            if (!(e instanceof NotFoundException || e instanceof NotAllowedException)) throw e;
            return error(404, "not_found");
        }
    }

    static Response json(int status, Object body) {
        return Response.status(status).type(MediaType.APPLICATION_JSON).entity(JSON.writeValueAsBytes(body)).build();
    }

    static Response error(int status, String code) {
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
