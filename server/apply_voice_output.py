#!/usr/bin/env python3
"""Voice chat on its own audio output device.
  * Settings > Sound > "Voice Chat Output": a drop-down of every sound device (the game's own is the first line).
    Route it to a virtual cable and OBS can record voice chat as its own track, or mute it, without touching the game.
  * the Settings screen gets a real drop-down control (also for client mods: a "choice" setting with more than 4 choices)
  * developers: voice.list_output_devices() / voice.get_output_device() / voice.set_output_device(name [, { remember = true }])
    in game mods and client mods (client.voice); engine.get_audio_devices() and engine.set_voice_output_device(name) for menus
Needs server\\VoiceOutput.h (copy it next to VoiceAudio.h first).
Patches server\\VoiceChat.h, server\\VoiceAudio.h, source\\main.cpp and mods\\base\\settings_menu.lua.
Run from D:\\Dev\\TestVoxel. Keeps .bak; safe to run twice."""
import os, sys, shutil

def write(path, out, s):
    if out != s:
        if not os.path.exists(path + ".bak"): shutil.copyfile(path, path + ".bak")
        tmp = path + ".tmp"; open(tmp, "w", encoding="utf-8", newline="").write(out); os.replace(tmp, path)

def patch(path, edits):
    if not os.path.exists(path): sys.exit("not found: " + path)
    s = open(path, encoding="utf-8").read(); out = s
    print(path)
    for name, old, new, marker in edits:
        if marker in out: print("  already:", name); continue
        if out.count(old) != 1: print("  MISSING (skipped):", name, "(%d matches)" % out.count(old)); continue
        out = out.replace(old, new); print("  ok:", name)
    write(path, out, s)

if not os.path.exists(os.path.join("server", "VoiceOutput.h")): sys.exit("copy VoiceOutput.h into server\\ first")

# ---- VoiceChat.h: the interface and the Lua functions ----
LIST_BLOCK = '''    v["list_input_devices"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        if (C->audio) for (const auto& d : C->audio->inputDevices()) t[i++] = d;
        return t;
    };
'''
NEW_BINDINGS = '''    // Where the voice of other players plays: "" = the game's own sound device, or any name from list_output_devices()
    v["list_output_devices"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        if (C->audio) for (const auto& d : C->audio->outputDevices()) t[i++] = d;
        return t;
    };
    v["get_output_device"] = [C]() { return C->audio ? C->audio->outputDevice() : std::string(); };
    v["set_output_device"] = [C](const std::string& name, sol::optional<sol::table> opts) {
        std::string why;
        const bool ok = C->audio && C->audio->setOutputDevice(name, &why);
        if (ok && opts && (*opts).get_or("remember", false) && C->rememberOutputDevice) C->rememberOutputDevice(name);
        return std::make_tuple(ok, why);
    };
'''
p = os.path.join("server", "VoiceChat.h")
if not os.path.exists(p): sys.exit("not found: " + p)
s = open(p, encoding="utf-8").read(); out = s
print(p)
if "outputDevices()" in out: print("  already: interface")
else:
    old = "    virtual void service() {}                                                // once a frame\n"
    if out.count(old) != 1: print("  MISSING (skipped): interface (%d matches)" % out.count(old))
    else:
        out = out.replace(old, old + '''    // where voice plays: "" = the game's own sound device, otherwise one of outputDevices()
    virtual std::vector<std::string> outputDevices() { return {}; }
    virtual std::string outputDevice() { return {}; }
    virtual bool setOutputDevice(const std::string&, std::string* why = nullptr) { if (why) *why = "Not supported here"; return false; }
    virtual void setListener(const glm::vec3&, const glm::vec3&, const glm::vec3&) {}   // (the voice output has its own listener)
'''); print("  ok: interface")
if "rememberOutputDevice" in out: print("  already: remember hook")
else:
    old = "    AudioBackend* audio = nullptr;\n    IO io;\n"
    if out.count(old) != 1: print("  MISSING (skipped): remember hook (%d matches)" % out.count(old))
    else:
        out = out.replace(old, "    AudioBackend* audio = nullptr;\n    std::function<void(const std::string&)> rememberOutputDevice;   // voice.set_output_device(name, { remember = true })\n    IO io;\n"); print("  ok: remember hook")
