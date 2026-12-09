if (interactive() || any(!c("package:highs", "package:tinytest") %in% search())) {
    library("tinytest")
    library("highs")
}


test_version <- function() {
    solver <- example_solver("LP")
    v <- hi_solver_version(solver)
    expect_true(is.character(v))
    expect_true(nchar(v) > 0)
    expect_true(grepl("^[0-9]+\\.[0-9]+\\.[0-9]+", v))
}


test_run_time <- function() {
    solver <- example_solver("LP")
    hi_solver_run(solver)
    rt <- hi_solver_get_run_time(solver)
    expect_true(is.numeric(rt))
    expect_true(rt >= 0)
}


test_presolve <- function() {
    solver <- example_solver("LP")
    status <- hi_solver_presolve(solver)
    expect_equal(status, 0L)
}


test_read_model <- function() {
    # Write a model, then read it back into a fresh solver
    solver <- example_solver("LP")
    temp_file <- tempfile(fileext = ".mps")
    hi_solver_write_model(solver, temp_file)

    solver2 <- hi_new_solver(highs_model(L = 0))
    status <- hi_solver_read_model(solver2, temp_file)
    expect_equal(status, 0L)
    expect_equal(hi_solver_get_num_col(solver2), hi_solver_get_num_col(solver))
    expect_equal(hi_solver_get_num_row(solver2), hi_solver_get_num_row(solver))
    unlink(temp_file)
}


test_reset_thread_scheduler <- function() {
    qp <- function() highs_solve(Q = diag(2), L = c(-1, -1), lower = c(0, 0),
                                 upper = c(10, 10))$status
    # The new name and the former one both reset the scheduler.  After a
    # reset, a solver-API run at the default threads builds a new scheduler;
    # the next highs_solve() must still size its own (it used to skip its
    # reset and return status 0, "Not Set").
    for (reset in list(hi_reset_thread_scheduler, hi_reset_global_scheduler)) {
        expect_equal(qp(), 7L)
        expect_null(reset(TRUE))
        expect_equal(hi_solver_run(example_solver("LP")), 0L)
        expect_equal(qp(), 7L)
    }
    expect_error(hi_reset_thread_scheduler(NA))
}


test_solver_api_threads_change <- function() {
    # A solver-API run or presolve whose threads option differs from the
    # scheduler's size resets the scheduler first, with no reset by the user
    # (HiGHS used to refuse it: status -1, model status 0, "Not Set").
    # CRAN allows two cores, hence 1 and 2.  Each loop changes the count at
    # least once whether or not the scheduler was resized before it.
    for (threads in c(2L, 1L, 2L)) {
        solver <- example_solver("LP")
        hi_solver_set_option(solver, "threads", threads)
        expect_equal(hi_solver_run(solver), 0L)
        expect_equal(hi_solver_status(solver), 7L)
    }
    for (threads in c(1L, 2L)) {
        solver <- example_solver("MILP")
        hi_solver_set_option(solver, "threads", threads)
        expect_equal(hi_solver_presolve(solver), 0L)
    }
}


test_version()
test_run_time()
test_presolve()
test_read_model()
# Not on Windows: both tests reset a thread scheduler that has more than one
# thread, and there that ends R with a segmentation fault.  With the compiler
# R uses on Windows (Rtools 4.5, GCC 14.3), the thread_local objects of a
# thread that ends are freed before their destructors run (GCC bug 80816),
# and the handle HiGHS keeps in each scheduler thread is such an object.
if (.Platform$OS.type != "windows") {
    test_reset_thread_scheduler()
    test_solver_api_threads_change()
}
