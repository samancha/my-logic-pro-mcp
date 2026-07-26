import Foundation
import MCP

struct AnalysisDispatcher {
    static let tool = Tool(
        name: "logic_analysis",
        description: """
            Track intelligence and production notes for Logic Pro. \
            Commands: analyze_track_context, capture_midi_note_ledger. \
            Params: analyze_track_context -> { index: Int, chords?: [String] | String, \
            bars?: String, progression_label?: String, key_hint?: String, \
            instrument_hint?: String, notes?: String, note_source?: "user_provided" | "agent_provided", \
            symbolic_evidence_source?: String, sidecar_path?: String }. \
            capture_midi_note_ledger -> { track_number: Int, evidence_path: String, \
            source_label?: String, evidence_track_index?: Int, evidence_track_name?: String }. \
            Returns canonical JSON; analyze_track_context writes only when sidecar_path is supplied.
            """,
        inputSchema: .object([
            "type": .string("object"),
            "properties": .object([
                "command": .object([
                    "type": .string("string"),
                    "description": .string("Analysis command to execute"),
                ]),
                "params": .object([
                    "type": .string("object"),
                    "description": .string("Command-specific parameters"),
                ]),
            ]),
            "required": .array([.string("command")]),
        ])
    )

    static func handle(
        command: String,
        params: [String: Value],
        router: ChannelRouter,
        cache: StateCache
    ) async -> CallTool.Result {
        switch command {
        case "analyze_track_context":
            guard let index = params["index"]?.intValue ?? params["track"]?.intValue else {
                return CallTool.Result(
                    content: [.text(text: "analyze_track_context requires 'index' param", annotations: nil, _meta: nil)],
                    isError: true
                )
            }

            let input = TrackIntelligenceInput(
                requestedIndex: index,
                chords: chordList(from: params["chords"]),
                bars: params["bars"]?.stringValue,
                progressionLabel: params["progression_label"]?.stringValue,
                keyHint: params["key_hint"]?.stringValue,
                instrumentHint: params["instrument_hint"]?.stringValue,
                notes: params["notes"]?.stringValue,
                noteSource: normalizedNoteSource(params["note_source"]?.stringValue),
                symbolicEvidenceSource: params["symbolic_evidence_source"]?.stringValue
                    ?? params["symbolic_evidence_path"]?.stringValue,
                sidecarPath: params["sidecar_path"]?.stringValue
            )

            do {
                var snapshot = try await TrackIntelligenceBuilder.snapshot(input: input, cache: cache)
                if let sidecarPath = snapshot.sidecarPath {
                    do {
                        snapshot = TrackIntelligenceBuilder.withPersistenceStatus(snapshot, status: "written")
                        try writeSidecar(snapshot, to: sidecarPath)
                    } catch {
                        snapshot = TrackIntelligenceBuilder.withPersistenceStatus(
                            snapshot,
                            status: "write_failed: \(error.localizedDescription)"
                        )
                    }
                }
                return CallTool.Result(content: [.text(text: encodeJSON(snapshot), annotations: nil, _meta: nil)], isError: false)
            } catch {
                return CallTool.Result(
                    content: [.text(text: error.localizedDescription, annotations: nil, _meta: nil)],
                    isError: true
                )
            }

        case "capture_midi_note_ledger":
            do {
                let input = try MIDINoteLedgerCommandBuilder.parseInput(params: params)
                let snapshot = try await MIDINoteLedgerCommandBuilder.snapshot(input: input, cache: cache)
                return CallTool.Result(content: [.text(encodeJSON(snapshot))], isError: false)
            } catch {
                return CallTool.Result(
                    content: [.text(error.localizedDescription)],
                    isError: true
                )
            }

        default:
            return CallTool.Result(
                content: [.text(
                    text: "Unknown analysis command: \(command). Available: analyze_track_context, capture_midi_note_ledger",
                    annotations: nil,
                    _meta: nil
                )],
                isError: true
            )
        }
    }

    private static func chordList(from value: Value?) -> [String] {
        if let array = value?.arrayValue {
            return array.compactMap { $0.stringValue }
        }
        if let string = value?.stringValue {
            return string
                .replacingOccurrences(of: "->", with: ",")
                .replacingOccurrences(of: "→", with: ",")
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return []
    }

    private static func normalizedNoteSource(_ source: String?) -> String {
        switch source {
        case "user_provided":
            return "user_provided"
        default:
            return "agent_provided"
        }
    }

    private static func writeSidecar(_ snapshot: TrackIntelligenceSnapshot, to path: String) throws {
        let url = URL(fileURLWithPath: path)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = encodeJSON(snapshot)
        try json.write(to: url, atomically: true, encoding: .utf8)
    }
}
