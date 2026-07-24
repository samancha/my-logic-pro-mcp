import Foundation

enum MIDINoteLedgerParser {
    private static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func parse(fileAt path: String, sourceLabel: String? = nil) -> MIDINoteLedgerParseResult {
        let url = URL(fileURLWithPath: path)
        do {
            let data = try Data(contentsOf: url)
            return parse(data: data, sourceLabel: sourceLabel ?? url.lastPathComponent)
        } catch {
            return MIDINoteLedgerParseResult(
                status: .unreadable,
                sourceLabel: sourceLabel ?? path,
                format: nil,
                ticksPerQuarterNote: nil,
                tracks: [],
                warnings: ["Unable to read MIDI evidence: \(error.localizedDescription)"]
            )
        }
    }

    static func parse(data: Data, sourceLabel: String = "provided-midi") -> MIDINoteLedgerParseResult {
        var reader = MIDIByteReader(data: data)
        var warnings: [String] = []

        guard reader.readASCII(count: 4) == "MThd" else {
            return unsupported(sourceLabel: sourceLabel, warning: "Missing MThd header")
        }
        guard let headerLength = reader.readUInt32(), headerLength >= 6,
              let format = reader.readUInt16(),
              let trackCount = reader.readUInt16(),
              let division = reader.readUInt16()
        else {
            return unsupported(sourceLabel: sourceLabel, warning: "Incomplete MIDI header")
        }

        if headerLength > 6 {
            _ = reader.skip(Int(headerLength) - 6)
        }

        guard format == 0 || format == 1 else {
            return unsupported(sourceLabel: sourceLabel, warning: "MIDI format \(format) is unsupported; only type 0 and 1 are supported")
        }

        guard division & 0x8000 == 0 else {
            return unsupported(sourceLabel: sourceLabel, warning: "SMPTE time division is unsupported; export the file with PPQ timing")
        }

        guard trackCount > 0 else {
            return unsupported(sourceLabel: sourceLabel, warning: "MIDI file contains no track chunks")
        }

        guard division > 0 else {
            return unsupported(sourceLabel: sourceLabel, warning: "MIDI PPQ division must be greater than zero")
        }

        let ticksPerQuarterNote = Int(division)
        var sourceTracks: [MIDINoteLedgerSourceTrack] = []

        for evidenceTrackIndex in 0..<Int(trackCount) {
            guard reader.readASCII(count: 4) == "MTrk", let trackLength = reader.readUInt32() else {
                warnings.append("Track \(evidenceTrackIndex) is missing an MTrk header")
                break
            }
            guard let trackReader = reader.readChildReader(count: Int(trackLength)) else {
                warnings.append("Track \(evidenceTrackIndex) is truncated")
                break
            }
            let parsedTrack = parseTrack(
                reader: trackReader,
                evidenceTrackIndex: evidenceTrackIndex,
                ticksPerQuarterNote: ticksPerQuarterNote,
                warnings: &warnings
            )
            sourceTracks.append(parsedTrack)
        }

        let status: MIDINoteLedgerParseStatus = warnings.isEmpty ? .parsed : .partial
        return MIDINoteLedgerParseResult(
            status: status,
            sourceLabel: sourceLabel,
            format: Int(format),
            ticksPerQuarterNote: ticksPerQuarterNote,
            tracks: sourceTracks,
            warnings: warnings
        )
    }

