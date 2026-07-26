import Foundation
import MCP

struct MIDINoteLedgerSnapshot: Codable, Sendable {
    let id: String
    let createdAt: Date
    let project: TrackIntelligenceProject
    let requestedTrack: TrackIntelligenceTrack
    let selectedTrack: TrackIntelligenceTrack?
    let evidence: MIDINoteLedgerEvidence
    let ledger: MIDINoteLedgerSelection
    let parseStatus: String
    let cache: MIDINoteLedgerCacheContext
    let warnings: [String]
    let nextAction: String

    private enum CodingKeys: String, CodingKey {
        case id
        case createdAt = "created_at"
        case project
        case requestedTrack = "requested_track"
        case selectedTrack = "selected_track"
        case evidence
        case ledger
        case parseStatus = "parse_status"
        case cache
        case warnings
        case nextAction = "next_action"
    }
}

struct MIDINoteLedgerEvidence: Codable, Sendable {
    let source: String
    let sourceLabel: String
    let attribution: String
    let midiFormat: Int?
    let ticksPerQuarterNote: Int?
    let evidenceTrackIndex: Int?
    let evidenceTrackName: String?

    private enum CodingKeys: String, CodingKey {
        case source
        case sourceLabel = "source_label"
        case attribution
        case midiFormat = "midi_format"
        case ticksPerQuarterNote = "ticks_per_quarter_note"
        case evidenceTrackIndex = "evidence_track_index"
        case evidenceTrackName = "evidence_track_name"
    }
}

struct MIDINoteLedgerSelection: Codable, Sendable {
    let notes: [MIDINoteLedgerNote]
    let noteCount: Int

    private enum CodingKeys: String, CodingKey {
        case notes
        case noteCount = "note_count"
    }
}

struct MIDINoteLedgerCacheContext: Codable, Sendable {
    let pollMode: String
    let trackCount: Int
    let tracksAgeSec: Double
    let freshness: String

    private enum CodingKeys: String, CodingKey {
        case pollMode = "poll_mode"
        case trackCount = "track_count"
        case tracksAgeSec = "tracks_age_sec"
        case freshness
    }
}

struct MIDINoteLedgerCommandInput: Sendable {
    let trackNumber: Int
    let evidencePath: String
    let sourceLabel: String?
    let evidenceTrackSelector: EvidenceTrackSelector?
    let evidenceAttribution: String
}

enum EvidenceTrackSelector: Sendable, Equatable {
    case index(Int)
    case name(String)
    case indexAndName(Int, String)
}

enum MIDINoteLedgerParam {
    static let trackNumber = "track_number"
    static let index = "index"
    static let evidencePath = "evidence_path"
    static let path = "path"
    static let sourceLabel = "source_label"
    static let evidenceTrackIndex = "evidence_track_index"
    static let evidenceTrackName = "evidence_track_name"
    static let evidenceAttribution = "evidence_attribution"
}

enum MIDINoteLedgerCommandError: Error, LocalizedError {
    case conflictingTrackIdentifiers(trackNumber: Int, index: Int)
    case missingTrackIdentifier
    case invalidTrackNumber(Int)
    case invalidEvidenceTrackIndex(Int)
    case conflictingEvidenceTrackSelectors(index: Int, name: String)
    case missingEvidencePath
    case requestedTrackMissing(trackNumber: Int)
    case ambiguousEvidenceTrack(candidates: [String])
    case selectedEvidenceTrackMissing(String)
    case parserStatus(MIDINoteLedgerParseStatus, [String])

    var errorDescription: String? {
        switch self {
        case .conflictingTrackIdentifiers(let trackNumber, let index):
            return "capture_midi_note_ledger received conflicting identifiers: track_number \(trackNumber) maps to index \(trackNumber - 1), but legacy index was \(index)"
        case .missingTrackIdentifier:
            return "capture_midi_note_ledger requires 'track_number' (1-based). Legacy 'index' is accepted only when track_number is absent"
        case .invalidTrackNumber(let trackNumber):
            return "capture_midi_note_ledger requires track_number >= 1; received \(trackNumber)"
        case .invalidEvidenceTrackIndex(let index):
            return "capture_midi_note_ledger requires evidence_track_index >= 0 because MIDI evidence tracks are 0-based; received \(index)"
        case .conflictingEvidenceTrackSelectors(let index, let name):
            return "capture_midi_note_ledger received conflicting evidence selectors: evidence_track_index \(index) and evidence_track_name \(name)"
        case .missingEvidencePath:
            return "capture_midi_note_ledger requires 'evidence_path' pointing to an exported .mid file"
        case .requestedTrackMissing(let trackNumber):
            return "No cached Logic track for track_number \(trackNumber)"
        case .ambiguousEvidenceTrack(let candidates):
            return "MIDI evidence contains multiple note-bearing tracks; provide evidence_track_index or evidence_track_name. Candidates: \(candidates.joined(separator: ", "))"
        case .selectedEvidenceTrackMissing(let selector):
            return "No MIDI evidence track matched \(selector)"
        case .parserStatus(let status, let warnings):
            return "MIDI evidence parse status is \(status.rawValue): \(warnings.joined(separator: "; "))"
        }
    }
}

