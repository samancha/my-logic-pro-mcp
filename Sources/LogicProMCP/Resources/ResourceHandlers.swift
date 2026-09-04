import Foundation
import MCP

/// Handles MCP resource read requests for logic:// URIs.
struct ResourceHandlers {

    /// Handle a ReadResource request by URI.
    static func read(
        uri: String,
        cache: StateCache,
        router: ChannelRouter
    ) async throws -> ReadResource.Result {
        await cache.recordToolAccess()

        // Handle parameterized URIs like logic://tracks/{index}
        if uri.hasPrefix("logic://tracks/") {
            let indexStr = String(uri.dropFirst("logic://tracks/".count))
            if let index = Int(indexStr) {
                return try await readTrack(at: index, cache: cache, uri: uri)
            }
        }

        if uri.hasPrefix("logic://track-intelligence/") {
            let indexStr = String(uri.dropFirst("logic://track-intelligence/".count))
            if let index = Int(indexStr) {
                return try await readTrackIntelligence(at: index, cache: cache, uri: uri)
            }
        }

        switch uri {
        case "logic://transport/state":
            return try await readTransportState(cache: cache, uri: uri)

        case "logic://transport/guard":
            return try await readTransportGuard(cache: cache, uri: uri)

        case "logic://tracks":
            return try await readTracks(cache: cache, uri: uri)

        case "logic://track-intelligence":
            return try await readTrackIntelligence(cache: cache, uri: uri)

        case "logic://mixer":
            return try await readMixer(cache: cache, uri: uri)

        case "logic://project/info":
            return try await readProjectInfo(cache: cache, uri: uri)

        case "logic://midi/ports":
            return try await readMIDIPorts(router: router, uri: uri)

        case "logic://system/health":
            return try await readSystemHealth(cache: cache, router: router, uri: uri)

        default:
            throw MCPError.invalidParams("Unknown resource URI: \(uri)")
        }
    }

    // MARK: - Individual resource handlers

    private static func readTransportState(cache: StateCache, uri: String) async throws -> ReadResource.Result {
        let state = await cache.getTransport()
        let json = encodeJSON(state)
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }

    private static func readTransportGuard(cache: StateCache, uri: String) async throws -> ReadResource.Result {
        let transport = await cache.getTransport()
        let snap = await cache.snapshot()
        let guardState = TransportGuardSnapshot(transport: transport, cache: snap)
        let json = encodeGuardJSON(guardState)
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }

    private static func readTracks(cache: StateCache, uri: String) async throws -> ReadResource.Result {
        let tracks = await cache.getTracks()
        let json = encodeJSON(tracks)
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }

    private static func readTrack(at index: Int, cache: StateCache, uri: String) async throws -> ReadResource.Result {
        if let track = await cache.getTrack(at: index) {
            let json = encodeJSON(track)
            return ReadResource.Result(
                contents: [.text(json, uri: uri, mimeType: "application/json")]
            )
        }
        throw MCPError.invalidParams("No track at index \(index)")
    }

    private static func readTrackIntelligence(cache: StateCache, uri: String) async throws -> ReadResource.Result {
        let tracks = await cache.getTracks()
        var snapshots: [TrackIntelligenceSnapshot] = []
        for track in tracks {
            snapshots.append(try await makeTrackIntelligenceSnapshot(index: track.id + 1, cache: cache))
        }
        let json = encodeJSON(snapshots)
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }

    private static func readTrackIntelligence(at index: Int, cache: StateCache, uri: String) async throws -> ReadResource.Result {
        let snapshot = try await makeTrackIntelligenceSnapshot(index: index, cache: cache)
        let json = encodeJSON(snapshot)
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }

    private static func makeTrackIntelligenceSnapshot(index: Int, cache: StateCache) async throws -> TrackIntelligenceSnapshot {
        let input = TrackIntelligenceInput(requestedIndex: index)
        return try await TrackIntelligenceBuilder.snapshot(input: input, cache: cache)
    }

    private static func readMixer(cache: StateCache, uri: String) async throws -> ReadResource.Result {
        let strips = await cache.getChannelStrips()
        let json = encodeJSON(strips)
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }

    private static func readProjectInfo(cache: StateCache, uri: String) async throws -> ReadResource.Result {
        let info = await cache.getProject()
        let json = encodeJSON(info)
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }

    private static func readMIDIPorts(router: ChannelRouter, uri: String) async throws -> ReadResource.Result {
        let result = await router.route(operation: "midi.list_ports")
        guard case .success(let json) = result else {
            throw MCPError.internalError("Could not list MIDI ports: \(result.message)")
        }
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }

