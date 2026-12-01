# Logic Pro MCP Server

[![Swift 6.0+](https://img.shields.io/badge/Swift-6.0+-F05138.svg)](https://swift.org)
[![macOS 14+](https://img.shields.io/badge/macOS-14+-000000.svg?logo=apple)](https://developer.apple.com/macos/)
[![MCP SDK 0.12](https://img.shields.io/badge/MCP_SDK-0.12-blue.svg)](https://github.com/modelcontextprotocol/swift-sdk)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Bidirectional, stateful control of Logic Pro from AI assistants. Combines **5 native macOS control channels** (CoreMIDI, Accessibility, CGEvent, AppleScript, OSC) into a single MCP server with smart routing, fallback chains, and sub-millisecond transport latency.

**9 tools, 10 resources, ~3k context tokens.** Not 100+ individual tools.

## How It Works

```
Claude ──── 9 dispatcher tools ──── logic_transport("play", {})
         │                           logic_tracks("mute", {track: 3})
         │ 10 MCP resources ──────── logic://transport/state
         │  (zero tool cost)         logic://transport/guard
         ▼
   ┌─── LogicProMCP ──────────────────────────────┐
   │  Command Dispatcher → Channel Router          │
   │     │       │       │       │       │         │
   │  CoreMIDI   AX    CGEvent  AS     OSC        │
   │   <1ms    ~15ms    <2ms   ~200ms  <1ms       │
   └───────────────────────────────────────────────┘
```

Each command routes through the fastest available channel, with automatic fallback if the primary fails.

## Tools & Resources

### Tools (9 dispatchers — all actions)

| Tool | Commands | Examples |
|------|----------|----------|
| `logic_transport` | play, stop, record, set_tempo, goto_position... | `logic_transport("set_tempo", {tempo: 140})` |
| `logic_tracks` | select, create_audio, mute, solo, arm, rename... | `logic_tracks("mute", {index: 2, enabled: true})` |
| `logic_mixer` | set_volume, set_pan, insert_plugin, bypass_plugin... | `logic_mixer("set_volume", {track: 0, value: 0.8})` |
| `logic_midi` | send_note, send_cc, send_chord, mmc_play... | `logic_midi("send_note", {note: 60, velocity: 100, channel: 1, duration_ms: 500})` |
| `logic_edit` | undo, redo, cut, copy, paste, quantize, split... | `logic_edit("quantize", {value: "1/16"})` |
| `logic_navigate` | goto_bar, create_marker, toggle_view, set_zoom... | `logic_navigate("toggle_view", {view: "mixer"})` |
| `logic_project` | new, open, save, bounce, launch, quit | `logic_project("open", {path: "/path/to/song.logicx"})` |
| `logic_analysis` | analyze_track_context notes, capture_midi_note_ledger from exported MIDI | `logic_analysis("capture_midi_note_ledger", {track_number: 2, evidence_path: "/tmp/track.mid"})` |
| `logic_system` | health, permissions, refresh_cache, help | `logic_system("help", {category: "transport"})` |

### Resources (10 URIs — zero context cost)

| URI | Description | Refresh |
|-----|-------------|---------|
| `logic://transport/state` | Playing/recording/tempo/position/cycle | 500ms |
| `logic://transport/guard` | Read-only stop-safety snapshot with freshness | 500ms |
| `logic://tracks` | All tracks with mute/solo/arm states | 2s |
| `logic://tracks/{index}` | Single track detail | 2s |
| `logic://track-intelligence` | All production-facing track snapshots with explicit unknowns | 2s |
| `logic://track-intelligence/{index}` | Track context, processing visibility, and analysis readiness | 2s |
| `logic://mixer` | All channel strips: volume, pan, plugins | 2s |
| `logic://project/info` | Project name, sample rate, time sig | 5s |
| `logic://midi/ports` | Available MIDI ports | 10s |
| `logic://system/health` | Channel status, cache, permissions | on-demand |

## Installation

### Quick Install (Script)

```bash
curl -fsSL https://raw.githubusercontent.com/koltyj/logic-pro-mcp/main/Scripts/install.sh | bash
```

### Download Binary

Grab the latest universal macOS binary from [GitHub Releases](https://github.com/koltyj/logic-pro-mcp/releases), then:

```bash
chmod +x LogicProMCP
sudo mv LogicProMCP /usr/local/bin/
```

### Build from Source

Requires Swift 6.0+ and macOS 14+.

```bash
git clone https://github.com/koltyj/logic-pro-mcp.git
cd logic-pro-mcp
swift build -c release
# Binary at .build/release/LogicProMCP
```

### Register with Claude Code

```bash
claude mcp add --scope user logic-pro -- LogicProMCP
```

### Claude Desktop (Manual Config)

Add to `~/Library/Application Support/Claude/claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "logic-pro": {
      "command": "/usr/local/bin/LogicProMCP",
      "args": []
    }
  }
}
```

## Permissions

The server requires two macOS permissions:

1. **Accessibility** — System Settings > Privacy & Security > Accessibility > add your terminal app
2. **Automation** — System Settings > Privacy & Security > Automation > allow control of Logic Pro

Check permission status:

```bash
LogicProMCP --check-permissions
```

## Startup Notes

This server is effectively single-instance because the OSC channel uses a fixed
send port (`7001`). Before launching another copy, check whether one is already
running.

Recommended preflight:

```bash
cd "/Users/Steve/dev/Parallel Music Head"
./bin/logic-pro-mcp-doctor
```

If a `LogicProMCP` process is already present, prefer reusing that session or
quitting it cleanly before starting a new one. This avoids OSC bind conflicts
and the startup crash we saw during the test pass.

The OSC client startup path is now guarded against duplicate Network.framework
state callbacks, but the fixed port still makes the server effectively
single-instance in practice. Treat a running `LogicProMCP` as the active
session unless you have a strong reason to stop it first.

## Usage

Once registered, ask your AI assistant naturally:

- *"What tracks do I have?"* — reads `logic://tracks` resource
- *"Should transport stop before editing?"* — reads `logic://transport/guard` resource
- *"Document track 2 as Cm7 to Fm7 to Bb7 to Gm7"* — `logic_analysis("analyze_track_context", {index: 2, bars: "1-4", chords: "Cm7 -> Fm7 -> Bb7 -> Gm7", key_hint: "C minor", note_source: "user_provided", sidecar_path: "/path/to/project.track-intelligence.json"})`
- *"Read the notes from track 2's MIDI export"* — `logic_analysis("capture_midi_note_ledger", {track_number: 2, evidence_path: "/Users/Steve/Music/Logic/song/export.mid", evidence_track_name: "808 Bass"})`
- *"Mute track 3"* — `logic_tracks("mute", {index: 3, enabled: true})`
- *"Set tempo to 128"* — `logic_transport("set_tempo", {tempo: 128})`
- *"Play a C major chord"* — `logic_midi("send_chord", {notes: [60,64,67], ...})`
- *"Show me the mixer"* — `logic_navigate("toggle_view", {view: "mixer"})`

For full command reference: `logic_system("help", {category: "all"})`

## Architecture

### Channel Routing

| Channel | Latency | Used For |
|---------|---------|----------|
| **CoreMIDI** | <1ms | Transport (MMC), note/CC/sysex sending |
| **Accessibility** | ~15ms | State reading, UI button clicks, slider values |
| **CGEvent** | <2ms | Keyboard shortcuts (postToPid, no focus needed) |
| **AppleScript** | ~200ms | App lifecycle only (launch, quit, open file) |
| **OSC** | <1ms | Mixer control (requires Logic Pro OSC setup) |

### State Cache

Background Accessibility polling with adaptive intervals:

- **Active** (tool used <5s ago): 500ms transport, 2s tracks/mixer
- **Light** (5-30s idle): 2s all
- **Idle** (30–300s): 5s all
- **Stopped** (>300s, or before the first tool call): no background Accessibility reads.
  A new tool call resumes polling within 5s.

Polling skips state reads while Logic's focused element is a text field or text
area, so background refreshes leave name editing alone. Cached resources retain
their last snapshot while polling is suspended.

### Context Efficiency

| Approach | Tools | Resources | Context Cost |
|----------|-------|-----------|-------------|
| Typical MCP server | 100+ tools | 0 | ~40k tokens |
| **This server** | **9 tools** | **10 resources** | **~3k tokens** |

Same 100+ operations. 90% less context.

## Limitations

Logic Pro does not expose a programmatic API. This server works within macOS platform constraints:

- UI element paths may change between Logic Pro versions
- Some deep state (automation curves, region MIDI data) is not exposed via Accessibility
- AX element labels may be localized on non-English macOS
- Plugin parameter control is limited to what's visible in the UI
- OSC channel requires manual Logic Pro Control Surface setup
- Track intelligence v1 records unknown processing fields explicitly; it does not extract MIDI regions or audio chords
- MIDI note ledger capture reads an exported `.mid` evidence file rather than live Logic regions. It supports Standard MIDI File type 0/1 with PPQ timing, names notes using the Logic convention where MIDI 36 is `C1`, and requires an explicit evidence-track selector when a multi-track export contains more than one note-bearing track. `evidence_track_index` is 0-based in exported-file order
- Logic marker creation is best-effort only; marker naming/reading is not the canonical chord/progression record yet

This is the ceiling for Logic Pro automation given Apple's constraints.

## Development

```bash
# Build debug
swift build

# Build release
swift build -c release

# Run tests
swift test

# Check permissions without starting server
.build/debug/LogicProMCP --check-permissions
```

### Project Structure

```
Sources/LogicProMCP/
  main.swift                 # Entry point
  Server/                    # MCP server + config
  Dispatchers/               # 9 MCP tool dispatchers
  Resources/                 # 10 MCP resource handlers
  Channels/                  # 5 communication channels
  Accessibility/             # AX API wrappers
  MIDI/                      # CoreMIDI engine + MMC
  OSC/                       # UDP client/server
  State/                     # Cache + adaptive poller
  Utilities/                 # Logging, permissions, process utils
```

## License

MIT
