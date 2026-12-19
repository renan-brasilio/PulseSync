# PulseSync

Automatically sync your **Soundbrenner Pulse** wearable to **any song playing on iOS** (Spotify, YouTube, Apple Music, SoundCloud, etc.) — with **automatic BPM tracking**, **auto-start**, and **auto-pause**, and **no microphone required**.

## How It Works

```
Spotify / YouTube / Any iOS App
        │
        ▼ (Internal system audio via ReplayKit `.audioApp` — no mic!)
PulseSyncBroadcast (Broadcast Upload Extension, <15 MB RAM)
  ├── AudioActivityDetector  → Auto-Start / Auto-Pause (RMS dBFS hysteresis)
  └── TempoEstimator (vDSP)  → Real-Time Spectral Flux + Autocorrelation BPM
        │
        ▼ (App Groups + Darwin Notifications)
PulseSync App (Background Audio Keep-Alive)
  └── MIDIClockEngine        → Virtual CoreMIDI Source ("PulseSync Clock")
                               0xFA Start · 0xF8 Clock (24 PPQN) · 0xFC Stop
        │
        ▼ (iOS CoreMIDI)
The Metronome by Soundbrenner → Soundbrenner Pulse Wearable (BLE)
```

### Why This Architecture?
- **Works with any audio source on iOS** (Spotify, YouTube, Apple Music, browser audio) even with headphones/AirPods on, because it taps internal system audio via `RPBroadcastSampleHandler` (`RPSampleBufferType.audioApp`) instead of the microphone.
- **No proprietary Soundbrenner BLE reverse-engineering needed**: *The Metronome by Soundbrenner* natively supports CoreMIDI Clock Sync on iOS, so PulseSync exposes a virtual CoreMIDI source (`PulseSync Clock`) that automatically starts, adjusts tempo, and pauses your Soundbrenner Pulse.

## Setup on Your iPhone

### 1. Build & Install via Xcode
1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you don't already have it (`brew install xcodegen`).
2. Generate the Xcode project:
   ```bash
   xcodegen generate
   open PulseSync.xcodeproj
   ```
3. In Xcode, select your **Development Team** under *Signing & Capabilities* for both the `PulseSync` and `PulseSyncBroadcast` targets.
   - If you change the Bundle ID prefix, make sure the App Group (`group.com.pulsesync.shared`) matches in both `.entitlements` files and `Sources/Shared/PulseSyncConstants.swift`.
4. Build and run `PulseSync` on your physical iPhone.

### 2. Connect to Soundbrenner (One-Time)
1. Open **The Metronome by Soundbrenner** on your iPhone and pair your **Soundbrenner Pulse**.
2. Go to **Settings → MIDI → MIDI Sync**, enable MIDI Clock Receive, and select **`PulseSync Clock`**.
3. Open **PulseSync** and tap **Test Pulse** to verify your Soundbrenner Pulse starts/stops immediately.

### 3. Jam!
1. Tap the **Broadcast** button in PulseSync → select **PulseSync** → **Start Broadcast**.
2. Switch to **Spotify** or **YouTube** and hit **Play** — your Soundbrenner Pulse will automatically start vibrating at the song's tempo, update when the song changes, and pause when you pause.

## Features
- **Auto-Start & Auto-Pause**: Hysteresis-based RMS silence detector ignores brief musical breakdowns and pauses cleanly when playback stops.
- **Real-Time vDSP Beat Tracking**: Lightweight spectral-flux onset detector + harmonic autocorrelation with perceptual tempo prior (60–195 BPM) and parabolic peak interpolation.
- **Instant Live Controls**: `÷2` / `×2` half-time & double-time buttons, `−1` / `+1` BPM nudge, **Lock BPM**, **Tap Tempo**, and **Test Pulse**.

## Known iOS Limitations
- **DRM-protected video streams**: iOS `replayd` may mute `.audioApp` for strictly DRM-protected video playback (e.g., Netflix or certain DRM YouTube videos). Standard Spotify and YouTube tracks pass through normally.
- **Personal sideloading**: ReplayKit Broadcast Upload Extensions designed to read third-party app audio are intended for personal use / sideloading rather than App Store distribution.

## License
MIT
