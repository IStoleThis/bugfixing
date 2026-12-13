import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var library = AudioLibrary()
    @State private var showingImporter = false
    @State private var importError: String?
    @State private var bpm = 80
    @State private var metronomeRunning = false
    @State private var selectedTab = 0
    @State private var metronome = MetronomeEngine()

    var body: some View {
        TabView(selection: $selectedTab) {
            libraryScreen
                .tabItem { Label("Library", systemImage: "music.note.list") }
                .tag(0)
            practiceScreen
                .tabItem { Label("Practice", systemImage: "play.circle") }
                .tag(1)
            GuitarFretboardView()
                .padding()
                .tabItem { Label("Guitar", systemImage: "guitars") }
                .tag(2)
        }
        .tint(.orange)
        .onChange(of: bpm) { newValue in metronome.bpm = newValue }
        .onDisappear { metronome.stop() }
        .alert("Import failed", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "The selected audio file could not be imported.")
        }
    }

    private var libraryScreen: some View {
        NavigationStack {
            Group {
                if library.songs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 42))
                            .foregroundStyle(.secondary)
                        Text("Your music library is empty")
                            .font(.headline)
                        Text("Import an audio file to start a practice project.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else {
                    List {
                        ForEach(library.songs) { song in
                            Button {
                                library.load(song)
                                selectedTab = 1
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "waveform")
                                        .font(.title2)
                                        .foregroundStyle(.orange)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(song.title).foregroundStyle(.primary)
                                        Text(song.importedAt, style: .date)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("My Songs")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingImporter = true } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Import audio")
                }
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.audio, .mp3, .wav, .mpeg4Audio],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do {
                        try library.importAudio(from: url)
                        selectedTab = 1
                    } catch {
                        importError = error.localizedDescription
                    }
                case .failure(let error):
                    importError = error.localizedDescription
                }
            }
        }
    }

    private var practiceScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.system(size: 42))
                            .foregroundStyle(.orange)
                        Text(library.currentSong?.title ?? "Choose a song")
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)
                        Text("Guitar practice studio")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)

                    VStack(spacing: 8) {
                        Slider(value: Binding(
                            get: { library.currentTime },
                            set: { library.seek(to: $0) }
                        ), in: 0...max(library.duration, 1))
                        HStack {
                            Text(timeString(library.currentTime))
                            Spacer()
                            Text(timeString(library.duration))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 34) {
                        Button { library.stop() } label: {
                            Image(systemName: "stop.fill").font(.title2)
                        }
                        Button { library.playPause() } label: {
                            Image(systemName: library.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 64))
                        }
                        .disabled(library.currentSong == nil)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Playback speed").font(.headline)
                            Spacer()
                            Text("\(library.playbackRate, specifier: "%.2f")×")
                                .monospacedDigit()
                                .foregroundStyle(.orange)
                        }
                        Slider(value: Binding(
                            get: { Double(library.playbackRate) },
                            set: { library.playbackRate = Float($0) }
                        ), in: 0.5...1.5, step: 0.05)
                    }
                    .padding()
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

                    metronomeCard

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Instrument separation", systemImage: "slider.horizontal.3")
                            .font(.headline)
                        Text("The on-device AI separation model is not integrated yet. This starter will not pretend to show extracted tracks until a real model is installed and validated.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                }
                .padding()
            }
            .navigationTitle("Practice")
        }
    }

    private var metronomeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Metronome", systemImage: "metronome.fill").font(.headline)
                Spacer()
                Button(metronomeRunning ? "Stop" : "Start") {
                    if metronomeRunning {
                        metronome.stop()
                    } else {
                        metronome.bpm = bpm
                        metronome.start()
                    }
                    metronomeRunning.toggle()
                }
                .buttonStyle(.borderedProminent)
            }
            HStack {
                Button { bpm = max(30, bpm - 1) } label: { Image(systemName: "minus.circle") }
                Spacer()
                Text("\(bpm) BPM").font(.title2.bold().monospacedDigit())
                Spacer()
                Button { bpm = min(240, bpm + 1) } label: { Image(systemName: "plus.circle") }
            }
            Slider(value: Binding(
                get: { Double(bpm) },
                set: { bpm = Int($0) }
            ), in: 30...240, step: 1)
        }
        .padding()
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private func timeString(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(0, Int(time))
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }
}
