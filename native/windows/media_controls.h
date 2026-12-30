#ifndef RUNNER_MEDIA_CONTROLS_H_
#define RUNNER_MEDIA_CONTROLS_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

// Windows media overlay and media keys (System Media Transport Controls).
// Both functions must be called on the window's thread.
namespace media_controls {

void Start(flutter::BinaryMessenger* messenger, HWND window);
void Stop();

}  // namespace media_controls

#endif  // RUNNER_MEDIA_CONTROLS_H_