    private static func parseTrack(
        reader trackReader: MIDIByteReader,
        evidenceTrackIndex: Int,
        ticksPerQuarterNote: Int,
        warnings: inout [String]
    ) -> MIDINoteLedgerSourceTrack {
        var reader = trackReader
        var absoluteTick = 0
        var runningStatus: UInt8?
        var name: String?
        var activeNotes: [NoteKey: [ActiveNote]] = [:]
        var completedNotes: [MIDINoteLedgerNote] = []

        while !reader.isAtEnd {
            guard let delta = reader.readVariableLengthQuantity() else {
                warnings.append("Track \(evidenceTrackIndex) has an invalid delta-time value")
                break
            }
            absoluteTick += delta

            guard var status = reader.readByte() else { break }
            var firstDataByte: UInt8?
            if status < 0x80 {
                guard let previous = runningStatus else {
                    warnings.append("Track \(evidenceTrackIndex) uses running status before a status byte")
                    break
                }
                firstDataByte = status
                status = previous
            } else if status < 0xF0 {
                runningStatus = status
            }

            if status == 0xFF {
                guard let metaType = reader.readByte(), let length = reader.readVariableLengthQuantity() else {
                    warnings.append("Track \(evidenceTrackIndex) has a malformed meta event")
                    break
                }
                if metaType == 0x03, let data = reader.readData(count: length) {
                    name = String(data: data, encoding: .utf8)
                } else if !reader.skip(length) {
                    warnings.append("Track \(evidenceTrackIndex) has a truncated meta event")
                    break
                }
                if metaType == 0x2F {
                    break
                }
                continue
            }

            if status == 0xF0 || status == 0xF7 {
                guard let length = reader.readVariableLengthQuantity(), reader.skip(length) else {
                    warnings.append("Track \(evidenceTrackIndex) has a truncated SysEx event")
                    break
                }
                continue
            }

            if status >= 0xF0 {
                guard skipSystemEvent(status: status, reader: &reader) else {
                    warnings.append("Track \(evidenceTrackIndex) has an unsupported or truncated system MIDI event 0x\(String(status, radix: 16))")
                    break
                }
                warnings.append("Track \(evidenceTrackIndex) skipped system MIDI event 0x\(String(status, radix: 16))")
                continue
            }

            let eventType = status & 0xF0
            let channel = Int(status & 0x0F) + 1
            guard let dataByte1 = firstDataByte ?? reader.readByte() else {
                warnings.append("Track \(evidenceTrackIndex) has a truncated MIDI event")
                break
            }

            let dataByteCount = midiDataByteCount(for: eventType)
            let dataByte2: UInt8?
            if dataByteCount == 2 {
                dataByte2 = reader.readByte()
                if dataByte2 == nil {
                    warnings.append("Track \(evidenceTrackIndex) has a truncated MIDI event")
                    break
                }
            } else {
                dataByte2 = nil
            }

            guard eventType == 0x80 || eventType == 0x90 else {
                continue
            }

            let midiNote = Int(dataByte1)
            let velocity = Int(dataByte2 ?? 0)
            let key = NoteKey(channel: channel, midiNote: midiNote)

            if eventType == 0x90, velocity > 0 {
                if let active = activeNotes[key], !active.isEmpty {
                    warnings.append("Track \(evidenceTrackIndex) has overlapping \(noteName(for: midiNote)) notes on channel \(channel)")
                }
                activeNotes[key, default: []].append(ActiveNote(startTick: absoluteTick, velocity: velocity))
                continue
            }

            guard var noteStack = activeNotes[key], !noteStack.isEmpty else {
                warnings.append("Track \(evidenceTrackIndex) has an unmatched note-off for \(noteName(for: midiNote)) on channel \(channel)")
                continue
            }
            let started = noteStack.removeFirst()
            activeNotes[key] = noteStack.isEmpty ? nil : noteStack
            let lengthTicks = max(0, absoluteTick - started.startTick)
            completedNotes.append(MIDINoteLedgerNote(
                note: noteName(for: midiNote),
                midiNote: midiNote,
                channel: channel,
                startBeat: beatValue(started.startTick, ticksPerQuarterNote: ticksPerQuarterNote),
                lengthBeats: beatValue(lengthTicks, ticksPerQuarterNote: ticksPerQuarterNote),
                velocity: started.velocity
            ))
        }

        for (key, noteStack) in activeNotes where !noteStack.isEmpty {
            warnings.append("Track \(evidenceTrackIndex) has \(noteStack.count) unterminated \(noteName(for: key.midiNote)) note(s) on channel \(key.channel)")
        }

        completedNotes.sort {
            if $0.startBeat == $1.startBeat {
                return $0.midiNote < $1.midiNote
            }
            return $0.startBeat < $1.startBeat
        }
        return MIDINoteLedgerSourceTrack(
            evidenceTrackIndex: evidenceTrackIndex,
            name: name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            notes: completedNotes
        )
    }

