/*
 * Task: csv - parse an RFC 4180 file and aggregate quantity and revenue per category and customer.
 *
 * Approach: the JDK has no CSV reader, so this file contains a small RFC 4180 parser: a loop over
 * the characters of the whole (UTF-8 decoded) file that handles quoted fields, doubled quotes
 * ("" = ") and CR/LF line breaks inside quotes. Records end with CRLF (a bare LF is accepted too).
 * Money is kept as long cents; categories sit in a TreeMap so they come out sorted.
 *
 * Java notes: String.compareTo orders by UTF-16 unit, which differs from UTF-8 byte order for
 * characters above U+FFFF, so a code-point comparator is used for the byte-order sorts. Output is
 * written as UTF-8 bytes because System.out uses the platform encoding on Windows.
 */
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.TreeMap;

public class Csv {

    /** RFC 4180 record reader over an in-memory string. */
    static final class CsvReader {
        private final String s;
        private int pos;

        CsvReader(String s) { this.s = s; }

        /** Returns the next record's fields, or null at the end of the input. */
        List<String> next() {
            if (pos >= s.length()) return null;
            var fields = new ArrayList<String>();
            var sb = new StringBuilder();
            while (true) {
                sb.setLength(0);
                if (pos < s.length() && s.charAt(pos) == '"') {
                    pos++;
                    while (true) {
                        if (pos >= s.length()) throw new IllegalArgumentException("CSV: unterminated quoted field");
                        char c = s.charAt(pos++);
                        if (c != '"') sb.append(c);
                        else if (pos < s.length() && s.charAt(pos) == '"') { sb.append('"'); pos++; }
                        else break;                         // closing quote
                    }
                } else {
                    int start = pos;
                    while (pos < s.length()) {
                        char c = s.charAt(pos);
                        if (c == ',' || c == '\r' || c == '\n') break;
                        if (c == '"') throw new IllegalArgumentException("CSV: quote inside unquoted field");
                        pos++;
                    }
                    sb.append(s, start, pos);
                }
                fields.add(sb.toString());
                if (pos >= s.length()) return fields;
                char c = s.charAt(pos++);
                if (c == ',') continue;
                if (c == '\r' && pos < s.length() && s.charAt(pos) == '\n') pos++;
                else if (c != '\n') throw new IllegalArgumentException("CSV: unexpected character after field");
                return fields;
            }
        }
    }

    /** "642.68" -> 64268, without going through floating point. */
    static long cents(String price) {
        int dot = price.indexOf('.');
        return Long.parseLong(price.substring(0, dot)) * 100 + Long.parseLong(price.substring(dot + 1));
    }

    static String money(long c) { return c / 100 + "." + String.format("%02d", c % 100); }

    /** Orders strings by Unicode code point, which is the same as UTF-8 byte order. */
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

    public static void main(String[] args) throws IOException {
        var reader = new CsvReader(Files.readString(Path.of(args[0]), StandardCharsets.UTF_8));
        List<String> header = reader.next();
        int ci = header.indexOf("category"), qi = header.indexOf("quantity"), pi = header.indexOf("unit_price");
        int ui = header.indexOf("customer"), mi = header.indexOf("comment");

        long rows = 0, multiline = 0;
        var byCategory = new TreeMap<String, long[]>(Csv::compareCodePoints);   // rows, quantity, revenue
        var byCustomer = new HashMap<String, Long>();
        for (List<String> rec; (rec = reader.next()) != null; ) {
            rows++;
            String comment = rec.get(mi);
            if (comment.indexOf('\n') >= 0 || comment.indexOf('\r') >= 0) multiline++;
            long qty = Long.parseLong(rec.get(qi));
            long revenue = qty * cents(rec.get(pi));
            long[] agg = byCategory.computeIfAbsent(rec.get(ci), k -> new long[3]);
            agg[0]++;
            agg[1] += qty;
            agg[2] += revenue;
            byCustomer.merge(rec.get(ui), revenue, Long::sum);
        }

        String best = null;
        long bestRevenue = -1;
        for (var e : byCustomer.entrySet()) {
            long r = e.getValue();
            if (r > bestRevenue || (r == bestRevenue && compareCodePoints(e.getKey(), best) < 0)) {
                best = e.getKey();
                bestRevenue = r;
            }
        }

        var out = new StringBuilder();
        out.append("rows=").append(rows).append('\n');
        out.append("multiline=").append(multiline).append('\n');
        for (var e : byCategory.entrySet()) {
            long[] a = e.getValue();
            out.append(e.getKey()).append('|').append(a[0]).append('|').append(a[1]).append('|')
               .append(money(a[2])).append('\n');
        }
        out.append("top_customer=").append(best).append('|').append(money(bestRevenue)).append('\n');
        System.out.writeBytes(out.toString().getBytes(StandardCharsets.UTF_8));
        System.out.flush();
    }
}
