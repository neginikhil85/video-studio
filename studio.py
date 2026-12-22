#!/usr/bin/env python3
"""Morph Video Studio CLI — Build smooth vector Morph explainer videos (+ editable PPTX) from JSON decks."""
import argparse
import asyncio
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ROOT)

from engine.tts_sync import make_ambient_pad, make_whoosh, synthesize_cached
from engine.pptx_export import export_deck_to_pptx
from engine.mp4_tracks import tag_audio_alternate_group

VOICE_PRESETS = {
    "andrew": ("en-US-AndrewNeural", "Warm, confident US creator voice (default)"),
    "brian": ("en-US-BrianNeural", "Casual, approachable US tech YouTuber vibe"),
    "christopher": ("en-US-ChristopherNeural", "Deep, authoritative narration"),
    "ava": ("en-US-AvaNeural", "Expressive, friendly US female voice"),
    "prabhat": ("en-IN-PrabhatNeural", "Clean, friendly Indian English (male)"),
    "neerja": ("en-IN-NeerjaExpressiveNeural", "Expressive Indian English (female)"),
    "madhur": ("hi-IN-MadhurNeural", "Natural Hindi / Hinglish (male)"),
    "swara": ("hi-IN-SwaraNeural", "Natural Hindi / Hinglish (female)"),
}

def resolve_voice(v: str) -> str:
    return VOICE_PRESETS[v.lower()][0] if v.lower() in VOICE_PRESETS else v

SWIFT_DIR = os.path.join(ROOT, "engine", "SwiftRenderer")
RENDER_BIN = os.path.join(ROOT, "engine", "morph_render")
CACHE_DIR = os.path.join(ROOT, ".cache")


