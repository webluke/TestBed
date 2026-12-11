/*
 * Task: sort - generate N LCG integers into an ArrayList, sort with the standard library, print
 * statistics.
 *
 * Java notes: the spec asks for the standard growable list, which in Java is ArrayList<Integer>.
 * Its elements are boxed Integer objects, and List.sort(null) runs TimSort (a stable merge sort)
 * on them. A primitive int[] with Arrays.sort (dual-pivot quicksort) would be faster but is not
 * the growable list the task describes; that boxing cost is part of what this task measures.
 */
import java.util.ArrayList;

public class Sort {
    public static void main(String[] args) {
        int n = Integer.parseInt(args[0]);
        long state = 12345;
        var values = new ArrayList<Integer>();
        for (int i = 0; i < n; i++) {
            state = state * 48271 % 2147483647L;
            values.add((int) state);                // always < 2^31 - 1, so it fits an int
        }
        values.sort(null);                          // natural order

        long checksum = 0;
        for (int i = 0; i < n; i++) checksum += (long) (values.get(i) % 1000) * (i % 1000);

        System.out.print("min=" + values.getFirst() + "\nmax=" + values.getLast()
                + "\nmedian=" + values.get(n / 2) + "\nchecksum=" + checksum + "\n");
    }
}
