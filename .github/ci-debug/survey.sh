#!/bin/bash
# TEMPORARY (branch win-sched-debug only; delete with the branch).
#
# Which compilers show the crash at a scheduler reset?  Builds HiGHS as a
# static library with the compiler in use, then builds and runs, once for each
# way of linking that is asked for:
#
#   repro      the short program of the report to HiGHS (repro.cpp)
#   repro_dll  its statements in a DLL that host.c loads (repro_dll.cpp)
#   tls_exe    no HiGHS at all: a thread_local object with a destructor
#   tls_dll    the same in a DLL
#
# Each of them several times plain, and several times under gdb with no
# breakpoints (gdb_plain.sh).
#
#   survey.sh <work dir> <cmake generator> <label> <mode>...
#
# The modes:
#   default  the compiler's own choice of runtime libraries
#   static   -static for executables and DLLs
#   rtools   -static-libgcc for DLLs, as in the earlier runs with R's compiler
#
# Environment:
#   SURVEY_JOBS   parallel build jobs (default 4)
#   SURVEY_PLAIN  plain runs of each program (default 5)
#   SURVEY_GDB    runs of each program under gdb (default 10)
#
# The compiler and its flags come from CC, CXX, CFLAGS, CXXFLAGS, as usual.
# The exit code is 1 only if something does not build.

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
work=$1
generator=$2
label=$3
jobs=${SURVEY_JOBS:-4}
plain_runs=${SURVEY_PLAIN:-5}
gdb_runs=${SURVEY_GDB:-10}

