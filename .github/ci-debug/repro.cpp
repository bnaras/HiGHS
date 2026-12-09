#include "Highs.h"
int main() {
  Highs highs;
  highs.setOptionValue("output_flag", false);
  highs.setOptionValue("threads", 2);
  highs.addVar(0.0, kHighsInf);
  highs.changeColCost(0, 1.0);
  highs.run();
  Highs::resetThreadScheduler(true);  // the worker thread ends here
  return 0;
}
