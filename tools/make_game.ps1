# Builds one game into the engine: a folder you can ship, with the game inside the .exe.
# Run from the BlockSmith folder:   .\tools\make_game.ps1 products\mygame.conf
# See docs\guides\product_build.md
param([Parameter(Mandatory)][string]$Product,
      [string]$Out = "ship",
      [string]$CMake = "C:\Program Files\CMake\bin\cmake.exe")
$ErrorActionPreference = "Stop"
if (-not (Test-Path $CMake)) { $CMake = "cmake" }
if (-not (Test-Path "CMakeLists.txt")) { throw "run this from the BlockSmith folder" }
$Product = (Resolve-Path $Product).Path

$conf = @{ version = "1"; exe_name = ""; include_mods = ""; mods = "off"; client_mods = "off"; texture_packs = "off"
           shader_packs = "off"; multiplayer = "on" }
foreach ($line in Get-Content $Product) {
    $t = $line.Trim()
    if ($t -eq "" -or $t.StartsWith("#")) { continue }
    $k, $v = $t.Split("=", 2)
    $conf[$k.Trim()] = ($v -replace "\s+#.*$", "").Trim()
}
function On($k) { return $conf[$k] -match "^(on|true|yes|1)$" }
$game = $conf["game"]
$name = if ($conf["exe_name"]) { $conf["exe_name"] } else { $game }
function Run($exe, [string[]]$a) { & $exe @a; if ($LASTEXITCODE -ne 0) { throw "$exe failed" } }

# the same toolchain (vcpkg) and generator as your normal build folder
$extra = @()
if (Test-Path "build\CMakeCache.txt") {
    foreach ($l in Get-Content "build\CMakeCache.txt") {
        if ($l -match "^(CMAKE_TOOLCHAIN_FILE|VCPKG_TARGET_TRIPLET)(:[A-Z]+)?=(.+)$") { $extra += "-D$($Matches[1])=$($Matches[3])" }
    }
}
Run $CMake (@("-S", ".", "-B", "build_product", "-DBS_PRODUCT=$Product") + $extra)
Run $CMake @("--build", "build_product", "--config", "Release", "--target", "BlockSmith")
if (On "multiplayer") { Run $CMake @("--build", "build_product", "--config", "Release", "--target", "BlockSmithServer") }
Run $CMake (@("-S", "tools\bspack", "-B", "build_bspack") + $extra)
Run $CMake @("--build", "build_bspack", "--config", "Release")
$bspack = "build_bspack\Release\bspack.exe"

$key = "$Product.key"
if (-not (Test-Path $key)) { Run $bspack @("keygen", $key) }
New-Item -ItemType Directory -Force "build_product" | Out-Null
$pack = "build_product\game.bspak"
$a = @("pack", ".", $game, $pack, "--key-file", $key, "--also", "mods/base", "--also", "lualib")
foreach ($m in $conf["include_mods"].Split(",")) { if ($m.Trim()) { $a += @("--also", "mods/$($m.Trim())") } }
if (On "client_mods") { foreach ($d in "clientmods", "mods/clientmods") { if (Test-Path $d) { $a += @("--also", $d) } } }
Run $bspack $a

if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
New-Item -ItemType Directory -Force $Out | Out-Null
$bin = "build_product\Release"
Run $bspack @("fuse", "$bin\BlockSmith.exe", $pack, "$Out\$name.exe", "--key-file", $key)
if (On "multiplayer") { Run $bspack @("fuse", "$bin\BlockSmithServer.exe", $pack, "$Out\BlockSmithServer.exe", "--key-file", $key) }
Remove-Item $pack
Copy-Item "$bin\*.dll" $Out -ErrorAction SilentlyContinue
foreach ($d in "fonts", "icons", "skins") { if (Test-Path $d) { Copy-Item -Recurse $d $Out } }
if (On "texture_packs") { if (Test-Path "texturepacks") { Copy-Item -Recurse "texturepacks" $Out } }
if (On "shader_packs") { if (Test-Path "shaderpacks") { Copy-Item -Recurse "shaderpacks" $Out } }
New-Item -ItemType Directory -Force "$Out\mods" | Out-Null      # (the engine looks for this folder; base is in the .exe)
if (On "mods") { Get-ChildItem "mods" -Directory | Where-Object { $_.Name -ne "base" } | ForEach-Object { Copy-Item -Recurse $_.FullName "$Out\mods" } }
Copy-Item "LICENSE", "COPYING.LESSER", "THIRD_PARTY.md" $Out

# The engine's licence (LGPL) says its source goes with the program. Only the engine's own folders are listed here, so
# no games, settings, saves or keys can end up in it.
$src = "$Out-engine-source"
if (Test-Path $src) { Remove-Item -Recurse -Force $src }
New-Item -ItemType Directory -Force "$src\mods", "$src\tools" | Out-Null
foreach ($d in "source", "api", "server", "cmake", "deps", "libs", "lualib") { if (Test-Path $d) { Copy-Item -Recurse $d $src } }
Copy-Item -Recurse "mods\base" "$src\mods"
Copy-Item -Recurse "tools\bspack" "$src\tools"
Copy-Item "tools\make_game.ps1", "tools\vulkan_shaders.py" "$src\tools" -ErrorAction SilentlyContinue
Copy-Item "CMakeLists.txt", "BlockSmith.rc", "LICENSE", "COPYING.LESSER", "THIRD_PARTY.md" $src -ErrorAction SilentlyContinue
Get-ChildItem $src -Recurse -File | Where-Object { $_.Name -match "\.bak|\.log$|\.key$" } | Remove-Item -Force
Compress-Archive -Path "$src\*" -DestinationPath "$Out\engine-source.zip" -Force
Remove-Item -Recurse -Force $src

Write-Host ""
Write-Host "Built $Out\  -  your game is inside $name.exe. Test it on a PC without BlockSmith before you ship."
Write-Host "Keep $key private: it opens the game inside your program."
