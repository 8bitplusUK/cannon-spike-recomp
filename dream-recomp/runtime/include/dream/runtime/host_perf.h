// Host scheduling hints for a real-time run (see host_perf.cpp). Local patch, 2026-12-08.
#pragma once

#include <filesystem>
#include <string>

namespace dream {

// Asks the OS to run this process at full speed: no power throttling, and on a hybrid CPU only the
// fastest cores. Returns how many logical processors the process was steered to, or 0 when
// nothing was restricted (not Windows, not a hybrid CPU, or the call failed).
unsigned request_host_performance();

// Local patch, 2026-12-10: support for starting a game by double-clicking its .exe.
// The full path of the running executable (empty if it cannot be found).
std::filesystem::path executable_path();
// When this process is the only one attached to its console, which is the case when Explorer
// started it, detaches from the console so the window does not stay open behind the game.
// Returns true if it detached. A run from a terminal keeps its console.
bool detach_own_console();
// A message box on Windows; stderr elsewhere.
void show_error(const std::string& title, const std::string& text);

}  // namespace dream
