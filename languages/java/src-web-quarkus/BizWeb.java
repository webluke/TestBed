/*
 * Task: biz-web - server-rendered customer records web app: a paged list, an edit form, form posts
 * with validation, 303 after a save, 422 with the error list after a failed one.
 * Third-party variant web-quarkus: Quarkus 4.0 with Quarkus REST (Jakarta REST resources on
 * Vert.x) instead of the JDK's com.sun.net.httpserver.
 *
 * Approach: the @QuarkusMain class reads the customers file (Jackson 3, Quarkus's JSON library),
 * sets the port and host as system properties and starts Quarkus. One @Path resource class has
 * @GET "/", @GET "customers/{id}/edit", @POST "customers/{id}" and @GET "shutdown". Query values
 * come from UriInfo and the urlencoded form arrives as a MultivaluedMap (decoded as UTF-8); for a
 * repeated key the last value wins. Pages are built with a StringBuilder (the stdlib row's markup)
 * and every value goes through esc() (& < > " ' only); they are returned as bytes so Quarkus REST
 * sends a Content-Length (a larger String entity would be streamed in chunks). The 303 sets the
 * Location header as a plain string: Response.seeOther() would make it absolute. Customers are
 * immutable records in an AtomicReferenceArray indexed by id - 1, so pages render without a lock
 * while Quarkus runs requests on several worker threads. Unknown paths and other methods are mapped
 * to the plain-text 404 by an ExceptionMapper. /shutdown answers "bye" and exits once the response
 * has been written (an end handler on the Vert.x response calls Quarkus.asyncExit).
 * The build goes through Quarkus's Maven plugin (build-time augmentation): see pom.xml.
 */
package bench;

import io.quarkus.runtime.Quarkus;
import io.quarkus.runtime.QuarkusApplication;
import io.quarkus.runtime.annotations.QuarkusMain;
import io.vertx.core.http.HttpServerResponse;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.NotAllowedException;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.MultivaluedMap;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicReferenceArray;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

@QuarkusMain
public class BizWeb implements QuarkusApplication {
    static final int PAGE_SIZE = 50;
    static final String HTML = "text/html; charset=utf-8";

    record Customer(int id, String name, String email, String phone, int creditLimit, boolean active, String notes) {}

    /** The six editable values as text, as shown in (or submitted from) the edit form. */
    record FormValues(String name, String email, String phone, String creditLimit, boolean active, String notes) {
        static FormValues of(Customer c) {
            return new FormValues(c.name(), c.email(), c.phone(), Integer.toString(c.creditLimit()), c.active(), c.notes());
        }
    }

    static AtomicReferenceArray<Customer> customers;
    static int pages;

    public static void main(String[] args) {
        JsonNode list = JsonMapper.shared().readTree(java.nio.file.Path.of(args[1]).toFile()).get("customers");
        customers = new AtomicReferenceArray<>(list.size());
        for (int i = 0; i < list.size(); i++) {
            JsonNode c = list.get(i);
            customers.set(i, new Customer(c.get("id").intValue(), c.get("name").stringValue(), c.get("email").stringValue(),
                    c.get("phone").stringValue(), c.get("credit_limit").intValue(), c.get("active").booleanValue(),
                    c.get("notes").stringValue()));
        }
        pages = (customers.length() + PAGE_SIZE - 1) / PAGE_SIZE;

        System.setProperty("quarkus.http.port", args[0]);
        System.setProperty("quarkus.http.host", "127.0.0.1");
        System.setProperty("quarkus.banner.enabled", "false");
        System.setProperty("quarkus.log.level", "WARN");
        Quarkus.run(BizWeb.class, args);
    }

    @Override
    public int run(String... args) {
        Quarkus.waitForExit();
        return 0;
    }

    @Path("/")
    public static class Routes {
        @GET
        public Response list(@Context UriInfo uri) {
            String text = last(uri.getQueryParameters(), "page");
            Long page = digits(text == null ? "1" : text);
            if (page == null || page < 1 || page > pages) return notFound();
            return html(200, listPage(page.intValue()));
        }

        @GET
        @Path("customers/{id}/edit")
        public Response edit(@PathParam("id") String id, @Context UriInfo uri) {
            Customer c = find(id);
            if (c == null) return notFound();
            return html(200, editPage(c.id(), FormValues.of(c), "1".equals(last(uri.getQueryParameters(), "saved")), List.of()));
        }

        @POST
        @Path("customers/{id}")
        @Consumes(MediaType.APPLICATION_FORM_URLENCODED)
        public Response save(@PathParam("id") String id, MultivaluedMap<String, String> form) {
            Customer current = find(id);
            if (current == null) return notFound();
            var v = new FormValues(field(form, "name"), field(form, "email"), field(form, "phone"),
                    field(form, "credit_limit"), last(form, "active") != null, field(form, "notes"));
            List<String> errors = validate(v);
            if (!errors.isEmpty()) return html(422, editPage(current.id(), v, false, errors));
            customers.set(current.id() - 1, new Customer(current.id(), v.name(), v.email(), v.phone(),
                    Integer.parseInt(v.creditLimit()), v.active(), v.notes()));
            return Response.status(303).header("Location", "/customers/" + current.id() + "/edit?saved=1").build();
        }

        @GET
        @Path("shutdown")
        @Produces(MediaType.TEXT_PLAIN)
        public String shutdown(@Context HttpServerResponse response) {
            response.endHandler(v -> Quarkus.asyncExit(0));
            return "bye";
        }
    }

    /** Unknown paths and other methods: 404 "Not Found" (Jakarta REST would answer 404 / 405). */
    @Provider
    public static class NotFound implements ExceptionMapper<RuntimeException> {
        @Override
        public Response toResponse(RuntimeException e) {
            if (!(e instanceof NotFoundException || e instanceof NotAllowedException)) throw e;
            return notFound();
        }
    }

    static Response html(int status, String page) {
        return Response.status(status).type(HTML).entity(page.getBytes(StandardCharsets.UTF_8)).build();
    }

    static Response notFound() {
        return Response.status(404).type(MediaType.TEXT_PLAIN).entity("Not Found").build();
    }

    /** The last value of a query or form key (a repeated key: the last one wins), or null. */
    static String last(MultivaluedMap<String, String> map, String key) {
        List<String> values = map.get(key);
        return values == null || values.isEmpty() ? null : values.get(values.size() - 1);
    }

    /** A text field of the form: missing is the empty string. */
    static String field(MultivaluedMap<String, String> map, String key) {
        String v = last(map, key);
        return v == null ? "" : v;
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

    /** HTML escaping for text and attribute values: & < > " ' only (the page is UTF-8). */
    static String esc(String s) {
        var sb = new StringBuilder(s.length() + 16);
        for (int i = 0; i < s.length(); i++) {
            char ch = s.charAt(i);
            switch (ch) {
                case '&' -> sb.append("&amp;");
                case '<' -> sb.append("&lt;");
                case '>' -> sb.append("&gt;");
                case '"' -> sb.append("&quot;");
                case '\'' -> sb.append("&#39;");
                default -> sb.append(ch);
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
}
