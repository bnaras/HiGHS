# TEMPORARY (branch win-sched-debug only; delete with the branch).
#
# gdb commands: report, in order, every release of a thread's emulated
# thread_local storage (libgcc's emutls_destroy) and every call that disposes
# of a scheduler handle, with the handle's contents.  If a thread's storage is
# released before the destructor of its handle runs, the destructor reads
# released memory.
#
#   gdb -batch -x trace.gdb --args <program> <arguments>
set pagination off
set confirm off
set breakpoint pending on
set print thread-events off

# First argument in rcx (Windows x64 calling convention): the thread's array
# of thread_local objects.
break emutls_destroy
commands
silent
printf "=== TRACE emutls_destroy: thread %d, array %p\n", $_thread, $rcx
x/12gx $rcx
bt 5
continue
end

# HiGHS's handle.  The 8 bytes before it hold the address of its block.
break HighsTaskExecutor::ExecutorHandle::dispose
commands
silent
printf "=== TRACE ExecutorHandle::dispose: thread %d, this %p, ptr %p, isMain %d\n", $_thread, this, this->ptr, this->isMain
x/4gx (char*)this - 8
bt 5
continue
end

# The handle of tls_probe.cpp.
break Handle::dispose
commands
silent
printf "=== TRACE Handle::dispose: thread %d, this %p, ptr %p, isMain %d\n", $_thread, this, this->ptr, this->isMain
x/4gx (char*)this - 8
bt 5
continue
end

run
printf "=== TRACE the program has stopped or ended\n"
info threads
thread apply all bt 12
info functions emutls
info functions cxa_thread_atexit
info sharedlibrary
bt
p *this
x/6gx (char*)this - 16
