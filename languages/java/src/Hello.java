/*
 * Task: hello - print one line. Measures JVM start-up cost.
 *
 * Java notes: the class is compiled with javac and launched with `java -cp <dir> Hello`, so the
 * measured time is dominated by JVM start-up (class loading, CDS archive mapping, JIT warm-up).
 */
public class Hello {
    public static void main(String[] args) {
        System.out.println("Hello, World!");
    }
}
