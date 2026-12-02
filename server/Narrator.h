#pragma once
// Text to speech for the narrator (accessibility). The engine speaks text with the computer's
// own voice and knows nothing about menus or chat: the Lua library `narrator` (base mod) decides
// WHAT to say and WHEN, from the player's accessibility settings, and calls these functions.
//
//   Windows   SAPI 5 (the voices installed in Windows' Speech settings)
//   macOS     the `say` command
//   Linux     speech-dispatcher (`spd-say`), else `espeak-ng` / `espeak`, whichever is installed
//
// Speaking never blocks the game: a worker thread runs the voice and keeps a short queue.
// The text is passed to the voice as data (a wide string, or an argument of a program started
// without a shell), never run as a command.
//
// Lua (engine table):
//   engine.tts_available()            -> true if this computer can speak
//   engine.tts_backend()              -> "sapi", "say", "spd-say", "espeak-ng", "espeak" or ""
//   engine.tts_speak(text [, interrupt])  -> true if it was queued. interrupt: cut off what is being said
//   engine.tts_stop()                 stops speaking and empties the queue
//   engine.tts_is_speaking()          -> true while a voice is talking or text is waiting
//   engine.tts_set_rate(n)            -10 (slow) .. 10 (fast); 0 is normal
//   engine.tts_set_volume(n)          0 .. 100  (not on macOS: `say` has no volume)
//   engine.tts_set_voice(name)        a name from tts_voices(); "" = the system's default
//   engine.tts_voices()               -> { "Microsoft David Desktop", ... } (may be empty)

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
#ifndef NARRATOR_NO_LUA
#  include <sol/sol.hpp>
#endif

#ifdef _WIN32
#  ifndef WIN32_LEAN_AND_MEAN
#    define WIN32_LEAN_AND_MEAN
#  endif
#  ifndef NOMINMAX
#    define NOMINMAX
#  endif
#  include <windows.h>
#  include <sapi.h>
#  ifdef _MSC_VER
#    pragma comment(lib, "sapi.lib")     // the SAPI classes' ids
#    pragma comment(lib, "ole32.lib")
#  endif
#else
#  include <fcntl.h>
#  include <signal.h>
#  include <spawn.h>
#  include <sys/wait.h>
#  include <unistd.h>
extern char** environ;
#endif

namespace narrator {

constexpr size_t kMaxSpeech = 600;     // characters of one utterance
constexpr size_t kMaxQueue  = 8;       // waiting utterances (older ones are dropped)

// Only printable text goes to a voice: control characters are spaces, runs of spaces are one.
inline std::string cleanText(const std::string& in) {
    std::string out;
    bool space = true;
    for (unsigned char c : in) {
        if (c < 32 || c == 127) c = ' ';
        if (c == ' ') { if (space) continue; space = true; }
        else space = false;
        out.push_back(static_cast<char>(c));
    }
    while (!out.empty() && out.back() == ' ') out.pop_back();
    if (out.size() > kMaxSpeech) {
        out.resize(kMaxSpeech);
        // (don't cut a UTF-8 character in half)
        while (!out.empty() && (static_cast<unsigned char>(out.back()) & 0xC0) == 0x80) out.pop_back();
        if (!out.empty() && static_cast<unsigned char>(out.back()) >= 0xC0) out.pop_back();
    }
    return out;
}

class Speaker {
public:
    static Speaker& get() { static Speaker s; return s; }

    bool available() { ensureStarted(); return m_available.load(); }
    std::string backend() { ensureStarted(); return m_backend; }

    bool speak(const std::string& raw, bool interrupt) {
        const std::string text = cleanText(raw);
        if (text.empty()) return false;
        ensureStarted();
        if (!m_available.load()) return false;
        std::lock_guard<std::mutex> lock(m_mutex);
        if (interrupt) { m_queue.clear(); cancelCurrentLocked(); }
        while (m_queue.size() >= kMaxQueue) m_queue.pop_front();
        m_queue.push_back({ text, m_rate, m_volume, m_voice });
        m_cv.notify_all();
        return true;
    }
    void stop() {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_queue.clear();
        cancelCurrentLocked();
    }
    bool speaking() {
        std::lock_guard<std::mutex> lock(m_mutex);
        return m_busy || !m_queue.empty();
    }
    void setRate(int r) { std::lock_guard<std::mutex> l(m_mutex); m_rate = std::clamp(r, -10, 10); }
    void setVolume(int v) { std::lock_guard<std::mutex> l(m_mutex); m_volume = std::clamp(v, 0, 100); }
    void setVoice(const std::string& v) { std::lock_guard<std::mutex> l(m_mutex); m_voice = v.substr(0, 200); }

