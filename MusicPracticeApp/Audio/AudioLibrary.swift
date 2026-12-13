import AVFoundation
import Foundation
import SwiftUI

@MainActor
final class AudioLibrary: ObservableObject {
    @Published private(set) var songs: [SongProject] = []
    @Published private(set) var currentSong: SongProject?
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTime: TimeInterval = 0
    @Published var playbackRate: Float = 1.0 {
        didSet { player?.rate = playbackRate }
    }

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?

    private var songsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Songs", isDirectory: true)
    }

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        try? FileManager.default.createDirectory(at: songsDirectory, withIntermediateDirectories: true)
        loadLibrary()
    }

    func importAudio(from sourceURL: URL) throws {
        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer { if hasAccess { sourceURL.stopAccessingSecurityScopedResource() } }
        let destination = uniqueDestination(for: sourceURL.lastPathComponent)
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        let project = SongProject(
            title: sourceURL.deletingPathExtension().lastPathComponent,
            fileName: destination.lastPathComponent
        )
        songs.insert(project, at: 0)
        saveLibrary()
        load(project)
    }

    func load(_ song: SongProject) {
        stop()
        let url = songsDirectory.appendingPathComponent(song.fileName)
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: url)
            newPlayer.enableRate = true
            newPlayer.prepareToPlay()
            player = newPlayer
            currentSong = song
            duration = newPlayer.duration
            currentTime = 0
        } catch {
            currentSong = nil
            player = nil
            duration = 0
            currentTime = 0
        }
    }

    func playPause() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            progressTimer?.invalidate()
        } else {
            player.rate = playbackRate
            player.play()
            isPlaying = true
            startProgressTimer()
        }
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
        isPlaying = false
        currentTime = 0
        progressTimer?.invalidate()
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let bounded = min(max(0, time), duration)
        player.currentTime = bounded
        currentTime = bounded
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
                if !player.isPlaying {
                    self.isPlaying = false
                    self.progressTimer?.invalidate()
                }
            }
        }
    }

    private func uniqueDestination(for fileName: String) -> URL {
        let source = URL(fileURLWithPath: fileName)
        let base = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        var candidate = songsDirectory.appendingPathComponent(fileName)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let suffix = ext.isEmpty ? "" : ".\(ext)"
            candidate = songsDirectory.appendingPathComponent("\(base) \(index)\(suffix)")
            index += 1
        }
        return candidate
    }

    private var libraryURL: URL {
        songsDirectory.appendingPathComponent("library.json")
    }

    private func loadLibrary() {
        guard let data = try? Data(contentsOf: libraryURL),
              let decoded = try? JSONDecoder().decode([SongProject].self, from: data) else { return }
        songs = decoded.filter {
            FileManager.default.fileExists(atPath: songsDirectory.appendingPathComponent($0.fileName).path)
        }
    }

    private func saveLibrary() {
        guard let data = try? JSONEncoder().encode(songs) else { return }
        try? data.write(to: libraryURL, options: .atomic)
    }
}
