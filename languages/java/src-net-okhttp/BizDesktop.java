/*
 * Task: biz-desktop - a customer records desktop client: load the customers from the records
 * server, show them in a list and an edit form, validate and save two edits (customer A over the
 * HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then
 * read the widgets back and print them.
 * Third-party variant net-okhttp: OkHttp 5 is the HTTP client for the load and customer A, instead
 * of java.net.http.HttpClient. Customer B stays a hand-written exchange on a raw socket; the Swing
 * window, the JSON code and the flow are the stdlib row's.
 *
 * Approach: Swing (GUI tier 1, part of every JDK): a JFrame "Customers" with a JList over a
 * DefaultListModel and an edit form (JLabel for the id, JTextFields, a JCheckBox, a multi-line
 * JTextArea for the notes, a Save button) laid out with GridBagLayout. The scripted flow runs on
 * the main thread and touches the widgets only on the event dispatch thread (EDT), through
 * SwingUtilities.invokeAndWait; the network calls stay off the EDT. Every value is set into its
 * widget and read back from it before it is validated and saved. First paint as in ui-window:
 * paintImmediately + Toolkit.sync on the EDT. The Save button saves the selected customer with
 * OkHttp (the scripted flow calls the save functions directly).
 *
 * Java notes: one shared OkHttpClient (HTTP/1.1 on plain http, its own connection pool) with
 * synchronous Call.execute for the load and customer A; java.net.Socket with a request written by
 * hand for customer B. The JDK has no JSON API, so a small RFC 8259 parser and a canonical
 * serializer are part of the program. JTextArea keeps "\n" line ends as they are (no conversion
 * needed, unlike Win32 edit controls). System.out uses the platform encoding on Windows, so the
 * report is written as UTF-8 bytes.
 */
import java.awt.BorderLayout;
import java.awt.Dimension;
import java.awt.GridBagConstraints;
import java.awt.GridBagLayout;
import java.awt.Insets;
import java.awt.Toolkit;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicReference;
import javax.swing.DefaultListModel;
import javax.swing.JButton;
import javax.swing.JCheckBox;
import javax.swing.JComponent;
import javax.swing.JFrame;
import javax.swing.JLabel;
import javax.swing.JList;
import javax.swing.JPanel;
import javax.swing.JScrollPane;
import javax.swing.JTextArea;
import javax.swing.JTextField;
import javax.swing.ListSelectionModel;
import javax.swing.SwingUtilities;
import javax.swing.Timer;
import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;

public class BizDesktop {
    record Customer(int id, String name, String email, String phone, int creditLimit, boolean active, String notes) {}

    /** The id label and the six form values as read from the widgets (credit limit as text). */
    record FormValues(int id, String name, String email, String phone, String creditLimit, boolean active, String notes) {}

    static int port;
    static final OkHttpClient http = new OkHttpClient();
    static final MediaType JSON = MediaType.get("application/json");

    // Widgets (created and used on the EDT only).
    static JFrame frame;
    static DefaultListModel<String> model;
    static JList<String> list;
    static JLabel idLabel;
    static JTextField nameBox, emailBox, phoneBox, creditBox;
    static JCheckBox activeBox;
    static JTextArea notesBox;

    public static void main(String[] args) throws Exception {
        port = Integer.parseInt(args[0]);
        var edits = (Map<?, ?>) Json.parse(Files.readString(Path.of(args[1]), StandardCharsets.UTF_8));

        // 1. Load the customers with the HTTP client API.
        String body;
        try (Response r = http.newCall(new Request.Builder().url(url("/customers")).build()).execute()) {
            body = new String(r.body().bytes(), StandardCharsets.UTF_8);
        }
        var customers = new ArrayList<Customer>();
        for (Object c : (List<?>) ((Map<?, ?>) Json.parse(body)).get("customers")) customers.add(toCustomer((Map<?, ?>) c));

        // 2. The window, shown and painted.
        onEdt(() -> {
            buildWindow();
            model.addAll(customers.stream().map(c -> c.id() + " " + c.name()).toList());
            frame.setVisible(true);
            return null;
        });
        onEdt(BizDesktop::paintNow);

        // 3. Customer A over the HTTP client API.
        var a = (Map<?, ?>) edits.get("a");
        int aId = ((Long) a.get("id")).intValue();
        List<String> aErrors = onEdt(() -> {
            select(aId);
            fill(customers.get(aId - 1));
            setFields((Map<?, ?>) a.get("invalid"));
            return validate(readForm());
        });
        FormValues aValues = onEdt(() -> {
            setFields((Map<?, ?>) a.get("valid"));
            return readForm();
        });
        if (!validate(aValues).isEmpty()) throw new IllegalStateException("A's valid edit does not validate");
        int aStatus = saveWithHttpClient(aValues);
        onEdt(() -> model.set(aId - 1, aId + " " + aValues.name()));

        // 4. Customer B over a raw TCP socket.
        var b = (Map<?, ?>) edits.get("b");
        int bId = ((Long) b.get("id")).intValue();
        onEdt(() -> select(bId));
        var loaded = rawRequest("GET", "/customers/" + bId, null);
        Customer bRecord = toCustomer((Map<?, ?>) Json.parse(new String(loaded.body(), StandardCharsets.UTF_8)));
        FormValues bValues = onEdt(() -> {
            fill(bRecord);
            setFields((Map<?, ?>) b.get("valid"));
            return readForm();
        });
        if (!validate(bValues).isEmpty()) throw new IllegalStateException("B's valid edit does not validate");
        int bStatus = rawRequest("PUT", "/customers/" + bId, canonicalJson(bValues).getBytes(StandardCharsets.UTF_8)).status();
        onEdt(() -> model.set(bId - 1, bId + " " + bValues.name()));

        // 5. Read back from the widgets.
        String report = onEdt(() -> {
            paintNow();
            FormValues f = readForm();
            return "window=" + esc(frame.getTitle()) + "\ncustomers=" + list.getModel().getSize()
                    + "\na.id=" + aId + "\na.errors=" + String.join(",", aErrors) + "\na.status=" + aStatus
                    + "\nb.id=" + bId + "\nb.status=" + bStatus
                    + "\nlist.a=" + esc(list.getModel().getElementAt(aId - 1)) + "\nlist.b=" + esc(list.getModel().getElementAt(bId - 1))
                    + "\nform.id=" + esc(idLabel.getText()) + "\nform.name=" + esc(f.name()) + "\nform.email=" + esc(f.email())
                    + "\nform.phone=" + esc(f.phone()) + "\nform.credit_limit=" + esc(f.creditLimit())
                    + "\nform.active=" + f.active() + "\nform.notes=" + esc(f.notes()) + "\n";
        });
        System.out.writeBytes(report.getBytes(StandardCharsets.UTF_8));
        System.out.flush();

        // 6. Close and exit.
        holdForScreenshot();
        onEdt(() -> {
            frame.dispose();
            return null;
        });
        System.exit(0);
    }

