// TEMPORARY (branch win-sched-debug only; delete with the branch).
//
// No HiGHS at all.  The pattern of HiGHS's scheduler, reduced to the
// toolchain: a thread_local object that has a destructor, used by a thread
// that ends while the process goes on.  HiGHS's worker thread does this at a
// scheduler reset (HighsTaskExecutor::ExecutorHandle in
// highs/parallel/HighsTaskExecutor.cpp).
//
// If this fails with a toolchain, the fault is in the toolchain's handling of
// thread_local destructors, not in HiGHS.
//
// Built twice: as an executable, and (with PROBE_DLL) as a DLL that host.c
// loads at run time.
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <thread>

#if defined(_WIN32) && defined(PROBE_DLL)
#define PROBE_API extern "C" __declspec(dllexport)
#else
#define PROBE_API extern "C"
#endif

static std::atomic<int> disposed{0};
static std::atomic<int> destroyed{0};

#ifdef _MSC_VER
#define PROBE_NOINLINE __declspec(noinline)
#else
#define PROBE_NOINLINE __attribute__((noinline))
#endif

struct Handle {
  int* ptr{nullptr};
  bool isMain{false};

  // Not inline, so that a debugger can stop in it (trace.gdb).
  PROBE_NOINLINE void dispose();
  ~Handle() {
    dispose();
    ++destroyed;
  }
};

void Handle::dispose() {
  if (ptr == nullptr) return;
  delete ptr;
  ptr = nullptr;
  ++disposed;
}

// File-level statics, as HiGHS has them on Windows.
static thread_local int* threadLocalPlain{nullptr};
static thread_local Handle threadLocalHandle{};

static void worker(int id, bool dispose_first) {
  Handle& handle = threadLocalHandle;
  handle.ptr = new int(id);
  threadLocalPlain = handle.ptr;
  // HiGHS's worker disposes of its handle itself before it ends, so the
  // destructor then finds nothing to do.  The second form leaves the work to
  // the destructor.
  if (dispose_first) handle.dispose();
}

PROBE_API int probe(int n) {
  std::fprintf(stderr, "thread_local probe: %d threads of each form\n", n);
  std::fflush(stderr);
  threadLocalHandle.isMain = true;
  for (int form = 0; form < 2; ++form) {
    const bool dispose_first = form == 0;
    for (int i = 0; i < n; ++i) {
      std::fprintf(stderr, "BEFORE thread %d (%s)\n", i,
                   dispose_first ? "disposes itself" : "left to destructor");
      std::fflush(stderr);
      std::thread thread(worker, i, dispose_first);
      thread.join();
      std::fprintf(stderr, "AFTER  thread %d: disposed %d, destroyed %d\n", i,
                   disposed.load(), destroyed.load());
      std::fflush(stderr);
    }
  }
  std::fprintf(stderr, "PROBE DONE\n");
  std::fflush(stderr);
  return 0;
}

#ifndef PROBE_DLL
int main(int argc, char** argv) {
  return probe(argc > 1 ? std::atoi(argv[1]) : 4);
}
#endif
