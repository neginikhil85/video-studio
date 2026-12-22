# Morph Video Studio

Turn a single JSON deck into a **smooth vector Morph explainer video** (1080p MP4) **plus an editable PowerPoint `.pptx`** — with free neural voiceover, word-by-word karaoke captions, ambient music, and **selectable multi-language audio tracks** inside a single MP4.

> **Platform:** macOS (Apple Silicon / Intel) — uses native `CoreGraphics` + `AVFoundation` (~150+ fps encoding, **zero `ffmpeg` required**).  
> **Requirements:** Python 3.10+ and Xcode Command Line Tools (`xcode-select --install`).

---

## Quick Start (3 Commands)

```bash
git clone https://github.com/neginikhil85/morph-video-studio.git
cd morph-video-studio
./setup.sh
```

Generate your first video (1080p MP4 + selectable **English & Hindi** audio + editable Morph `.pptx`):

```bash
./studio build decks/starter_dual_lang.json --pptx
```

Outputs are saved to `output/starter_dual_lang.mp4` and `output/starter_dual_lang.pptx`.

---

## Features

| Feature | Details |
|---|---|
| **Smooth Morph Engine** | Same `id` across keyframes morphs position, size, color, radius, glow, opacity, and arrows |
| **Camera Pan & Zoom** | Smooth per-beat `camera: { cx, cy, zoom }` transitions |
| **Neural Voiceover** | Free `edge-tts` voices (English, Indian English, Hindi/Hinglish) with SHA-256 caching |
| **Word-Level Captions** | Floating karaoke-style captions synced to exact spoken word timestamps |
| **Selectable Multi-Language Audio** | Bundle English + Hindi (or more) as separate AAC tracks switchable in QuickTime / VLC / Safari |
| **Editable PowerPoint Export** | `--pptx` generates real OOXML `p159:morph` transitions using `!!id` shape matching + Speaker Notes |
| **Custom Music & Images** | `--music-file` (auto-loop + fade-in/out) and `kind: "image"` (PNG, JPG, WebP, SVG) |
| **Curved & Elbow Connectors** | Straight, dashed, Bezier arc (`curve`), and right-angle (`elbow`) arrows |
| **16:9 & 9:16 Support** | YouTube (`1920×1080`) or Instagram Reels / Shorts (`1080×1920`) |

---

## Common Commands

```bash
# List built-in voice presets
./studio voices

# Single-language YouTube video + PowerPoint
./studio build decks/volatile_sync_practical.json --voice andrew --pptx

# Indian English or Hindi/Hinglish voice
./studio build decks/volatile_sync_practical.json --voice prabhat
./studio build decks/starter_dual_lang.json --voice madhur

# 9:16 vertical Reel / Short format
./studio build decks/starter_dual_lang.json --aspect 9:16 --out output/reel.mp4

# Custom background music track (auto-loops & fades smoothly)
./studio build decks/volatile_sync_practical.json \
  --music-file path/to/lofi.mp3 \
  --music-volume 0.14
```

### Built-in Voice Presets (`--voice <alias|edge-tts-name>`)
| Alias | Neural Voice | Style |
|---|---|---|
| `andrew` | `en-US-AndrewNeural` | Warm, confident US creator (default) |
| `brian` | `en-US-BrianNeural` | Casual tech YouTuber |
| `christopher` | `en-US-ChristopherNeural` | Deep, authoritative |
| `ava` | `en-US-AvaNeural` | Expressive US female |
| `prabhat` | `en-IN-PrabhatNeural` | Clean Indian English (male) |
| `neerja` | `en-IN-NeerjaExpressiveNeural` | Expressive Indian English (female) |
| `madhur` | `hi-IN-MadhurNeural` | Natural Hindi / Hinglish (male) |
| `swara` | `hi-IN-SwaraNeural` | Natural Hindi / Hinglish (female) |

---

## Creating Your Own Video

1. Copy `decks/starter_dual_lang.json` to `decks/my_topic.json`.
2. Edit `title`, `languages` (or use single `"voice"` + per-beat `"narration"`), and `keyframes[]`.
3. Run:
   ```bash
   ./studio build decks/my_topic.json --pptx
   ```

### Supported Object Types (`kind`)
- `box` — Cards, nodes, CPU cores, memory blocks (`text`, `subtext`, `fill`, `stroke`, `glow`, `radius`)
- `pill` — Tags, badges, status chips
- `text` — Headings and standalone callouts
- `code` — Syntax-highlighted code window (`lines[]`, `activeLines[]`, `highlightColor`)
- `badge` — Compact state badges (`M`, `E`, `S`, `I`)
- `lock` — Vector padlock (`locked: true|false`)
- `bar` — Animated progress/metric bar (`progress: 0..1`)
- `image` — Embedded PNG / JPG / WebP / SVG (`imagePath`, `fit: "contain"|"cover"`)

### Arrow Options (`arrows[]`)
- Default straight arrow, or `"dashed": true`
- `"curve": -0.25` for a smooth quadratic Bezier arc
- `"elbow": true` for a right-angle architecture connector

### Dual-Language Audio Example
```json
"languages": [
  { "code": "en", "label": "English", "voice": "andrew", "rate": "+5%" },
  { "code": "hi", "label": "Hindi",   "voice": "madhur", "rate": "+3%" }
],
"keyframes": [
  {
    "id": "01_hook",
    "narrations": {
      "en": "Two Java threads run on two CPU cores.",
      "hi": "Do Java threads do alag CPU cores par chalte hain."
    }
  }
]
```
Every beat automatically syncs to the longest language track so Morph transitions stay locked across all languages.

### Auto-Layout Helper (`engine/layout.py`)
Use `row()`, `column()`, `grid()`, and `two_col()` from Python scripts to generate clean, overlap-free coordinates quickly.

---

## Project Structure

```text
morph-video-studio/
├── setup.sh                  # One-shot macOS installer & Swift compiler
├── studio                    # Executable CLI wrapper (./studio build ...)
├── studio.py                 # Deck resolver, TTS caching, PPTX & render orchestrator
├── requirements.txt
├── decks/
│   ├── starter_dual_lang.json
│   ├── volatile_sync_practical.json
│   └── volatile_morph.json
├── engine/
│   ├── tts_sync.py           # edge-tts neural narration, WordBoundary & ambient audio
│   ├── pptx_export.py        # Editable PowerPoint Morph (.pptx) exporter
│   ├── mp4_tracks.py         # ISO BMFF alternate_group tagger for language pickers
│   ├── layout.py             # Auto-layout helpers (row, column, grid, two_col)
│   └── SwiftRenderer/        # Native CoreGraphics + AVFoundation Morph renderer
└── output/                   # Rendered MP4 & PPTX files (gitignored)
```

---

## Notes & Limitations
- **macOS only (for now):** Relies on `AppKit`, `CoreGraphics`, and `AVFoundation`. See Roadmap below.
- **`edge-tts` availability:** Uses Microsoft's free online neural TTS endpoint (no API key required). Audio is cached in `.cache/tts/` so re-renders after visual edits are near-instant. Rate limiting can occasionally trigger retries.

## Roadmap
- [ ] Cross-platform Linux/Windows renderer backend (Playwright/Skia + `ffmpeg`)
- [ ] Web UI visual deck editor with drag-and-drop Morph keyframes
- [ ] Export `.srt` / `.vtt` subtitle files alongside MP4
- [ ] Per-beat SFX triggers & per-beat voice switching (podcast / interview mode)

## License
MIT © 2026 [Nikhil Negi](https://github.com/neginikhil85)
