// Guest memory interface used by emitted code (docs/emitter-design.md).
//
// Emitted functions receive a Memory& and call these accessors with guest virtual addresses.
// The full Dreamcast map (RAM mirrors, VRAM views, MMIO dispatch, store queues) is WP2.1; the
// BareMemory implementation below is the harness's RAM-only substitute and traps on anything else.
#pragma once

#include <cstdint>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <string>

namespace dream {

class Memory {
public:
    virtual ~Memory() = default;

    // Local patch (2026-12-08): emitted code calls these on every guest load and store, and
    // about half of a gameplay frame went to the virtual call and the address decode behind it.
    // Main RAM (area 3, every P0-P3 alias) is now read inline when `fast_ram` is set, and
    // written inline when `fast_writes` is also set. An implementation that needs to see writes
    // (hashing, watchpoints, journaling) leaves `fast_writes` off. Everything else falls through
    // to the do_* virtuals, which keep the full behaviour.
    std::uint8_t read8(std::uint32_t a) {
        if (std::uint8_t* p = fast_ptr(a, 1))
            return *p;
        return do_read8(a);
    }
    std::uint16_t read16(std::uint32_t a) { return fast_load<std::uint16_t>(a, &Memory::do_read16); }
    std::uint32_t read32(std::uint32_t a) { return fast_load<std::uint32_t>(a, &Memory::do_read32); }
    std::uint64_t read64(std::uint32_t a) { return fast_load<std::uint64_t>(a, &Memory::do_read64); }
    void write8(std::uint32_t a, std::uint8_t v) {
        if (std::uint8_t* p = fast_writes ? fast_ptr(a, 1) : nullptr)
            *p = v;
        else
            do_write8(a, v);
    }
    void write16(std::uint32_t a, std::uint16_t v) { fast_store(a, v, &Memory::do_write16); }
    void write32(std::uint32_t a, std::uint32_t v) { fast_store(a, v, &Memory::do_write32); }
    void write64(std::uint32_t a, std::uint64_t v) { fast_store(a, v, &Memory::do_write64); }
    // Store queue: writes to 0xE0000000..0xE3FFFFFF buffer in the SQ; PREF flushes 32 bytes.
    virtual void sq_write32(std::uint32_t addr, std::uint32_t v) = 0;
    virtual void sq_flush(std::uint32_t addr) = 0;

    // Main RAM for the inline path: base pointer and size - 1 (a power of two). Null disables it.
    std::uint8_t* fast_ram = nullptr;
    std::uint32_t fast_ram_mask = 0;
    // Writes take the inline path too. Only for an implementation with nothing to note per write.
    bool fast_writes = false;

protected:
    virtual std::uint8_t do_read8(std::uint32_t addr) = 0;
    virtual std::uint16_t do_read16(std::uint32_t addr) = 0;
    virtual std::uint32_t do_read32(std::uint32_t addr) = 0;
    virtual std::uint64_t do_read64(std::uint32_t addr) = 0;
    virtual void do_write8(std::uint32_t addr, std::uint8_t v) = 0;
    virtual void do_write16(std::uint32_t addr, std::uint16_t v) = 0;
    virtual void do_write32(std::uint32_t addr, std::uint32_t v) = 0;
    virtual void do_write64(std::uint32_t addr, std::uint64_t v) = 0;

private:
    // Area 3 in P0-P3 (P4 at 0xE0000000 and up is the store queues and on-chip registers, whose
    // low bits can look like area 3), and not straddling the end of RAM.
    std::uint8_t* fast_ptr(std::uint32_t a, unsigned size) const noexcept {
        if (!fast_ram || (a & 0x1C000000u) != 0x0C000000u || a >= 0xE0000000u)
            return nullptr;
        const std::uint32_t off = a & fast_ram_mask;
        if (off > fast_ram_mask + 1u - size)
            return nullptr;
        return fast_ram + off;
    }
    template <typename T>
    T fast_load(std::uint32_t a, T (Memory::*slow)(std::uint32_t)) {
        if (std::uint8_t* p = fast_ptr(a, sizeof(T))) {
            T v;
            std::memcpy(&v, p, sizeof(T));
            return v;
        }
        return (this->*slow)(a);
    }
    template <typename T>
    void fast_store(std::uint32_t a, T v, void (Memory::*slow)(std::uint32_t, T)) {
        if (std::uint8_t* p = fast_writes ? fast_ptr(a, sizeof(T)) : nullptr)
            std::memcpy(p, &v, sizeof(T));
        else
            (this->*slow)(a, v);
    }
};

// 16 MB of main RAM at every alias of area 3 (0x0C000000 physical), nothing else. Accesses outside
// RAM throw, which is what the harness wants: a translated test program touching MMIO is a bug.
class BareMemory final : public Memory {
public:
    static constexpr std::uint32_t kRamSize = 16u * 1024 * 1024;

    BareMemory() : ram_(new std::uint8_t[kRamSize]()) {}

    std::uint8_t* ram() noexcept { return ram_.get(); }

    std::uint8_t do_read8(std::uint32_t a) override { return ram_[idx(a)]; }
    std::uint16_t do_read16(std::uint32_t a) override {
        std::uint16_t v;
        std::memcpy(&v, ram_.get() + idx(a), 2);
        return v;
    }
    std::uint32_t do_read32(std::uint32_t a) override {
        std::uint32_t v;
        std::memcpy(&v, ram_.get() + idx(a), 4);
        return v;
    }
    std::uint64_t do_read64(std::uint32_t a) override {
        std::uint64_t v;
        std::memcpy(&v, ram_.get() + idx(a), 8);
        return v;
    }
    void do_write8(std::uint32_t a, std::uint8_t v) override { ram_[idx(a)] = v; }
    void do_write16(std::uint32_t a, std::uint16_t v) override {
        std::memcpy(ram_.get() + idx(a), &v, 2);
    }
    void do_write32(std::uint32_t a, std::uint32_t v) override {
        std::memcpy(ram_.get() + idx(a), &v, 4);
    }
    void do_write64(std::uint32_t a, std::uint64_t v) override {
        std::memcpy(ram_.get() + idx(a), &v, 8);
    }
    void sq_write32(std::uint32_t a, std::uint32_t v) override { sq_[(a >> 2) & 15] = v; }
    void sq_flush(std::uint32_t) override {}  // no QACR mapping in the bare harness

private:
    std::uint32_t idx(std::uint32_t a) const {
        // Any P0/P1/P2/P3 alias of area 3 lands in RAM; RAM itself is mirrored across the 64 MB
        // area.
        if (((a & 0x1C000000u) != 0x0C000000u)) {
            char buf[64];
            std::snprintf(buf, sizeof buf, "BareMemory: access outside RAM at 0x%08x", a);
            throw std::out_of_range(buf);
        }
        return a & (kRamSize - 1);
    }

    std::unique_ptr<std::uint8_t[]> ram_;
    std::uint32_t sq_[16]{};
};

}  // namespace dream
