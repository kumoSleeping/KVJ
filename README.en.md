<div align="center">
  <p>
    <img src="docs/readme-assets/icon.png" width="88" height="88" alt="SyncVJ Player">
  </p>

  <h1>
    KDJ:<br>
    <em>SyncVJ Player</em>
  </h1>

  <p>
    <img src="https://img.shields.io/badge/license-GPL--3.0--or--later-lightgrey?style=flat-square" alt="License">
    <a href="https://github.com/kumoSleeping/KVJ/releases"><img src="https://img.shields.io/github/v/release/kumoSleeping/KVJ?include_prereleases&style=flat-square&label=release&color=orange" alt="Release"></a>
    <img src="https://img.shields.io/badge/Rust-dea584?style=flat-square&logo=rust&logoColor=black" alt="Rust">
    <img src="https://img.shields.io/badge/Qt_6-41CD52?style=flat-square&logo=qt&logoColor=white" alt="Qt 6">
    <img src="https://img.shields.io/badge/C++-00599C?style=flat-square&logo=cplusplus&logoColor=white" alt="C++">
  </p>

  <br>

  <img src="docs/readme-assets/01-effects.webp" alt="Effects, reactions and stickers" width="920">
  <br>
  <img src="docs/readme-assets/02-library.webp" alt="Library and analysing ahead" width="455">
  <img src="docs/readme-assets/03-follow.webp" alt="Start following" width="455">
</div>

---

[中文](README.md)

**SyncVJ Player** (codename KVJ) is a lightweight VJ player made for live shows that follows the DJ's music by itself with an acoustic algorithm: **acoustic tracking** (声学追踪) compares the sound the DJ is playing with the sound of the videos on a track, quickly finds the matching video and position, and plays it in sync; the speed and jumps can also be set by hand. Effects to lift the room and match its mood come with it, along with emoji reactions, text and stickers. macOS and Windows.

## Download & install

These are the latest version's packages; every version is listed under [Releases](https://github.com/kumoSleeping/KVJ/releases).

<!-- release-package-size-badges:start -->
<p>
  <a href="https://github.com/kumoSleeping/KVJ/releases/latest/download/KVJ-macos-arm64.dmg"><img src="https://img.shields.io/badge/macOS-Apple_Silicon-black?style=for-the-badge&logo=apple&logoColor=white" alt="macOS Apple Silicon"></a>
  <a href="https://github.com/kumoSleeping/KVJ/releases/latest/download/KVJ-windows-x64.zip"><img src="https://img.shields.io/badge/Windows-x64-0078D4?style=for-the-badge&logo=windows&logoColor=white" alt="Windows x64"></a>
  <a href="https://github.com/kumoSleeping/KVJ/releases"><img src="https://img.shields.io/badge/More-Releases-555555?style=for-the-badge&logo=github&logoColor=white" alt="More releases"></a>
</p>
<!-- release-package-size-badges:end -->

- **macOS**: open the DMG and drag KVJ into Applications. The app is not notarized; if macOS blocks the first launch, allow it under System Settings → Privacy & Security. Capturing system sound needs macOS 14.2 or later (screen-recording capture from 12.3); allow the microphone or system audio recording when SyncVJ Player first listens.
- **Windows**: unzip and run `bin\KVJ.exe`. If Windows reports a missing runtime, run `vc_redist.x64.exe` from the same folder first.

## Features

### Acoustic tracking

SyncVJ Player listens to the sound the DJ is playing and compares it with the sound of the videos on the followed track, quickly finding the matching video, position and speed, and plays that video from that point at the same speed. It does not identify songs; it compares the sound itself, so the videos need to carry the same version of the sound the DJ plays. When the DJ speeds up or slows down, the picture's speed changes with it; when the DJ jumps to another part of the song or to another song, the picture jumps there too, after checking once more so that it does not cut by mistake. Repeated choruses and other similar passages are told apart. Acoustic tracking works from the sound alone: no connection to the DJ software, no MIDI and no cue points set in the videos beforehand; it can listen to the Master, the system's sound or a microphone, and choosing a microphone turns on room mode, made for noisy rooms. The VJ no longer has to watch the DJ and line the picture up by hand, and speed and jumps can each be paused to take control back at any time.

[About acoustic tracking →](docs/acoustic-tracking.md) (Chinese)

### Player

