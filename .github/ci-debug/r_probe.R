## TEMPORARY (branch win-sched-debug only; delete with the branch).
## The R package `highs` from CRAN: a run at threads = 1, a reset, a run at
## threads = 2, then a reset of that 2-thread scheduler, which is the call
## that ends R with a segmentation fault on Windows. Each call is announced on
## stderr before and after, so the last BEFORE line names the call.
say <- function(...) message(sprintf(...))
say("highs %s, R %s, %s", as.character(packageVersion("highs")), getRversion(),
    R.version$platform)

## min x1 + x2  s.t.  x1 + x2 >= 2,  x >= 0   (optimum 2)
new_lp_solver <- function(threads) {
  model <- highs::highs_model(L = c(1, 1), lower = c(0, 0), upper = c(Inf, Inf),
                              A = matrix(c(1, 1), 1), lhs = 2, rhs = Inf)
  s <- highs::hi_new_solver(model)
  highs::hi_solver_set_options(s, highs::highs_control())   # threads = 1
  if (!identical(threads, 1L)) highs::hi_solver_set_option(s, "threads", threads)
  s
}

run <- function(label, s) {
  say("BEFORE %s", label)
  st <- highs::hi_solver_run(s)
  say("AFTER  %s: run status %d, model status %d", label, as.integer(st),
      as.integer(highs::hi_solver_status(s)))
}

reset <- function(label) {
  say("BEFORE %s hi_reset_global_scheduler(TRUE)", label)
  highs::hi_reset_global_scheduler(TRUE)
  say("AFTER  %s hi_reset_global_scheduler(TRUE)", label)
}

s1 <- new_lp_solver(1L)
run("S1 run, threads = 1", s1)
reset("R1 (1-thread scheduler)")
s2 <- new_lp_solver(2L)
run("S2 run, threads = 2", s2)
reset("R2 (2-thread scheduler)")
s3 <- new_lp_solver(1L)
run("S3 run, threads = 1", s3)

## Larger schedulers, several times: 4 threads (3 worker threads end at the
## reset), then 2, then 3.
solvers <- list(s1, s2, s3)
for (cycle in 1:5) {
  for (threads in c(4L, 2L, 3L)) {
    reset(sprintf("cycle %d, before threads = %d", cycle, threads))
    s <- new_lp_solver(threads)
    solvers[[length(solvers) + 1L]] <- s
    run(sprintf("cycle %d run, threads = %d", cycle, threads), s)
  }
}
reset("last (3-thread scheduler)")
say("PROBE DONE")
