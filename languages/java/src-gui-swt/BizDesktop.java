/*
 * Task: biz-desktop - a customer records desktop client: load the customers from the records
 * server, show them in a list and an edit form, validate and save two edits (customer A over the
 * HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then
 * read the widgets back and print them.
 * Third-party variant gui-swt: Eclipse SWT 3.136 (native widgets: Win32, GTK 3, Cocoa). SWT has no
 * HTTP client, so the HTTP code (java.net.http.HttpClient for A, a raw socket for B), the JSON
 * code and the flow are the stdlib row's.
 *
 * Approach: a Shell "Customers" with an 800x600 inner size: a virtual Table (SWT.VIRTUAL, one
 * column, as in ui-list) on the left, its rows "<id> <name>" filled by an SWT.SetData listener,
 * and a two-column GridLayout form on the right (a Label for the id, Text fields, a Button check
 * box, a multi-line Text for the notes, a Save button). SWT is single-threaded: main() is the UI
 * thread, runs the event loop itself and makes the network calls in between (the window does not
 * repaint while one is in flight). Every value is set into its control and read back from it
 * before it is validated and saved. A replaced row is changed in the row strings and redrawn with
 * Table.clear(index), which asks SetData again. "Painted" is the table's first SWT.Paint, then
 * the events ready at that moment are handled too. The multi-line Text uses the platform's line
 * delimiter (Text.DELIMITER, "\r\n" on Windows): SWT converts "\n" on setText, and the notes are
 * read back with the delimiter turned into "\n" again. System.out uses the platform encoding on
 * Windows, so the report is written as UTF-8 bytes.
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
import org.eclipse.swt.SWT;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Table;
import org.eclipse.swt.widgets.TableColumn;
import org.eclipse.swt.widgets.TableItem;
import org.eclipse.swt.widgets.Text;

public class BizDesktop {
    record Customer(int id, String name, String email, String phone, int creditLimit, boolean active, String notes) {}

    /** The id label and the six form values as read from the widgets (credit limit as text). */
    record FormValues(int id, String name, String email, String phone, String creditLimit, boolean active, String notes) {}

    static int port;
    static final HttpClient http = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).build();

    // Controls (created and used on the UI thread, which is main()).
    static Display display;
    static Shell shell;
    static List<String> rows = new ArrayList<>();
    static Table list;
    static Label idLabel;
    static Text nameBox, emailBox, phoneBox, creditBox, notesBox;
    static Button activeBox;
    static boolean painted, held;

    public static void main(String[] args) throws Exception {
        port = Integer.parseInt(args[0]);
        var edits = (Map<?, ?>) Json.parse(Files.readString(Path.of(args[1]), StandardCharsets.UTF_8));

        // 1. Load the customers with the HTTP client API.
        var get = HttpRequest.newBuilder(url("/customers")).GET().build();
        String body = http.send(get, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8)).body();
        var customers = new ArrayList<Customer>();
        for (Object c : (List<?>) ((Map<?, ?>) Json.parse(body)).get("customers")) customers.add(toCustomer((Map<?, ?>) c));

        // 2. The window, shown and painted.
        display = new Display();
        buildWindow();
        for (Customer c : customers) rows.add(c.id() + " " + c.name());
        list.setItemCount(rows.size());
        list.addListener(SWT.Paint, e -> painted = true);
        shell.open();
        while (!painted) if (!display.readAndDispatch()) display.sleep();
        settle();

        // 3. Customer A over the HTTP client API.
        var a = (Map<?, ?>) edits.get("a");
        int aId = ((Long) a.get("id")).intValue();
        select(aId);
        fill(customers.get(aId - 1));
        setFields((Map<?, ?>) a.get("invalid"));
        List<String> aErrors = validate(readForm());
        setFields((Map<?, ?>) a.get("valid"));
        FormValues aValues = readForm();
        if (!validate(aValues).isEmpty()) throw new IllegalStateException("A's valid edit does not validate");
        int aStatus = saveWithHttpClient(aValues);
        setRow(aId, aId + " " + aValues.name());

        // 4. Customer B over a raw TCP socket.
        var b = (Map<?, ?>) edits.get("b");
        int bId = ((Long) b.get("id")).intValue();
        select(bId);
        var loaded = rawRequest("GET", "/customers/" + bId, null);
        Customer bRecord = toCustomer((Map<?, ?>) Json.parse(new String(loaded.body(), StandardCharsets.UTF_8)));
        fill(bRecord);
        setFields((Map<?, ?>) b.get("valid"));
        FormValues bValues = readForm();
        if (!validate(bValues).isEmpty()) throw new IllegalStateException("B's valid edit does not validate");
        int bStatus = rawRequest("PUT", "/customers/" + bId, canonicalJson(bValues).getBytes(StandardCharsets.UTF_8)).status();
        setRow(bId, bId + " " + bValues.name());

        // 5. Read back from the widgets.
        settle();
        FormValues f = readForm();
        String report = "window=" + esc(shell.getText()) + "\ncustomers=" + list.getItemCount()
                + "\na.id=" + aId + "\na.errors=" + String.join(",", aErrors) + "\na.status=" + aStatus
                + "\nb.id=" + bId + "\nb.status=" + bStatus
                + "\nlist.a=" + esc(list.getItem(aId - 1).getText()) + "\nlist.b=" + esc(list.getItem(bId - 1).getText())
                + "\nform.id=" + esc(idLabel.getText()) + "\nform.name=" + esc(f.name()) + "\nform.email=" + esc(f.email())
                + "\nform.phone=" + esc(f.phone()) + "\nform.credit_limit=" + esc(f.creditLimit())
                + "\nform.active=" + f.active() + "\nform.notes=" + esc(f.notes()) + "\n";
        System.out.writeBytes(report.getBytes(StandardCharsets.UTF_8));
        System.out.flush();

        // 6. Close and exit.
        String ms = System.getenv("BENCH_HOLD_MS");                 // screenshots only
        if (ms != null && !ms.isBlank()) {
            display.timerExec(Integer.parseInt(ms.trim()), () -> held = true);
            while (!held) if (!display.readAndDispatch()) display.sleep();
        }
        shell.dispose();
        display.dispose();
    }

    /** Handles the events that are ready now (repaints and the like), without waiting. */
    static void settle() {
        while (display.readAndDispatch()) { }
    }

    static void buildWindow() {
        shell = new Shell(display);
        shell.setText("Customers");
        shell.setLayout(new GridLayout(2, false));
        list = new Table(shell, SWT.VIRTUAL | SWT.SINGLE | SWT.FULL_SELECTION | SWT.BORDER);
        new TableColumn(list, SWT.LEFT).setWidth(280);
        list.addListener(SWT.SetData, e -> {
            TableItem item = (TableItem) e.item;
            item.setText(rows.get(list.indexOf(item)));
        });
        var listData = new GridData(SWT.FILL, SWT.FILL, false, true);
        listData.widthHint = 300;
        list.setLayoutData(listData);

        var form = new Composite(shell, SWT.NONE);
        form.setLayout(new GridLayout(2, false));
        form.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));
        idLabel = new Label(form, SWT.NONE);
        nameBox = new Text(form, SWT.SINGLE | SWT.BORDER);
        emailBox = new Text(form, SWT.SINGLE | SWT.BORDER);
        phoneBox = new Text(form, SWT.SINGLE | SWT.BORDER);
        creditBox = new Text(form, SWT.SINGLE | SWT.BORDER);
        activeBox = new Button(form, SWT.CHECK);
        activeBox.setText("Active");
        notesBox = new Text(form, SWT.MULTI | SWT.BORDER | SWT.WRAP | SWT.V_SCROLL);
        var save = new Button(form, SWT.PUSH);
        save.setText("Save");
        save.addListener(SWT.Selection, e -> {
            FormValues v = readForm();
            if (list.getSelectionIndex() >= 0 && validate(v).isEmpty()) {
                try {
                    saveWithHttpClient(v);
                } catch (Exception x) {
                    x.printStackTrace();
                }
            }
        });
        String[] captions = { "Id", "Name", "Email", "Phone", "Credit limit", "", "Notes", "" };
        org.eclipse.swt.widgets.Control[] fields = { idLabel, nameBox, emailBox, phoneBox, creditBox, activeBox, notesBox, save };
        for (int i = 0; i < fields.length; i++) {
            var caption = new Label(form, SWT.NONE);
            caption.setText(captions[i]);
            caption.moveAbove(fields[i]);
            boolean notes = fields[i] == notesBox;
            fields[i].setLayoutData(new GridData(SWT.FILL, notes ? SWT.FILL : SWT.CENTER, true, notes));
        }
        var trim = shell.computeTrim(0, 0, 800, 600);
        shell.setSize(trim.width, trim.height);
    }

    static void select(int id) {
        list.setSelection(id - 1);
        list.showSelection();
        idLabel.setText(Integer.toString(id));
    }

    static void setRow(int id, String text) {
        rows.set(id - 1, text);
        list.clear(id - 1);                                   // SetData fills the row again when it is needed
    }

    static void fill(Customer c) {
        nameBox.setText(c.name());
        emailBox.setText(c.email());
        phoneBox.setText(c.phone());
        creditBox.setText(Integer.toString(c.creditLimit()));
        activeBox.setSelection(c.active());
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
                case "active" -> activeBox.setSelection((Boolean) value);
                case "notes" -> notesBox.setText((String) value);
                default -> throw new IllegalArgumentException("unknown field " + field);
            }
        });
    }

    static FormValues readForm() {
        String notes = notesBox.getText();
        if (!Text.DELIMITER.equals("\n")) notes = notes.replace(Text.DELIMITER, "\n");
        return new FormValues(Integer.parseInt(idLabel.getText()), nameBox.getText(), emailBox.getText(), phoneBox.getText(),
                creditBox.getText(), activeBox.getSelection(), notes);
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
