/*
 * Task: http - minimal HTTP server.
 * Third-party variant web-spring: Spring Boot 4.2 (Spring MVC on embedded Tomcat) instead of the
 * JDK's com.sun.net.httpserver.
 *
 * Approach: a @SpringBootApplication with one @RestController: @GetMapping methods for "/", "/json"
 * and "/shutdown". /json serializes records (Reply, Item) with the JsonMapper (Jackson 3) that
 * Spring Boot configures; Jackson writes record components in declaration order, which is exactly
 * the spec's byte sequence. The body is returned as byte[] so Spring sets Content-Length: a body
 * streamed by Spring's Jackson converter is sent chunked once it outgrows Tomcat's 8 KB buffer. Anything else is 404 "Not Found":
 * static resource mappings are off (spring.web.resources.add-mappings=false), so an unknown path
 * raises NoHandlerFoundException, and a @RestControllerAdvice turns it (and a wrong method, which
 * Spring would answer with 405) into the plain-text 404.
 *
 * Java notes: Spring Boot is configured in code (setDefaultProperties: port, 127.0.0.1, no banner,
 * WARN logging), so there is no application.properties. The classes live in package "bench"
 * because component scanning of the default package would scan every jar on the classpath.
 * /shutdown answers "bye" and starts a thread that closes the Spring context (Tomcat's graceful
 * shutdown lets the in-flight /shutdown response finish first) and exits with status 0.
 */
package bench;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.HttpRequestMethodNotSupportedException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.servlet.NoHandlerFoundException;
import tools.jackson.databind.json.JsonMapper;

@SpringBootApplication
public class Http {
    public static void main(String[] args) {
        var app = new SpringApplication(Http.class);
        app.setDefaultProperties(Map.of(
                "server.port", args[0],
                "server.address", "127.0.0.1",
                "spring.main.banner-mode", "off",
                "logging.level.root", "warn",
                "spring.web.resources.add-mappings", "false"));
        app.run(args);
    }

    record Item(int id, long sq) {}

    record Reply(int n, long sum, List<Item> items) {}

    @RestController
    static class Routes {
        private final ConfigurableApplicationContext context;
        private final JsonMapper json;

        Routes(ConfigurableApplicationContext context, JsonMapper json) {
            this.context = context;
            this.json = json;
        }

        @GetMapping("/")
        ResponseEntity<String> hello() {
            return ResponseEntity.ok().contentType(MediaType.TEXT_PLAIN).body("Hello, World!");
        }

        @GetMapping("/json")
        ResponseEntity<byte[]> json(@RequestParam(defaultValue = "0") int n) {
            var items = new ArrayList<Item>(n);
            long sum = 0;
            for (int i = 0; i < n; i++) {
                items.add(new Item(i, (long) i * i));
                sum += (long) i * i;
            }
            return ResponseEntity.ok().contentType(MediaType.APPLICATION_JSON).body(json.writeValueAsBytes(new Reply(n, sum, items)));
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
        ResponseEntity<String> notFound() {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).contentType(MediaType.TEXT_PLAIN).body("Not Found");
        }
    }
}
