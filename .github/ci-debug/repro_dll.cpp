// TEMPORARY (branch win-sched-debug only; delete with the branch).
//
// The statements of repro.cpp, in a function of a DLL that host.c loads at run
// time, which is how R loads a package's DLL.
#include "Highs.h"

#ifdef _WIN32
#define PROBE_API extern "C" __declspec(dllexport)
#else
#define PROBE_API extern "C"
#endif

PROBE_API int probe(int) {
  Highs highs;
  highs.setOptionValue("output_flag", false);
  highs.setOptionValue("threads", 2);
  highs.addVar(0.0, kHighsInf);
  highs.changeColCost(0, 1.0);
  highs.run();
  Highs::resetThreadScheduler(true);  // the worker thread ends here
  return 0;
}
