// Task: sort - generate N LCG integers into a List<int>, sort with the standard sort, print stats.
//
// Approach: List<int>.Add for every value (the growable list the spec asks for), then
// List<int>.Sort(), which is the runtime's introsort (quicksort + heapsort + insertion sort).
// The checksum sum((v mod 1000) * (i mod 1000)) is accumulated in a long.
//
// C# notes: every LCG value is < 2^31, so int is enough for the elements; the LCG state itself
// needs 64 bits for the multiplication.
using System.Globalization;

int n = int.Parse(args[0], CultureInfo.InvariantCulture);

var values = new List<int>();
long state = 12345;
for (int i = 0; i < n; i++)
{
    state = state * 48271 % 2147483647;
    values.Add((int)state);
}

values.Sort();

long checksum = 0;
for (int i = 0; i < values.Count; i++)
    checksum += (values[i] % 1000) * (i % 1000);

Console.WriteLine($"min={values[0]}");
Console.WriteLine($"max={values[^1]}");
Console.WriteLine($"median={values[n / 2]}");
Console.WriteLine($"checksum={checksum}");