enum MIDINoteLedgerCommandBuilder {
    static func parseInput(params: [String: Value]) throws -> MIDINoteLedgerCommandInput {
        let trackNumber = params[MIDINoteLedgerParam.trackNumber]?.intValue
        let legacyIndex = params[MIDINoteLedgerParam.index]?.intValue

        let canonicalTrackNumber: Int
        if let trackNumber, let legacyIndex {
            guard trackNumber - 1 == legacyIndex else {
                throw MIDINoteLedgerCommandError.conflictingTrackIdentifiers(
                    trackNumber: trackNumber,
                    index: legacyIndex
                )
            }
            canonicalTrackNumber = trackNumber
        } else if let trackNumber {
            canonicalTrackNumber = trackNumber
        } else if let legacyIndex {
            canonicalTrackNumber = legacyIndex + 1
        } else {
            throw MIDINoteLedgerCommandError.missingTrackIdentifier
        }

        guard canonicalTrackNumber >= 1 else {
            throw MIDINoteLedgerCommandError.invalidTrackNumber(canonicalTrackNumber)
        }

        guard let evidencePath = TrackIntelligenceFormatting.trimmedOrNil(params[MIDINoteLedgerParam.evidencePath]?.stringValue)
            ?? TrackIntelligenceFormatting.trimmedOrNil(params[MIDINoteLedgerParam.path]?.stringValue)
        else {
            throw MIDINoteLedgerCommandError.missingEvidencePath
        }

        let selector: EvidenceTrackSelector?
        let evidenceTrackIndex = params[MIDINoteLedgerParam.evidenceTrackIndex]?.intValue
        let evidenceTrackName = TrackIntelligenceFormatting.trimmedOrNil(params[MIDINoteLedgerParam.evidenceTrackName]?.stringValue)
        if let evidenceTrackIndex, evidenceTrackIndex < 0 {
            throw MIDINoteLedgerCommandError.invalidEvidenceTrackIndex(evidenceTrackIndex)
        }
        if let evidenceTrackIndex, let evidenceTrackName {
            selector = .indexAndName(evidenceTrackIndex, evidenceTrackName)
        } else if let evidenceTrackIndex {
            selector = .index(evidenceTrackIndex)
        } else if let evidenceTrackName {
            selector = .name(evidenceTrackName)
        } else {
            selector = nil
        }

        return MIDINoteLedgerCommandInput(
            trackNumber: canonicalTrackNumber,
            evidencePath: evidencePath,
            sourceLabel: TrackIntelligenceFormatting.trimmedOrNil(params[MIDINoteLedgerParam.sourceLabel]?.stringValue),
            evidenceTrackSelector: selector,
            evidenceAttribution: TrackIntelligenceFormatting.trimmedOrNil(params[MIDINoteLedgerParam.evidenceAttribution]?.stringValue) ?? "exported_midi"
        )
    }

    static func snapshot(input: MIDINoteLedgerCommandInput, cache: StateCache) async throws -> MIDINoteLedgerSnapshot {
        guard let requestedTrack = await cache.getTrack(at: input.requestedIndex) else {
            throw MIDINoteLedgerCommandError.requestedTrackMissing(trackNumber: input.trackNumber)
        }

        let project = await cache.getProject()
        let selectedTrack = await cache.getSelectedTrack()
        let cacheSnapshot = await cache.snapshot()
        let parseResult = MIDINoteLedgerParser.parse(
            fileAt: input.evidencePath,
            sourceLabel: input.sourceLabel
        )

        let evidenceTrack: MIDINoteLedgerSourceTrack?
        if parseResult.status == .parsed || parseResult.status == .partial {
            evidenceTrack = try selectEvidenceTrack(
                from: parseResult.tracks,
                selector: input.evidenceTrackSelector
            )
        } else {
            evidenceTrack = nil
        }

        let warnings = parseResult.warnings + freshnessWarnings(cacheSnapshot)
        return MIDINoteLedgerSnapshot(
            id: makeID(project: project, track: requestedTrack),
            createdAt: Date(),
            project: TrackIntelligenceProject(
                name: TrackIntelligenceFormatting.unknownIfBlank(project.name),
                path: TrackIntelligenceFormatting.unknownIfBlank(project.filePath)
            ),
            requestedTrack: TrackIntelligenceFormatting.makeTrack(requestedTrack, selectedTrack: selectedTrack),
            selectedTrack: selectedTrack.map { TrackIntelligenceFormatting.makeTrack($0, selectedTrack: selectedTrack) },
            evidence: MIDINoteLedgerEvidence(
                source: input.evidencePath,
                sourceLabel: parseResult.sourceLabel,
                attribution: input.evidenceAttribution,
                midiFormat: parseResult.format,
                ticksPerQuarterNote: parseResult.ticksPerQuarterNote,
                evidenceTrackIndex: evidenceTrack?.evidenceTrackIndex,
                evidenceTrackName: evidenceTrack?.name
            ),
            ledger: MIDINoteLedgerSelection(
                notes: evidenceTrack?.notes ?? [],
                noteCount: evidenceTrack?.notes.count ?? 0
            ),
            parseStatus: parseResult.status.rawValue,
            cache: cacheContext(cacheSnapshot),
            warnings: warnings,
            nextAction: nextAction(parseStatus: parseResult.status, warnings: warnings)
        )
    }

