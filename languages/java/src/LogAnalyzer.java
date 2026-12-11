/*
 * Task: log-analyzer - web access log analysis (combined log format + response time in us).
 *
 * Approach: streams the log line by line (BufferedReader.readLine) and matches every line against
 * the spec's regular expression with java.util.regex (the JDK's regex engine); lines that don't
 * match, or whose month name is unknown, are malformed. Per-URL response times are kept in a
 * growable int array (the exact nearest-rank p95 needs them all); everything else is counters.
 * Results are sorted at the end and printed in one write.
 *
 * Java notes: Matcher.matches() matches the whole input, so no ^/$ anchors are needed (and the
 * "$ before a final newline" trap of some engines cannot occur). One Matcher is reused with
 * reset(line). In java.util.regex \d is ASCII-only by default; \S also excludes tabs and other
 * whitespace, which the ASCII input (no tabs) never contains. The file is ASCII, read as
 * ISO-8859-1 (a plain byte-to-char copy). TreeMap / String.compareTo give the ordinal (byte) order
 * the spec asks for, since everything is ASCII.
 */
import java.io.BufferedReader;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class LogAnalyzer {
    static final Pattern LINE = Pattern.compile(
            "(\\d{1,3}(?:\\.\\d{1,3}){3}) - (\\S+) \\[(\\d{2})/([A-Z][a-z]{2})/(\\d{4}):(\\d{2}):(\\d{2}):(\\d{2}) ([+-]\\d{4})\\] "
            + "\"([A-Z]+) (\\S+) (HTTP/\\d\\.\\d)\" ([1-5]\\d\\d) (\\d+|-) \"([^\"]*)\" \"([^\"]*)\" (\\d+)");
    static final List<String> MONTHS = List.of("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec");
    static final int MIN_P95_REQUESTS = 20;

    /** A growable list of int response times. */
    static final class Times {
        int[] values = new int[8];
        int size;

        void add(int v) {
            if (size == values.length) values = Arrays.copyOf(values, size * 2);
            values[size++] = v;
        }
    }

    record P95(int p95, int count, String url) {}

    public static void main(String[] args) throws IOException {
        long lines = 0, malformed = 0, bytes = 0;
        var ips = new HashSet<String>();
        long[] statusClass = new long[6];
        var hours = new TreeMap<String, Long>();
        var times = new HashMap<String, Times>();

        Matcher m = LINE.matcher("");
        try (BufferedReader in = Files.newBufferedReader(Path.of(args[0]), StandardCharsets.ISO_8859_1)) {
            for (String text; (text = in.readLine()) != null; ) {
                lines++;
                int month = m.reset(text).matches() ? MONTHS.indexOf(m.group(4)) + 1 : 0;
                if (month == 0) {
                    malformed++;
                    continue;
                }
                ips.add(m.group(1));
                statusClass[m.group(13).charAt(0) - '0']++;
                String b = m.group(14);
                if (!b.equals("-")) bytes += Long.parseLong(b);
                String key = m.group(5) + "-" + (month < 10 ? "0" : "") + month + "-" + m.group(3) + "T" + m.group(6);
                hours.merge(key, 1L, Long::sum);
                String target = m.group(11);
                int q = target.indexOf('?');
                String url = q < 0 ? target : target.substring(0, q);
                times.computeIfAbsent(url, k -> new Times()).add(Integer.parseInt(m.group(17)));
            }
        }

        long requests = lines - malformed;
        var out = new StringBuilder();
        out.append("lines=").append(lines).append("\nrequests=").append(requests).append("\nmalformed=").append(malformed)
           .append("\nunique_ips=").append(ips.size()).append("\nbytes=").append(bytes).append('\n');
        for (int c = 1; c <= 5; c++)
            out.append("status ").append(c).append("xx ").append(statusClass[c]).append(' ')
               .append(percent(statusClass[c], requests)).append('\n');
        hours.forEach((key, count) -> out.append("hour ").append(key).append(' ').append(count).append('\n'));

        var byCount = new ArrayList<Map.Entry<String, Times>>(times.entrySet());
        byCount.sort(Comparator.comparingInt((Map.Entry<String, Times> e) -> e.getValue().size).reversed()
                               .thenComparing(Map.Entry::getKey));
        for (int i = 0; i < Math.min(10, byCount.size()); i++)
            out.append("top_count ").append(i + 1).append(' ').append(byCount.get(i).getValue().size)
               .append(' ').append(byCount.get(i).getKey()).append('\n');

        var p95s = new ArrayList<P95>();
        times.forEach((url, t) -> {
            if (t.size < MIN_P95_REQUESTS) return;
            Arrays.sort(t.values, 0, t.size);
            p95s.add(new P95(t.values[(95 * t.size + 99) / 100 - 1], t.size, url));   // nearest rank: ceil(0.95 n)
        });
        p95s.sort(Comparator.comparingInt(P95::p95).reversed().thenComparing(P95::url));
        for (int i = 0; i < Math.min(10, p95s.size()); i++) {
            P95 p = p95s.get(i);
            out.append("top_p95 ").append(i + 1).append(' ').append(p.p95()).append(' ').append(p.count())
               .append(' ').append(p.url()).append('\n');
        }
        System.out.print(out);
        System.out.flush();
    }

    /** count/total as a percentage with two decimals, rounded half-up in integer arithmetic. */
    static String percent(long count, long total) {
        long h = total == 0 ? 0 : (count * 20000 + total) / (2 * total);
        return (h / 100) + (h % 100 < 10 ? ".0" : ".") + (h % 100);
    }
}
