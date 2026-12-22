// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// PlayStation 5 DualSense: vibration, adaptive triggers, light bar and player LEDs, by talking to the controller
// directly over HID (GLFW only reads its buttons). No libraries: on Windows it uses the system's HID API, loaded on
// demand; elsewhere there is no device and everything quietly does nothing.
//
// Report layout (USB: id 0x02 + 47 bytes; Bluetooth: id 0x31, sequence, 0x10 + 47 bytes ... + CRC32), as in the
// Linux kernel's hid-playstation driver. The report builder has no dependencies and is tested on its own.

#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

#ifdef _WIN32
#  ifndef WIN32_LEAN_AND_MEAN
#    define WIN32_LEAN_AND_MEAN
#  endif
#  include <windows.h>
#  include <setupapi.h>
#endif

namespace dualsense {

inline uint32_t crc32(uint32_t crc, const uint8_t* data, size_t n) {   // zlib's CRC-32
    static uint32_t table[256];
    static bool ready = false;
    if (!ready) {
        for (uint32_t i = 0; i < 256; ++i) {
            uint32_t c = i;
            for (int k = 0; k < 8; ++k) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            table[i] = c;
        }
        ready = true;
    }
    crc = ~crc;
    for (size_t i = 0; i < n; ++i) crc = table[(crc ^ data[i]) & 0xFF] ^ (crc >> 8);
    return ~crc;
}

// ---- Adaptive trigger effects: a mode byte and 10 parameter bytes ----
struct Effect {
    uint8_t mode = 0;
    uint8_t p[10] = {};
    bool operator==(const Effect& o) const { return mode == o.mode && std::memcmp(p, o.p, 10) == 0; }
    bool operator!=(const Effect& o) const { return !(*this == o); }
};

inline Effect effectOff() { return Effect{}; }

// Resistance from `position` (0-9, how far the trigger is pulled) to the end. strength 1-8.
inline Effect effectFeedback(int position, int strength) {
    Effect e;
    if (position < 0 || position > 9 || strength < 1) return e;
    if (strength > 8) strength = 8;
    const uint32_t force = (uint32_t)((strength - 1) & 7);
    uint32_t forceZones = 0; uint16_t active = 0;
    for (int i = position; i < 10; ++i) { forceZones |= force << (3 * i); active |= (uint16_t)(1u << i); }
    e.mode = 0x21;
    e.p[0] = active & 0xFF; e.p[1] = active >> 8;
    e.p[2] = forceZones & 0xFF; e.p[3] = (forceZones >> 8) & 0xFF; e.p[4] = (forceZones >> 16) & 0xFF; e.p[5] = (forceZones >> 24) & 0xFF;
    return e;
}

// A click like a gun trigger: resistance between start (2-7) and end (start+1..8), then it gives way. strength 1-8.
inline Effect effectWeapon(int start, int end, int strength) {
    Effect e;
    if (start < 2 || start > 7 || end <= start || end > 8 || strength < 1) return e;
    if (strength > 8) strength = 8;
    const uint16_t zones = (uint16_t)((1u << start) | (1u << end));
    e.mode = 0x25;
    e.p[0] = zones & 0xFF; e.p[1] = zones >> 8; e.p[2] = (uint8_t)(strength - 1);
    return e;
}

// The trigger buzzes from `position` (0-9) on. amplitude 1-8, frequency in Hz.
inline Effect effectVibration(int position, int amplitude, int frequency) {
    Effect e;
    if (position < 0 || position > 9 || amplitude < 1 || frequency < 1) return e;
    if (amplitude > 8) amplitude = 8;
    if (frequency > 255) frequency = 255;
    const uint32_t amp = (uint32_t)((amplitude - 1) & 7);
    uint32_t zones = 0; uint16_t active = 0;
    for (int i = position; i < 10; ++i) { zones |= amp << (3 * i); active |= (uint16_t)(1u << i); }
    e.mode = 0x26;
    e.p[0] = active & 0xFF; e.p[1] = active >> 8;
    e.p[2] = zones & 0xFF; e.p[3] = (zones >> 8) & 0xFF; e.p[4] = (zones >> 16) & 0xFF; e.p[5] = (zones >> 24) & 0xFF;
    e.p[8] = (uint8_t)frequency;
    return e;
}

// A bow string: tension between start (0-8) and end (start+1..8), a snap at the end. strength, snap 1-8.
inline Effect effectBow(int start, int end, int strength, int snap) {
    Effect e;
    if (start < 0 || start > 8 || end <= start || end > 8 || strength < 1 || snap < 1) return e;
    strength = strength > 8 ? 8 : strength; snap = snap > 8 ? 8 : snap;
    const uint16_t zones = (uint16_t)((1u << start) | (1u << end));
    const uint16_t force = (uint16_t)(((strength - 1) & 7) | (((snap - 1) & 7) << 3));
    e.mode = 0x22;
    e.p[0] = zones & 0xFF; e.p[1] = zones >> 8; e.p[2] = force & 0xFF; e.p[3] = force >> 8;
    return e;
}

// What we want the controller to do
struct Output {
    uint8_t strong = 0, weak = 0;        // rumble motors (left = strong, right = weak)
    Effect left, right;                  // adaptive triggers (L2, R2)
    bool lightbar = false;               // true: set the colour below
    uint8_t r = 0, g = 0, b = 0;
    bool leds = false;                   // true: set the five player LEDs (bits 0-4)
    uint8_t ledMask = 0;
    bool operator==(const Output& o) const {
        return strong == o.strong && weak == o.weak && left == o.left && right == o.right && lightbar == o.lightbar &&
               r == o.r && g == o.g && b == o.b && leds == o.leds && ledMask == o.ledMask;
    }
    bool operator!=(const Output& o) const { return !(*this == o); }
};

// Builds the report to write. bluetooth: 78 bytes with CRC; USB: 48 bytes (the caller pads to the device's size).
inline std::vector<uint8_t> buildReport(const Output& o, bool bluetooth, uint8_t seq, bool lightbarSetup) {
    uint8_t c[47] = {};
    c[0] = 0x01 | 0x02 | 0x04 | 0x08;          // rumble (compatible), haptics select, right + left trigger motors
    c[1] = 0;
    if (o.lightbar) c[1] |= 0x04;              // light bar colour
    if (o.leds) c[1] |= 0x10;                  // player LEDs
    c[2] = o.weak;
    c[3] = o.strong;
    c[10] = o.right.mode; std::memcpy(c + 11, o.right.p, 10);
    c[21] = o.left.mode;  std::memcpy(c + 22, o.left.p, 10);
    if (lightbarSetup) { c[38] = 0x02; c[41] = 0x02; }   // take over the light bar (stops the start-up pulse)
    c[43] = o.ledMask & 0x1F;
    c[44] = o.r; c[45] = o.g; c[46] = o.b;
    std::vector<uint8_t> out;
    if (!bluetooth) {
        out.push_back(0x02);
        out.insert(out.end(), c, c + 47);
        return out;
    }
    out.assign(78, 0);
    out[0] = 0x31;
    out[1] = (uint8_t)((seq & 0x0F) << 4);
    out[2] = 0x10;
    std::memcpy(out.data() + 3, c, 47);
    const uint8_t seed = 0xA2;                 // the CRC covers a 0xA2 byte first, then the report without the CRC
    uint32_t crc = crc32(0, &seed, 1);
    crc = crc32(crc, out.data(), 74);
    out[74] = crc & 0xFF; out[75] = (crc >> 8) & 0xFF; out[76] = (crc >> 16) & 0xFF; out[77] = (crc >> 24) & 0xFF;
    return out;
}

inline std::string hex(const std::vector<uint8_t>& v) {
    static const char* d = "0123456789abcdef";
    std::string s;
    for (uint8_t b : v) { s += d[b >> 4]; s += d[b & 15]; }
    return s;
}

// ---------------------------------------------------------------------------------------------------------
// The device (Windows)
// ---------------------------------------------------------------------------------------------------------
class Device {
public:
    ~Device() { close(); }
    bool isOpen() const {
#ifdef _WIN32
        return m_h != INVALID_HANDLE_VALUE;
#else
        return false;
#endif
    }
    bool isBluetooth() const { return m_bt; }
    bool isEdge() const { return m_edge; }

