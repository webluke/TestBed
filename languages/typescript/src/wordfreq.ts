// Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
//
// Approach: read the whole file as a latin1 string (one byte = one UTF-16 code unit, so no
// decoding cost and no invalid-UTF-8 surprises), lower-case it in one call, then scan it with
// charCodeAt: a word is a run of 'a'..'z'. Each word is counted in a Map<string, number>.
// Entries are sorted by count descending, then word ascending.
//
// TypeScript notes: toLowerCase() on latin1 text only turns A-Z into a-z as far as this task
// cares (accented capitals become accented lower-case letters, which are still separators).
// The `<` operator on strings compares UTF-16 code units, which is byte order for ASCII.
// A manual scan is used instead of text.match(/[a-z]+/g) to avoid building a 5-million-element
// array of matches first; both give the same result.

import { readFileSync } from "node:fs";
import process from "node:process";

type Entry = [word: string, count: number];

function countWords(text: string): { total: number; counts: Map<string, number> } {
  const counts = new Map<string, number>();
  let total = 0;
  let start = -1; // index where the current word began, or -1 between words

  for (let i = 0; i <= text.length; i++) {
    const c = i < text.length ? text.charCodeAt(i) : 0; // 0 = sentinel that ends the last word
    if (c >= 97 && c <= 122) {
      if (start < 0) start = i;
    } else if (start >= 0) {
      const word = text.slice(start, i);
      counts.set(word, (counts.get(word) ?? 0) + 1);
      total++;
      start = -1;
    }
  }
  return { total, counts };
}

function byCountThenWord(x: Entry, y: Entry): number {
  if (x[1] !== y[1]) return y[1] - x[1];
  return x[0] < y[0] ? -1 : x[0] > y[0] ? 1 : 0;
}

const text = readFileSync(process.argv[2], "latin1").toLowerCase();
const { total, counts } = countWords(text);
const top: Entry[] = [...counts].sort(byCountThenWord).slice(0, 10);

const lines: string[] = [`total=${total}`, `unique=${counts.size}`];
for (const [word, count] of top) lines.push(`${word} ${count}`);
console.log(lines.join("\n"));