    private static func readSystemHealth(
        cache: StateCache,
        router: ChannelRouter,
        uri: String
    ) async throws -> ReadResource.Result {
        let report = await router.healthReport()
        var channels: [[String: String]] = []
        for (id, health) in report.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            channels.append([
                "channel": id.rawValue,
                "available": String(health.available),
                "latency_ms": health.latencyMs.map { String(format: "%.1f", $0) } ?? "N/A",
                "detail": health.detail,
            ])
        }
        let snap = await cache.snapshot()
        let permissions = PermissionChecker.check()
        let channelsJSON = encodeJSON(channels)
        let json = """
            {
              "logic_pro_running": \(ProcessUtils.isLogicProRunning),
              "channels": \(channelsJSON),
              "cache": {
                "poll_mode": "\(snap.pollMode)",
                "transport_age_sec": \(String(format: "%.1f", snap.transportAge)),
                "track_count": \(snap.trackCount),
                "project": "\(snap.projectName)"
              },
              "permissions": {
                "accessibility": \(permissions.accessibility),
                "automation": \(permissions.automationLogicPro),
                "automation_detail": "\(permissions.automation.describedStatus)"
              }
            }
            """
        return ReadResource.Result(
            contents: [.text(json, uri: uri, mimeType: "application/json")]
        )
    }
}

// MARK: - Transport guard model

enum TransportGuardFreshness: String, Codable, Sendable {
    case fresh
    case uncertain
    case stale
}

struct TransportGuardSnapshot: Codable, Sendable {
    struct TransportContext: Codable, Sendable {
        let isPlaying: Bool
        let isRecording: Bool
        let isPaused: Bool
        let isCycleEnabled: Bool
        let isMetronomeEnabled: Bool
        let tempo: Double
        let position: String

        private enum CodingKeys: String, CodingKey {
            case isPlaying = "is_playing"
            case isRecording = "is_recording"
            case isPaused = "is_paused"
            case isCycleEnabled = "is_cycle_enabled"
            case isMetronomeEnabled = "is_metronome_enabled"
            case tempo
            case position
        }
    }

    struct CacheContext: Codable, Sendable {
        let pollMode: String
        let transportAgeSec: Double
        let trackCount: Int
        let projectName: String

        private enum CodingKeys: String, CodingKey {
            case pollMode = "poll_mode"
            case transportAgeSec = "transport_age_sec"
            case trackCount = "track_count"
            case projectName = "project_name"
        }
    }

    let shouldStopTransport: Bool
    let freshness: TransportGuardFreshness
    let reason: String
    let transport: TransportContext
    let cache: CacheContext

    private enum CodingKeys: String, CodingKey {
        case shouldStopTransport = "should_stop_transport"
        case freshness
        case reason
        case transport
        case cache
    }

    init(transport: TransportState, cache: StateCache.CacheSnapshot) {
        let freshness = Self.freshness(for: cache.transportAge)
        let shouldStopTransport = transport.isPlaying || transport.isRecording || transport.isPaused || freshness != .fresh

        self.shouldStopTransport = shouldStopTransport
        self.freshness = freshness
        self.reason = Self.reason(transport: transport, freshness: freshness, transportAge: cache.transportAge)
        self.transport = TransportContext(
            isPlaying: transport.isPlaying,
            isRecording: transport.isRecording,
            isPaused: transport.isPaused,
            isCycleEnabled: transport.isCycleEnabled,
            isMetronomeEnabled: transport.isMetronomeEnabled,
            tempo: transport.tempo,
            position: transport.position
        )
        self.cache = CacheContext(
            pollMode: cache.pollMode,
            transportAgeSec: cache.transportAge,
            trackCount: cache.trackCount,
            projectName: cache.projectName
        )
    }

    private static func freshness(for transportAge: TimeInterval) -> TransportGuardFreshness {
        if transportAge <= ServerConfig.activeTransportPollInterval * 2 {
            return .fresh
        }
        if transportAge <= ServerConfig.idlePollInterval {
            return .uncertain
        }
        return .stale
    }

    private static func reason(
        transport: TransportState,
        freshness: TransportGuardFreshness,
        transportAge: TimeInterval
    ) -> String {
        let transportPhrase: String
        if transport.isPlaying && transport.isRecording {
            transportPhrase = "Transport is playing and recording"
        } else if transport.isPlaying {
            transportPhrase = "Transport is playing"
        } else if transport.isRecording {
            transportPhrase = "Transport is recording"
        } else if transport.isPaused {
            transportPhrase = "Transport is paused"
        } else {
            transportPhrase = "Transport is stopped"
        }

        let freshnessPhrase: String
        switch freshness {
        case .fresh:
            freshnessPhrase = "the cache is fresh"
        case .uncertain:
            freshnessPhrase = "the cache is uncertain (\(Self.formattedAge(transportAge))s old)"
        case .stale:
            freshnessPhrase = "the cache is stale (\(Self.formattedAge(transportAge))s old)"
        }

        if transport.isPlaying || transport.isRecording || transport.isPaused {
            if freshness == .fresh {
                return "\(transportPhrase) and \(freshnessPhrase); stop before sensitive work."
            }
            return "\(transportPhrase) and \(freshnessPhrase); stop and refresh before sensitive work."
        }

        if freshness != .fresh {
            return "\(transportPhrase) and \(freshnessPhrase); refresh before sensitive work."
        }

        return "\(transportPhrase) and \(freshnessPhrase)."
    }

    private static func formattedAge(_ age: TimeInterval) -> String {
        String(format: "%.1f", age)
    }
}

private func encodeGuardJSON<T: Encodable>(_ value: T) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    guard let data = try? encoder.encode(value),
          let string = String(data: data, encoding: .utf8) else {
        return "{\"error\": \"Failed to encode response\"}"
    }
    return string
}
