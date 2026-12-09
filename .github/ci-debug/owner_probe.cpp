// TEMPORARY (branch win-sched-debug only; delete with the branch).
//
// HiGHS alone, no R.  A thread that uses HiGHS and then ends, with no reset
// of the scheduler: the scheduler it created must be released when it ends,
// that is, its worker threads must stop.  This is the job of the destructor
// that runs at the end of the thread that created the scheduler.
//
// Each round starts such a thread (4 scheduler threads, so 3 workers), waits
// for it, and reports the number of threads of the process.  If the workers
// are not stopped, the count grows by 3 a round.
//
// Built twice: as an executable, and (with PROBE_DLL) as a DLL that host.c
// loads at run time, which is how R loads a package.
#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <tlhelp32.h>
#elif defined(__APPLE__)
#include <libproc.h>
#include <unistd.h>
#endif

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <thread>

#include "Highs.h"

#if defined(_WIN32) && defined(PROBE_DLL)
#define PROBE_API extern "C" __declspec(dllexport)
#else
#define PROBE_API extern "C"
#endif

// Number of threads of this process, or -1 where it is not implemented.
static int thread_count() {
#if defined(_WIN32)
  HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return -1;
  THREADENTRY32 entry;
  entry.dwSize = sizeof(entry);
  const DWORD pid = GetCurrentProcessId();
  int count = 0;
  if (Thread32First(snapshot, &entry)) {
    do {
      if (entry.th32OwnerProcessID == pid) ++count;
    } while (Thread32Next(snapshot, &entry));
  }
  CloseHandle(snapshot);
  return count;
#elif defined(__APPLE__)
  struct proc_taskinfo info;
  if (proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &info, sizeof(info)) !=
      static_cast<int>(sizeof(info)))
    return -1;
  return info.pti_threadnum;
#else
  return -1;
#endif
}

// min x1 + x2  s.t.  x1 + x2 >= 2,  x >= 0   (optimum 2), at threads = 4
static void solve_in_this_thread(int round) {
  Highs highs;
  highs.setOptionValue("output_flag", false);
  highs.setOptionValue("threads", 4);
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
  highs.passModel(lp);
  const HighsStatus run_status = highs.run();
  std::fprintf(stderr,
               "   round %d, in the thread: run %d, objective %g, scheduler "
               "threads %d, process threads %d\n",
               round, static_cast<int>(run_status), highs.getObjectiveValue(),
               static_cast<int>(Highs::getThreadSchedulerNumThreads()),
               thread_count());
  std::fflush(stderr);
}

PROBE_API int probe(int rounds) {
  const int before = thread_count();
  std::fprintf(stderr, "HiGHS %s; process threads at the start: %d\n",
               highsVersion(), before);
  std::fflush(stderr);
  int after = before;
  for (int round = 1; round <= rounds; ++round) {
    std::fprintf(stderr, "BEFORE round %d\n", round);
    std::fflush(stderr);
    std::thread owner(solve_in_this_thread, round);
    owner.join();
    // The workers are detached when their scheduler is released: give them
    // time to end.
    std::this_thread::sleep_for(std::chrono::milliseconds(500));
    after = thread_count();
    std::fprintf(stderr, "AFTER  round %d: process threads %d\n", round, after);
    std::fflush(stderr);
  }
  const bool leak = before >= 0 && after - before >= rounds;
  std::fprintf(stderr, "PROBE DONE: process threads %d -> %d%s\n", before,
               after, leak ? " (WORKER THREADS LEFT RUNNING)" : "");
  std::fflush(stderr);
  return leak ? 3 : 0;
}

#ifndef PROBE_DLL
int main(int argc, char** argv) {
  return probe(argc > 1 ? std::atoi(argv[1]) : 3);
}
#endif