def ensure_swift_binary():
    sources = [
        os.path.join(SWIFT_DIR, "Models.swift"),
        os.path.join(SWIFT_DIR, "Render.swift"),
        os.path.join(SWIFT_DIR, "Muxer.swift"),
        os.path.join(SWIFT_DIR, "main.swift"),
    ]
    needs_build = not os.path.exists(RENDER_BIN)
    if not needs_build:
        bin_mtime = os.path.getmtime(RENDER_BIN)
        needs_build = any(os.path.getmtime(s) > bin_mtime for s in sources)
    if needs_build:
        print("Compiling Swift Morph Renderer...")
        cmd = [
            "swiftc", "-O", *sources, "-o", RENDER_BIN,
            "-framework", "AppKit", "-framework", "AVFoundation",
            "-framework", "CoreGraphics", "-framework", "CoreVideo", "-framework", "CoreMedia"
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            print(res.stderr, file=sys.stderr)
            sys.exit(1)
        print("Swift Morph Renderer ready.")


async def build_deck(args):
    deck_dir = os.path.dirname(os.path.abspath(args.deck))
    with open(args.deck) as f:
        deck = json.load(f)

    voice = resolve_voice(args.voice or deck.get("voice", "en-US-AndrewNeural"))
    rate = args.rate or deck.get("rate", "+5%")
    fps = args.fps or deck.get("fps", 30)
    aspect = args.aspect or deck.get("aspect", "16:9")
    width, height = (1920, 1080) if aspect == "16:9" else (1080, 1920)
    captions = (args.captions == "on") if args.captions else deck.get("captions", True)
    music = (args.music == "on") if args.music else deck.get("music", True)
    music_file = args.music_file or deck.get("musicFile")
    music_volume = args.music_volume if args.music_volume is not None else float(deck.get("musicVolume", 0.14 if music_file else 1.0))
    pron = deck.get("pronunciations")

    os.makedirs(CACHE_DIR, exist_ok=True)
    tts_cache = os.path.join(CACHE_DIR, "tts")
    whoosh_path = os.path.join(CACHE_DIR, "whoosh.wav")
    if not os.path.exists(whoosh_path):
        make_whoosh(whoosh_path)

    languages = deck.get("languages")  # optional list: [{"code":"en","label":"English","voice":"andrew","rate":"+5%"}, ...]
    multi_lang = isinstance(languages, list) and len(languages) > 1
    track_buckets = {lg["code"]: {"code": lg["code"], "label": lg.get("label", lg["code"]), "cues": []} for lg in languages} if multi_lang else {}

    print(f"Building '{deck['title']}' — {len(deck['keyframes'])} morph beats | {'MULTI-LANG: ' + ', '.join(lg['code'] for lg in languages) if multi_lang else 'voice=' + voice} | {width}x{height}@{fps}")

    global_t = 0.0
    resolved_kfs = []
    for idx, kf in enumerate(deck["keyframes"]):
        morph_dur = float(kf.get("morphDuration", 0.85))
        nar_lead = float(kf.get("narrationLead", 0.30 if idx == 0 else morph_dur * 0.45))
        tail = float(kf.get("tail", 0.45))

        if multi_lang:
            narrs = kf.get("narrations", {})
            max_nar_dur = 0.0
            primary_mp3, primary_dur, primary_words, primary_text = "", 0.0, [], ""
            for li, lg in enumerate(languages):
                code = lg["code"]
                l_voice = resolve_voice(lg.get("voice", voice))
                l_rate = lg.get("rate", rate)
                l_text = narrs.get(code, kf.get("narration", "")).strip()
                if l_text:
                    l_mp3, l_dur, l_words = await synthesize_cached(l_text, l_voice, l_rate, tts_cache, lg.get("pronunciations", pron))
                    await asyncio.sleep(0.25 if os.path.exists(l_mp3) else 1.0)
                else:
                    l_mp3, l_dur, l_words = "", 0.0, []
                max_nar_dur = max(max_nar_dur, l_dur)
                if l_mp3:
                    track_buckets[code]["cues"].append({"audioPath": l_mp3, "start": round(global_t + nar_lead, 3)})
                if li == 0:
                    primary_mp3, primary_dur, primary_words, primary_text = l_mp3, l_dur, l_words, l_text
            mp3_path, nar_dur, words, nar_text = primary_mp3, max_nar_dur if max_nar_dur > 0 else float(kf.get("hold", 2.0)), primary_words, primary_text
            nar_end_dur = primary_dur
        else:
            nar_text = kf.get("narration", "").strip()
            if nar_text:
                mp3_path, nar_dur, words = await synthesize_cached(nar_text, voice, rate, tts_cache, pron)
                await asyncio.sleep(0.35 if os.path.exists(mp3_path) else 1.2)
            else:
                mp3_path, nar_dur, words = "", float(kf.get("hold", 2.0)), []
            nar_end_dur = nar_dur

        dur = round(max(morph_dur + 0.6, nar_lead + nar_dur + tail), 3)
        nar_start = round(global_t + nar_lead, 3)
        nar_end = round(nar_start + nar_end_dur, 3)
        words_global = [
            {"word": w["word"], "start": round(nar_start + w["start"], 3), "end": round(nar_start + w["end"], 3)}
            for w in words
        ]
        cam = kf.get("camera", {"cx": width / 2, "cy": height / 2, "zoom": 1.0})
        objs = []
        for o in kf.get("objects", []):
            oc = dict(o)
            if oc.get("imagePath") and not os.path.isabs(oc["imagePath"]):
                oc["imagePath"] = os.path.normpath(os.path.join(deck_dir, oc["imagePath"]))
            objs.append(oc)
        resolved_kfs.append({
            "id": kf["id"],
            "tag": kf.get("tag"),
            "title": kf.get("title"),
            "narration": nar_text,
            "audioPath": mp3_path,
            "start": round(global_t, 3),
            "end": round(global_t + dur, 3),
            "duration": dur,
            "morphDuration": morph_dur,
            "narrationStart": nar_start,
            "narrationEnd": nar_end,
            "words": words_global,
            "camera": cam,
            "objects": objs,
            "arrows": kf.get("arrows", []),
            "packets": kf.get("packets", []),
        })
        print(f"  Beat {idx + 1:02d} [{kf['id']}]: {dur:.2f}s (morph={morph_dur:.2f}s, voice={nar_dur:.2f}s)")
        global_t += dur

    ambient_path = None
    if music_file:
        mf = music_file if os.path.isabs(music_file) else os.path.normpath(os.path.join(deck_dir, music_file))
        if os.path.exists(mf):
            ambient_path = mf
            print(f"Using custom background music: {mf} (volume={music_volume:.2f}, auto-loop + fade)")
        else:
            print(f"Warning: music file not found ({mf}), falling back to ambient synth pad.")
    if ambient_path is None and music:
        ambient_path = os.path.join(CACHE_DIR, f"ambient_{int(global_t)}.wav")
        if not os.path.exists(ambient_path):
            print("Synthesizing subtle dark-tech ambient bed...")
            make_ambient_pad(ambient_path, global_t)

    resolved = {
        "title": deck["title"],
        "width": width,
        "height": height,
        "fps": fps,
        "bgColor": deck.get("bgColor", "#0B1020"),
        "bgAccentA": deck.get("bgAccentA", "#38BDF8"),
        "bgAccentB": deck.get("bgAccentB", "#A78BFA"),
        "captions": captions,
        "whooshPath": whoosh_path,
        "ambientPath": ambient_path,
        "musicVolume": round(music_volume, 3),
        "totalDuration": round(global_t, 3),
        "keyframes": resolved_kfs,
        "audioTracks": [track_buckets[lg["code"]] for lg in languages] if multi_lang else None,
    }

    stem = os.path.splitext(os.path.basename(args.deck))[0]
    os.makedirs(os.path.join(ROOT, "output"), exist_ok=True)
    resolved_json = os.path.join(CACHE_DIR, f"{stem}_resolved.json")
    with open(resolved_json, "w") as f:
        json.dump(resolved, f, indent=2)

    if args.pptx:
        pptx_out = args.pptx if isinstance(args.pptx, str) else os.path.join(ROOT, "output", f"{stem}.pptx")
        export_deck_to_pptx(resolved, pptx_out)

    ensure_swift_binary()
    out_mp4 = args.out or os.path.join(ROOT, "output", f"{stem}.mp4")
    snap_dir = args.snapshots or os.path.join(CACHE_DIR, f"{stem}_snaps")
    res = subprocess.run([RENDER_BIN, resolved_json, out_mp4, snap_dir])
    if res.returncode != 0:
        sys.exit(res.returncode)
    if multi_lang:
        n_tagged = tag_audio_alternate_group(out_mp4, group_id=1)
        print(f"Selectable audio alternate_group=1 tagged on {n_tagged} tracks (QuickTime / VLC / Safari ready)")
    print(f"\nTotal duration: {global_t:.2f}s ({global_t / 60:.2f} min)")
    print(f"MP4: {out_mp4}")


def main():
    p = argparse.ArgumentParser(description="Morph Video Studio — JSON → smooth Morph MP4 & PowerPoint PPTX")
    sub = p.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build", help="Render a deck JSON into an MP4 (and optional Morph .pptx)")
    b.add_argument("deck", help="Path to deck JSON file")
    b.add_argument("--out", help="Output MP4 path")
    b.add_argument("--pptx", nargs="?", const=True, help="Also export editable Morph-enabled .pptx")
    b.add_argument("--voice", help="edge-tts neural voice (e.g. en-US-AndrewNeural, en-US-BrianNeural, en-IN-PrabhatNeural)")
    b.add_argument("--rate", help="Speech rate (e.g. +5%%, +0%%, -3%%)")
    b.add_argument("--aspect", choices=["16:9", "9:16"], help="Video aspect ratio")
    b.add_argument("--fps", type=int, help="Frames per second (default 30)")
    b.add_argument("--captions", choices=["on", "off"], help="Word-by-word karaoke captions")
    b.add_argument("--music", choices=["on", "off"], help="Subtle ambient dark-tech synth bed")
    b.add_argument("--music-file", help="Custom background music MP3/M4A/WAV (auto-loops & fades)")
    b.add_argument("--music-volume", type=float, help="Music volume 0.0–1.0 (default 0.14 for custom file)")
    b.add_argument("--snapshots", help="Directory to save QA frame PNGs")

    sub.add_parser("voices", help="List built-in English & Hindi/Hinglish voice preset aliases")

    args = p.parse_args()
    if args.cmd == "voices":
        print("Built-in voice presets (pass alias or any full edge-tts voice name to --voice):\n")
        for alias, (full, desc) in VOICE_PRESETS.items():
            print(f"  {alias:<13} {full:<32} {desc}")
        return
    if args.cmd == "build":
        asyncio.run(build_deck(args))


if __name__ == "__main__":
    main()
