# Wavecraft

Wavecraft is a native iPhone multitrack audio editor that brings a small, touch-friendly version of the legacy Audacity workflow to iOS: drop audio onto tracks, drag clips along the timeline, trim clip edges, select a range, and crop, split, delete, copy, or apply a quick effect.

It is an original SwiftUI + AVFoundation app. The two reference repositories ([soundcraft](https://github.com/storytold/soundcraft) and [loopcraft](https://github.com/storytold/loopcraft)) are Rust/egui DAWs; no code or assets from them were copied. Their non-destructive clip/track/undo model was the design inspiration.

## Features

- **Multitrack timeline** with a shared ruler, playhead, waveform clips, zoom, and an overview strip.
- **Two tools**:
  - **Select** — drag on a clip or the ruler to make a time selection; tap to move the playhead.
  - **Move** — drag a clip left/right to change its start time, or up/down onto another track.
- **Trimming** — drag the white handle at the leading or trailing edge of any clip to crop it non-destructively (the audio source is kept, so it can be trimmed back out again).
- **Crop / Split / Delete / Copy / Cut / Paste** — Crop keeps the selection inside the selected clip (or all clips overlapping a ruler selection); Delete removes the selection and closes the gap (ripple delete); Split cuts clips at the playhead.
- **Effects** (on the selected clip, or inside a time selection when one is active): Amplify +3 dB, Amplify −3 dB, Normalize to −1 dB, Fade In, Fade Out, Reverse.
- **Tracks** — add/remove tracks, mute, solo, and a draggable gain strip per track. Overlapping clips are mixed.
- **Drag and drop**:
  - Touch and hold the white grip on a clip to lift it with the system drag-and-drop interaction; drop it on any lane at a new time/track.
  - Drag audio files from the Files app onto a lane (or onto the empty timeline) to import them.
  - The file picker can also import one or more audio files.
- **Playback** with AVAudioEngine: play/pause, stop, skip to start/end, loop the selection (or the whole project when nothing is selected).
- **Recording** from the microphone into a new clip.
- **Undo / Redo** with 60 steps, grouped trim/move/gain drags as single steps.
- **Autosave** to Application Support (float32 CAF media + JSON manifest), restored on the next launch.
- **Export** the audible mix to a 16-bit stereo WAV and share it through the system share sheet.
- **Demo session** on first launch with an original synthesized four-track song (drums, bass, chords, lead).

## Open and run

Requirements: macOS with **Xcode 16 or newer** (iOS 17 SDK), iOS 17.0+.

1. Open `Wavecraft.xcodeproj` in Xcode.
2. Choose the `Wavecraft` scheme and an iPhone simulator.
3. Press Run. No third-party packages are needed.
4. For a physical iPhone, select your team under **Signing & Capabilities** (the bundle ID is `com.wavecraft.editor`; change it if needed) and set the run destination to your device.

The target is iPhone-only and supports portrait and both landscape orientations. Microphone use requires the included `NSMicrophoneUsageDescription`.

## Usage tips

- To crop a clip: switch to **Select**, drag across the part you want to keep, then tap **Crop**.
- To shorten a clip precisely: drag its white edge handles, or select a range and tap **Delete** (ripple delete).
- In **Move** mode, drag the body of a clip anywhere on the lane, then move up/down across lanes. For system drag and drop, hold the white grip and drag.
- Drag from Files onto a lane to drop an audio file at that time; several files drop one after another.
- Tap the ruler to move the playhead, or drag on it to select a range across all tracks.
- When there are more tracks than fit on screen, scroll the track list by dragging on the left track-controls column.

## Project layout

```
Wavecraft.xcodeproj/        Generated Xcode project and shared scheme
Wavecraft/
  App/                      App entry, EditorStore, root EditorScreen
  Core/                     Platform-neutral editing engine (Foundation only)
    AudioBuffer.swift       Stereo float PCM buffer
    Models.swift            TimeRange, AudioClip, Track, AudioProject, effects
    ProjectEditor.swift     Trim/crop/split/delete/copy/paste/effects/undo
    Mixdown.swift           Mixdown renderer and waveform envelope math
    ProjectManifest.swift   JSON-safe session manifest and rehydration
    DemoProject.swift       Synthesized demo song
    Timecode.swift          Time formatting and tick helpers
  Audio/                    AVFoundation layer
    AudioFileIO.swift       Import conversion, CAF session media, WAV export
    PlaybackController.swift AVAudioEngine playback and looping
    RecordingController.swift Microphone recording
    SessionStorage.swift    Autosave actor and export service
  UI/                       SwiftUI views (timeline, clips, toolbar, transport)
  Resources/                Info.plist and Assets.xcassets (app icon, colors)
Tests/WavecraftCoreTests/   32 SwiftPM tests for the editing core
Package.swift               SwiftPM wrapper for Wavecraft/Core + tests
scripts/generate_xcodeproj.py  Regenerates the .xcodeproj after file changes
```

## Tests

The editing core in `Wavecraft/Core` has no UIKit/AVFoundation dependency and is covered by SwiftPM tests:

```sh
swift test
```

The 32 tests cover trimming, cropping, moving across tracks, undo/redo, ripple delete, cut/copy/paste, split, effects, mixdown rendering, export-related mixing, manifest round-trip, the demo project, timecode, and waveform envelopes.

After adding or removing Swift files, regenerate the Xcode project with:

```sh
python3 scripts/generate_xcodeproj.py
```

## Notes and limitations

- **Build status:** the project was authored in a Linux environment without Xcode or the iOS SDK. The pure Swift core compiles and its tests pass, and every Swift file passes a syntax parse. The GitHub Actions workflow in `.github/workflows/ios-simulator-build.yml` builds an unsigned IPA on a macOS runner with `xcodebuild` and uploads it as a workflow artifact; you sign the IPA locally before installing it. The SwiftUI/AVFoundation app target has **not** been compiled, run, or visually checked in the Linux environment. Open it on a Mac with Xcode 16+ to build and verify the UI.
- Imported and recorded audio is converted to 44.1 kHz stereo float for editing; compressed formats are decoded through AVAudioFile.
- Editing operations are non-destructive until an effect is applied to a clip or range; effects make a processed copy of the buffer.
- Export writes `Documents/Exports/Wavecraft Mix.wav` and replaces the previous export.
- Autosave keeps one session in Application Support; "New Session" replaces it.
- Playback pauses when an edit starts. Audio-interruption handling (phone calls, unplugging headphones) is not implemented.
