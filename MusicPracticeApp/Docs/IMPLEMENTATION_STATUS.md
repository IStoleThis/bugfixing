# Implementation status

## Milestone 0 — starter foundation

Implemented:
- SwiftUI iOS application target.
- Local audio import from the iOS Files picker.
- App-private song storage and JSON library index.
- AVAudioPlayer playback, seeking, and 0.5x–1.5x playback-rate control.
- AVAudioEngine-based audible metronome with adjustable 30–240 BPM.
- Interactive six-string, 13-position beginner fretboard.
- Replaceable protocols for future on-device stem separation and guitar transcription.
- GitHub Actions iOS Simulator build workflow.

Not yet implemented:
- Source-separation model and model-weight packaging.
- Guitar audio transcription and playable tablature generation.
- Sheet-music renderer.
- Microphone scoring, note-error detection, and section retry.
- Lyrics and vocal synchronization.
- Provider-specific music imports.

The first build must pass in GitHub Actions before this milestone is considered verified on a simulator. Device installation and microphone/audio behavior still require physical-device testing.
