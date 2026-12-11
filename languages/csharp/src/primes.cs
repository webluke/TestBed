// Task: primes - Sieve of Eratosthenes up to N; print the count, sum and largest prime.
//
// Approach: a bool[] of N+1 flags (one byte each in .NET), all true except 0 and 1. For each
// i with i*i <= N that is still prime, every multiple from i*i upwards is cleared. A final pass
// collects count, sum (64-bit: about 1.2e13 at the default size) and the last prime.
//
// C# notes: Span<bool>.Fill sets the initial flags in one vectorised call. Integer output does
// not depend on the culture, so plain string interpolation is safe here.
using System.Globalization;

int n = int.Parse(args[0], CultureInfo.InvariantCulture);

var isPrime = new bool[n + 1];
if (n >= 2) isPrime.AsSpan(2).Fill(true);

for (int i = 2; (long)i * i <= n; i++)
{
    if (!isPrime[i]) continue;
    for (int multiple = i * i; multiple <= n; multiple += i)
        isPrime[multiple] = false;
}

long count = 0, sum = 0, last = 0;
for (int i = 2; i < isPrime.Length; i++)
{
    if (!isPrime[i]) continue;
    count++;
    sum += i;
    last = i;
}

Console.WriteLine($"count={count}");
Console.WriteLine($"sum={sum}");
Console.WriteLine($"last={last}");
