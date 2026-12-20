// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// The camera director: lets a game decide where the camera is instead of the player's eyes. Cutscenes that pan a room, a camera that
// pulls out to show the whole base, a boss intro, a free-flying spectator camera, a screen shake when something explodes.
//
// This header is the maths and the state: no GL, no Lua, plain C++17 + glm, so it can be tested on its own (tests/camera_test.cpp).
// CameraLua.h is the `camera.*` Lua API on top of it; main.cpp asks the director once per frame for the camera to draw with.
//
// What the director can do
//   * a SHOT: a list of keyframes (position, where to look or yaw/pitch, roll, field of view, easing) played over time, optionally
//     looping, with a blend from the player's own camera at the start and back at the end
//   * ORBIT: circle a point
//   * FIXED: hold a pose
//   * DRIVEN: something else says where the camera is, every frame (a Lua function: follow a creature, watch another player)
//   * FREE: a detached free-flying camera the player steers (spectator, level building)
//   * SHAKE: trauma-style shakes that add up and fade
//   * FLAGS while a camera is active: lock the player's input, hide the HUD, hide the hand, letterbox bars
//
// The player's own camera is the "base" every frame (position, yaw, pitch, fov); a mode replaces it, a blend mixes them.

#include <algorithm>
#include <cmath>
#include <functional>
#include <map>
#include <string>
#include <vector>
#include <glm/glm.hpp>
#include <glm/gtc/matrix_transform.hpp>

