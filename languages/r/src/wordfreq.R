# Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
#
# Approach: read the whole file as one string, lower-case it, and split it on runs of
# non-letters with strsplit() (a leading separator yields one empty string, which is
# dropped). The default regex engine (TRE) is used on purpose: with perl = TRUE, strsplit
# on one 32 MB string is quadratic in R 4.6 (minutes instead of well under a second).
# Counting uses R's hashing primitives: unique() gives the distinct words,
# match() maps every word to its slot through a hash table, and tabulate() counts the
# slots. order(-count, word, method = "radix") sorts count descending, then word ascending
# in C-locale byte order (the default method would use the locale's collation instead).

path <- commandArgs(trailingOnly = TRUE)[1]

text <- readChar(path, nchars = file.size(path), useBytes = TRUE)
words <- strsplit(tolower(text), "[^a-z]+")[[1]]
words <- words[nzchar(words)]

distinct <- unique(words)
counts <- tabulate(match(words, distinct), nbins = length(distinct))

top <- head(order(-counts, distinct, method = "radix"), 10)
cat(sprintf("total=%d\n", length(words)))
cat(sprintf("unique=%d\n", length(distinct)))
cat(sprintf("%s %d\n", distinct[top], counts[top]), sep = "")
