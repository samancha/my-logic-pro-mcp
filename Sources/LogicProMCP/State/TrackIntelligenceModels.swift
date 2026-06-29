import Foundation

/// Production-facing track context with explicit confidence and source labels.
struct TrackIntelligenceSnapshot: Codable, Sendable {
    let id: String
    let createdAt: Date
    let project: TrackIntelligenceProject
    let track: TrackIntelligenceTrack
    let selectedTrack: TrackIntelligenceTrack?
    let instrument: TrackIntelligenceInstrument
    let progression: TrackIntelligenceProgression?
    let processing: TrackIntelligenceProcessing
    let symbolicEvidence: TrackIntelligenceSymbolicEvidence
    let analysisReadiness: TrackIntelligenceReadiness
    let transportGuard: TransportGuardSnapshot
    let notes: String?
    let sidecarPath: String?
    let persistenceStatus: String

    private enum CodingKeys: String, CodingKey {
        case id
        case createdAt = "created_at"
        case project
        case track
        case selectedTrack = "selected_track"
        case instrument
        case progression
        case processing
        case symbolicEvidence = "symbolic_evidence"
        case analysisReadiness = "analysis_readiness"
        case transportGuard = "transport_guard"
        case notes
        case sidecarPath = "sidecar_path"
        case persistenceStatus = "persistence_status"
    }
}

struct TrackIntelligenceProject: Codable, Sendable {
    let name: String
    let path: String
}

struct TrackIntelligenceTrack: Codable, Sendable {
    let index: Int
    let name: String
    let selected: Bool
    let type: String
}

struct TrackIntelligenceInstrument: Codable, Sendable {
    let name: String
    let source: String
    let confidence: String
}

struct TrackIntelligenceProgression: Codable, Sendable {
    let label: String
    let bars: String
    let chords: [String]
    let keyHint: String
    let source: String
    let confidence: String

    private enum CodingKeys: String, CodingKey {
        case label
        case bars
        case chords
        case keyHint = "key_hint"
        case source
        case confidence
    }
}

struct TrackIntelligenceProcessing: Codable, Sendable {
    let midiFX: String
    let audioFX: String
    let scripter: String

    private enum CodingKeys: String, CodingKey {
        case midiFX = "midi_fx"
        case audioFX = "audio_fx"
        case scripter
    }
}

struct TrackIntelligenceSymbolicEvidence: Codable, Sendable {
    let status: String
    let source: String
}

struct TrackIntelligenceReadiness: Codable, Sendable {
    let status: String
    let reason: String
    let nextAction: String

    private enum CodingKeys: String, CodingKey {
        case status
        case reason
        case nextAction = "next_action"
    }
}

struct TrackIntelligenceInput: Sendable {
    var requestedIndex: Int
    var chords: [String] = []
    var bars: String?
    var progressionLabel: String?
    var keyHint: String?
    var instrumentHint: String?
    var notes: String?
    var noteSource: String = "agent_provided"
    var symbolicEvidenceSource: String?
    var sidecarPath: String?
}

enum TrackIntelligenceBuilder {
    static func snapshot(input: TrackIntelligenceInput, cache: StateCache) async throws -> TrackIntelligenceSnapshot {
        guard input.requestedIndex > 0 else {
            throw TrackIntelligenceError.missingTrack(index: input.requestedIndex)
        }
        let cacheIndex = input.requestedIndex - 1
        let cachedTrack = await cache.getTrack(at: cacheIndex)
        let requestedTrack = cachedTrack ?? TrackState(
            id: cacheIndex,
            name: "unknown",
            type: .unknown,
            isSelected: false
        )

        let project = await cache.getProject()
        let selectedTrack = await cache.getSelectedTrack()
        let transport = await cache.getTransport()
        let cacheSnapshot = await cache.snapshot()
        let guardSnapshot = TransportGuardSnapshot(transport: transport, cache: cacheSnapshot)

        let symbolicEvidenceSource = trimmedOrNil(input.symbolicEvidenceSource)
        let hasSymbolicEvidence = symbolicEvidenceSource != nil
        let readiness = readiness(
            hasSymbolicEvidence: hasSymbolicEvidence,
            guardSnapshot: guardSnapshot,
            hasTrackContext: cachedTrack != nil
        )

        let sidecarPath = trimmedOrNil(input.sidecarPath)

        return TrackIntelligenceSnapshot(
            id: makeID(project: project, track: requestedTrack),
            createdAt: Date(),
            project: TrackIntelligenceProject(
                name: unknownIfBlank(project.name),
                path: unknownIfBlank(project.filePath)
            ),
            track: makeTrack(requestedTrack, selectedTrack: selectedTrack),
            selectedTrack: selectedTrack.map { makeTrack($0, selectedTrack: selectedTrack) },
            instrument: makeInstrument(input: input),
            progression: makeProgression(input: input),
            processing: makeProcessing(),
            symbolicEvidence: TrackIntelligenceSymbolicEvidence(
                status: hasSymbolicEvidence ? "provided" : "missing",
                source: symbolicEvidenceSource ?? "none"
            ),
            analysisReadiness: readiness,
            transportGuard: guardSnapshot,
            notes: trimmedOrNil(input.notes),
            sidecarPath: sidecarPath,
            persistenceStatus: sidecarPath == nil ? "not_requested" : "pending"
        )
    }

