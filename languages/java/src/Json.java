/*
 * Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
 *
 * Approach: the JDK has no JSON API (javax.json / Jakarta JSON-P are separate libraries), so this
 * file contains a small RFC 8259 recursive-descent parser and a serializer. The whole file is read
 * into a String and parsed into plain JDK types: objects become LinkedHashMap<String, Object>,
 * arrays ArrayList<Object>, numbers Long (integers) or Double, plus String, Boolean and null.
 * The records are then aggregated with ordinary collections and streams.
 *
 * Java notes: Java strings are UTF-16, so "😀" escapes simply become two chars and
 * String.codePointCount counts the surrogate pair as one code point. String.compareTo orders by
 * UTF-16 unit, which differs from code-point order for characters above U+FFFF, so the city
 * tie-break uses a small code-point comparator. System.out uses the platform encoding on Windows,
 * so the result is written as UTF-8 bytes explicitly.
 */
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

public class Json {

    /** Minimal RFC 8259 parser: accepts any valid JSON text, rejects malformed input. */
    static final class Parser {
        private final String s;
        private int pos;

        Parser(String s) { this.s = s; }

        static Object parse(String text) {
            var p = new Parser(text);
            p.skipWhitespace();
            Object value = p.parseValue();
            p.skipWhitespace();
            if (p.pos != text.length()) throw p.error("trailing characters");
            return value;
        }

        private IllegalArgumentException error(String what) {
            return new IllegalArgumentException("JSON: " + what + " at offset " + pos);
        }

        private void skipWhitespace() {
            while (pos < s.length()) {
                char c = s.charAt(pos);
                if (c != ' ' && c != '\t' && c != '\n' && c != '\r') break;
                pos++;
            }
        }

        private void expect(char c) {
            if (pos >= s.length() || s.charAt(pos) != c) throw error("expected '" + c + "'");
            pos++;
        }

        private Object parseValue() {
            if (pos >= s.length()) throw error("unexpected end of input");
            char c = s.charAt(pos);
            return switch (c) {
                case '{' -> parseObject();
                case '[' -> parseArray();
                case '"' -> parseString();
                case 't' -> literal("true", Boolean.TRUE);
                case 'f' -> literal("false", Boolean.FALSE);
                case 'n' -> literal("null", null);
                default -> {
                    if (c == '-' || (c >= '0' && c <= '9')) yield parseNumber();
                    throw error("unexpected character '" + c + "'");
                }
            };
        }

        private Object literal(String word, Object value) {
            if (!s.startsWith(word, pos)) throw error("invalid literal");
            pos += word.length();
            return value;
        }

        private Map<String, Object> parseObject() {
            var map = new LinkedHashMap<String, Object>();
            pos++;                                          // '{'
            skipWhitespace();
            if (pos < s.length() && s.charAt(pos) == '}') { pos++; return map; }
            while (true) {
                skipWhitespace();
                if (pos >= s.length() || s.charAt(pos) != '"') throw error("expected object key");
                String key = parseString();
                skipWhitespace();
                expect(':');
                skipWhitespace();
                map.put(key, parseValue());
                skipWhitespace();
                if (pos < s.length() && s.charAt(pos) == ',') { pos++; continue; }
                expect('}');
                return map;
            }
        }

        private List<Object> parseArray() {
            var list = new ArrayList<Object>();
            pos++;                                          // '['
            skipWhitespace();
            if (pos < s.length() && s.charAt(pos) == ']') { pos++; return list; }
            while (true) {
                skipWhitespace();
                list.add(parseValue());
                skipWhitespace();
                if (pos < s.length() && s.charAt(pos) == ',') { pos++; continue; }
                expect(']');
                return list;
            }
        }

        private String parseString() {
            pos++;                                          // opening quote
            int start = pos;
            // Fast path: no escapes, just a substring.
            while (pos < s.length()) {
                char c = s.charAt(pos);
                if (c == '"') return s.substring(start, pos++);
                if (c == '\\') break;
                if (c < 0x20) throw error("control character in string");
                pos++;
            }
            var sb = new StringBuilder().append(s, start, pos);
            while (true) {
                if (pos >= s.length()) throw error("unterminated string");
                char c = s.charAt(pos++);
                if (c == '"') return sb.toString();
                if (c < 0x20) throw error("control character in string");
                if (c != '\\') { sb.append(c); continue; }
                if (pos >= s.length()) throw error("unterminated escape");
                char e = s.charAt(pos++);
                switch (e) {
                    case '"', '\\', '/' -> sb.append(e);
                    case 'b' -> sb.append('\b');
                    case 'f' -> sb.append('\f');
                    case 'n' -> sb.append('\n');
                    case 'r' -> sb.append('\r');
                    case 't' -> sb.append('\t');
                    case 'u' -> {
                        // A surrogate pair arrives as two \\u escapes; appending both chars
                        // recombines it, because Java strings are UTF-16.
                        if (pos + 4 > s.length()) throw error("short \\u escape");
                        int cp = 0;
                        for (int i = 0; i < 4; i++) {
                            int d = Character.digit(s.charAt(pos++), 16);
                            if (d < 0) throw error("bad hex digit in \\u escape");
                            cp = cp * 16 + d;
                        }
                        sb.append((char) cp);
                    }
                    default -> throw error("invalid escape '\\" + e + "'");
                }
            }
        }

