import Foundation
import XCTest

@testable import LogicProMCP

final class MIDINoteLedgerParserTests: XCTestCase {
    func testParsesTypeZeroPPQNotesWithLogicC1Convention() throws {
        let data = MIDIFixtureBuilder.midiFile(format: 0, tracks: [
            [
                0x00, 0xFF, 0x03, 0x04, 0x38, 0x30, 0x38, 0x73,
                0x00, 0x90, 0x24, 0x64,
                0x87, 0x40, 0x80, 0x24, 0x00,
                0x00, 0x90, 0x29, 0x50,
                0x83, 0x60, 0x90, 0x29, 0x00,
                0x00, 0xFF, 0x2F, 0x00,
            ],
        ])

        let result = MIDINoteLedgerParser.parse(data: data, sourceLabel: "unit-fixture.mid")

        XCTAssertEqual(result.status, .parsed)
        XCTAssertEqual(result.format, 0)
        XCTAssertEqual(result.ticksPerQuarterNote, 480)
        XCTAssertEqual(result.tracks.count, 1)
        XCTAssertEqual(result.tracks[0].name, "808s")
        XCTAssertEqual(result.tracks[0].notes.count, 2)
        XCTAssertEqual(result.tracks[0].notes[0].note, "C1")
        XCTAssertEqual(result.tracks[0].notes[0].midiNote, 36)
        XCTAssertEqual(result.tracks[0].notes[0].channel, 1)
        XCTAssertEqual(result.tracks[0].notes[0].startBeat, 0)
        XCTAssertEqual(result.tracks[0].notes[0].lengthBeats, 2)
        XCTAssertEqual(result.tracks[0].notes[0].velocity, 100)
        XCTAssertEqual(result.tracks[0].notes[1].note, "F1")
        XCTAssertEqual(result.tracks[0].notes[1].startBeat, 2)
        XCTAssertEqual(result.tracks[0].notes[1].lengthBeats, 1)
    }

    func testParsesTypeOneTracksIndependently() throws {
        let data = MIDIFixtureBuilder.midiFile(format: 1, tracks: [
            [
                0x00, 0xFF, 0x03, 0x06, 0x43, 0x68, 0x6F, 0x72, 0x64, 0x73,
                0x00, 0x90, 0x30, 0x5A,
                0x83, 0x60, 0x80, 0x30, 0x00,
                0x00, 0xFF, 0x2F, 0x00,
            ],
            [
                0x00, 0xFF, 0x03, 0x04, 0x42, 0x61, 0x73, 0x73,
                0x00, 0x91, 0x24, 0x64,
                0x83, 0x60, 0x81, 0x24, 0x00,
                0x00, 0xFF, 0x2F, 0x00,
            ],
        ])

        let result = MIDINoteLedgerParser.parse(data: data, sourceLabel: "split.mid")

        XCTAssertEqual(result.status, .parsed)
        XCTAssertEqual(result.tracks.map(\.name), ["Chords", "Bass"])
        XCTAssertEqual(result.tracks[0].notes[0].note, "C2")
        XCTAssertEqual(result.tracks[1].notes[0].note, "C1")
        XCTAssertEqual(result.tracks[1].notes[0].channel, 2)
    }

    func testMarksUnpairedEventsPartial() throws {
        let data = MIDIFixtureBuilder.midiFile(format: 0, tracks: [
            [
                0x00, 0x90, 0x24, 0x64,
                0x00, 0x90, 0x24, 0x50,
                0x83, 0x60, 0x80, 0x24, 0x00,
                0x00, 0xFF, 0x2F, 0x00,
            ],
        ])

        let result = MIDINoteLedgerParser.parse(data: data)

        XCTAssertEqual(result.status, .partial)
        XCTAssertEqual(result.tracks[0].notes.count, 1)
        XCTAssertTrue(result.warnings.contains { $0.contains("overlapping C1") })
        XCTAssertTrue(result.warnings.contains { $0.contains("unterminated C1") })
    }

    func testParsesRunningStatusNoteEvents() throws {
        let data = MIDIFixtureBuilder.midiFile(format: 0, tracks: [
            [
                0x00, 0x90, 0x24, 0x64,
                0x87, 0x40, 0x24, 0x00,
                0x00, 0x29, 0x50,
                0x83, 0x60, 0x29, 0x00,
                0x00, 0xFF, 0x2F, 0x00,
            ],
        ])

        let result = MIDINoteLedgerParser.parse(data: data)

        XCTAssertEqual(result.status, .parsed)
        XCTAssertEqual(result.tracks[0].notes.map(\.note), ["C1", "F1"])
        XCTAssertEqual(result.tracks[0].notes[0].lengthBeats, 2)
        XCTAssertEqual(result.tracks[0].notes[1].startBeat, 2)
        XCTAssertEqual(result.tracks[0].notes[1].lengthBeats, 1)
    }

    func testRejectsSMPTETimeDivision() throws {
        var data = Data()
        data.append(contentsOf: ascii("MThd"))
        data.append(contentsOf: MIDIFixtureBuilder.uint32(6))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(0))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(1))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(0xE728))

        let result = MIDINoteLedgerParser.parse(data: data)

        XCTAssertEqual(result.status, .unsupported)
        XCTAssertTrue(result.warnings.first?.contains("SMPTE") == true)
    }

    func testRejectsZeroTrackCount() throws {
        var data = Data()
        data.append(contentsOf: ascii("MThd"))
        data.append(contentsOf: MIDIFixtureBuilder.uint32(6))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(0))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(0))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(480))

        let result = MIDINoteLedgerParser.parse(data: data)

        XCTAssertEqual(result.status, .unsupported)
        XCTAssertTrue(result.warnings.first?.contains("no track chunks") == true)
    }

    func testRejectsZeroPPQDivision() throws {
        var data = Data()
        data.append(contentsOf: ascii("MThd"))
        data.append(contentsOf: MIDIFixtureBuilder.uint32(6))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(0))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(1))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(0))

        let result = MIDINoteLedgerParser.parse(data: data)

        XCTAssertEqual(result.status, .unsupported)
        XCTAssertTrue(result.warnings.first?.contains("PPQ division") == true)
    }

    private func ascii(_ value: String) -> [UInt8] {
        Array(value.utf8)
    }
}