    std::vector<std::string> voices() {
        ensureStarted();
        std::lock_guard<std::mutex> lock(m_voicesMutex);
        return m_voices;
    }

    ~Speaker() { shutdown(); }
    void shutdown() {
        {
            std::lock_guard<std::mutex> lock(m_mutex);
            m_quit = true;
            m_queue.clear();
            cancelCurrentLocked();
            m_cv.notify_all();
        }
        if (m_thread.joinable()) m_thread.join();
    }

private:
    struct Item { std::string text; int rate; int volume; std::string voice; };

    std::mutex m_mutex, m_voicesMutex;
    std::condition_variable m_cv;
    std::deque<Item> m_queue;
    std::thread m_thread;
    std::once_flag m_once;
    std::atomic<bool> m_available{false};
    std::atomic<bool> m_ready{false};      // the worker has finished looking for a voice
    bool m_busy = false, m_quit = false;
    int m_rate = 0, m_volume = 100;
    std::string m_voice, m_backend;
    std::vector<std::string> m_voices;

    void ensureStarted() {
        std::call_once(m_once, [this] {
            m_thread = std::thread([this] { run(); });
            // (the worker finds out within moments whether a voice exists; wait briefly for it)
            for (int i = 0; i < 300 && !m_ready.load(); ++i)
                std::this_thread::sleep_for(std::chrono::milliseconds(10));
        });
    }

#ifdef _WIN32
    ISpVoice* m_voiceObj = nullptr;

    static std::wstring widen(const std::string& s) {
        if (s.empty()) return L"";
        const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
        std::wstring w(static_cast<size_t>(std::max(n, 0)), L'\0');
        if (n > 0) MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &w[0], n);
        return w;
    }
    static std::string narrow(const wchar_t* w) {
        if (!w) return {};
        const int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
        std::string s(static_cast<size_t>(std::max(n, 1)), '\0');
        if (n > 0) WideCharToMultiByte(CP_UTF8, 0, w, -1, &s[0], n, nullptr, nullptr);
        s.resize(std::strlen(s.c_str()));
        return s;
    }
    void cancelCurrentLocked() {
        if (m_voiceObj) m_voiceObj->Speak(L"", SPF_PURGEBEFORESPEAK | SPF_ASYNC, nullptr);
    }

    void listVoices() {
        std::vector<std::string> names;
        ISpObjectTokenCategory* cat = nullptr;
        if (SUCCEEDED(CoCreateInstance(CLSID_SpObjectTokenCategory, nullptr, CLSCTX_ALL, IID_ISpObjectTokenCategory,
                                       reinterpret_cast<void**>(&cat))) && cat) {
            if (SUCCEEDED(cat->SetId(SPCAT_VOICES, FALSE))) {
                IEnumSpObjectTokens* e = nullptr;
                if (SUCCEEDED(cat->EnumTokens(nullptr, nullptr, &e)) && e) {
                    ULONG n = 0;
                    e->GetCount(&n);
                    for (ULONG i = 0; i < n && i < 64; ++i) {
                        ISpObjectToken* tok = nullptr;
                        if (FAILED(e->Item(i, &tok)) || !tok) continue;
                        LPWSTR name = nullptr;
                        if (SUCCEEDED(tok->GetStringValue(nullptr, &name)) && name) {
                            names.push_back(narrow(name));
                            CoTaskMemFree(name);
                        }
                        tok->Release();
                    }
                    e->Release();
                }
            }
            cat->Release();
        }
        std::lock_guard<std::mutex> lock(m_voicesMutex);
        m_voices = names;
    }

    void selectVoice(const std::string& want) {
        if (want.empty() || !m_voiceObj) return;
        ISpObjectTokenCategory* cat = nullptr;
        if (FAILED(CoCreateInstance(CLSID_SpObjectTokenCategory, nullptr, CLSCTX_ALL, IID_ISpObjectTokenCategory,
                                    reinterpret_cast<void**>(&cat))) || !cat) return;
        if (SUCCEEDED(cat->SetId(SPCAT_VOICES, FALSE))) {
            IEnumSpObjectTokens* e = nullptr;
            if (SUCCEEDED(cat->EnumTokens(nullptr, nullptr, &e)) && e) {
                ULONG n = 0;
                e->GetCount(&n);
                for (ULONG i = 0; i < n; ++i) {
                    ISpObjectToken* tok = nullptr;
                    if (FAILED(e->Item(i, &tok)) || !tok) continue;
                    LPWSTR name = nullptr;
                    bool match = false;
                    if (SUCCEEDED(tok->GetStringValue(nullptr, &name)) && name) {
                        match = narrow(name) == want;
                        CoTaskMemFree(name);
                    }
                    if (match) m_voiceObj->SetVoice(tok);
                    tok->Release();
                    if (match) break;
                }
                e->Release();
            }
        }
        cat->Release();
    }

