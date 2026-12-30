// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Chat window: message log, text input with history, "/" commands with suggestions.
// In multiplayer, typed messages are handed to the message sender (see main.cpp),
// which sends them to the server; otherwise they're shown locally.

#include "rhi/Rhi.h"
#include <glm/glm.hpp>
#include <cstddef>
#include <deque>
#include <functional>
#include <string>
#include <utility>
#include <vector>

struct GLFWwindow;
class FontRenderer;

class ChatSystem {
public:
    ChatSystem();
    ~ChatSystem();

    // The player's own chat look (Settings; video settings chat_scale / chat_width / chat_lines / chat_opacity)
    static inline float textSize = 1.0f, widthShare = 1.0f, opacity = 1.0f;
    static inline int openLines = 14;
    static inline float lineSpacing = 0.0f;    // extra room between lines, as a share of a line
    static inline float delaySeconds = 0.0f;   // what players say ("<name> ...") is held back this long

    // ---- Opening / input (called from the GLFW callbacks in main.cpp) ----
    void openChat(GLFWwindow* window, int triggerKey);
    // Up with the chat closed: opens it with the last thing you sent, ready to send again
    void openWithLastSent(GLFWwindow* window);
    bool hasHistory();
    void closeChat(GLFWwindow* window);
    void toggleChat(GLFWwindow* window);
    void handleCharInput(unsigned int codepoint);
    void handleKeyInput(int key, int scancode, int action, int mods, GLFWwindow* window);

    // ---- Messages ----
    void addMessage(const std::string& message);                          // system colour
    void addMessage(const std::string& message, const glm::vec3& color);
    // One message made of pieces, each with its own colour and, if wanted, something a click on it
    // does ("open_url", "run_command", "suggest_command", "copy_to_clipboard") and a text shown on hover
    struct Part { std::string text; glm::vec3 color{1.0f}; std::string action, value, hover; };
    void addParts(const std::vector<Part>& parts);
    void clearMessages() { m_lines.clear(); }                             // F3+D

    // ---- Commands ----
    // Shown in /help and the suggestion list.
    void registerCommand(const std::string& name, const std::string& usage, const std::string& description);
    // Gets every "/command" first (without the slash). Return true if it was handled.
    void setCommandHandler(std::function<bool(const std::string&)> handler) { m_commandHandler = std::move(handler); }
    // Gets every ".command" (without the dot): the player's own client mods. Return true if it
    // was handled; otherwise the text is sent as a normal message.
    void setLocalCommandHandler(std::function<bool(const std::string&)> handler) { m_localCommandHandler = std::move(handler); }
    // Called with every message added to the chat (after it's shown): client mods can read chat.
    void setMessageListener(std::function<void(const std::string&)> listener) { m_messageListener = std::move(listener); }
    // Sends text as if the player typed it: "/command" runs it, anything else is a chat message
    // (".commands" are not run: client mods use this, and must not call themselves)
    void sendText(const std::string& text);

    // ---- Multiplayer ----
    // Name shown before your own messages ("<Name> hello").
    void setPlayerName(const std::string& name) { m_playerName = name; }
    const std::string& playerName() const { return m_playerName; }
    // Called with every typed (non-command) message. Return true if it was sent online
    // (the server echoes it back to everyone), false to show it locally instead.
    void setMessageSender(std::function<bool(const std::string&)> sender) { m_messageSender = std::move(sender); }

    // ---- Completion (Tab) ----
    // The word being typed gets suggestions: command names (registered ones, and whatever the
    // completer adds - a server's), then their arguments, and in plain chat (after Tab) player
    // names. The completer is asked with the text before the cursor, the words before the one
    // being typed (without the "/"), that word, and whether it's a command; it returns what
    // fits (unfiltered is fine). Answers that come later (from a server): call
    // refreshSuggestions() when they arrive.
    struct Suggestion { std::string insert; std::string label; };
    using Completer = std::function<std::vector<Suggestion>(const std::string& head, const std::vector<std::string>& before,
                                                            const std::string& word, bool command)>;
    void setCompleter(Completer c) { m_completer = std::move(c); }
    // Chat preview: how what is being typed would look once sent ("" = nothing to show)
    void setPreviewer(std::function<std::string(const std::string&)> p) { m_previewer = std::move(p); }
    void refreshSuggestions();
    // Scrolls the log while the chat is open: + = back to older lines (the mouse wheel's up)
    void scrollLog(double lines);

