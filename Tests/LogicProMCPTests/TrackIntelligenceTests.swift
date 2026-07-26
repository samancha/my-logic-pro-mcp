import Foundation
import MCP
import XCTest

@testable import LogicProMCP

final class TrackIntelligenceTests: XCTestCase {
    func testResourceProviderIncludesTrackIntelligenceResources() {
        let resource = ResourceProvider.resources.first { $0.uri == "logic://track-intelligence" }
        let template = ResourceProvider.templates.first { $0.uriTemplate == "logic://track-intelligence/{index}" }

        XCTAssertNotNil(resource)
        XCTAssertEqual(resource?.name, "Track Intelligence")
        XCTAssertEqual(resource?.mimeType, "application/json")
        XCTAssertNotNil(template)
        XCTAssertEqual(template?.name, "Track Intelligence Detail")
    }

    func testTrackIntelligenceResourceSerializesUnknownFields() async throws {
        let cache = await seededCache()

        let result = try await ResourceHandlers.read(
            uri: "logic://track-intelligence/1",
            cache: cache,
            router: ChannelRouter()
        )

        let decoded = try decodeSnapshot(result)
        XCTAssertEqual(decoded.project.name, "logic-test-template")
        XCTAssertEqual(decoded.project.path, "/Users/Steve/Music/Logic/logic-test-template.logicx")
        XCTAssertEqual(decoded.track.index, 1)
        XCTAssertEqual(decoded.track.name, "Template Track A")
        XCTAssertEqual(decoded.instrument.name, "unknown")
        XCTAssertEqual(decoded.instrument.source, "logic_ax")
        XCTAssertEqual(decoded.instrument.confidence, "unknown")
        XCTAssertEqual(decoded.processing.midiFX, "unknown")
        XCTAssertEqual(decoded.processing.audioFX, "unknown")
        XCTAssertEqual(decoded.processing.scripter, "unknown")
        XCTAssertEqual(decoded.analysisReadiness.status, "blocked")
        XCTAssertEqual(decoded.symbolicEvidence.status, "missing")
    }

    func testRequestedAndSelectedTracksDifferCleanly() async throws {
        let cache = await seededCache()

        let result = try await ResourceHandlers.read(
            uri: "logic://track-intelligence/2",
            cache: cache,
            router: ChannelRouter()
        )

        let decoded = try decodeSnapshot(result)
        XCTAssertFalse(decoded.track.selected)
        XCTAssertEqual(decoded.track.index, 2)
        XCTAssertEqual(decoded.track.name, "Template Track B")
        XCTAssertEqual(decoded.selectedTrack?.index, 1)
        XCTAssertEqual(decoded.selectedTrack?.name, "Template Track A")
        XCTAssertEqual(decoded.selectedTrack?.selected, true)
    }

