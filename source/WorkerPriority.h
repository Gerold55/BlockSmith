// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
//
// WorkerPriority.h - background threads (chunk generation, meshing) run slightly below the main thread.
//
// Why: on a 4-core / 8-thread laptop the generator and mesher threads together can fill every logical
// core. The main (render) thread is then put to sleep by the scheduler for a whole time slice (~30-40 ms),
// which shows up as a frame hitch that "moves" between frame phases. At lower priority the OS always lets
// the main thread run first, and the workers simply use whatever is left over.
//
// Usage (first line of a worker thread):   workerpriority::lower();
// Set BS_WORKER_PRIORITY=0 to turn it off (for comparing).
#pragma once
#include <cstdlib>
#ifdef _WIN32
  #ifndef WIN32_LEAN_AND_MEAN
  #define WIN32_LEAN_AND_MEAN
  #endif
  #ifndef NOMINMAX
  #define NOMINMAX
  #endif
  #include <windows.h>
#elif defined(__linux__)
  #include <sys/resource.h>
  #include <sys/syscall.h>
  #include <unistd.h>
#endif

namespace workerpriority {
inline void lower() {
    if (const char* e = std::getenv("BS_WORKER_PRIORITY")) { if (e[0] == '0') return; }
#ifdef _WIN32
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
#elif defined(__linux__)
    setpriority(PRIO_PROCESS, static_cast<id_t>(syscall(SYS_gettid)), 5);   // this thread only
#endif
}
} // namespace workerpriority
