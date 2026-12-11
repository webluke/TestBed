/*
 * Task: primes - Sieve of Eratosthenes up to N.
 *
 * Approach: a boolean[] of N+1 flags (one byte per flag in HotSpot), cleared with the classic
 * nested loop, then one pass to collect count, sum and the largest prime.
 *
 * Java notes: the inner loop uses a long index so i*i and j+i can never overflow an int for large
 * N; the sum needs a long (about 1.2e13 for the default size).
 */
public class Primes {
    public static void main(String[] args) {
        int n = Integer.parseInt(args[0]);
        boolean[] composite = new boolean[n + 1];   // false = still possibly prime
        composite[0] = true;
        if (n >= 1) composite[1] = true;

        for (long i = 2; i * i <= n; i++) {
            if (!composite[(int) i]) {
                for (long j = i * i; j <= n; j += i) composite[(int) j] = true;
            }
        }

        long count = 0, sum = 0, last = 0;
        for (int p = 2; p <= n; p++) {
            if (!composite[p]) {
                count++;
                sum += p;
                last = p;
            }
        }
        System.out.print("count=" + count + "\nsum=" + sum + "\nlast=" + last + "\n");
    }
}
