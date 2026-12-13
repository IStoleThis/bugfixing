import Foundation

enum InstrumentStem: String, CaseIterable, Identifiable, Codable {
    case vocals, guitar, bass, drums, piano, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .vocals: return "Vocals"
        case .guitar: return "Guitar"
        case .bass: return "Bass"
        case .drums: return "Drums"
        case .piano: return "Piano"
        case .other: return "Other"
        }
    }
}

struct SongProject: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var fileName: String
    var importedAt: Date

    init(id: UUID = UUID(), title: String, fileName: String, importedAt: Date = .now) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.importedAt = importedAt
    }
}

struct StemAsset: Identifiable, Codable, Equatable {
    let id: UUID
    let instrument: InstrumentStem
    let fileName: String
    var confidence: Double?

    init(id: UUID = UUID(), instrument: InstrumentStem, fileName: String, confidence: Double? = nil) {
        self.id = id
        self.instrument = instrument
        self.fileName = fileName
        self.confidence = confidence
    }
}


/// Replaceable boundary for an on-device source-separation model.
/// Implementations must return only stems actually produced by the model.
protocol OnDeviceStemSeparationService {
    func separate(audioURL: URL) async throws -> [StemAsset]
}

/// A timestamped detected note from a monophonic or polyphonic guitar transcription.
struct GuitarNoteEvent: Identifiable, Codable, Equatable {
    let id: UUID
    var midiPitch: Int
    var startTime: TimeInterval
    var duration: TimeInterval
    var confidence: Double

    init(id: UUID = UUID(), midiPitch: Int, startTime: TimeInterval, duration: TimeInterval, confidence: Double) {
        self.id = id
        self.midiPitch = midiPitch
        self.startTime = startTime
        self.duration = duration
        self.confidence = confidence
    }
}

/// A replaceable boundary for converting an isolated guitar recording into note events.
protocol GuitarTranscriptionService {
    func transcribe(audioURL: URL) async throws -> [GuitarNoteEvent]
}
