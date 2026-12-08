// TEMPORARY (branch win-sched-debug only; delete with the branch).
//
// HiGHS alone, no R.  Runs a small LP and resets the thread scheduler in the
// order that kills R on Windows with the R package `highs`: there, resetting a
// scheduler that has more than one thread ends the process with a
// segmentation fault, while resetting a 1-thread scheduler is fine.
//
// Every step is announced on stderr before and after, so that if the process
// dies, the last BEFORE line names the step.
//
// Built twice: as an executable, and (with PROBE_DLL) as a DLL that host.c
// loads at run time, which is how R loads a package.
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <thread>
#include <vector>

#include "Highs.h"

#if defined(_WIN32) && defined(PROBE_DLL)
#define PROBE_API extern "C" __declspec(dllexport)
#else
#define PROBE_API extern "C"
#endif

// The solvers stay alive across the resets, as R's solver objects do.
static std::vector<std::unique_ptr<Highs>> solvers;

// min x1 + x2  s.t.  x1 + x2 >= 2,  x >= 0   (optimum 2)
static void solve(const char* label, int threads) {
  std::fprintf(stderr, "BEFORE %s\n", label);
  std::fflush(stderr);
  solvers.emplace_back(new Highs());
  Highs& highs = *solvers.back();
  highs.setOptionValue("output_flag", false);
  highs.setOptionValue("threads", threads);
  HighsLp lp;
  lp.num_col_ = 2;
  lp.num_row_ = 1;
  lp.col_cost_ = {1.0, 1.0};
  lp.col_lower_ = {0.0, 0.0};
  lp.col_upper_ = {kHighsInf, kHighsInf};
  lp.row_lower_ = {2.0};
  lp.row_upper_ = {kHighsInf};
  lp.a_matrix_.format_ = MatrixFormat::kColwise;
  lp.a_matrix_.start_ = {0, 1, 2};
  lp.a_matrix_.index_ = {0, 0};
  lp.a_matrix_.value_ = {1.0, 1.0};
  const HighsStatus pass_status = highs.passModel(lp);
  const HighsStatus run_status = highs.run();
  std::fprintf(
      stderr,
      "AFTER  %s: pass %d, run %d, model status %s, objective %g, "
      "scheduler threads %d\n",
      label, static_cast<int>(pass_status), static_cast<int>(run_status),
      highs.modelStatusToString(highs.getModelStatus()).c_str(),
      highs.getObjectiveValue(),
      static_cast<int>(Highs::getThreadSchedulerNumThreads()));
  std::fflush(stderr);
}

static void reset(const char* label, bool blocking) {
  std::fprintf(stderr, "BEFORE %s: reset (%s) of a scheduler with %d threads\n",
               label, blocking ? "blocking" : "not blocking",
               static_cast<int>(Highs::getThreadSchedulerNumThreads()));
  std::fflush(stderr);
  Highs::resetThreadScheduler(blocking);
  // A reset that does not block detaches the worker threads: give them time
  // to end, so that a failure at their end shows up here.
  if (!blocking) std::this_thread::sleep_for(std::chrono::milliseconds(500));
  std::fprintf(stderr, "AFTER  %s: scheduler threads %d\n", label,
               static_cast<int>(Highs::getThreadSchedulerNumThreads()));
  std::fflush(stderr);
}

PROBE_API int probe(int blocking) {
  std::fprintf(stderr, "HiGHS %s; resets are %s\n", highsVersion(),
               blocking ? "blocking" : "not blocking");
  std::fflush(stderr);
  solve("S1 run, threads = 1", 1);
  reset("R1", blocking != 0);
  solve("S2 run, threads = 2", 2);
  reset("R2", blocking != 0);  // R dies here
  solve("S3 run, threads = 1", 1);
  reset("R3", blocking != 0);
  solve("S4 run, threads = 2", 2);
  reset("R4", blocking != 0);
  solve("S5 run, threads = 4", 4);
  reset("R5", blocking != 0);
  std::fprintf(stderr, "PROBE DONE\n");
  std::fflush(stderr);
  return 0;
}

#ifndef PROBE_DLL
int main(int argc, char** argv) {
  return probe(argc > 1 ? std::atoi(argv[1]) : 1);
}
#endif