- At the left, **预备** (ready: sources not on the picture yet, and pictures kept for stickers) is above the **library** (folders added, files never copied); ⌘B (Ctrl+B on Windows) puts this column away or brings it back. A video dropped on a track's left half replaces what is there, on its right half it goes after it. The library can be **analysed ahead** (the ✨ key, or a folder's or video's right-click menu): the videos' sound features, waveforms and tempos are worked out and kept on disk, so one placed during the show is followed within seconds and costs no memory; a green dot marks those done.
- Two tracks at the foot, **画面 1** and **画面 2**, are laid out much as in a video editor, with frame strips, KDJ's whole-track preview waveform and BPM sections. Each has its own time, zoom and speed, and they can **play in sync**, **change speed together** and **zoom together**, or one alone is shown (single track).
- Pressing a track only places its **cursor** and never moves the picture; **跳至** (jump) or Enter plays from it and raises that track to the top of the audience's picture. Jumps can **dissolve**; the length is set above the timeline, and 0 is a straight cut.
- Speed goes from −50 % to +50 %; ← / → **nudge** the picture like a pitch bend (0.7× / 1.5× while held), ↑ / ↓ change it by 1 %.
- Each track's own sound can be on with its own volume (a cue mix), stretched by Rubber Band with its pitch kept; or only the topmost track's is heard.
- The computer and its screens stay awake, and closing the window while listening or projecting asks first; decoder failures, a sound output that will not start, a lost projector screen, a lost file and a broken sound input all recover by themselves; video is decoded by the system hardware and decoded and drawn only when needed, so the load stays low.

[Design principles →](docs/principles.md) (Chinese)

### Board and going on air

- The **board** in the middle shows the audience's picture, and the picture is arranged there too. 画面 1, 画面 2, cameras and pictures from 预备 are **layers** that can be moved, sized, raised, filled or fitted, rounded, masked to a circle, feathered and cut by **split lines**. Around the picture is the **offstage** area, which the audience does not see.
- The lock key under the board switches between two ways of working. Unlocked is **实时** (live): every change is on the air at once. Locked is **确认后上屏** (confirm first): the audience keeps the picture last put on the air until the ✓ key (or Space) puts the new one out, with a dissolve if wanted, and ⌘Z (Ctrl+Z on Windows) **undoes** the board back to what is on the air. **输出预览** at the top right always shows what the audience sees.
- A track's **置顶** (raise) floats its layer to the top of the board and selects it, to size and place it. [ or ] (**快切**, quick cut) puts 画面 1 or 画面 2 on top for the audience at once, without ✓ even when confirming first.

[Glossary →](docs/glossary.md) (Chinese)

### Overlay and effects

- Danmaku (scrolling, top or bottom, laned as on Bilibili), large words in the middle, and Google Meet–style reactions (35 of Noto's animated emoji; hold to send a stream, Q–P send one each).
- Stickers of images, GIFs and words, moved, sized, turned and taken down on the board; the audience's picture follows.
- 25 picture effects: mirror, video wall, lens, twirl, punch, shake, zoom blur, out of body, mosaic, glitch, RGB split, halftone, scanlines, VHS, neon outline, rain on the glass, hue, heat, black and white, pure black and white, negative, fire round the edge, flash to black, flash to white and strobe. They apply in a fixed order (layout and shape first, then texture and colour, the flashes last) and key on at their best strength. The three flashes' strength is how fast they flash, in six steps up to 2.7 a second. Effects touch only the picture, never the danmaku, reactions or stickers.
- With a Korg nanoKONTROL2 (CC mode), its 8 knobs and 8 faders each set one effect's strength; which effect sits on which control is changed in the effects rail and kept between runs. No control makes the picture jump. Every button on it sends a reaction; nothing on it plays, follows or projects. Off by default on Windows: turn it on in the effects' ⋯ menu.

### Cameras (experimental)

- **+ 相机** adds a camera's picture to the board as a layer, which can be moved, sized, masked, raised or put back in 预备 like 画面 1 and 画面 2.
- A camera that goes away for a moment keeps its place and says what is wrong, and comes back by itself; a camera the system will not give never freezes SyncVJ Player.

## Build from source

Needs Rust (stable), CMake ≥ 3.22, Ninja and Qt 6.8 with Qt Shader Tools and Qt Image Formats.

```sh
cargo test --release
cmake -S app -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=<Qt>/6.8.3/<platform>
cmake --build build
cmake --install build --prefix dist   # bundles Qt next to the app
```

On Windows run these from a Visual Studio developer prompt.

[Testing (in Chinese) →](docs/testing.md)

## License

SyncVJ Player is released under the [GNU GPL 3.0 or later](LICENSE); its acoustic tracking code is ported from [KDJ](https://github.com/kumoSleeping/KDJ). Release builds statically link the GPL-2.0-or-later
Rubber Band Library; its source and license are kept in
[`vendor/rubberband`](vendor/rubberband), and other notices are in
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
