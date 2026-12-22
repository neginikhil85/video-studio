"""Auto-layout helpers for authoring clean, zero-overlap Morph Studio decks quickly."""


def row(items: list[dict], y: float, h: float, x_start: float = 90, total_w: float = 1740, gap: float = 36) -> list[dict]:
    """Place N objects evenly in a horizontal row."""
    n = len(items)
    if n == 0:
        return []
    w = (total_w - gap * (n - 1)) / n
    out = []
    for i, item in enumerate(items):
        o = dict(item)
        o.update({"x": round(x_start + i * (w + gap), 1), "y": y, "w": round(w, 1), "h": h})
        out.append(o)
    return out


def column(items: list[dict], x: float, w: float, y_start: float = 175, total_h: float = 650, gap: float = 28) -> list[dict]:
    """Place N objects evenly in a vertical column."""
    n = len(items)
    if n == 0:
        return []
    h = (total_h - gap * (n - 1)) / n
    out = []
    for i, item in enumerate(items):
        o = dict(item)
        o.update({"x": x, "y": round(y_start + i * (h + gap), 1), "w": w, "h": round(h, 1)})
        out.append(o)
    return out


def grid(items: list[dict], cols: int, x_start: float = 90, y_start: float = 175, total_w: float = 1740, total_h: float = 640, gap_x: float = 36, gap_y: float = 32) -> list[dict]:
    """Place N objects in an evenly spaced rows×cols grid."""
    n = len(items)
    if n == 0 or cols < 1:
        return []
    rows = (n + cols - 1) // cols
    cw = (total_w - gap_x * (cols - 1)) / cols
    ch = (total_h - gap_y * (rows - 1)) / rows
    out = []
    for i, item in enumerate(items):
        r, c = divmod(i, cols)
        o = dict(item)
        o.update({
            "x": round(x_start + c * (cw + gap_x), 1),
            "y": round(y_start + r * (ch + gap_y), 1),
            "w": round(cw, 1),
            "h": round(ch, 1),
        })
        out.append(o)
    return out


def two_col(left: dict, right: dict, y: float = 175, h: float = 460, x_start: float = 95, total_w: float = 1730, gap: float = 60) -> list[dict]:
    """Place two side-by-side cards or code windows with balanced spacing."""
    return row([left, right], y=y, h=h, x_start=x_start, total_w=total_w, gap=gap)
