/*
 * Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
 * Third-party variant data-jackson: Jackson 2.23 (jackson-databind) instead of the hand-written parser.
 *
 * Approach: ObjectMapper.readTree parses the whole file into Jackson's tree model (JsonNode), which
 * accepts any valid JSON. The records are aggregated with ordinary collections; the output is an
 * ArrayNode of ObjectNodes written with ObjectMapper.writeValue. Number nodes are copied as they
 * were parsed (IntNode / DoubleNode), so the scores keep their values.
 *
 * Java notes: Java strings are UTF-16, so String.codePointCount counts a surrogate pair as one code
 * point, and the city tie-break uses a code-point comparator (String.compareTo orders by UTF-16
 * unit). System.out uses the platform encoding on Windows, so stdout is written as UTF-8 bytes.
 */
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Locale;
import java.util.Map;

public class Json {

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

    public static void main(String[] args) throws IOException {
        var mapper = new ObjectMapper();
        JsonNode records = mapper.readTree(new File(args[0])).get("records");

        int active = 0;
        double scoreSum = 0;
        long noteCodePoints = 0;
        var tags = new HashSet<String>();
        var cities = new HashMap<String, Integer>();
        var picked = new ArrayList<JsonNode>();
        for (JsonNode r : records) {
            boolean isActive = r.get("active").booleanValue();
            double score = r.get("score").doubleValue();
            if (isActive) active++;
            scoreSum += score;
            for (JsonNode t : r.get("tags")) tags.add(t.textValue());
            JsonNode notes = r.get("notes");
            if (notes.isTextual()) noteCodePoints += notes.textValue().codePointCount(0, notes.textValue().length());
            cities.merge(r.get("address").get("city").textValue(), 1, Integer::sum);
            if (isActive && score >= 90) picked.add(r);
        }

        picked.sort(Comparator.<JsonNode>comparingDouble(r -> -r.get("score").doubleValue())
                .thenComparingLong(r -> r.get("id").longValue()));
        ArrayNode result = mapper.createArrayNode();
        for (JsonNode r : picked) {
            ObjectNode row = result.addObject();
            row.set("id", r.get("id"));
            row.set("name", r.get("name"));
            row.set("city", r.get("address").get("city"));
            row.set("score", r.get("score"));
        }
        mapper.writeValue(new File(args[1]), result);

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
