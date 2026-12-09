## TEMPORARY (branch win-sched-debug only; delete with the branch).
## All tests of the installed R package `highs`; a failure ends R with status 1.
r <- tinytest::test_package("highs")
d <- as.data.frame(r)
cat("RESULTS:", nrow(d), "passed:", sum(d$result, na.rm = TRUE), "\n")
if (!tinytest::all_pass(r)) {
  print(d[!(d$result %in% TRUE), ])
  quit(status = 1)
}
cat("TESTS DONE\n")