        private Object parseNumber() {
            int start = pos;
            boolean integral = true;
            if (s.charAt(pos) == '-') pos++;
            if (pos < s.length() && s.charAt(pos) == '0') pos++;
            else if (!digits()) throw error("invalid number");
            if (pos < s.length() && s.charAt(pos) == '.') {
                pos++;
                integral = false;
                if (!digits()) throw error("digit expected after '.'");
            }
            if (pos < s.length() && (s.charAt(pos) == 'e' || s.charAt(pos) == 'E')) {
                pos++;
                integral = false;
                if (pos < s.length() && (s.charAt(pos) == '+' || s.charAt(pos) == '-')) pos++;
                if (!digits()) throw error("digit expected in exponent");
            }
            String text = s.substring(start, pos);
            if (integral && pos - start <= 18) return Long.parseLong(text);
            return Double.parseDouble(text);                // big integers degrade to double
        }

        private boolean digits() {
            int start = pos;
            while (pos < s.length() && s.charAt(pos) >= '0' && s.charAt(pos) <= '9') pos++;
            return pos > start;
        }
    }

    /** Serializer for the same value types; non-ASCII text is written raw (the file is UTF-8). */
    static void write(Object v, StringBuilder out) {
        switch (v) {
            case null -> out.append("null");
            case String str -> writeString(str, out);
            case Boolean b -> out.append(b);
            case Long n -> out.append(n);
            case Double d -> {
                if (d.isNaN() || d.isInfinite()) throw new IllegalArgumentException("JSON has no NaN/Infinity");
                out.append(d);                              // e.g. 95.57 or 1.0E-5: both valid JSON
            }
            case Map<?, ?> map -> {
                out.append('{');
                boolean first = true;
                for (var e : map.entrySet()) {
                    if (!first) out.append(',');
                    first = false;
                    writeString((String) e.getKey(), out);
                    out.append(':');
                    write(e.getValue(), out);
                }
                out.append('}');
            }
            case List<?> list -> {
                out.append('[');
                for (int i = 0; i < list.size(); i++) {
                    if (i > 0) out.append(',');
                    write(list.get(i), out);
                }
                out.append(']');
            }
            default -> throw new IllegalArgumentException("cannot serialize " + v.getClass());
        }
    }

    static void writeString(String str, StringBuilder out) {
        out.append('"');
        for (int i = 0; i < str.length(); i++) {
            char c = str.charAt(i);
            switch (c) {
                case '"' -> out.append("\\\"");
                case '\\' -> out.append("\\\\");
                case '\n' -> out.append("\\n");
                case '\r' -> out.append("\\r");
                case '\t' -> out.append("\\t");
                case '\b' -> out.append("\\b");
                case '\f' -> out.append("\\f");
                default -> {
                    if (c < 0x20) out.append(String.format("\\u%04x", (int) c));
                    else out.append(c);
                }
            }
        }
        out.append('"');
    }

    /** Orders strings by Unicode code point (= UTF-8 byte order), unlike String.compareTo. */
    static int compareCodePoints(String a, String b) {
        int i = 0, j = 0;
        while (i < a.length() && j < b.length()) {
            int ca = a.codePointAt(i), cb = b.codePointAt(j);
            if (ca != cb) return Integer.compare(ca, cb);
            i += Character.charCount(ca);
            j += Character.charCount(cb);
        }
        return Boolean.compare(i < a.length(), j < b.length());
    }

    @SuppressWarnings("unchecked")
    static Map<String, Object> obj(Object o) { return (Map<String, Object>) o; }

    @SuppressWarnings("unchecked")
    static List<Object> arr(Object o) { return (List<Object>) o; }

    static double num(Object o) { return ((Number) o).doubleValue(); }

    public static void main(String[] args) throws IOException {
        String text = Files.readString(Path.of(args[0]), StandardCharsets.UTF_8);
        List<Object> records = arr(obj(Parser.parse(text)).get("records"));

        int active = 0;
        double scoreSum = 0;
        long noteCodePoints = 0;
        var tags = new HashSet<String>();
        var cities = new HashMap<String, Integer>();
        var picked = new ArrayList<Map<String, Object>>();
        for (Object o : records) {
            var r = obj(o);
            boolean isActive = (Boolean) r.get("active");
            double score = num(r.get("score"));
            if (isActive) active++;
            scoreSum += score;
            for (Object t : arr(r.get("tags"))) tags.add((String) t);
            if (r.get("notes") instanceof String note) noteCodePoints += note.codePointCount(0, note.length());
            cities.merge((String) obj(r.get("address")).get("city"), 1, Integer::sum);
            if (isActive && score >= 90) picked.add(r);
        }

        picked.sort(Comparator.<Map<String, Object>>comparingDouble(r -> -num(r.get("score")))
                .thenComparingLong(r -> ((Number) r.get("id")).longValue()));
        var result = new ArrayList<Object>(picked.size());
        for (var r : picked) {
            var row = new LinkedHashMap<String, Object>();
            row.put("id", r.get("id"));
            row.put("name", r.get("name"));
            row.put("city", obj(r.get("address")).get("city"));
            row.put("score", r.get("score"));
            result.add(row);
        }
        var json = new StringBuilder(picked.size() * 80);
        write(result, json);
        Files.writeString(Path.of(args[1]), json, StandardCharsets.UTF_8);

        var top = cities.entrySet().stream()
                .sorted(Map.Entry.<String, Integer>comparingByValue().reversed()
                        .thenComparing(Map.Entry::getKey, Json::compareCodePoints))
                .limit(5)
                .toList();
        var out = new StringBuilder();
        out.append("records=").append(records.size()).append('\n');
        out.append("active=").append(active).append('\n');
        out.append("score_sum=").append(String.format(Locale.ROOT, "%.2f", scoreSum)).append('\n');
        out.append("unique_tags=").append(tags.size()).append('\n');
        out.append("note_codepoints=").append(noteCodePoints).append('\n');
        for (var e : top) out.append("city=").append(e.getKey()).append(' ').append(e.getValue()).append('\n');
        System.out.writeBytes(out.toString().getBytes(StandardCharsets.UTF_8));
        System.out.flush();
    }
}