if "list_output_devices" in out: print("  already: Lua functions")
else:
    n = out.count(LIST_BLOCK)
    if n < 1: print("  MISSING (skipped): Lua functions (0 matches)")
    else:
        out = out.replace(LIST_BLOCK, LIST_BLOCK + NEW_BINDINGS); print("  ok: Lua functions (%d places)" % n)
write(p, out, s)

# ---- VoiceAudio.h: the second output ----
p = os.path.join("server", "VoiceAudio.h")
if not os.path.exists(p): sys.exit("not found: " + p)
s = open(p, encoding="utf-8").read(); out = s
print(p)
TAIL = '''    int streamOpen() override {
        if (!available()) return 0;
        OutScope scope(m_out);
        Stream s;
        if (!revive(s)) return 0;
        const int h = m_next++;
        m_streams[h] = s;
        return h;
    }
    void streamClose(int h) override {
        auto it = m_streams.find(h);
        if (it == m_streams.end()) return;
        OutScope scope(m_out);
        destroy(it->second);
        m_streams.erase(it);
    }
    void streamQueue(int h, const int16_t* pcm, size_t n, int rate) override {
        auto it = m_streams.find(h);
        if (it == m_streams.end() || !pcm || n == 0) return;
        OutScope scope(m_out);
        Stream& s = it->second;
        if (!s.source && !revive(s)) return;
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
        if (it == m_streams.end() || !it->second.source) return 0;
        OutScope scope(m_out);
        reclaim(it->second);
        size_t total = 0;
        for (const auto& b : it->second.sizes) total += b.second;
        return total;
    }
    void streamPlace(int h, bool positional, const glm::vec3& pos, float maxDistance) override {
        auto it = m_streams.find(h);
        if (it == m_streams.end()) return;
        OutScope scope(m_out);
        Stream& s = it->second;
        if (!s.source && !revive(s)) return;
        const ALuint src = s.source;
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
        if (it == m_streams.end()) return;
        OutScope scope(m_out);
        Stream& s = it->second;
        if (!s.source && !revive(s)) return;
        alSourcef(s.source, AL_GAIN, gain);
    }

    // ---- where voice plays ----
    std::vector<std::string> outputDevices() override { return OutputRoute::devices(); }
    std::string outputDevice() override { return m_out.name; }
    // "" = the game's own device. The speakers playing now are moved over (what was queued is dropped)
    bool setOutputDevice(const std::string& device, std::string* why = nullptr) override {
        if (device == m_out.name) return true;
        { OutScope scope(m_out); for (auto& [h, s] : m_streams) destroy(s); }       // (in the old device's context)
        OutputRoute fresh;
        if (!fresh.open(device, why)) {
            // the old one is gone: back to the game's device, the streams start again there
            m_out.close();
            return false;
        }
        m_out.close();
        m_out = fresh;
        fresh.ctx = nullptr; fresh.dev = nullptr;                                        // (m_out owns them now)
        return true;
    }
    void setListener(const glm::vec3& pos, const glm::vec3& forward, const glm::vec3& up) override { m_out.setListener(pos, forward, up); }

private:
    struct Stream {
        ALuint source = 0;                                     // 0 = its device was changed: made again when it is used
        std::vector<ALuint> free;                              // buffers ready to be filled again
        std::deque<std::pair<ALuint, size_t>> sizes;           // queued buffers, oldest first, with their samples
    };
    ALCdevice* m_capture = nullptr;
    OutputRoute m_out;
    std::map<int, Stream> m_streams;
    int m_next = 1;

    // a source in the current context (the voice output's, when there is one)
    static bool revive(Stream& s) {
        alGenSources(1, &s.source);
        if (alGetError() != AL_NO_ERROR) { s.source = 0; return false; }
        alSourcef(s.source, AL_ROLLOFF_FACTOR, 1.0f);
        alSourcei(s.source, AL_SOURCE_RELATIVE, AL_TRUE);
        alSource3f(s.source, AL_POSITION, 0.0f, 0.0f, 0.0f);
        return true;
    }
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
            s.source = 0;
        }
        for (ALuint b : s.free) alDeleteBuffers(1, &b);
        s.free.clear();
        s.sizes.clear();
    }
};

} // namespace voice
'''
if "OutputRoute m_out" in out: print("  already: the second output")
else:
    a = out.find("    int streamOpen() override {")
    if a < 0: print("  MISSING (skipped): the second output (streamOpen not found)")
    else:
        out = out[:a] + TAIL
        out = out.replace('#include "VoiceChat.h"\n', '#include "VoiceChat.h"\n#include "VoiceOutput.h"\n', 1)
        out = out.replace("    bool available() override { return alcGetCurrentContext() != nullptr; }",
                          "    bool available() override { return alcGetCurrentContext() != nullptr || m_out.active(); }", 1)
        out = out.replace("        for (auto& [h, s] : m_streams) destroy(s);\n        m_streams.clear();\n    }\n",
                          "        { OutScope scope(m_out); for (auto& [h, s] : m_streams) destroy(s); }\n        m_streams.clear();\n        m_out.close();\n    }\n", 1)
        print("  ok: the second output")