    private static func midiDataByteCount(for eventType: UInt8) -> Int {
        switch eventType {
        case 0xC0, 0xD0:
            return 1
        default:
            return 2
        }
    }

    private static func skipSystemEvent(status: UInt8, reader: inout MIDIByteReader) -> Bool {
        switch status {
        case 0xF1, 0xF3:
            return reader.skip(1)
        case 0xF2:
            return reader.skip(2)
        case 0xF6, 0xF8...0xFE:
            return true
        default:
            return false
        }
    }

    private static func beatValue(_ ticks: Int, ticksPerQuarterNote: Int) -> Double {
        guard ticksPerQuarterNote > 0 else { return 0 }
        let value = Double(ticks) / Double(ticksPerQuarterNote)
        return (value * 1_000_000).rounded() / 1_000_000
    }

    private static func noteName(for midiNote: Int) -> String {
        let pitch = noteNames[((midiNote % 12) + 12) % 12]
        let octave = midiNote / 12 - 2
        return "\(pitch)\(octave)"
    }

    private static func unsupported(sourceLabel: String, warning: String) -> MIDINoteLedgerParseResult {
        MIDINoteLedgerParseResult(
            status: .unsupported,
            sourceLabel: sourceLabel,
            format: nil,
            ticksPerQuarterNote: nil,
            tracks: [],
            warnings: [warning]
        )
    }

    private struct NoteKey: Hashable {
        let channel: Int
        let midiNote: Int
    }

    private struct ActiveNote {
        let startTick: Int
        let velocity: Int
    }
}

private struct MIDIByteReader {
    private let data: Data
    private let endIndex: Data.Index
    private var offset: Data.Index

    init(data: Data) {
        self.data = data
        self.offset = data.startIndex
        self.endIndex = data.endIndex
    }

    private init(data: Data, offset: Data.Index, endIndex: Data.Index) {
        self.data = data
        self.offset = offset
        self.endIndex = endIndex
    }

    var isAtEnd: Bool {
        offset >= endIndex
    }

    mutating func readByte() -> UInt8? {
        guard offset < endIndex else { return nil }
        defer { offset += 1 }
        return data[offset]
    }

    mutating func readUInt16() -> UInt16? {
        guard let first = readByte(), let second = readByte() else { return nil }
        return (UInt16(first) << 8) | UInt16(second)
    }

    mutating func readUInt32() -> UInt32? {
        guard let first = readByte(), let second = readByte(),
              let third = readByte(), let fourth = readByte() else { return nil }
        return (UInt32(first) << 24) | (UInt32(second) << 16) | (UInt32(third) << 8) | UInt32(fourth)
    }

    mutating func readASCII(count: Int) -> String? {
        guard let data = readData(count: count) else { return nil }
        return String(data: data, encoding: .ascii)
    }

    mutating func readData(count: Int) -> Data? {
        guard count >= 0, let target = data.index(offset, offsetBy: count, limitedBy: endIndex) else { return nil }
        let slice = data[offset..<target]
        offset = target
        return Data(slice)
    }

    mutating func readChildReader(count: Int) -> MIDIByteReader? {
        guard count >= 0, let target = data.index(offset, offsetBy: count, limitedBy: endIndex) else { return nil }
        let child = MIDIByteReader(data: data, offset: offset, endIndex: target)
        offset = target
        return child
    }

    mutating func skip(_ count: Int) -> Bool {
        guard count >= 0, let target = data.index(offset, offsetBy: count, limitedBy: endIndex) else { return false }
        offset = target
        return true
    }

    mutating func readVariableLengthQuantity() -> Int? {
        var value = 0
        for _ in 0..<4 {
            guard let byte = readByte() else { return nil }
            value = (value << 7) | Int(byte & 0x7F)
            if byte & 0x80 == 0 {
                return value
            }
        }
        return nil
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
