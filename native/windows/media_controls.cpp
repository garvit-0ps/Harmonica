#include "media_controls.h"

// <unknwn.h> must come before any winrt header for classic COM interfaces.
#include <unknwn.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>

#include <memory>
#include <string>

namespace media_controls {
namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;
namespace media = winrt::Windows::Media;

constexpr UINT kButtonMessage = WM_APP + 1;
constexpr wchar_t kWindowClass[] = L"HARMONICA_MEDIA_CONTROLS";

std::unique_ptr<flutter::MethodChannel<EncodableValue>> g_channel;
HWND g_app_window = nullptr;
HWND g_message_window = nullptr;
media::SystemMediaTransportControls g_controls{nullptr};
winrt::event_token g_token{};
std::string g_metadata;

// Runs on the window's thread, where Flutter channels may be used.
LRESULT CALLBACK MessageProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message != kButtonMessage) return DefWindowProcW(window, message, wparam, lparam);
  const char* command = nullptr;
  switch (static_cast<media::SystemMediaTransportControlsButton>(wparam)) {
    case media::SystemMediaTransportControlsButton::Play:
      command = "play";
      break;
    case media::SystemMediaTransportControlsButton::Pause:
      command = "pause";
      break;
    case media::SystemMediaTransportControlsButton::Next:
      command = "next";
      break;
    case media::SystemMediaTransportControlsButton::Previous:
      command = "previous";
      break;
    default:
      break;
  }
  if (command != nullptr && g_channel) {
    g_channel->InvokeMethod("command", std::make_unique<EncodableValue>(command));
  }
  return 0;
}

void Release() {
  if (g_controls) {
    try {
      if (g_token) g_controls.ButtonPressed(g_token);
      g_controls.DisplayUpdater().ClearAll();
      g_controls.DisplayUpdater().Update();
      g_controls.IsEnabled(false);
    } catch (...) {
      // Shutting down: nothing useful can be done.
    }
    g_token = {};
    g_controls = nullptr;
  }
  if (g_message_window != nullptr) {
    DestroyWindow(g_message_window);
    g_message_window = nullptr;
  }
  g_metadata.clear();
}

// COM is already initialised (single-threaded) by the runner's main.cpp.
bool Init() {
  if (g_controls) return true;
  try {
    WNDCLASSW window_class{};
    window_class.lpfnWndProc = MessageProc;
    window_class.hInstance = GetModuleHandleW(nullptr);
    window_class.lpszClassName = kWindowClass;
    RegisterClassW(&window_class);  // Fails harmlessly if already registered.
    g_message_window =
        CreateWindowExW(0, kWindowClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr,
                        window_class.hInstance, nullptr);
    if (g_message_window == nullptr) return false;

    auto interop = winrt::get_activation_factory<media::SystemMediaTransportControls,
                                                 ISystemMediaTransportControlsInterop>();
    winrt::check_hresult(interop->GetForWindow(
        g_app_window, winrt::guid_of<media::SystemMediaTransportControls>(),
        winrt::put_abi(g_controls)));
    g_controls.IsEnabled(false);  // Hidden until there is a song.
    g_controls.IsPlayEnabled(true);
    g_controls.IsPauseEnabled(true);

    // The event arrives on another thread. It captures only the window handle,
    // so a late event after shutdown is simply dropped.
    const HWND target = g_message_window;
    g_token = g_controls.ButtonPressed(
        [target](auto const&,
                 media::SystemMediaTransportControlsButtonPressedEventArgs const& args) {
          PostMessageW(target, kButtonMessage, static_cast<WPARAM>(args.Button()), 0);
        });
    return true;
  } catch (...) {
    Release();
    return false;
  }
}

std::string Text(const EncodableMap& map, const char* key) {
  const auto found = map.find(EncodableValue(key));
  if (found == map.end()) return std::string();
  const auto* value = std::get_if<std::string>(&found->second);
  return value != nullptr ? *value : std::string();
}

bool Flag(const EncodableMap& map, const char* key) {
  const auto found = map.find(EncodableValue(key));
  if (found == map.end()) return false;
  const auto* value = std::get_if<bool>(&found->second);
  return value != nullptr && *value;
}

// Setting values here never raises ButtonPressed, so nothing is echoed back.
void Update(const EncodableMap& map) {
  const std::string status = Text(map, "status");
  auto updater = g_controls.DisplayUpdater();
  if (status == "stopped") {
    updater.ClearAll();
    updater.Update();
    g_controls.PlaybackStatus(media::MediaPlaybackStatus::Stopped);
    g_controls.IsEnabled(false);
    g_metadata.clear();
    return;
  }
  g_controls.IsEnabled(true);
  g_controls.IsNextEnabled(Flag(map, "canNext"));
  g_controls.IsPreviousEnabled(Flag(map, "canPrevious"));
  g_controls.PlaybackStatus(status == "playing"  ? media::MediaPlaybackStatus::Playing
                            : status == "paused" ? media::MediaPlaybackStatus::Paused
                                                 : media::MediaPlaybackStatus::Changing);

  const std::string title = Text(map, "title");
  const std::string artist = Text(map, "artist");
  const std::string artwork = Text(map, "artwork");
  const std::string metadata = title + '\n' + artist + '\n' + artwork;
  if (metadata == g_metadata) return;

  updater.ClearAll();
  updater.Type(media::MediaPlaybackType::Music);
  updater.MusicProperties().Title(winrt::to_hstring(title));
  updater.MusicProperties().Artist(winrt::to_hstring(artist));
  // Windows downloads the image itself, later, so nothing waits for it here.
  if (artwork.rfind("https://", 0) == 0) {
    updater.Thumbnail(winrt::Windows::Storage::Streams::RandomAccessStreamReference::
                          CreateFromUri(winrt::Windows::Foundation::Uri(
                              winrt::to_hstring(artwork))));
  }
  updater.Update();
  g_metadata = metadata;
}

}  // namespace

void Start(flutter::BinaryMessenger* messenger, HWND window) {
  g_app_window = window;
  g_channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "harmonia/media_controls",
      &flutter::StandardMethodCodec::GetInstance());
  g_channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "init") {
      result->Success(EncodableValue(Init()));
    } else if (call.method_name() == "update") {
      const auto* map = std::get_if<EncodableMap>(call.arguments());
      if (map == nullptr || !g_controls) {
        result->Error("unavailable", "Media controls are not ready.");
        return;
      }
      try {
        Update(*map);
        result->Success();
      } catch (...) {
        result->Error("failed", "Windows rejected the media update.");
      }
    } else if (call.method_name() == "dispose") {
      Release();
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

void Stop() {
  Release();
  if (g_channel) g_channel->SetMethodCallHandler(nullptr);
  g_channel = nullptr;
  g_app_window = nullptr;
}

}  // namespace media_controls
