/*
 * Task: csv - parse an RFC 4180 file and aggregate quantity and revenue per category and customer.
 * Third-party variant data-jackson: Apache Commons CSV 1.14 instead of the hand-written parser.
 *
 * Approach: CSVFormat.RFC4180 with the first record as header; CSVParser streams the records from a
 * buffered UTF-8 reader and handles quoted fields, doubled quotes and line breaks inside quotes.
 * Money is kept as long cents; categories sit in a TreeMap so they come out sorted.
 *
 * Java notes: String.compareTo orders by UTF-16 unit, which differs from UTF-8 byte order above
 * U+FFFF, so a code-point comparator is used for the byte-order sorts. Output is written as UTF-8
 * bytes because System.out uses the platform encoding on Windows.
 */
import java.io.IOException;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.TreeMap;
import org.apache.commons.csv.CSVFormat;
import org.apache.commons.csv.CSVParser;
import org.apache.commons.csv.CSVRecord;

public class Csv {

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
        var format = CSVFormat.RFC4180.builder().setHeader().setSkipHeaderRecord(true).get();
        long rows = 0, multiline = 0;
        var byCategory = new TreeMap<String, long[]>(Csv::compareCodePoints);   // rows, quantity, revenue
        var byCustomer = new HashMap<String, Long>();
        try (Reader in = Files.newBufferedReader(Path.of(args[0]), StandardCharsets.UTF_8);
             CSVParser parser = CSVParser.parse(in, format)) {
            int ci = parser.getHeaderMap().get("category"), qi = parser.getHeaderMap().get("quantity");
            int pi = parser.getHeaderMap().get("unit_price"), ui = parser.getHeaderMap().get("customer");
            int mi = parser.getHeaderMap().get("comment");
            for (CSVRecord rec : parser) {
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