namespace camera {

constexpr float kPi = 3.14159265358979f;

// ---- easing -------------------------------------------------------------------------------------------------------------
enum class Ease { Linear, InQuad, OutQuad, InOutQuad, InCubic, OutCubic, InOutCubic, InOutSine, Smooth, Step };
inline const std::vector<std::pair<const char*, Ease>>& easeNames() {
    static const std::vector<std::pair<const char*, Ease>> n = {
        { "linear", Ease::Linear }, { "in_quad", Ease::InQuad }, { "out_quad", Ease::OutQuad }, { "in_out_quad", Ease::InOutQuad },
        { "in_cubic", Ease::InCubic }, { "out_cubic", Ease::OutCubic }, { "in_out_cubic", Ease::InOutCubic },
        { "in_out_sine", Ease::InOutSine }, { "smooth", Ease::Smooth }, { "step", Ease::Step } };
    return n;
}
inline bool parseEase(const std::string& s, Ease& out) {
    for (const auto& e : easeNames()) if (s == e.first) { out = e.second; return true; }
    return false;
}
inline const char* easeName(Ease e) { for (const auto& n : easeNames()) if (n.second == e) return n.first; return "linear"; }

inline float ease(Ease e, float t) {
    t = std::clamp(t, 0.0f, 1.0f);
    switch (e) {
        case Ease::Linear: return t;
        case Ease::InQuad: return t * t;
        case Ease::OutQuad: return 1.0f - (1.0f - t) * (1.0f - t);
        case Ease::InOutQuad: return t < 0.5f ? 2.0f * t * t : 1.0f - std::pow(-2.0f * t + 2.0f, 2.0f) / 2.0f;
        case Ease::InCubic: return t * t * t;
        case Ease::OutCubic: return 1.0f - std::pow(1.0f - t, 3.0f);
        case Ease::InOutCubic: return t < 0.5f ? 4.0f * t * t * t : 1.0f - std::pow(-2.0f * t + 2.0f, 3.0f) / 2.0f;
        case Ease::InOutSine: return -(std::cos(kPi * t) - 1.0f) / 2.0f;
        case Ease::Smooth: return t * t * (3.0f - 2.0f * t);
        case Ease::Step: return t >= 1.0f ? 1.0f : 0.0f;
    }
    return t;
}

// ---- poses --------------------------------------------------------------------------------------------------------------
struct Pose {
    glm::vec3 pos{0.0f};
    float yaw = 0.0f;       // degrees, the engine's convention: forward = (cos yaw cos pitch, sin pitch, sin yaw cos pitch)
    float pitch = 0.0f;
    float roll = 0.0f;      // degrees, tilt around the view direction
    float fov = 70.0f;      // vertical, degrees
};

inline glm::vec3 forwardOf(float yawDeg, float pitchDeg) {
    const float y = yawDeg * kPi / 180.0f, p = pitchDeg * kPi / 180.0f;
    return { std::cos(y) * std::cos(p), std::sin(p), std::sin(y) * std::cos(p) };
}
// yaw and pitch that look from `from` to `to`
inline void lookAngles(const glm::vec3& from, const glm::vec3& to, float& yaw, float& pitch) {
    glm::vec3 d = to - from;
    const float len = glm::length(d);
    if (len < 1e-5f) return;                      // looking at yourself: keep the angles
    d /= len;
    pitch = std::asin(std::clamp(d.y, -1.0f, 1.0f)) * 180.0f / kPi;
    if (std::fabs(d.x) > 1e-6f || std::fabs(d.z) > 1e-6f) yaw = std::atan2(d.z, d.x) * 180.0f / kPi;
}
inline float wrap180(float a) { a = std::fmod(a + 180.0f, 360.0f); if (a < 0) a += 360.0f; return a - 180.0f; }
inline float lerpAngle(float a, float b, float t) { return a + wrap180(b - a) * t; }
inline Pose mix(const Pose& a, const Pose& b, float t) {
    Pose r;
    r.pos = a.pos + (b.pos - a.pos) * t;
    r.yaw = lerpAngle(a.yaw, b.yaw, t);
    r.pitch = a.pitch + (b.pitch - a.pitch) * t;
    r.roll = lerpAngle(a.roll, b.roll, t);
    r.fov = a.fov + (b.fov - a.fov) * t;
    return r;
}

// The view matrix for a pose (roll turns the picture around the view direction).
inline glm::mat4 viewMatrix(const Pose& p) {
    const glm::vec3 f = forwardOf(p.yaw, p.pitch);
    glm::vec3 up(0.0f, 1.0f, 0.0f);
    if (std::fabs(f.y) > 0.999f) up = glm::vec3(0.0f, 0.0f, 1.0f);    // looking straight up or down
    if (p.roll != 0.0f) {
        const glm::vec3 right = glm::normalize(glm::cross(f, up));
        const glm::vec3 trueUp = glm::cross(right, f);
        const float r = p.roll * kPi / 180.0f;
        up = trueUp * std::cos(r) + right * std::sin(r);
    }
    return glm::lookAt(p.pos, p.pos + f, up);
}

// ---- shots --------------------------------------------------------------------------------------------------------------
struct Key {
    float t = 0.0f;                       // seconds from the start of the shot
    glm::vec3 pos{0.0f};
    bool hasLook = false;                 // true: look at `look`; false: use yaw / pitch
    glm::vec3 look{0.0f};
    float yaw = 0.0f, pitch = 0.0f;
    float roll = 0.0f;
    float fov = 0.0f;                     // 0 = keep the player's field of view
    Ease ease = Ease::InOutSine;          // how to move from the PREVIOUS key to this one
};

enum class Path { Linear, Smooth };       // Smooth: a curve through the key positions (Catmull-Rom)

struct Flags {
    bool lockInput = true;                // the player cannot move or look while the shot plays
    bool hideHud = false;
    bool hideHand = true;                 // the first-person hand and held item
    bool hideBody = false;                // the player's own body (drawn when the camera is away from the eyes, like third person)
    float bars = 0.0f;                    // letterbox: each black bar covers this fraction of the screen height (0 - 0.25)
    bool skippable = false;               // Escape / the skip key ends it
};

struct Shot {
    std::string name;
    std::vector<Key> keys;
    Path path = Path::Smooth;
    bool loop = false;
    float speed = 1.0f;                   // playback speed
    float blendIn = 0.6f;                 // seconds to glide from the player's camera to the first key (0 = cut)
    float blendOut = 0.6f;                // and back at the end
    Flags flags;
    float duration() const { return keys.empty() ? 0.0f : keys.back().t; }
};

// Sorts the keys by time and checks them. Returns "" when the shot can play, else what is wrong.
inline std::string validate(Shot& s) {
    if (s.keys.empty()) return "a shot needs at least one keyframe";
    if (s.keys.size() > 2000) return "a shot has at most 2000 keyframes";
    std::stable_sort(s.keys.begin(), s.keys.end(), [](const Key& a, const Key& b) { return a.t < b.t; });
    for (const Key& k : s.keys) {
        if (!(k.t >= 0.0f) || k.t > 36000.0f) return "a keyframe's time is 0 to 36000 seconds";
        if (!std::isfinite(k.pos.x) || !std::isfinite(k.pos.y) || !std::isfinite(k.pos.z)) return "a keyframe's position is not a number";
    }
    if (!(s.speed > 0.0f) || s.speed > 100.0f) return "speed is above 0 and at most 100";
    s.flags.bars = std::clamp(s.flags.bars, 0.0f, 0.25f);
    s.blendIn = std::clamp(s.blendIn, 0.0f, 30.0f);
    s.blendOut = std::clamp(s.blendOut, 0.0f, 30.0f);
    return "";
}

// The pose of a shot at time `t` (clamped to the shot). `base` fills in what a key leaves open (fov 0).
inline Pose sample(const Shot& s, float t, const Pose& base) {
    auto keyPose = [&](const Key& k) {
        Pose p; p.pos = k.pos; p.roll = k.roll; p.fov = k.fov > 0.0f ? k.fov : base.fov;
        p.yaw = k.yaw; p.pitch = k.pitch;
        if (k.hasLook) lookAngles(k.pos, k.look, p.yaw, p.pitch);
        return p;
    };
    const auto& K = s.keys;
    if (K.size() == 1 || t <= K.front().t) return keyPose(K.front());
    if (t >= K.back().t) return keyPose(K.back());
    size_t i = 0;
    while (i + 1 < K.size() && K[i + 1].t <= t) ++i;
    const Key& a = K[i];
    const Key& b = K[i + 1];
    const float span = b.t - a.t;
    const float u = span > 1e-6f ? ease(b.ease, (t - a.t) / span) : 1.0f;
    Pose pa = keyPose(a), pb = keyPose(b);
    Pose r = mix(pa, pb, u);
    if (s.path == Path::Smooth && K.size() > 2) {
        const glm::vec3 p0 = K[i == 0 ? 0 : i - 1].pos, p1 = a.pos, p2 = b.pos, p3 = K[std::min(i + 2, K.size() - 1)].pos;
        const float u2 = u * u, u3 = u2 * u;
        r.pos = 0.5f * ((2.0f * p1) + (-p0 + p2) * u + (2.0f * p0 - 5.0f * p1 + 4.0f * p2 - p3) * u2 + (-p0 + 3.0f * p1 - 3.0f * p2 + p3) * u3);
    }
    if (a.hasLook && b.hasLook) {                // both look at points: move the point, so the camera keeps pointing at something
        lookAngles(r.pos, a.look + (b.look - a.look) * u, r.yaw, r.pitch);
    } else if (a.hasLook || b.hasLook) {         // mixed: aim from the current position
        float y = r.yaw, p = r.pitch;
        const glm::vec3 target = (a.hasLook && !b.hasLook) ? a.look : b.look;
        lookAngles(r.pos, target, y, p);
        if (a.hasLook && !b.hasLook) { r.yaw = lerpAngle(y, pb.yaw, u); r.pitch = p + (pb.pitch - p) * u; }
        else { r.yaw = lerpAngle(pa.yaw, y, u); r.pitch = pa.pitch + (p - pa.pitch) * u; }
    }
    return r;
}

// ---- shake --------------------------------------------------------------------------------------------------------------
struct Shake {
    float trauma = 0.0f;                  // 0 - 1; the shake's strength is trauma squared, so small hits are gentle
    float decay = 1.2f;                   // trauma lost per second
    float maxAngle = 4.0f;                // degrees of yaw / pitch at trauma 1
    float maxRoll = 3.0f;                 // degrees of roll
    float maxMove = 0.25f;                // blocks of sideways movement
    float frequency = 18.0f;
};

// ---- the director -------------------------------------------------------------------------------------------------------
struct Input {                            // what a free camera is steered with (filled by the game each frame)
    float forward = 0, right = 0, up = 0;     // -1 .. 1
    float lookX = 0, lookY = 0;               // degrees turned this frame
    bool fast = false;
};

enum class Mode { Player, Shot, Orbit, Fixed, Driven, Free };

struct Result {
    bool active = false;                  // false: draw the player's own camera
    Pose pose;
    float bars = 0.0f;                    // current letterbox (animated)
    bool hideHud = false, hideHand = false, hideBody = false;
    bool detached = false;                // the camera is not at the player's eyes: draw the player's body like in third person
    bool lockInput = false;               // the player's own controls are off
    bool freeLook = false;                // mouse movement goes to the camera (Input.lookX/Y), not the player
};

class Director {
public:
    // ---- control (called from Lua) ----
    // Plays a shot. `onDone(finished)` is called when it ends (true) or is stopped (false).
    void play(Shot shot, std::function<void(bool)> onDone = nullptr) {
        finishCurrent(false);
        m_shot = std::move(shot);
        m_mode = Mode::Shot;
        m_time = 0.0f; m_paused = false;
        m_flags = m_shot.flags;
        m_onDone = std::move(onDone);
        beginBlend(m_shot.blendIn);
    }
    void orbit(const glm::vec3& center, float radius, float height, float degPerSec, float startYaw, const Flags& f, float blendIn,
               float fov = 0.0f) {
        finishCurrent(false);
        m_mode = Mode::Orbit; m_orbitCenter = center; m_orbitRadius = std::max(0.5f, radius); m_orbitHeight = height;
        m_orbitSpeed = degPerSec; m_orbitAngle = startYaw; m_flags = f; m_fixedFov = fov; m_time = 0; m_paused = false;
        beginBlend(blendIn);
    }
    void fixed(const Pose& p, const Flags& f, float blendIn) {
        finishCurrent(false);
        m_mode = Mode::Fixed; m_fixed = p; m_flags = f; m_time = 0; m_paused = false;
        beginBlend(blendIn);
    }
    // Driven: `fn` fills the pose every frame and returns false when it has nothing (the player's camera is used meanwhile).
    void driven(std::function<bool(Pose&)> fn, const Flags& f, float blendIn) {
        finishCurrent(false);
        m_mode = Mode::Driven; m_driver = std::move(fn); m_flags = f; m_time = 0; m_paused = false;
        beginBlend(blendIn);
    }
    // Free camera: starts from where the player's camera is.
    void free(const Flags& f, float speed) {
        finishCurrent(false);
        m_mode = Mode::Free; m_flags = f; m_freeSpeed = std::max(0.1f, speed); m_freeStart = true; m_time = 0; m_paused = false;
        beginBlend(0.0f);
    }
    // Back to the player's own camera, gliding over `blendOut` seconds (negative: the shot's own blendOut).
    void stop(float blendOut = -1.0f) {
        if (m_mode == Mode::Player) return;
        const float b = blendOut >= 0.0f ? blendOut : (m_mode == Mode::Shot ? m_shot.blendOut : 0.5f);
        endWithBlend(b, false);
    }
    void pause(bool on) { m_paused = on; }
    bool paused() const { return m_paused; }
    void seek(float t) { if (m_mode == Mode::Shot) m_time = std::max(0.0f, t); }
    void setSpeed(float s) { m_speedMul = std::clamp(s, 0.01f, 100.0f); }
    float time() const { return m_time; }
    float duration() const { return m_mode == Mode::Shot ? m_shot.duration() : 0.0f; }
    Mode mode() const { return m_mode; }
    bool active() const { return m_mode != Mode::Player || m_leaving; }
    const Flags& flags() const { return m_flags; }
    void setFlags(const Flags& f) { m_flags = f; }

