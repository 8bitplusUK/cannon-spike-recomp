// Host scheduling hints for a real-time run (local patch, 2026-12-08).
//
// On a hybrid CPU (Intel 12th gen and later: performance and efficiency cores) Windows may run the
// launcher on an efficiency core, where the recompiled guest runs at roughly half speed. With a
// window and sound that is below real time, and the sound device runs dry: crackle. Measured on an
// i7-14700F: 1.4x real time headless on E-cores, 2.2-3.4x on P-cores, and drawing costs ~0.4x.
//
// So: opt out of power throttling (EcoQoS), and when the CPU reports more than one efficiency
// class, prefer the fastest cores for every thread of the process. Both are hints the scheduler
// honours; neither is needed for correctness, so failures are ignored.
#include "dream/runtime/host_perf.h"

#include <cstdio>

#ifdef _WIN32
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <vector>
#endif

namespace dream {

unsigned request_host_performance() {
#ifdef _WIN32
    PROCESS_POWER_THROTTLING_STATE state{};
    state.Version = PROCESS_POWER_THROTTLING_CURRENT_VERSION;
    state.ControlMask = PROCESS_POWER_THROTTLING_EXECUTION_SPEED;
    state.StateMask = 0;  // controlled, and off: never throttle execution speed
    SetProcessInformation(GetCurrentProcess(), ProcessPowerThrottling, &state, sizeof state);

    ULONG bytes = 0;
    GetSystemCpuSetInformation(nullptr, 0, &bytes, GetCurrentProcess(), 0);
    if (bytes == 0)
        return 0;
    std::vector<unsigned char> buf(bytes);
    auto* info = reinterpret_cast<SYSTEM_CPU_SET_INFORMATION*>(buf.data());
    if (!GetSystemCpuSetInformation(info, bytes, &bytes, GetCurrentProcess(), 0))
        return 0;
    BYTE lowest = 0xFF, highest = 0;
    for (ULONG off = 0; off < bytes;) {
        auto* e = reinterpret_cast<SYSTEM_CPU_SET_INFORMATION*>(buf.data() + off);
        if (e->Type == CpuSetInformation) {
            lowest = e->CpuSet.EfficiencyClass < lowest ? e->CpuSet.EfficiencyClass : lowest;
            highest = e->CpuSet.EfficiencyClass > highest ? e->CpuSet.EfficiencyClass : highest;
        }
        off += e->Size;
    }
    if (highest == lowest)
        return 0;  // not a hybrid CPU: nothing to prefer
    std::vector<ULONG> fast;
    for (ULONG off = 0; off < bytes;) {
        auto* e = reinterpret_cast<SYSTEM_CPU_SET_INFORMATION*>(buf.data() + off);
        if (e->Type == CpuSetInformation && e->CpuSet.EfficiencyClass == highest)
            fast.push_back(e->CpuSet.Id);
        off += e->Size;
    }
    if (fast.empty() ||
        !SetProcessDefaultCpuSets(GetCurrentProcess(), fast.data(), static_cast<ULONG>(fast.size())))
        return 0;
    return static_cast<unsigned>(fast.size());
#else
    return 0;
#endif
}

std::filesystem::path executable_path() {
#ifdef _WIN32
    std::vector<wchar_t> buf(32768);
    const DWORD n = GetModuleFileNameW(nullptr, buf.data(), static_cast<DWORD>(buf.size()));
    if (n == 0 || n >= buf.size())
        return {};
    return std::filesystem::path(std::wstring(buf.data(), n));
#else
    std::error_code ec;
    return std::filesystem::read_symlink("/proc/self/exe", ec);
#endif
}

bool detach_own_console() {
#ifdef _WIN32
    DWORD ids[2];
    if (GetConsoleProcessList(ids, 2) != 1)
        return false;
    return FreeConsole() != 0;
#else
    return false;
#endif
}

void show_error(const std::string& title, const std::string& text) {
#ifdef _WIN32
    MessageBoxA(nullptr, text.c_str(), title.c_str(), MB_OK | MB_ICONERROR);
#else
    std::fprintf(stderr, "%s: %s\n", title.c_str(), text.c_str());
#endif
}

}  // namespace dream
