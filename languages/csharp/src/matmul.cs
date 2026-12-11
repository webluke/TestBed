// Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices; print trace and sum.
//
// Approach: matrices are flat row-major double[] arrays (one allocation each, cache friendly).
// The loop order is i-k-j: for each A[i][k], add A[i][k] * (row k of B) into row i of C, so the
// innermost loop walks both B and C sequentially. Rows are taken as Span<double> slices, which
// lets the JIT drop most bounds checks. No SIMD intrinsics or libraries: plain scalar loops.
//
// C# notes: doubles are printed with "F6" under CultureInfo.InvariantCulture so the decimal
// separator is always '.'.
using System.Globalization;

int n = int.Parse(args[0], CultureInfo.InvariantCulture);
var rng = new Lcg(42);
double[] a = Fill(n, rng);
double[] b = Fill(n, rng);            // same generator, continues after A
var c = new double[n * n];

for (int i = 0; i < n; i++)
{
    Span<double> cRow = c.AsSpan(i * n, n);
    for (int k = 0; k < n; k++)
    {
        double aik = a[i * n + k];
        ReadOnlySpan<double> bRow = b.AsSpan(k * n, n);
        for (int j = 0; j < cRow.Length; j++)
            cRow[j] += aik * bRow[j];
    }
}

double trace = 0, sum = 0;
for (int i = 0; i < n; i++) trace += c[i * n + i];
foreach (double v in c) sum += v;

Console.WriteLine(string.Create(CultureInfo.InvariantCulture, $"trace={trace:F6}"));
Console.WriteLine(string.Create(CultureInfo.InvariantCulture, $"sum={sum:F6}"));

static double[] Fill(int n, Lcg rng)
{
    var m = new double[n * n];
    for (int i = 0; i < m.Length; i++) m[i] = rng.Next() / 2147483647.0;
    return m;
}

/// <summary>Park-Miller "minimal standard" LCG shared by all languages (see tasks/README.md).</summary>
sealed class Lcg(long seed)
{
    private long _state = seed;
    public long Next() => _state = _state * 48271 % 2147483647;
}
