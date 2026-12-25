# Harmonia (first working slice)

Not yet run or tested. Phase 1 is not complete.

## Install (Windows 10/11, once)
1. Install Git for Windows (keep the default choices): https://git-scm.com/downloads/win
   Then install Flutter (stable) and add its `bin` folder to PATH, following: https://docs.flutter.dev/install/manual
2. Install "Visual Studio Community" (not VS Code) and tick **Desktop development with C++**.
3. Windows Settings, search "Developer settings", turn **Developer Mode** on.
4. Open PowerShell and run `flutter doctor`. The Flutter and Visual Studio lines need green ticks. Android warnings are fine.

## Run
Unzip, open the `harmonia` folder, type `powershell` in the folder's address bar, press Enter, then run one line at a time:

    flutter create --platforms=windows .
    flutter pub get
    flutter analyze lib
    flutter test test/archive_test.dart
    flutter run -d windows

## Build the .exe
    flutter build windows --release

Find it in `build\windows\x64\runner\Release`. Share the whole folder, not only the .exe.

## Troubleshooting
- "flutter is not recognized": add Flutter's `bin` folder to PATH, then reopen PowerShell.
- "requires symlink support": turn on Developer Mode.
- "Unable to find suitable Visual Studio toolchain": redo install step 2.
- Any other red text: copy all of it to your AI assistant.

## Check by hand
Search "jazz", click a result, play, pause, seek, change volume, next, previous, shuffle, repeat, then try searching with the internet off.

Catalog audio belongs to its creators, under the licence shown on each result (CC BY and BY-SA require credit).
