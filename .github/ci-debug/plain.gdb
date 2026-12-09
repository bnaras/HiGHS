# TEMPORARY (branch win-sched-debug only; delete with the branch).
#
# gdb commands: run the program with no breakpoints.  A process started by a
# debugger gets the Windows debug heap, which overwrites freed memory, so a
# read of freed memory that goes unnoticed in a plain run shows up here.
#
#   gdb -batch -x plain.gdb --args <program> <arguments>
set pagination off
set confirm off
set print thread-events off
run
printf "=== the program has stopped or ended\n"
info threads
thread apply all bt 12
