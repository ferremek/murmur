<div align="center">

<img src="assets/icon.png" alt="Murmur" width="112" height="112" />

# Murmur

**Native macOS 26 voice-to-text running 100% on-device on Apple Silicon.**

Hold **`Fn`** to dictate into any app. Double-tap **`Fn`** for hands-free mode.
Sub-200ms local Neural Engine transcription. Zero Electron. Zero Bluetooth audio degradation.

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-000000?style=flat-square&logo=apple&logoColor=white)](https://developer.apple.com/macos/)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Apple Neural Engine](https://img.shields.io/badge/Inference-Apple%20Neural%20Engine-10B981?style=flat-square)](https://developer.apple.com/machine-learning/core-ml/)
[![License: MIT](https://img.shields.io/badge/License-MIT-6366F1?style=flat-square)](LICENSE)

<br />
<br />

<img src="assets/screenshot-hud.png" alt="Murmur Menu Bar Popover, Live FFT Waveform Pill, Hands-Free Mode, and No-Input Copy Card" width="900" />

</div>

---

## Overview

Murmur is a lightweight, native Swift/AppKit menu bar dictation utility engineered for developers and power users who live in terminals, IDEs, browsers, and Bluetooth headphones.

Most voice-typing tools suffer from the same four failure modes: heavy Electron wrappers, cloud round-trip latency, Bluetooth headphones dropping into muffled 16 kHz call mode the instant you press record, and hotkeys dying silently after sleep or `CGEventTap` timeouts. Murmur solves each of these directly at the macOS systems layer.

- **Hold `Fn`** — Push-to-talk with 0ms first-syllable clipping. Release to transcribe and insert directly at the cursor.
- **Double-tap `Fn`** — Hands-free lock. Recording starts seamlessly on tap 1 so the opening syllable is never lost; tap `Fn` again to finish or `Esc` to cancel.
- **Smart Combo Protection** — `Fn + Delete`, `Fn + Arrows`, or `Fn + F-keys` cancel capture immediately so native macOS shortcuts remain undisturbed.
- **No-Input Pop-up Fallback** — If no editable field is focused (Finder, Desktop, read-only page), a floating editable card opens with `⌘C` one-click copy instead of failing silently.

<div align="center">
  <img src="assets/screenshot-studio.png" alt="Murmur Companion Studio Dashboard" width="900" />
</div>

---

## Architecture

```mermaid
flowchart LR
    A["CGEventTap / NSEvent<br/>HotkeyMonitor"] --> B["Deterministic FSM<br/>HotkeyStateMachine"]
    B --> C["AVCaptureSession<br/>16 kHz Float32 + vDSP FFT"]
    C --> D["60fps Non-Activating HUD<br/>FloatingPillController"]
    C --> E["Speech-to-Text Engine<br/>Parakeet TDT v3 ANE / SpeechAnalyzer / API"]
    E --> F["Stage 1: Rule Engine<br/>TextPostProcessor"]
    F --> G["Stage 2: Optional AI Polish<br/>FoundationModels / Ollama / Cloud"]
    G --> H["AX Tree Context<br/>FocusedInputDetector"]
    H -- "Editable Input / Terminal" --> I["Pasteboard Snapshot + Cmd+V<br/>TextInserter"]
    H -- "No Active Input" --> J["Floating Copy Card<br/>1-Click Copy"]
```

---

## Systems Engineering Highlights

### 1. Bluetooth A2DP Preservation (`AVCaptureSession` vs `AVAudioEngine`)
On macOS, `AVAudioEngine` always binds its underlying `AUHAL` to `CADefaultDeviceAggregate` (system default input + output), forcing Bluetooth headphones (Sony WH-1000XM3, AirPods, Bose) out of stereo A2DP playback into tinny 16 kHz HFP/SCO call mode—and overriding `kAudioOutputUnitProperty_CurrentDevice` back to the aggregate device.

[`AudioCaptureEngine.swift`](Sources/Murmur/Core/AudioCaptureEngine.swift) bypasses `AVAudioEngine` entirely in favor of **`AVCaptureSession` + `AVCaptureAudioDataOutput`**, inspecting CoreAudio `kAudioDevicePropertyTransportType` to bind exclusively to a wired external mic or the Mac's built-in microphone when the system default input is Bluetooth. Music stays in lossless stereo A2DP with zero HFP handoff delay, while CoreMedia delivers hardware-resampled 16 kHz mono `Float32` PCM directly to CoreML.

### 2. Self-Healing Global Hotkey Engine & Pure FSM
- [`HotkeyMonitor.swift`](Sources/Murmur/Core/HotkeyMonitor.swift) installs a primary `CGEventTap` (`.cgSessionEventTap` / `.headInsertEventTap`) and dispatches all actions asynchronously off the tap callback so AX, TCC, or audio I/O never trigger macOS `tapDisabledByTimeout`.
- Handles both `kVK_Function` (`63`) and `kVK_Globe` (`179`), falls back to `NSEvent` global/local monitors prior to Accessibility approval, upgrades seamlessly once granted, recovers automatically across `didWakeNotification` and `sessionDidBecomeActiveNotification`, and runs a 5-second health watchdog.
- [`HotkeyStateMachine.swift`](Sources/Murmur/Core/HotkeyStateMachine.swift) isolates all press/hold/double-tap/combo transitions into a pure, deterministic, unit-tested state machine decoupled from OS hooks.

### 3. Real-Time Accelerate `vDSP` FFT & Focus-Tracking HUD
- Incoming 16 kHz `Float32` buffers feed a rolling 256-sample Hann-windowed **Accelerate `vDSP_fft_zrip`** pipeline with perceptual dB scaling and asymmetric attack/release smoothing, driving a 15-bar live waveform at 60fps.
- [`FloatingPillController.swift`](Sources/Murmur/UI/FloatingPillController.swift) renders inside a custom borderless non-activating `NSPanel` (`.screenSaver` window level, `.canJoinAllSpaces`, `.fullScreenAuxiliary`) that never steals keyboard focus and tracks the active display via the frontmost app's `kAXFocusedWindowAttribute` frame—even when the mouse cursor is parked on another monitor.

### 4. Accessibility Context, Smart Spacing & Lossless Clipboard Insertion
- [`FocusedInputDetector.swift`](Sources/Murmur/Core/FocusedInputDetector.swift) traverses the macOS Accessibility hierarchy (with dedicated support for terminals like Ghostty, iTerm2, Warp, Kitty, Alacritty, WezTerm, and Apple Terminal) to detect editability, classify app tone (`coding`, `terminal`, `chat`, `writing`, `general`), read the active window title, and extract surrounding text before the cursor.
- [`TextPostProcessor.swift`](Sources/Murmur/Core/TextPostProcessor.swift) executes spoken commands (`"scratch that"`, `"new line"`, `"new paragraph"`), strips verbal fillers/stutters without mangling real words, expands voice snippets, and applies cursor-aware leading spaces and mid-sentence capitalization.
- [`TextInserter.swift`](Sources/Murmur/Core/TextInserter.swift) captures a full multi-representation `NSPasteboard` snapshot, injects via synthesized `⌘V` (`CGEvent`), and restores the original clipboard if untouched.

### 5. Programmatic App Icon & Zero-Asset Bundle
- [`scripts/generate_icon.swift`](scripts/generate_icon.swift) synthesizes all 10 macOS `.iconset` resolutions procedurally with `CoreGraphics` gradients and squircle clipping at build time—no binary design assets required.

---

## Transcription & Polish Backends

### Speech-to-Text Engines

| Engine | Execution | Typical Latency | Highlights |
| :--- | :--- | :--- | :--- |
| **Parakeet TDT v3 (CoreML)** | On-Device (ANE) | ~100–200ms | 25 languages, punctuation, decode-time custom hotword biasing via FluidAudio |
| **Apple Neural Speech** | On-Device (ANE) | ~80–150ms | macOS 26 `SpeechAnalyzer` live streaming + `AnalysisContext` vocabulary |
| **Apple Dictation** | On-Device | ~120ms | Pre-installed macOS 26 streaming fallback, zero model download |
| **Groq Whisper Large-v3 Turbo** | Optional Cloud | ~200ms | Zero-dependency multipart WAV client |
| **OpenAI GPT-4o Transcribe** | Optional Cloud | ~300–500ms | Supports `gpt-4o-transcribe`, `gpt-4o-mini-transcribe`, `whisper-1` |
| **Custom OpenAI Endpoint** | Self-Hosted / Local | Varies | Drop-in for `whisper.cpp`, `mlx-whisper`, `faster-whisper-server` |

### Optional Stage-2 AI Polish

| Provider | Execution | Notes |
| :--- | :--- | :--- |
| **Off (Rule-Based Only)** | On-Device (0ms) | Deterministic filler/stutter cleanup, spoken commands, snippets, smart spacing |
| **Apple Intelligence** | On-Device | macOS 26 `FoundationModels` (`SystemLanguageModel` / `LanguageModelSession`) |
| **Local LLM** | Local | Ollama, LM Studio, or `mlx-lm` via `/v1/chat/completions` |
| **Groq Llama 3.1 / OpenAI** | Optional Cloud | Context-aware grammar & false-start repair with hallucination length guardrails |

---

## Requirements

- **macOS 26.0+** on **Apple Silicon**
- **Xcode / Swift 6.0+** toolchain
- **Microphone** & **Accessibility** permissions (guided in-app onboarding)
- Recommended: in **System Settings → Keyboard**, set *"Press 🌐 key to"* → **Do Nothing**

---

## Quick Start

### Option 1: Let Your AI Agent Install Everything

Copy and paste this into Claude Code, Cursor, Codex, Antigravity, or any local coding agent:

```text
Install and set up Murmur from https://github.com/ferremek/murmur on my Mac:
1. Verify I'm on Apple Silicon with macOS 26+ and a Swift 6 / Xcode toolchain (`sw_vers`, `uname -m`, `swift --version`). If anything is missing, tell me clearly what to install first.
2. Clone https://github.com/ferremek/murmur.git into ~/Code/murmur (or pull latest if it already exists).
3. Run `swift test` to verify all unit tests pass.
4. Build, code-sign, and install `/Applications/Murmur.app` by running `./scripts/build_app.sh release`.
5. Launch `/Applications/Murmur.app` and verify it is running in the menu bar.
6. Check `defaults read com.apple.HIToolbox AppleFnUsageType` — if it is not `0` ("Do Nothing"), offer to set it to `0` so pressing Fn/Globe doesn't trigger the emoji picker or input-source switcher.
7. Walk me through granting Microphone and Accessibility permissions in Murmur's onboarding and optionally installing the on-device Parakeet TDT v3 Neural Engine model in Settings.
```

### Option 2: Manual Build & Run

```bash
git clone https://github.com/ferremek/murmur.git
cd murmur

# Build release binary, generate .icns, sign bundle, and install to /Applications/Murmur.app
./scripts/build_app.sh release

# Launch
open /Applications/Murmur.app
```

> **Tip on Code Signing:** `scripts/build_app.sh` automatically selects your local `Apple Development` signing identity if present (falling back to ad-hoc signing) so macOS TCC Accessibility & Microphone permissions persist cleanly across rebuilds.

## Tests

```bash
swift test
```

Covers deterministic hotkey FSM transitions (hold, double-tap lock, accidental tap timeout, combo cancellation), Fn/Globe keyCode matching, Bluetooth A2DP audio device resolution, filler/stutter/spoken-command processing, cursor-aware leading spacing, snippet expansion, app tone classification, WAV RIFF header encoding, and dictation analytics.

---

## Project Structure

```text
Sources/
├── MurmurApp/
│   └── MurmurApp.swift              # Accessory app lifecycle, menu bar panel, studio window
└── Murmur/
    ├── Core/
    │   ├── AudioCaptureEngine.swift # AVCaptureSession 16 kHz capture, BT A2DP preservation, vDSP FFT
    │   ├── HotkeyMonitor.swift      # Self-healing CGEventTap + NSEvent fallback + wake/watchdog
    │   ├── HotkeyStateMachine.swift # Pure, unit-tested hold / double-tap / combo FSM
    │   ├── MurmurController.swift   # @MainActor pipeline orchestrator
    │   ├── FocusedInputDetector.swift # AX hierarchy inspection, app tone & cursor context
    │   ├── TextPostProcessor.swift  # Spoken commands, fillers, stutters, snippets, smart spacing
    │   ├── TextInserter.swift       # Pasteboard snapshot + CGEvent Cmd+V + clipboard restore
    │   ├── PermissionsManager.swift # Live Mic / Accessibility / Speech TCC polling
    │   └── SoundFeedback.swift      # Procedurally synthesized raised-cosine tactile audio cues
    ├── Transcription/
    │   ├── ParakeetLocalEngine.swift    # FluidAudio CoreML ANE actor + hotword biasing
    │   ├── AppleSpeechEngine.swift      # macOS 26 SpeechAnalyzer streaming & asset manager
    │   ├── AIPolishEngine.swift         # FoundationModels + OpenAI-compatible polish w/ guardrails
    │   └── OpenAICompatibleEngine.swift # Zero-dependency multipart WAV client
    ├── Models/
    │   ├── DictationRecord.swift
    │   ├── MurmurSettings.swift
    │   └── MurmurState.swift
    └── UI/
        ├── FloatingPillController.swift # Non-activating NSPanel + multi-monitor AX screen tracking
        ├── FloatingPillView.swift       # Waveform bar, hands-free controls, editable Copy card
        ├── MenuBarPopoverView.swift     # Detached floating menu bar card
        ├── DashboardView.swift          # Companion Studio (metrics, playground, history, settings)
        ├── OnboardingView.swift         # Guided permission & live test flow
        └── DesignSystem.swift
Tests/
└── MurmurTests/
    └── MurmurCoreTests.swift
scripts/
├── build_app.sh                     # Release build, .app bundle, codesign & /Applications sync
└── generate_icon.swift              # Procedural CoreGraphics .iconset generator
```

---

## License

[MIT](LICENSE) © 2026 Ferre Mekelenkamp
