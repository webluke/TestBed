/*
 * Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
 *
 * Approach: double[][] matrices and the i-k-j loop order, so the innermost loop walks one row of
 * B and one row of C sequentially (cache friendly, and HotSpot's C2 can auto-vectorise it).
 *
 * Java notes: numbers are formatted with Locale.ROOT so the decimal separator is always '.',
 * whatever the machine's locale.
 */
import java.util.Locale;

public class Matmul {
    static final long MOD = 2147483647L;

    /** Park-Miller "minimal standard" generator shared by all languages. */
    static final class Lcg {
        private long state;
        Lcg(long seed) { state = seed; }
        long next() { return state = state * 48271 % MOD; }
    }

    static double[][] fill(int n, Lcg rng) {
        var m = new double[n][n];
        for (var row : m)
            for (int j = 0; j < n; j++) row[j] = rng.next() / (double) MOD;
        return m;
    }

    public static void main(String[] args) {
        int n = Integer.parseInt(args[0]);
        var rng = new Lcg(42);
        double[][] a = fill(n, rng);
        double[][] b = fill(n, rng);

        var c = new double[n][n];
        for (int i = 0; i < n; i++) {
            double[] ci = c[i], ai = a[i];
            for (int k = 0; k < n; k++) {
                double aik = ai[k];
                double[] bk = b[k];
                for (int j = 0; j < n; j++) ci[j] += aik * bk[j];
            }
        }

        double trace = 0, sum = 0;
        for (int i = 0; i < n; i++) {
            trace += c[i][i];
            for (double v : c[i]) sum += v;
        }
        System.out.print(String.format(Locale.ROOT, "trace=%.6f\nsum=%.6f\n", trace, sum));
    }
}
