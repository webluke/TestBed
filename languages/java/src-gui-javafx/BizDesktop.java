/*
 * Task: biz-desktop - a customer records desktop client: load the customers from the records
 * server, show them in a list and an edit form, validate and save two edits (customer A over the
 * HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then
 * read the widgets back and print them.
 * Third-party variant gui-javafx: OpenJFX 27 (javafx.controls) instead of Swing. The HTTP code
 * (java.net.http.HttpClient for A, a raw socket for B), the JSON code and the flow are the stdlib
 * row's.
 *
 * Approach: a Stage "Customers" with an 800x600 scene: a BorderPane with a ListView on the left
 * (its items an ObservableList of "<id> <name>") and a GridPane form on the right (a Label for the
 * id, TextFields, a CheckBox, a multi-line TextArea for the notes, a Save button). The scripted
 * flow runs on the main thread and touches the controls only on the JavaFX application thread
 * (fx(...)); the network calls stay off it. Every value is set into its control and read back from
 * it before it is validated and saved. The Save button saves the selected customer with HttpClient
 * (the scripted flow calls the save functions directly).
 *
 * JavaFX notes: Platform.startup starts the toolkit without an Application subclass. "Painted" is
 * the second animation pulse after show(): JavaFX renders a pulse's frame before it starts the next
 * one. TextArea keeps "\n" and tabs as they are (TextField would drop them, but only the notes
 * contain any). java.net.http.HttpClient is pinned to HTTP/1.1 (its default HTTP/2 would add an
 * h2c Upgrade header on plain http). System.out uses the platform encoding on Windows, so the
 * report is written as UTF-8 bytes.
 */
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import javafx.animation.AnimationTimer;
import javafx.animation.PauseTransition;
import javafx.application.Platform;
import javafx.collections.ObservableList;
import javafx.geometry.Insets;
import javafx.scene.Scene;
import javafx.scene.control.Button;
import javafx.scene.control.CheckBox;
import javafx.scene.control.Label;
import javafx.scene.control.ListView;
import javafx.scene.control.TextArea;
import javafx.scene.control.TextField;
import javafx.scene.layout.BorderPane;
import javafx.scene.layout.ColumnConstraints;
import javafx.scene.layout.GridPane;
import javafx.scene.layout.Region;
import javafx.scene.layout.Priority;
import javafx.stage.Stage;
import javafx.util.Duration;

public class BizDesktop {
    record Customer(int id, String name, String email, String phone, int creditLimit, boolean active, String notes) {}

    /** The id label and the six form values as read from the widgets (credit limit as text). */
    record FormValues(int id, String name, String email, String phone, String creditLimit, boolean active, String notes) {}

