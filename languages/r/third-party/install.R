# Installs the R third-party variants' packages into build/R-lib from the Posit Package Manager
# snapshot of 2026-12-09 (a dated CRAN snapshot, so every OS gets the same versions; binaries on
# Windows, macOS and Ubuntu), then checks them against LOCK.txt. Run from the repo root:
#   Rscript --vanilla languages/r/third-party/install.R
lib <- file.path(getwd(), "build", "R-lib")
dir.create(lib, recursive = TRUE, showWarnings = FALSE)
snap <- "https://packagemanager.posit.co/cran/2026-12-09"
if (Sys.info()[["sysname"]] == "Linux") {
  codename <- sub("^VERSION_CODENAME=", "", grep("^VERSION_CODENAME=", readLines("/etc/os-release"), value = TRUE))
  snap <- sprintf("https://packagemanager.posit.co/cran/__linux__/%s/2026-12-09", codename)
}
# PPM serves Linux binaries only to a user agent that names the R version and platform.
options(HTTPUserAgent = sprintf("R/%s R (%s)", getRversion(),
        paste(getRversion(), R.version$platform, R.version$arch, R.version$os)))
want <- c("plumber", "jsonlite", "readr", "dplyr", "httr2", "magick")
install.packages(want, lib = lib, repos = snap, dependencies = c("Depends", "Imports", "LinkingTo"))
lock <- read.table("languages/r/third-party/LOCK.txt", col.names = c("pkg", "ver"), colClasses = "character")
got <- installed.packages(lib.loc = lib)[, "Version"]
bad <- lock$pkg[is.na(got[lock$pkg]) | got[lock$pkg] != lock$ver]
if (length(bad)) stop("not as locked: ", paste(bad, got[bad], collapse = ", "))
cat("build/R-lib matches LOCK.txt:", nrow(lock), "packages\n")