    void run() {
        const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
        if (SUCCEEDED(CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_ALL, IID_ISpVoice,
                                       reinterpret_cast<void**>(&m_voiceObj))) && m_voiceObj) {
            m_available = true;
            m_backend = "sapi";
        }
        m_ready = true;
        if (m_available) listVoices();
        std::string lastVoice = "\x01";
        while (true) {
            Item item;
            {
                std::unique_lock<std::mutex> lock(m_mutex);
                m_cv.wait(lock, [this] { return m_quit || !m_queue.empty(); });
                if (m_quit) break;
                item = std::move(m_queue.front());
                m_queue.pop_front();
                m_busy = true;
            }
            if (m_voiceObj) {
                if (item.voice != lastVoice) { selectVoice(item.voice); lastVoice = item.voice; }
                m_voiceObj->SetRate(item.rate);
                m_voiceObj->SetVolume(static_cast<USHORT>(item.volume));
                const std::wstring w = widen(item.text);
                if (SUCCEEDED(m_voiceObj->Speak(w.c_str(), SPF_ASYNC | SPF_IS_NOT_XML | SPF_PURGEBEFORESPEAK, nullptr))) {
                    // wait until it is done, or something cuts it off (stop() purges it: then this returns)
                    while (true) {
                        if (m_voiceObj->WaitUntilDone(100) == S_OK) break;
                        std::lock_guard<std::mutex> lock(m_mutex);
                        if (m_quit) break;
                    }
                }
            }
            std::lock_guard<std::mutex> lock(m_mutex);
            m_busy = false;
        }
        if (m_voiceObj) { m_voiceObj->Release(); m_voiceObj = nullptr; }
        if (com) CoUninitialize();
    }