    void addShake(float trauma) { m_shake.trauma = std::clamp(m_shake.trauma + trauma, 0.0f, 1.0f); }
    Shake& shake() { return m_shake; }
    // The player pressed the skip key: ends a skippable shot. Returns true if it did.
    bool skip() { if (m_mode == Mode::Shot && m_flags.skippable) { endWithBlend(m_shot.blendOut, true); return true; } return false; }

    // ---- per frame (called from the render loop) ----
    // `base` is the player's own camera this frame. Returns what to draw with.
    Result update(float dt, const Pose& base, const Input& in = Input()) {
        dt = std::clamp(dt, 0.0f, 0.25f);
        m_clock += dt;
        m_lastBase = base;
        // shake fades even when no shot runs (a hit while walking shakes the normal camera too)
        Pose shakeOffsetPose = shakeOffset(dt);

        Result r;
        r.bars = barsNow(dt);
        if (m_mode == Mode::Player && !m_leaving) {
            if (m_shake.trauma <= 0.0f && r.bars <= 0.0f) { m_last = base; return r; }
            r.active = true; r.pose = applyShake(base, shakeOffsetPose); m_last = r.pose; return r;
        }
        Pose target = base;
        bool have = true;
        switch (m_mode) {
            case Mode::Shot: {
                if (!m_paused && !m_blendOnly) m_time += dt * m_shot.speed * m_speedMul;
                const float dur = m_shot.duration();
                float t = m_time;
                if (m_shot.loop && dur > 0.0f) t = std::fmod(m_time, dur);
                else if (dur > 0.0f && m_time >= dur && !m_leaving) { m_last = sample(m_shot, dur, base); target = m_last; endWithBlend(m_shot.blendOut, true); break; }
                target = sample(m_shot, t, base);
                break;
            }
            case Mode::Orbit: {
                if (!m_paused) m_orbitAngle += m_orbitSpeed * dt * m_speedMul;
                const float a = m_orbitAngle * kPi / 180.0f;
                target.pos = m_orbitCenter + glm::vec3(std::cos(a) * m_orbitRadius, m_orbitHeight, std::sin(a) * m_orbitRadius);
                lookAngles(target.pos, m_orbitCenter, target.yaw, target.pitch);
                target.roll = 0.0f; target.fov = m_fixedFov > 0.0f ? m_fixedFov : base.fov;
                break;
            }
            case Mode::Fixed: target = m_fixed; if (target.fov <= 0.0f) target.fov = base.fov; break;
            case Mode::Driven: {
                Pose p = base;
                have = m_driver && m_driver(p);
                if (have) { target = p; if (target.fov <= 0.0f) target.fov = base.fov; }
                break;
            }
            case Mode::Free: {
                if (m_freeStart) { m_free = base; m_freeStart = false; }
                m_free.yaw += in.lookX;
                m_free.pitch = std::clamp(m_free.pitch + in.lookY, -89.9f, 89.9f);
                const glm::vec3 f = forwardOf(m_free.yaw, m_free.pitch);
                const glm::vec3 right = glm::normalize(glm::cross(f, glm::vec3(0, 1, 0)));
                const float sp = m_freeSpeed * (in.fast ? 3.0f : 1.0f) * dt;
                m_free.pos += (f * in.forward + right * in.right + glm::vec3(0, 1, 0) * in.up) * sp;
                m_free.fov = base.fov;
                target = m_free;
                break;
            }
            case Mode::Player: target = base; break;
        }
        // the blend between the player's camera and the mode's
        float w = 1.0f;
        if (m_blendLen > 0.0f) {
            m_blend += (m_leaving ? -dt : dt) / m_blendLen;
            m_blend = std::clamp(m_blend, 0.0f, 1.0f);
            w = ease(Ease::Smooth, m_blend);
        } else if (m_leaving) { m_blend = 0.0f; w = 0.0f; }
        if (!have) w = 0.0f;
        Pose out = w >= 1.0f ? target : mix(base, target, w);
        const bool leaving = m_leaving;
        if (m_leaving && m_blend <= 0.0f) finishLeave();
        out = applyShake(out, shakeOffsetPose);
        m_last = out;
        r.active = true;
        r.pose = out;
        r.hideHud = m_flags.hideHud && (m_mode != Mode::Player);
        r.hideHand = m_flags.hideHand;
        r.hideBody = m_flags.hideBody;
        r.detached = true;
        r.lockInput = m_mode == Mode::Free || m_flags.lockInput;
        r.freeLook = m_mode == Mode::Free;
        if (m_mode == Mode::Player || leaving) { r.hideHud = false; r.lockInput = false; r.freeLook = false; r.hideHand = false; r.hideBody = false; }
        if (m_mode == Mode::Player) r.detached = false;
        m_lockNow = r.lockInput; m_hideHandNow = r.hideHand;
        return r;
    }

