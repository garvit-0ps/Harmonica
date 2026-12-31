<div align="center">

# 🎵 Harmonica

**A fast, clean desktop music player for Windows.**  
Stream seamlessly, explore synced lyrics, manage your queue, and download tracks—all in a sleek glass-inspired interface.

<p>
  <a href="https://github.com/YOUR-USERNAME/YOUR-REPO/releases/latest">
    <img src="https://img.shields.io/badge/Download-Windows%2010%2F11-0078D4?style=for-the-badge&logo=windows&logoColor=white" alt="Download for Windows">
  </a>
  <img src="https://img.shields.io/badge/Platform-Windows-blue?style=for-the-badge" alt="Platform Windows">
  <img src="https://img.shields.io/badge/Status-Alpha-orange?style=for-the-badge" alt="Alpha">
</p>

<!-- Tip: Drag a screenshot into your GitHub issue/README editor to get an image link and paste it here! -->
<!-- ![Harmonica Preview](link-to-your-screenshot.png) -->

</div>

---

## ✨ What Can Harmonica Do?

- **Gapless Playback & Crossfade** — Songs flow smoothly from one track to the next with pre-loading built in.
- **Smart Search** — Find songs quickly, filter your results, and spot what's currently playing with live animated bars.
- **Full-Bleed Now Playing Panel** — Album artwork blends into a matching background gradient with quick access to **Lyrics**, **Best Part**, **Audio Output**, **Sleep Timer**, and **Up Next**.
- **Clean Floating Dock & Mini Player** — Keep controls out of the way, or pop Harmonica into a compact **Picture-in-Picture / Mini Player** while you work.
- **Quick 3-Dot Song Menu** — Right from any song you can **Play next**, **Add to queue**, **Start radio**, **Download**, **Share as image**, **View comments**, or **Block** tracks you don't want to hear.
- **Offline Downloads & Playlists** — Save songs for offline listening and organize your favorites effortlessly.
- **Keyboard Friendly** — Press `Ctrl + K` anytime to jump to songs, artists, or actions via the command palette.

---

## 📥 How to Download & Install

1. Go to the **[Releases](https://github.com/YOUR-USERNAME/YOUR-REPO/releases)** page on the right side of this repository.
2. Under the latest version, click the Windows `.zip` file to download it.
3. Right-click the downloaded `.zip` file and choose **Extract All...**
4. Open the extracted folder and double-click **`harmonica.exe`** to launch!

> **Seeing a blue "Windows protected your PC" message?**  
> That's normal for new independent apps that aren't paid-signed yet. Click **More info** → **Run anyway**.

---

## ⌨️ Handy Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Space` | Play / Pause |
| `Ctrl + K` | Open Command Palette (quick search & actions) |
| `←` / `→` | Seek back / forward 5 seconds |
| `↑` / `↓` | Volume up / down |
| `M` | Mute / Unmute |
| `N` / `P` | Next / Previous track |
| `L` | Add / Remove from Favorites |
| `?` | Show all shortcuts |

---

## ❓ Quick Help

**Can I change the theme or turn off the glass effect?**  
Yes! Click the **Settings (gear icon)** in the top-right corner to switch between themes, adjust Liquid Glass (`Clear` / `Tinted` / `Off`), or toggle endless playback.

**Found a bug or have an idea?**  
Open an **[Issue](https://github.com/YOUR-USERNAME/YOUR-REPO/issues)** and describe what happened—screenshots always help!

---

## 🛠️ For Developers

<details>
<summary>Click to expand technical details</summary>

Harmonica is built with **Flutter**, **Riverpod**, **just_audio** (powered by **media_kit** / `libmpv`), and **yt-dlp**.  
Automated Windows builds are compiled via GitHub Actions on every push.

</details>
