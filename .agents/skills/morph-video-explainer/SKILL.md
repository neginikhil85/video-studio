---
name: morph-video-explainer
description: >-
  Creates polished, YouTube-ready explainer videos (1080p MP4 + editable Morph PPTX)
  using Morph Video Studio. Use whenever the user asks to generate, author, redesign,
  or rebuild an explainer video, system design video, LLD walkthrough, coding tutorial,
  or JSON deck with video_studio.
---

# Morph Video Explainer

Turn a topic (notes, code, diagrams, or requirements) into a crisp, YouTube-ready **Morph Video Studio** explainer video (`1080p MP4` + editable `.pptx`) with smooth object morphing, readable code, synced karaoke captions, and verified frames.

## 1. Default Production Profile (Override Only When User Explicitly Asks)

| Setting | Default | Notes |
| --- | --- | --- |
| **Voice** | `en-US-AndrewNeural` (`andrew`), `rate: "+5%"` | Warm, confident creator voice. Do **not** switch to `prabhat` or other voices unless asked. |
| **Aspect / FPS** | `16:9` (`1920×1080`), `30 fps` | Use `9:16` only when Reels/Shorts are requested. |
| **Audio & Captions** | `captions: true`, `music: true` | Word-by-word karaoke captions + built-in ambient bed. |
| **Outputs** | MP4 **+ editable `.pptx`** (`--pptx`) | Always include ready-to-paste YouTube chapter timestamps in the final message. |
| **Pacing** | **10–12 beats, ~3.5–5.0 min** (~550–750 words) | Crisp 15–24s beats. Avoid bloated 7–8 min scripts unless requested. |
| **Framing** | **Standalone YouTube video** | **Zero** internal/source references (`draw.io`, `.drawio`, local file paths, demo filenames like `*Demo.java`, or package names) in titles, subtitles, code headers, pills, or narration — unless the user explicitly asks for a repo walkthrough. |

*Before generating a new video*, if key preferences are ambiguous (language, single vs dual audio, depth, custom music, or keeping/removing source references), ask concise clarifying questions **once** before building.

## 2. Storytelling & Morph Design Standards

Follow a high-retention YouTube explainer arc:

1. **Hook (`01_hook`, ~16–20s):** Start with a dramatic, concrete real-world scenario — never `"Welcome to a walkthrough of..."`. Show a bold monospace title, concise arrow roadmap subtitle, and 2–3 high-contrast hero cards.
2. **Problem (`02_problem`):** Visualize the exact failure mode (e.g., race condition, stale read, lost update) with animated packets and **comparison bars** (`kind: "bar"`) contrasting Expected vs Broken.
3. **Direct Morph Fix (`03_*`):** Reuse the **exact same object `id`s** from the problem beat so cards smoothly glide, recolor, and transform into the solution (e.g., add a vector `lock` icon, flip red → green/amber).
4. **Scope & Data Model:** Present crisp 2×2 requirements and the key interview/design distinction (e.g., `Seat ≠ ShowSeat`). Keep layers cleanly grouped left-to-right with zero meta/tool names.
5. **Core Mechanics / State Machine:** Use bold state boxes, animated packets, and **clean non-crossing return paths** (see curve math below).
6. **Code Walkthrough (2–4 beats):** Show **short, punchy, focused snippets** (10–24 lines) at readable monospace font size (`14.5–17px`), paired with `activeLines` highlights and 3–4 short callout cards beside the code.
7. **Live Trace:** Show concrete state tiles + simulated console output proving the design works step by step.
8. **Closing Summary & Scale (`12_summary`):** 4-card horizontal row of memorable rules + production scaling note + crisp takeaway footer & subtle like/subscribe close.

Use `engine/layout.py` (`row()`, `column()`, `grid()`, `two_col()`) whenever placing repeated cards.

## 3. Exact `Render.swift` Constraints (Must Satisfy Before Rendering)

- **Safe content zone (16:9):** `x: 40..1880`, `y: 105..865`
  - Top HUD tag/title occupies `y: 28..65`.
  - Bottom karaoke caption scrim starts at `y = 935` (text at `y = 1000`).
- **Code window line fitting (`kind: "code"`):**
  - Renderer uses `lineHeight = fontSize * 1.62`, starts at `rect.minY + 46`, and silently truncates any line where `ly + lh > rect.maxY - 4`.
  - Required height: `h >= 50 + len(lines) * fontSize * 1.62`.
  - Estimated width: `w >= 36 + max(len(line)) * fontSize * 0.62`.
- **Bezier curve direction (flipped CG coordinates):**
  - Renderer computes `ctrl.y = midY + dx * curve`.
  - For a **right-to-left** return arrow (`dx < 0`), a **negative** `curve` (e.g., `-0.20` to `-0.25`) bends **DOWN** underneath boxes; a positive `curve` bends **UP** through the boxes.
  - Place **opaque dark pill labels** (`zIndex >= 3`) cleanly on distinct vertical bands so dashed arcs never cross through text.

## 4. Mandatory Build & Verify Workflow

### Step 1: Author Deck JSON
Write the deck to `<video_studio>/decks/<topic>.json` (keep any temporary Python generator scripts in scratch or outside `decks/`).

### Step 2: Validate Before Rendering (`<1s`)
Always run the bundled validator first and fix every reported issue before invoking `./studio build`:

```bash
python3 "<skill_dir>/scripts/validate_deck.py" "<video_studio>/decks/<topic>.json"
```

*(Pass `--allow-refs` only if the user explicitly requested `draw.io`, file paths, or repo/package references inside the video.)*

### Step 3: Build MP4 + Editable PPTX
```bash
cd "<video_studio>" && ./studio build "decks/<topic>.json" --pptx
```
Record exact beat durations printed in the build log — use them to compute exact `MM:SS` YouTube chapter timestamps.

### Step 4: Verify Tracks & Visually Inspect Every Beat
Never declare success solely because `./studio build` exited `0`.

1. Extract one mid-beat 1080p PNG per keyframe (works even when the MP4 exceeds 100 MB):
   ```bash
   swift "<skill_dir>/scripts/extract_frames.swift" \
     "<video_studio>/output/<topic>.mp4" \
     "<out_dir>" \
     "9,28,49,..."
   ```
   The script also prints the exact video/audio track durations and resolution.
2. Open and visually inspect **every** extracted frame (`read_file`) checking for:
   - Clipped code lines or truncated box/pill text
   - Overlapping shapes or arrows crossing through labels/boxes
   - Incorrect Bezier arc direction
   - Any stray `draw.io` / local path / repo references
   - Balanced spacing above the caption scrim
3. If any visual issue appears, fix the deck JSON, re-run `validate_deck.py`, rebuild (TTS is SHA-256 cached so rebuilds are fast), and re-inspect the affected frame(s).

### Step 5: Deliver
Return:
- Clickable links to the `.mp4`, `.pptx`, and `.json` deck (with file sizes and total duration)
- Brief summary of what was verified
- Ready-to-paste **YouTube chapter timestamps** (`00:00 ...`)