    // Looks for a DualSense (or DualSense Edge) at most every `interval` seconds; true = one is open
    bool ensureOpen(double now, double interval = 2.0) {
#ifdef _WIN32
        if (isOpen()) return true;
        if (now - m_lastTry < interval) return false;
        m_lastTry = now;
        return open();
#else
        (void)now; (void)interval;
        return false;
#endif
    }

    bool write(Output& o, double now) {
#ifdef _WIN32
        if (!isOpen()) return false;
        const bool setup = o.lightbar && !m_lightSetup;
        std::vector<uint8_t> rep = buildReport(o, m_bt, m_seq, setup);
        m_seq = (uint8_t)((m_seq + 1) & 0x0F);
        if (!m_bt) rep.resize(64, 0);                   // USB: the full 64-byte report
        m_last = rep;
        DWORD written = 0;
        bool ok = WriteFile(m_h, rep.data(), (DWORD)rep.size(), &written, nullptr) != 0;
        if (!ok && m_setReport) ok = m_setReport(m_h, rep.data(), (ULONG)rep.size()) != 0;
        if (!ok) { close(); return false; }             // unplugged: look again later
        if (setup) m_lightSetup = true;
        m_sentAt = now;
        return true;
#else
        (void)o; (void)now;
        return false;
#endif
    }
    double sentAt() const { return m_sentAt; }
    const std::vector<uint8_t>& lastReport() const { return m_last; }