    static int port;
    static final HttpClient http = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).build();

    // Controls (created and used on the JavaFX application thread only).
    static Stage stage;
    static ObservableList<String> model;
    static ListView<String> list;
    static Label idLabel;
    static TextField nameBox, emailBox, phoneBox, creditBox;
    static CheckBox activeBox;
    static TextArea notesBox;

    public static void main(String[] args) throws Exception {
        port = Integer.parseInt(args[0]);
        var edits = (Map<?, ?>) Json.parse(Files.readString(Path.of(args[1]), StandardCharsets.UTF_8));

        // 1. Load the customers with the HTTP client API.
        var get = HttpRequest.newBuilder(url("/customers")).GET().build();
        String body = http.send(get, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8)).body();
        var customers = new ArrayList<Customer>();
        for (Object c : (List<?>) ((Map<?, ?>) Json.parse(body)).get("customers")) customers.add(toCustomer((Map<?, ?>) c));

        // 2. The window, shown and painted.
        Platform.startup(() -> {});
        onFx(() -> {
            buildWindow();
            model.addAll(customers.stream().map(c -> c.id() + " " + c.name()).toList());
            stage.show();
            return null;
        });
        waitForPaint();

        // 3. Customer A over the HTTP client API.
        var a = (Map<?, ?>) edits.get("a");
        int aId = ((Long) a.get("id")).intValue();
        List<String> aErrors = onFx(() -> {
            select(aId);
            fill(customers.get(aId - 1));
            setFields((Map<?, ?>) a.get("invalid"));
            return validate(readForm());
        });
        FormValues aValues = onFx(() -> {
            setFields((Map<?, ?>) a.get("valid"));
            return readForm();
        });
        if (!validate(aValues).isEmpty()) throw new IllegalStateException("A's valid edit does not validate");
        int aStatus = saveWithHttpClient(aValues);
        onFx(() -> model.set(aId - 1, aId + " " + aValues.name()));

        // 4. Customer B over a raw TCP socket.
        var b = (Map<?, ?>) edits.get("b");
        int bId = ((Long) b.get("id")).intValue();
        onFx(() -> select(bId));
        var loaded = rawRequest("GET", "/customers/" + bId, null);
        Customer bRecord = toCustomer((Map<?, ?>) Json.parse(new String(loaded.body(), StandardCharsets.UTF_8)));
        FormValues bValues = onFx(() -> {
            fill(bRecord);
            setFields((Map<?, ?>) b.get("valid"));
            return readForm();
        });
        if (!validate(bValues).isEmpty()) throw new IllegalStateException("B's valid edit does not validate");
        int bStatus = rawRequest("PUT", "/customers/" + bId, canonicalJson(bValues).getBytes(StandardCharsets.UTF_8)).status();
        onFx(() -> model.set(bId - 1, bId + " " + bValues.name()));

        // 5. Read back from the widgets.
        waitForPaint();
        String report = onFx(() -> {
            FormValues f = readForm();
            return "window=" + esc(stage.getTitle()) + "\ncustomers=" + list.getItems().size()
                    + "\na.id=" + aId + "\na.errors=" + String.join(",", aErrors) + "\na.status=" + aStatus
                    + "\nb.id=" + bId + "\nb.status=" + bStatus
                    + "\nlist.a=" + esc(list.getItems().get(aId - 1)) + "\nlist.b=" + esc(list.getItems().get(bId - 1))
                    + "\nform.id=" + esc(idLabel.getText()) + "\nform.name=" + esc(f.name()) + "\nform.email=" + esc(f.email())
                    + "\nform.phone=" + esc(f.phone()) + "\nform.credit_limit=" + esc(f.creditLimit())
                    + "\nform.active=" + f.active() + "\nform.notes=" + esc(f.notes()) + "\n";
        });
        System.out.writeBytes(report.getBytes(StandardCharsets.UTF_8));
        System.out.flush();

        // 6. Close and exit.
        holdForScreenshot();
        onFx(() -> {
            stage.close();
            return null;
        });
        Platform.exit();
        System.exit(0);
    }

    /** Runs a step on the JavaFX application thread and returns its result to the calling (main) thread. */
    static <T> T onFx(Callable<T> step) throws Exception {
        var result = new CompletableFuture<T>();
        Platform.runLater(() -> {
            try {
                result.complete(step.call());
            } catch (Throwable e) {
                result.completeExceptionally(e);
            }
        });
        try {
            return result.get();
        } catch (ExecutionException e) {
            throw e.getCause() instanceof Exception x ? x : new RuntimeException(e.getCause());
        }
    }

    static void onFx(Runnable step) throws Exception {
        onFx(() -> {
            step.run();
            return null;
        });
    }

    /** Blocks until the stage has been rendered: an AnimationTimer runs once per pulse, and a pulse
     *  does not start before the previous pulse's frame has been rendered. */
    static void waitForPaint() throws InterruptedException {
        var painted = new CountDownLatch(1);
        Platform.runLater(() -> new AnimationTimer() {
            int pulses;

            @Override
            public void handle(long now) {
                if (++pulses == 2) {
                    stop();
                    painted.countDown();
                }
            }
        }.start());
        painted.await();
    }

    static void buildWindow() {
        stage = new Stage();
        stage.setTitle("Customers");
        list = new ListView<>();
        model = list.getItems();
        list.setPrefWidth(300);

        idLabel = new Label();
        nameBox = new TextField();
        emailBox = new TextField();
        phoneBox = new TextField();
        creditBox = new TextField();
        activeBox = new CheckBox("Active");
        notesBox = new TextArea();
        notesBox.setPrefRowCount(10);
        var save = new Button("Save");
        save.setOnAction(e -> {
            FormValues v = readForm();
            if (list.getSelectionModel().getSelectedIndex() >= 0 && validate(v).isEmpty())
                Thread.ofVirtual().start(() -> {
                    try {
                        saveWithHttpClient(v);
                    } catch (Exception x) {
                        x.printStackTrace();
                    }
                });
        });

        var form = new GridPane(8, 8);
        form.setPadding(new Insets(8));
        var grow = new ColumnConstraints();
        grow.setHgrow(Priority.ALWAYS);
        var captionColumn = new ColumnConstraints();
        captionColumn.setMinWidth(Region.USE_PREF_SIZE);              // captions never shrink to "..."
        form.getColumnConstraints().addAll(captionColumn, grow);
        String[] captions = { "Id", "Name", "Email", "Phone", "Credit limit", "", "Notes", "" };
        javafx.scene.Node[] fields = { idLabel, nameBox, emailBox, phoneBox, creditBox, activeBox, notesBox, save };
        for (int i = 0; i < fields.length; i++) form.addRow(i, new Label(captions[i]), fields[i]);

        var content = new BorderPane(form);
        content.setLeft(list);
        stage.setScene(new Scene(content, 800, 600));        // inner (client) size
    }

    static void select(int id) {
        list.getSelectionModel().select(id - 1);
        list.scrollTo(id - 1);
        idLabel.setText(Integer.toString(id));
    }

    static void fill(Customer c) {
        nameBox.setText(c.name());
        emailBox.setText(c.email());
        phoneBox.setText(c.phone());
        creditBox.setText(Integer.toString(c.creditLimit()));
        activeBox.setSelected(c.active());
        notesBox.setText(c.notes());
    }

    /** Sets the widgets named in an edit object (text fields as strings, "active" as a boolean). */
    static void setFields(Map<?, ?> edit) {
        edit.forEach((field, value) -> {
            switch ((String) field) {
                case "name" -> nameBox.setText((String) value);
                case "email" -> emailBox.setText((String) value);
                case "phone" -> phoneBox.setText((String) value);
                case "credit_limit" -> creditBox.setText((String) value);
                case "active" -> activeBox.setSelected((Boolean) value);
                case "notes" -> notesBox.setText((String) value);
                default -> throw new IllegalArgumentException("unknown field " + field);
            }
        });
    }

    static FormValues readForm() {
        return new FormValues(Integer.parseInt(idLabel.getText()), nameBox.getText(), emailBox.getText(), phoneBox.getText(),
                creditBox.getText(), activeBox.isSelected(), notesBox.getText());
    }

    /** The shared validation rules; returns the failing fields in order. */
    static List<String> validate(FormValues v) {
        var errors = new ArrayList<String>();
        int codePoints = v.name().codePointCount(0, v.name().length());
        if (codePoints < 1 || codePoints > 100) errors.add("name");
        String email = v.email();
        int at = email.indexOf('@');
        String domain = at < 0 ? "" : email.substring(at + 1);
        if (!(at > 0 && email.lastIndexOf('@') == at && domain.length() >= 3 && domain.substring(1, domain.length() - 1).contains(".")))
            errors.add("email");
        String limit = v.creditLimit();
        if (limit.isEmpty() || limit.length() > 7 || !limit.chars().allMatch(ch -> ch >= '0' && ch <= '9')
                || Integer.parseInt(limit) > 1_000_000)
            errors.add("credit_limit");
        return errors;
    }

    static URI url(String path) { return URI.create("http://127.0.0.1:" + port + path); }

    static int saveWithHttpClient(FormValues v) throws IOException, InterruptedException {
        var put = HttpRequest.newBuilder(url("/customers/" + v.id()))
                .header("Content-Type", "application/json")
                .PUT(HttpRequest.BodyPublishers.ofByteArray(canonicalJson(v).getBytes(StandardCharsets.UTF_8)))   // Content-Length
                .build();
        return http.send(put, HttpResponse.BodyHandlers.discarding()).statusCode();
    }

    record RawResponse(int status, byte[] body) {}

    /** One hand-written HTTP/1.1 exchange on a new TCP connection. */
    static RawResponse rawRequest(String method, String path, byte[] body) throws IOException {
        try (var socket = new Socket("127.0.0.1", port)) {
            var head = new StringBuilder(method + " " + path + " HTTP/1.1\r\nHost: 127.0.0.1:" + port + "\r\n");
            if (body != null) head.append("Content-Type: application/json\r\nContent-Length: ").append(body.length).append("\r\n");
            head.append("Connection: close\r\n\r\n");
            OutputStream out = socket.getOutputStream();
            out.write(head.toString().getBytes(StandardCharsets.US_ASCII));
            if (body != null) out.write(body);
            out.flush();

            // Read until the server closes the connection, then split head and body.
            byte[] response = socket.getInputStream().readAllBytes();
            int end = 0;
            while (!(response[end] == '\r' && response[end + 1] == '\n' && response[end + 2] == '\r' && response[end + 3] == '\n')) end++;
            String[] lines = new String(response, 0, end, StandardCharsets.US_ASCII).split("\r\n");
            int status = Integer.parseInt(lines[0].split(" ")[1]);
            int length = response.length - end - 4;
            for (int i = 1; i < lines.length; i++) {
                int colon = lines[i].indexOf(':');
                if (colon > 0 && lines[i].substring(0, colon).trim().equalsIgnoreCase("Content-Length"))
                    length = Integer.parseInt(lines[i].substring(colon + 1).trim());
            }
            var bodyOut = new ByteArrayOutputStream();
            bodyOut.write(response, end + 4, length);
            return new RawResponse(status, bodyOut.toByteArray());
        }
    }

    static Customer toCustomer(Map<?, ?> c) {
        return new Customer(((Long) c.get("id")).intValue(), (String) c.get("name"), (String) c.get("email"),
                (String) c.get("phone"), ((Long) c.get("credit_limit")).intValue(), (Boolean) c.get("active"), (String) c.get("notes"));
    }

    /** The PUT body: the seven fields in the contract's order, no whitespace. */
    static String canonicalJson(FormValues v) {
        return "{\"id\":" + v.id() + ",\"name\":" + quote(v.name()) + ",\"email\":" + quote(v.email()) + ",\"phone\":" + quote(v.phone())
                + ",\"credit_limit\":" + Integer.parseInt(v.creditLimit()) + ",\"active\":" + v.active()
                + ",\"notes\":" + quote(v.notes()) + "}";
    }

    /** A JSON string: escapes for '"', '\' and control characters, everything else raw. */
    static String quote(String s) {
        var sb = new StringBuilder(s.length() + 2).append('"');
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            switch (c) {
                case '"' -> sb.append("\\\"");
                case '\\' -> sb.append("\\\\");
                case '\n' -> sb.append("\\n");
                case '\r' -> sb.append("\\r");
                case '\t' -> sb.append("\\t");
                case '\b' -> sb.append("\\b");
                case '\f' -> sb.append("\\f");
                default -> {
                    if (c < 0x20) sb.append(String.format("\\u%04x", (int) c));
                    else sb.append(c);
                }
            }
        }
        return sb.append('"').toString();
    }

    /** Output escaping: \ -> \\, newline -> \n, tab -> \t. */
    static String esc(String s) {
        return s.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t");
    }

    /** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
     *  open with the event loop running for that many ms (a JavaFX PauseTransition), then return. */
    static void holdForScreenshot() throws InterruptedException {
        String ms = System.getenv("BENCH_HOLD_MS");
        if (ms == null || ms.isBlank()) return;
        var done = new CountDownLatch(1);
        Platform.runLater(() -> {
            var pause = new PauseTransition(Duration.millis(Integer.parseInt(ms.trim())));
            pause.setOnFinished(e -> done.countDown());
            pause.play();
        });
        done.await();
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
                    var items = new ArrayList<Object>();
                    ws();
                    if (pos < s.length() && s.charAt(pos) == ']') { pos++; return items; }
                    while (true) {
                        items.add(value());
                        ws();
                        char d = next();
                        if (d == ']') return items;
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
