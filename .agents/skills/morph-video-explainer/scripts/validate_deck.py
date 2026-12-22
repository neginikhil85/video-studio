#!/usr/bin/env python3
"""Pre-render validator for Morph Video Studio decks.
Checks safe HUD/caption bounds, object overlaps, code-window clipping against
Render.swift's exact metrics, and accidental internal/source reference leaks.
"""
import argparse
import json
import sys

DEFAULT_BANNED = [
    "draw.io",
    "drawio",
    "draw dot",
    "design-problems",
    "org.learning",
    "/users/",
]


def validate_deck(deck_path: str, allow_refs: bool = False) -> list[str]:
    with open(deck_path, encoding="utf-8") as f:
        deck = json.load(f)

    aspect = deck.get("aspect", "16:9")
    if aspect == "16:9":
        min_x, max_x, min_y, max_y = 40, 1880, 105, 865
    else:
        min_x, max_x, min_y, max_y = 30, 1050, 120, 1650

    issues: list[str] = []

    if not allow_refs:
        raw = json.dumps(deck).lower()
        for token in DEFAULT_BANNED:
            if token in raw:
                issues.append(f"REF_LEAK: found banned token '{token}' (pass --allow-refs if intentional)")

    for kf in deck.get("keyframes", []):
        kid = kf.get("id", "?")
        objs = kf.get("objects", [])

        for o in objs:
            oid = o.get("id", "?")
            x, y, w, h = o["x"], o["y"], o["w"], o["h"]
            if x < min_x or x + w > max_x or y < min_y or y + h > max_y:
                issues.append(
                    f"BOUNDS {kid}/{oid}: rect=({x},{y},{w},{h}) outside "
                    f"x:[{min_x},{max_x}] y:[{min_y},{max_y}]"
                )

            if o.get("kind") == "code":
                lines = o.get("lines") or []
                fs = float(o.get("fontSize", 17))
                need_h = 50 + len(lines) * fs * 1.62
                max_len = max((len(line) for line in lines), default=0)
                est_w = 36 + max_len * fs * 0.62
                if need_h > h:
                    issues.append(
                        f"CODE_CLIP_Y {kid}/{oid}: {len(lines)}L @ {fs}px needs h>={need_h:.0f}, got {h}"
                    )
                if est_w > w:
                    issues.append(
                        f"CODE_CLIP_X {kid}/{oid}: max {max_len}ch @ {fs}px needs w>={est_w:.0f}, got {w}"
                    )

        for i in range(len(objs)):
            for j in range(i + 1, len(objs)):
                a, b = objs[i], objs[j]
                ix = min(a["x"] + a["w"], b["x"] + b["w"]) - max(a["x"], b["x"])
                iy = min(a["y"] + a["h"], b["y"] + b["h"]) - max(a["y"], b["y"])
                if ix > 0 and iy > 0:
                    issues.append(
                        f"OVERLAP {kid}: {a.get('id','?')} <-> {b.get('id','?')} ({ix:.0f}x{iy:.0f}px)"
                    )

    return issues


def main() -> None:
    parser = argparse.ArgumentParser(description="Validate a Morph Video Studio JSON deck.")
    parser.add_argument("deck", help="Path to deck JSON file")
    parser.add_argument(
        "--allow-refs",
        action="store_true",
        help="Allow draw.io / local path / repo references in the deck",
    )
    args = parser.parse_args()

    issues = validate_deck(args.deck, allow_refs=args.allow_refs)
    with open(args.deck, encoding="utf-8") as f:
        deck = json.load(f)

    kfs = deck.get("keyframes", [])
    words = sum(len(k.get("narration", "").split()) for k in kfs)
    print(f"Deck: {args.deck} | {len(kfs)} beats | {words} words (~{words / 158:.1f} min @ +5%)")
    print(f"Voice: {deck.get('voice', 'default')} | Aspect: {deck.get('aspect', '16:9')}")

    if issues:
        print(f"\nFOUND {len(issues)} ISSUE(S):")
        for issue in issues:
            print(f"  - {issue}")
        sys.exit(1)

    print("PASS: zero bounds, overlap, code-clip, or reference-leak issues.")


if __name__ == "__main__":
    main()
