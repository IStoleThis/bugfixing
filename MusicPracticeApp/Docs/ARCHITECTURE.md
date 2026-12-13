# Architecture

## Product direction

Build a local-first music practice studio. The first instrument workflow is guitar, while the data model and audio pipeline remain instrument-agnostic.

## Modules

1. Library and import — Files picker adapters import user-accessible audio into app-managed project storage.
2. Audio playback — AVFoundation handles decoding, playback, seeking, and playback rate.
3. Source separation — a model adapter returns named stems (vocals, drums, bass, guitar, piano, other). The UI only offers stems that were actually produced.
4. Transcription — isolated audio is converted into timestamped note events with confidence values.
5. Guitar arrangement — note events are mapped to playable string/fret positions. Multiple valid positions are ranked for beginner-friendly movement.
6. Notation — MIDI/note events feed a notation renderer and guitar tablature renderer.
7. Practice engine — metronome, count-in, section markers, A/B looping, and speed control.
8. Performance analysis — microphone input is compared with expected pitch and onset timing; feedback includes confidence and latency.
9. Lyrics — lyrics are displayed only when supplied by the user or obtained through a licensed/authorized provider, with timestamp alignment where available.

## Local-first constraints

- Imported audio and project metadata remain on device by default.
- Model files are optional, versioned assets installed separately from the app binary.
- Heavy model inference must be benchmarked on supported devices before claiming real-time capability.
- The iPhone 13 Pro is the initial performance target.
- Cloud processing is not part of the initial design.

## AI pipeline

Audio file -> decode/resample -> stem separation -> guitar stem -> note transcription -> note events -> string/fret optimization -> tab/notation

Keep each stage replaceable. A failed or low-confidence stage must be surfaced as uncertain rather than silently inventing notes.

## Initial implementation milestones

- M0: SwiftUI app shell, local audio import, playback, tempo control, metronome, fretboard.
- M1: persistent song library and practice projects.
- M2: benchmark and integrate a commercially compatible on-device source-separation model.
- M3: guitar transcription and confidence-aware tablature.
- M4: microphone practice evaluation and section retry.
- M5: authorized lyrics and synchronized vocal practice.
- M6: expand to bass, drums, keys, and other instruments.

## Import-source policy

The app can support local audio and future provider adapters. Streaming platforms and video sites are not assumed to permit downloading or extracting their protected audio. Each adapter must use an authorized API/export/share mechanism and respect provider terms and copyright.