    // Is the player's own control off right now (a shot with lock_input, a free camera, or camera.lock_input(true))?
    bool inputLocked() const { return m_forceLock || m_lockNow; }
    void forceLock(bool on) { m_forceLock = on; }
    bool hidesHand() const { return m_hideHandNow; }
    const Pose& lastPose() const { return m_last; }
    float bars() const { return m_barsNow; }

private:
    void beginBlend(float seconds) {
        m_leaving = false;
        m_blendLen = seconds; m_blend = seconds > 0.0f ? 0.0f : 1.0f;
        m_blendOnly = false;
    }
    void endWithBlend(float seconds, bool finished) {
        // glide from the camera as it is now back to the player's
        m_leaving = true;
        m_blendLen = seconds; m_blend = 1.0f;
        if (seconds <= 0.0f) { m_blend = 0.0f; }
        const bool wasShot = m_mode == Mode::Shot;
        auto cb = std::move(m_onDone); m_onDone = nullptr;
        m_leaveFinished = finished && wasShot;
        m_mode = Mode::Fixed; m_fixed = m_last;                // hold the last pose while leaving
        m_driver = nullptr;
        m_barsTarget = 0.0f;
        if (seconds <= 0.0f) finishLeave();
        if (cb) cb(finished);
    }
    void finishLeave() { m_leaving = false; m_mode = Mode::Player; m_blend = 0.0f; m_blendLen = 0.0f; m_flags = Flags(); m_barsTarget = 0.0f; }
    void finishCurrent(bool finished) {
        if (m_mode == Mode::Player) return;
        auto cb = std::move(m_onDone); m_onDone = nullptr;
        m_leaving = false; m_mode = Mode::Player; m_driver = nullptr;
        if (cb) cb(finished);
    }
    float barsNow(float dt) {
        const float target = (m_mode != Mode::Player && !m_leaving) ? m_flags.bars : 0.0f;
        m_barsTarget = target;
        const float step = dt * 0.35f;                          // the bars slide in over about half a second
        if (m_barsNow < m_barsTarget) m_barsNow = std::min(m_barsTarget, m_barsNow + step);
        else m_barsNow = std::max(m_barsTarget, m_barsNow - step);
        return m_barsNow;
    }
    static float noise1(float x, float seed) {                  // smooth deterministic noise in -1..1
        return std::sin(x * 1.7f + seed) * 0.5f + std::sin(x * 2.9f + seed * 2.3f) * 0.3f + std::sin(x * 5.3f + seed * 0.7f) * 0.2f;
    }
    Pose shakeOffset(float dt) {
        Pose o; o.fov = 0.0f;
        if (m_shake.trauma <= 0.0f) return o;
        const float s = m_shake.trauma * m_shake.trauma;
        const float t = m_clock * m_shake.frequency;
        o.yaw = m_shake.maxAngle * s * noise1(t, 1.0f);
        o.pitch = m_shake.maxAngle * s * noise1(t, 7.0f);
        o.roll = m_shake.maxRoll * s * noise1(t, 13.0f);
        o.pos = glm::vec3(noise1(t, 21.0f), noise1(t, 29.0f), noise1(t, 37.0f)) * (m_shake.maxMove * s);
        m_shake.trauma = std::max(0.0f, m_shake.trauma - m_shake.decay * dt);
        return o;
    }
    static Pose applyShake(Pose p, const Pose& o) {
        p.yaw += o.yaw; p.pitch = std::clamp(p.pitch + o.pitch, -89.9f, 89.9f); p.roll += o.roll; p.pos += o.pos;
        return p;
    }

    Mode m_mode = Mode::Player;
    Shot m_shot;
    Flags m_flags;
    float m_time = 0.0f, m_clock = 0.0f, m_speedMul = 1.0f;
    bool m_paused = false;
    std::function<void(bool)> m_onDone;
    std::function<bool(Pose&)> m_driver;
    glm::vec3 m_orbitCenter{0.0f};
    float m_orbitRadius = 6.0f, m_orbitHeight = 2.0f, m_orbitSpeed = 10.0f, m_orbitAngle = 0.0f, m_fixedFov = 0.0f;
    Pose m_fixed, m_free, m_last, m_lastBase;
    float m_freeSpeed = 8.0f;
    bool m_freeStart = true;
    float m_blend = 1.0f, m_blendLen = 0.0f;
    bool m_leaving = false, m_blendOnly = false, m_leaveFinished = false;
    float m_barsNow = 0.0f, m_barsTarget = 0.0f;
    Shake m_shake;
    bool m_forceLock = false, m_lockNow = false, m_hideHandNow = false;
};

// One director for the game (the camera is a single thing).
inline Director& director() { static Director d; return d; }

}   // namespace camera