    private static func selectEvidenceTrack(
        from tracks: [MIDINoteLedgerSourceTrack],
        selector: EvidenceTrackSelector?
    ) throws -> MIDINoteLedgerSourceTrack {
        if let selector {
            switch selector {
            case .index(let index):
                guard let track = tracks.first(where: { $0.evidenceTrackIndex == index }) else {
                    throw MIDINoteLedgerCommandError.selectedEvidenceTrackMissing("evidence_track_index=\(index)")
                }
                return track
            case .name(let name):
                let matches = tracks.filter { $0.name?.caseInsensitiveCompare(name) == .orderedSame }
                guard !matches.isEmpty else {
                    throw MIDINoteLedgerCommandError.selectedEvidenceTrackMissing("evidence_track_name=\(name)")
                }
                guard matches.count == 1 else {
                    let candidates = matches.map { track in
                        "index=\(track.evidenceTrackIndex) name=\(track.name ?? "unknown") notes=\(track.notes.count)"
                    }
                    throw MIDINoteLedgerCommandError.ambiguousEvidenceTrack(candidates: candidates)
                }
                return matches[0]
            case .indexAndName(let index, let name):
                guard let track = tracks.first(where: { $0.evidenceTrackIndex == index }) else {
                    throw MIDINoteLedgerCommandError.selectedEvidenceTrackMissing("evidence_track_index=\(index)")
                }
                guard track.name?.caseInsensitiveCompare(name) == .orderedSame else {
                    throw MIDINoteLedgerCommandError.conflictingEvidenceTrackSelectors(index: index, name: name)
                }
                return track
            }
        }

        let noteBearingTracks = tracks.filter { !$0.notes.isEmpty }
        guard noteBearingTracks.count != 1 else {
            return noteBearingTracks[0]
        }

        if noteBearingTracks.isEmpty, let onlyTrack = tracks.first, tracks.count == 1 {
            return onlyTrack
        }

        let candidates = noteBearingTracks.map { track in
            let name = track.name.map { " name=\($0)" } ?? ""
            return "index=\(track.evidenceTrackIndex)\(name) notes=\(track.notes.count)"
        }
        throw MIDINoteLedgerCommandError.ambiguousEvidenceTrack(candidates: candidates)
    }

    private static func cacheContext(_ snapshot: StateCache.CacheSnapshot) -> MIDINoteLedgerCacheContext {
        MIDINoteLedgerCacheContext(
            pollMode: snapshot.pollMode,
            trackCount: snapshot.trackCount,
            tracksAgeSec: rounded(snapshot.tracksAge),
            freshness: trackFreshness(snapshot.tracksAge)
        )
    }

    private static func freshnessWarnings(_ snapshot: StateCache.CacheSnapshot) -> [String] {
        let freshness = trackFreshness(snapshot.tracksAge)
        guard freshness != "fresh" else { return [] }
        return ["Cached Logic tracks are \(freshness) (\(rounded(snapshot.tracksAge))s old); refresh cache before relying on track attribution"]
    }

    private static func trackFreshness(_ age: TimeInterval) -> String {
        if age <= ServerConfig.activeTransportPollInterval * 2 {
            return "fresh"
        }
        if age <= ServerConfig.idlePollInterval {
            return "uncertain"
        }
        return "stale"
    }

    private static func nextAction(parseStatus: MIDINoteLedgerParseStatus, warnings: [String]) -> String {
        if !warnings.isEmpty || parseStatus == .partial {
            return "Review warnings before the scribe assistant writes durable notes"
        }
        return "Scribe assistant can record the ledger notes and lengths for the requested track"
    }

    private static func makeID(project: ProjectInfo, track: TrackState) -> String {
        let projectName = TrackIntelligenceFormatting.slugComponent(project.name)
        let trackName = TrackIntelligenceFormatting.slugComponent(track.name)
        return "\(projectName)-track-\(track.id + 1)-midi-note-ledger-\(trackName)"
    }

    private static func rounded(_ value: TimeInterval) -> Double {
        (value * 10).rounded() / 10
    }
}

private extension MIDINoteLedgerCommandInput {
    var requestedIndex: Int {
        trackNumber - 1
    }
}