    static func withPersistenceStatus(
        _ snapshot: TrackIntelligenceSnapshot,
        status: String
    ) -> TrackIntelligenceSnapshot {
        TrackIntelligenceSnapshot(
            id: snapshot.id,
            createdAt: snapshot.createdAt,
            project: snapshot.project,
            track: snapshot.track,
            selectedTrack: snapshot.selectedTrack,
            instrument: snapshot.instrument,
            progression: snapshot.progression,
            processing: snapshot.processing,
            symbolicEvidence: snapshot.symbolicEvidence,
            analysisReadiness: snapshot.analysisReadiness,
            transportGuard: snapshot.transportGuard,
            notes: snapshot.notes,
            sidecarPath: snapshot.sidecarPath,
            persistenceStatus: status
        )
    }

    private static func makeTrack(_ track: TrackState, selectedTrack: TrackState?) -> TrackIntelligenceTrack {
        TrackIntelligenceTrack(
            index: track.id + 1,
            name: unknownIfBlank(track.name),
            selected: selectedTrack?.id == track.id || track.isSelected,
            type: track.type.rawValue
        )
    }

    private static func makeInstrument(input: TrackIntelligenceInput) -> TrackIntelligenceInstrument {
        if let hint = trimmedOrNil(input.instrumentHint) {
            return TrackIntelligenceInstrument(name: hint, source: input.noteSource, confidence: input.noteSource)
        }
        return TrackIntelligenceInstrument(name: "unknown", source: "logic_ax", confidence: "unknown")
    }

    private static func makeProgression(input: TrackIntelligenceInput) -> TrackIntelligenceProgression? {
        let chords = input.chords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !chords.isEmpty else { return nil }
        return TrackIntelligenceProgression(
            label: trimmedOrNil(input.progressionLabel) ?? "Main loop",
            bars: trimmedOrNil(input.bars) ?? "unknown",
            chords: chords,
            keyHint: trimmedOrNil(input.keyHint) ?? "unknown",
            source: input.noteSource,
            confidence: input.noteSource
        )
    }

    private static func makeProcessing() -> TrackIntelligenceProcessing {
        TrackIntelligenceProcessing(
            midiFX: "unknown",
            audioFX: "unknown",
            scripter: "unknown"
        )
    }

    private static func readiness(
        hasSymbolicEvidence: Bool,
        guardSnapshot: TransportGuardSnapshot,
        hasTrackContext: Bool
    ) -> TrackIntelligenceReadiness {
        if !hasTrackContext {
            return TrackIntelligenceReadiness(
                status: "blocked",
                reason: "Logic track cache is unavailable",
                nextAction: "Grant Accessibility/Automation to the configured LogicProMCP binary, then refresh Logic state before live analysis"
            )
        }

        if guardSnapshot.shouldStopTransport {
            return TrackIntelligenceReadiness(
                status: "blocked",
                reason: "Transport guard is unsafe: \(guardSnapshot.reason)",
                nextAction: "Stop transport and refresh Logic state before analysis"
            )
        }

        if hasSymbolicEvidence {
            return TrackIntelligenceReadiness(
                status: "ready",
                reason: "Symbolic evidence was provided; downstream theory analysis can run",
                nextAction: "Send symbolic evidence to music21-mcp-server for key/chord validation"
            )
        }

        return TrackIntelligenceReadiness(
            status: "blocked",
            reason: "No symbolic MIDI/MusicXML/ABC evidence captured yet",
            nextAction: "Export or provide symbolic evidence before music21 analysis"
        )
    }

    private static func makeID(project: ProjectInfo, track: TrackState) -> String {
        let projectName = unknownIfBlank(project.name)
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
        let trackName = unknownIfBlank(track.name)
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
        return "\(projectName)-track-\(track.id + 1)-\(trackName)"
    }

    private static func unknownIfBlank(_ value: String?) -> String {
        guard let value = trimmedOrNil(value) else { return "unknown" }
        return value
    }

    private static func trimmedOrNil(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum TrackIntelligenceError: Error, LocalizedError {
    case missingTrack(index: Int)

    var errorDescription: String? {
        switch self {
        case .missingTrack(let index):
            return "No track at index \(index)"
        }
    }
}