    func testUnsafeTransportBlocksAnalysis() async throws {
        let cache = await seededCache(playing: true)

        let result = await AnalysisDispatcher.handle(
            command: "analyze_track_context",
            params: [
                "index": .int(1),
                "symbolic_evidence_source": .string("/tmp/template.mid"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeSnapshot(result)
        XCTAssertEqual(decoded.analysisReadiness.status, "blocked")
        XCTAssertTrue(decoded.analysisReadiness.reason.contains("Transport guard is unsafe"))
        XCTAssertTrue(decoded.transportGuard.shouldStopTransport)
    }

    func testMissingSymbolicEvidenceReturnsBlocked() async throws {
        let cache = await seededCache()

        let result = await AnalysisDispatcher.handle(
            command: "analyze_track_context",
            params: ["index": .int(1)],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeSnapshot(result)
        XCTAssertEqual(decoded.analysisReadiness.status, "blocked")
        XCTAssertEqual(decoded.analysisReadiness.reason, "No symbolic MIDI/MusicXML/ABC evidence captured yet")
        XCTAssertEqual(decoded.analysisReadiness.nextAction, "Export or provide symbolic evidence before music21 analysis")
    }

    func testUnavailableTrackCacheReturnsBlockedSidecarShape() async throws {
        let cache = StateCache()

        let result = await AnalysisDispatcher.handle(
            command: "analyze_track_context",
            params: [
                "index": .int(1),
                "bars": .string("1-4"),
                "chords": .string("Cm7 -> Fm7 -> Bb7 -> Gm7"),
                "progression_label": .string("Main loop"),
                "key_hint": .string("C minor"),
                "note_source": .string("user_provided"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeSnapshot(result)
        XCTAssertEqual(decoded.track.index, 1)
        XCTAssertEqual(decoded.track.name, "unknown")
        XCTAssertEqual(decoded.track.type, "unknown")
        XCTAssertEqual(decoded.progression?.chords, ["Cm7", "Fm7", "Bb7", "Gm7"])
        XCTAssertEqual(decoded.analysisReadiness.status, "blocked")
        XCTAssertEqual(decoded.analysisReadiness.reason, "Logic track cache is unavailable")
        XCTAssertTrue(decoded.analysisReadiness.nextAction.contains("Grant Accessibility/Automation"))
    }

    func testProductionNoteJSONPreservesProgressionFields() async throws {
        let cache = await seededCache()

        let result = await AnalysisDispatcher.handle(
            command: "analyze_track_context",
            params: [
                "index": .int(1),
                "bars": .string("1-4"),
                "chords": .array([.string("Cm7"), .string("Fm7"), .string("Bb7"), .string("Gm7")]),
                "progression_label": .string("Main loop"),
                "key_hint": .string("C minor"),
                "instrument_hint": .string("Vintage Electric Piano"),
                "note_source": .string("user_provided"),
                "notes": .string("Starter progression for the recovery fixture."),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeSnapshot(result)
        XCTAssertEqual(decoded.instrument.name, "Vintage Electric Piano")
        XCTAssertEqual(decoded.instrument.source, "user_provided")
        XCTAssertEqual(decoded.progression?.label, "Main loop")
        XCTAssertEqual(decoded.progression?.bars, "1-4")
        XCTAssertEqual(decoded.progression?.chords, ["Cm7", "Fm7", "Bb7", "Gm7"])
        XCTAssertEqual(decoded.progression?.keyHint, "C minor")
        XCTAssertEqual(decoded.progression?.source, "user_provided")
        XCTAssertEqual(decoded.notes, "Starter progression for the recovery fixture.")
    }

    func testSymbolicEvidenceMarksReadinessReady() async throws {
        let cache = await seededCache()

        let result = await AnalysisDispatcher.handle(
            command: "analyze_track_context",
            params: [
                "index": .int(1),
                "symbolic_evidence_source": .string("/tmp/template-track-a.mid"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeSnapshot(result)
        XCTAssertEqual(decoded.symbolicEvidence.status, "provided")
        XCTAssertEqual(decoded.analysisReadiness.status, "ready")
        XCTAssertTrue(decoded.analysisReadiness.nextAction.contains("music21-mcp-server"))
    }

    func testAnalysisDispatcherWritesSidecarWhenRequested() async throws {
        let cache = await seededCache()
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("track-intelligence.json")
            .path

        let result = await AnalysisDispatcher.handle(
            command: "analyze_track_context",
            params: [
                "index": .int(1),
                "chords": .string("Cm7 -> Fm7 -> Bb7 -> Gm7"),
                "sidecar_path": .string(path),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
        let returned = try decodeSnapshot(result)
        XCTAssertEqual(returned.persistenceStatus, "written")
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let written = try decoder.decode(TrackIntelligenceSnapshot.self, from: data)
        XCTAssertEqual(written.progression?.chords, ["Cm7", "Fm7", "Bb7", "Gm7"])
    }

    func testAnalysisDispatcherReturnsSnapshotWhenSidecarWriteFails() async throws {
        let cache = await seededCache()
        let path = "/dev/null/track-intelligence.json"

        let result = await AnalysisDispatcher.handle(
            command: "analyze_track_context",
            params: [
                "index": .int(1),
                "chords": .string("Cm7 -> Fm7 -> Bb7 -> Gm7"),
                "sidecar_path": .string(path),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let returned = try decodeSnapshot(result)
        XCTAssertEqual(returned.sidecarPath, path)
        XCTAssertTrue(returned.persistenceStatus.hasPrefix("write_failed:"))
        XCTAssertEqual(returned.progression?.chords, ["Cm7", "Fm7", "Bb7", "Gm7"])
    }

    func testCaptureMIDINoteLedgerUsesOneBasedTrackNumber() async throws {
        let cache = await seededCache()
        let path = try MIDIFixtureBuilder.writeTempMIDI(tracks: [
            MIDIFixtureBuilder.namedTrack("808s", note: 36, channelStatus: 0x90, noteOffStatus: 0x80),
        ])

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string(path),
                "source_label": .string("bass-export.mid"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeLedger(result)
        XCTAssertEqual(decoded.requestedTrack.index, 2)
        XCTAssertEqual(decoded.requestedTrack.name, "Template Track B")
        XCTAssertEqual(decoded.evidence.sourceLabel, "bass-export.mid")
        XCTAssertEqual(decoded.evidence.evidenceTrackName, "808s")
        XCTAssertEqual(decoded.ledger.noteCount, 1)
        XCTAssertEqual(decoded.ledger.notes[0].note, "C1")
        XCTAssertEqual(decoded.ledger.notes[0].lengthBeats, 2)
        XCTAssertEqual(decoded.cache.freshness, "fresh")
    }

    func testCaptureMIDINoteLedgerRejectsConflictingLegacyIndex() async throws {
        let cache = await seededCache()

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "index": .int(0),
                "evidence_path": .string("/tmp/fake.mid"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, true)
        XCTAssertTrue(toolText(result).contains("conflicting identifiers"))
    }

    func testCaptureMIDINoteLedgerRequiresSelectorForMultipleEvidenceTracks() async throws {
        let cache = await seededCache()
        let path = try MIDIFixtureBuilder.writeTempMIDI(tracks: [
            MIDIFixtureBuilder.namedTrack("Chords", note: 48, channelStatus: 0x90, noteOffStatus: 0x80),
            MIDIFixtureBuilder.namedTrack("Bass", note: 36, channelStatus: 0x91, noteOffStatus: 0x81),
        ])

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string(path),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, true)
        XCTAssertTrue(toolText(result).contains("multiple note-bearing tracks"))

        let selected = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string(path),
                "evidence_track_name": .string("Bass"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(selected.isError, false)
        let decoded = try decodeLedger(selected)
        XCTAssertEqual(decoded.evidence.evidenceTrackName, "Bass")
        XCTAssertEqual(decoded.ledger.notes[0].note, "C1")

        let byIndex = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string(path),
                "evidence_track_index": .int(1),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(byIndex.isError, false)
        let decodedByIndex = try decodeLedger(byIndex)
        XCTAssertEqual(decodedByIndex.evidence.evidenceTrackIndex, 1)
        XCTAssertEqual(decodedByIndex.ledger.notes[0].note, "C1")
    }

    func testCaptureMIDINoteLedgerRejectsConflictingEvidenceSelectors() async throws {
        let cache = await seededCache()
        let path = try MIDIFixtureBuilder.writeTempMIDI(tracks: [
            MIDIFixtureBuilder.namedTrack("Chords", note: 48, channelStatus: 0x90, noteOffStatus: 0x80),
            MIDIFixtureBuilder.namedTrack("Bass", note: 36, channelStatus: 0x91, noteOffStatus: 0x81),
        ])

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string(path),
                "evidence_track_index": .int(0),
                "evidence_track_name": .string("Bass"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, true)
        XCTAssertTrue(toolText(result).contains("conflicting evidence selectors"))
    }

    func testCaptureMIDINoteLedgerRejectsDuplicateEvidenceTrackNames() async throws {
        let cache = await seededCache()
        let path = try MIDIFixtureBuilder.writeTempMIDI(tracks: [
            MIDIFixtureBuilder.namedTrack("Bass", note: 36, channelStatus: 0x90, noteOffStatus: 0x80),
            MIDIFixtureBuilder.namedTrack("Bass", note: 43, channelStatus: 0x91, noteOffStatus: 0x81),
        ])

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string(path),
                "evidence_track_name": .string("Bass"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, true)
        XCTAssertTrue(toolText(result).contains("multiple note-bearing tracks"))
        XCTAssertTrue(toolText(result).contains("index=0"))
        XCTAssertTrue(toolText(result).contains("index=1"))
    }

    func testCaptureMIDINoteLedgerRejectsNegativeEvidenceIndex() async throws {
        let cache = await seededCache()

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string("/tmp/fake.mid"),
                "evidence_track_index": .int(-1),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, true)
        XCTAssertTrue(toolText(result).contains("evidence_track_index >= 0"))
    }

    func testCaptureMIDINoteLedgerReturnsStructuredUnreadableSnapshot() async throws {
        let cache = await seededCache()

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string("/tmp/no-such-midi-file.mid"),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeLedger(result)
        XCTAssertEqual(decoded.parseStatus, "unreadable")
        XCTAssertEqual(decoded.ledger.noteCount, 0)
        XCTAssertNil(decoded.evidence.evidenceTrackIndex)
        XCTAssertTrue(decoded.warnings.contains { $0.contains("Unable to read MIDI evidence") })
    }

    func testCaptureMIDINoteLedgerReturnsStructuredUnsupportedSnapshot() async throws {
        let cache = await seededCache()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("smpte.mid")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data()
        data.append(contentsOf: Array("MThd".utf8))
        data.append(contentsOf: MIDIFixtureBuilder.uint32(6))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(0))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(1))
        data.append(contentsOf: MIDIFixtureBuilder.uint16(0xE728))
        try data.write(to: url)

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(2),
                "evidence_path": .string(url.path),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeLedger(result)
        XCTAssertEqual(decoded.parseStatus, "unsupported")
        XCTAssertEqual(decoded.ledger.noteCount, 0)
        XCTAssertTrue(decoded.warnings.contains { $0.contains("SMPTE") })
    }

    func testCaptureMIDINoteLedgerExposesStaleTrackCache() async throws {
        let cache = await seededCache(tracksRefreshedAt: Date(timeIntervalSinceNow: -120))
        let path = try MIDIFixtureBuilder.writeTempMIDI(tracks: [
            MIDIFixtureBuilder.namedTrack("808s", note: 36, channelStatus: 0x90, noteOffStatus: 0x80),
        ])

        let result = await AnalysisDispatcher.handle(
            command: "capture_midi_note_ledger",
            params: [
                "track_number": .int(1),
                "evidence_path": .string(path),
            ],
            router: ChannelRouter(),
            cache: cache
        )

        XCTAssertEqual(result.isError, false)
        let decoded = try decodeLedger(result)
        XCTAssertEqual(decoded.cache.freshness, "stale")
        XCTAssertTrue(decoded.warnings.contains { $0.contains("Cached Logic tracks are stale") })
    }

    func testSystemHelpListsLogicAnalysis() {
        let help = SystemDispatcher.helpText(for: "all")

        XCTAssertTrue(help.contains("logic_analysis"))
        XCTAssertTrue(help.contains("logic://track-intelligence/{index}"))
        XCTAssertTrue(help.contains("9 dispatcher tools + 10 resources"))
    }

    private func seededCache(
        playing: Bool = false,
        tracksRefreshedAt: Date = Date()
    ) async -> StateCache {
        let cache = StateCache()
        var transport = TransportState()
        transport.isPlaying = playing
        transport.lastUpdated = Date()
        await cache.updateTransport(transport)
        await cache.updateProject(ProjectInfo(
            name: "logic-test-template",
            sampleRate: 44100,
            bitDepth: 24,
            tempo: 120,
            timeSignature: "4/4",
            trackCount: 2,
            filePath: "/Users/Steve/Music/Logic/logic-test-template.logicx",
            lastUpdated: Date()
        ))
        await cache.updateTracks([
            TrackState(id: 0, name: "Template Track A", type: .softwareInstrument, isSelected: true),
            TrackState(id: 1, name: "Template Track B", type: .softwareInstrument, isSelected: false),
        ], refreshedAt: tracksRefreshedAt)
        return cache
    }

    private func decodeSnapshot(_ result: ReadResource.Result) throws -> TrackIntelligenceSnapshot {
        guard let content = result.contents.first, let text = content.text, let data = text.data(using: .utf8) else {
            XCTFail("Expected UTF-8 text resource content")
            throw NSError(domain: "TrackIntelligenceTests", code: 1)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TrackIntelligenceSnapshot.self, from: data)
    }

    private func decodeSnapshot(_ result: CallTool.Result) throws -> TrackIntelligenceSnapshot {
        let text = toolText(result)
        guard let data = text.data(using: .utf8) else {
            XCTFail("Expected UTF-8 text tool content")
            throw NSError(domain: "TrackIntelligenceTests", code: 4)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TrackIntelligenceSnapshot.self, from: data)
    }

    private func decodeLedger(_ result: CallTool.Result) throws -> MIDINoteLedgerSnapshot {
        let text = toolText(result)
        guard let data = text.data(using: .utf8) else {
            XCTFail("Expected UTF-8 text tool content")
            throw NSError(domain: "TrackIntelligenceTests", code: 5)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MIDINoteLedgerSnapshot.self, from: data)
    }

    private func toolText(_ result: CallTool.Result) -> String {
        guard let content = result.content.first else {
            XCTFail("Expected tool content")
            return ""
        }
        switch content {
        case .text(let value, _, _):
            return value
        default:
            XCTFail("Expected text tool content")
            return ""
        }
    }

}
