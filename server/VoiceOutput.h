#pragma once
// A second OpenAL output for voice chat: the voice of other players can play through its own sound device (a
// virtual cable that OBS records as its own track, a headset, a second speaker...) instead of the game's.
// Header-only; VoiceAudio.h uses it. "" (no name) means the game's own device, as before.

#include <AL/al.h>
#include <AL/alc.h>
#include <cstring>
#include <glm/glm.hpp>
#include <string>
#include <vector>

namespace voice {

class OutputRoute {
public:
    ALCdevice* dev = nullptr;
    ALCcontext* ctx = nullptr;
    std::string name;                         // "" = not routed: the game's device is used

    bool active() const { return ctx != nullptr; }

    // Every output device this computer has (the "all devices" list when OpenAL Soft has one)
    static std::vector<std::string> devices() {
        std::vector<std::string> out;
        const ALCchar* list = nullptr;
        if (alcIsExtensionPresent(nullptr, "ALC_ENUMERATE_ALL_EXT") == ALC_TRUE)
            list = alcGetString(nullptr, ALC_ALL_DEVICES_SPECIFIER);
        if (!list || !*list) list = alcGetString(nullptr, ALC_DEVICE_SPECIFIER);
        while (list && *list && out.size() < 64) {
            out.emplace_back(list);
            list += std::strlen(list) + 1;
        }
        return out;
    }

    // The device the game itself plays through, for the list's first line
    static std::string defaultDevice() {
        const ALCchar* d = nullptr;
        if (alcIsExtensionPresent(nullptr, "ALC_ENUMERATE_ALL_EXT") == ALC_TRUE)
            d = alcGetString(nullptr, ALC_DEFAULT_ALL_DEVICES_SPECIFIER);
        if (!d) d = alcGetString(nullptr, ALC_DEFAULT_DEVICE_SPECIFIER);
        return d ? d : "";
    }

    // Opens `device` ("" closes it again: back to the game's own). The caller makes sure nothing of ours is
    // left in the old context first.
    bool open(const std::string& device, std::string* why) {
        close();
        if (device.empty()) return true;
        ALCdevice* d = alcOpenDevice(device.c_str());
        if (!d) { if (why) *why = "Couldn't open that audio device (is it plugged in?)"; return false; }
        ALCcontext* c = alcCreateContext(d, nullptr);
        if (!c) { alcCloseDevice(d); if (why) *why = "Couldn't start sound on that device"; return false; }
        ALCcontext* prev = alcGetCurrentContext();
        alcMakeContextCurrent(c);
        alDistanceModel(AL_LINEAR_DISTANCE_CLAMPED);        // the same fade-out as the game's own sounds
        alcMakeContextCurrent(prev);
        dev = d; ctx = c; name = device;
        return true;
    }

    void close() {
        if (!ctx) return;
        if (alcGetCurrentContext() == ctx) alcMakeContextCurrent(nullptr);
        alcDestroyContext(ctx);
        alcCloseDevice(dev);
        ctx = nullptr; dev = nullptr; name.clear();
    }

    void setListener(const glm::vec3& pos, const glm::vec3& forward, const glm::vec3& up) {
        if (!ctx) return;
        ALCcontext* prev = alcGetCurrentContext();
        alcMakeContextCurrent(ctx);
        alListener3f(AL_POSITION, pos.x, pos.y, pos.z);
        const float o[6] = { forward.x, forward.y, forward.z, up.x, up.y, up.z };
        alListenerfv(AL_ORIENTATION, o);
        alcMakeContextCurrent(prev);
    }
};

// While alive, AL calls go to the voice output's context (when there is one); the game's comes back after
struct OutScope {
    ALCcontext* prev = nullptr;
    bool switched = false;
    explicit OutScope(const OutputRoute& r) {
        if (r.ctx) {
            prev = alcGetCurrentContext();
            if (prev != r.ctx) { alcMakeContextCurrent(r.ctx); switched = true; }
        }
    }
    ~OutScope() { if (switched) alcMakeContextCurrent(prev); }
    OutScope(const OutScope&) = delete;
    OutScope& operator=(const OutScope&) = delete;
};

} // namespace voice
