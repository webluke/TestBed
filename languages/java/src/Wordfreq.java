/*
 * Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
 *
 * Approach: read the whole file into a byte[], scan it once, and turn every maximal run of ASCII
 * letters into a lower-case String (ISO-8859-1 decoding is a plain byte copy). Counts live in a
 * HashMap<String, Integer> updated with merge(). The distinct entries are then sorted by count
 * descending, word ascending.
 *
 * Java notes: for ASCII strings String.compareTo is the same as byte-wise comparison. Lower-casing
 * is done by hand on the bytes (only A-Z change) instead of String.toLowerCase, which is
 * locale-aware and would allocate a second String per word.
 */
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;

public class Wordfreq {
    static boolean isLetter(byte b) {
        return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z');
    }

    public static void main(String[] args) throws IOException {
        byte[] data = Files.readAllBytes(Path.of(args[0]));
        var counts = new HashMap<String, Integer>();
        long total = 0;

        int i = 0, len = data.length;
        while (i < len) {
            if (!isLetter(data[i])) { i++; continue; }
            int start = i;
            for (; i < len && isLetter(data[i]); i++) {
                if (data[i] <= 'Z') data[i] += 'a' - 'A';   // in-place ASCII lower-case
            }
            counts.merge(new String(data, start, i - start, StandardCharsets.ISO_8859_1), 1, Integer::sum);
            total++;
        }

        var entries = new ArrayList<>(counts.entrySet());
        entries.sort(Map.Entry.<String, Integer>comparingByValue().reversed()
                .thenComparing(Map.Entry.comparingByKey()));

        var out = new StringBuilder();
        out.append("total=").append(total).append('\n');
        out.append("unique=").append(counts.size()).append('\n');
        for (var e : entries.subList(0, Math.min(10, entries.size())))
            out.append(e.getKey()).append(' ').append(e.getValue()).append('\n');
        System.out.print(out);
    }
}
