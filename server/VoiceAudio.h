#pragma once
// The microphone and the speakers for voice chat (OpenAL Soft). Uses the context AudioSystem
// opened: voice plays through the same device as the game's sounds, and fades out with distance
// the same way (the linear distance model AudioSystem sets). No sound card: available() is false
// and everything here quietly does nothing.

#include "VoiceChat.h"
#include <AL/al.h>
#include <AL/alc.h>

namespace voice {

class OpenALVoice : public AudioBackend {
public:
    ~OpenALVoice() override {
        captureClose();
        for (auto& [h, s] : m_streams) destroy(s);
        m_streams.clear();
    }

    bool available() override { return alcGetCurrentContext() != nullptr; }

    std::vector<std::string> inputDevices() override {
        std::vector<std::string> out;
        const ALCchar* list = alcGetString(nullptr, ALC_CAPTURE_DEVICE_SPECIFIER);
        while (list && *list && out.size() < 32) {
            out.emplace_back(list);
            list += std::strlen(list) + 1;
        }
        return out;
    }

    bool captureOpen(const std::string& device, int rate) override {
        captureClose();
        const ALCchar* name = device.empty() ? nullptr : device.c_str();
        m_capture = alcCaptureOpenDevice(name, static_cast<ALCuint>(rate), AL_FORMAT_MONO16, rate);   // a second of room
        if (!m_capture) return false;
        alcCaptureStart(m_capture);
        return true;
    }
    void captureClose() override {
        if (!m_capture) return;
        alcCaptureStop(m_capture);
        alcCaptureCloseDevice(m_capture);
        m_capture = nullptr;
    }
    size_t captureRead(int16_t* out, size_t maxSamples) override {
        if (!m_capture) return 0;
        ALCint have = 0;
        alcGetIntegerv(m_capture, ALC_CAPTURE_SAMPLES, 1, &have);
        if (have <= 0) return 0;
        const size_t n = std::min(static_cast<size_t>(have), maxSamples);
        alcCaptureSamples(m_capture, out, static_cast<ALCsizei>(n));
        return n;
    }

    int streamOpen() override {
        if (!available()) return 0;
        Stream s;
        alGenSources(1, &s.source);
        if (alGetError() != AL_NO_ERROR) return 0;
        alSourcef(s.source, AL_ROLLOFF_FACTOR, 1.0f);
        alSourcei(s.source, AL_SOURCE_RELATIVE, AL_TRUE);
        alSource3f(s.source, AL_POSITION, 0.0f, 0.0f, 0.0f);
        const int h = m_next++;
        m_streams[h] = s;
        return h;
    }
    void streamClose(int h) override {
        auto it = m_streams.find(h);
        if (it == m_streams.end()) return;
        destroy(it->second);
        m_streams.erase(it);
    }
    void streamQueue(int h, const int16_t* pcm, size_t n, int rate) override {
        auto it = m_streams.find(h);
        if (it == m_streams.end() || !pcm || n == 0) return;
        Stream& s = it->second;
        reclaim(s);
        ALuint buf = 0;
        if (!s.free.empty()) { buf = s.free.back(); s.free.pop_back(); }
        else { alGenBuffers(1, &buf); if (alGetError() != AL_NO_ERROR) return; }
        alBufferData(buf, AL_FORMAT_MONO16, pcm, static_cast<ALsizei>(n * 2), rate);
        alSourceQueueBuffers(s.source, 1, &buf);
        s.sizes.push_back({ buf, n });
        ALint state = 0;
        alGetSourcei(s.source, AL_SOURCE_STATE, &state);
        if (state != AL_PLAYING) alSourcePlay(s.source);        // (it ran dry and stopped: start again)
    }
    size_t streamQueued(int h) override {
        auto it = m_streams.find(h);
        if (it == m_streams.end()) return 0;
        reclaim(it->second);
        size_t total = 0;
        for (const auto& b : it->second.sizes) total += b.second;
        return total;
    }
    void streamPlace(int h, bool positional, const glm::vec3& pos, float maxDistance) override {
        auto it = m_streams.find(h);
        if (it == m_streams.end()) return;
        const ALuint src = it->second.source;
        alSourcei(src, AL_SOURCE_RELATIVE, positional ? AL_FALSE : AL_TRUE);
        if (positional) {
            alSource3f(src, AL_POSITION, pos.x, pos.y, pos.z);
            alSourcef(src, AL_REFERENCE_DISTANCE, 2.0f);
            alSourcef(src, AL_MAX_DISTANCE, std::max(4.0f, maxDistance));
        } else {
            alSource3f(src, AL_POSITION, 0.0f, 0.0f, 0.0f);
        }
    }
    void streamGain(int h, float gain) override {
        auto it = m_streams.find(h);
        if (it != m_streams.end()) alSourcef(it->second.source, AL_GAIN, gain);
    }

private:
    struct Stream {
        ALuint source = 0;
        std::vector<ALuint> free;                              // buffers ready to be filled again
        std::deque<std::pair<ALuint, size_t>> sizes;           // queued buffers, oldest first, with their samples
    };
    ALCdevice* m_capture = nullptr;
    std::map<int, Stream> m_streams;
    int m_next = 1;

    // buffers the source has finished playing go back to the free list
    static void reclaim(Stream& s) {
        ALint done = 0;
        alGetSourcei(s.source, AL_BUFFERS_PROCESSED, &done);
        while (done-- > 0 && !s.sizes.empty()) {
            ALuint b = 0;
            alSourceUnqueueBuffers(s.source, 1, &b);
            s.free.push_back(b);
            if (!s.sizes.empty()) s.sizes.pop_front();
        }
    }
    static void destroy(Stream& s) {
        if (s.source) {
            alSourceStop(s.source);
            ALint queued = 0;
            alGetSourcei(s.source, AL_BUFFERS_QUEUED, &queued);
            while (queued-- > 0) { ALuint b = 0; alSourceUnqueueBuffers(s.source, 1, &b); alDeleteBuffers(1, &b); }
            alDeleteSources(1, &s.source);
        }
        for (ALuint b : s.free) alDeleteBuffers(1, &b);
        s.free.clear();
        s.sizes.clear();
    }
};

} // namespace voice
