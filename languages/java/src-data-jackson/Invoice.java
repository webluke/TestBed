/*
 * Task: invoice - a month-end invoice run with exact money arithmetic.
 * Third-party variant data-jackson: the five input files are read with Apache Commons CSV 1.14
 * (CSVFormat.DEFAULT, header skipped) instead of String.split. Everything else is the stdlib row.
 *
 * Approach: reads customers, products, tax rates, discount tiers and order lines with CSVParser,
 * prices every accepted order line, groups the lines into one invoice per customer (ascending
 * customer id, a TreeMap) and writes the invoices file plus a stdout summary.
 *
 * Java notes: money is a plain long in the spec's integer units (ten-thousandths for prices and
 * line amounts before rounding, cents after), with the half-up steps written as (x + d/2) / d.
 * Unit prices are parsed as integers, never via double. The orders file is streamed record by
 * record; the output goes through one BufferedWriter with "\n" line ends (UTF-8).
 */
import java.io.Reader;
import java.io.BufferedWriter;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.apache.commons.csv.CSVFormat;
import org.apache.commons.csv.CSVParser;
import org.apache.commons.csv.CSVRecord;

public class Invoice {
    /** Plain comma-separated files with a header line; no field is quoted. */
    static final CSVFormat FORMAT = CSVFormat.DEFAULT.builder().setHeader().setSkipHeaderRecord(true).get();

    record Customer(String name, String region) {}
    record Product(long price4, char taxClass) {}
    record Line(String orderId, String sku, int qty, long price4, int bp, long amount, char taxClass) {}

    public static void main(String[] args) throws IOException {
        var customers = new HashMap<String, Customer>();
        for (String[] f : rows(args[0])) customers.put(f[0], new Customer(f[1], f[2]));

        var products = new HashMap<String, Product>();
        for (String[] f : rows(args[1])) products.put(f[0], new Product(parsePrice4(f[2]), f[3].charAt(0)));

        Map<String, Integer> rates = new HashMap<>();   // "<region>|<class>" -> basis points
        for (String[] f : rows(args[3])) rates.put(f[0] + "|" + f[1], Integer.parseInt(f[2]));

        // Discount tiers, largest threshold first: the first tier with min_qty <= qty applies.
        int[][] tiers = rows(args[4]).stream()
                .map(f -> new int[] { Integer.parseInt(f[0]), Integer.parseInt(f[1]) })
                .sorted((x, y) -> Integer.compare(y[0], x[0]))
                .toArray(int[][]::new);

        // Accepted lines per customer (file order), customers in ascending id order.
        var invoiceLines = new TreeMap<String, List<Line>>();
        long rejected = 0;
        try (Reader in = Files.newBufferedReader(Path.of(args[2]), StandardCharsets.UTF_8);
             CSVParser parser = CSVParser.parse(in, FORMAT)) {
            for (CSVRecord f : parser) {
                String cid = f.get(2), sku = f.get(3);
                int qty = Integer.parseInt(f.get(4));
                Product product = products.get(sku);
                if (!customers.containsKey(cid) || product == null || qty < 1 || qty > 999) {
                    rejected++;
                    continue;
                }
                int bp = 0;
                for (int[] tier : tiers) {
                    if (qty >= tier[0]) { bp = tier[1]; break; }
                }
                long gross4 = qty * product.price4();
                long discount4 = (gross4 * bp + 5000) / 10000;          // half-up to 1/10000
                long amount = (gross4 - discount4 + 50) / 100;          // half-up to cents
                invoiceLines.computeIfAbsent(cid, k -> new ArrayList<>())
                        .add(new Line(f.get(0), sku, qty, product.price4(), bp, amount, product.taxClass()));
            }
        }

        long invoices = 0, accepted = 0, grandSub = 0, grandTax = 0;
        String largestId = "";
        long largestTotal = -1;
        try (BufferedWriter out = Files.newBufferedWriter(Path.of(args[5]), StandardCharsets.UTF_8)) {
            for (var entry : invoiceLines.entrySet()) {
                String cid = entry.getKey();
                Customer c = customers.get(cid);
                invoices++;
                out.write("INVOICE|" + invoices + "|" + cid + "|" + c.name() + "|" + c.region() + "\n");
                long taxableS = 0, taxableR = 0;
                for (Line l : entry.getValue()) {
                    out.write("LINE|" + l.orderId() + "|" + l.sku() + "|" + l.qty() + "|" + price4(l.price4())
                            + "|" + l.bp() + "|" + money(l.amount()) + "\n");
                    if (l.taxClass() == 'S') taxableS += l.amount(); else taxableR += l.amount();
                    accepted++;
                }
                long subtotal = taxableS + taxableR;
                out.write("SUBTOTAL|" + money(subtotal) + "\n");
                int rateS = rates.get(c.region() + "|S"), rateR = rates.get(c.region() + "|R");
                long taxS = (taxableS * rateS + 5000) / 10000;          // half-up to cents, per class
                long taxR = (taxableR * rateR + 5000) / 10000;
                out.write("TAX|S|" + rateS + "|" + money(taxableS) + "|" + money(taxS) + "\n");
                out.write("TAX|R|" + rateR + "|" + money(taxableR) + "|" + money(taxR) + "\n");
                long total = subtotal + taxS + taxR;
                out.write("TOTAL|" + money(total) + "\nEND\n");
                grandSub += subtotal;
                grandTax += taxS + taxR;
                if (total > largestTotal) {                             // first (lowest id) wins ties
                    largestTotal = total;
                    largestId = cid;
                }
            }
            out.write("GRAND|" + invoices + "|" + accepted + "|" + money(grandSub) + "|" + money(grandTax)
                    + "|" + money(grandSub + grandTax) + "\n");
        }

        System.out.print("customers=" + customers.size() + "\ninvoices=" + invoices + "\nlines=" + accepted
                + "\nrejected=" + rejected + "\nsubtotal=" + money(grandSub) + "\ntax=" + money(grandTax)
                + "\ntotal=" + money(grandSub + grandTax) + "\nlargest=" + largestId + "|" + money(largestTotal) + "\n");
        System.out.flush();
    }

    /** The fields of every data row of a small file (the header line is skipped). */
    static List<String[]> rows(String path) throws IOException {
        try (Reader in = Files.newBufferedReader(Path.of(path), StandardCharsets.UTF_8);
             CSVParser parser = CSVParser.parse(in, FORMAT)) {
            return parser.stream().map(CSVRecord::values).toList();
        }
    }

    /** "1907.4015" -> 19074015 (exactly four decimals), without going through a double. */
    static long parsePrice4(String text) {
        int dot = text.indexOf('.');
        return Long.parseLong(text.substring(0, dot)) * 10000 + Long.parseLong(text.substring(dot + 1));
    }

    /** Cents as <cents/100>.<cents%100, 2 digits>. */
    static String money(long cents) {
        long frac = cents % 100;
        return (cents / 100) + (frac < 10 ? ".0" : ".") + frac;
    }

    /** Ten-thousandths as <v/10000>.<v%10000, 4 digits>. */
    static String price4(long v) {
        String frac = Long.toString(v % 10000);
        return (v / 10000) + "." + "0000".substring(frac.length()) + frac;
    }
}
