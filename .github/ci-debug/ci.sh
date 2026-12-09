#!/bin/bash
# TEMPORARY (branch win-sched-debug only; delete with the branch).
#
# Builds HiGHS as a static library with the options the R package `highs`
# uses, builds the probes against it, and runs them.
#
#   ci.sh <work dir> [<cmake generator>]
#
# Environment:
#   PROBE_JOBS         parallel build jobs (default 4)
#   PROBE_CMAKE_ARGS   extra cmake arguments for the probes
#   PROBE_GDB_PLAIN    number of runs of each DLL probe under gdb, no breakpoints
#   PROBE_GDB_TRACE    if set, the DLL probes under gdb with trace.gdb
#
# The compiler and its flags come from CC, CXX, CFLAGS, CXXFLAGS, as usual.

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
work=$1
generator=$2
jobs=${PROBE_JOBS:-4}

if [ -z "$work" ]; then
    echo "usage: ci.sh <work dir> [<cmake generator>]"
    exit 2
fi
mkdir -p "$work" || exit 2
work=$(cd "$work" && pwd)

# cmake is a native program on Windows: give it native paths.
if command -v cygpath >/dev/null 2>&1; then
    here=$(cygpath -m "$here")
    root=$(cygpath -m "$root")
    work=$(cygpath -m "$work")
fi

gen_args=()
if [ -n "$generator" ]; then gen_args=(-G "$generator"); fi

echo "=== TOOLS"
for tool in cmake make ninja gcc g++ cl gdb; do
    printf '%-6s %s\n' "$tool" "$(command -v $tool 2>/dev/null || echo '(none)')"
done
cmake --version | head -n 1
if command -v g++ >/dev/null 2>&1; then g++ --version | head -n 1; g++ -v 2>&1 | grep -i 'thread model\|configured with'; fi
echo "CC='$CC' CXX='$CXX'"
echo "CFLAGS='$CFLAGS'"
echo "CXXFLAGS='$CXXFLAGS'"

echo "=== BUILD HiGHS (static)"
cmake -S "$root" -B "$work/build-highs" "${gen_args[@]}" \
    -DCMAKE_INSTALL_PREFIX="$work/install" \
    -DCMAKE_POSITION_INDEPENDENT_CODE:bool=ON \
    -DBUILD_SHARED_LIBS:bool=OFF \
    -DBUILD_TESTING:bool=OFF \
    -DZLIB:bool=OFF \
    -DBUILD_EXAMPLES:bool=OFF \
    -DFAST_BUILD:bool=ON \
    -DCUPDLP_GPU:bool=OFF \
    -DUSE_DOTNET_STD_21:bool=OFF > "$work/highs-configure.log" 2>&1
rc=$?
tail -n 15 "$work/highs-configure.log"
if [ $rc -ne 0 ]; then echo "HiGHS configure failed ($rc)"; exit 1; fi

cmake --build "$work/build-highs" --config Release --parallel "$jobs" \
    --target install --verbose > "$work/highs-build.log" 2>&1
rc=$?
# One compile line, to show the compiler and flags in use.
grep -v 'Building' "$work/highs-build.log" | \
    grep -m 1 'HighsTaskExecutor.cpp\|unity_0_cxx' | cut -c 1-1500
tail -n 5 "$work/highs-build.log"
if [ $rc -ne 0 ]; then
    echo "HiGHS build failed ($rc)"
    tail -n 80 "$work/highs-build.log"
    exit 1
fi

echo "=== BUILD PROBES"
cmake -S "$here" -B "$work/build-probe" "${gen_args[@]}" \
    -DCMAKE_PREFIX_PATH="$work/install" \
    -DCMAKE_BUILD_TYPE=Release $PROBE_CMAKE_ARGS || exit 1
cmake --build "$work/build-probe" --config Release --verbose || exit 1

echo "=== RUN PROBES"
cd "$work/build-probe/bin" || exit 1
ls -l

library() {
    for ext in dll dylib so; do
        if [ -f "$1.$ext" ]; then echo "./$1.$ext"; return; fi
    done
    echo "./$1.dll"
}

summary=""
failed=0
run() {
    echo
    echo "=== RUN $*"
    "$@"
    rc=$?
    echo "=== EXIT $rc: $*"
    summary="$summary$(printf 'exit %3d  %s' "$rc" "$*")
"
    if [ $rc -ne 0 ]; then
        failed=1
        if command -v gdb >/dev/null 2>&1; then
            echo "=== GDB $*"
            bash "$here/gdb_plain.sh" 1 "$@"
        fi
    fi
}

run ./tls_exe 4
run ./host "$(library tls_dll)" 4
run ./sched_exe 1
run ./host "$(library sched_dll)" 1
run ./sched_exe 0
run ./host "$(library sched_dll)" 0
run ./owner_exe 3
run ./host "$(library owner_dll)" 3

# With PROBE_GDB_PLAIN=<runs> and a gdb: the DLL probes <runs> times each
# under gdb with no breakpoints (gdb_plain.sh).  The probe with no HiGHS is
# the control: where the compiler's runtime has the defect, it does not end
# normally.
if [ -n "$PROBE_GDB_PLAIN" ] && command -v gdb >/dev/null 2>&1; then
    for probe in "tls_dll 1" "sched_dll 1" "sched_dll 0" "owner_dll 2"; do
        set -- $probe
        echo
        echo "=== GDB PLAIN ./host $(library "$1") $2"
        bash "$here/gdb_plain.sh" "$PROBE_GDB_PLAIN" ./host "$(library "$1")" "$2" | tee gdb_plain.log
        summary="$summary$(grep 'GDB PLAIN RESULT' gdb_plain.log)
"
    done
fi

# With PROBE_GDB_TRACE=1 and a gdb: the DLL probes again under gdb with the
# breakpoints of trace.gdb, and the runtime's thread_local symbols.
if [ -n "$PROBE_GDB_TRACE" ] && command -v gdb >/dev/null 2>&1; then
    limit=()
    if timeout --version 2>/dev/null | grep -q -i coreutils; then
        limit=(timeout -k 10 300)
    fi
    echo
    echo "=== SYMBOLS in $(library sched_dll)"
    nm "$(library sched_dll)" | grep -i 'emutls\|cxa_thread_atexit\|tls_atexit' | head -n 40
    for probe in "tls_dll 1" "sched_dll 1" "owner_dll 2"; do
        set -- $probe
        echo
        echo "=== GDB TRACE ./host $(library "$1") $2"
        "${limit[@]}" gdb -batch -x "$here/trace.gdb" --args ./host "$(library "$1")" "$2"
        echo "=== GDB TRACE exit code $?"
    done
fi

echo
echo "=== SUMMARY"
printf '%s' "$summary"
exit $failed
