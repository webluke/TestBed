# Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
#
# Third-party variant "data-jsonlite-readr-dplyr": jsonlite 2.0.0 (CRAN) instead of the
# standard-library row's vectorised hand-written parser. fromJSON() simplifies the records array
# into a data frame (address becomes a nested data frame, tags a list column, a null note NA);
# strings come back as UTF-8 with escapes and surrogate pairs decoded, so nchar(type = "chars")
# counts code points. The output is the filtered data frame written by toJSON() as an array of
# row objects, digits = NA keeps every double exact. Sorting uses order(method = "radix"), which
# is byte order whatever the locale.
suppressPackageStartupMessages(library(jsonlite))

args <- commandArgs(trailingOnly = TRUE)
doc <- fromJSON(args[1])
r <- doc$records

city <- r$address$city
counts <- table(city)
top <- head(order(-as.vector(counts), names(counts), method = "radix"), 5)

picked <- which(r$active & r$score >= 90)
picked <- picked[order(-r$score[picked], r$id[picked], method = "radix")]
out <- data.frame(id = r$id[picked], name = r$name[picked], city = city[picked], score = r$score[picked])
con <- file(args[2], "wb")
writeLines(enc2utf8(as.character(toJSON(out, dataframe = "rows", digits = NA))), con, sep = "", useBytes = TRUE)
close(con)

notes <- r$notes[!is.na(r$notes)]
lines <- c(
  sprintf("records=%d", nrow(r)),
  sprintf("active=%d", sum(r$active)),
  sprintf("score_sum=%.2f", sum(r$score)),
  sprintf("unique_tags=%d", length(unique(unlist(r$tags)))),
  sprintf("note_codepoints=%.0f", sum(nchar(notes, type = "chars"))),
  sprintf("city=%s %d", names(counts)[top], as.vector(counts)[top]))
writeLines(enc2utf8(lines), useBytes = TRUE)
