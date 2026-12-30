# Adds the media controls bridge to the runner that `flutter create` generated.
# Safe to run twice. Fails loudly if the Flutter template has changed.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$runner = Join-Path $root 'windows/runner'

Copy-Item (Join-Path $root 'native/windows/media_controls.h') $runner -Force
Copy-Item (Join-Path $root 'native/windows/media_controls.cpp') $runner -Force

$cmake = Join-Path $runner 'CMakeLists.txt'
$text = [IO.File]::ReadAllText($cmake)
if (-not $text.Contains('media_controls.cpp')) {
  $text += @'

# Windows media controls (C++/WinRT from the Windows SDK).
target_sources(${BINARY_NAME} PRIVATE "media_controls.cpp")
target_link_libraries(${BINARY_NAME} PRIVATE "windowsapp.lib")
# SDK header warnings must not fail the build.
set_source_files_properties("media_controls.cpp" PROPERTIES COMPILE_OPTIONS "/WX-")
'@
  [IO.File]::WriteAllText($cmake, $text)
}

$window = Join-Path $runner 'flutter_window.cpp'
$text = [IO.File]::ReadAllText($window)
if (-not $text.Contains('media_controls.h')) {
  function Add-After([string]$anchor, [string]$line) {
    if (-not $script:text.Contains($anchor)) { throw "flutter_window.cpp: '$anchor' not found" }
    $script:text = $script:text.Replace($anchor, "$anchor`n$line")
  }
  Add-After '#include "flutter/generated_plugin_registrant.h"' '#include "media_controls.h"'
  Add-After 'RegisterPlugins(flutter_controller_->engine());' '  media_controls::Start(flutter_controller_->engine()->messenger(), GetHandle());'
  Add-After 'void FlutterWindow::OnDestroy() {' '  media_controls::Stop();'
  [IO.File]::WriteAllText($window, $text)
}
Write-Host 'Media controls added to the Windows runner.'
