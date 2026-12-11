/*
 * Task: hello - print one line. Measures JVM start-up cost.
 *
 * Kotlin notes: a top-level main() compiles to the class HelloKt. The jar built with
 * -include-runtime also carries the Kotlin standard library, but only the classes actually used
 * are loaded, so start-up is essentially that of a plain Java program.
 */
fun main() {
    println("Hello, World!")
}
