// Task: wordfreq - count lower-cased ASCII words in a text file and print the 10 most frequent.
//
// Approach: read the whole file into a byte[] and scan it once. Each maximal run of ASCII letters
// is lower-cased into a reusable char buffer and counted in a Dictionary<string, int>.
//
// C# notes: the dictionary is probed through an "alternate lookup" keyed by ReadOnlySpan<char>
// (.NET 9+), and CollectionsMarshal.GetValueRefOrAddDefault returns a ref to the count slot.
// Together they mean a string is only allocated the first time a word is seen, and each word
// costs one hash lookup. Sorting uses string.CompareOrdinal, which is byte order for ASCII.
using System.Runtime.InteropServices;
using System.Text;

byte[] data = File.ReadAllBytes(args[0]);

var counts = new Dictionary<string, int>();
var lookup = counts.GetAlternateLookup<ReadOnlySpan<char>>();
var word = new char[64];
long total = 0;

int pos = 0;
while (pos < data.Length)
{
    if (!IsLetter(data[pos])) { pos++; continue; }

    int len = 0;
    while (pos < data.Length && IsLetter(data[pos]))
    {
        if (len == word.Length) Array.Resize(ref word, word.Length * 2);
        word[len++] = (char)(data[pos++] | 0x20);      // ASCII letter -> lower case
    }
    CollectionsMarshal.GetValueRefOrAddDefault(lookup, word.AsSpan(0, len), out _)++;
    total++;
}

var entries = counts.ToArray();
Array.Sort(entries, static (x, y) =>
    x.Value != y.Value ? y.Value.CompareTo(x.Value) : string.CompareOrdinal(x.Key, y.Key));

var output = new StringBuilder();
output.Append("total=").Append(total).Append('\n');
output.Append("unique=").Append(counts.Count).Append('\n');
foreach (var (w, c) in entries.Take(10))
    output.Append(w).Append(' ').Append(c).Append('\n');
Console.Out.Write(output.ToString());

static bool IsLetter(byte b) => (uint)((b | 0x20) - 'a') <= 'z' - 'a';