write(p, out, s)

# ---- main.cpp ----
patch(os.path.join("source", "main.cpp"), [
 ("the listener", '                g_Audio.setListener(eye, fwd, glm::vec3(0.0f, 1.0f, 0.0f));\n',
  '                g_Audio.setListener(eye, fwd, glm::vec3(0.0f, 1.0f, 0.0f));\n                g_VoiceAudio.setListener(eye, fwd, glm::vec3(0.0f, 1.0f, 0.0f));   // (voice on its own output device)\n', 'g_VoiceAudio.setListener('),
 ("remembered device", '        g_Voice.audio = &g_VoiceAudio;\n',
  '''        g_Voice.audio = &g_VoiceAudio;
        g_Voice.rememberOutputDevice = [](const std::string& n) { g_Settings["voice_output_device"] = n; saveSettings(); };
        {   // the voice output device the player chose last time (Settings > Sound)
            const auto it = g_Settings.find("voice_output_device");
            std::string why;
            if (it != g_Settings.end() && !it->second.empty() && !g_VoiceAudio.setOutputDevice(it->second, &why))
                std::cerr << "[Voice] Audio device '" << it->second << "': " << why << " - using the game's output" << std::endl;
        }
''', 'g_Voice.rememberOutputDevice'),
 ("engine functions", '        engineTable["reset_keybinds"] = []() { resetKeybinds(); };\n',
  '''        engineTable["reset_keybinds"] = []() { resetKeybinds(); };
        // Sound devices, for the Settings screen: engine.get_audio_devices() -> { outputs = { names }, default_output = name,
        // inputs = { names }, voice_output = the name voice chat plays through ("" = the game's own) }
        engineTable["get_audio_devices"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            sol::table outs = lv.create_table(), ins = lv.create_table();
            int i = 1;
            for (const auto& d : g_VoiceAudio.outputDevices()) outs[i++] = d;
            i = 1;
            for (const auto& d : g_VoiceAudio.inputDevices()) ins[i++] = d;
            t["outputs"] = outs; t["inputs"] = ins;
            t["default_output"] = voice::OutputRoute::defaultDevice();
            t["voice_output"] = g_VoiceAudio.outputDevice();
            return t;
        };
        // engine.set_voice_output_device(name) -> true, or false + why. "" = the game's own device. Remembered.
        engineTable["set_voice_output_device"] = [](const std::string& name) {
            std::string why;
            const bool ok = g_VoiceAudio.setOutputDevice(name, &why);
            if (ok) { g_Settings["voice_output_device"] = name; saveSettings(); }
            return std::make_tuple(ok, why);
        };
''', 'engineTable["get_audio_devices"]'),
])