if [ $# -lt 4 ]; then
    echo "usage: survey.sh <work dir> <cmake generator> <label> <mode>..."
    exit 2
fi
shift 3
mkdir -p "$work" || exit 2
work=$(cd "$work" && pwd)

# cmake is a native program on Windows: give it native paths.
here_native=$here
if command -v cygpath >/dev/null 2>&1; then
    here_native=$(cygpath -m "$here")
    root=$(cygpath -m "$root")
    work=$(cygpath -m "$work")
fi

limit=()
if timeout --version 2>/dev/null | grep -q -i coreutils; then
    limit=(timeout -k 10 120)
fi

echo "=== TOOLS ($label)"
for tool in cmake make ninja gcc g++ gdb nm objdump; do
    printf '%-8s %s\n' "$tool" "$(command -v $tool 2>/dev/null || echo '(none)')"
done
cmake --version | head -n 1
if command -v g++ >/dev/null 2>&1; then g++ -v 2>&1 | tail -n 6; fi
echo "CC='$CC' CXX='$CXX'"
echo "CFLAGS='$CFLAGS'"
echo "CXXFLAGS='$CXXFLAGS'"

echo "=== BUILD HiGHS (static library)"
cmake -S "$root" -B "$work/build-highs" -G "$generator" \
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
tail -n 8 "$work/highs-configure.log"
if [ $rc -ne 0 ]; then
    echo "HiGHS configure failed ($rc)"
    cat "$work/highs-configure.log"
    exit 1
fi

cmake --build "$work/build-highs" --config Release --parallel "$jobs" \
    --target install --verbose > "$work/highs-build.log" 2>&1
rc=$?
# One compile line, to show the compiler and flags in use.
grep -v 'Building' "$work/highs-build.log" | \
    grep -m 1 'HighsTaskExecutor.cpp\|unity_0_cxx' | cut -c 1-1500
tail -n 3 "$work/highs-build.log"
if [ $rc -ne 0 ]; then
    echo "HiGHS build failed ($rc)"
    tail -n 80 "$work/highs-build.log"
    exit 1
fi
echo "=== the scheduler handle in the sources"
grep -n 'disposeAtThreadExit\|~ExecutorHandle' "$root/highs/parallel/HighsTaskExecutor.h"

library() {
    for ext in dll dylib so; do
        if [ -f "$1.$ext" ]; then echo "./$1.$ext"; return; fi
    done
    echo "./$1.dll"
}

summary=""

# survey_one <mode> <name> <program> <arguments>
survey_one() {
    mode=$1
    name=$2
    shift 2
    echo
    echo "=== PLAIN ($label, $mode) $*"
    ok=0
    codes=""
    shown=0
    for i in $(seq 1 "$plain_runs"); do
        "${limit[@]}" "$@" > plain.out 2>&1
        rc=$?
        codes="$codes $rc"
        if [ $rc -eq 0 ]; then
            ok=$((ok + 1))
        elif [ $shown -eq 0 ]; then
            shown=1
            echo "--- output of plain run $i (exit code $rc)"
            tail -n 30 plain.out
        fi
    done
    echo "plain exit codes:$codes"
    gdb_result="no gdb here"
    if command -v gdb >/dev/null 2>&1; then
        echo "=== GDB ($label, $mode) $*"
        GDB_PLAIN_LIMIT=120 bash "$here/gdb_plain.sh" "$gdb_runs" "$@" > gdb.out 2>&1
        cat gdb.out
        gdb_result=$(grep -a 'GDB PLAIN RESULT' gdb.out | sed 's/^=== GDB PLAIN RESULT: \([0-9]* of [0-9]*\).*/\1/')
        gdb_result="under gdb $gdb_result ended normally"
        signal=$(grep -a -m 1 'received signal' gdb.out | sed 's/.*received signal \([A-Z]*\).*/\1/')
        if [ -n "$signal" ]; then gdb_result="$gdb_result ($signal)"; fi
    fi
    summary="$summary$(printf 'SURVEY %-16s %-8s %-10s plain %d of %d ended with 0; %s' \
        "$label" "$mode" "$name" "$ok" "$plain_runs" "$gdb_result")
"
}

for mode in "$@"; do
    case "$mode" in
        default) flags=() ;;
        static)  flags=(-DCMAKE_EXE_LINKER_FLAGS=-static -DCMAKE_SHARED_LINKER_FLAGS=-static) ;;
        rtools)  flags=(-DCMAKE_SHARED_LINKER_FLAGS=-static-libgcc) ;;
        *) echo "unknown mode $mode"; exit 2 ;;
    esac
    echo
    echo "=== BUILD PROGRAMS ($label, $mode): ${flags[*]}"
    cmake -S "$here_native" -B "$work/probe-$mode" -G "$generator" \
        -DCMAKE_PREFIX_PATH="$work/install" \
        -DCMAKE_BUILD_TYPE=Release "${flags[@]}" > "$work/probe-$mode-configure.log" 2>&1
    rc=$?
    if [ $rc -ne 0 ]; then
        echo "configure failed ($rc)"
        cat "$work/probe-$mode-configure.log"
        exit 1
    fi
    cmake --build "$work/probe-$mode" --config Release --verbose \
        --target repro repro_dll tls_exe tls_dll host > "$work/probe-$mode-build.log" 2>&1
    rc=$?
    # The link lines.
    grep -a ' -o bin\| -o [^ ]*bin/' "$work/probe-$mode-build.log" | grep -v ' -c ' | cut -c 1-700
    if [ $rc -ne 0 ]; then
        echo "build failed ($rc)"
        tail -n 80 "$work/probe-$mode-build.log"
        exit 1
    fi

    cd "$work/probe-$mode/bin" || exit 1
    ls -l
    if [ -f repro.exe ]; then
        if command -v objdump >/dev/null 2>&1; then
            echo "=== DLLs that repro.exe needs ($label, $mode)"
            objdump -p repro.exe | grep -i 'DLL Name'
            echo "=== DLLs that repro_dll.dll needs ($label, $mode)"
            objdump -p repro_dll.dll | grep -i 'DLL Name'
        fi
        if command -v nm >/dev/null 2>&1; then
            echo "=== thread_local support in repro.exe ($label, $mode)"
            echo "symbols with emutls in the name: $(nm repro.exe | grep -c -i emutls)"
            nm repro.exe | grep -i ' emutls_destroy\| __emutls_get_address\|cxa_thread_atexit\|tls_atexit\|_tls_index\|_tls_used' | head -n 20
        fi
    fi

    survey_one "$mode" repro ./repro
    survey_one "$mode" repro_dll ./host "$(library repro_dll)" 0
    survey_one "$mode" tls_exe ./tls_exe 1
    survey_one "$mode" tls_dll ./host "$(library tls_dll)" 1
done

echo
echo "=== SURVEY SUMMARY"
printf '%s' "$summary"
exit 0
