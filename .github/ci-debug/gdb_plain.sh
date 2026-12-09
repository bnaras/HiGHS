#!/bin/bash
# TEMPORARY (branch win-sched-debug only; delete with the branch).
#
# Runs a program several times under gdb with no breakpoints (plain.gdb), each
# run with a time limit, and reports how each run ended.
#
#   gdb_plain.sh <runs> <program> <arguments>
#
# The time limit of a run is GDB_PLAIN_LIMIT seconds (300 if not set). The
# full output of the first run that does not end normally is printed. With
# GDB_PLAIN_STRICT=1, the exit code is 1 unless every run ended normally.
here=$(cd "$(dirname "$0")" && pwd)
if command -v cygpath >/dev/null 2>&1; then here=$(cygpath -m "$here"); fi
runs=$1
shift

seconds=${GDB_PLAIN_LIMIT:-300}
limit=()
if timeout --version 2>/dev/null | grep -q -i coreutils; then
    limit=(timeout -k 10 "$seconds")
fi

out=gdb_plain.$$.out
normal=0
shown=0
for i in $(seq 1 "$runs"); do
    "${limit[@]}" gdb -batch -x "$here/plain.gdb" --args "$@" > "$out" 2>&1
    rc=$?
    line=$(grep -a 'exited normally\|exited with code\|received signal\|Critical error' "$out" | head -n 1)
    if [ $rc -eq 124 ] || [ $rc -eq 137 ]; then line="NO END WITHIN $seconds s (stopped) $line"; fi
    echo "gdb run $i of $runs: ${line:-no result line, gdb exit code $rc}"
    case "$line" in
        *'exited normally'*) normal=$((normal + 1)) ;;
        *)
            if [ $shown -eq 0 ]; then
                shown=1
                echo "--- output of run $i"
                cat "$out"
                echo "--- end of the output of run $i"
            fi
            ;;
    esac
    if [ -n "$GDB_PLAIN_TAIL" ]; then
        echo "--- last lines of the program's output, run $i"
        grep -a -v '^\[' "$out" | tail -n "$GDB_PLAIN_TAIL"
    fi
done
rm -f "$out"
echo "=== GDB PLAIN RESULT: $normal of $runs runs ended normally: $*"
if [ "$GDB_PLAIN_STRICT" = 1 ] && [ "$normal" -ne "$runs" ]; then exit 1; fi
exit 0
