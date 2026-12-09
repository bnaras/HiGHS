# TEMPORARY (branch win-sched-debug only; delete with the branch).
# Builds the probes against an installed, static HiGHS.
cmake_minimum_required(VERSION 3.15)
project(sched_probe C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(HIGHS REQUIRED)
find_package(Threads REQUIRED)

# Everything in one directory, for every generator.
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
foreach(config RELEASE DEBUG RELWITHDEBINFO MINSIZEREL)
  set(CMAKE_RUNTIME_OUTPUT_DIRECTORY_${config} ${CMAKE_BINARY_DIR}/bin)
  set(CMAKE_LIBRARY_OUTPUT_DIRECTORY_${config} ${CMAKE_BINARY_DIR}/bin)
endforeach()

add_executable(sched_exe sched_probe.cpp)
target_link_libraries(sched_exe PRIVATE highs::highs)

add_library(sched_dll SHARED sched_probe.cpp)
target_compile_definitions(sched_dll PRIVATE PROBE_DLL)
target_link_libraries(sched_dll PRIVATE highs::highs)

add_executable(owner_exe owner_probe.cpp)
target_link_libraries(owner_exe PRIVATE highs::highs)

add_library(owner_dll SHARED owner_probe.cpp)
target_compile_definitions(owner_dll PRIVATE PROBE_DLL)
target_link_libraries(owner_dll PRIVATE highs::highs)

add_executable(tls_exe tls_probe.cpp)
target_link_libraries(tls_exe PRIVATE Threads::Threads)

add_library(tls_dll SHARED tls_probe.cpp)
target_compile_definitions(tls_dll PRIVATE PROBE_DLL)
target_link_libraries(tls_dll PRIVATE Threads::Threads)

# The short program of the report to HiGHS, and its statements in a DLL.
add_executable(repro repro.cpp)
target_link_libraries(repro PRIVATE highs::highs)

add_library(repro_dll SHARED repro_dll.cpp)
target_link_libraries(repro_dll PRIVATE highs::highs)

# sched_dll.dll, owner_dll.dll, tls_dll.dll and repro_dll.dll, with no "lib"
# in front.
set_target_properties(sched_dll owner_dll tls_dll repro_dll PROPERTIES PREFIX "")

add_executable(host host.c)
target_link_libraries(host PRIVATE ${CMAKE_DL_LIBS})