#else
    std::atomic<pid_t> m_child{0};

    void cancelCurrentLocked() {
        const pid_t p = m_child.load();
        if (p > 0) kill(p, SIGTERM);
    }

    static bool inPath(const char* program) {
        const char* path = std::getenv("PATH");
        if (!path) return false;
        std::string dirs = path;
        size_t start = 0;
        while (start <= dirs.size()) {
            size_t end = dirs.find(':', start);
            if (end == std::string::npos) end = dirs.size();
            const std::string dir = dirs.substr(start, end - start);
            if (!dir.empty()) {
                const std::string full = dir + "/" + program;
                if (access(full.c_str(), X_OK) == 0) return true;
            }
            start = end + 1;
        }
        return false;
    }

    // Lines of a fixed command's output (no user text is ever part of these commands)
    static std::vector<std::string> outputLines(const char* command) {
        std::vector<std::string> lines;
        FILE* f = popen(command, "r");
        if (!f) return lines;
        char buf[512];
        while (std::fgets(buf, sizeof buf, f) && lines.size() < 400) {
            std::string s = buf;
            while (!s.empty() && (s.back() == '\n' || s.back() == '\r')) s.pop_back();
            lines.push_back(s);
        }
        pclose(f);
        return lines;
    }

    void listVoices() {
        std::vector<std::string> names;
#ifdef __APPLE__
        for (const auto& l : outputLines("say -v '?' 2>/dev/null")) {          // "Alex    en_US    # Most people..."
            const size_t cut = l.find("  ");
            names.push_back(cut == std::string::npos ? l : l.substr(0, cut));
        }
#else
        if (m_backend == "espeak-ng" || m_backend == "espeak") {
            const auto lines = outputLines(m_backend == "espeak-ng" ? "espeak-ng --voices 2>/dev/null" : "espeak --voices 2>/dev/null");
            for (size_t i = 1; i < lines.size() && names.size() < 120; ++i) {   // "Pty Language Age/Gender VoiceName File Other"
                std::vector<std::string> cols;
                size_t p = 0;
                while (p < lines[i].size()) {
                    while (p < lines[i].size() && lines[i][p] == ' ') ++p;
                    size_t q = p;
                    while (q < lines[i].size() && lines[i][q] != ' ') ++q;
                    if (q > p) cols.push_back(lines[i].substr(p, q - p));
                    p = q;
                }
                if (cols.size() >= 4) names.push_back(cols[3]);
            }
        } else if (m_backend == "spd-say") {
            for (const auto& l : outputLines("spd-say -L 2>/dev/null")) {        // "NAME  LANGUAGE  VARIANT"
                std::string name = l.substr(0, l.find(' '));
                if (!name.empty() && name != "NAME" && names.size() < 120) names.push_back(name);
            }
        }
#endif
        std::lock_guard<std::mutex> lock(m_voicesMutex);
        m_voices = names;
    }

    std::vector<std::string> command(const Item& it) {
        std::vector<std::string> a;
        const bool voice = !it.voice.empty() && it.voice.find_first_of("\n\r\t") == std::string::npos && it.voice[0] != '-';
        if (m_backend == "say") {
            a = { "say", "-r", std::to_string(std::clamp(175 + it.rate * 18, 70, 420)) };
            if (voice) { a.push_back("-v"); a.push_back(it.voice); }
            a.push_back("--");
        } else if (m_backend == "spd-say") {
            a = { "spd-say", "-w", "-r", std::to_string(it.rate * 10), "-i", std::to_string(it.volume * 2 - 100) };
            if (voice) { a.push_back("-y"); a.push_back(it.voice); }
            a.push_back("--");
        } else {   // espeak-ng / espeak
            a = { m_backend, "-s", std::to_string(std::clamp(175 + it.rate * 14, 80, 450)), "-a", std::to_string(it.volume * 2) };
            if (voice) { a.push_back("-v"); a.push_back(it.voice); }
            a.push_back("--");
        }
        a.push_back(it.text);
        return a;
    }

    void run() {
#ifdef __APPLE__
        if (inPath("say")) m_backend = "say";
#else
        if (inPath("spd-say")) m_backend = "spd-say";
        else if (inPath("espeak-ng")) m_backend = "espeak-ng";
        else if (inPath("espeak")) m_backend = "espeak";
#endif
        if (!m_backend.empty()) m_available = true;
        m_ready = true;
        if (m_available) listVoices();
        while (true) {
            Item item;
            {
                std::unique_lock<std::mutex> lock(m_mutex);
                m_cv.wait(lock, [this] { return m_quit || !m_queue.empty(); });
                if (m_quit) break;
                item = std::move(m_queue.front());
                m_queue.pop_front();
                m_busy = true;
            }
            const std::vector<std::string> args = command(item);
            std::vector<char*> argv;
            for (const auto& s : args) argv.push_back(const_cast<char*>(s.c_str()));
            argv.push_back(nullptr);
            pid_t pid = 0;
            // no shell: the program and its arguments, exactly as listed
            posix_spawn_file_actions_t fa;
            posix_spawn_file_actions_init(&fa);
            posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0);
            posix_spawn_file_actions_addopen(&fa, 1, "/dev/null", O_WRONLY, 0);
            posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0);
            const int rc = posix_spawnp(&pid, argv[0], &fa, nullptr, argv.data(), environ);
            posix_spawn_file_actions_destroy(&fa);
            if (rc == 0) {
                {
                    std::lock_guard<std::mutex> lock(m_mutex);
                    m_child = pid;
                    if (m_quit) kill(pid, SIGTERM);
                }
                int status = 0;
                while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
                m_child = 0;
            }
            std::lock_guard<std::mutex> lock(m_mutex);
            m_busy = false;
        }
    }
#endif
};

// ---------------------------------------------------------------------------
// Lua
// ---------------------------------------------------------------------------
#ifndef NARRATOR_NO_LUA
inline void install(sol::table& engine) {
    engine["tts_available"] = []() { return Speaker::get().available(); };
    engine["tts_backend"]   = []() { return Speaker::get().backend(); };
    engine["tts_speak"]     = [](const std::string& text, sol::optional<bool> interrupt) {
        return Speaker::get().speak(text, interrupt.value_or(false));
    };
    engine["tts_stop"]      = []() { Speaker::get().stop(); };
    engine["tts_is_speaking"] = []() { return Speaker::get().speaking(); };
    engine["tts_set_rate"]  = [](int n) { Speaker::get().setRate(n); };
    engine["tts_set_volume"] = [](int n) { Speaker::get().setVolume(n); };
    engine["tts_set_voice"] = [](const std::string& v) { Speaker::get().setVoice(v); };
    engine["tts_voices"]    = [](sol::this_state ts) {
        sol::state_view L(ts);
        sol::table t = L.create_table();
        int i = 1;
        for (const auto& v : Speaker::get().voices()) t[i++] = v;
        return t;
    };
}

#endif // NARRATOR_NO_LUA

} // namespace narrator