    /** Runs a step on the EDT and returns its result to the calling (main) thread. */
    static <T> T onEdt(Callable<T> step) throws Exception {
        var result = new AtomicReference<T>();
        var failure = new AtomicReference<Exception>();
        SwingUtilities.invokeAndWait(() -> {
            try {
                result.set(step.call());
            } catch (Exception e) {
                failure.set(e);
            }
        });
        if (failure.get() != null) throw failure.get();
        return result.get();
    }

    static void onEdt(Runnable step) throws Exception {
        onEdt(() -> {
            step.run();
            return null;
        });
    }

    static void buildWindow() {
        frame = new JFrame("Customers");
        frame.setDefaultCloseOperation(JFrame.DISPOSE_ON_CLOSE);
        model = new DefaultListModel<>();
        list = new JList<>(model);
        list.setSelectionMode(ListSelectionModel.SINGLE_SELECTION);
        list.setPrototypeCellValue("0000 A rather long customer name, for the width");   // fixed row size
        var scroll = new JScrollPane(list);
        scroll.setPreferredSize(new Dimension(300, 600));

        idLabel = new JLabel();
        nameBox = new JTextField(30);
        emailBox = new JTextField(30);
        phoneBox = new JTextField(30);
        creditBox = new JTextField(30);
        activeBox = new JCheckBox("Active");
        notesBox = new JTextArea(10, 30);
        var save = new JButton("Save");
        save.addActionListener(e -> {
            FormValues v = readForm();
            if (list.getSelectedIndex() >= 0 && validate(v).isEmpty())
                Thread.ofVirtual().start(() -> {
                    try {
                        saveWithHttpClient(v);
                    } catch (Exception x) {
                        x.printStackTrace();
                    }
                });
        });

        var form = new JPanel(new GridBagLayout());
        String[] captions = { "Id", "Name", "Email", "Phone", "Credit limit", "", "Notes", "" };
        JComponent[] fields = { idLabel, nameBox, emailBox, phoneBox, creditBox, activeBox, new JScrollPane(notesBox), save };
        for (int i = 0; i < fields.length; i++) {
            var c = new GridBagConstraints();
            c.gridy = i;
            c.insets = new Insets(4, 8, 4, 8);
            c.anchor = GridBagConstraints.NORTHWEST;
            form.add(new JLabel(captions[i]), c);
            c.gridx = 1;
            c.weightx = 1;
            c.fill = GridBagConstraints.HORIZONTAL;
            if (i == fields.length - 1) c.weighty = 1;
            form.add(fields[i], c);
        }

        var content = new JPanel(new BorderLayout());
        content.add(scroll, BorderLayout.WEST);
        content.add(form, BorderLayout.CENTER);
        content.setPreferredSize(new Dimension(800, 600));    // inner (client) size
        frame.setContentPane(content);
        frame.pack();
        frame.setLocationRelativeTo(null);
    }

    /** Synchronous paint of the whole window, flushed to the screen. */
    static void paintNow() {
        var root = frame.getRootPane();
        root.paintImmediately(0, 0, root.getWidth(), root.getHeight());
        Toolkit.getDefaultToolkit().sync();
    }

    static void select(int id) {
        list.setSelectedIndex(id - 1);
        list.ensureIndexIsVisible(id - 1);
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

    static String url(String path) { return "http://127.0.0.1:" + port + path; }

    static int saveWithHttpClient(FormValues v) throws IOException {
        var put = new Request.Builder().url(url("/customers/" + v.id()))
                .put(RequestBody.create(canonicalJson(v).getBytes(StandardCharsets.UTF_8), JSON))   // Content-Length
                .build();
        try (Response r = http.newCall(put).execute()) {
            return r.code();
        }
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
     *  open with the event loop running for that many ms (a Swing timer on the EDT), then return. */
    static void holdForScreenshot() throws InterruptedException {
        String ms = System.getenv("BENCH_HOLD_MS");
        if (ms == null || ms.isBlank()) return;
        var done = new CountDownLatch(1);
        SwingUtilities.invokeLater(() -> {
            var timer = new Timer(Integer.parseInt(ms.trim()), e -> done.countDown());
            timer.setRepeats(false);
            timer.start();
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