# ---- settings_menu.lua: a drop-down control, and the voice output on the Sound tab ----
patch(os.path.join("mods", "base", "settings_menu.lua"), [
 ("state", '    editing = nil,        -- the text item being typed in (nil = none)\n',
  '    editing = nil,        -- the text item being typed in (nil = none)\n    dropdown = nil,       -- the drop-down list that is open: { item, x, y, w, scroll }\n    voice_output = nil,   -- the "Voice Chat Output" item on the Sound tab\n', 'dropdown = nil,       -- the drop-down list'),
 ("read the devices", '    state.video, state.sound = {}, {}\n',
  '''    state.voice_output = nil
    if engine and engine.get_audio_devices then
        local dev = engine.get_audio_devices() or {}
        local opts = { { label = "Same as game sound", value = "" } }
        local known = false
        for _, name in ipairs(dev.outputs or {}) do
            opts[#opts + 1] = { label = (name:gsub("^OpenAL Soft on ", "")), value = name }
            if name == dev.voice_output then known = true end
        end
        if dev.voice_output and dev.voice_output ~= "" and not known then       -- (chosen earlier, not plugged in now)
            opts[#opts + 1] = { label = dev.voice_output .. " (not found)", value = dev.voice_output }
        end
        state.voice_output = { id = "voice_output", kind = "dropdown", label = "Voice Chat Output", options = opts,
            value = dev.voice_output or "", note = "Players' voices play here. Send it to its own device and OBS can record it as a separate track." }
    end
    state.video, state.sound = {}, {}
''', 'state.voice_output = nil\n    if engine and engine.get_audio_devices'),
 ("list it", '        section("Volume")\n        for _, s in ipairs(state.sound) do row(s) end\n',
  '        section("Volume")\n        for _, s in ipairs(state.sound) do row(s) end\n        if state.voice_output then section("Voice Chat"); row(state.voice_output) end\n', 'row(state.voice_output)'),
 ("saving", 'local function set_value(item, value)\n', 'local function set_value(item, value)\n    if item.id == "voice_output" then return engine.set_voice_output_device(value) end\n', 'engine.set_voice_output_device(value)'),
 ("the widget", '    if item.kind == "text" then\n        local w = math.min((item.wide',
  '''    if item.kind == "dropdown" then
        local w = math.min(math.floor(L.listW * 0.55), 280 * S)
        return { kind = "dropdown", x = right - w, y = cy, w = w, h = ch }
    end
    if item.kind == "text" then
        local w = math.min((item.wide''', 'kind = "dropdown", x = right - w'),
 ("drawing it", '            elseif wdg.kind == "field" then\n                draw_field(wdg, item, S, fs)\n',
  '''            elseif wdg.kind == "dropdown" then
                local open = state.dropdown and state.dropdown.item.id == item.id
                box(wdg.x, wdg.y, wdg.w, wdg.h, S, C.control)
                outline(wdg.x, wdg.y, wdg.w, wdg.h, S, (open or hov) and C.control_hover or C.control_edge)
                local cur = tostring(item.value)
                for _, o in ipairs(item.options or {}) do if o.value == item.value then cur = o.label end end
                text_mid(fit(cur, wdg.w - 24 * S, fs * 0.9), wdg.x + 6 * S, wdg.y, wdg.h, fs * 0.9, C.text, false, S)
                local ax, ay, as = wdg.x + wdg.w - 12 * S, wdg.y + math.floor(wdg.h / 2), 4 * S         -- the little arrow
                if ui.draw_triangle then
                    if open then ui.draw_triangle(ax - as, ay + as / 2, ax + as, ay + as / 2, ax, ay - as / 2, C.detail[1], C.detail[2], C.detail[3], 1)
                    else ui.draw_triangle(ax - as, ay - as / 2, ax + as, ay - as / 2, ax, ay + as / 2, C.detail[1], C.detail[2], C.detail[3], 1) end
                end
                if item.note and inside(mx, my, L.listX, ry, L.listW, rh) then state.hover_note = item.note end
            elseif wdg.kind == "field" then
                draw_field(wdg, item, S, fs)
''', 'wdg.kind == "dropdown" then\n                local open'),
 ("the open list", '    draw_list(L, mx, my)\n    if advHover then',
  '''    draw_list(L, mx, my)
    draw_dropdown(L, mx, my)
    if advHover then''', 'draw_dropdown(L, mx, my)'),
 ("clicks", '    -- Clicking anywhere except the box being typed in saves what was typed\n    if state.editing then\n',
  '''    -- An open drop-down takes the click: choose a line, or close it
    if state.dropdown then
        local d = state.dropdown
        local pick = dropdown_hit(L, mx, my)
        state.dropdown = nil
        if pick then
            local ok, err = set_value(d.item, pick.value)
            if ok == false then state.message = err end
            refresh()
        end
        return true
    end

    -- Clicking anywhere except the box being typed in saves what was typed
    if state.editing then
''', 'local pick = dropdown_hit(L, mx, my)'),
 ("open it", '            elseif hit and w.kind == "key" then\n',
  '''            elseif hit and w.kind == "dropdown" then
                state.dropdown = { item = item, x = w.x, y = w.y, w = w.w, h = w.h, scroll = 0 }
                state.waiting = nil
                return true
            elseif hit and w.kind == "key" then
''', 'hit and w.kind == "dropdown"'),
 ("scroll", 'function handle_settings_scroll(dy)\n',
  '''function handle_settings_scroll(dy)
    if state.dropdown then
        state.dropdown.scroll = state.dropdown.scroll - (dy > 0 and 1 or dy < 0 and -1 or 0)
        return
    end
''', 'if state.dropdown then\n        state.dropdown.scroll'),
 ("escape", 'function handle_settings_key(key, action, mods)\n',
  '''function handle_settings_key(key, action, mods)
    if state.dropdown then
        if action == ui.actions.PRESS and key == ui.keys.ESCAPE then state.dropdown = nil end
        return true
    end
''', 'if state.dropdown then\n        if action == ui.actions.PRESS'),
 ("one Voice Chat heading", '    do\n        local last\n        for _, s in ipairs(state.client or {}) do\n',
  '    do\n        local last                    -- (a mod\'s settings go under the heading that is already there, like Voice Chat)\n        for i = #out, 1, -1 do if out[i].section then last = out[i].section; break end end\n        for _, s in ipairs(state.client or {}) do\n', 'under the heading that is already there'),
 ("the list's drawing", 'local function draw_list(L, mx, my)\n',
  '''-- The open drop-down: where its lines are (and which one is at the mouse)
local function dropdown_rows(L)
    local d = state.dropdown
    if not d then return nil end
    local S = L.S
    local rh = Theme.control_h * S + 4 * S
    local opts = d.item.options or {}
    local maxRows = math.max(3, math.min(8, #opts))
    local w = math.max(d.w, math.min(300 * S, L.cardW * 0.7))
    local x = math.min(d.x + d.w - w, L.cardX + L.cardW - w - 8 * S)
    x = math.max(x, L.cx + 4 * S)
    local rows = math.min(maxRows, #opts)
    local h = rows * rh + 4 * S
    local y = d.y + d.h + 2 * S
    if y + h > L.cardY + L.cardH then y = d.y - h - 2 * S end            -- no room below: above
    d.scroll = clamp(d.scroll, 0, math.max(0, #opts - rows))
    return { x = x, y = y, w = w, h = h, rh = rh, rows = rows, opts = opts, first = d.scroll }
end

local function dropdown_hit(L, mx, my)
    local r = dropdown_rows(L)
    if not r or not inside(mx, my, r.x, r.y, r.w, r.h) then return nil end
    local i = r.first + math.floor((my - r.y - 2 * L.S) / r.rh) + 1
    return r.opts[i]
end

local function draw_dropdown(L, mx, my)
    local r = dropdown_rows(L)
    if not r then return end
    local S, fs = L.S, L.fs
    box(r.x - S, r.y - S, r.w + 2 * S, r.h + 2 * S, 2 * S, { 0, 0, 0, 0.55 })
    box(r.x, r.y, r.w, r.h, 2 * S, { 0.10, 0.11, 0.15, 1 })
    outline(r.x, r.y, r.w, r.h, S, C.control_edge)
    local cur = state.dropdown.item.value
    for i = 1, r.rows do
        local o = r.opts[r.first + i]
        local ry = r.y + 2 * S + (i - 1) * r.rh
        local hov = inside(mx, my, r.x, ry, r.w, r.rh)
        if o.value == cur then box(r.x + 2 * S, ry, r.w - 4 * S, r.rh, S, { C.accent[1], C.accent[2], C.accent[3], 0.9 })
        elseif hov then box(r.x + 2 * S, ry, r.w - 4 * S, r.rh, S, { 1, 1, 1, 0.09 }) end
        text_mid(fit(o.label, r.w - 16 * S, fs * 0.9), r.x + 8 * S, ry, r.rh, fs * 0.9, o.value == cur and C.accent_text or C.text, false, S)
    end
    if #r.opts > r.rows then                                               -- more lines than fit: a thin scroll bar
        local frac = r.rows / #r.opts
        local th = math.max(10 * S, math.floor((r.h - 4 * S) * frac))
        local ty = r.y + 2 * S + math.floor((r.h - 4 * S - th) * (r.first / (#r.opts - r.rows)))
        box(r.x + r.w - 4 * S, ty, 2 * S, th, 0, { 1, 1, 1, 0.35 })
    end
end

local function draw_list(L, mx, my)
''', 'function draw_dropdown(L, mx, my)'),
])
