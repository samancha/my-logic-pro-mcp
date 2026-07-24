import Foundation

enum MIDIFixtureBuilder {
    static func midiFile(format: UInt16, tracks: [[UInt8]], ticksPerQuarterNote: UInt16 = 480) -> Data {
        var data = Data()
        data.append(contentsOf: Array("MThd".utf8))
        data.append(contentsOf: uint32(6))
        data.append(contentsOf: uint16(format))
        data.append(contentsOf: uint16(UInt16(tracks.count)))
        data.append(contentsOf: uint16(ticksPerQuarterNote))

        for track in tracks {
            data.append(contentsOf: Array("MTrk".utf8))
            data.append(contentsOf: uint32(UInt32(track.count)))
            data.append(contentsOf: track)
        }
        return data
    }

    static func writeTempMIDI(format: UInt16? = nil, tracks: [[UInt8]]) throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("fixture.mid")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let resolvedFormat = format ?? (tracks.count > 1 ? 1 : 0)
        try midiFile(format: UInt16(resolvedFormat), tracks: tracks).write(to: url)
        return url.path
    }

    static func namedTrack(
        _ name: String,
        note: UInt8,
        channelStatus: UInt8,
        noteOffStatus: UInt8,
        lengthDelta: [UInt8] = [0x87, 0x40]
    ) -> [UInt8] {
        var bytes: [UInt8] = [
            0x00, 0xFF, 0x03, UInt8(name.utf8.count),
        ]
        bytes.append(contentsOf: name.utf8)
        bytes.append(contentsOf: [
            0x00, channelStatus, note, 0x64,
        ])
        bytes.append(contentsOf: lengthDelta)
        bytes.append(contentsOf: [
            noteOffStatus, note, 0x00,
            0x00, 0xFF, 0x2F, 0x00,
        ])
        return bytes
    }

    static func uint16(_ value: UInt16) -> [UInt8] {
        [
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF),
        ]
    }

    static func uint32(_ value: UInt32) -> [UInt8] {
        [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF),
        ]
    }
}
