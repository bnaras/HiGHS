/* TEMPORARY (branch win-sched-debug only; delete with the branch).
 *
 * Loads a library at run time and calls its `int probe(int)`, which is how R
 * loads a package's DLL.   Usage: host <library> <integer>
 */
#include <stdio.h>
#include <stdlib.h>

#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif

typedef int (*probe_fn)(int);

int main(int argc, char** argv) {
  probe_fn probe = NULL;
  int arg, rc;
  if (argc < 3) {
    fprintf(stderr, "usage: host <library> <integer>\n");
    return 2;
  }
  arg = atoi(argv[2]);
#ifdef _WIN32
  {
    HMODULE lib = LoadLibraryA(argv[1]);
    if (lib == NULL) {
      fprintf(stderr, "host: cannot load %s (error %lu)\n", argv[1],
              (unsigned long)GetLastError());
      return 2;
    }
    probe = (probe_fn)(void (*)(void))GetProcAddress(lib, "probe");
  }
#else
  {
    void* lib = dlopen(argv[1], RTLD_NOW);
    if (lib == NULL) {
      fprintf(stderr, "host: cannot load %s (%s)\n", argv[1], dlerror());
      return 2;
    }
    probe = (probe_fn)dlsym(lib, "probe");
  }
#endif
  if (probe == NULL) {
    fprintf(stderr, "host: no `probe` in %s\n", argv[1]);
    return 2;
  }
  fprintf(stderr, "host: loaded %s, calling probe(%d)\n", argv[1], arg);
  fflush(stderr);
  rc = probe(arg);
  fprintf(stderr, "host: probe returned %d\n", rc);
  fflush(stderr);
  return rc;
}