    void close() {
#ifdef _WIN32
        if (m_h != INVALID_HANDLE_VALUE) { CloseHandle(m_h); m_h = INVALID_HANDLE_VALUE; }
#endif
        m_lightSetup = false;
    }

private:
#ifdef _WIN32
    typedef BOOLEAN(WINAPI* SetOutputReportFn)(HANDLE, PVOID, ULONG);
    typedef void(WINAPI* GetGuidFn)(GUID*);
    HANDLE m_h = INVALID_HANDLE_VALUE;
    SetOutputReportFn m_setReport = nullptr;

    bool open() {
        HMODULE sapi = LoadLibraryA("setupapi.dll");
        HMODULE hid = LoadLibraryA("hid.dll");
        if (!sapi || !hid) return false;
        typedef HDEVINFO(WINAPI* GetClassDevsFn)(const GUID*, PCSTR, HWND, DWORD);
        typedef BOOL(WINAPI* EnumIfFn)(HDEVINFO, PSP_DEVINFO_DATA, const GUID*, DWORD, PSP_DEVICE_INTERFACE_DATA);
        typedef BOOL(WINAPI* DetailFn)(HDEVINFO, PSP_DEVICE_INTERFACE_DATA, PSP_DEVICE_INTERFACE_DETAIL_DATA_A, DWORD, PDWORD, PSP_DEVINFO_DATA);
        typedef BOOL(WINAPI* DestroyFn)(HDEVINFO);
        auto getDevs = (GetClassDevsFn)GetProcAddress(sapi, "SetupDiGetClassDevsA");
        auto enumIf = (EnumIfFn)GetProcAddress(sapi, "SetupDiEnumDeviceInterfaces");
        auto detail = (DetailFn)GetProcAddress(sapi, "SetupDiGetDeviceInterfaceDetailA");
        auto destroy = (DestroyFn)GetProcAddress(sapi, "SetupDiDestroyDeviceInfoList");
        auto getGuid = (GetGuidFn)GetProcAddress(hid, "HidD_GetHidGuid");
        m_setReport = (SetOutputReportFn)GetProcAddress(hid, "HidD_SetOutputReport");
        if (!getDevs || !enumIf || !detail || !destroy || !getGuid) return false;
        GUID guid; getGuid(&guid);
        HDEVINFO set = getDevs(&guid, nullptr, nullptr, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
        if (set == INVALID_HANDLE_VALUE) return false;
        bool found = false;
        for (DWORD i = 0;; ++i) {
            SP_DEVICE_INTERFACE_DATA ifd; ifd.cbSize = sizeof(ifd);
            if (!enumIf(set, nullptr, &guid, i, &ifd)) break;
            DWORD need = 0;
            detail(set, &ifd, nullptr, 0, &need, nullptr);
            if (need == 0 || need > 4096) continue;
            std::vector<char> buf(need);
            auto* d = reinterpret_cast<PSP_DEVICE_INTERFACE_DETAIL_DATA_A>(buf.data());
            d->cbSize = sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_A);
            if (!detail(set, &ifd, d, need, nullptr, nullptr)) continue;
            std::string path = d->DevicePath;
            for (auto& ch : path) ch = (char)std::tolower((unsigned char)ch);
            if (path.find("vid_054c") == std::string::npos) continue;               // Sony
            const bool ds = path.find("pid_0ce6") != std::string::npos;               // DualSense
            const bool edge = path.find("pid_0df2") != std::string::npos;             // DualSense Edge
            if (!ds && !edge) continue;
            HANDLE h = CreateFileA(d->DevicePath, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                   nullptr, OPEN_EXISTING, 0, nullptr);
            if (h == INVALID_HANDLE_VALUE) continue;
            m_h = h; m_edge = edge;
            m_bt = path.find("00001124") != std::string::npos;                        // the Bluetooth HID service
            found = true;
            break;
        }
        destroy(set);
        return found;
    }
#endif
    bool m_bt = false, m_edge = false, m_lightSetup = false;
    uint8_t m_seq = 0;
    double m_lastTry = -10.0, m_sentAt = -10.0;
    std::vector<uint8_t> m_last;
};

}   // namespace dualsense
