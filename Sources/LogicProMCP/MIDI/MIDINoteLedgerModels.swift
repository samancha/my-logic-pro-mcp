import Foundation

enum MIDINoteLedgerParseStatus: String, Codable, Sendable {
    case parsed
    case partial
    case unsupported
    case unreadable
}

struct MIDINoteLedgerParseResult: Codable, Sendable {
    let status: MIDINoteLedgerParseStatus
    let sourceLabel: String
    let format: Int?
    let ticksPerQuarterNote: Int?
    let tracks: [MIDINoteLedgerSourceTrack]
    let warnings: [String]

    private enum CodingKeys: String, CodingKey {
        case status
        case sourceLabel = "source_label"
        case format
        case ticksPerQuarterNote = "ticks_per_quarter_note"
        case tracks
        case warnings
    }
}

struct MIDINoteLedgerSourceTrack: Codable, Sendable {
    let evidenceTrackIndex: Int
    let name: String?
    let notes: [MIDINoteLedgerNote]

    private enum CodingKeys: String, CodingKey {
        case evidenceTrackIndex = "evidence_track_index"
        case name
        case notes
    }
}

struct MIDINoteLedgerNote: Codable, Sendable {
    let note: String
    let midiNote: Int
    let channel: Int
    let startBeat: Double
    let lengthBeats: Double
    let velocity: Int

    private enum CodingKeys: String, CodingKey {
        case note
        case midiNote = "midi_note"
        case channel
        case startBeat = "start_beat"
        case lengthBeats = "length_beats"
        case velocity
    }
}
