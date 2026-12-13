# Music Practice

A native SwiftUI iPhone app for learning songs, beginning with guitar practice.

## Current starter milestone

- Import audio files from the iOS Files picker.
- Keep imported audio in the app's Documents/Songs folder.
- Play, pause, seek, and adjust playback speed.
- Run an audible adjustable metronome.
- Explore a beginner-friendly six-string guitar fretboard.
- Keep audio separation and transcription behind explicit interfaces until on-device models are integrated and validated.

## Build

Open MusicPracticeApp.xcodeproj in Xcode, select the MusicPracticeApp scheme, choose an iPhone simulator or connected iPhone, then Build and Run.

The project targets iOS 16.0+ and uses only Apple frameworks in this starter.

## Important scope notes

This is the app foundation, not the completed AI product. Instrument separation, guitar transcription, tablature generation, microphone scoring, and lyrics synchronization are planned modules. The app must never display fabricated AI results when a model is unavailable.

The first import path is local audio through Files. Additional source adapters can be added only where the source provides a permitted way to access the audio.

## Project structure

- App/: SwiftUI entry point and screens.
- Audio/: audio import, playback, and metronome.
- Guitar/: fretboard and beginner note display.
- Models/: song and stem domain models.
- AI/: interfaces for future on-device separation and transcription.
- Docs/: architecture and implementation roadmap.
