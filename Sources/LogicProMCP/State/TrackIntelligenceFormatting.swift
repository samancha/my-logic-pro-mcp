import Foundation

enum TrackIntelligenceFormatting {
    static func makeTrack(_ track: TrackState, selectedTrack: TrackState?) -> TrackIntelligenceTrack {
        TrackIntelligenceTrack(
            index: track.id + 1,
            name: unknownIfBlank(track.name),
            selected: selectedTrack?.id == track.id || track.isSelected,
            type: track.type.rawValue
        )
    }

    static func unknownIfBlank(_ value: String?) -> String {
        trimmedOrNil(value) ?? "unknown"
    }

    static func trimmedOrNil(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func slugComponent(_ value: String?) -> String {
        unknownIfBlank(value)
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
    }
}
