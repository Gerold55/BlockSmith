#include "VfsLua.h"
#include "Vfs.h"   // v44
// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// main.cpp: the window, sessions (mod loading and reloading) and the main loop.
// The shared state is in EngineCore.h; the Lua API is in EngineLua.cpp.
#define BLOCKSMITH_MAIN_TU
#include "rhi/vulkan/ShaderBlobs.h"
#include "MultiblockLua.h"
#include "AttackCharge.h"
#include "EngineCore.h"
#include "BlockRules.h"
#include "GameModes.h"   // v43
#include "CameraDirector.h"   // v43
#include "RenderProfile.h"
#include "PerfGovernor.h"
#include "BlockCallbacks.h"
#include "Fullscreen.h"
#include "Skins.h"
#include "ItemCooldowns.h"
#include "SafeSpawn.h"   // v64

static void handle_char_input(GLFWwindow* win, unsigned int codepoint);
static void handle_key_input(GLFWwindow* win, int key, int scancode, int action, int mods);
static void open_inventory(GLFWwindow* win);
static void handle_mouse_input(GLFWwindow* win, int button, int action, int mods);

static std::vector<glm::ivec4> g_SeeModelCells;   // see-through model blocks found this frame (drawn in the see-through pass)
// A game can hide a player from all but some: the shared value "unseen:<player>" = ",name,name," (the ones who still see
// them). The player's held item and armour are drawn all the same.
static bool hiddenFromMe(const std::string& who) {
    std::string v;
    if (g_Client.state() == GameClient::State::Joined) v = g_Client.getShared("unseen:" + who);
    else if (const auto it = g_SharedValues.find("unseen:" + who); it != g_SharedValues.end()) v = it->second;
    return !v.empty() && v.find("," + playerName() + ",") == std::string::npos;
}

// Clicks made in the game, counted as they happen: the loop looks at the buttons once a frame, so a
// quick click (or two) between two looks would otherwise be lost. [0] left, [1] right.
static int g_PendingClicks[2] = { 0, 0 };
// What is still to be eased out of the camera after the server moved us (joined games)
static glm::vec3 g_CameraEase(0.0f);

int main(int argc, char** argv) {
    product::enterExeFolder(argc > 0 ? argv[0] : nullptr);     // (a single-game build: Product.h)
    bsvfs::init(argc > 0 ? argv[0] : nullptr);   // a game pack fused into / beside the exe (Vfs.h)
    bsvfs::reroot();   // v44: paths in a pack are relative to the project folder we are in now
    if (product::kBuild && (!bsvfs::active() || bsvfs::packedGameId() != product::kGame)) {
        std::cerr << product::kTitle << ": the game is missing from this program (build it with tools/make_game.ps1)" << std::endl;
        return 1;
    }
    // Remember where the game's .exe is: BlockSmithServer is built next to it (My Servers screen)
    if (argc > 0 && argv[0]) {
        std::error_code exeEc;
        const fs::path exe = fs::absolute(fs::path(argv[0]), exeEc);
        if (!exeEc) g_ExeDir = exe.parent_path();
    }
    // Diagnostics (Diagnostics.h): crash reports, logs/latest.log next to settings.txt, a trace
    // under every warning, and (once the graphics card is known) the system report
    diag::init("client");
    diag::startLogFile(settingsFile().parent_path());
    diag::enableWarningTraces();
    std::cout << "BlockSmith " << BLOCKSMITH_VERSION << " (commit " << BLOCKSMITH_COMMIT << ", protocol "
              << net::kVersionName << ")" << std::endl;
    try {
        if (!glfwInit()) return -1;

        rhi::vkblobs::registerAll();   // the SPIR-V of every shader (tools/vulkan_shaders.py), used only if Vulkan is the chosen renderer
        rhi::chooseApi(argc, argv, settingsFile().string());

        // Window title: the game being played, on the BlockSmith engine
        std::string windowTitle = "BlockSmith";
        for (const auto& g : getAvailableGames()) {
            if (g.folderName == g_ActiveGameFolder) windowTitle = product::kBuild ? std::string(product::kTitle) : g.title + " - BlockSmith";
        }
        GLFWwindow* window = rhi::createWindow(1280, 720, windowTitle.c_str());
        if (!window) { glfwTerminate(); return -1; }
        // The window's icon is always BlockSmith's. On Windows it comes from the .exe (the
        // GLFW_ICON resource in BlockSmith.rc); elsewhere from icons/blocksmith.png.
#ifndef _WIN32
        {
            const std::vector<std::string> iconFiles = { (g_ExeDir / "icons/blocksmith.png").string(),
                                                         "icons/blocksmith.png", "../../icons/blocksmith.png" };
            for (const auto& f : iconFiles) {
                int iw = 0, ih = 0, ic = 0;
                stbi_set_flip_vertically_on_load(false);
                unsigned char* pixels = stbi_load(f.c_str(), &iw, &ih, &ic, 4);
                if (!pixels) continue;
                GLFWimage icon{ iw, ih, pixels };
                glfwSetWindowIcon(window, 1, &icon);
                stbi_image_free(pixels);
                break;
            }
        }
#endif
        if (!rhi::initGraphicsOnWindow(window)) {   // (vsync on: one frame per screen refresh)
            std::cerr << "[Error] Failed to initialize the graphics API\n";
            return -1;
        }
        installGLErrorReporting();

        // The window and its OpenGL context last the whole run - through every mod reload below
        struct WindowShutdown {
            GLFWwindow* window;
            ~WindowShutdown() {
                rhi::shutdownGraphics();   // (Vulkan frees its device here; OpenGL needs nothing: the context dies with the window)
                glfwDestroyWindow(window);
                glfwTerminate();
            }
        } windowShutdown{ window };

        // ===================================================================================
        // SESSIONS. Everything mods make - the Lua state, blocks, textures, entities, sounds,
        // the menus' objects - belongs to one session. Playing a world that runs other mods
        // (or another game) ends the session behind the loading screen, forgets all of it and
        // starts a new one with that world's mods, which then opens the world:, but
        // in the same window without a restart. (The body below keeps its old indentation.)
        // ===================================================================================
        for (;;) {
        {
        if (g_SessionGeneration > 0) {
            // The window's title names the game now loaded
            std::string title = "BlockSmith";
            for (const auto& g : getAvailableGames()) {
                if (g.folderName == g_ActiveGameFolder) title = g.title + " - BlockSmith";
            }
            glfwSetWindowTitle(window, title.c_str());
            windowTitle = title;
        }
        // Frees this session's OpenGL objects LAST. Everything that owns OpenGL objects (the
        // hotbar, fonts, sky, and locals declared below such as the world renderer and
        // particles) deletes them in its destructor, which needs the context to still exist.
        // Locals are destroyed in reverse order, so this one - made before all of them - goes
        // after them. (The window itself goes after every session: WindowShutdown.)
        struct GlShutdown {
            GLFWwindow* window;
            ~GlShutdown() {
                g_ModelInstances.clear();
    g_CustomModelBlocks.clear();   // placed models free their meshes (OpenGL buffers) here
                g_EntityVisuals.clear();
                delete g_Hotbar;         g_Hotbar = nullptr;
                g_UiFont = nullptr; g_LuaFonts.clear();   // (fonts the Lua side loaded: their atlases go before the renderer)
                delete g_FontRenderer;   g_FontRenderer = nullptr;
                delete g_ChatSystem;     g_ChatSystem = nullptr;
                delete g_LightingSystem; g_LightingSystem = nullptr;
                delete g_Skybox;         g_Skybox = nullptr;
                delete g_Clouds;         g_Clouds = nullptr;
                delete g_MainMenu;       g_MainMenu = nullptr;
                glfwSetWindowUserPointer(window, nullptr);   // the session's EngineContext is gone
            }
        } glShutdown{ window };

        // Which graphics card we actually got (see NvOptimusEnablement at the top of this file)
        {
            const std::string vendor = rhi::driverVendor(), renderer = rhi::driverRenderer(), version = rhi::driverVersion();
            g_GpuName = renderer.empty() ? "unknown" : renderer;
            std::cout << "[Graphics] GPU: " << g_GpuName << " (" << (vendor.empty() ? "?" : vendor) << ", " << rhi::apiName() << " "
                      << (version.empty() ? "?" : version) << ")" << std::endl;
            static bool reported = false;   // (once, not again for every session)
            if (!reported) {
                reported = true;
                diag::addReportLine(std::string("Protocol: ") + net::kVersionName);
                diag::addReportLine("Graphics: " + g_GpuName + " (" + (vendor.empty() ? std::string("?") : vendor) + ", " + rhi::apiName() + " " +
                                    (version.empty() ? std::string("?") : version) + ")");
                diag::addReportLine("Settings: " + fs::absolute(settingsFile()).string());
                diag::printSystemReport();
            }
        }

        glfwSetFramebufferSizeCallback(window, framebuffer_size_callback);
        glfwSetScrollCallback(window, scroll_callback);
        // Dropping a PNG on the window adds it to skins/ and wears it (Skins.h); the player mod's on_skin_imported(name, err) says so in chat
        glfwSetDropCallback(window, [](GLFWwindow*, int count, const char** paths) {
            for (int i = 0; i < count; ++i) {
                const std::string p = paths[i];
                std::string ext = std::filesystem::path(p).extension().string();
                std::transform(ext.begin(), ext.end(), ext.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
                if (ext == ".bsmod" || ext == ".zip") { g_PendingModPackage = p; continue; }     // a package: the Mods screen asks what to do (ModPackage.h)
                if (ext != ".png") continue;
                std::string err;
                const std::string name = skins::import(p, err);
                if (!name.empty()) skins::select(name);
                g_PendingSkinNotice = { name, err };
                g_HasSkinNotice = true;
            }
        });
        glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_NORMAL);

        g_Hotbar = new Hotbar();
        g_FontRenderer = new FontRenderer(baseResolution);
        g_GameFontApplied.clear();
        g_ChatSystem = new ChatSystem();
        g_LightingSystem = new LightingSystem();
        g_Skybox = new Skybox();
        g_Skybox->init();
        g_Clouds = new Clouds();
        g_Clouds->init();
        if (g_SessionGeneration == 0 && !g_Weather.init()) std::cerr << "[Weather] Couldn't set up weather effects" << std::endl;
        g_Audio.init();   // no sound card: the game runs silently
        if (currentVideoSetting("directional_audio")) g_Audio.setDirectional(true);
        for (const char* group : { "master", "music", "effects", "ambient" }) {
            const std::string id = std::string("volume_") + group;
            g_Audio.setVolume(group, currentVideoSetting(id) / 100.0f);
        }
        g_MainMenu = new MainMenu();

        // The game's font, else one that comes with the operating system. With neither, there is
        // no text at all (menus would be blank buttons), so say why - in the console and in the
        // window's title bar, where the player sees it - and carry on with text switched off. The
        // renderer stays (some screens draw through it unconditionally): without an atlas
        // (ready() is false) it draws nothing and measures every text as 0 wide.
        if (!g_FontRenderer->init("fonts/PixeloidSans.ttf")) {
            std::cerr << "[Font] fonts/PixeloidSans.ttf couldn't be used - trying the system's fonts" << std::endl;
            if (!g_FontRenderer->init(FontRenderer::systemFonts())) {
                std::cerr << "[Font Error] No font could be loaded: the game will show no text. Check that the "
                             "'fonts' folder is next to the game (with PixeloidSans.ttf in it)." << std::endl;
                glfwSetWindowTitle(window, (windowTitle + " - no font found: is the 'fonts' folder missing?").c_str());
            }
        }
        applyGameFont(g_ActiveGameFolder);   // the game's own font (game.conf: font = ...), if it has one

        EngineContext ctx;
        glfwSetWindowUserPointer(window, &ctx);

        glfwSetCharCallback(window, handle_char_input);
        glfwSetKeyCallback(window, handle_key_input);

        rhi::setDepthTest(true);
        rhi::setBlend(rhi::Blend::Alpha);

        initTextureArray();

        sol::state lua;
        lua.open_libraries(sol::lib::base, sol::lib::package, sol::lib::math, sol::lib::string, sol::lib::table,
                           sol::lib::coroutine, sol::lib::utf8);
        diag::installLuaTraceback(lua.lua_state());   // every Lua error the game catches: with its Lua stack
        // The player's client mods: their own Lua state, made after (so gone before) the game's
        ClientMods clientMods;
        struct ClientModsPointer {
            explicit ClientModsPointer(ClientMods* m) { g_ClientMods = m; }
            ~ClientModsPointer() { g_ClientMods = nullptr; }
        } clientModsPointer(&clientMods);

        GLuint uiProgram = rhi::createProgramHandle("uiProgram", uiVertexShaderSource, uiFragmentShaderSource);

        GLuint texturedUIProgram = rhi::createProgramHandle("texturedUIProgram", texturedUIVertexShaderSource, texturedUIFragmentShaderSource);
        rhi::useProgram(texturedUIProgram);   // no tint unless ui.draw_image asks (uniforms start at 0)
        rhi::ProgramView(texturedUIProgram).setVec4("u_Tint", 1.0f, 1.0f, 1.0f, 1.0f);
        rhi::useProgram(0);

        GLuint fontProgram = rhi::createProgramHandle("fontProgram", fontVertexShaderSource, fontFragmentShaderSource);

        GLuint modelShaderProgram = rhi::createProgramHandle("modelShaderProgram", modelVertexShaderSource, modelFragmentShaderSource);
        rhi::useProgram(modelShaderProgram);
        rhi::ProgramView(modelShaderProgram).setFloat("u_WeatherLight", 1.0f);   // full light until weather says otherwise
        rhi::ProgramView(modelShaderProgram).setVec3("u_LocalLight", 1.0f, 1.0f, 1.0f);
        rhi::ProgramView(modelShaderProgram).setVec4("u_Tint", 0.0f, 0.0f, 0.0f, 0.0f);
        rhi::ProgramView(modelShaderProgram).setVec4("u_OneSided", 0.0f, 0.0f, 0.0f, 0.0f);

        g_ModelShader = modelShaderProgram;
        installModelItemDrawing();

        // (on a mod reload, e.g. joining a server, this still points at the last session's world, which is
        // gone: registering the Lua API must not touch it)
        g_WorldInstance = nullptr;

        // The Lua API (ui.*, sky.*, sound.*, engine.* ...): EngineLua.cpp
        EngineLuaCtx luaCtx{ lua, window, texturedUIProgram, fontProgram, sol::table() };
        registerEngineLua(luaCtx);
        sol::table& engineTable = luaCtx.engineTable;

        World world;
        g_WorldInstance = &world;
        world.setLighting(true);   // block light (Light.h); the dedicated server doesn't need it
        WorldRenderer worldRenderer;          // meshes and draws `world` (client only)
        g_WorldRenderer = &worldRenderer;

        // Worlds are tied to the game whose mods are loaded now (see openActiveWorld)
        g_LoadedGameFolder = g_ActiveGameFolder;
        g_FirstPerson.offset = g_FirstPerson.offsetTurn = g_FirstPersonOff.offset = g_FirstPersonOff.offsetTurn = glm::vec3(0.0f);
        blockrules::reset();   // each game starts from the engine's own block rules, not what the last one left

        // Player settings (key bindings, FOV, ...) from settings.txt
        loadSettings();
        // Once a run: what this graphics card can take (Settings greys out the rest)
        {
            static bool s_gpuChecked = false;
            if (!s_gpuChecked) {
                s_gpuChecked = true;
                const auto it = g_Settings.find("gpu_check");
                // (BS_GPU_CHECK=off does the same without touching settings.txt: used by the render tests,
                // which run on a software renderer where bloom and traced lighting are normally refused)
                const char* envCheck = std::getenv("BS_GPU_CHECK");
                const bool envOff = envCheck && std::string(envCheck) == "off";
                g_GpuCaps = detectGpuCaps(envOff || (it != g_Settings.end() && (it->second == "off" || it->second == "false" || it->second == "0")));
            }
            g_LightQuality = currentVideoSetting("light_quality");
            g_BloomOn = currentVideoSetting("bloom") != 0;
            g_BloomAmount = currentVideoSetting("bloom_amount") / 100.0f;
            g_SunShineAmount = currentVideoSetting("sun_shine") / 100.0f;
            g_FilmicOn = currentVideoSetting("filmic") != 0;
            g_MirrorsOn = currentVideoSetting("mirrors") != 0;
        }

        // update_check = false in settings.txt turns the new-version check off; update_url points
        // it at another version file (it must be allowed like any remote content)
        if (!g_Updates) {
            const auto on = g_Settings.find("update_check");
            bool enabled = on == g_Settings.end() || (on->second != "false" && on->second != "0");
            const auto url = g_Settings.find("update_url");
            if (product::kBuild) enabled = false;     // (its players don't update BlockSmith; its maker does)
            g_Updates = std::make_unique<update::Checker>(
                settingsFile().parent_path() / "cache" / "update",
                (url != g_Settings.end() && !url->second.empty()) ? url->second : std::string(update::kDefaultUrl),
                remotePolicyFromSettings(), enabled);
        }

        // Every player always has a name (used in chat and multiplayer)
        g_ChatSystem->setPlayerName(ensurePlayerName());
        g_ChatSystem->registerCommand("name", "[new name]", "Show or change your player name.");
        g_ChatSystem->registerCommand("netstats", "", "Show FPS, ping and multiplayer update rates.");
        {   // this player's key for signing chat (made once, kept in settings.txt)
            std::string pub = g_Settings["chat_key_public"], secret = g_Settings["chat_key_secret"];
            std::string check;
            if (secret.empty() || !net::signingPublicKeyFromSecret(secret, check) || check != pub) {
                if (net::generateSigningKeyPair(pub, secret)) {
                    g_Settings["chat_key_public"] = pub;
                    g_Settings["chat_key_secret"] = secret;
                    saveSettings();
                } else { pub.clear(); secret.clear(); }
            }
            g_Client.chatPublicKeyHex = pub;
            g_Client.chatSecretKeyHex = secret;
        }
        // Typed chat goes to everyone when playing online (returns false offline = show locally)
        g_ChatSystem->setMessageSender([](const std::string& text) -> bool {
            if (g_Server.running()) { g_Server.sendChat(text); return true; }
            if (g_Client.state() == GameClient::State::Joined) { g_Client.sendChat(text); return true; }
            return false;
        });

        // The chosen texture pack must be known before mods load their textures
        g_TexturePackStack = readActiveTexturePacks();
        g_ActiveTexturePack = g_TexturePackStack.empty() ? std::string() : g_TexturePackStack.front();
        g_OnTexturePacksChanged = [] { g_Audio.setPackFolders(packFolders()); };
        g_OnTexturePacksChanged();
        if (!g_ActiveTexturePack.empty()) {
            std::cout << "[Texture] Using texture pack '" << g_ActiveTexturePack << "'" << std::endl;
        }

        // Launching the app loads only the base mod (the menus): the game and its mods load when a world is
        // opened (beginLoadingWorld reloads). So the start-up doesn't grow with the games installed.
        g_MenuOnlySession = g_SessionGeneration == 0 && !g_ServerMods.active && g_SessionWorld.empty() &&
                            g_Settings["load_game_at_start"] != "true";
        if (g_MenuOnlySession) std::cout << "[Mods] Start-up: loading the menus only; the game loads when a world is opened" << std::endl;
        std::vector<std::string> modSearchPaths = { "mods", "../mods", "../../mods", "games/" + g_ActiveGameFolder + "/mods" };
        if (g_MenuOnlySession) modSearchPaths = { "mods", "../mods", "../../mods" };
        if (g_ServerMods.active && g_ServerMods.thin) modSearchPaths = { "mods", "../mods", "../../mods" };   // (none of the server's scripts: our own screens only)
        else if (g_ServerMods.active) modSearchPaths = { g_ServerMods.globalRoot.string(), g_ServerMods.gameRoot.string() };   // (the server's mods)
        buildTextureIndex();   // pictures anywhere in the game / mods can be used by name
        std::vector<fs::path> modFiles;
        std::set<std::string> initFolders;
        // The mods/ folder mods this session runs: the game's defaults, or the world's own choice
        const std::set<std::string> sessionGlobalMods = resolveGlobalMods(g_ActiveGameFolder, g_SessionWorld);
        g_LoadedGlobalMods = sessionGlobalMods;
        if (g_MenuOnlySession) g_LoadedGlobalMods = { "base" };

        std::set<std::string> seenModRoots;   // the same folder reached by two paths is only loaded once
        for (const auto& searchPath : modSearchPaths) {
            std::string resolvedPath = searchPath;
            if (!fs::exists(resolvedPath) && fs::exists("../../" + searchPath)) resolvedPath = "../../" + searchPath;
            if (!fs::exists(resolvedPath)) continue;

            const std::string rootKey = modPathKey(resolvedPath);
            if (!seenModRoots.insert(rootKey).second) {
                std::cout << "[Mod] Search path '" << searchPath << "' leads to " << rootKey
                          << ", which is already loaded - skipping it" << std::endl;
                continue;
            }
            std::cout << "[Mod] Mod folder: " << rootKey << " (search path '" << searchPath << "')" << std::endl;

            // Mods in the mods/ folder can be switched off on the Mods screen; game mods always load.
            const bool isGlobalFolder = (g_ServerMods.active && !g_ServerMods.thin) ? (searchPath == g_ServerMods.globalRoot.string()) : (searchPath.rfind("games/", 0) != 0);
            std::set<std::string> reportedDisabled;
            const size_t rootStart = modFiles.size();

            for (const auto& entry : fs::recursive_directory_iterator(resolvedPath)) {
                if (!entry.is_regular_file() || entry.path().extension() != ".lua") continue;

                if (isGlobalFolder) {
                    std::error_code relEc;
                    const fs::path rel = fs::relative(entry.path(), resolvedPath, relEc);
                    const std::string modId = (relEc || rel.empty()) ? "" : rel.begin()->string();
                    if (modId == "clientmods") continue;   // mods/clientmods/: the player's client mods, not game mods
                    if (!modId.empty()) {
                        // On for this game and the world being opened (world mods)
                        const bool on = modId == "base" || sessionGlobalMods.count(modId) > 0;   // (base always runs: it holds the screens and libraries)
                        g_ModEnabledAtStartup[modId] = on;
                        if (g_MenuOnlySession && modId != "base") continue;   // (loaded when a world is opened)
                        if (!on) {
                            if (reportedDisabled.insert(modId).second) {
                                std::cout << "[Mod] Not loading " << modId << " (off for "
                                          << (g_SessionWorld.empty() ? "this game" : "world '" + g_SessionWorld + "'") << ")" << std::endl;
                            }
                            continue;
                        }
                    }
                }

                if (entry.path().filename() == "init.lua") {
                    initFolders.insert(entry.path().parent_path().string());
                }
                modFiles.push_back(entry.path());
            }
            modorder::sortRoot(modFiles, rootStart);   // alphabetical, whatever the file system's order
        }
        modorder::applyReplaces(modFiles);             // mod.conf replaces = ...: stands in for other mods
        modorder::applyDepends(modFiles);              // mod.conf depends = ... loads after those mods
        modorder::dropUnmet(modFiles);                 // strict_depends = true: not loaded when something it needs is missing

        auto isInsideInitFolder = [&initFolders](const fs::path& file) {
            for (fs::path p = file.parent_path(); ; p = p.parent_path()) {
                if (initFolders.count(p.string())) return true;
                if (p.empty() || p == p.parent_path()) return false;
            }
        };

        // Loading mods takes seconds with many of them. Between two files: pump the window's events
        // (so the OS doesn't call the window "not responding") and redraw the loading screen.
        // Throttled to ~20 per second; skipped for the quick menu-only start-up.
        size_t modsRun = 0;
        auto loadingTick = [&](const std::string& what) {
            if (g_MenuOnlySession) return;
            static double lastTick = -1.0;
            const double now = glfwGetTime();
            if (lastTick >= 0.0 && now - lastTick < 0.05) return;
            lastTick = now;
            glfwPollEvents();
            int fw = 0, fh = 0;
            glfwGetFramebufferSize(window, &fw, &fh);
            if (fw <= 0 || fh <= 0) return;   // minimised: nothing to draw, events are pumped
            g_LoadingStatus = what;
            rhi::setViewportRect(0, 0, fw, fh);
            rhi::clear(true, true, 0.12f, 0.12f, 0.12f, 1.0f);
            rhi::setDepthTest(false);
            const float p = modFiles.empty() ? 0.0f : 0.9f * float(modsRun) / float(modFiles.size());
            drawLoadingScreen(uiProgram, fontProgram, p, fw, fh);
            rhi::presentFrame(window);
        };

        auto runModFile = [&](const fs::path& file) {
            ++modsRun;
            loadingTick("Loading mods: " + fs::path(file).parent_path().filename().string());
            g_CurrentModPath = file.parent_path().string();
            if (std::find(g_ModFolders.begin(), g_ModFolders.end(), g_CurrentModPath) == g_ModFolders.end()) {
                g_ModFolders.push_back(g_CurrentModPath);
            }
            lua["g_CurrentModPath"] = g_CurrentModPath;
            std::cout << "[Mod] Running " << modPathKey(file) << std::endl;
            try {
                const std::string limitName = "mod file " + file.parent_path().filename().string() + "/" + file.filename().string();
                luasandbox::TimeLimit limit(60.0, limitName.c_str());   // (a loop that never ends is stopped, and the game goes on)
                bsvfs::scriptFile(lua, file.string());
                g_ModFileStatus[modPathKey(file)] = "";              // ran OK (shown on the Mods screen)
            } catch (const std::exception& e) {
                std::cerr << "[Mod] Failed to load " << file.string() << ": " << e.what() << std::endl;
                g_ModFileStatus[modPathKey(file)] = e.what();
                addLoadProblem("mod " + file.parent_path().filename().string() + "/" + file.filename().string(), e.what());
            }
        };
        // Lua can ask for the loading screen to be redrawn from inside a long job, and report what went wrong
        g_LoadingTickFn = loadingTick;
        struct TickGuard { ~TickGuard() { g_LoadingTickFn = nullptr; } } tickGuard;   // (the lambda lives only as long as this scope)

        installModSandbox(lua);   // before any mod runs: require / dofile only inside mods and lualib
        basic_mapgen::installLuaApi(lua);
        // Online content for mods (remote.*): data only, from GitHub and approved sites
        std::unique_ptr<RemoteLua> remoteContent;
        {
            std::vector<fs::path> modRoots;
            for (const std::string& p : {std::string("mods"), std::string("../mods"), std::string("../../mods"),
                                         "games/" + g_ActiveGameFolder + "/mods", "../../games/" + g_ActiveGameFolder + "/mods"}) {
                std::error_code ec;
                if (fs::is_directory(p, ec)) modRoots.push_back(p);
            }
            modRoots.push_back(globalModsFolder());
            remoteContent = std::make_unique<RemoteLua>(lua, settingsFile().parent_path() / "cache" / "remote",
                                                        remotePolicyFromSettings(), modRoots);
        }
        luasandbox::installTimeLimitHook(lua);          // a mod file that never ends is stopped (below) instead of freezing the game
        {
            sol::table eng = lua["engine"];
            eng["report_load_problem"] = [](const std::string& source, const std::string& text) { addLoadProblem(source, text); };
            eng["get_load_problems"] = [&lua]() {
                sol::table t = lua.create_table();
                for (const std::string& p : g_LoadProblems) t.add(p);
                return t;
            };
            eng["loading_tick"] = [](sol::optional<std::string> what) { if (g_LoadingTickFn) g_LoadingTickFn(what ? *what : std::string()); };
        }
        {   // menu.run_game_script(folder, name) -> true when games/<folder>/menu/<name>.lua exists and ran; false, "why" if it failed;
            // nil when the game has no such file. This is how a game's own title / settings screens go on top of the base mod's.
            sol::table menuT = lua["menu"];
            if (menuT.valid()) menuT["run_game_script"] = [&lua](const std::string& folder, const std::string& name, sol::this_state ts) -> sol::variadic_results {
                sol::state_view lv(ts);
                sol::variadic_results out;
                auto plain = [](const std::string& s) { return !s.empty() && s.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") == std::string::npos; };
                if (!plain(folder) || !plain(name) || !gameInstalled(folder)) return out;
                fs::path file;
                for (const char* root : { "games", "../../games" }) {
                    std::error_code ec;
                    const fs::path p = fs::path(root) / folder / "menu" / (name + ".lua");
                    if (fs::is_regular_file(p, ec)) { file = p; break; }
                }
                if (file.empty()) return out;
                const std::string savedPath = g_CurrentModPath;
                g_CurrentModPath = file.parent_path().string();
                lua["g_CurrentModPath"] = g_CurrentModPath;
                bool ok = true; std::string why;
                try {
                    luasandbox::TimeLimit limit(10.0, ("menu script " + folder + "/" + name).c_str());
                    bsvfs::scriptFile(lua, file.string());
                } catch (const std::exception& e) {
                    ok = false; why = e.what();
                    std::cerr << "[Menu] " << file.string() << ": " << why << std::endl;
                    addLoadProblem("menu script " + folder + "/" + name, why);
                }
                g_CurrentModPath = savedPath;
                lua["g_CurrentModPath"] = g_CurrentModPath;
                out.push_back(sol::make_object(lv, ok));
                if (!ok) out.push_back(sol::make_object(lv, why));
                return out;
            };
        }
        modinfo::install(lua, modFiles);               // engine._mod_info(): names, versions, layers (lualib/registry.lua)
        for (const auto& file : modFiles) {
            if (file.filename() == "init.lua") runModFile(file);
        }
        for (const auto& file : modFiles) {
            if (file.filename() == "init.lua" || isInsideInitFolder(file)) continue;
            runModFile(file);
        }
        g_LoadingStatus.clear();
        {
            luasandbox::TimeLimit limit(120.0, "the checks after the mods loaded");
            modinfo::notifyModsLoaded(lua);            // every mod has run: overrides can be applied
        }
        applyServerDefs(lua);   // (a game that took the server's definitions: its blocks, with no scripts run)
        basic_mapgen::installSimpleMapgen(lua, true);

        // The player's own client mods (clientmods/), after the game's mods so they can use
        // its ui.* and sound.*. settings.txt: client_mods = false switches them all off.
        // Where client mods are: a clientmods/ folder next to mods/ or inside it, or next to the
        // game (the first one that exists; made next to mods/ if there's none)
        const fs::path clientModsFolder = g_ServerMods.active ? g_ServerMods.clientModsRoot : [] {
            const fs::path modsDir = globalModsFolder();
            const fs::path beside = (modsDir.has_parent_path() ? modsDir.parent_path() : fs::path(".")) / "clientmods";
            const std::vector<fs::path> places = { beside, modsDir / "clientmods", "clientmods", "../clientmods",
                                                   "../../clientmods", g_ExeDir / "clientmods" };
            std::error_code ec;
            for (const auto& p : places) if (!p.empty() && fs::is_directory(p, ec)) return p;
            return beside;
        }();
        {
            std::error_code ec;
            std::cout << "[Client mods] Folder: " << fs::absolute(clientModsFolder, ec).string() << std::endl;
        }
        clientMods.setFolder(clientModsFolder.string());
        // Sounds are looked for in every mod's folder (and its sounds/), then the game's. Installed
        // as the client mods' folders become known (before their init.lua runs) and again after
        // loading; Audio's sandboxed lookups check every file against these same roots each time.
        auto installSoundFolders = [&clientMods] {
            std::vector<std::string> soundFolders = g_ModFolders;
            for (const auto& f : clientMods.modFolders()) soundFolders.push_back(f);   // client mods' sounds, last
            soundFolders.push_back("games/" + g_ActiveGameFolder);
            soundFolders.push_back("../../games/" + g_ActiveGameFolder);
            g_Audio.setSearchFolders(soundFolders);
        };
        clientMods.onModFoldersReady = installSoundFolders;
        if (settingInt("client_mods", 1) != 0 && g_Settings["client_mods"] != "false") {
            const fs::path folder = clientModsFolder;
            clientMods.showChat = [](const std::string& text, float r, float g, float b) {
                if (g_ChatSystem) g_ChatSystem->addMessage(text, glm::vec3(r, g, b));
            };
            // client.send_to_server: the same road as engine.send_to_server (the server's mods get
            // it in on_mod_message, from this player; singleplayer: this game's own mods)
            clientMods.sendToServer = [](const std::string& channel, const std::string& text) {
                if (!net::validModChannel(channel) || text.size() > net::kMaxModMessageFromPlayer) return false;
                if (g_Client.active()) return g_Client.sendModMessage(channel, text);
                if (g_ModToOwnServer.size() >= 4096) return false;
                g_ModToOwnServer.push_back({ channel, text });
                return true;
            };
            // Screens client mods open (client.open_screen): the game pauses and the mouse is free, like the pause menu
            clientMods.setPaused = [window](bool pause) {
                if (g_CurrentGameState != GameState::PLAYING) return;
                g_Paused = pause;
                if (!pause) g_SettingsInGame = false;
                glfwSetInputMode(window, GLFW_CURSOR, pause ? GLFW_CURSOR_NORMAL : GLFW_CURSOR_DISABLED);
            };
            lua["__client_screen_render"] = [](float W, float H) { if (g_ClientMods) g_ClientMods->screenRender(W, H); };
            lua["__client_screen_click"] = [](float x, float y, float W, float H) { if (g_ClientMods) g_ClientMods->screenClick(x, y, W, H); };
            clientMods.init(lua, folder.string());
            addClientModWorldApi(clientMods);
            clientMods.load();
            // Reload them without a restart (the Mods screen asks for it when a mod is switched on or off)
            g_ReloadClientMods = [&lua, &clientMods, folder]() {
                clientMods.init(lua, folder.string());
                addClientModWorldApi(clientMods);
                clientMods.load();
            };
            // The client mods a server provides (ClientModSync.h)
            g_ClientModSync.cacheRoot = (folder / "_server").string();
            g_ClientModSync.send = [](const std::string& channel, const std::string& text) { return g_Client.sendModMessage(channel, text); };
            g_ClientModSync.notify = [](const std::string& text) { if (g_ChatSystem) g_ChatSystem->addMessage(text, glm::vec3(1.0f, 0.85f, 0.5f)); };
            g_ClientModSync.ready = [](const std::string& dir) {
                if (!g_ClientMods) return;
                g_ClientMods->setServerMods(dir);
                g_ClientMods->requestReload();
            };
            g_ClientModSync.offer = [](const std::vector<std::string>& mods, uint64_t total, uint64_t need) {
                std::string names;
                for (const auto& n : mods) names += (names.empty() ? "" : ", ") + n;
                const auto autoSw = g_Settings.find("ui_auto_server_mods");   // (Settings > Network; on unless switched off)
                const std::string policy = g_Settings.count("server_client_mods") ? g_Settings["server_client_mods"]
                                         : (autoSw == g_Settings.end() || autoSw->second != "0") ? "always" : "ask";
                const auto saved = g_Settings.find("servermods." + g_ServerModsKey);
                if (policy == "never" || (saved != g_Settings.end() && saved->second == "0")) { g_ClientModSync.decline(); return; }
                if (policy == "always" || (saved != g_Settings.end() && saved->second == "1")) { g_ClientModSync.accept(); return; }
                if (g_ChatSystem) g_ChatSystem->addMessage("[Server mods] This server provides client mods: " + names + " (" + std::to_string((total + 1023) / 1024) +
                    " KB, " + std::to_string((need + 1023) / 1024) + " KB to download). Type .servermods yes to use them on this server, or .servermods no.", glm::vec3(1.0f, 0.85f, 0.5f));
            };
            // The HUD is drawn through the game's state, like render_hud
            lua["__client_hud"] = [](float W, float H) { if (g_ClientMods) g_ClientMods->hud(W, H); };
            g_ChatSystem->setLocalCommandHandler([](const std::string& text) {
                if (text == "servermods" || text.rfind("servermods ", 0) == 0) { handleServerModsCommand(text); return true; }
                return g_ClientMods && g_ClientMods->command(text);
            });
            g_ChatSystem->setMessageListener([](const std::string& text) {
                if (g_ClientMods) g_ClientMods->chatMessage(text);
            });
        }

        initializeModWatchBaseline();   // the watcher compares with the versions loaded for this session

        // Saved video settings win over values set by mods during loading
        applyStoredVideoSettings();

        g_FogAtLoad = g_Fog;                  // what leaving a world goes back to (EngineLua.cpp: resetSkyForNextWorld)
        g_LightAtLoad = g_LightSettings;
        if (g_Clouds) { g_CloudLooksAtLoad = g_Clouds->looks(); g_CloudsAtLoad = g_Clouds->settings(); g_CloudShapeAtLoad = g_Clouds->shape(); }

        g_Lua = &lua;
        // Every line of chat goes to the client mods (when they are on) and to on_chat_message, which
        // the narrator (narrator.lua) reads aloud. One listener for both.
        if (g_ChatSystem) g_ChatSystem->setMessageListener([](const std::string& text) {
            if (g_ClientMods) g_ClientMods->chatMessage(text);
            callLuaUI(g_Lua, "on_chat_message", text);
        });
        installSoundFolders();   // (also with client mods off)
        // Other players building (and, when hosting, players editing our world): their
        // break/place sounds where it happened. Fluids flowing make no sound.
        {
            auto editSound = [](const glm::ivec3& pos, BlockId oldId, BlockId newId) {

                FluidRegistry::get().ensureFresh();
                if (FluidRegistry::get().forBlock(oldId) || FluidRegistry::get().forBlock(newId)) return;
                // someone else broke it: its bits fly too
                if (newId == 0 && oldId != 0 && g_Particles) {
                    g_Particles->spawnBreakParticles(glm::vec3(pos), oldId, static_cast<float>(blockParticleLayer(oldId)));
                }
                const glm::vec3 at = glm::vec3(pos) + glm::vec3(0.5f);
                if (newId == 0) playBlockSound(oldId, "dug", at);
                else playBlockSound(newId, "place", at);
            };
            g_Client.onBlockChanged = editSound;
            // Hosting: other players' edits also reach on_block_broken / on_block_placed here,
            // since the host decides the world (leaf decay and the like)
            g_Server.onPlayerEdit = [editSound](const std::string& name, const glm::ivec3& pos, BlockId oldId, BlockId newId) {

                editSound(pos, oldId, newId);
                if (FluidRegistry::get().forBlock(oldId) || FluidRegistry::get().forBlock(newId)) return;
                g_ServerApi.edited(name, pos, oldId, newId);   // on_block_broken / on_block_placed (with the player)
            };
        }
        // the usual crack picture, if the game has one and no mod chose another
        if (g_CrackTexture == 0) {
            const std::vector<std::string> places = { "textures/crack_anylength.png", "../../textures/crack_anylength.png",
                "games/" + g_ActiveGameFolder + "/textures/crack_anylength.png",
                "../../games/" + g_ActiveGameFolder + "/textures/crack_anylength.png" };
            for (const auto& f : places) {
                std::error_code fec;
                if (fs::exists(f, fec)) {
                    sol::protected_function setCrack = lua["engine"]["set_dig_crack_texture"];
                    if (setCrack.valid()) setCrack("crack_anylength.png");
                    std::cout << "[Dig] Using crack_anylength.png (" << g_CrackStages << " stages)" << std::endl;
                    break;
                }
            }
        }

        // lua_api.txt: everything modders can use in this build (see writeApiReference)
        reportMissingTextures();
        writeApiReference(lua);
        engineTable["write_api_reference"] = [&lua]() { return writeApiReference(lua); };

        lua.new_usertype<ChunkData>("Chunk",
            "set_block", &ChunkData::setBlock, "setBlock", &ChunkData::setBlock,
            "get_block", &ChunkData::getLocalBlock, "getBlock", &ChunkData::getLocalBlock,
            "set_block_with_meta", &ChunkData::setBlockWithMeta, "skip_terrain_passes", &ChunkData::skipPasses, "set_terrain_tag", &ChunkData::setTerrainTag, "set_terrain_ore_scale", &ChunkData::setOreScale,
            "keep_caves_out", &ChunkData::keepCavesOut, "keep", &ChunkData::keep,
            "set_metadata", &ChunkData::setMetadata, "get_metadata", &ChunkData::getLocalMetadata,
            // chunk:set_tint(x, z, r, g, b [, "grass" | "foliage"]) - biome colour (0..255 or 0..1)
            "set_tint", [](ChunkData& c, int x, int z, float r, float g, float b, sol::optional<std::string> channel) {
                const bool bytes = r > 1.0f || g > 1.0f || b > 1.0f;
                auto to8 = [bytes](float v) { return static_cast<uint32_t>(std::clamp(bytes ? v : v * 255.0f, 0.0f, 255.0f)); };
                c.setColumnTint(x, z, (to8(r) << 16) | (to8(g) << 8) | to8(b), channel && *channel == "foliage" ? 1 : 0);
            }
        );

        // New chunks are generated on background threads (singleplayer and LAN hosting alike),
        // so exploring never makes the game - or the players connected to it - stutter.
        // Two cores stay free: this thread and the graphics driver.
        CaveGenerator::prepare();
        std::vector<fs::path> genModFiles;
        for (const auto& f : modFiles) if (f.filename() == "init.lua") genModFiles.push_back(f);
        for (const auto& f : modFiles) if (f.filename() != "init.lua" && !isInsideInitFolder(f)) genModFiles.push_back(f);
        ChunkGenerator chunkGenerator(0, [genModFiles]() {
    return makeWorldGenLua(genModFiles, g_ModStorage);
        }, world.seed(), 2);
        world.setGenerator(&chunkGenerator);
        // The world's other dimensions use the same generator threads (Dimensions.h)
        g_DimWorlds.primary = &world;
        g_DimWorlds.generator = &chunkGenerator;
        g_DimWorlds.onLoaded = [](const std::string& d, World& w) {
            if (g_Server.running()) w.setRecordChanges(true);
            g_BlockMods.loadDimension(d, w.saveDirectory());
        };
        g_DimWorlds.onUnloading = [](const std::string& d, World& w) {
            g_BlockMods.saveDimension(d, w.saveDirectory());
            g_BlockMods.forgetDimension(d);
        };
        std::cout << "[World] Generating chunks on " << chunkGenerator.threadCount() << " background thread"
                  << (chunkGenerator.threadCount() == 1 ? "" : "s") << std::endl;

        GLuint shaderProgram = rhi::createProgramHandle("shaderProgram", vertexShaderSource, fragmentShaderSource);
        const GLuint engineWorldProgram = shaderProgram;     // (a shader pack may draw the world with its own copy)
        g_ShaderPacks.setWorldShader(vertexShaderSource, fragmentShaderSource, [](unsigned int program) {
            const rhi::ProgramView p(program);
            p.use();
            p.setInt("textureArray", 0);
            useBlockPages(p);
            p.setInt("u_Voxels", 3);
            p.setInt("u_AnimTable", 4);
            p.setInt("u_ChunkData", 15);
            p.setInt("u_SceneColor", 5);
            p.setInt("u_SceneDepth", 6);
            p.setFloat("u_WeatherLight", 1.0f);
            p.setVec4("u_FallbackLight", 1.0f, 0.0f, 0.0f, 0.0f);
            p.setFloat("u_MinLight", g_LightSettings.minLight);
            p.setFloat("u_Brightness", g_LightSettings.effectiveBrightness());
            p.setFloat("u_Gamma", g_LightSettings.gammaLift());
            p.setFloat("u_BlockLightScale", g_LightSettings.blockLightScale);
        });
        {
            if (!shaderProgram) std::cerr << "[Shader] the world shader failed on this graphics driver (see above)" << std::endl;
            // Every texture it reads gets its own unit right away (two kinds of texture on one
            // unit - as they all are, on 0, until set - and strict drivers refuse every draw)
            rhi::useProgram(shaderProgram);
            rhi::ProgramView(shaderProgram).setInt("textureArray", 0);
            useBlockPages(rhi::ProgramView(shaderProgram));
            rhi::ProgramView(shaderProgram).setInt("u_Voxels", 3);
            rhi::ProgramView(shaderProgram).setInt("u_AnimTable", 4);
            rhi::ProgramView(shaderProgram).setInt("u_ChunkData", 15);   // (batched chunk drawing: its own unit, never shared with a sampler of another type)
            rhi::ProgramView(shaderProgram).setInt("u_SceneColor", 5);
            rhi::ProgramView(shaderProgram).setInt("u_SceneDepth", 6);
        }
        rhi::useProgram(shaderProgram);
        rhi::ProgramView(shaderProgram).setFloat("u_WeatherLight", 1.0f);
        rhi::ProgramView(shaderProgram).setVec4("u_FallbackLight", 1.0f, 0.0f, 0.0f, 0.0f);
        rhi::ProgramView(shaderProgram).setFloat("u_MinLight", g_LightSettings.minLight);
        rhi::ProgramView(shaderProgram).setFloat("u_Brightness", g_LightSettings.effectiveBrightness());
                    rhi::ProgramView(shaderProgram).setFloat("u_Gamma", g_LightSettings.gammaLift());
        rhi::ProgramView(shaderProgram).setFloat("u_BlockLightScale", g_LightSettings.blockLightScale);

        GLuint sunProgram = rhi::createProgramHandle("sunProgram", sunVertexShaderSource, sunFragmentShaderSource);

        GLuint wireframeProgram = rhi::createProgramHandle("wireframeProgram", wireframeVertexShaderSource, wireframeFragmentShaderSource);

        float sunVertices[] = { -12.0f, 12.0f, 0.0f, 0.0f, 1.0f, -12.0f, -12.0f, 0.0f, 0.0f, 0.0f, 12.0f, -12.0f, 0.0f, 1.0f, 0.0f, 12.0f, 12.0f, 0.0f, 1.0f, 1.0f };
        unsigned int sunIndices[] = { 0, 1, 2, 2, 3, 0 };
        rhi::VertexBuffer sunQuad;   // the sun and the moon: one picture-quad (4 vertices, 6 indices)
        sunQuad.setLayout(5, { {0, 3, 0}, {1, 2, 3} });
        sunQuad.setData(sunVertices, sizeof(sunVertices) / sizeof(float));
        sunQuad.setIndices(sunIndices, 6);

        float crosshairVertices[] = { -0.015f, 0.0f, 1,1,1,0.8f, 0.015f, 0.0f, 1,1,1,0.8f, 0.0f, -0.025f, 1,1,1,0.8f, 0.0f, 0.025f, 1,1,1,0.8f };
        rhi::VertexBuffer crosshairBuf;
        crosshairBuf.setLayout(6, { {0, 2, 0}, {1, 4, 2} });
        crosshairBuf.setData(crosshairVertices, sizeof(crosshairVertices) / sizeof(float));

        Player player;
        ParticleSystem particles;   // particles (ParticleSystem.h; needs the GL context, so created here)
        g_Particles = &particles;
        struct ParticlesGone { ~ParticlesGone() { g_Particles = nullptr; } } particlesGone;
        PlayerAvatars playerAvatars;   // other players in multiplayer
        player.position = glm::vec3(8.0f, 100.0f, 8.0f);

        ctx.player = &player; ctx.lua = &lua;
        g_PlayerInstance = &player;

        glfwSetCursorPosCallback(window, [](GLFWwindow* win, double xpos, double ypos) {
            gamepad::noteMouseMove(xpos, ypos);   // (Gamepad.h) the mouse moved: keyboard mode
            // mouseWasCaptured: the camera was following the mouse the last time we looked. After the cursor was free
            // (a screen, the chat, the pause menu) the first movement only sets the new starting point - without this the
            // old position made the view whip round when the screen closed.
            static bool mouseWasCaptured = false;
            if (g_CurrentGameState == GameState::PLAYING) {
                if (g_ChatSystem && g_ChatSystem->isOpen) { mouseWasCaptured = false; return; }
                EngineContext* c = static_cast<EngineContext*>(glfwGetWindowUserPointer(win));
                if (c && c->player && glfwGetInputMode(win, GLFW_CURSOR) == GLFW_CURSOR_DISABLED) {
                    if (!mouseWasCaptured) { c->player->firstMouse = true; mouseWasCaptured = true; }
                    c->player->handleMouseLook(xpos, ypos);
                } else {
                    mouseWasCaptured = false;
                }
            } else {
                mouseWasCaptured = false;
            }
        });

        glfwSetMouseButtonCallback(window, handle_mouse_input);

        float lastFrameTime = static_cast<float>(glfwGetTime());
        bool leftMousePressedLast = false;
        bool rightMousePressedLast = false;

        // The world's generator can't run (World::fatalError): save what there is, leave the world
        // and show why on the world list - instead of loading forever or playing in a void
        auto leaveBrokenWorld = [&]() {
            g_WorldError = world.fatalError();
            std::cerr << "[World] Closing the world: " << g_WorldError << std::endl;
            sol::protected_function quit = lua["engine"]["quit_to_menu"];
            if (quit.valid()) quit();
            g_CurrentGameState = GameState::WORLD_SELECT;
            callLuaUI(&lua, "on_world_select_opened");
            glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_NORMAL);   // (read again each frame)
        };

        // A new session made for a world: open it now that its mods are loaded
        if (g_Reload.pending) {
            std::cout << "[ReloadDiag] consume g_Reload target='" << g_Reload.world << "' game='" << g_Reload.game << "'" << std::endl; std::cout.flush();
            const std::string target = g_Reload.world;
            g_Reload = ReloadRequest{};
            if (!target.empty()) {
                g_ActiveWorldName = target;
                beginLoadingWorld(window);
            } else if (g_ModsReadyPending || g_ModsRestoring) {
                // Mods for (or back from) a server: the server's mods are loaded - tell it so it lets us in
                if (g_ModsReadyPending && g_WorldInstance) { g_Client.rebindWorld(*g_WorldInstance); g_Client.modsReady(); }
                g_ModsReadyPending = g_ModsRestoring = false;
                g_CurrentGameState = GameState::MULTIPLAYER;
                callLuaUI(&lua, "on_multiplayer_opened");
                glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
            } else if (!g_JoinAfterReload.empty()) {
                // The game for a server is loaded: back to the server list, which carries on joining
                const std::string address = g_JoinAfterReload;
                g_JoinAfterReload.clear();
                g_CurrentGameState = GameState::MULTIPLAYER;
                callLuaUI(&lua, "on_multiplayer_opened");
                callLuaUI(&lua, "on_join_after_reload", address);
                glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
            }
        }

        // A reload asked for during the session: one more frame (the loading screen), then go
        int reloadFrames = 0;
        std::string menuSkinKey;   // "<session>:<game>" the font and menu scripts were last set up for
        while (!glfwWindowShouldClose(window) || g_ThumbQuit != 0) {
            if (g_Reload.pending && reloadFrames++ >= 1) break;
            {   // the game on the title screen (or the one being played) decides the font and which screens the game brings:
                // its own menu/main_menu.lua, menu/settings_menu.lua ... go on top of the base mod's (mods/base/menu_games.lua)
                const std::string key = std::to_string(g_SessionGeneration) + ":" + g_ActiveGameFolder;
                if (key != menuSkinKey) {
                    menuSkinKey = key;
                    applyGameFont(g_ActiveGameFolder);
                    callLuaUI(&lua, "on_menu_game_changed", g_ActiveGameFolder);
                }
            }
            // A quit that waited for its thumbnail frame: now it goes ahead
            if (g_ThumbQuit == 1 && ++g_ThumbQuitWaited > 4) g_ThumbQuit = 2;    // (no frame came: don't hang)
            if (g_ThumbQuit == 2) {
                g_ThumbQuit = 0; g_ThumbQuitWaited = 0;
                if (g_ThumbQuitIsClose) { glfwSetWindowShouldClose(window, true); g_ThumbQuitIsClose = false; break; }
                g_ThumbQuitDone = true;
                sol::protected_function quit = lua["engine"]["quit_to_menu"];
                if (quit.valid()) quit();
                g_ThumbQuitDone = false;
                continue;
            }
            // Closing the window while playing: draw one more frame for the thumbnail, then close
            if (glfwWindowShouldClose(window) && g_ThumbQuit == 0 && g_CurrentGameState == GameState::PLAYING && !g_ThumbQuitIsClose) {
                glfwSetWindowShouldClose(window, false);
                g_ThumbQuit = 1; g_ThumbQuitIsClose = true; g_ThumbQuitWaited = 0;
            }
            float currentFrameTime = static_cast<float>(glfwGetTime());
            float deltaTime = currentFrameTime - lastFrameTime;
            lastFrameTime = currentFrameTime;
            if (g_CurrentGameState == GameState::PLAYING && !g_Paused) {   // cinematic camera: glide on
                EngineContext* cine = static_cast<EngineContext*>(glfwGetWindowUserPointer(window));
                if (cine && cine->player) cine->player->updateLook(std::min(deltaTime, 0.1f));
            }
            // Auto Performance (PerfGovernor.h): too many long frames -> draw less far away; calm for a while -> draw more again
            {
                static PerfGovernor perf;
                // A world just opened (also after quit-to-menu and back in): start counting afresh. The level and the drawn fraction of the view
                // distance used to carry over from the last world, so the fog could already be closed in at the start of the next one.
                { static double perfWorldAt = -1.0; if (g_WorldOpenedAt != perfWorldAt) { perfWorldAt = g_WorldOpenedAt; perf.reset(); g_PerfLodStart = 8; g_PerfDrawScale = 1.0f; } }
                if (g_AutoPerf && g_CurrentGameState == GameState::PLAYING && !g_Paused && glfwGetWindowAttrib(window, GLFW_FOCUSED) &&
                    glfwGetInputMode(window, GLFW_CURSOR) == GLFW_CURSOR_DISABLED) {   // (a menu or the inventory open: its drawing is not the world's, so not counted)
                    perf.setTargetFps(g_MaxFps > 0 && g_MaxFps < 60 ? g_MaxFps : 60);
                    // (not while the world has just opened or chunks are still being built: those frames are slow because of the loading)
                    const bool loading = glfwGetTime() - g_WorldOpenedAt < 25.0 || g_ChunkBacklog > 4;
                    if (perf.frame(deltaTime * 1000.0, glfwGetTime(), loading)) {
                        g_PerfLodStart = PerfGovernor::lodStartFor(perf.level);
                        g_PerfDrawScale = g_AutoPerfDistance ? PerfGovernor::drawScaleFor(perf.level) : 1.0f;   // (v88: only "Full" shortens the view distance)
                        std::cout << "[Perf] Auto Performance level " << perf.level << ": distant detail past " << g_PerfLodStart
                                  << " chunks, " << static_cast<int>(g_PerfDrawScale * 100.0f) << "% of the view distance drawn" << std::endl;
                    }
                } else if (g_AutoPerf) {
                    perf.frame(0.0, glfwGetTime(), true);   // (menu open, paused, loading, window in the background: start counting afresh afterwards)
                } else if (perf.level != 0) {
                    perf.reset(); g_PerfLodStart = 8; g_PerfDrawScale = 1.0f;
                }
            }
            g_Aurora.update(deltaTime);
            // animated pictures: the clock the inventory screens follow, and the table the shader reads
            animationClock() = glfwGetTime();
            if (g_TextureArrayID != 0) {
                uploadAnimTable();
                rhi::bindNativeTexture(4, g_AnimTableTex);
                rhi::selectTextureUnit(0);
            }   // (fading on, also while the sky isn't drawn: loading, menus)
            {
                static int frames = 0;
                static float fpsTimer = 0.0f;
                ++frames;
                fpsTimer += deltaTime;
                if (fpsTimer >= 0.5f) { g_Fps = frames / fpsTimer; frames = 0; fpsTimer = 0.0f; }
            }

            renderprof::hitch::begin();
            uidraw::beginFrame();   // last frame's input is gone; this frame's arrives below
            glfwPollEvents();
            modapi::frame(deltaTime);   // engine modules' per-frame work (api/ModApi.h)
            renderprof::hitch::mark("events");
            // Controller: its presses become key / mouse / scroll events, held buttons answer isActionDown (Gamepad.h)
            updateHeldToggles(window, g_CurrentGameState == GameState::PLAYING);
            gamepad::poll(window, deltaTime, [&](float dyaw, float dpitch) {
                if (g_CurrentGameState != GameState::PLAYING || g_Paused || (g_ChatSystem && g_ChatSystem->isOpen)) return;
                player.yaw += dyaw;
                player.pitch = std::clamp(player.pitch + dpitch, -89.0f, 89.0f);
            });
            {   // global Lua hooks: on_input_mode_changed(is_controller), on_gamepad_connected(connected, name)
                bool cm = false, cc = false; std::string cn;
                if (gamepad::takeConnectionChange(cc, cn)) callLuaUI(&lua, "on_gamepad_connected", cc, cn);
                if (gamepad::takeModeChange(cm)) callLuaUI(&lua, "on_input_mode_changed", cm);
            }

            g_PlayerPosition = player.position;
            {
                const glm::vec3 eye = player.eyePosition();
                const glm::vec3 fwd(std::cos(glm::radians(player.yaw)) * std::cos(glm::radians(player.pitch)),
                                    std::sin(glm::radians(player.pitch)),
                                    std::sin(glm::radians(player.yaw)) * std::cos(glm::radians(player.pitch)));
                g_Audio.setListener(eye, fwd, glm::vec3(0.0f, 1.0f, 0.0f));
                g_VoiceAudio.setListener(eye, fwd, glm::vec3(0.0f, 1.0f, 0.0f));   // (voice on its own output device)
                g_Audio.update(deltaTime);
                pollFirewallUpdates(deltaTime);
                if (remoteContent) remoteContent->update();   // finished downloads -> mods' callbacks
            }
            g_LastMoveKeys = readMoveInput(window, player.yaw, player.pitch).keys;

            // Shared values that changed (set here, or sent by the server): on_shared_changed(key, value)
            {
                std::vector<std::string> changed;
                changed.swap(g_SharedChanged);
                if (g_Client.state() == GameClient::State::Joined) {
                    for (auto& k : g_Client.takeSharedChanges()) changed.push_back(std::move(k));
                }
                if (!changed.empty()) {
                    sol::protected_function fn = lua["on_shared_changed"];
                    for (const auto& k : changed) {
                        if (k == "engine:player_physics" && g_Client.state() == GameClient::State::Joined)
                            g_PlayerPhysics.decode(g_Client.getShared(k));   // the server's movement numbers (PlayerMovement.h)
                        if (!fn.valid()) break;
                        const std::string value = g_Client.state() == GameClient::State::Joined
                            ? g_Client.getShared(k) : g_SharedValues[k];
                        auto r = fn(k, value);
                        if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_shared_changed: " << err.what() << std::endl; }
                    }
                }
            }

            // Mod messages: from the server (or this game's own server side) to on_server_message,
            // and from this game's own mods to on_mod_message when it is the server itself
            {
                std::vector<LocalModMessage> toGame, toServer;
                toGame.swap(g_ModToOwnGame);
                toServer.swap(g_ModToOwnServer);
                if (g_Client.state() == GameClient::State::Joined) {
                    for (auto& m : g_Client.takeModMessages()) {
                        if (m.channel == "voice:config") g_Voice.applyConfig(m.data);   // how voice works on this server
                        if (m.channel.rfind("clientmods:", 0) == 0) {
                            if (!product::kBuild) g_ClientModSync.onMessage(m.channel, m.data);     // (a product takes no code from servers)
                            continue;
                        }   // the server's client mods
                        toGame.push_back({ std::move(m.channel), std::move(m.data) });
                    }
                }
                if (g_ClientMods) for (const auto& m : toGame) g_ClientMods->serverMessage(m.channel, m.data);   // client mods too
                if (!toGame.empty()) {
                    sol::protected_function fn = lua["on_server_message"];
                    for (const auto& m : toGame) {
                        if (!fn.valid()) break;
                        auto r = fn(m.channel, m.data);
                        if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_server_message: " << err.what() << std::endl; }
                    }
                }
                if (!g_Client.active()) {
                    for (const auto& m : toServer) g_ServerApi.modMessage(playerName(), m.channel, m.data);
                }
            }

            // Game mode from the server (or back to our own game after leaving): on_game_mode(mode, is_operator)
            if (g_Client.takeModeChange()) {
                const std::string mode = g_Client.gameMode();
                if (!mode.empty()) {
                    gamemodes::localMode() = mode;   // v43
                    g_Creative = gamemodes::get(mode).creative;
                    g_Dig = DigState{};
                    if (!g_Creative && g_Inventory.isCreativeOpen()) g_Inventory.setCreativeOpen(false);
                }
                sol::protected_function fn = lua["on_game_mode"];
                if (fn.valid()) {
                    auto r = mode.empty() ? fn(sol::lua_nil, true) : fn(mode, g_Client.isOperator());
                    if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_game_mode: " << err.what() << std::endl; }
                }
            }

            // The time of day (DayTime.h). It runs while playing - in singleplayer not while paused,
            // like Minecraft; on a server or a LAN game it keeps going, as the server's does. On a
            // server, the server's clock wins (it's sent every few seconds); when hosting a LAN
            // game, ours goes to everyone who joins.
            if (g_LightingSystem && g_CurrentGameState == GameState::PLAYING && g_WorldInstance) {
                const bool joined = g_Client.state() == GameClient::State::Joined;
                if (!g_Paused || joined || g_Server.running()) g_LightingSystem->update(deltaTime);
                DayClock fromServer;
                if (joined && g_Client.takeDayTime(fromServer)) {
                    g_LightingSystem->clock = fromServer;
                    g_LightingSystem->customTimeOfDay = -1.0f;
                }
                if (g_Server.running()) g_Server.setDayTime(g_LightingSystem->clock);
            }

            // The server answered a chat completion (Tab): show it
            if (g_Client.takeCompletionArrived() && g_ChatSystem && g_ChatSystem->isOpen) g_ChatSystem->refreshSuggestions();

            // What the server asked our game to do (/give, /clear, /kill): mods first
            // (on_server_action(action, a, b) -> true if they did it: the survival mod kills with
            // its death screen and clears its inventory), then the engine's own way
            if (g_Client.state() == GameClient::State::Joined) {
                for (const auto& act : g_Client.takeActions()) {
                    bool handled = false;
                    sol::protected_function hook = lua["on_server_action"];
                    if (hook.valid()) {
                        auto r = hook(act.action, act.a, act.b);
                        if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_server_action: " << err.what() << std::endl; }
                        else handled = r.get_type() == sol::type::boolean && r.get<bool>();
                    }
                    if (handled) continue;
                    if (act.action == "give") {
                        int count = 1;
                        try { count = std::clamp(std::stoi(act.b), 1, 64 * 64); } catch (...) {}
                        const bool canTake = canPickUpItem(act.a, count);     // (not while dead...)
                        while (count > 0 && canTake) {            // in stacks of up to 64
                            const int n = std::min(count, 64);
                            if (!giveHotbarItem(act.a, n)) break;
                            count -= n;
                        }
                        // No room: back on the ground at our feet (picked up again when there's room)
                        if (count > 0 && g_PlayerInstance) {
                            g_Client.sendDropItem(act.a, count, g_PlayerInstance->position + glm::vec3(0.0f, 0.5f, 0.0f), true);
                        }
                    } else if (act.action == "clear") {
                        if (g_Hotbar) for (int i = 0; i < g_Hotbar->slotCount; ++i) g_Hotbar->setSlot(i, 0, 0);
                    } else if (act.action == "kill") {
                        g_Client.sendCommand("respawn");          // (no survival: straight back to spawn)
                    }
                }
            }

            // Client mods: what the server allows, joining / leaving, and their update(dt)
            if (g_ClientMods && g_ClientMods->ready()) {
                g_ClientMods->setRules(currentClientModRules());
                const bool inWorld = g_CurrentGameState == GameState::PLAYING && g_WorldInstance;
                const std::string where = !inWorld ? "" : g_Server.running() ? "lan_host"
                                        : g_Client.state() == GameClient::State::Joined ? "server" : "singleplayer";
                // Client mods the server provides: ask for them once joined; drop them again when we leave
                {
                    static bool wasJoined = false;
                    const bool joinedNow = g_Client.state() == GameClient::State::Joined;
                    const std::string policy = g_Settings.count("server_client_mods") ? g_Settings["server_client_mods"] : "ask";
                    if (joinedNow && !wasJoined && policy != "never" && g_ClientMods->rules().allowed) {
                        std::string key = g_Client.address();
                        for (char& ch : key) if (!std::isalnum(static_cast<unsigned char>(ch)) && ch != '.' && ch != '-') ch = '_';
                        g_ServerModsKey = key;
                        g_ClientModSync.begin(key);
                    }
                    if (!joinedNow && wasJoined) {
                        g_ClientModSync.end();
                        g_ServerModsKey.clear();
                        if (!g_ClientMods->serverMods().empty()) { g_ClientMods->setServerMods(""); g_ClientMods->requestReload(); }
                    }
                    wasJoined = joinedNow;
                    g_ClientModSync.tick();
                }
                if (g_ClientMods->takeReloadRequest() && g_ReloadClientMods) g_ReloadClientMods();
                g_ClientMods->screenCheck(g_Paused);
                g_ClientMods->update(deltaTime, where, where == "server" ? g_Client.address() : g_ActiveWorldName);
            }

            // on_update(dt): errors are printed (once until the message changes), never hidden
            {
                static std::string lastUpdateError;
                g_UdpInput.poll();                      // (network input that arrived: before client mods read it)
                if (g_CurrentGameState == GameState::PLAYING) {
                    if (settingInt("auto_reload_mods", 0) != 0 || g_Settings["auto_reload_mods"] == "true") watchModFiles(glfwGetTime());
                    if (!g_ReloadNote.empty() && g_ChatSystem && !g_Reload.pending) {
                        g_ChatSystem->addMessage("[Mods] " + g_ReloadNote, glm::vec3(0.5f, 1.0f, 0.6f));
                        g_ReloadNote.clear();
                    }
                }
                renderprof::hitch::mark("client_mods");
                sol::protected_function onUpdate = lua["on_update"];
                if (onUpdate.valid()) {
                    sol::protected_function_result r = onUpdate(deltaTime);
                    if (!r.valid()) {
                        sol::error err = r;
                        if (lastUpdateError != err.what()) {
                            lastUpdateError = err.what();
                            std::cerr << "[Lua] on_update: " << lastUpdateError << std::endl;
                        }
                    }
                }
            }

            renderprof::hitch::mark("lua_update");
            // Entities: move, think (their mods' on_step), get picked up, spawn. Ours to run in
            // singleplayer (not while paused) and when hosting (always: the others still play).
            if (g_CurrentGameState == GameState::PLAYING && g_WorldInstance && entitiesHere() &&
                (!g_Paused || g_Server.running())) {
                g_EntityLua.setWorld(g_WorldInstance);
                // ABMs (grass spreading, crops...) near players; LBMs on chunks that just loaded
                // (each dimension's own: ours on screen, and the ones guests are in)
                std::map<std::string, std::vector<glm::vec3>> byDim;
                if (g_PlayerInstance) byDim[g_WorldInstance->dimension()].push_back(g_PlayerInstance->position);
                if (g_Server.running()) for (const auto& p : g_Server.playerPlaces()) byDim[p.dimension].push_back(p.pos);
                g_BlockMods.update(std::min(deltaTime, 0.25f), *g_WorldInstance, byDim[g_WorldInstance->dimension()]);
                blockupdates::update(std::min(deltaTime, 0.25f), *g_WorldInstance);
                g_DimWorlds.forEach([&](const std::string& d, World& w) {
                    dims::InDimension here(d);
                    g_BlockMods.update(std::min(deltaTime, 0.25f), w, byDim[d]);
                    blockupdates::update(std::min(deltaTime, 0.25f), w);
                });
                // the usual order in a step: global steps (on_update, above), then ABMs / random ticks, then block timers and
                // block updates, then mobs
                g_EntityLua.step(std::min(deltaTime, 0.1f));
                // the background dimensions load around their players, flow, and unload when empty
                byDim.erase(g_WorldInstance->dimension());
                g_DimWorlds.update(lua, std::min(deltaTime, 0.25f), glfwGetTime(), byDim);
            }
            renderprof::hitch::mark("entities_abm");

            int width, height;
            glfwGetFramebufferSize(window, &width, &height);
            if (height == 0) height = 1;

            bool isCursorDisabled = (glfwGetInputMode(window, GLFW_CURSOR) == GLFW_CURSOR_DISABLED);

            // ---- Multiplayer networking (every frame, also while paused or loading) ----
            if (g_CurrentGameState == GameState::MULTIPLAYER) {
                g_Pinger.update();
                if (!g_Lan.running()) g_Lan.start();   // "Scanning for games on your local network"
                g_Lan.update();
            } else if (g_Lan.running()) {
                g_Lan.stop();
            }
            {   // Voice chat (VoiceChat.h): the microphone, the speakers, and (hosting) the routing
                const int voiceMode = g_Server.running() ? 2 : (g_Client.state() == GameClient::State::Joined ? 1 : 0);
                static int lastVoiceMode = -1;
                if (voiceMode != lastVoiceMode) {      // joined, hosting or alone: where this game's voice goes
                    lastVoiceMode = voiceMode;
                    g_Voice.reset();
                    if (voiceMode == 1) voice::attachClient(g_Client, g_Voice);
                    else if (voiceMode == 0) { g_Voice.io = {}; if (!g_Server.running()) voice::detachHostClient(g_Server); }
                    g_Voice.pushState();
                }
                if (voiceMode == 2) {
                    voice::tickServer(g_Server, g_VoiceServer, g_VoiceKnown);
                    voice::tickHostClient(g_Voice, g_VoiceHostQueues, deltaTime);
                } else if (voiceMode == 1) {
                    voice::tickClient(g_Client, g_Voice, deltaTime);
                } else {
                    g_Voice.update(deltaTime, {}, {});     // (alone: only a mic test, and sounds played with voice.play)
                }
            }
            if (g_Server.running()) {
                g_Server.update(player.position, player.yaw, player.pitch, deltaTime);
                g_ServerApi.flush();   // kicks asked for by mods (never in the middle of the network code)
                for (const auto& line : g_Server.takeChat()) {
                    if (g_ChatSystem) g_ChatSystem->addMessage(line.text, line.color);
                }
            }
            serverModsStep();
            if (g_Client.active()) {
                g_Client.update(MoveState{player.position, player.velocity, player.isGrounded},
                                player.yaw, player.pitch, deltaTime);
                // The server disagreed with where we moved ourselves: take its answer
                // (with our newer inputs already replayed on top)
                MoveState corrected;
                if (g_Client.takeCorrection(corrected)) {
                    // (a small one is eased into on screen: carried by a mount or vehicle, it comes many times a second)
                    const glm::vec3 jump = player.position - corrected.position;
                    if (glm::length(jump) < 4.0f) g_CameraEase += jump; else g_CameraEase = glm::vec3(0.0f);
                    player.position = corrected.position;
                    player.velocity = corrected.velocity;
                    player.isGrounded = corrected.grounded;
                    player.shove = corrected.shove;
                }
                for (const auto& line : g_Client.takeChat()) {
                    if (g_ChatSystem) g_ChatSystem->addMessage(line.text, line.color);
                }
                GameClient::Welcome welcome;
                if (g_Client.takeWelcome(welcome)) {
                    // Remember this server's identity (first visit): from now on the password is
                    // only used to answer this same server at this address (Auth.h)
                    if (!g_Client.serverId().empty()) {
                        std::string& known = g_Settings["server_id." + g_Client.address()];
                        if (known.empty()) { known = g_Client.serverId(); saveSettings(); }
                    }
                    // Joined: the client already reset the world into remote mode
                    if (g_LightingSystem) {           // (until the server sends its time)
                        g_LightingSystem->clock = DayClock{};
                        g_LightingSystem->customTimeOfDay = -1.0f;
                    }
                    player.position = welcome.spawn;
                    g_SpawnPlaced = true;
                    if (g_Hotbar) for (int i = 0; i < g_Hotbar->slotCount; ++i) g_Hotbar->setSlot(i, 0, 0);
                    g_ModelInstances.clear();
    g_CustomModelBlocks.clear();
                    g_ActiveWorldName.clear();
                    g_CurrentGameState = GameState::LOADING;
                    g_PendingWorldOpen = false;
                    g_LoadStartTime = glfwGetTime();
                    g_LoadingProgress = 0.0f;
                    g_Paused = false;
                }
            }
            {
                std::string reason;
                if (g_Client.takeDisconnect(reason)) {
                    g_NetError = reason;
                    if (g_CurrentGameState == GameState::LOADING || g_CurrentGameState == GameState::PLAYING) {
                        g_NetDisconnected = true;
                        // Kicked or lost connection while in the world: back to the server list
                        world.reset();
                        g_ModelInstances.clear();
    g_CustomModelBlocks.clear();
                        g_ThirdPerson = false;
                        g_ThirdPersonFront = false;
                        g_Paused = false;
                        g_SettingsInGame = false;
                        g_Inventory.setCreativeOpen(false);
                        g_CurrentGameState = GameState::MULTIPLAYER;
                        callLuaUI(&lua, "on_multiplayer_opened");
                        glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
                        isCursorDisabled = false;
                    }
                }
            }

            renderprof::hitch::mark("net_misc");
            if (g_CurrentGameState == GameState::LOADING && !g_Reload.pending) {
                if (g_PendingWorldOpen) {
                    g_PendingWorldOpen = false;
                    if (!openActiveWorld(world, player)) {
                        // Wrong game for this world - back to the world list
                        world.setSaveDirectory("");
                        g_CurrentGameState = GameState::WORLD_SELECT;
                        callLuaUI(&lua, "on_world_select_opened");
                        continue;
                    }
                }

                world.setLoadBudgetMs(40.0f);
                worldRenderer.setMeshBudgetMs(30.0f);
                worldRenderer.setUploadBudgetMs(30.0f);
                world.update(player.position, lua);
                if (!g_Server.running() && g_Client.state() != GameClient::State::Joined) assembly::of(&world).step(world, deltaTime);   // (a hosting game is stepped by its server)
                renderprof::hitch::mark("world_update");
                if (!world.fatalError().empty()) { leaveBrokenWorld(); continue; }
                worldRenderer.update(world, player.position);

                const int sx = static_cast<int>(std::floor(player.position.x));
                const int sz = static_cast<int>(std::floor(player.position.z));
                // (waiting for the whole render distance can take a while: it only gives up when the clock runs out or nothing
                // has become ready for a long time)
                static double lastLoadStart = -1.0, bestLoadAt = 0.0;
                static float bestLoadProgress = 0.0f;
                if (lastLoadStart != g_LoadStartTime) { lastLoadStart = g_LoadStartTime; bestLoadProgress = 0.0f; bestLoadAt = glfwGetTime(); }
                if (g_LoadingProgress > bestLoadProgress + 0.0001f) { bestLoadProgress = g_LoadingProgress; bestLoadAt = glfwGetTime(); }
                const bool timedOut = (glfwGetTime() - g_LoadStartTime) > kLoadTimeoutSec || (glfwGetTime() - bestLoadAt) > kLoadStallSec;

                // The chunk the player stands in must be there before they can move: the timeout
                // may skip waiting for meshes, never for the ground (a missing chunk isn't air).
                // Until it loads, the saved position is kept as it is.
                const bool spawnChunkReady = world.isLoaded(glm::ivec3(sx, 0, sz));
                if (!g_SpawnPlaced) {
                    const int ground = world.groundHeightAt(sx, sz);
                    // v64 safe spawn: water, lava, a lake's bed or a tree top under the spawn: the nearest safe land among the chunks that are loaded
                    // (the search runs again every frame while more of them arrive; when the wait is over the old placement is used)
                    bool movedToSafe = false;
                    if (ground >= 0 && safespawn::enabled()) {
                        const safespawn::Result r = safespawn::find(world, sx, sz, 80);
                        if (r.found) {
                            player.position = glm::vec3(r.x + 0.5f, static_cast<float>(r.y), r.z + 0.5f);
                            g_SpawnPlaced = true; movedToSafe = true;
                        } else if (!timedOut && g_LoadingProgress < 1.0f) {
                            movedToSafe = true;      // (keep waiting for more land to load)
                        }
                    }
                    if (movedToSafe) {
                    } else if (ground >= 0) {
                        player.position.y = static_cast<float>(ground);
                        g_SpawnPlaced = true;
                    } else if (timedOut && spawnChunkReady) {   // loaded, with nothing to stand on
                        player.position.y = 100.0f;
                        g_SpawnPlaced = true;
                    }
                }

                g_LoadingProgress = worldRenderer.areaReadyProgress(world, player.position, loadingRadius());
                g_SpawnChunkWaiting = timedOut && !spawnChunkReady;   // Esc = back to the menu

                if (g_SpawnPlaced && spawnChunkReady && (g_LoadingProgress >= 1.0f || timedOut)) {
                    std::cout << "[Load] World ready after " << (glfwGetTime() - g_LoadStartTime) << " s" << (timedOut ? " (timed out)" : "") << std::endl;
                    g_SpawnChunkWaiting = false;
                    g_LoadingTravel = false;
                    // The rest of the chunks keep coming in: meshed faster for the first few seconds
                    world.setLoadBudgetMs(16.0f);
                    worldRenderer.setMeshBudgetMs(14.0f);
                    worldRenderer.setUploadBudgetMs(12.0f);
                    g_LoadBoostUntil = glfwGetTime() + 4.0;
                    g_CurrentGameState = GameState::PLAYING;
                    glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_DISABLED);
                }
            }

            if (g_LoadBoostUntil > 0.0 && glfwGetTime() > g_LoadBoostUntil) {
                g_LoadBoostUntil = 0.0;
                world.setLoadBudgetMs(4.0f);
                worldRenderer.setMeshBudgetMs(4.0f);
                worldRenderer.setUploadBudgetMs(3.0f);
            }
            renderprof::hitch::mark("loading");
            if (g_CurrentGameState == GameState::PLAYING) {
                // Autosave
                if (glfwGetTime() - g_LastAutosave >= kAutosaveSeconds) {
                    saveCurrentWorld();
                    g_LastAutosave = glfwGetTime();
                }

                // Chunks keep loading even while paused / in menus (other players may need them)
                world.update(player.position, lua);
                renderprof::hitch::mark("world_update");
                if (!world.fatalError().empty()) { leaveBrokenWorld(); continue; }

                if (isCursorDisabled && (!g_ChatSystem || !g_ChatSystem->isOpen)) {
                    // Hotbar slot keys (rebindable in Settings > Controls)
                    for (int slot = 0; slot < 9; ++slot) {
                        if (isActionDown(window, "hotbar" + std::to_string(slot + 1)) && slot < g_Hotbar->slotCount) {
                            g_Hotbar->activeSlot = slot;
                        }
                    }
                    const glm::vec3 stepFrom = player.position;
                    const bool wasGrounded = player.isGrounded;
                    const float fallSpeed = -player.velocity.y;
                    // Creative flying: double-tap Jump (only while the game has the keyboard)
                    updateFlight(window, gamemodes::local().can_fly && g_FlyAllowed, player.isGrounded);   // v43: any mode that allows flying
                    player.update(deltaTime, world, window, lua);
                    // Footsteps: every g_FootstepDistance blocks walked on the ground (so faster
                    // walking gives faster steps), quieter when sneaking;
                    // a landing makes one too
                    {
                        static float stepDistance = 0.0f;
                        const glm::ivec3 under(static_cast<int>(std::floor(player.position.x)),
                                               static_cast<int>(std::floor(player.position.y - 0.2f)),
                                               static_cast<int>(std::floor(player.position.z)));
                        const BlockId ground = world.getBlockAt(under);

                        // A thin covering in the feet's own cell (a carpet, a layer of snow, petals): its
                            // step is heard with the ground's (a block whose sounds say over = true)
                        const BlockId over = world.getBlockAt(glm::ivec3(under.x, static_cast<int>(std::floor(player.position.y + 0.01f)), under.z));
                        const bool covered = over != 0 && over != ground && BlockRegistry::getInstance().getBlock(over).soundStepOver;

                        if (player.isGrounded && ground != 0) {
                            const glm::vec2 moved(player.position.x - stepFrom.x, player.position.z - stepFrom.z);
                            stepDistance += glm::length(moved);
                            const bool sneaking = (g_LastMoveKeys & MoveInput::Sneak) != 0;
                            if (!wasGrounded && fallSpeed > 4.0f) {
                                playBlockSound(ground, "footstep", player.position, 0.8f);
                                if (covered) playBlockSound(over, "footstep", player.position, 0.8f);
                                stepDistance = 0.0f;
                            } else if (stepDistance > g_FootstepDistance && glm::length(moved) < 2.0f) {
                                playBlockSound(ground, "footstep", player.position, sneaking ? 0.3f : 0.6f);
                                if (covered) playBlockSound(over, "footstep", player.position, sneaking ? 0.3f : 0.6f);
                                stepDistance = 0.0f;
                            }
                            // Particles, Minecraft's way: a puff of the ground's bits on landing (more
                            // the harder the fall), and a trail of them while sprinting
                            const int groundLayer = blockParticleLayer(ground);
                            if (!wasGrounded && fallSpeed > 6.0f) {
                                particles.spawnFootParticles(player.position, ground, static_cast<float>(groundLayer),
                                                             std::min(60, static_cast<int>((fallSpeed - 5.0f) * 5.0f)),
                                                             std::min(3.0f, fallSpeed * 0.12f));
                            }
                            static float sprintOwed = 0.0f;
                            const float speedNow = deltaTime > 0.0f ? glm::length(moved) / deltaTime : 0.0f;
                            if ((g_LastMoveKeys & MoveInput::Sprint) != 0 && speedNow > 4.0f && !sneaking) {
                                for (sprintOwed += deltaTime * 20.0f; sprintOwed >= 1.0f; sprintOwed -= 1.0f) {
                                    particles.spawnFootParticles(player.position, ground, static_cast<float>(groundLayer), 1, 0.6f);
                                }
                            }
                        }
                    }
                    // Water: a splash when you drop in, bubbles while your head is under
                    {
                        static bool feetWasWet = false;
                        static float bubbleOwed = 0.0f;
                        auto wetAt = [&](const glm::vec3& p) {
                            const BlockId id = world.getBlockAt(glm::ivec3(glm::floor(p)));

                            return id != 0 && isWaterBlockName(BlockRegistry::getInstance().getBlock(id).name);
                        };
                        const bool feetWet = wetAt(player.position + glm::vec3(0.0f, 0.1f, 0.0f));
                        if (feetWet && !feetWasWet && fallSpeed > 3.0f) {
                            // the surface: up from the feet while it's water
                            glm::vec3 top = player.position;
                            for (int i = 0; i < 4 && wetAt(top + glm::vec3(0.0f, 1.0f, 0.0f)); ++i) top.y += 1.0f;
                            top.y = std::floor(top.y) + 0.95f;
                            const int splash = particleSprite("splash");
                            if (splash >= 0) {
                                ParticleSpec sp;
                                sp.frames = { splash };
                                sp.pos = top;
                                sp.vel = glm::vec3(0.0f, 3.2f, 0.0f);          // a spray up, falling back
                                sp.acc = glm::vec3(0.0f, -14.0f, 0.0f);
                                sp.life = 0.6f; sp.size = 0.12f;
                                sp.collide = false;
                                particles.burst(sp, std::min(60, static_cast<int>(fallSpeed * 4.0f)), glm::vec3(0.5f, 0.0f, 0.5f),
                                                glm::vec3(1.6f, 1.4f, 1.6f));
                            }
                            const int bubble = particleSprite("bubble");
                            if (bubble >= 0) {
                                ParticleSpec b;
                                b.frames = { bubble };
                                b.pos = player.position + glm::vec3(0.0f, 0.5f, 0.0f);
                                b.acc = glm::vec3(0.0f, 3.0f, 0.0f);
                                b.drag = 2.0f; b.life = 0.8f; b.size = 0.08f; b.collide = false;
                                particles.burst(b, 16, glm::vec3(0.4f, 0.4f, 0.4f), glm::vec3(0.8f, 0.5f, 0.8f));
                            }
                        }
                        feetWasWet = feetWet;
                        if (wetAt(player.eyePosition())) {
                            const int bubble = particleSprite("bubble");
                            for (bubbleOwed += deltaTime * 2.5f; bubbleOwed >= 1.0f && bubble >= 0; bubbleOwed -= 1.0f) {
                                ParticleSpec b;
                                b.frames = { bubble };
                                const float yawR = glm::radians(player.yaw);
                                b.pos = player.position + glm::vec3(std::cos(yawR) * 0.3f, 1.5f, std::sin(yawR) * 0.3f);
                                b.vel = glm::vec3(particles.randomRange(-0.2f, 0.2f), 0.6f, particles.randomRange(-0.2f, 0.2f));
                                b.acc = glm::vec3(0.0f, 1.5f, 0.0f);
                                b.drag = 1.5f; b.life = particles.randomRange(0.8f, 1.6f); b.size = 0.07f; b.collide = false;
                                particles.spawn(b);
                            }
                        } else {
                            bubbleOwed = 0.0f;
                        }
                    }
                    // Online: tell the server exactly what we just did, so it can do the same
                    // (client-side prediction - see Net.h)
                    if (g_Client.state() == GameClient::State::Joined) {
                        g_Client.recordInput(readMoveInput(window, player.yaw, player.pitch), deltaTime);
                    }

                    {
                        // update_player_animation(dt, is_moving, pitch) - errors are printed, not hidden
                        static std::string lastAnimError;
                        sol::protected_function updateAnimFunc = lua["update_player_animation"];
                        if (updateAnimFunc.valid()) {
                            bool isMoving = isActionDown(window, "forward") || isActionDown(window, "back") ||
                                            isActionDown(window, "left")    || isActionDown(window, "right");
                            sol::protected_function_result r = updateAnimFunc(deltaTime, isMoving, player.pitch);
                            if (!r.valid()) {
                                sol::error err = r;
                                if (lastAnimError != err.what()) {
                                    lastAnimError = err.what();
                                    std::cerr << "[Lua] update_player_animation: " << lastAnimError << std::endl;
                                }
                            }
                        }
                    }
                }

                // Water flows while you play, chat or browse the inventory. Pausing stops it in
                // singleplayer, but not while hosting (the other players are still playing).
                // Each fluid keeps its own step timer (water 0.25 s, lava 1.5 s...), see Fluids.h
                if (!g_Paused || g_Server.running()) {
                    world.updateFluids(deltaTime);
                    structure::runMoveCallbacks(lua, world);   // (moves placed: mods' on_done)
                }
            }

            glm::vec3 rayOrigin = player.eyePosition();
            glm::vec3 rayDir;
            rayDir.x = cos(glm::radians(player.yaw)) * cos(glm::radians(player.pitch));
            rayDir.y = sin(glm::radians(player.pitch));
            rayDir.z = sin(glm::radians(player.yaw)) * cos(glm::radians(player.pitch));
            rayDir = glm::normalize(rayDir);

            RaycastResult rayResult = raycastBlock(rayOrigin, rayDir, g_BlockReach, world);

            bool leftPress = glfwGetMouseButton(window, GLFW_MOUSE_BUTTON_LEFT) == GLFW_PRESS || gamepad::mouseDown(0);
            bool rightPress = glfwGetMouseButton(window, GLFW_MOUSE_BUTTON_RIGHT) == GLFW_PRESS || gamepad::mouseDown(1);
            // (one counted click is used each frame, even if the button is up again by now)
            bool leftFresh = false, rightFresh = false;
            if (g_PendingClicks[0] > 0) { --g_PendingClicks[0]; leftFresh = leftPress = true; }
            if (g_PendingClicks[1] > 0) { --g_PendingClicks[1]; rightFresh = rightPress = true; }
            if (!isCursorDisabled) g_PendingClicks[0] = g_PendingClicks[1] = 0;
            // A button still held from a click that closed a menu / the inventory / the pause screen is not a new attack or
            // placement: when the cursor goes back to the game, a button that is already down is ignored until it is let go
            // (before this, the held click carried on as "keep digging / hitting" and punched the first thing in front of you).
            {
                static bool prevCursorDisabled = false, ignoreLeft = false, ignoreRight = false;
                if (isCursorDisabled && !prevCursorDisabled) { ignoreLeft = leftPress; ignoreRight = rightPress; }
                prevCursorDisabled = isCursorDisabled;
                if (ignoreLeft)  { if (leftPress)  leftPress = false;  else ignoreLeft = false; }
                if (ignoreRight) { if (rightPress) rightPress = false; else ignoreRight = false; }
            }
            // v43: a game mode that can do nothing with the buttons (spectator): no digging, hitting, placing or using
            {
                const gamemodes::Mode& gm = gamemodes::local();
                if (!gm.can_break && !gm.flagged_break && !gm.can_attack) leftPress = false;
                if (!gm.can_place && !gm.flagged_place && !gm.can_interact) rightPress = false;
            }

            // engine.register_item_release: a hold starts on the right-click press with such an item in the hand and
            // ends (handler called once) when the button is let go, or when something breaks it (cancelled = true)
            {
                static std::string holdItem;
                static int holdSlot = 0;
                static float holdTime = 0.0f;
                const bool playingNow = g_CurrentGameState == GameState::PLAYING && isCursorDisabled && (!g_ChatSystem || !g_ChatSystem->isOpen);
                std::string heldName = "air";
                if (playingNow && g_Hotbar) {
                    const BlockId hid = g_Hotbar->getActiveBlockId();
                    if (hid != 0) heldName = BlockRegistry::getInstance().getBlock(hid).name;
                }
                // the offhand's item can be held too (a shield), when the main hand has nothing to do with the click
                static bool holdOff = false;
                std::string offName = "air";
                if (playingNow && g_Hotbar && g_Hotbar->getOffhandBlockId() != 0)
                    offName = BlockRegistry::getInstance().getBlock(g_Hotbar->getOffhandBlockId()).name;
                if (holdItem.empty() && playingNow && rightPress && !rightMousePressedLast) {
                    if (g_ItemReleaseHandlers.count(heldName)) {
                        holdItem = heldName; holdSlot = g_Hotbar->activeSlot; holdTime = 0.0f; holdOff = false;
                    } else if (g_ItemReleaseHandlers.count(offName) && !g_ItemUseHandlers.count(heldName) &&
                               (heldName == "air" || !BlockRegistry::getInstance().getBlock(g_Hotbar->getActiveBlockId()).placeable)) {
                        holdItem = offName; holdSlot = g_Hotbar->activeSlot; holdTime = 0.0f; holdOff = true;
                    }
                }
                if (!holdItem.empty()) {
                    holdTime += deltaTime;
                    g_ItemHoldSeconds = holdTime; g_HeldPullItem = holdItem; g_HeldPullSeconds = holdTime;
                    const bool broken = !playingNow || (holdOff ? offName : heldName) != holdItem || g_Hotbar->activeSlot != holdSlot;
                    if (!rightPress || broken) {
                        const auto h = g_ItemReleaseHandlers.find(holdItem);
                        if (h != g_ItemReleaseHandlers.end() && h->second.valid()) {
                            sol::table info = lua.create_table();
                            const HotbarSlot held = holdOff ? g_Hotbar->getOffhand() : g_Hotbar->getSlot(holdSlot);
                            info["offhand"] = holdOff;
                            info["item"] = holdItem;
                            info["slot"] = holdSlot + 1;
                            info["count"] = held.count;
                            info["held"] = holdTime;
                            info["cancelled"] = broken;
                            info["sneaking"] = playingNow && isActionDown(window, "sneak");
                            info["player"] = lua.create_table_with("x", player.position.x, "y", player.position.y, "z", player.position.z);
                            auto r = h->second(info);
                            if (!r.valid()) { sol::error err = r; std::cerr << "[Mod] Item release for '" << holdItem << "' failed: " << err.what() << std::endl; }
                        }
                        holdItem.clear(); holdTime = 0.0f; g_ItemHoldSeconds = 0.0f; g_HeldPullSeconds = 0.0f;
                    }
                } else {
                    g_ItemHoldSeconds = 0.0f; g_HeldPullSeconds = 0.0f;
                }
            }

            renderprof::hitch::mark("play_pre");
            if (g_CurrentGameState == GameState::PLAYING && isCursorDisabled && (!g_ChatSystem || !g_ChatSystem->isOpen)) {
                BlockId activeBlockId = g_Hotbar->getActiveBlockId();

                std::string activeItemName = (activeBlockId != 0) ? BlockRegistry::getInstance().getBlock(activeBlockId).name : "air";

                // Mods get clicks first (e.g. the survival death screen):
                // on_player_click("left"|"right") -> true = used, nothing else happens
                bool clickUsed = false;
                const bool leftClick = leftPress && (!leftMousePressedLast || leftFresh);
                const bool rightClick = rightPress && (!rightMousePressedLast || rightFresh);
                // A scythe reaped crops with this press (on_use_scythe returned true): the rest of
                // the press digs nothing (not the replanted crop either). Cleared at the start of
                // every new left press, wherever it's aimed (air too), before anything else.
                static bool scytheReaped = false;
                if (leftClick) scytheReaped = false;
                // Holding right-click keeps placing / using, like Minecraft (every 4 ticks = 0.2 s,
                // engine.set_place_repeat). rightUse = this frame places or uses something.
                static float rightRepeatTimer = 0.0f;
                bool rightRepeat = false;
                if (rightClick) {
                    rightRepeatTimer = g_PlaceRepeatSeconds;
                } else if (rightPress && g_PlaceRepeatSeconds > 0.0f) {
                    rightRepeatTimer -= deltaTime;
                    if (rightRepeatTimer <= 0.0f) {
                        rightRepeat = true;
                        rightRepeatTimer += g_PlaceRepeatSeconds;
                        if (rightRepeatTimer < 0.0f) rightRepeatTimer = g_PlaceRepeatSeconds;
                    }
                }
                const bool rightUse = (rightClick || rightRepeat) && !itemcd::active(activeItemName);   // (an item on cooldown cannot be used or placed: ItemCooldowns.h)
                if (leftClick && !clickUsed) g_FirstPerson.swing();   // every left click swings, even at nothing (like Minecraft)
                const bool sneaking = isActionDown(window, "sneak");
                if (leftClick || rightClick) {
                    sol::protected_function onClick = lua["on_player_click"];
                    if (onClick.valid()) {
                        auto r = onClick(leftClick ? "left" : "right");
                        if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_player_click: " << err.what() << std::endl; }
                        else if (r.get_type() == sol::type::boolean && r.get<bool>()) clickUsed = true;
                    }
                }
                if (g_MoveKeyMask == 0) clickUsed = true;   // frozen (e.g. dead): no digging or placing

                // Drop (Q, Settings > Controls): one of what's in your hand, thrown the way you look;
                // Ctrl+Q the whole stack. Held down, it keeps dropping (like Minecraft).
                // on_player_drop(item, count) -> true stops it (a mod's own rules)
                {
                    static bool dropWasDown = false;
                    static float dropRepeat = 0.0f;
                    const bool dropDown = isActionDown(window, "drop");
                    bool doDrop = false;
                    if (dropDown && !dropWasDown) { doDrop = true; dropRepeat = 0.4f; }
                    else if (dropDown) {
                        dropRepeat -= deltaTime;
                        if (dropRepeat <= 0.0f) { doDrop = true; dropRepeat = 0.1f; }
                    }
                    dropWasDown = dropDown;
                    const HotbarSlot inHand = g_Hotbar->getSlot(g_Hotbar->activeSlot);
                    if (doDrop && gamemodes::local().can_drop && g_MoveKeyMask != 0 && inHand.blockId != 0 && inHand.count > 0) {
                        const bool wholeStack = glfwGetKey(window, GLFW_KEY_LEFT_CONTROL) == GLFW_PRESS ||
                                                glfwGetKey(window, GLFW_KEY_RIGHT_CONTROL) == GLFW_PRESS;
                        const int n = wholeStack ? inHand.count : 1;
                        const std::string itemName = BlockRegistry::getInstance().getBlock(inHand.blockId).name;
                        const std::string dropName = toolslua::joinItem(itemName, inHand.meta);   // a worn tool stays worn
                        bool stopped = false;
                        sol::protected_function hook = lua["on_player_drop"];
                        if (hook.valid()) {
                            auto r = hook(itemName, n);
                            if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_player_drop: " << err.what() << std::endl; }
                            else stopped = r.get_type() == sol::type::boolean && r.get<bool>();
                        }
                        if (!stopped && entitiesHere()) {
                            // A game that keeps the inventory on the server (pinv) must take it out of ITS model too, or the next snapshot gives it back
                            g_ServerApi.call("_pinv_drop", [&stopped](sol::protected_function_result& res) {
                                if (res.get_type() == sol::type::boolean && !res.get<bool>()) stopped = true;
                            }, playerName(), dropName, n, false);
                        }
                        if (!stopped) {
                            const glm::vec3 look = rayDir;
                            if (dropItemInWorld(dropName, n, player.position + glm::vec3(0.0f, 1.32f, 0.0f),
                                                look * 6.0f + glm::vec3(0.0f, 2.0f, 0.0f), 2.0f)) {
                                g_Hotbar->setSlot(g_Hotbar->activeSlot, inHand.count - n > 0 ? inHand.blockId : 0,
                                                  std::max(0, inHand.count - n));
                                g_FirstPerson.swing();
                            }
                        }
                    }
                }

                // Swap Hands (F, Settings > Controls): the stack in your hand <-> the one in your offhand, like Minecraft.
                // on_swap_hands(main_item, offhand_item) -> true stops it (a mod's own rules)
                {
                    static bool swapWasDown = false;
                    const bool swapDown = isActionDown(window, "swap_offhand");
                    if (swapDown && !swapWasDown && g_MoveKeyMask != 0 && g_Hotbar &&
                        (g_Hotbar->getActiveBlockId() != 0 || g_Hotbar->getOffhandBlockId() != 0)) {
                        auto nameOf = [](BlockId id) { return id != 0 ? BlockRegistry::getInstance().getBlock(id).name : std::string("air"); };
                        bool stopped = false;
                        sol::protected_function hook = lua["on_swap_hands"];
                        if (hook.valid()) {
                            auto r = hook(nameOf(g_Hotbar->getActiveBlockId()), nameOf(g_Hotbar->getOffhandBlockId()));
                            if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_swap_hands: " << err.what() << std::endl; }
                            else stopped = r.get_type() == sol::type::boolean && r.get<bool>();
                        }
                        if (!stopped) g_Hotbar->swapOffhand();
                    }
                    swapWasDown = swapDown;
                }

                bool pickPressed = false;
                // Pick block (middle mouse by default, Settings > Controls): the block you're looking
                // at goes into your hand. on_pick_block(x, y, z, block, meta) -> true = a mod did it
                // (the survival mod takes it from your inventory); otherwise, in creative, the engine
                // selects it in the hotbar or puts it there, like Minecraft.
                {
                    static bool pickWasDown = false;
                    const bool pickDown = isActionDown(window, "pick_block");
                    pickPressed = pickDown && !pickWasDown && g_MoveKeyMask != 0;
                    pickWasDown = pickDown;
                }

                // An entity in front of the block you're looking at: a click hits it (left) or
                // uses it (right) instead, and nothing behind it is dug or placed on
                {
                    float entityDist = 0.0f;
                    const uint32_t aimed = raycastEntities(rayOrigin, rayDir, g_EntityReach, entityDist);
                    float blockDist = 1e9f;
                    if (rayResult.hit) {
                        const glm::vec3 mn(rayResult.blockPos), mx = mn + glm::vec3(1.0f);
                        float t0 = 0.0f, t1 = 1e9f;
                        for (int a = 0; a < 3; ++a) {
                            if (std::fabs(rayDir[a]) < 1e-8f) continue;
                            float ta = (mn[a] - rayOrigin[a]) / rayDir[a], tb = (mx[a] - rayOrigin[a]) / rayDir[a];
                            if (ta > tb) std::swap(ta, tb);
                            t0 = std::max(t0, ta);
                            t1 = std::min(t1, tb);
                        }
                        blockDist = t0;
                        // a plant you can walk through (grass, flowers) is not in the way of what stands in it
                        const BlockProperty& inWay = BlockRegistry::getInstance().getBlock(world.getBlockAt(rayResult.blockPos));
                        if (inWay.pattern == "plantlike" && !inWay.isWalkable) blockDist = 1e9f;
                    }
                    // engine.set_attack_speed: a click that isn't the start of digging is an attack, and uses up the charge
                    attackcharge::current = 1.0f;
                    if (leftClick && !clickUsed && (!rayResult.hit || (aimed != 0 && entityDist < blockDist))) attackcharge::attacked();
                    // Another player in front of you (and nothing nearer): a left click hits them - the server checks it and the
                    // game's on_player_hit decides what it does. The click doesn't dig or place behind them.
                    if (leftClick && !clickUsed && (g_Client.state() == GameClient::State::Joined || g_Server.running())) {
                        std::string victim;
                        float victimDist = 4.5f;
                        auto test = [&](const std::string& name, const glm::vec3& feet, const std::string& dim) {
                            if (dim != world.dimension() || name == playerName()) return;
                            const glm::vec3 mn = feet - glm::vec3(0.3f, 0.0f, 0.3f), mx = feet + glm::vec3(0.3f, 1.8f, 0.3f);
                            float t0 = 0.0f, t1 = 1e9f;
                            for (int a = 0; a < 3; ++a) {
                                if (std::fabs(rayDir[a]) < 1e-8f) { if (rayOrigin[a] < mn[a] || rayOrigin[a] > mx[a]) return; continue; }
                                float ta = (mn[a] - rayOrigin[a]) / rayDir[a], tb = (mx[a] - rayOrigin[a]) / rayDir[a];
                                if (ta > tb) std::swap(ta, tb);
                                t0 = std::max(t0, ta);
                                t1 = std::min(t1, tb);
                            }
                            if (t0 <= t1 && t0 < victimDist) { victimDist = t0; victim = name; }
                        };
                        if (g_Client.state() == GameClient::State::Joined) {
                            for (const auto& [pid, pv] : g_Client.players()) test(pv.name, pv.position, pv.dimension);
                        } else {
                            for (const auto& p : g_Server.playerPlaces()) test(p.name, p.pos, p.dimension);
                        }
                        if (!victim.empty() && (aimed == 0 || victimDist < entityDist) && victimDist < blockDist) {
                            if (g_Client.state() == GameClient::State::Joined) g_Client.sendPlayerHit(victim, activeItemName);
                            else g_Server.hostHitPlayer(victim, activeItemName);
                            clickUsed = true;
                            rayResult.hit = false;
                        }
                    }
                    if (pickPressed && aimed != 0 && entityDist < blockDist) {
                        if (entitiesHere()) g_EntityLua.pick(aimed, playerName());
                        else g_Client.sendEntityAct(aimed, 2, activeItemName);
                        pickPressed = false;
                    }
                    if (aimed != 0 && entityDist < blockDist && !clickUsed) {
                        if (leftClick) {
                            if (entitiesHere()) g_EntityLua.punch(aimed, playerName(), player.position, activeItemName);
                            else g_Client.sendEntityAct(aimed, 0, activeItemName);
                        } else if (rightClick) {
                            g_FirstPerson.swing();
                            if (entitiesHere()) g_EntityLua.rightClick(aimed, playerName(), activeItemName);
                            else g_Client.sendEntityAct(aimed, 1, activeItemName);
                        }
                        clickUsed = true;            // (holding the button doesn't dig behind it)
                        rayResult.hit = false;       // no block outline behind it either
                    }
                }
                if (pickPressed && rayResult.hit) pickBlock(lua, world, rayResult.blockPos);

                auto& reg = BlockRegistry::getInstance();
                auto spawnBreakParticles = [&](const glm::ivec3& pos, BlockId id) {

                    particles.spawnBreakParticles(glm::vec3(pos), id, static_cast<float>(blockParticleLayer(id)));
                };
                const BlockId heldId = g_Hotbar->getActiveBlockId();
                attackcharge::update(deltaTime, heldId != 0 ? reg.getBlock(heldId).name : std::string());

                const BlockProperty* held = heldId != 0 ? &reg.getBlock(heldId) : nullptr;
                auto rightTool = [&](const BlockProperty& block) {
                    const std::string want = blockTool(block);
                    return held && !want.empty() && held->toolType == want;
                };
                // Seconds to dig `block` with what's in hand (-1 = can't). get_dig_time(block, item)
                // in Lua may decide instead.
                auto digSeconds = [&](const BlockProperty& block) -> float {
                    sol::protected_function hook = lua["get_dig_time"];
                    if (hook.valid()) {
                        auto r = hook(block.name, activeItemName);
                        if (r.valid() && r.get_type() == sol::type::number) return r.get<float>();
                    }
                    {   // tools.*: the tool's tier, speed and modifiers
                        sol::protected_function td = lua["tools"]["_dig_time"];
                        if (td.valid()) {
                            auto r = td(block.name, activeItemName);
                            if (r.valid() && r.get_type() == sol::type::number) return r.get<float>();
                        }
                    }
                    float t = blockHardness(block);
                    if (t <= 0.0f) return t;
                    if (rightTool(block)) t /= std::max(held->toolSpeed, 0.01f);
                    else if (blockNeedsTool(block)) t *= 3.33f;   // the wrong tool: much slower
                    return t;
                };
                // A block dug in survival: on_dig_block(x, y, z, block, item) may handle the drops
                // (return true); otherwise it drops itself (or `drops`) into the hotbar.
                // on_block_broken(x, y, z, block, meta): a player broke a block (creative or
                    // survival), after it's gone - e.g. the doors mod removes the other half
                auto blockBroken = [&](const glm::ivec3& pos, const std::string& name, uint8_t meta) {
                    if (g_ClientMods) g_ClientMods->blockDug(pos.x, pos.y, pos.z, name);
                    gamepad::haptic("break");   // controller vibration (Gamepad.h)
                    gamepad::breakBlock(g_Dig.active ? g_Dig.seconds : 0.4f);   // controller: a crack, heavier for harder blocks (Gamepad.h)
                    blockcb::afterDestruct(lua, pos, name, meta);
                    sol::protected_function hook = lua["on_block_broken"];
                    if (!hook.valid()) return;
                    auto r = hook(pos.x, pos.y, pos.z, name, static_cast<int>(meta), playerName());
                    if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_block_broken: " << err.what() << std::endl; }
                };
                auto survivalDig = [&](const glm::ivec3& pos, BlockId id) {

                    const BlockProperty block = reg.getBlock(id);
                    const uint8_t brokenMeta = world.getMetadataAt(pos);
                    bool handled = false;
                    bool toolHarvest = true;
                    bool toolOk = false;     // the tools API says this tool meets the block's requirement
                    {   // tools.*: too weak a tool gives no drops; wear; the tool's own on_dig
                        sol::protected_function td = lua["tools"]["_dig"];
                        if (td.valid()) {
                            auto r = td(pos.x, pos.y, pos.z, block.name, activeItemName);
                            if (r.valid()) {
                                sol::object a = r.get<sol::object>(0), b = r.get<sol::object>(1), c = r.get<sol::object>(2);
                                if (c.is<bool>() && c.as<bool>()) toolOk = true;
                                if (a.is<bool>() && !a.as<bool>()) toolHarvest = false;
                                if (b.is<bool>() && b.as<bool>()) handled = true;
                            } else { sol::error err = r; std::cerr << "[Lua] tools: " << err.what() << std::endl; }
                        }
                    }
                    if (!toolHarvest) handled = true;
                    if (toolHarvest && blockcb::onDig(lua, pos, block.name, brokenMeta, playerName())) handled = true;   // the block's on_dig(pos, node, digger)
                    sol::protected_function hook = lua["on_dig_block"];
                    if (hook.valid() && toolHarvest) {
                        auto r = hook(pos.x, pos.y, pos.z, block.name, activeItemName);
                        if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_dig_block: " << err.what() << std::endl; }
                        else if (r.get_type() == sol::type::boolean && r.get<bool>()) handled = true;
                    }
                    spawnBreakParticles(pos, id);
                    playBlockSound(id, "dug", glm::vec3(pos) + glm::vec3(0.5f));
                    blockcb::onDestruct(lua, pos, block.name);
                    clearBrokenBlock(world, pos);
                    blockBroken(pos, block.name, brokenMeta);
                    if (handled) return;
                    {   // an inventory kept by pinv (a server, or the singleplayer world itself) decides what the block gives: nothing is dropped from here
                        sol::object po = lua["pinv"];
                        if (po.is<sol::table>()) {
                            sol::protected_function st = po.as<sol::table>()["status"];
                            if (st.valid()) { auto sr = st(); if (sr.valid() && sr.get_type() == sol::type::string && sr.get<std::string>() != "off") return; }   // (v98: "server" too - singleplayer keeps the inventory in pinv and gives the drops itself; dropping here as well doubled every block)
                        }
                    }
                    if (blockNeedsTool(block) && !rightTool(block) && !toolOk) return;   // stone by hand: nothing
                    {   // loot tables (lualib/loot.lua): loot._block_drops -> { {item, count}, ... } when this block has one
                        sol::object lootObj = lua["loot"];
                        sol::protected_function lb;        // (not `cond ? proxy : lua_nil`: that made an invalid function and no loot table ever applied)
                        if (lootObj.is<sol::table>()) lb = lootObj.as<sol::table>()["_block_drops"];
                        if (lb.valid()) {
                            auto r = lb(pos.x, pos.y, pos.z, block.name, static_cast<int>(brokenMeta), activeItemName);
                            if (r.valid() && r.get_type() == sol::type::table) {
                                const glm::vec3 at = glm::vec3(pos) + glm::vec3(0.5f, 0.25f, 0.5f);
                                sol::table list = r.get<sol::table>();
                                for (size_t i = 1; i <= list.size(); ++i) {
                                    sol::table s = list[i];
                                    const std::string it = s.get_or(1, std::string());
                                    const int n = s.get_or(2, 1);
                                    if (it.empty() || n <= 0) continue;
                                    if (entitiesHere()) { if (!g_EntityLua.drop(it, n, at)) giveHotbarItem(it, n); }
                                    else g_Client.sendDropItem(it, n, at);
                                }
                                return;
                            } else if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] loot: " << err.what() << std::endl; }
                        }
                    }
                    const std::string drop = block.dropsSet ? block.drops : block.name;
                    // a double slab is two slabs
                    const int dropCount = (shape::isSlab(block) && (brokenMeta & 3) == shape::kSlabDouble) ? 2 : 1;
                    // It pops out as an item to pick up (walk over it), like Minecraft
                    if (!drop.empty()) {
                        const glm::vec3 at = glm::vec3(pos) + glm::vec3(0.5f, 0.25f, 0.5f);
                        if (entitiesHere()) {
                            if (!g_EntityLua.drop(drop, dropCount, at)) giveHotbarItem(drop, dropCount);
                        } else {
                            g_Client.sendDropItem(drop, dropCount, at);
                        }
                    }
                };

                // engine.dig_block(x, y, z) (api/modules/player_actions.cpp): dug here, with the same code as the player's own digging
                if (!g_DigQueue.empty()) {
                    const std::vector<glm::ivec3> queued = std::move(g_DigQueue);
                    g_DigQueue.clear();
                    for (const glm::ivec3& qp : queued) {
                        const uint8_t qid = world.getBlockAt(qp);
                        if (qid == 0) continue;
                        const BlockProperty& qprop = reg.getBlock(qid);
                        if (!qprop.isSelectable) continue;
                        if (!modapi::allowDig(qp.x, qp.y, qp.z, qprop.name, activeItemName)) continue;
                        if (g_Creative) {
                            const uint8_t qmeta = world.getMetadataAt(qp);
                            spawnBreakParticles(qp, qid);
                            playBlockSound(qid, "dug", glm::vec3(qp) + glm::vec3(0.5f));
                            blockcb::onDestruct(lua, qp, qprop.name);
                            clearBrokenBlock(world, qp);
                            blockBroken(qp, qprop.name, qmeta);
                        } else {
                            survivalDig(qp, qid);
                        }
                    }
                }

                g_Dig.cooldown = std::max(0.0f, g_Dig.cooldown - deltaTime);
                bool digging = false;
                if (leftPress && !clickUsed && rayResult.hit) {
                    const glm::ivec3 hitPos(rayResult.blockPos.x, rayResult.blockPos.y, rayResult.blockPos.z);
                    const BlockId targetBlockId = world.getBlockAt(hitPos);

                    if (targetBlockId != 0) {
                        const auto& targetProp = reg.getBlock(targetBlockId);
                        if (targetProp.isSelectable) {
                            // A scythe: on_use_scythe(x, y, z, block) -> true = it reaped something
                            // (the farming mod: ripe crops, replanted). Otherwise - and on anything
                            // else - the scythe digs like any tool. After a reap, holding the button
                            // doesn't then dig the replanted crop (scytheReaped, above).
                            const bool isScythe = activeItemName.find("scythe") != std::string::npos ||
                                                  (held && held->toolType == "scythe");
                            if (isScythe && leftClick) {
                                sol::protected_function scytheFunc = lua["on_use_scythe"];
                                if (scytheFunc.valid()) {
                                    auto r = scytheFunc(hitPos.x, hitPos.y, hitPos.z, targetProp.name);
                                    if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_use_scythe: " << err.what() << std::endl; }
                                    else scytheReaped = r.get_type() == sol::type::boolean && r.get<bool>();
                                }
                            }
                            if (leftClick) blockcb::onPunch(lua, hitPos, targetProp.name, world.getMetadataAt(hitPos), playerName());   // on_punch(pos, node, puncher)
                            if (scytheReaped) {
                                // (reaped: nothing more for this press)
                            } else if (!gamemodes::mayBreak(gamemodes::localMode(), targetProp.name)) {
                                // (this game mode may not dig it: adventure, spectator...)
                            } else if (g_Creative) {
                                if (leftClick && (!g_Hotbar || BlockRegistry::getInstance().getBlock(g_Hotbar->getActiveBlockId()).creativeDig) &&
                                    modapi::allowDig(hitPos.x, hitPos.y, hitPos.z, targetProp.name, activeItemName)) {   // creative: one click, gone
                                    const uint8_t brokenMeta = world.getMetadataAt(hitPos);
                                    spawnBreakParticles(hitPos, targetBlockId);
                                    playBlockSound(targetBlockId, "dug", glm::vec3(hitPos) + glm::vec3(0.5f));
                                    blockcb::onDestruct(lua, hitPos, targetProp.name);
                                    clearBrokenBlock(world, hitPos);
                                    blockBroken(hitPos, targetProp.name, brokenMeta);
                                }
                            } else {
                                // survival: hold until the block breaks
                                digging = true;
                                if (!g_Dig.active || g_Dig.pos != hitPos) {
                                    float secs = modapi::allowDig(hitPos.x, hitPos.y, hitPos.z, targetProp.name, activeItemName) ? digSeconds(targetProp) : -1.0f;
                                    if (secs > 0.0f) secs /= g_DigSpeed;
                                    g_Dig = DigState{true, hitPos, 0.0f, secs, g_Dig.cooldown, 0.0f};
                                }
                                if (!g_FirstPerson.swinging()) g_FirstPerson.swing();   // keeps swinging while digging
                                if (g_Dig.seconds >= 0.0f && g_Dig.cooldown <= 0.0f) {
                                    g_Dig.progress = g_Dig.seconds <= 0.0f ? 1.0f
                                        : g_Dig.progress + deltaTime / g_Dig.seconds;
                                    g_Dig.particleTimer -= deltaTime;
                                    gamepad::dig(std::min(g_Dig.progress, 1.0f), g_Dig.seconds);   // controller: thumps + buzz (Gamepad.h)
                                    if (g_Dig.particleTimer <= 0.0f && g_Dig.progress < 1.0f) {
                                        g_Dig.particleTimer = 0.25f;
                                        playBlockSound(targetBlockId, "dig", glm::vec3(hitPos) + glm::vec3(0.5f), 0.5f);
                                    }
                                    // Minecraft: chips off the face being hit, every tick of digging
                                    static float chipOwed = 0.0f;
                                    chipOwed += deltaTime * 20.0f;
                                    for (; chipOwed >= 1.0f; chipOwed -= 1.0f) {
                                        particles.spawnDigParticles(glm::vec3(hitPos), glm::vec3(rayResult.faceNormal), targetBlockId,
                                                                    static_cast<float>(blockParticleLayer(targetBlockId)));
                                    }
                                    if (g_Dig.progress >= 1.0f) {
                                        survivalDig(hitPos, targetBlockId);
                                        g_Dig.active = false;
                                        g_Dig.progress = 0.0f;
                                        g_Dig.cooldown = g_Dig.seconds <= 0.05f ? g_DigDelayInstant : g_DigDelay;   // the short pause between blocks
                                    }
                                }
                            }
                        }
                    }
                }
                if (!digging) { g_Dig.active = false; g_Dig.progress = 0.0f; }

                // The offhand takes this right-click when the main hand has nothing to do with it (empty, or a tool / sword
                // / plain item that neither places nor has a use): a torch in the offhand while you hold a pickaxe. The two
                // stacks are swapped for the length of the click, so everything below (placing, item uses, mods' hooks,
                // the count going down) works on the offhand's item exactly as it does on the hand's, and swapped back at the end.
                bool offUse = false;
                const bool wasSwinging = g_FirstPerson.swinging();
                if (rightUse && !clickUsed && g_Hotbar->getOffhandBlockId() != 0) {
                    bool mainActs = false;
                    if (activeBlockId != 0) {
                        const BlockProperty& mp = BlockRegistry::getInstance().getBlock(activeBlockId);
                        mainActs = mp.placeable || multiblock::Registry::get().groupPlacedBy(activeBlockId) >= 0 ||
                                   g_ItemUseHandlers.count(activeItemName) || g_ItemReleaseHandlers.count(activeItemName) ||
                                   activeItemName.find("hoe") != std::string::npos || mp.toolType == "hoe";
                    }
                    if (!mainActs) {
                        g_Hotbar->swapOffhand();
                        offUse = true;
                        activeBlockId = g_Hotbar->getActiveBlockId();
                        activeItemName = activeBlockId != 0 ? BlockRegistry::getInstance().getBlock(activeBlockId).name : "air";
                    }
                }

                // Items with a use (engine.register_item_use) get the right-click first, even when
                // pointing at water or nothing at all
                bool itemUsed = false;
                if (rightUse && !clickUsed) {
                    const auto handler = g_ItemUseHandlers.find(activeItemName);
                    if (handler != g_ItemUseHandlers.end() && handler->second.valid()) {
                        sol::table pointed = lua.create_table();
                        const HotbarSlot held = g_Hotbar->getSlot(g_Hotbar->activeSlot);
                        pointed["item"] = activeItemName;
                        pointed["slot"] = g_Hotbar->activeSlot + 1;
                        pointed["count"] = held.count;
                        pointed["sneaking"] = sneaking;
                        pointed["repeat"] = rightRepeat;   // from holding the button, not a new click
                        pointed["repeat_click"] = rightRepeat;   // the same, usable as pointed.repeat_click ("repeat" is a Lua keyword)
                        pointed["player"] = lua.create_table_with("x", player.position.x, "y", player.position.y, "z", player.position.z);
                        if (rayResult.hit) {
                            const glm::ivec3 u(rayResult.blockPos);
                            const glm::ivec3 a = u + glm::ivec3(glm::round(glm::vec3(rayResult.faceNormal)));
                            const BlockId uid = world.getBlockAt(u);

                            pointed["under"] = lua.create_table_with("x", u.x, "y", u.y, "z", u.z,
                                "name", uid ? BlockRegistry::getInstance().getBlock(uid).name : std::string("air"));
                            pointed["above"] = lua.create_table_with("x", a.x, "y", a.y, "z", a.z);
                            pointed["point"] = lua.create_table_with("x", rayResult.hitPoint.x, "y", rayResult.hitPoint.y,
                                                                     "z", rayResult.hitPoint.z);   // where the ray met it
                        }
                        const FluidRayHit fluid = raycastFluid(rayOrigin, rayDir, 6.0f, world);
                        const bool fluidFirst = fluid.hit && (!rayResult.hit ||
                            glm::distance(glm::vec3(fluid.pos) + 0.5f, rayOrigin) <
                            glm::distance(glm::vec3(rayResult.blockPos) + 0.5f, rayOrigin));
                        if (fluidFirst) {
                            const BlockId fid = world.getBlockAt(fluid.pos);

                            const FluidCell fc = FluidRegistry::get().cell(fid, world.getMetadataAt(fluid.pos));
                            if (fc) {
                                pointed["fluid"] = lua.create_table_with("x", fluid.pos.x, "y", fluid.pos.y, "z", fluid.pos.z,
                                    "name", fc.fluid->name,                                   // "water", "lava"...
                                    "block", BlockRegistry::getInstance().getBlock(fid).name,
                                    "source", fc.source, "falling", fc.falling, "level", fc.level);
                            }
                        }
                        auto res = handler->second(pointed);
                        if (!res.valid()) {
                            sol::error err = res;
                            std::cerr << "[Mod] Item use for '" << activeItemName << "' failed: " << err.what() << std::endl;
                            itemUsed = true;
                        } else {
                            itemUsed = res.get_type() == sol::type::boolean && res.get<bool>();
                        }
                        if (itemUsed) g_FirstPerson.swing();
                        if (itemUsed) { const auto cost = itemcd::useCost().find(activeItemName); if (cost != itemcd::useCost().end()) itemcd::start(activeItemName, cost->second); }
                    }
                }

                if (rightUse && !clickUsed && rayResult.hit && !itemUsed) {
                    const glm::ivec3 hitPos(rayResult.blockPos.x, rayResult.blockPos.y, rayResult.blockPos.z);
                    BlockId targetBlockId = world.getBlockAt(hitPos);

                    if (targetBlockId != 0) {
                        const auto& targetProp = BlockRegistry::getInstance().getBlock(targetBlockId);
                        // A hoe (tool_type "hoe", or "hoe" in its name): on_use_hoe(x, y, z, block) ->
                        // true = it did something (tilled the ground). Otherwise the right-click
                        // carries on as usual (doors, workbenches... still open with a hoe in hand).
                        bool hoeUsed = false;
                        const BlockProperty& heldProp = BlockRegistry::getInstance().getBlock(g_Hotbar->getActiveBlockId());
                        if (activeItemName.find("hoe") != std::string::npos || heldProp.toolType == "hoe") {
                            sol::protected_function hoeFunc = lua["on_use_hoe"];
                            if (hoeFunc.valid()) {
                                auto r = hoeFunc(hitPos.x, hitPos.y, hitPos.z, targetProp.name);
                                if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_use_hoe: " << err.what() << std::endl; }
                                else hoeUsed = r.get_type() == sol::type::boolean && r.get<bool>();
                            }
                            if (hoeUsed) g_FirstPerson.swing();
                        }
                        if (!hoeUsed) {
                            if (g_ClientMods && !rightRepeat) g_ClientMods->rightClickBlock(hitPos.x, hitPos.y, hitPos.z, targetProp.name);
                            sol::protected_function clickFunc = lua["on_right_click_block"];
                            bool handled = false;
                            // the block's own on_rightclick(pos, node, clicker, itemstack, pointed) (BlockCallbacks.h); sneaking with
                            // something in hand places instead, 
                            if (!(sneaking && g_Hotbar->getActiveBlockId() != 0) && !rightRepeat)
                                handled = blockcb::onRightClick(lua, hitPos, targetProp.name, world.getMetadataAt(hitPos), playerName(), activeItemName,
                                                                hitPos + glm::ivec3(glm::round(glm::vec3(rayResult.faceNormal))));
                            if (!handled && clickFunc.valid()) {
                                // (x, y, z, block, held_item, sneaking, repeat): sneaking = place against it
                                // instead of using it; repeat = from holding the button
                                sol::protected_function_result res = clickFunc(hitPos.x, hitPos.y, hitPos.z, targetProp.name,
                                                                               activeItemName, sneaking, rightRepeat);
                                // (a hook that returns nothing means "not handled", never a crash)
                                if (res.valid()) handled = res.get_type() == sol::type::boolean && res.get<bool>();
                            }
                            if (handled) g_FirstPerson.swing();   // opened a door, a workbench...

                            if (!handled) {
                                BlockId selectedBlock = g_Hotbar->getActiveBlockId();

                                // Items (anything with an inventory picture: sticks, tools, buckets)
                                // are never put down as blocks
                                if (selectedBlock != 0 && !BlockRegistry::getInstance().getBlock(selectedBlock).placeable &&
                                    multiblock::Registry::get().groupPlacedBy(selectedBlock) < 0) {   // (a bed has a flat picture and is still placed)
                                    selectedBlock = 0;
                                }
                                // v43: the game mode decides what may be put down (adventure: only what the game listed)
                                if (selectedBlock != 0 && !gamemodes::mayPlace(gamemodes::localMode(), BlockRegistry::getInstance().getBlock(selectedBlock).name)) selectedBlock = 0;
                                // the held block's on_place(itemstack, placer, pointed): true = it placed it itself
                                if (selectedBlock != 0 && blockcb::onPlace(lua, BlockRegistry::getInstance().getBlock(selectedBlock).name, playerName(),
                                        hitPos, hitPos + glm::ivec3(glm::round(glm::vec3(rayResult.faceNormal))))) {
                                    g_FirstPerson.swing();
                                    selectedBlock = 0;
                                }
                                if (selectedBlock != 0) {
                                    bool replaceTarget = false;
                                    if (targetProp.name == "short_grass" || targetProp.name == "flower_red" || targetProp.pattern == "plantlike" || targetProp.name.find("farmland") != std::string::npos) {
                                        replaceTarget = true;
                                    }
                                    {   // a single layer (snow) gives way to whatever is put there - unless it's another layer of the same
                                        const glm::ivec3 hc(rayResult.blockPos);
                                        if (shape::isLayers(targetProp) && targetProp.layersSoft && world.getBlockAt(hc) != selectedBlock &&
                                            shape::layerCount(targetProp, world.getMetadataAt(hc)) == 1) replaceTarget = true;
                                    }
                                    // Work in whole-block (integer) coordinates for both cases so the
                                    // ternary isn't mixing glm::ivec3 and glm::vec3.
                                    const glm::ivec3 hitCell(rayResult.blockPos);
                                    const int farmlandLift = (targetProp.name.find("farmland") != std::string::npos) ? 1 : 0;
                                    glm::ivec3 cell = replaceTarget
                                        ? hitCell + glm::ivec3(0, farmlandLift, 0)
                                        : hitCell + glm::ivec3(glm::round(glm::vec3(rayResult.faceNormal)));

                                    // How it's turned / which half (BlockShape.h), from where the
                                    // player looks and the spot they clicked
                                    const BlockProperty& placeProp = BlockRegistry::getInstance().getBlock(selectedBlock);
                                    const glm::ivec3 clickN = rayResult.faceNormal;
                                    // the way the player looks, flat: 0 north, 1 east, 2 south, 3 west
                                    const int lookDir = std::fabs(rayDir.x) > std::fabs(rayDir.z)
                                        ? (rayDir.x > 0.0f ? 1 : 3) : (rayDir.z > 0.0f ? 2 : 0);
                                    // the upper half of a block's side was clicked
                                    const bool upperHalf = clickN.y < 0 ||
                                        (clickN.y == 0 && rayResult.hitPoint.y - std::floor(rayResult.hitPoint.y) > 0.5f);
                                    // A multi-part block (a bed, Multiblock.h): all its parts go down at once, facing the way the
                                    // player looks, or none do
                                    bool groupHandled = false;
                                    if (const int partGroup = multiblock::Registry::get().groupPlacedBy(selectedBlock); partGroup >= 0) {
                                        groupHandled = true;
                                        const multiblock::Group& pg = multiblock::Registry::get().group(partGroup);
                                        constexpr float kPW = 0.3f, kPH = 1.8f, kPE = 0.001f;
                                        bool onPlayer = false;
                                        for (size_t pi = 0; pi < pg.parts.size() && !onPlayer; ++pi) {
                                            const BlockProperty& pp = BlockRegistry::getInstance().getBlock(pg.parts[pi].id);
                                            if (!pp.isWalkable) continue;
                                            const glm::ivec3 pc = multiblock::partPos(pg, 0, cell, static_cast<int>(pi), lookDir);
                                            const float top = pc.y + (pp.hasSelectionBox && pp.collideBox ? pp.selMax.y : 1.0f);
                                            onPlayer = player.position.x - kPW < pc.x + 1 - kPE && player.position.x + kPW > pc.x + kPE &&
                                                       player.position.z - kPW < pc.z + 1 - kPE && player.position.z + kPW > pc.z + kPE &&
                                                       player.position.y < top - kPE && player.position.y + kPH > pc.y + kPE;
                                        }
                                        if (!onPlayer && multiblock::canPlace(world, pg, cell, lookDir, nullptr)) {
                                            multiblock::place(world, pg, cell, lookDir);
                                            g_FirstPerson.swing();
                                            gamepad::haptic("place");
                                            const std::string& placedName = BlockRegistry::getInstance().getBlock(selectedBlock).name;
                                            {
                                                sol::protected_function placedHook = lua["on_block_placed"];
                                                if (placedHook.valid()) {
                                                    auto r = placedHook(cell.x, cell.y, cell.z, placedName, playerName());
                                                    if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_block_placed: " << err.what() << std::endl; }
                                                }
                                            }
                                            blockcb::onPlaced(lua, cell, placedName, lookDir, playerName(), true);
                                            playBlockSound(selectedBlock, "place", glm::vec3(cell) + glm::vec3(0.5f));
                                            if (!g_Creative) {
                                                const int slot = g_Hotbar->activeSlot;
                                                const HotbarSlot held = g_Hotbar->getSlot(slot);
                                                const int left = held.count - 1;
                                                g_Hotbar->setSlot(slot, left > 0 ? held.blockId : 0, left > 0 ? left : 0);
                                            }
                                        }
                                    }
                                    if (!groupHandled) {
                                    uint8_t placeMeta = 0;
                                    bool mergeSlab = false;          // a second slab into the same cell: a double slab
                                    if (shape::isSlab(placeProp)) {
                                        auto halfAt = [&](const glm::ivec3& c, uint8_t& half) {
                                            if (world.getBlockAt(c) != selectedBlock) return false;
                                            half = world.getMetadataAt(c) & 3;
                                            return half != shape::kSlabDouble;
                                        };
                                        uint8_t half = 0;
                                        if (!replaceTarget && halfAt(hitCell, half) &&
                                            ((clickN.y > 0 && half == shape::kSlabBottom) || (clickN.y < 0 && half == shape::kSlabTop))) {
                                            cell = hitCell;                // clicked the open side of a slab
                                            mergeSlab = true;
                                        } else if (halfAt(cell, half)) {
                                            mergeSlab = true;              // into a cell that holds a slab already
                                        }
                                        placeMeta = mergeSlab ? shape::kSlabDouble
                                                  : (clickN.y > 0 ? shape::kSlabBottom : upperHalf ? shape::kSlabTop : shape::kSlabBottom);
                                    } else if (shape::isLayers(placeProp)) {
                                        // snow on snow: clicking the top of a layers block (or its cell) adds a layer
                                        auto layersAt = [&](const glm::ivec3& c, int& have) {
                                            if (world.getBlockAt(c) != selectedBlock) return false;
                                            have = shape::layerCount(placeProp, world.getMetadataAt(c));
                                            return have < placeProp.maxLayers;
                                        };
                                        int have = 0;
                                        if (!replaceTarget && clickN.y > 0 && layersAt(hitCell, have)) {
                                            cell = hitCell;
                                            mergeSlab = true;
                                            placeMeta = static_cast<uint8_t>(have);
                                        } else if (layersAt(cell, have)) {
                                            mergeSlab = true;
                                            placeMeta = static_cast<uint8_t>(have);
                                        }
                                    } else if (shape::isStairs(placeProp)) {
                                        placeMeta = static_cast<uint8_t>(lookDir | (upperHalf && clickN.y <= 0 ? shape::kStairUpsideDown : 0));
                                    } else if (placeProp.pattern == "mirror") {
                                        // on a wall: the front faces out of it; on a floor or
                                        // ceiling: toward the player (MirrorShape.h)
                                        placeMeta = static_cast<uint8_t>(clickN.y == 0 ? mirror::facingOf(clickN) : (lookDir + 2) & 3);
                                    } else if (placeProp.rotation == shape::kRotAxis) {
                                        placeMeta = clickN.x != 0 ? 1 : clickN.z != 0 ? 2 : 0;      // along the face it went on (upright if the face is unknown)
                                    } else if (placeProp.rotation == shape::kRotFacing) {
                                        placeMeta = static_cast<uint8_t>((lookDir + 2) & 3);         // its front toward the player
                                    } else if (placeProp.rotation == shape::kRotFacingAll) {
                                        placeMeta = rayDir.y < -0.75f ? 4 : rayDir.y > 0.75f ? 5 : static_cast<uint8_t>((lookDir + 2) & 3);
                                    }

                                    // Don't place a solid block where the player is standing (or jumping).
                                    // Player box: 0.6 wide, 1.8 tall, feet at player.position.
                                    constexpr float kHalfWidth = 0.3f;
                                    constexpr float kHeight    = 1.8f;
                                    constexpr float kEps       = 0.001f;   // touching is fine, overlapping isn't
                                    const glm::vec3 pMin(player.position.x - kHalfWidth, player.position.y, player.position.z - kHalfWidth);
                                    const glm::vec3 pMax(player.position.x + kHalfWidth, player.position.y + kHeight, player.position.z + kHalfWidth);
                                    const bool overlapsPlayer =
                                        pMin.x < cell.x + 1 - kEps && pMax.x > cell.x + kEps &&
                                        pMin.y < cell.y + 1 - kEps && pMax.y > cell.y + kEps &&
                                        pMin.z < cell.z + 1 - kEps && pMax.z > cell.z + kEps;
                                    const bool solid = BlockRegistry::getInstance().getBlock(selectedBlock).isWalkable;
                                    // Only into a free space: air, a fluid or a plant (never over a
                                    // door you reached past, or any other block)
                                    bool cellFree = replaceTarget || mergeSlab;
                                    if (!cellFree) {
                                        const BlockId existing = world.getBlockAt(cell);

                                        const auto& ep = BlockRegistry::getInstance().getBlock(existing);
                                        cellFree = existing == 0 || FluidRegistry::get().forBlock(existing) != nullptr
                                                || ep.pattern == "plantlike"
                                                || (shape::isLayers(ep) && ep.layersSoft && shape::layerCount(ep, world.getMetadataAt(cell)) == 1);
                                    }

                                    if (cellFree && !(solid && overlapsPlayer && !mergeSlab)) {
                                        // Into a water source: slabs and stairs hold it (waterlogged)
                                        if (!mergeSlab && shape::canWaterlog(placeProp, placeMeta)) {
                                            const FluidCell wc = FluidRegistry::get().cell(world.getBlockAt(cell), world.getMetadataAt(cell));
                                            if (wc && wc.source && wc.fluid->name == "water") placeMeta |= shape::kWaterlogged;
                                        }
                                        // Always with its own meta: setBlockAt keeps what the cell held before, so a log put where a lying
                                        // log was dug (the air kept its meta) came out lying too
                                        world.setBlockWithMetaAt(cell, selectedBlock, placeMeta);
                                        recordPlacedModelBlock(cell, placeMeta, placeProp);
                                        g_FirstPerson.swing();
                                        gamepad::haptic("place");
                                        // on_block_placed(x, y, z, block): a player put a block down
                                        {
                                            sol::protected_function placedHook = lua["on_block_placed"];
                                            if (placedHook.valid()) {
                                                auto r = placedHook(cell.x, cell.y, cell.z,
                                                                    BlockRegistry::getInstance().getBlock(selectedBlock).name,
                                                                    playerName());
                                                if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_block_placed: " << err.what() << std::endl; }
                                            }
                                        }
                                        blockcb::onPlaced(lua, cell, BlockRegistry::getInstance().getBlock(selectedBlock).name, placeMeta, playerName(), true);
                                        playBlockSound(selectedBlock, "place", glm::vec3(cell) + glm::vec3(0.5f));
                                        // Survival: placing uses one from the stack
                                        if (!g_Creative) {
                                            const int slot = g_Hotbar->activeSlot;
                                            const HotbarSlot held = g_Hotbar->getSlot(slot);
                                            const int left = held.count - 1;
                                            g_Hotbar->setSlot(slot, left > 0 ? held.blockId : 0, left > 0 ? left : 0);
                                        }
                                    }
                                    }   // !groupHandled
                                }
                            }
                        }
                    }
                }
                // the offhand's click is over: its stack goes back, and the swing it caused is the offhand's
                if (offUse) {
                    g_Hotbar->swapOffhand();
                    if (g_FirstPerson.swinging() && !wasSwinging) { g_FirstPerson.stopSwing(); g_FirstPersonOff.swing(); }
                }
            }
            leftMousePressedLast = leftPress;
            rightMousePressedLast = rightPress;

            // The chosen shader pack: its copy of the world shader, and the lighting it needs (the saved setting stays)
            {
                syncShaderPack();
                shaderProgram = g_ShaderPacks.worldProgram() ? g_ShaderPacks.worldProgram() : engineWorldProgram;
                static int packLighting = 0;
                const int want = g_ShaderPacks.lightingWanted();
                if (want || packLighting) {
                    g_LightQuality = std::clamp(std::max(settingInt("light_quality", 0), want), 0, g_GpuCaps.maxLightQuality);
                    packLighting = want;
                }
                g_ShaderPacks.worldFrame(glm::clamp(g_LightingSystem->weatherRainIntensity, 0.0f, 1.0f));
            }
            float aspectRatio = static_cast<float>(width) / static_cast<float>(height);
            glm::mat4 proj = glm::perspective(glm::radians(g_FieldOfView), aspectRatio, 0.1f, 500.0f);
            glm::mat4 view = player.getViewMatrix();
            g_CameraEase *= std::exp(-10.0f * std::min(deltaTime, 0.1f));
            if (g_Client.active() && glm::length(g_CameraEase) > 0.001f) view = view * glm::translate(glm::mat4(1.0f), -g_CameraEase);
            // View bobbing (like Minecraft): the whole camera sways with the steps, not only the hand. The pick ray and
            // the player's real position are untouched: only what is drawn moves.
            g_FirstPerson.bobEnabled = settingInt("view_bobbing", 1) != 0;
            g_AutoJumpOn = gameAutoJump() >= 0 && settingInt("auto_jump", gameAutoJump()) != 0;
            renderprof::hitch::mark("play_input_phys");
            if (!g_ThirdPerson && g_CurrentGameState == GameState::PLAYING && !g_Paused && g_FirstPerson.bobEnabled)
                view = g_FirstPerson.cameraBob() * view;

            // Third-person camera (F5): behind the player (or in front, looking back at them), pulled
            // in so it never goes through blocks
            renderprof::hitch::mark("camera");
            // (Vulkan only: OpenGL timer queries cannot nest with the per-pass ones)
            static renderprof::GpuTimer frameGpuTimer;
            const bool frameGpuOn = renderprof::enabled() && rhi::vulkan();
            if (frameGpuOn) frameGpuTimer.begin();
            if (g_ThirdPerson && g_CurrentGameState == GameState::PLAYING) {
                const glm::vec3 eye = player.eyePosition();
                const glm::vec3 front = glm::normalize(glm::vec3(
                    cos(glm::radians(player.yaw)) * cos(glm::radians(player.pitch)),
                    sin(glm::radians(player.pitch)),
                    sin(glm::radians(player.yaw)) * cos(glm::radians(player.pitch))));

                // eye -> camera. In front the pitch is mirrored: looking down lifts the camera
                // above the player (instead of into the ground under them)
                const glm::vec3 away = g_ThirdPersonFront ? glm::vec3(front.x, -front.y, front.z) : -front;
                float dist = 4.0f;
                for (float d = 0.25f; d <= 4.0f; d += 0.25f) {
                    const glm::vec3 p = eye + away * d;
                    const BlockId id = world.getBlockAt(glm::ivec3(static_cast<int>(std::floor(p.x)),

                                                                   static_cast<int>(std::floor(p.y)),
                                                                   static_cast<int>(std::floor(p.z))));
                    if (id != 0 && BlockRegistry::getInstance().getBlock(id).isWalkable) {
                        dist = std::max(0.3f, d - 0.3f);
                        break;
                    }
                }
                view = glm::lookAt(eye + away * dist, eye, glm::vec3(0.0f, 1.0f, 0.0f));
            }

            // v43: the camera director (CameraDirector.h): cutscene shots, orbits, a free camera, shakes. It gets the player's own camera
            // and may replace it; while it runs the player's controls can be locked (the mouse then steers a free camera instead).
            {
                static float prevYaw = player.yaw, prevPitch = player.pitch;
                static bool forcedThirdPerson = false, forcedHudHidden = false;
                camera::Director& dir = camera::director();
                camera::Input camIn;
                const bool camPlaying = g_CurrentGameState == GameState::PLAYING;
                if (camPlaying && dir.inputLocked()) {
                    camIn.lookX = camera::wrap180(player.yaw - prevYaw);
                    camIn.lookY = player.pitch - prevPitch;
                    player.yaw = prevYaw; player.pitch = prevPitch;
                }
                if (camPlaying && dir.mode() == camera::Mode::Free && !g_Paused && !g_LuaInventoryOpen) {
                    camIn.forward = (isActionDown(window, "forward") ? 1.0f : 0.0f) - (isActionDown(window, "back") ? 1.0f : 0.0f);
                    camIn.right = (isActionDown(window, "right") ? 1.0f : 0.0f) - (isActionDown(window, "left") ? 1.0f : 0.0f);
                    camIn.up = (isActionDown(window, "jump") ? 1.0f : 0.0f) - (isActionDown(window, "sneak") ? 1.0f : 0.0f);
                    camIn.fast = isActionDown(window, "sprint");
                }
                camera::Pose basePose;
                basePose.pos = player.eyePosition(); basePose.yaw = player.yaw; basePose.pitch = player.pitch; basePose.fov = g_FieldOfView;
                const camera::Result camRes = camPlaying ? dir.update(g_Paused ? 0.0f : deltaTime, basePose, camIn) : camera::Result();
                prevYaw = player.yaw; prevPitch = player.pitch;
                if (camRes.active) {
                    view = camera::viewMatrix(camRes.pose);
                    proj = glm::perspective(glm::radians(camRes.pose.fov), aspectRatio, 0.1f, 500.0f);
                }
                const bool wantBody = camRes.active && camRes.detached && !camRes.hideBody;     // the player's body shows, as in third person
                if (wantBody && !g_ThirdPerson) { g_ThirdPerson = true; forcedThirdPerson = true; }
                else if (!wantBody && forcedThirdPerson) { g_ThirdPerson = false; forcedThirdPerson = false; }
                if (camRes.hideHud && !g_HudHidden) { g_HudHidden = true; forcedHudHidden = true; }
                else if (!camRes.hideHud && forcedHudHidden) { g_HudHidden = false; forcedHudHidden = false; }
            }

            // The dimension's sky (Dimensions.h): a fixed time of day, and how the sky looks -
            // "overworld" (sun, moon, stars, clouds), "nether" (only fog), "end" (a dark sky)
            const DimensionType& dimType = world.dimensionType();
            {
                static bool fixedApplied = false;
                if (dimType.fixedTime >= 0.0) {
                    g_LightingSystem->customTimeOfDay = static_cast<float>(dimType.fixedTime);
                    fixedApplied = true;
                } else if (fixedApplied) {
                    g_LightingSystem->customTimeOfDay = -1.0f;   // back to the world's clock
                    fixedApplied = false;
                }
            }
            const bool normalSky = dimType.effects == "overworld";
            glm::vec3 sunDir = g_LightingSystem->getSunDirection();
            int moonPhase = g_LightingSystem->getMoonPhase();

            const glm::vec3 eyePos = camera::director().active() ? camera::director().lastPose().pos : player.eyePosition();   // v43: fog, water and light follow the camera
            const float waterDepth = (g_CurrentGameState == GameState::PLAYING)
                ? underwaterDepth(world, eyePos)
                : -1.0f;
            const bool submerged = waterDepth >= 0.0f;

            {
                const float target   = submerged ? 1.0f : 0.0f;
                const float seconds = submerged ? g_Underwater.fadeInSeconds : g_Underwater.fadeOutSeconds;
                const float step    = deltaTime / glm::max(seconds, 0.01f);
                if (g_UnderwaterBlend < target) g_UnderwaterBlend = glm::min(g_UnderwaterBlend + step, target);
                else                            g_UnderwaterBlend = glm::max(g_UnderwaterBlend - step, target);
            }
            const float blend      = g_UnderwaterBlend;
            // (what a dimension draws overhead: its sky, sun, moon - each can be off)
            // (under water too: the sky is what's seen through the water's surface overhead)
            // (a full-strength veil closer than the sky is far hides the sky as well)
            const bool  veiled = g_FogVeil.on && g_CurrentGameState == GameState::PLAYING;
            const bool  skyHidden = !(dimType.showSky || dimType.showSun || dimType.showMoon)
                                    || (veiled && g_FogVeil.strength >= 0.99f && g_FogVeil.end < 48.0f);

            const WaterColors water = (blend > 0.0f)
                ? queryWaterColors(lua, eyePos)
                : (g_Underwater.colorsFromLua ? WaterColors{ g_Underwater.shallowColor, g_Underwater.deepColor } : waterBlockColors());
            const float depthT = submerged
                ? glm::clamp(waterDepth / g_Underwater.fullDepth, 0.0f, 1.0f)
                : 0.0f;
            const glm::vec3 underwaterFog = glm::mix(water.shallow, water.deep, depthT);
            const float underwaterVis = glm::mix(g_Underwater.shallowVisibility, g_Underwater.deepVisibility, depthT);

            // The water's own colour on everything, near or far (brightened so it tints rather than
            // darkens; a little white kept so colours stay readable)
            const glm::vec3 fogHue = underwaterFog / glm::max(glm::max(underwaterFog.r, underwaterFog.g),
                                                              glm::max(underwaterFog.b, 0.001f));
            const glm::vec3 underwaterTint = glm::mix(glm::vec3(0.85f, 0.95f, 1.0f), fogHue, 0.75f);
            const float tintAmount = blend * g_Underwater.tintStrength;

            const glm::vec3 skyClear = normalSky ? glm::vec3(0.5f, 0.8f, 0.95f)
                                     : (dimType.effects == "end" ? dimType.skyColor : dimType.fogColor);
            const glm::vec3 clearCol = glm::mix(veiled ? glm::mix(skyClear, g_FogVeil.color, g_FogVeil.strength) : skyClear, underwaterFog, blend);
            rhi::clear(true, true, clearCol.r, clearCol.g, clearCol.b, 1.0f);

            if (g_CurrentGameState == GameState::PLAYING) {
                glm::vec3 aboveFog         = normalSky ? fogColorForSun(g_Fog, sunDir.y) : dimType.fogColor;
                const float loadedEdge     = g_WorldInstance->renderDistanceBlocks() * g_PerfDrawScale;   // (Auto Performance may draw less)
                FogSettings fogNow = g_Fog;   // (a relative range, fog.set_relative, is worked out from the live render distance)
                if (fogNow.relEnd > 0.0f) { fogNow.end = loadedEdge * fogNow.relEnd; fogNow.start = loadedEdge * fogNow.relStart; }
                float aboveEnd             = glm::min(effectiveFogEnd(fogNow, g_LightingSystem->weatherRainIntensity), loadedEdge - 8.0f);
                float aboveStart           = effectiveFogStart(fogNow, aboveEnd);
                if (veiled) {
                    aboveFog   = glm::mix(aboveFog, g_FogVeil.color, g_FogVeil.strength);
                    if (g_Fog.enabled) { aboveEnd = glm::min(aboveEnd, g_FogVeil.end); aboveStart = glm::min(aboveStart, g_FogVeil.start); }
                    else               { aboveEnd = g_FogVeil.end; aboveStart = g_FogVeil.start; }
                }

                const glm::vec3 fogCol     = glm::mix(aboveFog, underwaterFog, blend);
                const float     fogStart   = glm::mix(aboveStart, underwaterVis * g_Underwater.fogStartFraction, blend);
                const float     fogEnd     = glm::mix(aboveEnd, underwaterVis, blend);
                const float     fogDensity = g_Fog.density;
                const bool fogExp = g_Fog.exponential && blend <= 0.0f && !veiled;
                const bool fogOn  = g_Fog.enabled || blend > 0.0f || veiled;

                if (!skyHidden) {
                    g_Skybox->sunDirection = sunDir;
                    g_Skybox->brightness = g_LightQuality > 0 ? 0.86f : 1.0f;
                    g_Skybox->sunHalo = g_LightQuality > 0 ? 1.0f : 0.0f;
                    g_Skybox->aurora = g_Aurora.current;
                    g_Skybox->auroraLow = g_Aurora.low;
                    g_Skybox->auroraHigh = g_Aurora.high;
                    g_Skybox->auroraSpeed = g_Aurora.speed;
                    g_Skybox->auroraSize = g_Aurora.size;
                    g_Skybox->auroraDirection = g_Aurora.direction;
                    g_Skybox->auroraNightOnly = g_Aurora.nightOnly;
                    g_Skybox->auroraPixels = g_Aurora.pixels;
                    g_Skybox->auroraHaze = g_Aurora.haze;
                    g_Skybox->time = static_cast<float>(std::fmod(glfwGetTime(), 100000.0));
                    // (bad weather hides the sun, moon and stars: then the grey goes on the sky first, and they are
                    // added over it as faintly as they show)
                    const float celestial = dimType.showWeather ? g_Weather.celestial() : 1.0f;
                    const float starsWere = g_Skybox->starBrightness;
                    g_Skybox->starBrightness *= celestial;
                    if (dimType.showSky) g_Skybox->render(view, proj, sunDir.y);
                    g_Skybox->starBrightness = starsWere;
                    if (celestial < 1.0f) {
                        g_Weather.drawSkyTint();
                        rhi::setBlendConstant(0.0f, 0.0f, 0.0f, celestial);
                        rhi::setBlend(rhi::Blend::ConstAlphaAdd);
                        rhi::setDepthTest(false);
                    }

                    rhi::setDepthWrite(false);
                    rhi::useProgram(sunProgram);

                    glm::vec3 sunWorldPos = player.position + (sunDir * 80.0f);
                    glm::mat4 sunModel = glm::translate(glm::mat4(1.0f), sunWorldPos);
                    sunModel[0][0] = view[0][0]; sunModel[0][1] = view[1][0]; sunModel[0][2] = view[2][0];
                    sunModel[1][0] = view[0][1]; sunModel[1][1] = view[1][1]; sunModel[1][2] = view[2][1];
                    sunModel[2][0] = view[0][2]; sunModel[2][1] = view[1][2]; sunModel[2][2] = view[2][2];
                    rhi::ProgramView(sunProgram).setMat4("projection", glm::value_ptr(proj));
                    rhi::ProgramView(sunProgram).setMat4("view", glm::value_ptr(view));
                    rhi::ProgramView(sunProgram).setMat4("model", glm::value_ptr(sunModel));

                    if (g_LightingSystem->sunTextureID != 0) {
                        rhi::bindNativeTexture(0, g_LightingSystem->sunTextureID);
                        rhi::ProgramView(sunProgram).setInt("u_Texture", 0);
                        rhi::ProgramView(sunProgram).setInt("u_HasTexture", 1);
                    } else {
                        rhi::ProgramView(sunProgram).setInt("u_HasTexture", 0);
                    }

                    if (dimType.showSun && celestial > 0.0f) sunQuad.drawIndexedTriangles(6);

                    glm::vec3 moonDir = -sunDir;
                    glm::vec3 moonWorldPos = player.position + (moonDir * 80.0f);
                    glm::mat4 moonModel = glm::translate(glm::mat4(1.0f), moonWorldPos);
                    moonModel[0][0] = view[0][0]; moonModel[0][1] = view[1][0]; moonModel[0][2] = view[2][0];
                    moonModel[1][0] = view[0][1]; moonModel[1][1] = view[1][1]; moonModel[1][2] = view[2][1];
                    moonModel[2][0] = view[0][2]; moonModel[2][1] = view[1][2]; moonModel[2][2] = view[2][2];
                    {   const float ms = glm::clamp(g_LightingSystem->moonScale, 0.2f, 8.0f);
                        for (int c = 0; c < 3; ++c) for (int r = 0; r < 3; ++r) moonModel[c][r] *= ms; }
                    rhi::ProgramView(sunProgram).setMat4("model", glm::value_ptr(moonModel));

                    GLuint activeMoonTex = g_LightingSystem->moonTextureIDs[moonPhase] != 0
                        ? g_LightingSystem->moonTextureIDs[moonPhase]
                        : g_LightingSystem->moonTextureIDs[0];
                    if (activeMoonTex != 0) {
                        rhi::bindNativeTexture(0, activeMoonTex);
                        rhi::ProgramView(sunProgram).setInt("u_Texture", 0);
                        rhi::ProgramView(sunProgram).setInt("u_HasTexture", 1);
                    } else {
                        rhi::ProgramView(sunProgram).setInt("u_HasTexture", 0);
                    }
                    if (dimType.showMoon && celestial > 0.0f) sunQuad.drawIndexedTriangles(6);
                    rhi::setDepthWrite(true);

                    // Weather: greys/darkens the sky, sun and moon (sky.set_sky_tint)
                    if (celestial < 1.0f) {
                        rhi::setBlend(rhi::Blend::Alpha);
                        rhi::setDepthTest(true);
                    } else if (dimType.showWeather) g_Weather.drawSkyTint();
                }

                rhi::useProgram(shaderProgram);
                rhi::bindNativeTextureArray(0, g_TextureArrayID);
                useBlockPages(rhi::ProgramView(shaderProgram));
                rhi::ProgramView(shaderProgram).setInt("textureArray", 0);
                rhi::ProgramView(shaderProgram).setVec3("u_SunDir", sunDir.x, sunDir.y, sunDir.z);
                rhi::ProgramView(shaderProgram).setFloat("u_Time", static_cast<float>(glfwGetTime()));
                rhi::ProgramView(shaderProgram).setMat4("projection", glm::value_ptr(proj));
                rhi::ProgramView(shaderProgram).setMat4("view", glm::value_ptr(view));

                rhi::ProgramView(shaderProgram).setInt("u_FogEnabled", fogOn ? 1 : 0);
                rhi::ProgramView(shaderProgram).setInt("u_FogExp", fogExp ? 1 : 0);
                rhi::ProgramView(shaderProgram).setFloat("u_FogStart", fogStart);
                rhi::ProgramView(shaderProgram).setFloat("u_FogEnd", fogEnd);
                rhi::ProgramView(shaderProgram).setFloat("u_FogDensity", fogDensity);
                rhi::ProgramView(shaderProgram).setVec3("u_FogColor", fogCol.r, fogCol.g, fogCol.b);
                // Fog takes the sky's colour behind it (where there's a normal sky, not under
                // water; rain greys it)
                {
                    const float rain = glm::clamp(g_LightingSystem->weatherRainIntensity, 0.0f, 1.0f);
                    // (in bad weather too: the weather's tint below greys both alike)
                    (void)rain;
                    // (a veil takes the fog away from the sky's colours towards its own, by its strength)
                    const float skyFog = (normalSky && dimType.showSky && blend <= 0.0f)
                                         ? (veiled ? 1.0f - g_FogVeil.strength : 1.0f) : 0.0f;
                    rhi::ProgramView(shaderProgram).setFloat("u_SkyFog", skyFog);
                    rhi::ProgramView(shaderProgram).setFloat("u_SkyBrightness", g_LightQuality > 0 ? 0.86f : 1.0f);
                    rhi::ProgramView(shaderProgram).setFloat("u_SkyHalo", g_LightQuality > 0 ? 1.0f : 0.0f);
                    setSkyLookUniforms(rhi::ProgramView(shaderProgram));
                    // An aurora's glow on the land (night only, unless it's set to show by day; none
                    // where the dimension draws no sky): mostly its low colour, a little of the high
                    {
                        const float night = g_Aurora.nightOnly ? glm::clamp((-sunDir.y + 0.05f) * 4.0f, 0.0f, 1.0f) : 1.0f;
                        const float amount = (dimType.showSky ? 1.0f : 0.0f) * g_Aurora.current * g_Aurora.light * night * 0.09f;
                        const glm::vec3 glow = (g_Aurora.low * 0.75f + g_Aurora.high * 0.25f) * amount;
                        rhi::ProgramView(shaderProgram).setVec3("u_AuroraLight", glow.r, glow.g, glow.b);
                    }
                    {
                        const glm::vec4 tint = (normalSky && dimType.showWeather && blend <= 0.0f) ? g_Weather.drawnSkyTint() : glm::vec4(0.0f);
                        rhi::ProgramView(shaderProgram).setVec4("u_WeatherTint", tint.r, tint.g, tint.b, glm::clamp(tint.a, 0.0f, 1.0f));
                    }
                    rhi::ProgramView(shaderProgram).setFloat("u_CamWaterDepth", submerged ? waterDepth : 0.0f);
                }
                rhi::ProgramView(shaderProgram).setVec3("u_UnderwaterTint", underwaterTint.r, underwaterTint.g, underwaterTint.b);
                rhi::ProgramView(shaderProgram).setFloat("u_UnderwaterAmount", tintAmount);
                rhi::ProgramView(shaderProgram).setFloat("u_WeatherLight", g_Weather.worldLight());

                // Moving lights: the item in the player's hand, then lights added by mods (sky.add_light)
                g_HeldLight.update(world);
                std::vector<PointLight> pointLights;
                for (const PointLight& pl : g_LightingSystem->getPointLights()) {
                    if (pl.active && pointLights.size() < 16) pointLights.push_back(pl);
                }
                rhi::ProgramView(shaderProgram).setInt("u_NumPointLights", static_cast<int>(pointLights.size()));
                for (size_t i = 0; i < pointLights.size() && i < 16; ++i) {
                    std::string base = "u_PointLights[" + std::to_string(i) + "].";
                    rhi::ProgramView(shaderProgram).setVec3((base + "position").c_str(), pointLights[i].position.x, pointLights[i].position.y, pointLights[i].position.z);
                    rhi::ProgramView(shaderProgram).setVec3((base + "color").c_str(), pointLights[i].color.x, pointLights[i].color.y, pointLights[i].color.z);
                    rhi::ProgramView(shaderProgram).setFloat((base + "radius").c_str(), pointLights[i].radius);
                    rhi::ProgramView(shaderProgram).setFloat((base + "intensity").c_str(), pointLights[i].intensity);
                }

                rhi::setDepthTest(true);
                rhi::setBlend(rhi::Blend::Alpha);
                rhi::ProgramView(shaderProgram).setInt("u_Unlit", 0);
                rhi::ProgramView(shaderProgram).setInt("u_IsGUI", 0);

                // Another dimension (the server sent us, or we went ourselves): its chunks, not the
                // old ones' meshes; on_dimension_change(to, from) for this game's mods
                {
                    static std::string lastDim;
                    glm::vec3 to;
                    if (g_Client.takeDimensionChange(to)) {
                        player.position = to;
                        player.velocity = glm::vec3(0.0f);
                        g_Dig = DigState{};
                        dims::currentRef() = g_Client.dimension();
                        g_DimensionSwitched = true;
                    }
                    if (g_DimensionSwitched) {
                        g_DimensionSwitched = false;
                        worldRenderer.clear();
                        const std::string now = world.dimension();
                        if (now != lastDim) {
                            const std::string from = lastDim;
                            lastDim = now;
                            // Like Minecraft: a loading screen while the new dimension's chunks build (loading.lua draws it
                            // from the dimension's own look). The wait below ends it once the ground around the player is ready.
                            if (g_CurrentGameState == GameState::PLAYING && !g_Client.active()) {
                                g_LoadingTravel = true; g_LoadingDim = now; g_LoadingFromDim = from;
                                g_CurrentGameState = GameState::LOADING;
                                g_LoadStartTime = glfwGetTime();
                                g_LoadingProgress = 0.0f;
                                g_SpawnPlaced = true;
                                glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
                            }
                            sol::protected_function hook = lua["on_dimension_change"];
                            if (hook.valid()) {
                                auto r = hook(now.empty() ? std::string(dims::kOverworld) : now,
                                              from.empty() ? std::string(dims::kOverworld) : from);
                                if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_dimension_change: " << err.what() << std::endl; }
                            }
                        }
                    }
                    if (lastDim != world.dimension() && !g_DimensionSwitched) lastDim = world.dimension();
                }
                renderprof::hitch::mark("world_logic");
                worldRenderer.update(world, player.position);   // pick up changed chunks, mesh, upload
                renderprof::hitch::mark("chunk_upload");
                // The blocks around the camera for tracing light (VoxelVolume.h), and spotlights
                {
                    const glm::vec3 camWorld = glm::vec3(glm::inverse(view)[3]);
                    // (lighting quality Off: the volume isn't kept up to date and nothing is traced)
                    const auto meshed = worldRenderer.takeMeshedChunks();
                    if (g_LightQuality > 0) g_Voxels.update(world, camWorld, meshed, g_LightQuality > 0);
                    else if (!meshed.empty()) g_Voxels.clear();   // (filled again when it's turned back on)
                    g_Voxels.bind(rhi::ProgramView(shaderProgram), 3, g_LightQuality > 0);
                    rhi::ProgramView(shaderProgram).setInt("u_TraceSteps", g_LightQuality >= 2 ? 96 : 48);
                    rhi::ProgramView(shaderProgram).setInt("u_SunSteps", g_LightQuality >= 2 ? 80 : g_LightQuality == 1 ? 40 : 0);
                    rhi::ProgramView(shaderProgram).setFloat("u_ShadowFadeStart", g_LightQuality > 0 ? 92.0f : 44.0f);
                    rhi::ProgramView(shaderProgram).setFloat("u_ShadowFadeEnd", g_LightQuality > 0 ? 110.0f : 58.0f);
                    rhi::ProgramView(shaderProgram).setInt("u_Filmic", g_FilmicOn ? 1 : 0);
                    // (the reflection samplers live on their own units, even when unused: two
                    // sampler types may not share a unit)
                    rhi::ProgramView(shaderProgram).setInt("u_SceneColor", 5);
                    rhi::ProgramView(shaderProgram).setInt("u_SceneDepth", 6);
                    rhi::ProgramView(shaderProgram).setInt("u_SSR", 0);
                    // The moon's soft shadows: at night, with the moon up, by how full it is (phase 0
                    // full .. 4 new), weaker in rain; none where the dimension has no moon
                    {
                        const glm::vec3 sd = g_LightingSystem->getSunDirection();
                        const glm::vec3 md = g_LightingSystem->getMoonDirection();
                        const int phase = g_LightingSystem->getMoonPhase();
                        const float full = 1.0f - static_cast<float>(std::min(phase, 8 - phase)) / 4.0f;
                        const float night = 1.0f - glm::smoothstep(-0.05f, 0.05f, sd.y);
                        const float moonUp = glm::smoothstep(0.02f, 0.25f, md.y);
                        const float rain = glm::clamp(g_LightingSystem->weatherRainIntensity, 0.0f, 1.0f);
                        const float moonShadow = world.dimensionType().showMoon ? night * moonUp * full * (1.0f - 0.7f * rain) : 0.0f;
                        rhi::ProgramView(shaderProgram).setVec3("u_MoonDir", md.x, md.y, md.z);
                        rhi::ProgramView(shaderProgram).setFloat("u_MoonShadow", moonShadow);
                    }
                    g_Spotlights.tracing = g_LightQuality > 0;
                    g_Spotlights.beamSamples = g_LightQuality >= 2 ? 40 : 24;
                    g_Spotlights.beamTraceSteps = g_LightQuality >= 2 ? 48 : 0;
                    g_Spotlights.upload(rhi::ProgramView(shaderProgram), camWorld, static_cast<float>(glfwGetTime()));
                    rhi::ProgramView(shaderProgram).setVec3("u_CameraPos", camWorld.x, camWorld.y, camWorld.z);
                }
                // Block light: chunks use the light in their vertices; everything else drawn with
                // this shader afterwards (players, particles) uses the light where the camera is
                {
                    const uint16_t here = world.getLightAt(glm::ivec3(glm::floor(eyePos)));
                    rhi::ProgramView(shaderProgram).setVec4("u_FallbackLight", light::sky(here) / 15.0f,
                                light::red(here) / 15.0f, light::green(here) / 15.0f, light::blue(here) / 15.0f);
                    // (a dimension's ambient light: the darkest it gets there)
                    rhi::ProgramView(shaderProgram).setFloat("u_MinLight", std::max(g_LightSettings.minLight, world.dimensionType().ambientLight));
                    rhi::ProgramView(shaderProgram).setFloat("u_Brightness", g_LightSettings.effectiveBrightness());
                    rhi::ProgramView(shaderProgram).setFloat("u_Gamma", g_LightSettings.gammaLift());
                    rhi::ProgramView(shaderProgram).setFloat("u_BlockLightScale", g_LightSettings.blockLightScale);
                    rhi::ProgramView(shaderProgram).setInt("u_VoxelLight", 1);
                }
                // Solid blocks and plants now; water, glass and the like at the very end (after
                // mobs, items, players, particles), so whatever is in or behind the water is seen
                // through it rather than drawn over it
                // (Settings > Shaders > Waving: only the world's own blocks move, not held items or things in hand)
                rhi::ProgramView(shaderProgram).setFloat("u_WaveStrength", (g_WavingOn || g_ShaderPacks.wantsWaving()) ? 1.0f : 0.0f);
                worldRenderer.renderOpaque(rhi::ProgramView(shaderProgram), proj * view, eyePos);
                rhi::ProgramView(shaderProgram).setFloat("u_WaveStrength", 0.0f);

                // Text on signs (SignText.h), on the boards just drawn
                if (g_FontRenderer) {
                    static SignTextRenderer signText;
                    signText.draw(world, *g_FontRenderer, proj * view, eyePos,
                                  glm::clamp(sunDir.y * 2.0f + 0.5f, 0.15f, 1.0f));
                    rhi::useProgram(shaderProgram);
                    rhi::bindNativeTextureArray(0, g_TextureArrayID);
                    useBlockPages(rhi::ProgramView(shaderProgram));
                }

                // Falling blocks (sand, gravel): drawn where they are this frame, as the same
                // textured cube they are in the world, lit by the light where they are
                {
                    const auto falling = world.fallingBlocks();
                    if (!falling.empty()) {
                        static rhi::VertexBuffer fallBuf;
                        static std::vector<Vertex> verts;
                        const rhi::Uniform modelLoc = rhi::ProgramView(shaderProgram).find("model");
                        rhi::ProgramView(shaderProgram).setFloat("u_ChunkFade", 1.0f);
                        rhi::ProgramView(shaderProgram).setInt("u_Detached", 1);
                        rhi::setBlend(rhi::Blend::None);
                        for (const auto& fb : falling) {
                            const glm::ivec3 cell(static_cast<int>(std::floor(fb.pos.x)),
                                                  static_cast<int>(std::floor(fb.pos.y + 0.5f)),
                                                  static_cast<int>(std::floor(fb.pos.z)));
                            const uint16_t l = world.getLightAt(cell);
                            const float lv[4] = { light::sky(l) / 15.0f, light::red(l) / 15.0f,
                                                  light::green(l) / 15.0f, light::blue(l) / 15.0f };
                            ChunkMesh::buildSingleBlock(fb.id, lv, verts);
                            if (verts.empty()) continue;
                            ChunkMesh::uploadVertices(fallBuf, verts);
                            const glm::mat4 model = glm::translate(glm::mat4(1.0f), fb.pos);
                            modelLoc.setMat4(glm::value_ptr(model));
                            fallBuf.drawTriangles(0, static_cast<int>(verts.size()));
                        }
                        rhi::ProgramView(shaderProgram).setInt("u_Detached", 0);
                        rhi::setBlend(rhi::Blend::Alpha);
                    }
                }
                // Builds moving (world.move_region): meshed once, as the world draws its chunks, and
                // slid along to where they are this frame
                {
                    auto moving = world.movingRegions();
                    assembly::appendViews(world, moving);      // assemblies are drawn like builds that are moving
                    // the ones that have finished (or belong to a world we've left): their meshes go
                    for (auto it = g_MovingVisuals.begin(); it != g_MovingVisuals.end();) {
                        bool still = false;
                        for (const auto& m : moving) if (m.id == it->first && it->second.world == &world) still = true;
                        it = still ? std::next(it) : g_MovingVisuals.erase(it);
                    }
                    if (!moving.empty()) {
                        auto& breg = BlockRegistry::getInstance();
                        const rhi::Uniform modelLoc = rhi::ProgramView(shaderProgram).find("model");
                        rhi::ProgramView(shaderProgram).setFloat("u_ChunkFade", 1.0f);
                        rhi::ProgramView(shaderProgram).setInt("u_Detached", 1);
                        for (const auto& m : moving) {
                            MovingVisual& vis = g_MovingVisuals[m.id];
                            if (vis.world != &world) {
                                vis = MovingVisual{};
                                vis.world = &world;
                                const Region& r = *m.region;
                                const glm::ivec3 ls = r.size + glm::ivec3(2);          // the light box (one bigger all round)
                                auto lightAt = [&](int rx, int ry, int rz) -> uint16_t {
                                    if (rx < -1 || ry < -1 || rz < -1 || rx > r.size.x || ry > r.size.y || rz > r.size.z) return ChunkData::kFullSky;
                                    return (*m.light)[(static_cast<size_t>(rx + 1) * ls.y + (ry + 1)) * ls.z + (rz + 1)];
                                };
                                const int px = (r.size.x + CHUNK_WIDTH - 1) / CHUNK_WIDTH, pz = (r.size.z + CHUNK_WIDTH - 1) / CHUNK_WIDTH;
                                vis.pieces.resize(static_cast<size_t>(px) * pz);
                                for (int i = 0; i < px; ++i)
                                    for (int j = 0; j < pz; ++j) {
                                        auto& piece = vis.pieces[static_cast<size_t>(i) * pz + j];
                                        // the piece's own y 0..255 sits around the region, wherever in the world that is
                                        const int base = m.from.y - 8;
                                        piece.at = glm::ivec3(i * CHUNK_WIDTH, base, j * CHUNK_WIDTH);
                                        piece.data = std::make_unique<ChunkData>();
                                        ChunkData& d = *piece.data;
                                        d.enableLight();
                                        for (int lx = 0; lx < CHUNK_WIDTH; ++lx)
                                            for (int lz = 0; lz < CHUNK_WIDTH; ++lz) {
                                                const int rx = piece.at.x + lx, rz = piece.at.z + lz;
                                                for (int y = 0; y < CHUNK_HEIGHT; ++y) d.setLocalLight(lx, y, lz, lightAt(rx, y - 8, rz));
                                                // the biome colours where it started (grass stays its colour)
                                                if (const ChunkData* src = world.chunkData(World::ChunkCoord{
                                                        static_cast<int>(std::floor(static_cast<float>(m.from.x + rx) / CHUNK_WIDTH)),
                                                        static_cast<int>(std::floor(static_cast<float>(m.from.z + rz) / CHUNK_WIDTH)) })) {
                                                    const int sx = ((m.from.x + rx) % CHUNK_WIDTH + CHUNK_WIDTH) % CHUNK_WIDTH;
                                                    const int sz = ((m.from.z + rz) % CHUNK_WIDTH + CHUNK_WIDTH) % CHUNK_WIDTH;
                                                    for (int ch = 0; ch < ChunkData::kTintChannels; ++ch)
                                                        if (src->hasTint(ch)) d.setColumnTint(lx, lz, src->getColumnTint(sx, sz, ch), ch);
                                                }
                                                if (rx >= r.size.x || rz >= r.size.z) continue;
                                                for (int y = 0; y < r.size.y; ++y) {
                                                    const int wy = m.from.y + y - base;      // (the piece's own y)
                                                    if (wy < 0 || wy >= CHUNK_HEIGHT) continue;
                                                    const size_t idx = r.index(rx, y, rz);
                                                    if (r.ids[idx] != 0 && breg.getBlock(r.ids[idx]).id == r.ids[idx]) d.setBlockWithMeta(lx, wy, lz, r.ids[idx], r.metas[idx]);
                                                }
                                            }
                                    }
                                // linked to each other, so faces between them are left out as in the world
                                for (int i = 0; i < px; ++i)
                                    for (int j = 0; j < pz; ++j) {
                                        ChunkData& d = *vis.pieces[static_cast<size_t>(i) * pz + j].data;
                                        if (i + 1 < px) d.neighbors[0] = vis.pieces[static_cast<size_t>(i + 1) * pz + j].data.get();
                                        if (i > 0)      d.neighbors[1] = vis.pieces[static_cast<size_t>(i - 1) * pz + j].data.get();
                                        if (j + 1 < pz) d.neighbors[4] = vis.pieces[static_cast<size_t>(i) * pz + j + 1].data.get();
                                        if (j > 0)      d.neighbors[5] = vis.pieces[static_cast<size_t>(i) * pz + j - 1].data.get();
                                    }
                                for (auto& piece : vis.pieces) {
                                    piece.mesh = std::make_unique<ChunkMesh>();
                                    piece.mesh->generateMeshData(*piece.data);
                                    piece.mesh->uploadMesh();
                                }
                            }
                            // solid blocks, then see-through ones (glass, leaves, water) over them
                            for (int pass = 0; pass < 2; ++pass) {
                                if (pass == 0) { rhi::setBlend(rhi::Blend::None); rhi::setDepthWrite(true); }
                                else { rhi::setBlend(rhi::Blend::Alpha); rhi::setDepthWrite(false); }
                                for (const auto& piece : vis.pieces) {
                                    const glm::vec3 at = m.corner + glm::vec3(piece.at) - glm::vec3(0.0f, static_cast<float>(m.from.y), 0.0f);
                                    const glm::mat4 model = assembly::modelFor(m, piece.at);      // (slid; an assembly that is tipped is turned too)
                                    modelLoc.setMat4(glm::value_ptr(model));
                                    if (pass == 0) piece.mesh->drawOpaque();
                                    else { piece.mesh->drawLiquid(); piece.mesh->drawTransparent(); }
                                }
                            }
                        }
                        rhi::setDepthWrite(true);
                        rhi::setBlend(rhi::Blend::Alpha);
                        rhi::ProgramView(shaderProgram).setInt("u_Detached", 0);
                    }
                }

                // Ghosts (engine.set_ghost): see-through previews of a build, drawn in this game only
                drawGhosts(rhi::ProgramView(shaderProgram), world);

                // Entities this frame (ours or the server's), and dropped items: a small spinning,
                // bobbing copy of the block, or a flat picture for items and plants. Mobs whose
                // model isn't known here (a server-only mod) are a plain box the size of their hitbox.
                std::vector<EntityView> entityViews = currentEntityViews();
                {   // (Entity Distance: what is farther off than that is not drawn)
                    const glm::vec3 eye = glm::vec3(glm::inverse(view)[3]);
                    const float far2 = (96.0f * g_EntityDistance) * (96.0f * g_EntityDistance);
                    entityViews.erase(std::remove_if(entityViews.begin(), entityViews.end(), [&](const EntityView& v) {
                        const glm::vec3 d = v.pos - eye;
                        return glm::dot(d, d) > far2;
                    }), entityViews.end());
                }
                // Mobs drawn this frame, to draw again in a mirror (Mirrors.h)
                struct MirrorMob {
                    std::shared_ptr<AnimatedModel> model;
                    std::shared_ptr<ModelAnimation> anim;
                    float t;
                    glm::mat4 m;
                    glm::vec3 lit;
                    bool hurt;
                    std::vector<BoneTurn> bones;
                };
                std::vector<MirrorMob> mirrorMobs;
                {
                    static rhi::VertexBuffer itemBuf;
                    static std::vector<Vertex> verts;
                    const rhi::Uniform modelLoc = rhi::ProgramView(shaderProgram).find("model");
                    auto& breg = BlockRegistry::getInstance();
                    const float now = static_cast<float>(glfwGetTime());
                    const bool cullWas = rhi::cullEnabled();
                    bool any = false;
                    for (const EntityView& v : entityViews) {
                        const bool item = v.type == EntityManager::kItemType;
                        if (!item && g_EntityVisuals.count(v.type) && g_EntityVisuals[v.type].model) continue;
                        BlockId id = item ? breg.getBlockId(toolslua::itemName(v.item)) : breg.getBlockId("stone");
                        if (id == 0 && !item) id = 1;
                        if (id == 0) continue;
                        const glm::ivec3 cell(glm::floor(v.pos + glm::vec3(0.0f, 0.3f, 0.0f)));
                        const uint16_t l = world.getLightAt(cell);
                        const float lv[4] = { light::sky(l) / 15.0f, light::red(l) / 15.0f, light::green(l) / 15.0f, light::blue(l) / 15.0f };
                        const BlockProperty& bp = breg.getBlock(id);
                        // an item with its own model, or of a model block (a lectern, an anvil...), lies there as that model
                        if (item && (!bp.itemModelPath.empty() || (!bp.modelPath.empty() && bp.inventoryLayer < 0)) && modelitem::g_draw) {
                            const float bob = std::sin(now * 2.5f + static_cast<float>(v.id)) * 0.05f;
                            glm::mat4 unit = glm::translate(glm::mat4(1.0f), v.pos + glm::vec3(0.0f, 0.3f + bob, 0.0f));
                            unit = glm::rotate(unit, glm::radians(v.yaw + now * 60.0f), glm::vec3(0.0f, 1.0f, 0.0f));
                            unit = glm::scale(unit, glm::vec3(0.4f));
                            modelitem::g_light = modelLightAt(v.pos + glm::vec3(0.0f, 0.3f, 0.0f));
                            modelitem::beginIcon(id);
                            modelitem::g_inWorld = true;
                            const bool drawn = modelitem::g_draw(id, unit, view, proj);
                            modelitem::g_inWorld = false;
                            modelitem::g_light = glm::vec3(1.0f);
                            rhi::useProgram(shaderProgram);
                            if (any) { rhi::setBlend(rhi::Blend::None); rhi::setCull(false); }
                            if (drawn) continue;
                        }
                        const bool flat = item && (bp.inventoryLayer >= 0 || bp.pattern == "plantlike");
                        glm::mat4 model(1.0f);
                        if (flat) {
                            int layer = pictureLayerOf(bp);
                            bool tint = false;
                            if (layer < 0) for (int f : { 0, 2, 4, 1, 5, 3 }) if (layer < 0 && bp.faces[f].baseLayer >= 0) { layer = bp.faces[f].baseLayer; tint = bp.faces[f].tintBase; }
                            const glm::vec3 c = tint ? bp.defaultTint : glm::vec3(1.0f);
                            auto mk = [&](float x, float y, float u, float w, float shade) {
                                Vertex vx{};
                                vx.posX = x; vx.posY = y; vx.posZ = 0.0f;
                                vx.tintR = c.r; vx.tintG = c.g; vx.tintB = c.b;
                                vx.texCoordX = u; vx.texCoordY = w;
                                vx.baseLayer = static_cast<float>(layer); vx.overlayLayer = -1.0f;
                                vx.tintBase = tint ? 1.0f : 0.0f; vx.tintOverlay = 0.0f;
                                vx.faceShading = shade;
                                vx.lightSky = lv[0]; vx.lightR = lv[1]; vx.lightG = lv[2]; vx.lightB = lv[3];
                                return vx;
                            };
                            Vertex a = mk(-0.5f, 0.0f, 0, 1, 1.0f), b = mk(0.5f, 0.0f, 1, 1, 1.0f),
                                         cc = mk(0.5f, 1.0f, 1, 0, 1.0f), d = mk(-0.5f, 1.0f, 0, 0, 1.0f);
                            Vertex a2 = a, b2 = b, c2 = cc, d2 = d;
                            // the two sides a hair apart: on the same plane they fought over which
                            // one shows, and spinning items flickered
                            for (Vertex* vv : { &a, &b, &cc, &d }) vv->posZ = 0.01f;
                            for (Vertex* vv : { &a2, &b2, &c2, &d2 }) { vv->faceShading = 0.8f; vv->posZ = -0.01f; }
                            // 3D Items: as thick as one of its pixels - slices stacked through it, the
                            // ones inside darker, which is what its cut edges look like
                            const glm::vec3 toEye = v.pos - glm::vec3(glm::inverse(view)[3]);
                            if (g_Items3D && glm::dot(toEye, toEye) < 24.0f * 24.0f) {
                                const float half = 1.0f / 32.0f;
                                for (Vertex* vv : { &a, &b, &cc, &d }) vv->posZ = half;
                                for (Vertex* vv : { &a2, &b2, &c2, &d2 }) vv->posZ = -half;
                            }
                            verts = { a, b, cc, a, cc, d };
                            verts.insert(verts.end(), { b2, a2, d2, b2, d2, c2 });
                            if (a.posZ > 0.02f) {
                                const float half = a.posZ;
                                for (int s = 1; s < 10; ++s) {
                                    Vertex e = a, f = b, g = cc, h = d;
                                    for (Vertex* vv : { &e, &f, &g, &h }) { vv->posZ = -half + half * 2.0f * s / 10.0f; vv->faceShading = 0.62f; }
                                    verts.insert(verts.end(), { e, f, g, e, g, h });
                                }
                            }
                            const float bob = std::sin(now * 2.5f + static_cast<float>(v.id)) * 0.05f;
                            model = glm::translate(glm::mat4(1.0f), v.pos + glm::vec3(0.0f, 0.08f + bob, 0.0f));
                            model = glm::rotate(model, glm::radians(v.yaw + now * 60.0f), glm::vec3(0.0f, 1.0f, 0.0f));
                            model = glm::scale(model, glm::vec3(0.45f));
                        } else {
                            ChunkMesh::buildSingleBlock(id, lv, verts);
                            if (item) {
                                const float bob = std::sin(now * 2.5f + static_cast<float>(v.id)) * 0.05f;
                                model = glm::translate(glm::mat4(1.0f), v.pos + glm::vec3(0.0f, 0.1f + bob, 0.0f));
                                model = glm::rotate(model, glm::radians(v.yaw + now * 60.0f), glm::vec3(0.0f, 1.0f, 0.0f));
                                model = glm::scale(model, glm::vec3(0.25f));
                            } else {
                                model = glm::translate(glm::mat4(1.0f), v.pos);
                                model = glm::rotate(model, glm::radians(-v.yaw), glm::vec3(0.0f, 1.0f, 0.0f));
                                model = glm::scale(model, glm::vec3(v.width, v.height, v.width));
                            }
                            model = glm::translate(model, glm::vec3(-0.5f, 0.0f, -0.5f));
                        }
                        if (verts.empty()) continue;
                        if (!any) {
                            rhi::ProgramView(shaderProgram).setFloat("u_ChunkFade", 1.0f);
                            rhi::setBlend(rhi::Blend::None);
                            rhi::setCull(false);
                            any = true;
                        }
                        ChunkMesh::uploadVertices(itemBuf, verts);
                        modelLoc.setMat4(glm::value_ptr(model));
                        itemBuf.drawTriangles(0, static_cast<int>(verts.size()));
                        // two or more: a second one, a little apart (like Minecraft's stacks)
                        if (v.itemCount > 1 && item) {
                            const glm::mat4 second = glm::translate(glm::mat4(1.0f), glm::vec3(0.12f, 0.1f, 0.08f)) * model;
                            modelLoc.setMat4(glm::value_ptr(second));
                            itemBuf.drawTriangles(0, static_cast<int>(verts.size()));
                        }
                    }
                    if (any) {
                        rhi::setBlend(rhi::Blend::Alpha);
                        if (cullWas) rhi::setCull(true);
                    }
                }
                rhi::ProgramView(shaderProgram).setInt("u_VoxelLight", 0);

                // Other players (multiplayer)
                const net::PlayerMap& otherPlayers = playersHere();
                {   // Tell the server (and so everyone) what you look like: once each time you join or start hosting
                    static uint16_t s_skinSentTo = 0xFFFF;
                    static bool s_skinHosting = false;
                    static int s_skinRev = 0;
                    if (g_HasSkinNotice) {                                  // a skin dropped on the window: tell the mods
                        g_HasSkinNotice = false;
                        sol::protected_function cb = lua["on_skin_imported"];
                        if (cb.valid()) { auto r = cb(g_PendingSkinNotice.first, g_PendingSkinNotice.second); if (!r.valid()) { sol::error e = r; std::cerr << "[Lua] on_skin_imported: " << e.what() << std::endl; } }
                    }
                    if (s_skinRev != skins::revision()) { s_skinRev = skins::revision(); s_skinSentTo = 0xFFFF; s_skinHosting = false; }   // (a new pick: send it again)
                    {   // your own model wears it too (third person, first-person arm)
                        static int s_modelRev = -1;
                        static GLuint s_customTex = 0, s_origTex = 0, s_orig0 = 0;
                        static AnimatedModel* s_modelFor = nullptr;
                        sol::object mo = lua["g_PlayerModel"];
                        if (mo.is<std::shared_ptr<AnimatedModel>>()) {
                            auto pm = mo.as<std::shared_ptr<AnimatedModel>>();
                            if (pm && pm->loaded && (s_modelRev != skins::revision() || s_modelFor != pm.get())) {
                                if (s_modelFor != pm.get()) { s_modelFor = pm.get(); s_origTex = pm->texture; s_orig0 = pm->textures.empty() ? 0 : pm->textures[0].id; s_customTex = 0; }
                                s_modelRev = skins::revision();
                                if (s_customTex) { rhi::deleteNativeTexture(s_customTex); s_customTex = 0; }
                                const std::string png = localSkinPng(lua);
                                int w = 0, h = 0, n = 0;
                                stbi_set_flip_vertically_on_load(false);
                                unsigned char* px = png.empty() ? nullptr
                                    : stbi_load_from_memory(reinterpret_cast<const unsigned char*>(png.data()), static_cast<int>(png.size()), &w, &h, &n, 4);
                                if (px && w >= 8 && h >= 8 && w <= 256 && h <= 256) s_customTex = rhi::uploadNativeTextureRGBA8(0, w, h, px);
                                if (px) stbi_image_free(px);
                                const bool wears = s_customTex && (skins::hidden() || accessory::takesSkin(pm.get()));
                                pm->texture = wears ? s_customTex : s_origTex;
                                if (!pm->textures.empty()) pm->textures[0].id = wears ? s_customTex : s_orig0;
                            }
                        }
                    }
                    if (g_Client.state() == GameClient::State::Joined) {
                        if (s_skinSentTo != g_Client.playerId()) {
                            s_skinSentTo = g_Client.playerId();
                            const std::string png = localSkinPng(lua);
                            if (!png.empty()) g_Client.sendSkin(png);
                        }
                    } else s_skinSentTo = 0xFFFF;
                    if (g_Server.running()) {
                        if (!s_skinHosting) { s_skinHosting = true; g_Server.setHostSkin(localSkinPng(lua)); }
                    } else s_skinHosting = false;
                }
                {   // What you wear: told to the server (and so everyone) when it changes, and each time you join or start hosting
                    static uint16_t s_equipSentTo = 0xFFFF;
                    static uint32_t s_equipSentVersion = 0xFFFFFFFFu;
                    static bool s_equipHosting = false;
                    static uint32_t s_equipHostVersion = 0xFFFFFFFFu;
                    // what is worn, plus what is in the hand: "hand" = "item" or "item#tenths" while it is being drawn
                    static equip::Worn worn;
                    {
                        std::map<std::string, std::string> now = equip::local().slots;
                        const BlockId inHand = g_Hotbar ? g_Hotbar->getActiveBlockId() : 0;
                        if (inHand != 0) {
                            const BlockProperty& hp = BlockRegistry::getInstance().getBlock(inHand);
                            std::string hand = hp.name;
                            if (!hp.drawLayers.empty() && g_HeldPullSeconds > 0.02f && g_HeldPullItem == hp.name)
                                hand += "#" + std::to_string(1 + static_cast<int>(std::min(1.0f, g_HeldPullSeconds / std::max(0.05f, hp.drawTime)) * 9.0f));
                            if (g_FirstPerson.raised && equip::validTexture(hand + "!")) hand += "!";
                            if (!g_FirstPerson.look.empty() && equip::validTexture(hand + "~" + g_FirstPerson.look)) hand += "~" + g_FirstPerson.look;
                            if (equip::validTexture(hand)) now["hand"] = hand;
                        }
                        if (g_Hotbar && g_Hotbar->getOffhandBlockId() != 0) {      // ...and in the other one
                            std::string other = BlockRegistry::getInstance().getBlock(g_Hotbar->getOffhandBlockId()).name;
                            if (g_FirstPersonOff.raised) other += "!";
                            if (!g_FirstPersonOff.look.empty() && equip::validTexture(other + "~" + g_FirstPersonOff.look)) other += "~" + g_FirstPersonOff.look;
                            if (equip::validTexture(other)) now["offhand"] = other;
                        }
                        if (now != worn.slots) { worn.slots = now; ++worn.version; }
                    }
                    if (g_Client.state() == GameClient::State::Joined) {
                        if (s_equipSentTo != g_Client.playerId() || s_equipSentVersion != worn.version) {
                            s_equipSentTo = g_Client.playerId();
                            s_equipSentVersion = worn.version;
                            g_Client.sendEquipment(worn.slots);
                        }
                    } else { s_equipSentTo = 0xFFFF; s_equipSentVersion = 0xFFFFFFFFu; }
                    if (g_Server.running()) {
                        if (!s_equipHosting || s_equipHostVersion != worn.version) {
                            s_equipHosting = true; s_equipHostVersion = worn.version;
                            g_Server.setHostEquip(worn.slots);
                        }
                    } else { s_equipHosting = false; s_equipHostVersion = 0xFFFFFFFFu; }
                }
                // Other players: the game's player model with their skin (the coloured boxes only when the game has no player model).
                // The model is a second one (get_remote_player_model, the player mod's), so your own pose is never disturbed.
                std::shared_ptr<AnimatedModel> remotePm;
                if (!otherPlayers.empty()) {
                    try {
                        sol::protected_function get = lua["get_remote_player_model"];
                        if (get.valid()) {
                            auto r = get();
                            if (r.valid() && r.get_type() == sol::type::userdata) {
                                sol::object o = r.get<sol::object>();
                                if (o.is<std::shared_ptr<AnimatedModel>>()) remotePm = o.as<std::shared_ptr<AnimatedModel>>();
                            }
                        }
                    } catch (const std::exception&) {}
                    if (remotePm && !remotePm->loaded) remotePm.reset();
                }
                struct RemoteLook { glm::vec3 lastPos{0.0f}; double lastTime = 0.0; float speed = 0.0f, dt = 0.0f; uint32_t skinVersion = 0; GLuint tex = 0; };
                static std::unordered_map<uint16_t, RemoteLook> s_looks;
                bool inMirrorPass = false;
                auto drawRemotePlayers = [&](GLuint modelShader) {
                    sol::protected_function pose = lua["update_remote_player_animation"];
                    const double now = glfwGetTime();
                    const rhi::Uniform localLight = rhi::ProgramView(modelShader).find("u_LocalLight");
                    for (const auto& [id, pv] : otherPlayers) {
                        if (!pv.hasPosition) continue;
                        const accessory::Body* chosen = accessory::bodyOf(pv.equip);
                        const std::shared_ptr<AnimatedModel> theirs = chosen ? chosen->model : remotePm;
                        if (!theirs) continue;
                        RemoteLook& lk = s_looks[id];
                        const float since = lk.lastTime > 0.0 ? static_cast<float>(now - lk.lastTime) : 0.0f;
                        if (lk.lastTime == 0.0 || since > 0.004f) {          // (once a frame: the mirror pass comes back to this)
                            if (lk.lastTime > 0.0 && since < 1.0f) {
                                const glm::vec2 d(pv.position.x - lk.lastPos.x, pv.position.z - lk.lastPos.z);
                                lk.speed += (glm::length(d) / since - lk.speed) * std::min(1.0f, since * 8.0f);
                                lk.dt = since;
                            } else { lk.speed = 0.0f; lk.dt = 0.0f; }
                            lk.lastPos = pv.position;
                            lk.lastTime = now;
                        }
                        if (pv.skinVersion != lk.skinVersion) {                // a new skin: make its picture
                            if (lk.tex) rhi::deleteNativeTexture(lk.tex);
                            lk.skinVersion = pv.skinVersion;
                            int w = 0, h = 0, n = 0;
                            stbi_set_flip_vertically_on_load(false);
                            unsigned char* px = pv.skin.empty() ? nullptr
                                : stbi_load_from_memory(reinterpret_cast<const unsigned char*>(pv.skin.data()), static_cast<int>(pv.skin.size()), &w, &h, &n, 4);
                            if (px && w >= 8 && h >= 8 && w <= 256 && h <= 256) {
                                lk.tex = rhi::uploadNativeTextureRGBA8(0, w, h, px);
                            }
                            if (px) stbi_image_free(px);
                        }
                        theirs->resetPose();
                        sol::table info = lua.create_table();
                        info["speed"] = lk.speed; info["dt"] = lk.dt; info["id"] = id; info["name"] = pv.name;
                        if (const auto held = pv.equip.find("hand"); held != pv.equip.end()) {
                            const std::string said = held->second.substr(0, held->second.find('~'));   // (after "~": its own picture)
                            const size_t hash = said.find('#');
                            info["held"] = said.substr(0, hash);
                            info["draw"] = hash == std::string::npos ? 0.0f : (std::atoi(said.c_str() + hash + 1)) / 10.0f;
                        }
                        bool posed = false;              // (a chosen body may move its own way: lualib/wardrobe.lua)
                        if (chosen) {
                            info["model"] = pv.equip.at("model");
                            sol::protected_function own = lua["wardrobe_pose"];
                            if (own.valid()) { auto r = own(theirs, info); posed = r.valid() && r.get_type() == sol::type::boolean && r.get<bool>(); }
                        }
                        if (!posed && pose.valid()) {
                            auto r = pose(theirs, info);
                            if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] update_remote_player_animation: " << err.what() << std::endl; }
                        }
                        glm::mat4 mm = glm::translate(glm::mat4(1.0f), pv.position);
                        mm = glm::rotate(mm, glm::radians(-pv.yaw - 90.0f), glm::vec3(0.0f, 1.0f, 0.0f));   // (as the local model: faces where they look)
                        if (pv.size != 1.0f) mm = glm::scale(mm, glm::vec3(pv.size));
                        const glm::vec3 lit = modelLightAt(pv.position + glm::vec3(0.0f, 1.0f, 0.0f));
                        localLight.setVec3(lit.r, lit.g, lit.b);
                        const GLuint keepTex = theirs->texture;
                        const GLuint keepTex0 = theirs->textures.empty() ? 0 : theirs->textures[0].id;
                        const bool wears = lk.tex && (!chosen || chosen->userSkins || pv.skin == skins::clearSkin());
                        if (wears) { theirs->texture = lk.tex; if (!theirs->textures.empty()) theirs->textures[0].id = lk.tex; }
                        const bool unseenByMe = hiddenFromMe(pv.name);
                        if (!unseenByMe) theirs->draw(modelShader, mm);
                        equip::drawWorn(*theirs, modelShader, mm, pv.equip);
                        if (!unseenByMe && pv.skin != skins::clearSkin()) accessory::drawAll(*theirs, modelShader, mm, pv.equip, &lk);   // (a hidden player: no capes or hats)
                        theirs->texture = keepTex;
                        if (!theirs->textures.empty()) theirs->textures[0].id = keepTex0;
                        // ...and in their other hand
                        if (const auto other = pv.equip.find("offhand"); other != pv.equip.end() && !other->second.empty() && !inMirrorPass) {
                            const size_t tilde = other->second.find('~');
                            const std::string said = other->second.substr(0, tilde);
                            const BlockId id3 = BlockRegistry::getInstance().getBlockId(said.substr(0, said.find('!')));
                            if (id3 != 0) {
                                static FirstPersonView theirOtherHand;
                                theirOtherHand.setHeld(id3);
                                theirOtherHand.raised = !said.empty() && said.back() == '!';
                                theirOtherHand.look = tilde == std::string::npos ? std::string() : modelitem::lookOf("d.look=" + other->second.substr(tilde + 1));
                                const glm::vec3 lit3 = modelLightAt(pv.position + glm::vec3(0.0f, 1.0f, 0.0f));
                                const bool blendWas = rhi::blendEnabled();
                                const uint16_t at = world.getLightAt(glm::ivec3(glm::floor(pv.position + glm::vec3(0.0f, 1.0f, 0.0f))));
                                const glm::vec4 otherLight(light::sky(at) / 15.0f, light::red(at) / 15.0f, light::green(at) / 15.0f, light::blue(at) / 15.0f);
                                theirOtherHand.renderThirdPerson(shaderProgram, g_TextureArrayID, view, proj, otherLight, theirs, mm, true);
                                rhi::useProgram(modelShader);
                                localLight.setVec3(lit3.r, lit3.g, lit3.b);
                                if (!blendWas) rhi::setBlend(rhi::Blend::Alpha);
                            }
                        }
                        // what they hold (not in a mirror)
                        if (const auto held = pv.equip.find("hand"); held != pv.equip.end() && !inMirrorPass) {
                            const size_t tilde = held->second.find('~');
                            const std::string said = held->second.substr(0, tilde);
                            const BlockId id2 = BlockRegistry::getInstance().getBlockId(said.substr(0, said.find_first_of("#!")));
                            if (id2 != 0) {
                                const BlockProperty& hp = BlockRegistry::getInstance().getBlock(id2);
                                const size_t hash = said.find('#');
                                const std::string keepItem = g_HeldPullItem;
                                const float keepSeconds = g_HeldPullSeconds;
                                g_NoPictureSwap = true;
                                g_HeldPullItem = hp.name;
                                g_HeldPullSeconds = hash == std::string::npos ? 0.0f
                                    : (std::atoi(said.c_str() + hash + 1) - 1) / 9.0f * hp.drawTime + 0.03f;
                                static FirstPersonView theirHand;
                                theirHand.setHeld(id2);
                                theirHand.raised = !said.empty() && said.back() == '!';
                                theirHand.look = tilde == std::string::npos ? std::string() : modelitem::lookOf("d.look=" + held->second.substr(tilde + 1));
                                const uint16_t at = world.getLightAt(glm::ivec3(glm::floor(pv.position + glm::vec3(0.0f, 1.0f, 0.0f))));
                                const glm::vec4 heldLight(light::sky(at) / 15.0f, light::red(at) / 15.0f, light::green(at) / 15.0f, light::blue(at) / 15.0f);
                                const bool blendWas = rhi::blendEnabled();
                                theirHand.renderThirdPerson(shaderProgram, g_TextureArrayID, view, proj, heldLight, theirs, mm, false);
                                g_HeldPullItem = keepItem;
                                g_NoPictureSwap = false;
                                g_HeldPullSeconds = keepSeconds;
                                rhi::useProgram(modelShader);
                                if (!blendWas) rhi::setBlend(rhi::Blend::Alpha);
                            }
                        }
                    }
                    for (auto it = s_looks.begin(); it != s_looks.end();) {   // players who left
                        if (otherPlayers.find(it->first) == otherPlayers.end()) { if (it->second.tex) rhi::deleteNativeTexture(it->second.tex); it = s_looks.erase(it); }
                        else ++it;
                    }
                };
                if (!otherPlayers.empty() && !remotePm) playerAvatars.render(otherPlayers, shaderProgram, view, proj);

                // Block-break particles (same shader as the world, so they get fog and lighting)
                if (!g_Paused) {
                    runAmbientEffects(world, player.position, deltaTime);   // torches smoking, lava popping...
                    particles.update(deltaTime, &world, player.position);
                }
                g_Clouds->update(deltaTime);
                if (blend <= 0.5f && dimType.showClouds) {   // (a dimension may have none)
                    // (far clouds fade into the same colour the fog does: under a weather tint, the tinted one)
                    const glm::vec4 overcast = dimType.showWeather ? g_Weather.drawnSkyTint() : glm::vec4(0.0f);
                    g_Clouds->render(view, proj, player.position,
                                       static_cast<float>(glfwGetTime()),
                                       sunDir.y,
                                       glm::mix(fogCol, glm::vec3(overcast), glm::clamp(overcast.a, 0.0f, 1.0f)));
                }
                // after the clouds: drawn before them, a particle up in the air (a firework) was painted over
                rhi::useProgram(shaderProgram);
                particles.render(view, proj, rhi::ProgramView(shaderProgram), g_TextureArrayID, &world, static_cast<float>(height), fogOn);

                rhi::useProgram(modelShaderProgram);
                rhi::ProgramView(modelShaderProgram).setMat4("projection", glm::value_ptr(proj));
                rhi::ProgramView(modelShaderProgram).setMat4("view", glm::value_ptr(view));
                rhi::ProgramView(modelShaderProgram).setVec3("u_LightDir", sunDir.x, sunDir.y, sunDir.z);
                rhi::ProgramView(modelShaderProgram).setVec3("u_UnderwaterTint", underwaterTint.r, underwaterTint.g, underwaterTint.b);
                rhi::ProgramView(modelShaderProgram).setFloat("u_UnderwaterAmount", tintAmount);
                rhi::ProgramView(modelShaderProgram).setFloat("u_WeatherLight", g_Weather.worldLight());

                glm::mat4 modelMatrix = glm::translate(glm::mat4(1.0f), player.position);
                // Models face -Z; turn that to where the player looks (yaw 0 = +X), so F5 shows its back
                modelMatrix = glm::rotate(modelMatrix, glm::radians(-player.yaw - 90.0f), glm::vec3(0.0f, 1.0f, 0.0f));
                if (g_LocalPhysics.size != 1.0f) modelMatrix = glm::scale(modelMatrix, glm::vec3(g_LocalPhysics.size));

                // Player model: only in third person (in first person the camera is inside its head)
                {
                    const glm::vec3 lit = modelLightAt(player.position + glm::vec3(0.0f, 1.0f, 0.0f));
                    rhi::ProgramView(modelShaderProgram).setVec3("u_LocalLight", lit.r, lit.g, lit.b);
                }
                if (g_ThirdPerson) {
                    // Why there's no body to see is said once (in the console), not left a mystery
                    static std::string s_PlayerModelWarned;
                    std::string problem;
                    try {
                        sol::object modelObj = lua["g_PlayerModel"];
                        if (modelObj.is<std::shared_ptr<AnimatedModel>>()) {
                            auto model = modelObj.as<std::shared_ptr<AnimatedModel>>();
                            if (!model) problem = "g_PlayerModel is empty";
                            else if (!model->loaded) problem = "g_PlayerModel did not load (see the [Model] lines above)";
                            else {
                                if (equip::local().slots.count("model")) {      // a chosen body may move its own way
                                    sol::protected_function own = lua["wardrobe_pose"];
                                    if (own.valid()) { sol::table info = lua.create_table(); info["own"] = true; info["model"] = equip::local().slots.at("model"); own(model, info); }
                                }
                                model->draw(modelShaderProgram, modelMatrix); equip::drawWorn(*model, modelShaderProgram, modelMatrix, equip::local().slots); accessory::drawAll(*model, modelShaderProgram, modelMatrix, equip::local().slots, &equip::local()); }
                        } else {
                            problem = (modelObj.get_type() == sol::type::lua_nil)
                                ? "g_PlayerModel is nil - no mod loaded a player model (the player mod's models/player_model.json missing?)"
                                : "g_PlayerModel is not a model from engine.load_model";
                        }
                    } catch (const std::exception& e) {
                        problem = std::string("drawing it failed: ") + e.what();
                    }
                    if (!problem.empty() && problem != s_PlayerModelWarned) {
                        std::cout << "[Player] Third person: no player model to draw: " << problem << std::endl;
                        s_PlayerModelWarned = problem;
                    }
                }

                drawRemotePlayers(modelShaderProgram);

                drawRemotePlayers(modelShaderProgram);

                // Models placed from Lua with engine.add_model (mobs etc.)
                for (const auto& [id, inst] : g_ModelInstances) {
                    if (!inst.visible || !inst.model || inst.translucent) continue;   // see-through ones: after the mobs
                    const glm::vec3 lit = inst.glow ? glm::vec3(1.0f) : modelLightAt(inst.position + glm::vec3(0.0f, 0.5f, 0.0f));
                    rhi::ProgramView(modelShaderProgram).setVec3("u_LocalLight", lit.r, lit.g, lit.b);
                    glm::mat4 m = glm::translate(glm::mat4(1.0f), inst.position);
                    m = glm::rotate(m, glm::radians(inst.yaw), glm::vec3(0.0f, 1.0f, 0.0f));
                    if (inst.pitch != 0.0f) m = glm::rotate(m, glm::radians(inst.pitch), glm::vec3(1.0f, 0.0f, 0.0f));
                    m = glm::scale(m, inst.stretch * inst.scale);
                    inst.model->draw(modelShaderProgram, m);
                }

                // Custom JSON/3D-model blocks: every one in the loaded chunks near the camera (placed by hand,
                // by a mod, or saved in the world)
                {
                    const rhi::Uniform localLight = rhi::ProgramView(modelShaderProgram).find("u_LocalLight");
                    auto& reg = BlockRegistry::getInstance();
                    static std::vector<glm::ivec4> modelCells;
                    g_SeeModelCells.clear();
                    const auto modelT0 = renderprof::Clock::now();
                    const glm::mat4 modelVP = proj * view;   // only what the camera can see: a model block costs a draw call
                    worldRenderer.collectModelBlocks(glm::vec3(glm::inverse(view)[3]), 96.0f, modelCells, &modelVP);
                    if (renderprof::enabled()) renderprof::c().modelCells = modelCells.size();
                    const std::function<BlockId(int, int, int)> blockAt = [&](int x, int y, int z) { return world.getBlockAt(glm::ivec3(x, y, z)); };
                    for (const glm::ivec4& cell : modelCells) {
                        const BlockId id = world.getBlockAt(glm::ivec3(cell.x, cell.y, cell.z));
                        if (id == 0) continue;
                        const BlockProperty& prop = reg.getBlock(id);
                        if (prop.modelPath.empty()) continue;
                        // Glass-like model blocks (panes): a see-through texel must blend with what is behind it, and a thin sheet is seen from both sides
                        // (no culling, so no arm vanishes from one side); without depth writes its faces can't z-fight with each other or the post.
                        const bool see = prop.blendModel;
                        // Drawn later, in the see-through pass, far to near: whatever is behind the glass (mobs, water, other glass) is already
                        // in the picture when the pane is blended over it, instead of being drawn on top of it afterwards.
                        if (see) { g_SeeModelCells.push_back(cell); continue; }
                        const bool blendWas = rhi::blendEnabled(), cullWas = rhi::cullEnabled();
                        if (see) { rhi::setBlend(rhi::Blend::Alpha); rhi::setCull(false); rhi::setDepthWrite(false); }
                        loadAndDrawBlockModel(prop, cell.x, cell.y, cell.z, static_cast<uint8_t>(cell.w), modelShaderProgram, localLight, "", prop.connects() ? &blockAt : nullptr);
                        if (see) { rhi::setDepthWrite(true); if (cullWas) rhi::setCull(true); if (!blendWas) rhi::setBlend(rhi::Blend::None); }
                    }
                    if (renderprof::enabled()) renderprof::c().modelMs.add(renderprof::msSince(modelT0));
                }

                // Mobs with models: each posed with its own animation (the time since it started),
                // lit by the light where it stands, and flashing red for a moment when hit.
                // Models face -z (north) at rest, the way Blockbench makes Bedrock entities; yaw 0
                // = facing +x (east), 90 = +z (south).
                {
                    const double now = glfwGetTime();
                    const rhi::Uniform localLight = rhi::ProgramView(modelShaderProgram).find("u_LocalLight");
                    const rhi::Uniform tintLoc = rhi::ProgramView(modelShaderProgram).find("u_Tint");
                    std::unordered_set<uint32_t> present;
                    // Blended, so a mob's skin can be partly see-through (a slime's outer layer): its model lists such a part
                    // after what is inside it (a child bone). Fully see-through texels are still dropped by the shader.
                    const bool mobBlendWas = rhi::blendEnabled();
                    rhi::setBlend(rhi::Blend::Alpha);
                    struct Glower { std::shared_ptr<AnimatedModel> model; std::shared_ptr<ModelAnimation> anim; float t; glm::mat4 m; std::vector<BoneTurn> bones; };
                    std::vector<Glower> glowers;
                    for (const EntityView& v : entityViews) {
                        present.insert(v.id);
                        EntityLook& look = g_EntityLooks[v.id];
                        if (look.seen && v.hurtCount != look.hurtCount) {
                            look.hurtUntil = now + 0.35;
                            // Minecraft's hit sparks: a burst of crit stars around its middle
                            const int crit = particleSprite("crit");
                            if (crit >= 0) {
                                ParticleSpec c;
                                c.frames = { crit };
                                c.pos = v.pos + glm::vec3(0.0f, v.height * 0.6f, 0.0f);
                                c.acc = glm::vec3(0.0f, -6.0f, 0.0f);
                                c.drag = 3.0f; c.life = 0.75f; c.size = 0.2f; c.sizeEnd = 0.06f;
                                c.color = glm::vec3(0.9f, 0.9f, 0.95f);
                                c.glow = true;
                                // each one starts just outside its body and flies outwards, so they burst
                                // all round it (inside the body they'd be hidden by the model)
                                const glm::vec3 centre = c.pos;
                                for (int k = 0; k < 18; ++k) {
                                    const float ang = particles.random01() * 6.2831853f;
                                    const float up = particles.randomRange(-0.6f, 0.9f);
                                    const glm::vec3 dir = glm::normalize(glm::vec3(std::cos(ang), up, std::sin(ang)));
                                    ParticleSpec q = c;
                                    q.pos = centre + glm::vec3(dir.x * (v.width * 0.55f + 0.1f), dir.y * v.height * 0.45f,
                                                               dir.z * (v.width * 0.55f + 0.1f));
                                    q.vel = dir * particles.randomRange(1.5f, 3.5f) + glm::vec3(0.0f, 0.6f, 0.0f);
                                    q.life *= particles.randomRange(0.7f, 1.2f);
                                    particles.spawn(q);
                                }
                            }
                        }
                        look.hurtCount = v.hurtCount;
                        look.pos = v.pos; look.width = v.width; look.height = v.height;
                        look.item = v.type == EntityManager::kItemType;
                        if (!look.seen || v.anim != look.anim) { look.anim = v.anim; look.animStart = now; look.animSeen = now; look.animTime = 0.0; }
                        look.animTime += std::clamp(now - look.animSeen, 0.0, 0.25) * v.animSpeed;
                        look.animSeen = now;
                        look.seen = true;
                        const EntityVisual* visP = entityVisualFor(v.type, v.model, v.texture);
                        if (!visP || !visP->model) continue;
                        AnimatedModel& model = *visP->model;
                        model.resetPose();
                        std::shared_ptr<ModelAnimation> poseAnim;
                        float poseT = 0.0f;
                        if (!v.anim.empty() && visP->anims) {
                            // the full name ("animation.cow.walk") or the short one ("walk"), like everywhere else
                            if (const auto a = visP->anims->get(v.anim)) {
                                float t = static_cast<float>(look.animTime);
                                if (a->length > 0.0f) t = v.animLoop ? std::fmod(std::max(t, 0.0f), a->length) : std::min(t, a->length);
                                a->apply(model, t);
                                poseAnim = a; poseT = t;
                            }
                        }
                        // bones a mod has turned, on top of the animation
                        for (const BoneTurn& turn : v.bones)
                            if (auto bone = model.getBone(turn.bone)) bone->rotation += turn.degrees;
                        // light where it stands (sunlight in caves is dark; torches light it)
                        const glm::vec3 lit = v.fullBright ? glm::vec3(1.0f) : modelLightAt(v.pos + glm::vec3(0.0f, std::min(v.height * 0.5f, 1.0f), 0.0f));
                        localLight.setVec3(lit.r, lit.g, lit.b);
                        if (now < look.hurtUntil) tintLoc.setVec4(1.0f, 0.15f, 0.1f, 0.45f);
                        else tintLoc.setVec4(((v.tint >> 24) & 255) / 255.0f, ((v.tint >> 16) & 255) / 255.0f,
                                             ((v.tint >> 8) & 255) / 255.0f, (v.tint & 255) / 255.0f);
                        glm::mat4 m = glm::translate(glm::mat4(1.0f), v.pos);
                        m = glm::rotate(m, glm::radians(-v.yaw - 90.0f), glm::vec3(0.0f, 1.0f, 0.0f));
                        if (v.pitch != 0.0f) m = glm::rotate(m, glm::radians(v.pitch), glm::vec3(1.0f, 0.0f, 0.0f));
                        if (std::fabs(std::fabs(v.roll) - 180.0f) < 0.5f) m = glm::translate(m, glm::vec3(0.0f, v.height, 0.0f));   // upside down: still standing on the ground
                        if (v.roll != 0.0f) m = glm::rotate(m, glm::radians(v.roll), glm::vec3(0.0f, 0.0f, 1.0f));
                        m = glm::scale(m, glm::vec3(visP->scale * (v.scale > 0.0f ? v.scale : 1.0f)));
                        model.draw(modelShaderProgram, m);
                        if (!v.worn.empty()) equip::drawWorn(model, modelShaderProgram, m, v.worn, &visP->boneNames);
                        if (!v.held.empty() && !visP->handBone.empty()) {
                            const BlockId inHand = BlockRegistry::getInstance().getBlockId(toolslua::itemName(v.held.substr(0, v.held.find('@'))));
                            if (inHand != 0) {
                                static FirstPersonView mobHand;
                                const size_t at_ = v.held.find('@');      // "item@bone": held in that bone, not the usual one
                                mobHand.rightHandBones = { at_ == std::string::npos ? visP->handBone : v.held.substr(at_ + 1) };
                                mobHand.setHeld(inHand);
                                const uint16_t at = world.getLightAt(glm::ivec3(glm::floor(v.pos + glm::vec3(0.0f, 1.0f, 0.0f))));
                                const glm::vec4 held(light::sky(at) / 15.0f, light::red(at) / 15.0f, light::green(at) / 15.0f, light::blue(at) / 15.0f);
                                const float ownPull = g_HeldPullSeconds;
                                g_HeldPullSeconds = 0.0f;          // (a mob's bow doesn't follow the player's draw)
                                mobHand.renderThirdPerson(shaderProgram, g_TextureArrayID, view, proj, held, visP->model, m, false);
                                g_HeldPullSeconds = ownPull;
                                rhi::useProgram(modelShaderProgram);
                                if (!mobBlendWas) rhi::setBlend(rhi::Blend::Alpha);
                            }
                        }
                        if (!v.offhand.empty() && !visP->handBone.empty()) {     // self:set_offhand_item("item@bone")
                            const size_t at_ = v.offhand.find('@');
                            const BlockId inHand = BlockRegistry::getInstance().getBlockId(toolslua::itemName(v.offhand.substr(0, at_)));
                            if (inHand != 0 && at_ != std::string::npos) {
                                static FirstPersonView mobOtherHand;
                                mobOtherHand.gripMiddle = true;           // (an arrow in the fist, not standing out from it)
                                const std::string bone = v.offhand.substr(at_ + 1);
                                const bool mirrored = bone != visP->handBone;     // (the other side of the body)
                                (mirrored ? mobOtherHand.leftHandBones : mobOtherHand.rightHandBones) = { bone };
                                mobOtherHand.setHeld(inHand);
                                const uint16_t at = world.getLightAt(glm::ivec3(glm::floor(v.pos + glm::vec3(0.0f, 1.0f, 0.0f))));
                                const glm::vec4 lit_(light::sky(at) / 15.0f, light::red(at) / 15.0f, light::green(at) / 15.0f, light::blue(at) / 15.0f);
                                const float ownPull = g_HeldPullSeconds;
                                g_HeldPullSeconds = 0.0f;
                                mobOtherHand.renderThirdPerson(shaderProgram, g_TextureArrayID, view, proj, lit_, visP->model, m, mirrored);
                                g_HeldPullSeconds = ownPull;
                                rhi::useProgram(modelShaderProgram);
                                if (!mobBlendWas) rhi::setBlend(rhi::Blend::Alpha);
                            }
                        }
                        if (v.glowing) glowers.push_back({ visP->model, poseAnim, poseT, m, v.bones });
                        // (again in a mirror, posed the same: Mirrors.h)
                        mirrorMobs.push_back({ visP->model, poseAnim, poseT, m, lit, now < look.hurtUntil, v.bones });
                    }
                    // Placed models that are see-through: blended over everything solid, without writing depth
                    bool anySeeThrough = false;
                    for (const auto& [id, inst] : g_ModelInstances) {
                        if (!inst.visible || !inst.model || !inst.translucent) continue;
                        if (!anySeeThrough) { anySeeThrough = true; rhi::setBlend(rhi::Blend::Alpha); rhi::setDepthWrite(false); }
                        const glm::vec3 lit = inst.glow ? glm::vec3(1.0f) : modelLightAt(inst.position + glm::vec3(0.0f, 0.5f, 0.0f));
                        localLight.setVec3(lit.r, lit.g, lit.b);
                        tintLoc.setVec4(inst.tint.r, inst.tint.g, inst.tint.b, inst.tint.a);
                        glm::mat4 m = glm::translate(glm::mat4(1.0f), inst.position);
                        m = glm::rotate(m, glm::radians(inst.yaw), glm::vec3(0.0f, 1.0f, 0.0f));
                        if (inst.pitch != 0.0f) m = glm::rotate(m, glm::radians(inst.pitch), glm::vec3(1.0f, 0.0f, 0.0f));
                        m = glm::scale(m, inst.stretch * inst.scale);
                        inst.model->draw(modelShaderProgram, m);
                    }
                    if (anySeeThrough) rhi::setDepthWrite(true);
                    // self:set_glowing: drawn once more, pale and over everything, so it shows through walls
                    if (!glowers.empty()) {
                        rhi::setBlend(rhi::Blend::Alpha);
                        rhi::setDepthTest(false);
                        rhi::setDepthWrite(false);
                        localLight.setVec3(1.0f, 1.0f, 1.0f);
                        tintLoc.setVec4(1.0f, 1.0f, 0.85f, 0.85f);
                        for (const Glower& g : glowers) {
                            g.model->resetPose();
                            if (g.anim) g.anim->apply(*g.model, g.t);
                            for (const BoneTurn& turn : g.bones)
                                if (auto bone = g.model->getBone(turn.bone)) bone->rotation += turn.degrees;
                            g.model->draw(modelShaderProgram, g.m);
                        }
                        glowers.clear();
                        rhi::setDepthTest(true);
                        rhi::setDepthWrite(true);
                    }
                    if (!mobBlendWas) rhi::setBlend(rhi::Blend::None);
                    localLight.setVec3(1.0f, 1.0f, 1.0f);
                    tintLoc.setVec4(0.0f, 0.0f, 0.0f, 0.0f);
                    for (auto it = g_EntityLooks.begin(); it != g_EntityLooks.end();) {
                        if (present.count(it->first)) { ++it; continue; }
                        // A mob gone from near you died (or a mod took it away): Minecraft's white "poof".
                        // (Its last hit is never seen - it's removed the moment it dies; mobs that
                        // despawn or leave your range do it far away, where nothing shows.)
                        const EntityLook& gone = it->second;
                        if (!gone.item && gone.seen && glm::distance(gone.pos, player.position) < 24.0f) {
                            std::vector<int> smoke;
                            for (int f = 0; f < 8; ++f) { const int l = particleSprite(("smoke_" + std::to_string(f)).c_str()); if (l >= 0) smoke.push_back(l); }
                            if (!smoke.empty()) {
                                ParticleSpec pf;
                                pf.frames = smoke;
                                pf.pos = gone.pos + glm::vec3(0.0f, gone.height * 0.5f, 0.0f);
                                pf.vel = glm::vec3(0.0f, 0.4f, 0.0f);
                                pf.acc = glm::vec3(0.0f, 0.3f, 0.0f);
                                pf.drag = 3.0f; pf.life = 0.9f; pf.size = 0.32f; pf.sizeEnd = 0.2f;
                                pf.color = glm::vec3(0.95f);
                                pf.collide = false;
                                particles.burst(pf, 20, glm::vec3(gone.width * 0.5f, gone.height * 0.45f, gone.width * 0.5f),
                                                glm::vec3(1.2f, 0.8f, 1.2f));
                            }
                        }
                        it = g_EntityLooks.erase(it);
                    }
                }

                // Mirrors (Mirrors.h): the nearest one in view gets the room reflected in it - the
                // scene drawn again from the camera's reflection, then laid on its glass
                {
                    int fbw = 0, fbh = 0;
                    glfwGetFramebufferSize(window, &fbw, &fbh);
                    static std::vector<glm::ivec4> nearMirrors;
                    static std::vector<Mirrors::Cell> mirrorCells;
                    const glm::vec3 camWorld = glm::vec3(glm::inverse(view)[3]);
                    worldRenderer.collectMirrors(camWorld, Mirrors::kRange, nearMirrors);
                    mirrorCells.clear();
                    auto& mreg = BlockRegistry::getInstance();
                    for (const glm::ivec4& mc : nearMirrors) {
                        const BlockId id = world.getBlockAt(glm::ivec3(mc));

                        if (id == 0 || mreg.getBlock(id).pattern != "mirror") continue;   // (gone since it was meshed)
                        const int joined = mirror::joinedSides(glm::ivec3(mc), mc.w & 3, [&](const glm::ivec3& p, int fc) {
                            const BlockId nid = world.getBlockAt(p);

                            return nid != 0 && mreg.getBlock(nid).pattern == "mirror" && (world.getMetadataAt(p) & 3) == fc;
                        });
                        const BlockProperty& mp = mreg.getBlock(id);
                        mirrorCells.push_back({ glm::ivec3(mc), static_cast<uint8_t>(mc.w), mp.faces[4].baseLayer, joined,
                                                mp.mirrorTint, mp.mirrorClarity, mp.mirrorGlass });
                    }
                    if (g_MirrorsOn && g_Mirrors.choose(mirrorCells, proj * view, camWorld, fbw, fbh)) {
                        const glm::mat4 mview = view * g_Mirrors.reflection();
                        // (an ordinary projection: things behind the glass are cut away by the clip
                        // plane below, which doesn't bend the depth range the way an oblique near plane did)
                        const glm::mat4 mproj = proj;
                        const glm::vec4 clipPlane = g_Mirrors.clipPlane();
                        const glm::vec4 noClip(0.0f, 0.0f, 0.0f, 1.0f);
                        const glm::vec3 mcam = g_Mirrors.reflect(camWorld);
                        const bool cullWas = rhi::cullEnabled();
                        g_Mirrors.begin(clearCol);
                        if (!skyHidden && dimType.showSky) g_Skybox->render(mview, proj, sunDir.y);
                        if (dimType.showWeather && !skyHidden) g_Weather.drawSkyTint();
                        // the blocks (solid, then see-through)
                        rhi::useProgram(shaderProgram);
                        rhi::bindNativeTextureArray(0, g_TextureArrayID);
                        useBlockPages(rhi::ProgramView(shaderProgram));
                        rhi::ProgramView(shaderProgram).setMat4("projection", glm::value_ptr(mproj));
                        rhi::ProgramView(shaderProgram).setMat4("view", glm::value_ptr(mview));
                        rhi::ProgramView(shaderProgram).setVec3("u_CameraPos", mcam.x, mcam.y, mcam.z);
                        rhi::ProgramView(shaderProgram).setInt("u_SSR", 0);
                        rhi::ProgramView(shaderProgram).setInt("u_IsGUI", 0);
                        rhi::ProgramView(shaderProgram).setInt("u_Unlit", 0);
                        rhi::ProgramView(shaderProgram).setInt("u_VoxelLight", 1);
                        rhi::ProgramView(shaderProgram).setVec4v("u_ClipPlane", glm::value_ptr(clipPlane));
                        rhi::setClipPlane(true);
                        rhi::setDepthTest(true);
                        rhi::setDepthFuncLessEqual(false);
                        rhi::setBlend(rhi::Blend::Alpha);
                        worldRenderer.render(rhi::ProgramView(shaderProgram), mproj * mview, mcam);
                        rhi::useProgram(shaderProgram);
                        rhi::ProgramView(shaderProgram).setInt("u_VoxelLight", 0);
                        rhi::ProgramView(shaderProgram).setFloat("u_ChunkFade", 1.0f);
                        if (!otherPlayers.empty() && !remotePm) playerAvatars.render(otherPlayers, shaderProgram, mview, mproj);
                        // models: you (in first person too - it's your reflection), models placed
                        // by mods, mobs
                        rhi::useProgram(modelShaderProgram);
                        rhi::ProgramView(modelShaderProgram).setMat4("projection", glm::value_ptr(mproj));
                        rhi::ProgramView(modelShaderProgram).setMat4("view", glm::value_ptr(mview));
                        rhi::ProgramView(modelShaderProgram).setVec4v("u_ClipPlane", glm::value_ptr(clipPlane));
                        const rhi::Uniform localLight = rhi::ProgramView(modelShaderProgram).find("u_LocalLight");
                        const rhi::Uniform tintLoc = rhi::ProgramView(modelShaderProgram).find("u_Tint");
                        try {
                            sol::object modelObj = lua["g_PlayerModel"];
                            if (modelObj.is<std::shared_ptr<AnimatedModel>>()) {
                                auto pm = modelObj.as<std::shared_ptr<AnimatedModel>>();
                                if (pm && pm->loaded) {
                                    const glm::vec3 lit = modelLightAt(player.position + glm::vec3(0.0f, 1.0f, 0.0f));
                                    localLight.setVec3(lit.r, lit.g, lit.b);
                                    pm->draw(modelShaderProgram, modelMatrix);
                                    equip::drawWorn(*pm, modelShaderProgram, modelMatrix, equip::local().slots);
                                    accessory::drawAll(*pm, modelShaderProgram, modelMatrix, equip::local().slots, &equip::local());
                                }
                            }
                        } catch (const std::exception&) {}
                        inMirrorPass = true; drawRemotePlayers(modelShaderProgram); inMirrorPass = false;
                        inMirrorPass = true; drawRemotePlayers(modelShaderProgram); inMirrorPass = false;
                        for (const auto& [id, inst] : g_ModelInstances) {
                            if (!inst.visible || !inst.model || inst.translucent) continue;
                            const glm::vec3 lit = inst.glow ? glm::vec3(1.0f) : modelLightAt(inst.position + glm::vec3(0.0f, 0.5f, 0.0f));
                            localLight.setVec3(lit.r, lit.g, lit.b);
                            glm::mat4 m = glm::translate(glm::mat4(1.0f), inst.position);
                            m = glm::rotate(m, glm::radians(inst.yaw), glm::vec3(0.0f, 1.0f, 0.0f));
                            if (inst.pitch != 0.0f) m = glm::rotate(m, glm::radians(inst.pitch), glm::vec3(1.0f, 0.0f, 0.0f));
                            m = glm::scale(m, inst.stretch * inst.scale);
                            inst.model->draw(modelShaderProgram, m);
                        }
                        for (const MirrorMob& mm : mirrorMobs) {
                            mm.model->resetPose();
                            if (mm.anim) mm.anim->apply(*mm.model, mm.t);
                            for (const BoneTurn& turn : mm.bones)
                                if (auto bone = mm.model->getBone(turn.bone)) bone->rotation += turn.degrees;
                            localLight.setVec3(mm.lit.r, mm.lit.g, mm.lit.b);
                            if (mm.hurt) tintLoc.setVec4(1.0f, 0.15f, 0.1f, 0.45f);
                            else tintLoc.setVec4(0.0f, 0.0f, 0.0f, 0.0f);
                            mm.model->draw(modelShaderProgram, mm.m);
                        }
                        localLight.setVec3(1.0f, 1.0f, 1.0f);
                        tintLoc.setVec4(0.0f, 0.0f, 0.0f, 0.0f);
                        rhi::ProgramView(modelShaderProgram).setMat4("projection", glm::value_ptr(proj));
                        rhi::ProgramView(modelShaderProgram).setMat4("view", glm::value_ptr(view));
                        rhi::ProgramView(modelShaderProgram).setVec4v("u_ClipPlane", glm::value_ptr(noClip));
                        rhi::setClipPlane(false);
                        g_Mirrors.end();
                        if (cullWas) rhi::setCull(true); else rhi::setCull(false);
                        // back to this camera
                        rhi::useProgram(shaderProgram);
                        rhi::ProgramView(shaderProgram).setMat4("projection", glm::value_ptr(proj));
                        rhi::ProgramView(shaderProgram).setMat4("view", glm::value_ptr(view));
                        rhi::ProgramView(shaderProgram).setVec3("u_CameraPos", camWorld.x, camWorld.y, camWorld.z);
                        rhi::ProgramView(shaderProgram).setVec4v("u_ClipPlane", glm::value_ptr(noClip));
                        g_Mirrors.composite(proj * view, g_TextureArrayID);
                        rhi::setBlend(rhi::Blend::Alpha);
                        rhi::setDepthTest(true);
                    }
                }

                // See-through blocks last (water, glass...): everything else is already drawn, so
                // the half of a cow under the water is seen through it, tinted like the lake bed
                {
                    // Water reflections (lighting High): a copy of the picture so far, for the
                    // water to look things up in
                    bool ssr = false;
                    if (g_LightQuality >= 2 && g_WaterReflections != 0 && blend <= 0.0f) {
                        int fbw = 0, fbh = 0;
                        glfwGetFramebufferSize(window, &fbw, &fbh);
                        ssr = g_SceneCopy.capture(fbw, fbh);
                        if (ssr) g_SceneCopy.bind(5, 6);
                    }
                    rhi::useProgram(shaderProgram);
                    rhi::ProgramView(shaderProgram).setInt("u_SSR", ssr ? 1 : 0);
                    {
                        const glm::mat4 vp = proj * view;
                        rhi::ProgramView(shaderProgram).setMat4("u_ViewProj", glm::value_ptr(vp));
                    }
                    rhi::bindNativeTextureArray(0, g_TextureArrayID);
                    useBlockPages(rhi::ProgramView(shaderProgram));
                    rhi::ProgramView(shaderProgram).setMat4("projection", glm::value_ptr(proj));
                    rhi::ProgramView(shaderProgram).setMat4("view", glm::value_ptr(view));
                    rhi::ProgramView(shaderProgram).setInt("u_IsGUI", 0);
                    rhi::ProgramView(shaderProgram).setInt("u_Unlit", 0);
                    rhi::ProgramView(shaderProgram).setInt("u_VoxelLight", 1);
                    rhi::setDepthTest(true);
                    rhi::setDepthFuncLessEqual(false);
                    rhi::ProgramView(shaderProgram).setFloat("u_WaveStrength", (g_WavingOn || g_ShaderPacks.wantsWaving()) ? 1.0f : 0.0f);
                    worldRenderer.renderTransparent(rhi::ProgramView(shaderProgram));
                    rhi::ProgramView(shaderProgram).setFloat("u_WaveStrength", 0.0f);
                    // See-through model blocks (glass panes, light rays, mirrors), far to near, over everything drawn so far
                    if (!g_SeeModelCells.empty()) {
                        const glm::vec3 eye3 = glm::vec3(glm::inverse(view)[3]);
                        std::sort(g_SeeModelCells.begin(), g_SeeModelCells.end(), [&](const glm::ivec4& a, const glm::ivec4& b) {
                            const glm::vec3 da = glm::vec3(a.x + 0.5f, a.y + 0.5f, a.z + 0.5f) - eye3, db = glm::vec3(b.x + 0.5f, b.y + 0.5f, b.z + 0.5f) - eye3;
                            return glm::dot(da, da) > glm::dot(db, db);
                        });
                        rhi::useProgram(modelShaderProgram);
                        rhi::ProgramView(modelShaderProgram).setMat4("projection", glm::value_ptr(proj));
                        rhi::ProgramView(modelShaderProgram).setMat4("view", glm::value_ptr(view));
                        rhi::ProgramView(modelShaderProgram).setVec3("u_LightDir", sunDir.x, sunDir.y, sunDir.z);
                        rhi::ProgramView(modelShaderProgram).setVec3("u_UnderwaterTint", underwaterTint.r, underwaterTint.g, underwaterTint.b);
                        rhi::ProgramView(modelShaderProgram).setFloat("u_UnderwaterAmount", tintAmount);
                        rhi::ProgramView(modelShaderProgram).setFloat("u_WeatherLight", g_Weather.worldLight());
                        const glm::vec4 noClipSee(0.0f, 0.0f, 0.0f, 1.0f);
                        rhi::ProgramView(modelShaderProgram).setVec4v("u_ClipPlane", glm::value_ptr(noClipSee));
                        const rhi::Uniform localLight = rhi::ProgramView(modelShaderProgram).find("u_LocalLight");
                        auto& reg = BlockRegistry::getInstance();
                        const std::function<BlockId(int, int, int)> blockAt = [&](int x, int y, int z) { return world.getBlockAt(glm::ivec3(x, y, z)); };
                        const bool cullWas = rhi::cullEnabled();
                        const rhi::CullState seeCull = rhi::saveCull();
                        rhi::setBlend(rhi::Blend::Alpha); rhi::setCull(false); rhi::setDepthWrite(false);
                        // Like Minecraft (whose glass layer has culling off), both faces of a pane's thin slab are drawn: the near frame and, faintly
                        // behind it, the far one. pane_one_sided = 1 in settings.txt drops the faces turned away instead (the old behaviour).
                        static const bool paneOneSided = settingInt("pane_one_sided", 0) == 1;
                        const glm::vec3 camPosSee(glm::inverse(view)[3]);
                        rhi::ProgramView oneSided(modelShaderProgram);
                        const auto seeT0 = renderprof::Clock::now();
                        if (renderprof::enabled()) renderprof::c().seeCells = g_SeeModelCells.size();
                        for (const glm::ivec4& cell : g_SeeModelCells) {
                            const BlockId id = world.getBlockAt(glm::ivec3(cell.x, cell.y, cell.z));
                            if (id == 0) continue;
                            const BlockProperty& prop = reg.getBlock(id);
                            if (prop.modelPath.empty()) continue;
                            // cull = true: one-sided faces (panes). A model's faces are wound the other way round from the chunk meshes', so the
                            // winding is flipped for them; otherwise both sides show
                            if (prop.cullModel && paneOneSided) {
                                // Winding-independent: the shader drops faces whose normal points away from the camera (u_OneSided), so no
                                // graphics card or path can show the wrong side. (Culling by winding came out inside out on some Vulkan cards.)
                                rhi::setCull(false);
                                oneSided.setVec4("u_OneSided", camPosSee.x, camPosSee.y, camPosSee.z, 1.0f);
                            }
                            else { rhi::setCull(false); oneSided.setVec4("u_OneSided", 0.0f, 0.0f, 0.0f, 0.0f); }
                            loadAndDrawBlockModel(prop, cell.x, cell.y, cell.z, static_cast<uint8_t>(cell.w), modelShaderProgram, localLight, "", prop.connects() ? &blockAt : nullptr);
                        }
                        oneSided.setVec4("u_OneSided", 0.0f, 0.0f, 0.0f, 0.0f);
                        if (renderprof::enabled()) renderprof::c().seeMs.add(renderprof::msSince(seeT0));
                        rhi::setDepthWrite(true); rhi::restoreCull(seeCull); (void)cullWas;
                        rhi::useProgram(shaderProgram);
                    }
                    // Spotlight beams in the air (Spotlights.h), over everything
                    g_Spotlights.drawBeams(proj * view, glm::vec3(glm::inverse(view)[3]), g_Voxels,
                                           static_cast<float>(glfwGetTime()), g_TextureArrayID);
                    // Bloom (Settings; only where the graphics card can take it): bright things glow
                    // Sun shafts (High): light in the air where the sun gets past leaves and edges
                    // (under water too: beams of sunlight in the water)
                    if (g_LightQuality >= 2 && g_SunShaftStrength > 0.0f && sunDir.y > 0.02f &&
                        dimType.showSun) {
                        const float up = glm::smoothstep(0.02f, 0.2f, sunDir.y);
                        const glm::vec3 day(1.0f, 0.98f, 0.92f), sunset(1.0f, 0.62f, 0.32f);
                        const glm::vec3 sunCol = glm::mix(sunset, day, glm::clamp(sunDir.y + 0.15f, 0.0f, 1.0f));
                        const float rain = g_LightingSystem ? g_LightingSystem->weatherRainIntensity : 0.0f;
                        SunShaftParams shaftParams = g_SunShaftParams;     // (the player's Sun Shine slider scales the sun's own glow)
                        shaftParams.sunShine *= g_SunShineAmount;
                        shaftParams.sunHalo *= g_SunShineAmount;
                        g_SunShafts.apply(width, height, glm::inverse(proj * view), glm::vec3(glm::inverse(view)[3]), sunDir,
                                          sunCol, g_SunShaftStrength * up * (1.0f - 0.7f * glm::clamp(rain, 0.0f, 1.0f)), g_Voxels, shaftParams);
                    }
                    // Light wells (LightWells.h): coloured shafts falling from lenses a mod placed (sky.set_light_wells)
                    if (g_LightWells.active(glfwGetTime())) {
                        static renderprof::GpuTimer lwTimer;
                        lwTimer.begin();
                        g_LightWells.apply(width, height, glm::inverse(proj * view), glm::vec3(glm::inverse(view)[3]),
                                           static_cast<float>(glfwGetTime()));
                        const double lwMs = lwTimer.end();
                        if (lwMs >= 0.0) renderprof::c().gpuLightWells.add(lwMs);
                        renderprof::c().lightWellLevel = g_LightWells.quality();
                    }
                    // (fading out through the fog: bright distant fog and sky don't glow)
                    if (g_BloomOn && g_GpuCaps.bloom) {
                        const float fadeEnd = fogOn ? (fogExp ? 2.0f / std::max(fogDensity, 1e-4f) : fogEnd) : loadedEdge;
                        const float fadeStart = fogOn ? (fogExp ? 0.0f : fogStart * 0.6f) : loadedEdge * 0.6f;
                        // (with the realistic look, sunlit sand and snow are already near white: only
                        // what's brighter than that - lamps, glints, the sun's edge - glows)
                        const float thr = g_LightQuality > 0 ? std::max(g_BloomThreshold, g_BloomParams.tracedMinThreshold) : g_BloomThreshold;
                        // (g_BloomAmount: the player's own Bloom Amount slider multiplies what the game chose)
                        const float str = (g_LightQuality > 0 ? g_BloomStrength * g_BloomParams.tracedStrengthScale : g_BloomStrength) * g_BloomAmount;
                        g_Bloom.apply(width, height, str, thr, fadeStart, fadeEnd, 0.1f, 500.0f, g_BloomParams);
                    }
                    rhi::useProgram(shaderProgram);
                    rhi::ProgramView(shaderProgram).setInt("u_VoxelLight", 0);
                    rhi::ProgramView(shaderProgram).setInt("u_SSR", 0);
                    rhi::setBlend(rhi::Blend::Alpha);
                }

                // Outline boxes mods asked for (engine.set_outline): solid where they're in view, and
                // faintly through whatever is in front of them, so a selection can always be found
                if (!g_Outlines.empty() || g_ChunkBorders) {
                    static rhi::VertexBuffer& olBuf = *new rhi::VertexBuffer;
                    if (!olBuf.valid()) {
                        const float e[] = {   // the 12 edges of a unit cube (0..1)
                            0,0,0, 1,0,0,  1,0,0, 1,1,0,  1,1,0, 0,1,0,  0,1,0, 0,0,0,
                            0,0,1, 1,0,1,  1,0,1, 1,1,1,  1,1,1, 0,1,1,  0,1,1, 0,0,1,
                            0,0,0, 0,0,1,  1,0,0, 1,0,1,  1,1,0, 1,1,1,  0,1,0, 0,1,1 };
                        olBuf.setLayout(3, { {0, 3, 0} });
                        olBuf.setData(e, sizeof(e) / sizeof(float));
                    }
                    rhi::useProgram(wireframeProgram);
                    rhi::ProgramView(wireframeProgram).setMat4("projection", glm::value_ptr(proj));
                    rhi::ProgramView(wireframeProgram).setMat4("view", glm::value_ptr(view));
                    const rhi::Uniform olModel = rhi::ProgramView(wireframeProgram).find("model");
                    const rhi::Uniform olColor = rhi::ProgramView(wireframeProgram).find("u_Color");
                    rhi::setCull(false);
                    rhi::setBlend(rhi::Blend::Alpha);
                    rhi::setDepthWrite(false);
                    rhi::setLineWidth(2.0f);
                    for (int pass = 0; pass < 2; ++pass) {
                        if (pass == 0) rhi::setDepthTest(false); else { rhi::setDepthTest(true); rhi::setDepthFuncLessEqual(true); }
                        for (const auto& [key, b] : g_Outlines) {
                            glm::mat4 m = glm::translate(glm::mat4(1.0f), b.mn - glm::vec3(0.004f));
                            m = glm::scale(m, b.mx - b.mn + glm::vec3(0.008f));   // (a hair bigger: never inside the blocks' faces)
                            olModel.setMat4(glm::value_ptr(m));
                            olColor.setVec4(b.color.r, b.color.g, b.color.b, pass == 0 ? b.color.a * 0.3f : b.color.a);
                            olBuf.drawLines(0, 24);
                        }
                        if (g_ChunkBorders) {   // (your chunk in blue, a box every 16 blocks up; its neighbours' corners in yellow)
                            const int cx = static_cast<int>(std::floor(player.position.x / 16.0f)) * 16;
                            const int cz = static_cast<int>(std::floor(player.position.z / 16.0f)) * 16;
                            const int cy = static_cast<int>(std::floor(player.position.y / 16.0f)) * 16;
                            const float faint = pass == 0 ? 0.3f : 1.0f;
                            const auto box = [&](glm::vec3 at, glm::vec3 size, float r, float g, float b) {
                                glm::mat4 m = glm::scale(glm::translate(glm::mat4(1.0f), at), size);
                                olModel.setMat4(glm::value_ptr(m));
                                olColor.setVec4(r, g, b, faint);
                                olBuf.drawLines(0, 24);
                            };
                            for (int y = cy - 32; y <= cy + 32; y += 16) box({cx, y, cz}, {16, 16, 16}, 0.2f, 0.4f, 1.0f);
                            for (int x = -16; x <= 32; x += 16)
                                for (int z = -16; z <= 32; z += 16)
                                    if ((x != 0 && x != 16) || (z != 0 && z != 16))
                                        box({cx + x, cy - 32, cz + z}, {0.001f, 80, 0.001f}, 1.0f, 0.9f, 0.2f);
                        }
                    }
                    rhi::setDepthTest(true);
                    rhi::setDepthFuncLessEqual(false);
                    rhi::setDepthWrite(true);
                }

                // The cracks on one block: the player's own digging, and any a game shows (engine.set_block_crack)
                auto drawCrack = [&](const glm::mat4& model, float progress) {
                    rhi::setBlend(rhi::Blend::Alpha);
                    rhi::setDepthTest(true);
                    rhi::setDepthWrite(false);
                    rhi::setCull(false);
                        const float p = glm::clamp(progress, 0.0f, 0.999f);
                        rhi::setBlend(rhi::Blend::Alpha);
                        rhi::setDepthWrite(false);
                        if (g_CrackTexture != 0) {
                            static unsigned int crackProg = 0;
                            static rhi::VertexBuffer& texBuf = *new rhi::VertexBuffer;
                            if (crackProg == 0) {
                                const char* vs = "#version 330 core\n"
                                    "layout (location = 0) in vec3 aPos; layout (location = 1) in vec2 aUV;\n"
                                    "uniform mat4 u_MVP; uniform float u_Stage; uniform float u_Stages; out vec2 vUV;\n"
                                    "void main() { vUV = vec2(aUV.x, (u_Stage + aUV.y) / u_Stages); gl_Position = u_MVP * vec4(aPos, 1.0); }\n";
                                const char* fs = "#version 330 core\n"
                                    "in vec2 vUV; out vec4 FragColor; uniform sampler2D u_Tex;\n"
                                    "void main() { vec4 c = texture(u_Tex, vUV); if (c.a < 0.02) discard; FragColor = c; }\n";
                                crackProg = rhi::createProgramHandle("crack", vs, fs);
                                // 6 faces x 2 triangles, each face with its own 0..1 picture
                                const float h = 0.503f;
                                const float faces[6][4][3] = {
                                    {{ h,-h, h},{ h,-h,-h},{ h, h,-h},{ h, h, h}}, {{-h,-h,-h},{-h,-h, h},{-h, h, h},{-h, h,-h}},
                                    {{-h, h, h},{ h, h, h},{ h, h,-h},{-h, h,-h}}, {{-h,-h,-h},{ h,-h,-h},{ h,-h, h},{-h,-h, h}},
                                    {{-h,-h, h},{ h,-h, h},{ h, h, h},{-h, h, h}}, {{ h,-h,-h},{-h,-h,-h},{-h, h,-h},{ h, h,-h}} };
                                const float uv[4][2] = { {0, 1}, {1, 1}, {1, 0}, {0, 0} };
                                const int order[6] = { 0, 1, 2, 0, 2, 3 };
                                float v[6 * 6 * 5];
                                int n = 0;
                                for (int f = 0; f < 6; ++f) for (int i : order) {
                                    v[n++] = faces[f][i][0]; v[n++] = faces[f][i][1]; v[n++] = faces[f][i][2];
                                    v[n++] = uv[i][0]; v[n++] = uv[i][1];
                                }
                                texBuf.setLayout(5, { {0, 3, 0}, {1, 2, 3} });
                                texBuf.setData(v, sizeof(v) / sizeof(float));
                            }
                            const glm::mat4 mvp = proj * view * model;
                            rhi::useProgram(crackProg);
                            rhi::ProgramView(crackProg).setMat4("u_MVP", glm::value_ptr(mvp));
                            rhi::ProgramView(crackProg).setFloat("u_Stage", std::floor(p * g_CrackStages));
                            rhi::ProgramView(crackProg).setFloat("u_Stages", static_cast<float>(g_CrackStages));
                            rhi::bindNativeTexture(0, g_CrackTexture);
                            rhi::ProgramView(crackProg).setInt("u_Tex", 0);
                            texBuf.drawTriangles(0, 36);
                        } else {
                            static rhi::VertexBuffer& crackBuf = *new rhi::VertexBuffer;
                            if (!crackBuf.valid()) {
                                // 36 vertices: the 6 faces of a cube, a hair bigger than the block
                                const float h = 0.502f;
                                const float c[8][3] = { {-h,-h,-h},{h,-h,-h},{h,h,-h},{-h,h,-h},{-h,-h,h},{h,-h,h},{h,h,h},{-h,h,h} };
                                const int f[36] = { 0,1,2, 0,2,3,  4,6,5, 4,7,6,  0,4,5, 0,5,1,  3,2,6, 3,6,7,  0,3,7, 0,7,4,  1,5,6, 1,6,2 };
                                float v[108];
                                for (int i = 0; i < 36; ++i) for (int k = 0; k < 3; ++k) v[i * 3 + k] = c[f[i]][k];
                                crackBuf.setLayout(3, { {0, 3, 0} });
                                crackBuf.setData(v, sizeof(v) / sizeof(float));
                            }
                            const float stage = std::floor(p * 10.0f) / 10.0f;   // like Minecraft's 10 stages
                            rhi::ProgramView(wireframeProgram).setVec4("u_Color", 0.05f, 0.04f, 0.03f, 0.08f + stage * 0.55f);
                            crackBuf.drawTriangles(0, 36);
                        }
                    rhi::setDepthWrite(true);
                };

                if (isCursorDisabled && (!g_ChatSystem || !g_ChatSystem->isOpen) && rayResult.hit) {
                    rhi::useProgram(wireframeProgram);
                    // The outline fits the block's shape: a full cube, or a door's panel (DoorShape.h)
                    glm::vec3 selMin(0.0f), selMax(1.0f);
                    {
                        const BlockId selId = world.getBlockAt(rayResult.blockPos);

                        const std::string& selPattern = selId ? BlockRegistry::getInstance().getBlock(selId).pattern : std::string();
                        if (selId != 0 && selPattern == "door") {
                            door::box(world.getMetadataAt(rayResult.blockPos), selMin, selMax);
                        } else if (selId != 0 && selPattern == "mirror") {
                            mirror::bounds(world.getMetadataAt(rayResult.blockPos), selMin, selMax);
                        } else if (selId != 0 && selPattern == "chisel") {
                            // the box around the solid bits
                            shape::Box cb[shape::kMaxBoxes];
                            const int cn = chisel::cellBoxes(world.getBlockTextAt(rayResult.blockPos), cb, shape::kMaxBoxes);
                            if (cn > 0) {
                                selMin = cb[0].mn; selMax = cb[0].mx;
                                for (int i = 1; i < cn; ++i) { selMin = glm::min(selMin, cb[i].mn); selMax = glm::max(selMax, cb[i].mx); }
                            }
                        } else if (selId != 0 && sign::isSign(selPattern)) {
                            sign::bounds(selPattern, world.getMetadataAt(rayResult.blockPos), selMin, selMax);
                        } else if (selId != 0 && BlockRegistry::getInstance().getBlock(selId).hasSelectionBox && !shape::isPartial(BlockRegistry::getInstance().getBlock(selId))) {
                            selMin = BlockRegistry::getInstance().getBlock(selId).selMin;      // selection_box (SelectionBox.h)
                            selMax = BlockRegistry::getInstance().getBlock(selId).selMax;
                            modelblock::box(BlockRegistry::getInstance().getBlock(selId), world.getMetadataAt(rayResult.blockPos), selMin, selMax);
                            shape::growArms(BlockRegistry::getInstance().getBlock(selId), [&](int dx, int dy, int dz, BlockId& id, uint8_t& m) {
                                const glm::ivec3 at = rayResult.blockPos + glm::ivec3(dx, dy, dz);
                                id = world.getBlockAt(at); m = world.getMetadataAt(at); return true; }, selMin, selMax);
                        } else if (selId != 0 && shape::isPartial(BlockRegistry::getInstance().getBlock(selId))) {
                            // slabs and stairs: the box around their parts (BlockShape.h)
                            const glm::ivec3 sp = rayResult.blockPos;
                            auto get = [&](int dx, int dy, int dz, BlockId& id, uint8_t& m) {

                                id = world.getBlockAt({sp.x + dx, sp.y + dy, sp.z + dz});
                                m = world.getMetadataAt({sp.x + dx, sp.y + dy, sp.z + dz});
                                return true;
                            };
                            shape::bounds(BlockRegistry::getInstance().getBlock(selId), world.getMetadataAt(sp), get, selMin, selMax);
                        }
                    }
                    glm::mat4 model = glm::translate(glm::mat4(1.0f), glm::vec3(rayResult.blockPos) + (selMin + selMax) * 0.5f);
                    model = glm::scale(model, (selMax - selMin) + glm::vec3(0.002f));   // a hair bigger: no z-fighting
                    rhi::ProgramView(wireframeProgram).setMat4("projection", glm::value_ptr(proj));
                    rhi::ProgramView(wireframeProgram).setMat4("view", glm::value_ptr(view));
                    rhi::ProgramView(wireframeProgram).setMat4("model", glm::value_ptr(model));

                    rhi::setDepthTest(true);
                    rhi::setDepthFuncLessEqual(false);
                    rhi::setDepthWrite(true);
                    rhi::setBlend(rhi::Blend::Alpha);
                    rhi::setCull(false);
                    rhi::setLineWidth(2.0f);

                    static rhi::VertexBuffer& boxBuf = *new rhi::VertexBuffer;
                    if (!boxBuf.valid()) {
                        float vertices[] = {
                            -0.5f, -0.5f, -0.5f,  0.5f, -0.5f, -0.5f,
                             0.5f, -0.5f, -0.5f,  0.5f,  0.5f, -0.5f,
                             0.5f,  0.5f, -0.5f, -0.5f,  0.5f, -0.5f,
                            -0.5f,  0.5f, -0.5f, -0.5f, -0.5f, -0.5f,

                            -0.5f, -0.5f,  0.5f,  0.5f, -0.5f,  0.5f,
                             0.5f, -0.5f,  0.5f,  0.5f,  0.5f,  0.5f,
                             0.5f,  0.5f,  0.5f, -0.5f,  0.5f,  0.5f,
                            -0.5f,  0.5f,  0.5f, -0.5f, -0.5f,  0.5f,

                            -0.5f, -0.5f, -0.5f, -0.5f, -0.5f,  0.5f,
                             0.5f, -0.5f, -0.5f,  0.5f, -0.5f,  0.5f,
                             0.5f,  0.5f, -0.5f,  0.5f,  0.5f,  0.5f,
                            -0.5f,  0.5f, -0.5f, -0.5f,  0.5f,  0.5f
                        };
                        boxBuf.setLayout(3, { {0, 3, 0} });
                        boxBuf.setData(vertices, sizeof(vertices) / sizeof(float));
                    }

                    rhi::ProgramView(wireframeProgram).setVec4("u_Color", 0.0f, 0.0f, 0.0f, 0.4f);   // (thin and see-through, as in Minecraft)
                    boxBuf.drawLines(0, 24);
                    rhi::setBlend(rhi::Blend::None);

                    // Survival digging: the crack picture (engine.set_dig_crack_texture) grows stage by
                    // stage over the block; without one, the block darkens in steps
                    if (g_Dig.active && g_Dig.progress > 0.0f && g_Dig.pos == glm::ivec3(rayResult.blockPos))
                        drawCrack(model, g_Dig.progress);
                    // Restore the state the rest of the frame expects (culling was off before)
                    rhi::setCull(false);
                    rhi::setBlend(rhi::Blend::Alpha);
                }
                if (!g_BlockCracks.empty()) {
                    const double now = glfwGetTime();
                    for (auto it = g_BlockCracks.begin(); it != g_BlockCracks.end(); ) {
                        const BlockCrack& c = it->second;
                        if (now > c.until || world.getBlockAt(c.pos) == 0) { it = g_BlockCracks.erase(it); continue; }
                        rhi::useProgram(wireframeProgram);
                        rhi::ProgramView(wireframeProgram).setMat4("projection", glm::value_ptr(proj));
                        rhi::ProgramView(wireframeProgram).setMat4("view", glm::value_ptr(view));
                        const glm::mat4 at = glm::scale(glm::translate(glm::mat4(1.0f), glm::vec3(c.pos) + glm::vec3(0.5f)), glm::vec3(1.002f));
                        rhi::ProgramView(wireframeProgram).setMat4("model", glm::value_ptr(at));
                        drawCrack(at, c.progress);
                        ++it;
                    }
                    rhi::setBlend(rhi::Blend::Alpha);
                }

                // Weather: rain/snow around the camera (not underwater), then lightning flashes
                // (a dimension with a ceiling, or without the overworld's sky, has no weather)
                const bool weatherHere = dimType.showWeather;
                {
                    WeatherEffects::ColumnQuery query;   // which kind of weather falls where (sky.set_precipitation column =)
                    const sol::object fn = lua["__bs_precip_column"];
                    if (fn.is<sol::protected_function>() && g_Weather.precipitation().intensity > 0.0f) {
                        const sol::protected_function column = fn.as<sol::protected_function>();
                        query = [column](int x, int z, int y) {
                            const sol::protected_function_result r = column(x, z, y);
                            if (!r.valid()) return 1;
                            const sol::optional<std::string> name = r.get<sol::optional<std::string>>();
                            if (!name) return 0;
                            return *name == g_Weather.other().type ? 2 : *name == g_Weather.precipitation().type ? 1 : 0;
                        };
                    }
                    g_Weather.update(g_Paused ? 0.0f : deltaTime, eyePos, world, query);
                }
                if (blend < 0.5f && weatherHere) {
                    g_Weather.drawPrecipitation(view, proj, eyePos, glm::clamp(sunDir.y * 2.0f + 0.5f, 0.0f, 1.0f));
                }
                if (blend < 0.5f && weatherHere) g_Weather.drawBolts(view, proj, eyePos);
                if (weatherHere) g_Weather.drawFlash();

                // The world's thumbnail: this frame's picture, before the hand and HUD go on it. Only taken when the
                // player leaves (Quit to Title / closing the game): see g_ThumbQuit in EngineCore.h
                if (g_ThumbQuit == 1) {
                    if (g_Client.state() != GameClient::State::Joined) saveWorldThumbnail(width, height);
                    g_ThumbQuit = 2;
                }

                // Shader packs read how far away things are: kept now, before the hand is drawn over it
                g_ShaderPacks.captureDepth(width, height);

                // ---------------- First-person hand (FirstPerson.h) ----------------
                {
                    // Walking speed for the bob; "on the ground" by vertical speed, as the grounded
                    // flag flickers frame to frame while standing. Updated in third person too, so
                    // the swing keeps time for the player model (engine.get_swing).
                    // (not walking at all while a screen has the mouse - inventory, chat, a form - because player.update() is not called
                    // then and the last velocity would stay: the camera kept bobbing as if sprinting)
                    const bool playerSteered = isCursorDisabled && (!g_ChatSystem || !g_ChatSystem->isOpen);
                    const float walkSpeed = (g_Paused || !playerSteered) ? 0.0f : glm::length(glm::vec2(player.velocity.x, player.velocity.z));
                    // (flying counts as off the ground: no bob, like Minecraft - flying level would
                    // otherwise look like walking at flying speed)
                    const bool onGround = !g_Flying && std::fabs(player.velocity.y) < 0.6f;
                    g_FirstPerson.glint = g_Hotbar && itemglint::forSlot(g_Hotbar->activeSlot, g_Hotbar->getActiveBlockId());
                    g_FirstPerson.update(deltaTime, g_Hotbar ? g_Hotbar->getActiveBlockId() : 0,
                                         g_Hotbar ? g_Hotbar->activeSlot : 0, walkSpeed, onGround,
                                         player.yaw, player.pitch);
                    // the offhand: its own hand on the other side, drawn only while something is in it
                    {
                        const HotbarSlot oh = g_Hotbar ? g_Hotbar->getOffhand() : HotbarSlot{};
                        const BlockId offId = oh.count > 0 ? oh.blockId : 0;
                        g_FirstPersonOff.showEmptyHand = false;
                        g_FirstPersonOff.bobEnabled = g_FirstPerson.bobEnabled;
                        g_FirstPersonOff.glint = offId != 0 && itemglint::has(BlockRegistry::getInstance().getBlock(offId).name, oh.meta);
                        g_FirstPersonOff.update(deltaTime, offId, 1000, walkSpeed, onGround, player.yaw, player.pitch);
                        g_FirstPersonOff.look = offId != 0 ? modelitem::lookOf(oh.meta) : std::string();
                        g_FirstPerson.look = g_Hotbar && g_Hotbar->getActiveBlockId() != 0
                            ? modelitem::lookOf(g_Hotbar->getSlot(g_Hotbar->activeSlot).meta) : std::string();
                    }
                    std::shared_ptr<AnimatedModel> fpModel;
                    sol::object modelObj = lua["g_PlayerModel"];
                    if (modelObj.is<std::shared_ptr<AnimatedModel>>()) fpModel = modelObj.as<std::shared_ptr<AnimatedModel>>();
                    const uint16_t here = world.getLightAt(glm::ivec3(glm::floor(eyePos)));
                    const glm::vec4 handLight(light::sky(here) / 15.0f, light::red(here) / 15.0f,
                                              light::green(here) / 15.0f, light::blue(here) / 15.0f);
                    if (gamemodes::local().invisible) {
                        // (an unseen player - spectator - has no hand and holds nothing)
                    } else if (!g_ThirdPerson && !g_HudHidden && !g_HandHidden && !camera::director().hidesHand()) {
                        // (a shader pack needs to know where the hand is: one depth for both hands, read before it is cleared)
                        g_FirstPersonKeepsDepth = g_ShaderPacks.wantsDepth();
                        if (g_FirstPersonKeepsDepth) rhi::clearDepth();
                        if (!g_MainHandViewHidden)
                            g_FirstPerson.render(shaderProgram, modelShaderProgram, g_TextureArrayID, width, height,
                                                 handLight, fpModel, settingInt("main_hand", 0) == 1);
                        if (g_Hotbar && g_Hotbar->getOffhandBlockId() != 0 && !g_OffhandViewHidden)
                            g_FirstPersonOff.render(shaderProgram, modelShaderProgram, g_TextureArrayID, width, height,
                                                    handLight, fpModel, settingInt("main_hand", 0) != 1);
                        if (g_FirstPersonKeepsDepth) {
                            g_ShaderPacks.captureHandDepth(width, height);
                            rhi::clearDepth();
                            g_FirstPersonKeepsDepth = false;
                        }
                    } else if (fpModel) {
                        // F5: what's held, in the player model's hand (placed as the model is drawn)
                        glm::mat4 modelWorld = glm::translate(glm::mat4(1.0f), player.position);
                        modelWorld = glm::rotate(modelWorld, glm::radians(-player.yaw - 90.0f), glm::vec3(0.0f, 1.0f, 0.0f));
                        g_FirstPerson.renderThirdPerson(shaderProgram, g_TextureArrayID, view, proj, handLight,
                                                        fpModel, modelWorld, settingInt("main_hand", 0) == 1);
                        g_FirstPersonOff.renderThirdPerson(shaderProgram, g_TextureArrayID, view, proj, handLight,
                                                           fpModel, modelWorld, settingInt("main_hand", 0) != 1);
                        g_ShaderPacks.captureDepth(width, height);   // (again: what's held is part of the world here)
                    }
                }

                if (g_LightQuality > 0) g_BlockSmithShaders.apply(width, height, sunDir.y, BlockSmithShaders::lookForTier(g_LightQuality));
                g_ShaderPacks.apply(width, height, static_cast<float>(glfwGetTime()), sunDir.y,
                                    g_LightingSystem ? g_LightingSystem->weatherRainIntensity : 0.0f, blend, 0.1f, 500.0f);
                if (g_AntiAlias > 0) g_Fxaa.apply(width, height, g_AntiAlias);   // v86: smooth the finished 3D picture, before the HUD

                // ---------------- HUD ----------------
                rhi::setDepthTest(false);
                // F1 hides all of this (the crosshair, hotbar and HUDs), like Minecraft
                if (!g_HudHidden) {
                rhi::useProgram(uiProgram);
                // (no crosshair when the camera faces the player: it would point at nothing)
                if (isCursorDisabled && !g_ThirdPersonFront && (!g_ThirdPerson || g_ThirdPersonCrosshair) &&
                    (!g_ChatSystem || !g_ChatSystem->isOpen)) {

                    rhi::setLineWidth(2.0f);
                    crosshairBuf.drawLines(0, 4);
                    // the attack cooldown (engine.set_attack_speed): a short bar under the crosshair filling back up
                    if (attackcharge::on() && attackcharge::charge() < 0.999f) {
                        static rhi::VertexBuffer chargeBuf;
                        static bool made = false;
                        if (!made) { chargeBuf.setLayout(6, { {0, 2, 0}, {1, 4, 2} }); made = true; }
                        const float full = 0.03f, x1 = -full + 2.0f * full * attackcharge::charge();
                        std::vector<float> v;
                        auto line = [&v](float x0, float xb, float y, float grey, float a) {
                            v.insert(v.end(), { x0, y, grey, grey, grey, a, xb, y, grey, grey, grey, a });
                        };
                        for (float y : { -0.052f, -0.056f }) { line(-full, full, y, 0.25f, 0.8f); line(-full, x1, y, 1.0f, 0.9f); }
                        chargeBuf.setData(v.data(), v.size());
                        chargeBuf.drawLines(0, static_cast<int>(v.size() / 6));
                    }
                }

                // Mod drawing that belongs behind the hotbar and HUD (something held up in front
                // of the face): render_hud_under(W, H)
                {
                    sol::object under = lua["render_hud_under"];
                    if (under.valid() && under.get_type() == sol::type::function) {
                        g_Inventory.renderLuaScreen(window, lua, "render_hud_under", static_cast<float>(width),
                                                    static_cast<float>(height), uiProgram, texturedUIProgram);
                        rhi::setDepthTest(false);
                        rhi::useProgram(uiProgram);
                    }
                }

                // 1. Hotbar (background + 3D icons) - drawn BEFORE the inventory so the
                //    creative inventory always sits on top of it.
                // A game mode in which the hands can do nothing at all (spectator) has no hotbar
                const gamemodes::Mode& handMode = gamemodes::local();
                const bool noHands = !handMode.can_break && !handMode.can_place && !handMode.can_interact &&
                                     !handMode.flagged_break && !handMode.flagged_place;
                if (!noHands) {
                g_Hotbar->updateBuffers(width, height);
                g_Hotbar->renderSlots(uiProgram, texturedUIProgram);

                rhi::setDepthTest(true);
                rhi::useProgram(shaderProgram);
                rhi::ProgramView(shaderProgram).setInt("u_Unlit", 1);
                rhi::bindNativeTextureArray(0, g_TextureArrayID);
                useBlockPages(rhi::ProgramView(shaderProgram));
                rhi::ProgramView(shaderProgram).setInt("textureArray", 0);

                g_Hotbar->render3DIcons(shaderProgram, g_TextureArrayID);

                // Stack counts (more than 1) at the bottom right of each slot, white with a shadow,
                // like Minecraft
                if (g_FontRenderer) {
                    const Dimensions2D screen{width, height};
                    const Dimensions2D base = g_FontRenderer->baseSize();
                    const float rawCap = std::max(g_FontRenderer->capHeight(1.0f, base), 0.001f);
                    rhi::setDepthTest(false);
                    rhi::setBlend(rhi::Blend::Alpha);
                    rhi::useProgram(fontProgram);
                    for (int i = -1; i < g_Hotbar->slotCount; ++i) {          // (-1 = the offhand slot)
                        const HotbarSlot slot = i < 0 ? g_Hotbar->getOffhand() : g_Hotbar->getSlot(i);
                        if (slot.blockId == 0 || slot.count <= 1) continue;
                        float sx, sy, size;
                        hotbarSlotRect(*g_Hotbar, i, static_cast<float>(width), static_cast<float>(height), sx, sy, size);
                        const std::string text = std::to_string(slot.count);
                        const float capPx = std::max(7.0f, size * 0.3f);
                        const float f = capPx / rawCap;
                        const float scX = f * base.width / std::max(1, width), scY = f * base.height / std::max(1, height);
                        const float tw = g_FontRenderer->textWidth(text, scX, screen);
                        const float tx = std::round(sx + size - tw - size * 0.04f);
                        const float ty = std::round(sy + size - size * 0.04f);           // baseline
                        const float sh = std::max(1.0f, std::round(capPx / 7.0f));      // shadow offset
                        g_FontRenderer->renderText(fontProgram, text, tx + sh, ty + sh, scX, scY, glm::vec4(0.15f, 0.15f, 0.15f, 1.0f), screen);
                        g_FontRenderer->renderText(fontProgram, text, tx, ty, scX, scY, glm::vec4(1.0f), screen);
                    }
                }
                }   // !noHands

                renderprof::hitch::mark("scene_draw");
                rhi::setDepthTest(false);

                // HUD drawn by mods (hearts, hunger, air... see mods/survival): render_hud(W, H)
                {
                    sol::object hud = lua["render_hud"];
                    if (hud.valid() && hud.get_type() == sol::type::function) {
                        g_Inventory.renderLuaScreen(window, lua, "render_hud", static_cast<float>(width),
                                                    static_cast<float>(height), uiProgram, texturedUIProgram);
                        rhi::setDepthTest(false);
                    }
                    {   // the wear bars of tools (tools.show_wear_bar)
                        sol::object th = lua["__tools_hud"];
                        if (th.valid() && th.get_type() == sol::type::function) {
                            g_Inventory.renderLuaScreen(window, lua, "__tools_hud", static_cast<float>(width),
                                                        static_cast<float>(height), uiProgram, texturedUIProgram);
                            rhi::setDepthTest(false);
                        }
                    }
                }

                // The player's client mods' HUDs (minimap...), drawn on top of the game's
                if (g_ClientMods && g_ClientMods->active()) {
                    g_Inventory.renderLuaScreen(window, lua, "__client_hud", static_cast<float>(width),
                                                static_cast<float>(height), uiProgram, texturedUIProgram);
                    rhi::setDepthTest(false);
                }

                // "Saving world", bottom right, just after a save (singleplayer and the host)
                if (g_FontRenderer && glfwGetTime() < g_SavingShownUntil && currentVideoSetting("autosave_indicator") != 0) {
                    const Dimensions2D screen{width, height};
                    const glm::vec2 sc = uiTextScale(1.0f, screen);
                    const std::string text = "Saving world";
                    const float x = static_cast<float>(width) - g_FontRenderer->textWidth(text, sc.x, screen) - 16.0f;
                    const float y = static_cast<float>(height) - 16.0f;
                    rhi::useProgram(fontProgram);
                    g_FontRenderer->renderText(fontProgram, text, x + 2.0f, y + 2.0f, sc.x, sc.y, glm::vec4(0.1f, 0.1f, 0.1f, 0.85f), screen);
                    g_FontRenderer->renderText(fontProgram, text, x, y, sc.x, sc.y, glm::vec4(1.0f), screen);
                }

                // The held item's name above the hotbar for a moment after switching, like Minecraft
                if (g_ShowBlockNames && !noHands && g_FontRenderer && !g_Paused && !g_Inventory.isCreativeOpen() && !g_LuaInventoryOpen) {
                    const Dimensions2D screen{width, height};
                    const glm::vec2 sc = uiTextScale(1.0f, screen);
                    auto& names = BlockRegistry::getInstance();
                    auto shadowed = [&](const std::string& t, float x, float y, glm::vec2 s, glm::vec4 c) {
                        g_FontRenderer->renderText(fontProgram, t, x + 2.0f, y + 2.0f, s.x, s.y, glm::vec4(0.1f, 0.1f, 0.1f, c.a * 0.85f), screen);
                        g_FontRenderer->renderText(fontProgram, t, x, y, s.x, s.y, c, screen);
                    };
                    rhi::useProgram(fontProgram);
                    if (g_Hotbar) {
                        const BlockId held = g_Hotbar->getActiveBlockId();

                        if (held != g_HeldNameFor || g_Hotbar->activeSlot != g_HeldNameSlot) {
                            g_HeldNameFor = held;
                            g_HeldNameSlot = g_Hotbar->activeSlot;
                            g_HeldNameSince = glfwGetTime();
                        }
                        const double age = glfwGetTime() - g_HeldNameSince;
                        if (held != 0 && age < 2.0) {
                            const float alpha = static_cast<float>(std::min(1.0, (2.0 - age) / 0.5));
                            float hx = 0, hy = 0, hw = 0, hh = 0;
                            hotbarScreenRect(*g_Hotbar, static_cast<float>(width), static_cast<float>(height), hx, hy, hw, hh);
                            const std::string t = blockDisplayName(names.getBlock(held));
                            const float tw = g_FontRenderer->textWidth(t, sc.x, screen);
                            shadowed(t, std::round((width - tw) * 0.5f), std::round(hy - 14.0f), sc, glm::vec4(1.0f, 1.0f, 1.0f, alpha));
                        }
                    }
                }
                }   // !g_HudHidden

                // v43: the camera director's letterbox bars (they stay when the HUD is hidden)
                if (camera::director().bars() > 0.0f) {
                    g_Inventory.renderLuaScreen(window, lua, "render_camera_bars", static_cast<float>(width), static_cast<float>(height),
                                                uiProgram, texturedUIProgram);
                    rhi::setDepthTest(false);
                }

                // Chat under an open inventory (it is drawn first and the inventory covers it); typing in it keeps it on top
                const bool chatUnderInventory = (g_Inventory.isCreativeOpen() || g_LuaInventoryOpen) && g_ChatSystem && !g_ChatSystem->isOpen;
                if (chatUnderInventory) {
                    resetUIRenderState();
                    g_ChatSystem->renderChatOverlay(g_FontRenderer, fontProgram, width, height);
                }

                // 2. Creative inventory (drawn by inventory.lua)
                g_Inventory.renderCreativeInventory(window, lua, static_cast<float>(width), static_cast<float>(height), uiProgram, texturedUIProgram);
                rhi::setDepthTest(false);

                // 3. A mod's inventory screen (render_inventory), with ui.* drawing available
                {
                    sol::object inv = lua["render_inventory"];
                    if (inv.valid() && inv.get_type() == sol::type::function) {
                        g_Inventory.renderLuaScreen(window, lua, "render_inventory", static_cast<float>(width),
                                                    static_cast<float>(height), uiProgram, texturedUIProgram);
                        rhi::setDepthTest(false);
                    }
                }

                // 4. Pause menu (pause_menu.lua), or Settings if opened from it (settings_menu.lua)
                if (g_Paused) {
                    g_Inventory.renderLuaScreen(window, lua, (g_ClientMods && g_ClientMods->screenOpen()) ? "__client_screen_render" : g_SettingsInGame ? "render_settings" : "render_pause_menu",
                                                static_cast<float>(width), static_cast<float>(height),
                                                uiProgram, texturedUIProgram);
                    rhi::setDepthTest(false);
                }

                // Name tags above other players (multiplayer)
                {
                    const net::PlayerMap& others = playersHere();
                    if (!others.empty() && g_FontRenderer) {
                        resetUIRenderState();
                        rhi::useProgram(fontProgram);
                        const Dimensions2D screen{width, height};
                        const glm::vec3 camPos = glm::vec3(glm::inverse(view)[3]);
                        for (const auto& tag : PlayerAvatars::nameTags(others, view, proj, camPos, width, height)) {
                            bool unseen = false;       // a hidden player (engine.set_player_hidden) has no name tag either
                            for (const auto& [pid, pv] : others) if (pv.name == tag.text && pv.skin == skins::clearSkin()) unseen = true;
                            if (unseen || hiddenFromMe(tag.text)) continue;
                            // A game can colour a player's name and put a line under it: the shared value
                            // "nametag:<player>" = "RRGGBB|line" (either part may be empty), and then, if wanted,
                            // "|shown instead of the name|,viewer,viewer," (who sees no tag at all)
                            std::string style;
                            if (g_Client.state() == GameClient::State::Joined) style = g_Client.getShared("nametag:" + tag.text);
                            else if (const auto it = g_SharedValues.find("nametag:" + tag.text); it != g_SharedValues.end()) style = it->second;
                            glm::vec4 colour(1.0f);
                            std::string under;
                            const size_t bar = style.find('|');
                            std::string shown = tag.text;
                            if (bar != std::string::npos) {
                                under = style.substr(bar + 1);
                                const size_t second = under.find('|');
                                if (second != std::string::npos) {
                                    std::string label = under.substr(second + 1);
                                    under.resize(second);
                                    const size_t third = label.find('|');
                                    if (third != std::string::npos) {
                                        if (label.substr(third + 1).find("," + playerName() + ",") != std::string::npos) continue;
                                        label.resize(third);
                                    }
                                    if (!label.empty()) shown = label;
                                }
                                if (bar == 6) {
                                    const unsigned long rgb = std::strtoul(style.substr(0, 6).c_str(), nullptr, 16);
                                    colour = glm::vec4(((rgb >> 16) & 255) / 255.0f, ((rgb >> 8) & 255) / 255.0f, (rgb & 255) / 255.0f, 1.0f);
                                }
                            }
                            const float scale = 0.5f;
                            const auto line = [&](const std::string& text, float y, const glm::vec4& tint) {
                                const float x = tag.x - text.size() * 13.0f * scale * 0.5f;
                                g_FontRenderer->renderText(fontProgram, text, x + 2.0f, y + 2.0f, scale, scale,
                                                           glm::vec4(0.0f, 0.0f, 0.0f, 0.8f), screen);
                                g_FontRenderer->renderText(fontProgram, text, x, y, scale, scale, tint, screen);
                            };
                            line(shown, under.empty() ? tag.y : tag.y - 14.0f, colour);
                            if (!under.empty()) line(under, tag.y, glm::vec4(1.0f));
                        }
                    }
                }

                // Name tags above entities that have one (self:set_nametag), within 24 blocks
                if (g_FontRenderer) {
                    const glm::vec3 camPos = glm::vec3(glm::inverse(view)[3]);
                    const glm::mat4 vp = proj * view;
                    const Dimensions2D screen{width, height};
                    bool started = false;
                    for (const EntityView& v : entityViews) {
                        if (v.nametag.empty()) continue;
                        const glm::vec3 head = v.pos + glm::vec3(0.0f, v.height + 0.35f, 0.0f);
                        if (glm::distance(head, camPos) > 24.0f) continue;
                        const glm::vec4 clip = vp * glm::vec4(head, 1.0f);
                        if (clip.w <= 0.05f) continue;
                        const glm::vec3 ndc = glm::vec3(clip) / clip.w;
                        if (ndc.x < -1.2f || ndc.x > 1.2f || ndc.y < -1.2f || ndc.y > 1.2f) continue;
                        if (!started) { resetUIRenderState(); rhi::useProgram(fontProgram); started = true; }
                        const float scale = 0.5f;
                        const float tw = g_FontRenderer->textWidth(v.nametag, scale, screen);
                        const float x = (ndc.x * 0.5f + 0.5f) * width - tw * 0.5f;
                        const float y = (1.0f - (ndc.y * 0.5f + 0.5f)) * height;
                        g_FontRenderer->renderText(fontProgram, v.nametag, x + 2.0f, y + 2.0f, scale, scale, glm::vec4(0.0f, 0.0f, 0.0f, 0.8f), screen);
                        g_FontRenderer->renderText(fontProgram, v.nametag, x, y, scale, scale, glm::vec4(1.0f), screen);
                    }
                }

                // Player list while the Player List key (Tab) is held (drawn by player_list.lua)
                if (!g_Paused && (!g_ChatSystem || !g_ChatSystem->isOpen) && !g_Inventory.isCreativeOpen() &&
                    isActionDown(window, "player_list")) {
                    resetUIRenderState();
                    g_Inventory.renderLuaScreen(window, lua, "render_player_list",
                                                static_cast<float>(width), static_cast<float>(height),
                                                uiProgram, texturedUIProgram);
                }

                // F3 info: stays on screen even when this window isn't focused, so you can see
                // whether a background window is being slowed down
                if (g_ShowDebugInfo && g_FontRenderer) {
                    resetUIRenderState();
                    rhi::useProgram(fontProgram);
                    const Dimensions2D screen{width, height};
                    std::vector<std::string> lines;
                    lines.push_back("FPS: " + std::to_string(static_cast<int>(g_Fps)) +
                                    (glfwGetWindowAttrib(window, GLFW_FOCUSED) ? "" : "  (window not focused)"));
                    lines.push_back("GPU: " + g_GpuName);
                    if (g_Server.running()) lines.push_back("Hosting");
                    for (const auto& l : g_Server.running() ? g_Server.statsLines() : g_Client.statsLines()) {
                        if (g_Server.running() || g_Client.active()) lines.push_back(l);
                    }
                    char pos[96];
                    std::snprintf(pos, sizeof(pos), "XYZ: %.1f %.1f %.1f", player.position.x,
                                  player.position.y, player.position.z);
                    lines.push_back(pos);

                    {
                        const int bx = static_cast<int>(std::floor(player.position.x));
                        const int bz = static_cast<int>(std::floor(player.position.z));
                        static const sol::state* cachedLua = nullptr;
                        static unsigned cachedReset = 0;
                        static int cachedGeneration = -1;
                        static std::string cachedDimension, cachedGame, cachedBiome = "unavailable";
                        static int cachedX = 0, cachedY = 0, cachedZ = 0;
                        static std::string lastBiomeError;
                        static bool hasCache = false;
                        if (!hasCache || cachedLua != &lua || cachedReset != world.resetCount() ||
                            cachedGeneration != g_SessionGeneration ||
                            cachedDimension != world.dimension() || cachedGame != g_ActiveGameFolder ||
                            cachedX != bx || cachedY != static_cast<int>(std::floor(player.position.y)) || cachedZ != bz) {
                            cachedY = static_cast<int>(std::floor(player.position.y));
                            hasCache = true;
                            cachedLua = &lua;
                            cachedReset = world.resetCount();
                            cachedGeneration = g_SessionGeneration;
                            cachedDimension = world.dimension();
                            cachedGame = g_ActiveGameFolder;
                            cachedX = bx;
                            cachedZ = bz;
                            cachedBiome = "unavailable";
                            sol::protected_function getBiome = lua["get_biome"];
                            if (getBiome.valid()) {
                                sol::protected_function_result result = getBiome(bx, bz, cachedY);
                                if (!result.valid()) {
                                    sol::error err = result;
                                    if (lastBiomeError != err.what()) {
                                        lastBiomeError = err.what();
                                        std::cerr << "[Debug] get_biome: " << lastBiomeError << std::endl;
                                    }
                                } else if (result.get_type() == sol::type::string) {
                                    cachedBiome = result.get<std::string>();
                                    lastBiomeError.clear();
                                } else if (lastBiomeError != "get_biome returned a non-string value") {
                                    lastBiomeError = "get_biome returned a non-string value";
                                    std::cerr << "[Debug] " << lastBiomeError << std::endl;
                                }
                            }
                        }
                        lines.push_back("Biome: " + cachedBiome);
                    }
                    {   // where you stand, which way you face, the light there and what's about
                        const glm::ivec3 at(glm::floor(player.position));
                        auto down16 = [](int v) { return v >= 0 ? v / 16 : -((-v + 15) / 16); };
                        char buf[160];
                        std::snprintf(buf, sizeof(buf), "Block: %d %d %d   Chunk: %d, %d (inside it: %d %d)", at.x, at.y, at.z,
                                      down16(at.x), down16(at.z), at.x - down16(at.x) * 16, at.z - down16(at.z) * 16);
                        lines.push_back(buf);
                        const float yaw = std::remainder(player.yaw, 360.0f);
                        const char* way = (yaw >= -45.0f && yaw < 45.0f) ? "east (+X)" : (yaw >= 45.0f && yaw < 135.0f) ? "south (+Z)"
                                        : (yaw >= -135.0f && yaw < -45.0f) ? "north (-Z)" : "west (-X)";
                        std::snprintf(buf, sizeof(buf), "Facing: %s   (yaw %.1f, pitch %.1f)", way, yaw, player.pitch);
                        lines.push_back(buf);
                        const uint16_t l = world.getLightAt(at);
                        std::snprintf(buf, sizeof(buf), "Light: sky %d, block %d   Entities nearby: %d", light::sky(l),
                                      std::max({ light::red(l), light::green(l), light::blue(l) }), static_cast<int>(entityViews.size()));
                        lines.push_back(buf);
                        lines.push_back("Dimension: " + (world.dimension().empty() ? std::string("overworld") : world.dimension()));
                    }

                    // A game's own lines: get_debug_lines(x, y, z) returns a list of strings
                    {
                        sol::protected_function more = lua["get_debug_lines"];
                        if (more.valid()) {
                            static std::string lastDebugError;
                            sol::protected_function_result result = more(static_cast<int>(std::floor(player.position.x)),
                                                                         static_cast<int>(std::floor(player.position.y)),
                                                                         static_cast<int>(std::floor(player.position.z)));
                            if (!result.valid()) {
                                sol::error err = result;
                                if (lastDebugError != err.what()) {
                                    lastDebugError = err.what();
                                    std::cerr << "[Debug] get_debug_lines: " << lastDebugError << std::endl;
                                }
                            } else if (result.get_type() == sol::type::table) {
                                sol::table extra = result;
                                for (std::size_t i = 1; i <= extra.size() && i <= 32; ++i) {
                                    sol::optional<std::string> line = extra[i];
                                    if (line) lines.push_back(*line);
                                }
                            }
                        }
                    }

                    // What the crosshair is on, straight from the world's block data
                    if (rayResult.hit) {
                        const glm::ivec3 b(rayResult.blockPos.x, rayResult.blockPos.y, rayResult.blockPos.z);
                        const BlockId id = world.getBlockAt(b);

                        const uint8_t meta = world.getMetadataAt(b);
                        const BlockProperty& prop = BlockRegistry::getInstance().getBlock(id);
                        char buf[200];

                        lines.push_back("");
                        std::snprintf(buf, sizeof(buf), "Looking at: %s (id %d)", prop.name.c_str(), static_cast<int>(id));
                        lines.push_back(buf);

                        const glm::ivec3 n(rayResult.faceNormal);
                        const char* face = n.y > 0 ? "top" : n.y < 0 ? "bottom" : n.x > 0 ? "east (+X)"
                                         : n.x < 0 ? "west (-X)" : n.z > 0 ? "south (+Z)" : n.z < 0 ? "north (-Z)" : "?";
                        const glm::vec3 eye = player.eyePosition();
                        const float dist = glm::distance(eye, glm::vec3(b) + glm::vec3(0.5f));
                        std::snprintf(buf, sizeof(buf), "  Block %d %d %d, %s face, %.1f blocks away",
                                      b.x, b.y, b.z, face, dist);
                        lines.push_back(buf);

                        auto floorDiv16 = [](int v) { return v >= 0 ? v / 16 : -((-v + 15) / 16); };
                        const int cx = floorDiv16(b.x), cz = floorDiv16(b.z);
                        std::snprintf(buf, sizeof(buf), "  Chunk %d, %d (inside it: %d %d %d)  metadata %d",
                                      cx, cz, b.x - cx * 16, b.y, b.z - cz * 16, static_cast<int>(meta));
                        lines.push_back(buf);

                        std::string flags;
                        auto flag = [&flags](bool on, const char* name) {
                            if (on) flags += (flags.empty() ? "" : ", ") + std::string(name);
                        };
                        flag(prop.isWalkable, "solid");
                        flag(!prop.isWalkable, "walk-through");
                        flag(prop.isTransparent, "transparent");
                        flag(prop.isCutout, "cutout");
                        flag(prop.hasGravity, "falls");
                        flag(!prop.isSelectable, "not selectable");
                        flag(!prop.in_creative, "hidden from creative");
                        lines.push_back("  " + flags + "  (shape: " + (prop.pattern.empty() ? "cube" : prop.pattern) + ")");
                    } else {
                        lines.push_back("");
                        lines.push_back("Looking at: nothing in reach");
                    }
                    // The first block of any kind on the crosshair ray (even ones that can't be
                    // selected), to tell what an odd-looking block really is
                    {
                        glm::vec3 pnt = rayOrigin;
                        for (float t = 0.0f; t <= 6.0f; t += 0.05f, pnt = rayOrigin + rayDir * t) {
                            const glm::ivec3 c(static_cast<int>(std::floor(pnt.x)), static_cast<int>(std::floor(pnt.y)),
                                               static_cast<int>(std::floor(pnt.z)));
                            const BlockId rid = world.getBlockAt(c);

                            if (rid == 0) continue;
                            const auto& rp = BlockRegistry::getInstance().getBlock(rid);
                            char rbuf[200];
                            std::snprintf(rbuf, sizeof(rbuf), "Ray hits: %s (id %d) at %d %d %d, metadata %d, water id %d",
                                          rp.name.empty() ? "(no block with this id!)" : rp.name.c_str(),
                                          static_cast<int>(rid), c.x, c.y, c.z, static_cast<int>(world.getMetadataAt(c)),
                                          static_cast<int>(BlockRegistry::getInstance().getBlockId("water")));
                            lines.push_back(rbuf);
                            break;
                        }
                    }
                    // Fluid in front of the block (fluids can't be selected, so they're listed apart)
                    {
                        const FluidRayHit fl = raycastFluid(rayOrigin, rayDir, 6.0f, world);
                        if (fl.hit) {
                            const BlockId fid = world.getBlockAt(fl.pos);

                            const uint8_t fmeta = world.getMetadataAt(fl.pos);
                            const FluidCell fc = FluidRegistry::get().cell(fid, fmeta);
                            const std::string state = !fc ? "?" : fc.source ? "source" : fc.falling ? "falling"
                                : "flow level " + std::to_string(fc.level) + " of " + std::to_string(fc.fluid->spread);
                            char fbuf[200];
                            std::snprintf(fbuf, sizeof(fbuf), "Fluid: %s (block %s, id %d) at %d %d %d, %s, metadata %d",
                                          fc ? fc.fluid->name.c_str() : "?",
                                          BlockRegistry::getInstance().getBlock(fid).name.c_str(), static_cast<int>(fid),
                                          fl.pos.x, fl.pos.y, fl.pos.z, state.c_str(), static_cast<int>(fmeta));
                            lines.push_back(fbuf);
                            std::snprintf(fbuf, sizeof(fbuf), "  Fluids flowing: %zu cells", world.fluids().activeCount());
                            lines.push_back(fbuf);
                        }
                    }
                    const glm::vec2 sc = uiTextScale(0.8f, screen);
                    float y = 24.0f;
                    for (const auto& l : lines) {
                        g_FontRenderer->renderText(fontProgram, l, 11.0f, y + 1.0f, sc.x, sc.y, glm::vec4(0, 0, 0, 0.8f), screen);
                        g_FontRenderer->renderText(fontProgram, l, 10.0f, y, sc.x, sc.y, glm::vec4(1.0f), screen);
                        y += 20.0f;
                    }
                }

                // 5. Chat on top (unless it was drawn under an open inventory above)
                resetUIRenderState();
                if (g_ChatSystem && !chatUnderInventory) g_ChatSystem->renderChatOverlay(g_FontRenderer, fontProgram, width, height);

                rhi::setDepthTest(true);
            } else if (g_CurrentGameState == GameState::LOADING) {
                std::cout << "[ReloadDiag] GameState::LOADING progress=" << g_LoadingProgress << std::endl; std::cout.flush();
                resetUIRenderState();
                sol::object loadingScreen = lua["render_loading"];
                if (loadingScreen.valid() && loadingScreen.get_type() == sol::type::function) {
                    // loading.lua: the game's panorama behind, the rest drawn in Lua
                    g_LoadingBackdrop = g_MainMenu && g_MainMenu->renderBackdrop(width, height);
                    resetUIRenderState();
                    g_Inventory.renderLuaScreen(window, lua, "render_loading", static_cast<float>(width), static_cast<float>(height),
                                                uiProgram, texturedUIProgram);
                    rhi::setDepthTest(false);
                } else {
                    drawLoadingScreen(uiProgram, fontProgram, g_LoadingProgress, width, height);
                }
            } else if (g_CurrentGameState == GameState::WORLD_SELECT) {
                resetUIRenderState();
                if (g_MainMenu && g_MainMenu->renderBackdrop(width, height)) resetUIRenderState();
                g_Inventory.renderLuaScreen(window, lua, "render_world_select",
                                            static_cast<float>(width), static_cast<float>(height),
                                            uiProgram, texturedUIProgram);
            } else if (g_CurrentGameState == GameState::MULTIPLAYER) {
                resetUIRenderState();
                if (g_MainMenu && g_MainMenu->renderBackdrop(width, height)) resetUIRenderState();
                g_Inventory.renderLuaScreen(window, lua, "render_multiplayer",
                                            static_cast<float>(width), static_cast<float>(height),
                                            uiProgram, texturedUIProgram);
            } else if (g_CurrentGameState == GameState::MODS) {
                resetUIRenderState();
                g_Inventory.renderLuaScreen(window, lua, "render_mods",
                                            static_cast<float>(width), static_cast<float>(height),
                                            uiProgram, texturedUIProgram);
            } else if (g_CurrentGameState == GameState::LANGUAGE) {
                resetUIRenderState();
                g_Inventory.renderLuaScreen(window, lua, "render_language",
                                            static_cast<float>(width), static_cast<float>(height),
                                            uiProgram, texturedUIProgram);
            } else if (g_CurrentGameState == GameState::TEXTURE_PACKS) {
                resetUIRenderState();
                g_Inventory.renderLuaScreen(window, lua, "render_texture_packs",
                                            static_cast<float>(width), static_cast<float>(height),
                                            uiProgram, texturedUIProgram);
            } else if (g_CurrentGameState == GameState::SETTINGS) {
                resetUIRenderState();
                // From the title screen: over the game's panorama, turning behind it
                if (g_MainMenu && g_MainMenu->renderBackdrop(width, height)) resetUIRenderState();
                g_Inventory.renderLuaScreen(window, lua, "render_settings",
                                            static_cast<float>(width), static_cast<float>(height),
                                            uiProgram, texturedUIProgram);
            } else {
                // Gameplay leaves face culling / depth state behind, which hides the
                // font when coming back to the title screen. Reset it every frame.
                resetUIRenderState();

                int sw, sh;
                glfwGetFramebufferSize(window, &sw, &sh);
                double mx, my;
                glfwGetCursorPos(window, &mx, &my);
                scaleCursorToFramebuffer(window, mx, my, sw, sh);

                sol::object luaTitle = lua["render_main_menu"];
                if (g_MainMenu && luaTitle.valid() && luaTitle.get_type() == sol::type::function) {
                    // main_menu.lua draws the title screen; the game's panorama behind it is the engine's
                    g_MainMenu->renderBackdrop(sw, sh);
                    resetUIRenderState();
                    g_Inventory.renderLuaScreen(window, lua, "render_main_menu", static_cast<float>(sw), static_cast<float>(sh),
                                                uiProgram, texturedUIProgram);
                    rhi::setDepthTest(false);
                } else if (g_MainMenu) {
                    g_MainMenu->updateAndBuildBuffers(mx, my, sw, sh);
                    {   // what the mouse is on, for the narrator (on_title_hover in narrator.lua)
                        static std::string lastHover;
                        std::string hid, hlabel;
                        g_MainMenu->hoveredButton(hid, hlabel);
                        if (hid != lastHover) {
                            lastHover = hid;
                            if (!hid.empty()) callLuaUI(g_Lua, "on_title_hover", hid, hlabel);
                        }
                    }
                    if (g_FontRenderer) g_MainMenu->render(uiProgram, texturedUIProgram, fontProgram, *g_FontRenderer, sw, sh);
                }
            }

            // The controller's own pointer (like the legacy console editions) in menus while a controller is used (Gamepad.h)
            if (gamepad::showCursor()) {
                resetUIRenderState();
                g_Inventory.renderLuaScreen(window, lua, "render_gamepad_cursor",
                                            static_cast<float>(width), static_cast<float>(height),
                                            uiProgram, texturedUIProgram);
            }
            // The mouse cursor shape a Lua screen asked for this frame (ui.set_cursor)
            {
                static std::string current;
                static std::map<std::string, GLFWcursor*> cursors;
                std::string want = uidraw::takeCursorRequest();
                // (the new-version check: asked in the background; the title screen shows it)
                if (g_Updates) {
                    g_Updates->update(glfwGetTime());
                    if (g_Updates->takeNews()) {
                        const std::string line = g_Updates->summary();
                        // one line (the full details: the server's "update" command / the Lua info)
                        if (!line.empty()) std::cout << "[Update] " << line
                                                     << (g_Updates->info().checked ? "" : " (" + g_Updates->url() + ")") << std::endl;
                    }
                    if (g_MainMenu) {
                        const update::Info& u = g_Updates->info();
                        std::string notice;
                        if (u.required) notice = "Update required: " + u.latest;
                        else if (u.available) notice = "Update available: " + u.latest;
                        if (!notice.empty() && !u.download.empty()) notice += " - click to download";
                        g_MainMenu->setUpdateNotice(notice, u.required);
                    }
                }
                if (glfwGetInputMode(window, GLFW_CURSOR) != GLFW_CURSOR_NORMAL || want == "arrow") want.clear();
                if (gamepad::showCursor() && glfwGetInputMode(window, GLFW_CURSOR) == GLFW_CURSOR_NORMAL) want = "__blank";   // (we draw our own)
                if (want != current) {
                    current = want;
                    GLFWcursor* cursor = nullptr;
                    if (!want.empty()) {
                        auto it = cursors.find(want);
                        if (it == cursors.end()) {
                            int shape = 0;
                            if (want == "hand") shape = GLFW_HAND_CURSOR;
                            else if (want == "text") shape = GLFW_IBEAM_CURSOR;
                            else if (want == "crosshair") shape = GLFW_CROSSHAIR_CURSOR;
                            else if (want == "resize_h") shape = GLFW_HRESIZE_CURSOR;
                            else if (want == "resize_v") shape = GLFW_VRESIZE_CURSOR;
#ifdef GLFW_RESIZE_NWSE_CURSOR
                            else if (want == "resize_nwse") shape = GLFW_RESIZE_NWSE_CURSOR;
                            else if (want == "resize_nesw") shape = GLFW_RESIZE_NESW_CURSOR;
                            else if (want == "move") shape = GLFW_RESIZE_ALL_CURSOR;
                            else if (want == "not_allowed") shape = GLFW_NOT_ALLOWED_CURSOR;
#else
                            else if (want == "resize_nwse" || want == "resize_nesw" || want == "move") shape = GLFW_CROSSHAIR_CURSOR;
#endif
                            it = cursors.emplace(want, shape ? glfwCreateStandardCursor(shape) : nullptr).first;
                        }
                        cursor = it->second;
                    }
                    glfwSetCursor(window, cursor);   // nullptr = the normal arrow
                }
            }

            renderprof::hitch::mark("draw_ui");
            if (frameGpuOn) { const double fg = frameGpuTimer.end(); if (fg >= 0.0) renderprof::c().gpuFrame.add(fg); }
            rhi::presentFrame(window);
            renderprof::hitch::mark("present");
            static double profileFrameStart = glfwGetTime();
            renderprof::hitch::end((glfwGetTime() - profileFrameStart) * 1000.0);
            if (renderprof::enabled())   // BS_PROFILE=1 (RenderProfile.h): the frame's own work, before the frame limiter waits
                renderprof::frameEnd((glfwGetTime() - profileFrameStart) * 1000.0);
            limitFrameRate(currentVideoSetting("vsync") != 0);   // Settings > Video > Max Framerate
            profileFrameStart = glfwGetTime();
        }

        // Closing the window (or Quit Game) while playing saves the world first
        if (g_CurrentGameState == GameState::PLAYING) { world.finishFalling(); world.finishMoves(); saveCurrentWorld(); }
        if (!g_ModsReadyPending) g_Client.disconnect();   // (a reload for a server's mods keeps the connection)
        g_Server.stop("The host closed the game");
        g_DimWorlds.unloadAll();       // (before the generator their chunks come from goes)
        g_DimWorlds.primary = nullptr;
        g_DimWorlds.generator = nullptr;
        dims::currentRef().clear();
        world.setGenerator(nullptr);   // the generator's threads stop at the end of this block
        g_ModelReplacements.clear();
        g_TextureReplacements.clear();
        g_ItemUseHandlers.clear();     // Lua functions: must go before the Lua state does
        g_ItemReleaseHandlers.clear();
        g_Pinger.clear();
        g_Lan.stop();
        for (auto& [addr, t] : g_ServerIcons) if (t.tex) rhi::deleteNativeTexture(t.tex);
        g_ServerIcons.clear();

        // Everything still holding the session's Lua functions lets go while the Lua state exists
        g_BlockMods = BlockModifiers{};
        g_EntityLua = EntityLua{};
        g_Entities = EntityManager{};
        g_ServerApi = ServerLuaApi{};
        g_AmbientEffects.clear();
        g_AmbientByBlock.clear();
        g_AmbientResolvedFor = 0;
        g_Lua = nullptr;

        g_Audio.shutdown();
        // (the objects drawing with OpenGL go at the end of this block: GlShutdown)
        }   // end of the session: its Lua state, world and renderers are gone now

        if (!g_Reload.pending || glfwWindowShouldClose(window)) break;
        resetForReload();
        }   // for (;;): the next session, with the mods of the world being opened
    } catch (const std::exception& e) {
        std::cerr << "\n[CRITICAL EXCEPTION]: " << e.what() << std::endl;
        system("pause");
        return -1;
    }
    return 0;
}

void handle_char_input(GLFWwindow* win, unsigned int codepoint)
{
    if (g_ChatSystem && g_ChatSystem->isOpen) {
        g_ChatSystem->handleCharInput(codepoint);
        return;
    }
    uidraw::addChar(codepoint);           // ui.get_typed_text(), for every screen

    EngineContext* c = static_cast<EngineContext*>(glfwGetWindowUserPointer(win));

    // Settings screen text fields (player name)
    if (settingsOpen()) {
        std::string ch;
        if (codepoint < 128) ch.push_back(static_cast<char>(codepoint));
        if (c) callLuaUI(c->lua, "handle_settings_char", static_cast<int>(codepoint), ch);
        return;
    }

    // Creative inventory search box (inventory.lua decides if it wants the character)
    if (g_CurrentGameState == GameState::PLAYING && g_Inventory.handleCreativeChar(codepoint)) {
        return;
    }

    // Multiplayer screen text fields (player name, server address)
    if (g_CurrentGameState == GameState::MULTIPLAYER) {
        std::string ch;
        if (codepoint < 128) ch.push_back(static_cast<char>(codepoint));
        if (c) callLuaUI(c->lua, "handle_multiplayer_char", static_cast<int>(codepoint), ch);
        return;
    }

    // World select screen text fields (world name / seed)
    if (g_CurrentGameState == GameState::WORLD_SELECT) {
        std::string ch;
        if (codepoint < 128) ch.push_back(static_cast<char>(codepoint));
        if (c) callLuaUI(c->lua, "handle_world_select_char", static_cast<int>(codepoint), ch);
        return;
    }

    if (c && c->lua) {
        try {
            sol::state* lua = c->lua;
            sol::function charLua = (*lua)["on_char_input"];
            if (charLua.valid()) charLua(codepoint);
        } catch (...) {}
    }
}

void handle_key_input(GLFWwindow* win, int key, int scancode, int action, int mods)
{
    EngineContext* c = static_cast<EngineContext*>(glfwGetWindowUserPointer(win));
    if (!c) return;
    if (action == GLFW_PRESS) gamepad::noteKeyboard();   // key pressed: keyboard mode (Gamepad.h)
    if (action == GLFW_PRESS && key == GLFW_KEY_F11) { fullscreen::toggle(win); return; }   // F11: full screen on every screen (Fullscreen.h)
    modapi::onKey(key, action, mods, g_CurrentGameState == GameState::PLAYING && !g_Paused && !(g_ChatSystem && g_ChatSystem->isOpen) &&
                  glfwGetInputMode(win, GLFW_CURSOR) == GLFW_CURSOR_DISABLED);   // on_key(key, action, mods) for mods
    // Ctrl+B (Ctrl+Shift+B) is the narrator's, on every screen: narrator.lua's on_narrator_key
    if (action == GLFW_PRESS && key == GLFW_KEY_B && (mods & GLFW_MOD_CONTROL)) {
        if (callLuaUI(c->lua, "on_narrator_key", key, mods)) return;
    }
    if (!(g_ChatSystem && g_ChatSystem->isOpen)) {
        uidraw::addKey(key, action, mods);   // ui.get_key_events(), for every screen
        if (action == GLFW_PRESS) uidraw::noteShortcut(key, mods, glfwGetTime());   // Ctrl+C/X/V: clipboard allowed
    }

    if (g_ChatSystem && g_ChatSystem->isOpen) {
        g_ChatSystem->handleKeyInput(key, scancode, action, mods, win);
        return;
    }

    // Settings (title screen or pause menu): Lua gets every key first, so it can
    // capture a key for rebinding. Otherwise Escape closes the settings.
    if (settingsOpen()) {
        if (callLuaUI(c->lua, "handle_settings_key", key, action, mods)) return;
        if (action == GLFW_PRESS && key == GLFW_KEY_ESCAPE) closeSettings();
        return;
    }

    // F3 let go after a key the game took (F3+F4: the choice is made then)
    if (action == GLFW_RELEASE && g_DebugCombo && key == keyForAction("debug_info") && c && c->lua) {
        g_DebugCombo = false;
        sol::protected_function hook = (*c->lua)["on_debug_key"];
        if (hook.valid()) {
            const auto r = hook("release", false);
            if (!r.valid()) { sol::error err = r; std::cerr << "[Debug] on_debug_key: " << err.what() << std::endl; }
        }
        return;
    }

    // While typing in the creative search box, inventory.lua gets the keys first
    // (so 'E', 'T' or Escape don't close the inventory / open chat mid-typing).
    if (g_CurrentGameState == GameState::PLAYING && g_Inventory.handleCreativeKey(key, action, mods)) {
        return;
    }

    // World select: Lua gets the key first; otherwise Escape goes back to the title
    if (g_CurrentGameState == GameState::WORLD_SELECT) {
        if (callLuaUI(c->lua, "handle_world_select_key", key, action, mods)) return;
        if (action == GLFW_PRESS && key == GLFW_KEY_ESCAPE) g_CurrentGameState = GameState::MENU;
        return;
    }

    // Multiplayer screen: same idea
    if (g_CurrentGameState == GameState::MULTIPLAYER) {
        if (callLuaUI(c->lua, "handle_multiplayer_key", key, action, mods)) return;
        if (action == GLFW_PRESS && key == GLFW_KEY_ESCAPE) g_CurrentGameState = GameState::MENU;
        return;
    }

    // Mods screen: same idea
    if (g_CurrentGameState == GameState::MODS) {
        if (callLuaUI(c->lua, "handle_mods_key", key, action, mods)) return;
        if (action == GLFW_PRESS && key == GLFW_KEY_ESCAPE) g_CurrentGameState = GameState::MENU;
        return;
    }

    // Texture packs screen
    if (g_CurrentGameState == GameState::LANGUAGE) {
        if (callLuaUI(c->lua, "handle_language_key", key, action, mods)) return;
    }
    if (g_CurrentGameState == GameState::TEXTURE_PACKS) {
        if (callLuaUI(c->lua, "handle_texture_packs_key", key, action, mods)) return;
        if (action == GLFW_PRESS && key == GLFW_KEY_ESCAPE) g_CurrentGameState = GameState::MENU;
        return;
    }

    if (g_CurrentGameState == GameState::MENU && action == GLFW_PRESS) {
        if (key == GLFW_KEY_ESCAPE) glfwSetWindowShouldClose(win, true);
        return;
    }
    // Stuck loading (the ground under the player can't be loaded): Esc leaves the world
    if (g_CurrentGameState == GameState::LOADING && g_SpawnChunkWaiting && action == GLFW_PRESS &&
        key == GLFW_KEY_ESCAPE) {
        g_SpawnChunkWaiting = false;
        sol::protected_function quit = (*c->lua)["engine"]["quit_to_menu"];
        if (quit.valid()) quit();
        return;
    }

    // Client mods see the keys pressed while playing (they can't take them away)
    if (g_CurrentGameState == GameState::PLAYING && g_ClientMods && !g_Paused &&
        !(g_ChatSystem && g_ChatSystem->isOpen) && glfwGetInputMode(win, GLFW_CURSOR) == GLFW_CURSOR_DISABLED) {
        g_ClientMods->key(key, action, mods);
    }

    // Game mods see the keys pressed while playing too: on_key(key, action, mods)
    if (g_CurrentGameState == GameState::PLAYING && c && !g_Paused &&
        !(g_ChatSystem && g_ChatSystem->isOpen) && glfwGetInputMode(win, GLFW_CURSOR) == GLFW_CURSOR_DISABLED) {
        callLuaUI(c->lua, "on_key", key, action, mods);
    }

    // A mod's screen is open (engine.set_inventory_open / toggle_main_inventory): it sees
    // every key first. handle_inventory_key(key, action, mods) -> true keeps the key (so a
    // text field can take E, or Escape can leave the field before closing the screen)
    if (g_CurrentGameState == GameState::PLAYING && g_LuaInventoryOpen && !g_Paused &&
        !(g_ChatSystem && g_ChatSystem->isOpen)) {
        if (callLuaUI(c->lua, "handle_inventory_key", key, action, mods)) return;
    }

    if (g_CurrentGameState == GameState::PLAYING && action == GLFW_PRESS) {
        // While paused, only Escape does anything (it resumes the game)
        if (g_Paused) {
            if (g_ClientMods && g_ClientMods->screenOpen() && g_ClientMods->screenKey(key, action, mods)) return;   // a client mod's screen
            if (key == GLFW_KEY_ESCAPE) {
                g_Paused = false;
                glfwSetInputMode(win, GLFW_CURSOR, GLFW_CURSOR_DISABLED);
            }
            return;
        }

        // Keys come from the Controls settings (see keyActions())
        // (not while an inventory is open: the creative inventory's search box and the mods' screens use those keys)
        if ((key == keyForAction("chat") || key == keyForAction("command")) && !g_LuaInventoryOpen && !g_Inventory.isCreativeOpen()) {
            // The chat system expects T (plain chat) or Slash (starts with "/")
            g_ChatSystem->openChat(win, key == keyForAction("command") ? GLFW_KEY_SLASH : GLFW_KEY_T);
            return;
        }

        // Up: the chat opens with what you sent last, ready to send again
        if (key == GLFW_KEY_UP && !g_LuaInventoryOpen && !g_Inventory.isCreativeOpen() && g_ChatSystem->hasHistory()) {
            g_ChatSystem->openWithLastSent(win);
            return;
        }

        if (key == keyForAction("hide_hud")) {
            g_HudHidden = !g_HudHidden;
            return;
        }

        if (key != GLFW_KEY_UNKNOWN && key == keyForAction("cinematic")) {
            EngineContext* cine = static_cast<EngineContext*>(glfwGetWindowUserPointer(win));
            if (cine && cine->player) cine->player->setSmoothLook(!cine->player->isSmoothLook());
            return;
        }

        if (key == keyForAction("third_person")) {
            // Like Minecraft: first person -> behind the player -> in front of them -> first person
            if (!g_ThirdPerson) { g_ThirdPerson = true; g_ThirdPersonFront = false; }
            else if (!g_ThirdPersonFront) g_ThirdPersonFront = true;
            else { g_ThirdPerson = false; g_ThirdPersonFront = false; }
            return;
        }

        // F3+Q: what F3 does with other keys. F3+F: render distance up one (with Shift: down). F3+D: clear the chat.
        if ((key == GLFW_KEY_Q || key == GLFW_KEY_F || key == GLFW_KEY_D) && glfwGetKey(win, keyForAction("debug_info")) == GLFW_PRESS) {
            g_ShowDebugInfo = !g_ShowDebugInfo;
            if (key == GLFW_KEY_Q) {
                for (const char* line : { "F3 + Q: this list", "F3 + H: detailed item tooltips", "F3 + G: chunk borders",
                                          "F3 + F: render distance up (Shift: down)", "F3 + D: clear the chat" })
                    g_ChatSystem->addMessage(line);
                if (c && c->lua && (*c->lua)["on_debug_key"].get_type() == sol::type::function)
                    g_ChatSystem->addMessage("F3 + I: copy what you look at (Shift: without its data)");
                if (c && c->lua && (*c->lua)["on_debug_key"].get_type() == sol::type::function)
                    g_ChatSystem->addMessage("F3 + N: spectator and back.  F3 + F4: game mode switcher");
            } else if (key == GLFW_KEY_D) {
                g_ChatSystem->clearMessages();
            } else {
                const int step = (mods & GLFW_MOD_SHIFT) ? -1 : 1;
                const int now = std::clamp(currentVideoSetting("render_distance") + step, 2, 16);
                applyVideoSetting("render_distance", now);
                g_Settings["render_distance"] = std::to_string(now);
                saveSettings();
                g_ChatSystem->addMessage("Render distance: " + std::to_string(now));
            }
            return;
        }

        // F3+H: detailed item tooltips (the F3 press that began it is undone)
        if (key == GLFW_KEY_H && glfwGetKey(win, keyForAction("debug_info")) == GLFW_PRESS) {
            g_ShowDebugInfo = !g_ShowDebugInfo;
            g_AdvancedTooltips = !g_AdvancedTooltips;
            g_ChatSystem->addMessage(std::string("Advanced tooltips: ") + (g_AdvancedTooltips ? "shown" : "hidden"));
            return;
        }

        // F3+G: chunk borders (the F3 press that began it is undone)
        if (key == GLFW_KEY_G && glfwGetKey(win, keyForAction("debug_info")) == GLFW_PRESS) {
            g_ShowDebugInfo = !g_ShowDebugInfo;
            g_ChunkBorders = !g_ChunkBorders;
            g_ChatSystem->addMessage(std::string("Chunk borders: ") + (g_ChunkBorders ? "shown" : "hidden"));
            return;
        }

        // F3+I (with Shift too), F3+N and F3+F4: a game may give them a use - on_debug_key("i"|"n"|"f4", shift),
        // and on_debug_key("release") when F3 is let go after one of them
        if ((key == GLFW_KEY_I || key == GLFW_KEY_N || key == GLFW_KEY_F4) &&
            glfwGetKey(win, keyForAction("debug_info")) == GLFW_PRESS && c && c->lua) {
            sol::protected_function hook = (*c->lua)["on_debug_key"];
            if (hook.valid()) {
                const char* which = key == GLFW_KEY_I ? "i" : key == GLFW_KEY_N ? "n" : "f4";
                const auto r = hook(which, (mods & GLFW_MOD_SHIFT) != 0);
                if (!r.valid()) { sol::error err = r; std::cerr << "[Debug] on_debug_key: " << err.what() << std::endl; }
                else if (key == GLFW_KEY_I || (r.get_type() == sol::type::boolean && r.get<bool>())) {
                    if (!g_DebugCombo) { g_DebugCombo = true; g_ShowDebugInfo = !g_ShowDebugInfo; }   // (undo the F3 press, once)
                    return;
                }
            }
        }

        if (key == keyForAction("debug_info")) {
            g_DebugCombo = false;
            g_ShowDebugInfo = !g_ShowDebugInfo;
            return;
        }

        if (key == keyForAction("inventory")) { open_inventory(win); return; }

        if (key == GLFW_KEY_ESCAPE && camera::director().skip()) return;   // v43: Escape skips a skippable cutscene
        if (key == GLFW_KEY_ESCAPE) {
            // Escape closes the inventory first; otherwise it opens the pause menu
            if (g_LuaInventoryOpen) {
                sol::protected_function toggleInv = (*c->lua)["toggle_main_inventory"];
                if (toggleInv.valid()) toggleInv();
                g_LuaInventoryOpen = false;
                glfwSetInputMode(win, GLFW_CURSOR, GLFW_CURSOR_DISABLED);
                return;
            }
            if (g_Inventory.isCreativeOpen()) {
                g_Inventory.setCreativeOpen(false);
                glfwSetInputMode(win, GLFW_CURSOR, GLFW_CURSOR_DISABLED);
                return;
            }
            g_Paused = true;
            glfwSetInputMode(win, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
        }
    }
}

// The inventory key: the creative menu, or the game's own inventory screen
void open_inventory(GLFWwindow* win)
{
    EngineContext* c = static_cast<EngineContext*>(glfwGetWindowUserPointer(win));
    if (!c) return;
    // Creative, with a mod's screen open (e.g. the survival inventory, opened from the
    // creative one's Inventory tab): E just closes it
    if (g_Creative && g_LuaInventoryOpen && !g_Inventory.isCreativeOpen()) {
        sol::protected_function toggleInv = (*c->lua)["toggle_main_inventory"];
        if (toggleInv.valid()) toggleInv();
        g_LuaInventoryOpen = false;
        glfwSetInputMode(win, GLFW_CURSOR, GLFW_CURSOR_DISABLED);
        return;
    }
    // Survival: no creative menu (free blocks); a mod may show its own inventory
    if (!g_Creative && !g_Inventory.isCreativeOpen()) {
        // toggle_main_inventory() -> true if it's now open
        sol::protected_function toggleInv = (*c->lua)["toggle_main_inventory"];
        if (toggleInv.valid()) {
            auto r = toggleInv();
            g_LuaInventoryOpen = r.valid() && r.get_type() == sol::type::boolean && r.get<bool>();
            glfwSetInputMode(win, GLFW_CURSOR, g_LuaInventoryOpen ? GLFW_CURSOR_NORMAL : GLFW_CURSOR_DISABLED);
        }
        return;
    }
    // Use native C++ inventory toggle & cursor update
    g_Inventory.toggleCreative();
    int currentMode = glfwGetInputMode(win, GLFW_CURSOR);
    if (currentMode == GLFW_CURSOR_DISABLED) glfwSetInputMode(win, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
    else glfwSetInputMode(win, GLFW_CURSOR, GLFW_CURSOR_DISABLED);

    try {
        sol::state* lua = c->lua;
        sol::function toggleInv = (*lua)["toggle_main_inventory"];
        if (toggleInv.valid()) toggleInv();
    } catch (...) {}
    return;
}

void handle_mouse_input(GLFWwindow* win, int button, int action, int mods)
{
    if (action == GLFW_PRESS) gamepad::noteKeyboard();   // click: mouse mode (Gamepad.h)
    modapi::onMouseButton(button, action, mods, g_CurrentGameState == GameState::PLAYING && !g_Paused && !(g_ChatSystem && g_ChatSystem->isOpen) &&
                          glfwGetInputMode(win, GLFW_CURSOR) == GLFW_CURSOR_DISABLED);   // on_mouse_button(button, action, mods)
    if (action == GLFW_PRESS && (button == GLFW_MOUSE_BUTTON_LEFT || button == GLFW_MOUSE_BUTTON_RIGHT) &&
        g_CurrentGameState == GameState::PLAYING && !g_Paused && !(g_ChatSystem && g_ChatSystem->isOpen) &&
        glfwGetInputMode(win, GLFW_CURSOR) == GLFW_CURSOR_DISABLED) {
        int& n = g_PendingClicks[button == GLFW_MOUSE_BUTTON_LEFT ? 0 : 1];
        n = std::min(n + 1, 4);
    }
    // ui.get_mouse_events(): presses and releases (with double-clicks), for every screen
    if (action == GLFW_PRESS || action == GLFW_RELEASE) {
        uidraw::MouseEvent e;
        e.button = button;
        e.pressed = action == GLFW_PRESS;
        e.mods = mods;
        int fw = 0, fh = 0;
        glfwGetFramebufferSize(win, &fw, &fh);
        glfwGetCursorPos(win, &e.x, &e.y);
        scaleCursorToFramebuffer(win, e.x, e.y, fw, fh);
        uidraw::addMouse(e);
    }
    // Chat open: a click on a web address in it ("Open this link?" first)
    if (g_ChatSystem && g_ChatSystem->isOpen && action == GLFW_PRESS &&
        (button == GLFW_MOUSE_BUTTON_LEFT || button == GLFW_MOUSE_BUTTON_RIGHT)) {
        int fw = 0, fh = 0;
        glfwGetFramebufferSize(win, &fw, &fh);
        double mx = 0.0, my = 0.0;
        glfwGetCursorPos(win, &mx, &my);
        scaleCursorToFramebuffer(win, mx, my, fw, fh);
        // (a right-click on a log line copies that line; a left-click starts selecting / opens a link)
        if (button == GLFW_MOUSE_BUTTON_RIGHT ? g_ChatSystem->handleRightClick(mx, my, win)
                                              : g_ChatSystem->handleMouseClick(mx, my, win)) return;
    }
    // Settings > Controls waiting for a new key: any mouse button can be the answer.
    // handle_settings_mouse(code) -> true = used (code = 1000 + button, as keybinds store it)
    if (action == GLFW_PRESS && settingsOpen()) {
        EngineContext* sctx = static_cast<EngineContext*>(glfwGetWindowUserPointer(win));
        if (sctx && sctx->lua) {
            sol::protected_function f = (*sctx->lua)["handle_settings_mouse"];
            if (f.valid()) {
                auto r = f(kMouseKeyBase + button);
                if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] handle_settings_mouse: " << err.what() << std::endl; }
                else if (r.get_type() == sol::type::boolean && r.get<bool>()) return;
            }
        }
    }
    // A mod's inventory screen: handle_inventory_click(mx, my, W, H, "left"|"right", shift)
    if (g_LuaInventoryOpen && g_CurrentGameState == GameState::PLAYING && action == GLFW_PRESS &&
        (button == GLFW_MOUSE_BUTTON_LEFT || button == GLFW_MOUSE_BUTTON_RIGHT)) {
        EngineContext* ctx = static_cast<EngineContext*>(glfwGetWindowUserPointer(win));
        if (!ctx) return;
        int sw, sh;
        glfwGetFramebufferSize(win, &sw, &sh);
        double mx, my;
        glfwGetCursorPos(win, &mx, &my);
        scaleCursorToFramebuffer(win, mx, my, sw, sh);
        callLuaUI(ctx->lua, "handle_inventory_click", mx, my, sw, sh,
                  std::string(button == GLFW_MOUSE_BUTTON_LEFT ? "left" : "right"),
                  (mods & GLFW_MOD_SHIFT) != 0);
        return;
    }
    if (button == GLFW_MOUSE_BUTTON_LEFT && action == GLFW_PRESS) {
        EngineContext* ctx = static_cast<EngineContext*>(glfwGetWindowUserPointer(win));
        if (!ctx) return;

        int sw, sh;
        glfwGetFramebufferSize(win, &sw, &sh);
        double mx, my;
        glfwGetCursorPos(win, &mx, &my);
        scaleCursorToFramebuffer(win, mx, my, sw, sh);

        if (g_CurrentGameState == GameState::MENU && g_MainMenu) {
            std::string actionResult;
            {
                sol::object luaTitle = (*ctx->lua)["render_main_menu"];
                if (luaTitle.valid() && luaTitle.get_type() == sol::type::function) {
                    callLuaUI(ctx->lua, "handle_main_menu_click", mx, my, sw, sh);   // main_menu.lua
                } else {
                    actionResult = g_MainMenu->handleMouseClick(mx, my, sw, sh);
                }
            }
            if (actionResult == "play") {
                // Singleplayer -> world selection screen (world_select.lua)
                g_CurrentGameState = GameState::WORLD_SELECT;
                callLuaUI(ctx->lua, "on_world_select_opened");
            } else if (actionResult == "update") {
                // The new version's download page, in the player's own browser (they clicked
                // it). Only an https GitHub page or the version file's own site gets here
                // (UpdateCheck.h), and WebLink opens only a plain, safe address.
                if (g_Updates && !g_Updates->info().download.empty() &&
                    !weblink::open(g_Updates->info().download)) {
                    std::cerr << "[Update] Couldn't open " << g_Updates->info().download << std::endl;
                }
            } else if (actionResult == "multiplayer") {
                // Multiplayer -> server list (multiplayer.lua)
                g_CurrentGameState = GameState::MULTIPLAYER;
                callLuaUI(ctx->lua, "on_multiplayer_opened");
            } else if (actionResult == "mods") {
                // Mods -> installed mods screen (mods_menu.lua)
                g_CurrentGameState = GameState::MODS;
                callLuaUI(ctx->lua, "on_mods_opened");
            } else if (actionResult == "language") {
                g_CurrentGameState = GameState::LANGUAGE;
                callLuaUI(ctx->lua, "on_language_opened");
            } else if (actionResult == "texturepacks") {
                // Textures -> texture pack picker (texture_packs.lua)
                g_CurrentGameState = GameState::TEXTURE_PACKS;
                callLuaUI(ctx->lua, "on_texture_packs_opened");
            } else if (actionResult == "settings") {
                // Settings -> key bindings and video settings (settings_menu.lua)
                g_CurrentGameState = GameState::SETTINGS;
                callLuaUI(ctx->lua, "on_settings_opened");
            } else if (actionResult == "quit") {
                glfwSetWindowShouldClose(win, true);
            }
        } else if (settingsOpen()) {
            // (the player's own click: the only thing allowed to change their lighting and
            // bloom - see setVideoSetting)
            g_PlayerSettingsClick = true;
            callLuaUI(ctx->lua, "handle_settings_click", mx, my, sw, sh);
            g_PlayerSettingsClick = false;
        } else if (g_CurrentGameState == GameState::WORLD_SELECT) {
            callLuaUI(ctx->lua, "handle_world_select_click", mx, my, sw, sh);
        } else if (g_CurrentGameState == GameState::MULTIPLAYER) {
            callLuaUI(ctx->lua, "handle_multiplayer_click", mx, my, sw, sh);
        } else if (g_CurrentGameState == GameState::MODS) {
            callLuaUI(ctx->lua, "handle_mods_click", mx, my, sw, sh);
        } else if (g_CurrentGameState == GameState::LANGUAGE) {
            callLuaUI(ctx->lua, "handle_language_click", mx, my, sw, sh);
        } else if (g_CurrentGameState == GameState::TEXTURE_PACKS) {
            callLuaUI(ctx->lua, "handle_texture_packs_click", mx, my, sw, sh);
        } else if (g_CurrentGameState == GameState::PLAYING && g_Paused) {
            // Forwarded to handle_pause_click in pause_menu.lua
            try {
                sol::protected_function clickFn = (*ctx->lua)[(g_ClientMods && g_ClientMods->screenOpen()) ? "__client_screen_click" : "handle_pause_click"];
                if (clickFn.valid()) {
                    sol::protected_function_result res = clickFn(mx, my, sw, sh);
                    if (!res.valid()) {
                        sol::error err = res;
                        std::cerr << "[Pause Lua] handle_pause_click: " << err.what() << std::endl;
                    }
                }
            } catch (...) {}
        } else if (g_CurrentGameState == GameState::PLAYING && g_Inventory.isCreativeOpen()) {
            // Forwarded to handle_creative_click in inventory.lua
            g_Inventory.handleCreativeClick(mx, my, static_cast<float>(sw), static_cast<float>(sh), "left",
                                            (mods & GLFW_MOD_SHIFT) != 0);   // shift-click: to the trash

            try {
                sol::state* lua = ctx->lua;
                sol::function handleInvClick = (*lua)["handle_inventory_click"];
                if (handleInvClick.valid()) {
                    handleInvClick(mx, my, sw, sh);
                }
            } catch (...) {}
        }
    }
}

