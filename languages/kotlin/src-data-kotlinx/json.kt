/*
 * Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
 * Third-party variant data-kotlinx: kotlinx.serialization-json 1.13 instead of the hand-written parser.
 *
 * Approach: Json.parseToJsonElement parses the whole file into kotlinx.serialization's JSON tree
 * (JsonObject / JsonArray / JsonPrimitive / JsonNull), which accepts any valid JSON without a schema,
 * so no compiler plugin or @Serializable class is needed. The output is a JsonArray of JsonObjects
 * built with buildJsonArray and written with Json.encodeToString; the score and id primitives are
 * copied as they were parsed. Aggregation uses the collection extension functions.
 *
 * Kotlin notes: Kotlin/JVM strings are UTF-16, so codePointCount counts a surrogate pair as one code
 * point, and the city tie-break uses a code-point comparator. stdout is written as UTF-8 bytes
 * because System.out uses the platform encoding on Windows.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long

/** Orders strings by Unicode code point (= UTF-8 byte order), unlike String.compareTo. */
private val codePointOrder = Comparator<String> { a, b ->
    var i = 0
    var j = 0
    while (i < a.length && j < b.length) {
        val ca = a.codePointAt(i)
        val cb = b.codePointAt(j)
        if (ca != cb) return@Comparator ca.compareTo(cb)
        i += Character.charCount(ca)
        j += Character.charCount(cb)
    }
    (i < a.length).compareTo(j < b.length)
}

private val JsonElement.score get() = jsonObject.getValue("score").jsonPrimitive.double
private val JsonElement.isActive get() = jsonObject.getValue("active").jsonPrimitive.boolean
private val JsonElement.city get() = jsonObject.getValue("address").jsonObject.getValue("city")

fun main(args: Array<String>) {
    val doc = Json.parseToJsonElement(File(args[0]).readText(Charsets.UTF_8))
    val records = doc.jsonObject.getValue("records").jsonArray

    val active = records.count { it.isActive }
    val scoreSum = records.sumOf { it.score }
    val uniqueTags = records.flatMapTo(HashSet()) { r -> r.jsonObject.getValue("tags").jsonArray.map { it.jsonPrimitive.content } }.size
    val noteCodePoints = records.sumOf { r ->
        val notes = r.jsonObject["notes"]
        if (notes is JsonPrimitive && notes.isString) notes.content.let { it.codePointCount(0, it.length).toLong() } else 0L
    }
    val topCities = records.groupingBy { it.city.jsonPrimitive.content }.eachCount()
        .entries
        .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy(codePointOrder) { it.key })
        .take(5)

    val picked = records
        .filter { it.isActive && it.score >= 90 }
        .sortedWith(compareByDescending<JsonElement> { it.score }.thenBy { it.jsonObject.getValue("id").jsonPrimitive.long })
    val result: JsonArray = buildJsonArray {
        for (r in picked) addJsonObject {
            val o = r.jsonObject
            put("id", o.getValue("id"))
            put("name", o.getValue("name"))
            put("city", r.city)
            put("score", o.getValue("score"))
        }
    }
    File(args[1]).writeText(Json.encodeToString(JsonArray.serializer(), result), Charsets.UTF_8)

    val out = buildString {
        append("records=${records.size}\n")
        append("active=$active\n")
        append("score_sum=${"%.2f".format(java.util.Locale.ROOT, scoreSum)}\n")
        append("unique_tags=$uniqueTags\n")
        append("note_codepoints=$noteCodePoints\n")
        for ((city, count) in topCities) append("city=$city $count\n")
    }
    System.out.writeBytes(out.toByteArray(Charsets.UTF_8))
    System.out.flush()
}
