/*
 * Task: http - minimal HTTP server.
 * Third-party variant web-quarkus: Quarkus 4.0 with Quarkus REST (Jakarta REST resources on
 * Vert.x) instead of the JDK's com.sun.net.httpserver.
 *
 * Approach: a @QuarkusMain class sets the port and host as system properties (Quarkus reads them
 * as runtime configuration) and starts Quarkus; one @Path resource class has @GET methods for "/",
 * "/json" and "/shutdown". /json writes records with the application's Jackson ObjectMapper
 * (record component order = the spec's field order, compact output) and returns the bytes: an
 * entity Quarkus REST serializes itself is streamed, and above its buffer size it goes chunked
 * without a Content-Length. Unknown paths
 * (NotFoundException) and other methods (NotAllowedException, Jakarta REST's 405) are mapped to
 * the plain-text 404 by an exception mapper. /shutdown answers "bye" and registers an end handler
 * on the Vert.x response: when the response has been written, Quarkus.asyncExit() stops the app,
 * waitForExit() returns in run(), and the process exits with 0.
 * The build goes through Quarkus's Maven plugin (build-time augmentation): see pom.xml.
 */
package bench;

import io.quarkus.runtime.Quarkus;
import io.quarkus.runtime.QuarkusApplication;
import io.quarkus.runtime.annotations.QuarkusMain;
import io.vertx.core.http.HttpServerResponse;
import jakarta.inject.Inject;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.NotAllowedException;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.DefaultValue;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;
import java.util.ArrayList;
import java.util.List;
import tools.jackson.databind.ObjectMapper;

@QuarkusMain
public class Http implements QuarkusApplication {
    public static void main(String[] args) {
        System.setProperty("quarkus.http.port", args[0]);
        System.setProperty("quarkus.http.host", "127.0.0.1");
        System.setProperty("quarkus.banner.enabled", "false");
        System.setProperty("quarkus.log.level", "WARN");
        Quarkus.run(Http.class, args);
    }

    @Override
    public int run(String... args) {
        Quarkus.waitForExit();
        return 0;
    }

    public record Item(int id, long sq) {}

    public record Reply(int n, long sum, List<Item> items) {}

    @Path("/")
    public static class Routes {
        @Inject
        ObjectMapper mapper;

        @GET
        @Produces(MediaType.TEXT_PLAIN)
        public String hello() {
            return "Hello, World!";
        }

        @GET
        @Path("json")
        @Produces(MediaType.APPLICATION_JSON)
        public byte[] json(@QueryParam("n") @DefaultValue("0") int n) {
            List<Item> items = new ArrayList<>(n);
            long sum = 0;
            for (int i = 0; i < n; i++) {
                items.add(new Item(i, (long) i * i));
                sum += (long) i * i;
            }
            return mapper.writeValueAsBytes(new Reply(n, sum, items));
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
            return Response.status(404).type(MediaType.TEXT_PLAIN).entity("Not Found").build();
        }
    }
}
