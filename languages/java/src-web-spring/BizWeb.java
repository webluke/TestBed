/*
 * Task: biz-web - server-rendered customer records web app: a paged list, an edit form, form posts
 * with validation, 303 after a save, 422 with the error list after a failed one.
 * Third-party variant web-spring: Spring Boot 4.2 (Spring MVC on embedded Tomcat) instead of the
 * JDK's com.sun.net.httpserver.
 *
 * Approach: a @SpringBootApplication with one @RestController. @GetMapping("/"),
 * @GetMapping("/customers/{id}/edit"), @PostMapping("/customers/{id}") and @GetMapping("/shutdown")
 * route by exact path and method (Spring MVC matches no trailing slash and is case-sensitive);
 * anything else, including a known path with another method (Spring's 405), is turned into the
 * spec's plain-text 404 by a @RestControllerAdvice. Query and form values come from the servlet
 * request (Tomcat decodes the urlencoded body as UTF-8: '+' -> space, %XX -> bytes); for a repeated
 * key the last of getParameterValues wins. Pages are built with a StringBuilder (the markup is the
 * stdlib row's) and every value goes through Spring's HtmlUtils.htmlEscape(s, "UTF-8"), which only
 * escapes & < > " ' and leaves the rest as UTF-8 text. The customers file is read with Spring
 * Boot's JsonMapper (Jackson 3). Customers are immutable records in an AtomicReferenceArray
 * indexed by id - 1: a save replaces one element, so pages render without a lock.
 *
 * Java notes: String bodies go through StringHttpMessageConverter, which sets Content-Length; the
 * 303 has no body and Tomcat sends Content-Length: 0. Configuration is in code (no
 * application.properties); classes live in package "bench" for component scanning. /shutdown
 * answers "bye" and starts a thread that closes the context (Tomcat's graceful shutdown lets the
 * in-flight response finish) and exits with status 0.
 */
package bench;

import jakarta.servlet.http.HttpServletRequest;
import java.net.URI;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReferenceArray;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.HttpRequestMethodNotSupportedException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.servlet.NoHandlerFoundException;
import org.springframework.web.util.HtmlUtils;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

@SpringBootApplication
public class BizWeb {
    static final int PAGE_SIZE = 50;
    static final MediaType HTML = MediaType.parseMediaType("text/html; charset=utf-8");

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
        JsonNode list = JsonMapper.shared().readTree(Path.of(args[1]).toFile()).get("customers");
        customers = new AtomicReferenceArray<>(list.size());
        for (int i = 0; i < list.size(); i++) {
            JsonNode c = list.get(i);
            customers.set(i, new Customer(c.get("id").intValue(), c.get("name").stringValue(), c.get("email").stringValue(),
                    c.get("phone").stringValue(), c.get("credit_limit").intValue(), c.get("active").booleanValue(),
                    c.get("notes").stringValue()));
        }
        pages = (customers.length() + PAGE_SIZE - 1) / PAGE_SIZE;

        var app = new SpringApplication(BizWeb.class);
        app.setDefaultProperties(Map.of(
                "server.port", args[0],
                "server.address", "127.0.0.1",
                "spring.main.banner-mode", "off",
                "logging.level.root", "warn",
                "spring.web.resources.add-mappings", "false"));
        app.run(args);
    }

    @RestController
    static class Routes {
        private final ConfigurableApplicationContext context;

        Routes(ConfigurableApplicationContext context) { this.context = context; }

        @GetMapping("/")
        ResponseEntity<String> list(HttpServletRequest request) {
            String text = last(request, "page");
            Long page = digits(text == null ? "1" : text);
            if (page == null || page < 1 || page > pages) return notFound();
            return html(HttpStatus.OK, listPage(page.intValue()));
        }

        @GetMapping("/customers/{id}/edit")
        ResponseEntity<String> edit(@PathVariable String id, HttpServletRequest request) {
            Customer c = find(id);
            if (c == null) return notFound();
            return html(HttpStatus.OK, editPage(c.id(), FormValues.of(c), "1".equals(last(request, "saved")), List.of()));
        }

        @PostMapping("/customers/{id}")
        ResponseEntity<String> save(@PathVariable String id, HttpServletRequest request) {
            Customer current = find(id);
            if (current == null) return notFound();
            var v = new FormValues(field(request, "name"), field(request, "email"), field(request, "phone"),
                    field(request, "credit_limit"), last(request, "active") != null, field(request, "notes"));
            List<String> errors = validate(v);
            if (!errors.isEmpty()) return html(HttpStatus.UNPROCESSABLE_CONTENT, editPage(current.id(), v, false, errors));
            customers.set(current.id() - 1, new Customer(current.id(), v.name(), v.email(), v.phone(),
                    Integer.parseInt(v.creditLimit()), v.active(), v.notes()));
            return ResponseEntity.status(HttpStatus.SEE_OTHER).location(URI.create("/customers/" + current.id() + "/edit?saved=1")).build();
        }

        @GetMapping("/shutdown")
        ResponseEntity<String> shutdown() {
            Thread.ofPlatform().start(() -> System.exit(SpringApplication.exit(context)));
            return ResponseEntity.ok().contentType(MediaType.TEXT_PLAIN).body("bye");
        }
    }

    /** Unknown paths and wrong methods: 404 "Not Found" (Spring's own answers would be 404 JSON / 405). */
    @RestControllerAdvice
    static class NotFound {
        @ExceptionHandler({NoHandlerFoundException.class, HttpRequestMethodNotSupportedException.class})
        ResponseEntity<String> notFound() { return BizWeb.notFound(); }
    }

    static ResponseEntity<String> html(HttpStatus status, String page) {
        return ResponseEntity.status(status).contentType(HTML).body(page);
    }

    static ResponseEntity<String> notFound() {
        return ResponseEntity.status(HttpStatus.NOT_FOUND).contentType(MediaType.TEXT_PLAIN).body("Not Found");
    }

    /** The last value of a query or form key (a repeated key: the last one wins), or null. */
    static String last(HttpServletRequest request, String key) {
        String[] values = request.getParameterValues(key);
        return values == null ? null : values[values.length - 1];
    }

    /** A text field of the form: missing is the empty string. */
    static String field(HttpServletRequest request, String key) {
        String v = last(request, key);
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
        return HtmlUtils.htmlEscape(s, "UTF-8");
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
