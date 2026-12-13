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
