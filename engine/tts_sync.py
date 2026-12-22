import asyncio
import hashlib
import json
import math
import os
import random
import re
import struct
import subprocess
import wave
import edge_tts

DEFAULT_TTS_REPLACEMENTS = {
    "@Contended": "at Contended",
    "x86-64": "x 86 64",
    "ARM64": "ARM 64",
    "stlr": "store release",
    "ldar": "load acquire",
    "lock addl": "lock add L",
    "JEP 491": "JEP 4 91",
    "FrameExchanger": "Frame Exchanger",
    "hasNewFrame": "has New Frame",
    "storeFrame": "store Frame",
    "takeFrame": "take Frame",
    "framesStoredCount": "frames Stored Count",
    "monitorenter": "monitor enter",
    "monitorexit": "monitor exit",
    "EntrySet": "Entry Set",
    "ObjectMonitor": "Object Monitor",
    "AtomicInteger": "Atomic Integer",
    "javac": "java C",
    "MESI": "messy",
}


def get_audio_duration(path: str) -> float:
    out = subprocess.check_output(["afinfo", path], text=True, stderr=subprocess.STDOUT)
    m = re.search(r"estimated duration:\s*([0-9.]+)\s*sec", out)
    if m:
        return float(m.group(1))
    m = re.search(r"duration:\s*([0-9.]+)", out)
    return float(m.group(1)) if m else 2.5


def format_for_tts(text: str, extra_map: dict | None = None) -> str:
    s = text
    table = dict(DEFAULT_TTS_REPLACEMENTS)
    if extra_map:
        table.update(extra_map)
    for k, v in table.items():
        s = s.replace(k, v)
    return s


def align_words(display_text: str, raw_words: list[dict], dur: float) -> list[dict]:
    tokens = display_text.split()
    if not tokens:
        return []
    if not raw_words:
        step = dur / len(tokens)
        return [{"word": t, "start": round(i * step, 3), "end": round((i + 1) * step, 3)} for i, t in enumerate(tokens)]
    n_d, n_r = len(tokens), len(raw_words)
    out = []
    for i, tok in enumerate(tokens):
        rs = min(n_r - 1, int(i * n_r / n_d))
        re_ = min(n_r - 1, max(rs, int((i + 1) * n_r / n_d) - 1))
        st = raw_words[rs]["start"]
        en = max(st + 0.08, raw_words[re_]["end"])
        out.append({"word": tok, "start": round(st, 3), "end": round(en, 3)})
    return out


async def synthesize_cached(
    text: str, voice: str, rate: str, cache_dir: str, extra_map: dict | None = None
) -> tuple[str, float, list[dict]]:
    os.makedirs(cache_dir, exist_ok=True)
    spoken = format_for_tts(text, extra_map)
    key = hashlib.sha256(f"{voice}|{rate}|{spoken}|{text}".encode()).hexdigest()[:18]
    mp3_path = os.path.join(cache_dir, f"{key}.mp3")
    meta_path = os.path.join(cache_dir, f"{key}.json")

    if os.path.exists(mp3_path) and os.path.exists(meta_path):
        with open(meta_path) as f:
            meta = json.load(f)
        return mp3_path, meta["duration"], meta["words"]

    for attempt in range(4):
        try:
            comm = edge_tts.Communicate(spoken, voice, rate=rate, boundary="WordBoundary")
            audio_buf = bytearray()
            raw_words = []
            async for ch in comm.stream():
                if ch["type"] == "audio":
                    audio_buf.extend(ch["data"])
                elif ch["type"] == "WordBoundary":
                    st = ch["offset"] / 10_000_000.0
                    raw_words.append({"text": ch["text"], "start": st, "end": st + ch["duration"] / 10_000_000.0})
            if len(audio_buf) < 800:
                raise RuntimeError("Empty audio returned")
            with open(mp3_path, "wb") as f:
                f.write(audio_buf)
            dur = get_audio_duration(mp3_path)
            words = align_words(text, raw_words, dur)
            with open(meta_path, "w") as f:
                json.dump({"duration": dur, "words": words}, f)
            return mp3_path, dur, words
        except Exception as e:
            if attempt == 3:
                raise
            print(f"  TTS retry {attempt + 1}: {str(e)[:80]}")
            await asyncio.sleep(2.0 + attempt * 1.5)
    raise RuntimeError("TTS failed")


def make_whoosh(path: str, dur: float = 0.34):
    sr = 44100
    n = int(sr * dur)
    rng = random.Random(17)
    lp = 0.0
    with wave.open(path, "w") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
        buf = bytearray()
        for i in range(n):
            t = i / sr; u = t / dur
            env = math.sin(math.pi * u) ** 1.6
            raw = rng.uniform(-1.0, 1.0)
            lp += (0.03 + 0.16 * math.sin(math.pi * u)) * (raw - lp)
            ping = math.sin(2 * math.pi * (340.0 + 120.0 * u) * t) * math.exp(-t * 9.0)
            val = (0.042 * lp + 0.028 * ping) * env
            buf.extend(struct.pack("<h", max(-32767, min(32767, int(val * 32767)))))
        w.writeframes(bytes(buf))


def make_ambient_pad(path: str, total_dur: float):
    sr = 22050
    n = int(sr * (total_dur + 1.0))
    chords = [
        (65.41, 98.00, 146.83, 155.56, 233.08),
        (51.91, 77.78, 130.81, 155.56, 196.00),
        (58.27, 87.31, 130.81, 174.61, 220.00),
        (49.00, 73.42, 116.54, 146.83, 196.00),
    ]
    chord_len = 8.0
    with wave.open(path, "w") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
        buf = bytearray()
        for i in range(n):
            t = i / sr
            ci = int(t // chord_len) % len(chords)
            ni = (ci + 1) % len(chords)
            pos = (t % chord_len) / chord_len
            blend = 0.0
            if pos > 0.82:
                u = (pos - 0.82) / 0.18
                blend = u * u * (3 - 2 * u)
            v = 0.0
            for f1, f2 in zip(chords[ci], chords[ni]):
                freq = f1 if blend == 0.0 else (f1 * (1 - blend) + f2 * blend)
                v += math.sin(2 * math.pi * (freq * 0.997) * t) + 0.6 * math.sin(2 * math.pi * (freq * 1.003) * t)
            v /= 8.0
            lfo = 0.80 + 0.20 * math.sin(2 * math.pi * 0.17 * t)
            beat = math.exp(-((t * 1.5) % 1.0) * 6.0)
            env = min(1.0, t / 1.4) * min(1.0, max(0.0, (total_dur - t) / 2.4))
            sample = 0.032 * env * (v * lfo + 0.14 * beat * math.sin(2 * math.pi * 55.0 * t))
            buf.extend(struct.pack("<h", max(-32767, min(32767, int(sample * 32767)))))
        w.writeframes(bytes(buf))
