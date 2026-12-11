# Task 5: `wordfreq` (text processing)

**Arguments:** `path` to an ASCII text file (`data/text-small.txt` ~ 256 KB,
`data/text-default.txt` ~ 32 MB, both created by `bench gen`).

1. Read the file (all at once or streamed, your choice).
2. A **word** is a maximal run of ASCII letters `A-Z a-z`. Everything else (digits, spaces,
   punctuation, apostrophes, newlines) separates words. Convert words to lower case.
3. Count occurrences of each word with the standard hash map / dictionary.
4. Sort the distinct words by **count descending, then word ascending** (byte-wise), and take
   the first 10.

**Output** (exactly 12 lines):

```
total=<total number of words>
unique=<number of distinct words>
<word1> <count1>
...
<word10> <count10>
```