    // Web addresses in chat lines are links. A click on one (chat open) asks "Open this link?"
    // first; x, y in the same pixels the chat is drawn in. True = the click was the chat's.
    bool handleMouseClick(double x, double y, GLFWwindow* window);
    bool handleRightClick(double x, double y, GLFWwindow* window);   // a right-click on a log line copies it
    bool linkPromptOpen() const { return !m_pendingLink.empty(); }
    // What opens a link the player agreed to (default: weblink::open, the system browser)
    void setLinkOpener(std::function<bool(const std::string&)> opener) { m_linkOpener = std::move(opener); }

    void renderChatOverlay(FontRenderer* fontRenderer, unsigned int fontShader, int screenWidth, int screenHeight);

    bool isOpen = false;
    bool suppressNextChar = false;   // skip the 'T' that opened the chat
    std::string currentInput;
    size_t maxHistorySize = 200;     // lines kept in the log (scroll back with the wheel / Page Up)

private:
    struct Span { size_t start = 0, length = 0; glm::vec3 color{1.0f}; std::string action, value, hover; };
    struct ChatLine {
        std::string text;
        glm::vec3 color;
        double timeAdded;
        std::vector<Span> spans;        // (a message with parts: its pieces on this line)
    };
    struct CommandInfo {
        std::string name;
        std::string usage;
        std::string description;
    };

    void acceptSuggestion();
    void pushLine(const std::string& text, const glm::vec3& color);
    void insertText(const std::string& text);
    void deleteBack();
    void deleteForward();
    void recallHistory(int direction);
    void loadHistory();
    void saveHistory() const;
    bool m_historyLoaded = false;
    void sendCurrentInput(GLFWwindow* window);
    void executeCommand(const std::string& cmd);
    void showHelp(const std::string& topic);
    void ensureRectGpu();

    std::deque<ChatLine> m_lines;
    std::deque<std::string> m_sentHistory;
    std::vector<CommandInfo> m_commands;
    std::function<bool(const std::string&)> m_commandHandler;
    std::function<bool(const std::string&)> m_localCommandHandler;
    std::function<void(const std::string&)> m_messageListener;
    std::function<bool(const std::string&)> m_messageSender;
    std::string m_playerName = "Player";

    size_t m_cursor = 0;
    int m_historyIndex = -1;
    int m_suggestSel = 0;               // index into m_sugg
    int m_suggestTop = 0;               // the first suggestion shown (the list scrolls with Up/Down)
    double m_scroll = 0.0;              // lines scrolled back from the newest

    // Selecting and copying lines of the log (drag over them, or right-click one; Ctrl+C / Ctrl+Shift+C)
    struct LineHit { float y0, y1; int index; };
    std::vector<LineHit> m_lineHits;    // the lines drawn this frame (where they are on screen)
    float m_logX0 = 0.0f, m_logX1 = 0.0f;
    int m_selA = -1, m_selB = -1;       // the selected lines: indexes in m_lines (-1 = none)
    bool m_selDragging = false;
    std::string m_copyNote;             // "Copied 3 lines"
    double m_copyNoteUntil = 0.0;
    void copyLines(int a, int b, GLFWwindow* window);
    void clearSelection() { m_selA = m_selB = -1; m_selDragging = false; }
    int lineAt(float y, bool nearest) const;
    struct LinkHit { float x0, y0, x1, y1; std::string url; std::string action, value; };
    std::vector<LinkHit> m_linkHits;    // links drawn this frame (where to click)
    LinkHit m_linkButtons[3] = {};      // Open, Copy, Cancel in the "Open this link?" box
    std::string m_pendingLink;          // asking about this one
    std::string m_linkNote;             // "Copied..."
    std::function<bool(const std::string&)> m_linkOpener;
    void openPendingLink();
    std::vector<Suggestion> m_sugg;     // for the word being typed (refreshSuggestions)
    size_t m_wordStart = 0;             // where that word starts in currentInput
    bool m_plainShown = false;          // plain chat: names show after Tab
    Completer m_completer;
    std::function<std::string(const std::string&)> m_previewer;

    bool m_gpuReady = false;
    rhi::Program m_rectProgram;        // flat coloured rectangles in clip space
    rhi::VertexBuffer m_rect;          // one rectangle (6 vertices: x, y, r, g, b, a)
};
