"""Export any Morph Studio JSON deck to an editable PowerPoint .pptx with real Morph transitions."""
from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import PP_ALIGN
from pptx.oxml import parse_xml
from pptx.util import Inches, Pt


def _rgb(hex_str: str | None, fallback=(241, 245, 249)) -> RGBColor:
    if not hex_str:
        return RGBColor(*fallback)
    s = hex_str.lstrip("#")
    if len(s) >= 6:
        try:
            return RGBColor(int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
        except ValueError:
            pass
    return RGBColor(*fallback)


def _apply_morph_transition(slide, dur_ms: int = 800):
    """Inject OOXML PowerPoint Morph transition (p159:morph) so PowerPoint animates matching !!id shapes."""
    xml = f"""
    <mc:AlternateContent xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"
                         xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
      <mc:Choice xmlns:p159="http://schemas.microsoft.com/office/powerpoint/2015/09/main" Requires="p159">
        <p:transition spd="med" p159:dur="{dur_ms}" advClick="1">
          <p159:morph option="byObject"/>
        </p:transition>
      </mc:Choice>
      <mc:Fallback>
        <p:transition spd="med"><p:fade/></p:transition>
      </mc:Fallback>
    </mc:AlternateContent>
    """
    slide._element.append(parse_xml(xml))


def _set_shape_name(shape, morph_id: str):
    """Prefix shape names with '!!' so PowerPoint Morph matches shapes across slides by name."""
    shape.name = f"!!{morph_id}"


def export_deck_to_pptx(resolved_deck: dict, out_pptx: str):
    prs = Presentation()
    w_px = resolved_deck.get("width", 1920)
    h_px = resolved_deck.get("height", 1080)
    # 13.333 in x 7.5 in for 16:9 (144 px per inch)
    prs.slide_width = Inches(13.333 if w_px >= h_px else 7.5)
    prs.slide_height = Inches(7.5 if w_px >= h_px else 13.333)
    sx = prs.slide_width / w_px
    sy = prs.slide_height / h_px
    blank = prs.slide_layouts[6]
    bg_col = _rgb(resolved_deck.get("bgColor"), (11, 16, 32))

    for kf_idx, kf in enumerate(resolved_deck["keyframes"]):
        slide = prs.slides.add_slide(blank)
        fill = slide.background.fill
        fill.solid()
        fill.fore_color.rgb = bg_col

        if kf_idx > 0:
            _apply_morph_transition(slide, int(kf.get("morphDuration", 0.85) * 1000))

        # Put narration into Speaker Notes so creator can record/sync directly in PowerPoint too!
        if kf.get("narration"):
            slide.notes_slide.notes_text_frame.text = kf["narration"]

        # Header tag + title
        if kf.get("tag"):
            hdr = slide.shapes.add_textbox(Inches(0.35), Inches(0.22), Inches(10), Inches(0.45))
            tf = hdr.text_frame
            p = tf.paragraphs[0]
            p.text = f"{kf['tag']}   {kf.get('title', '')}"
            p.font.size = Pt(16)
            p.font.bold = True
            p.font.color.rgb = _rgb("#38BDF8")

        for obj in sorted(kf.get("objects", []), key=lambda o: o.get("zIndex", 0)):
            left = int(obj["x"] * sx)
            top = int(obj["y"] * sy)
            width = max(1, int(obj["w"] * sx))
            height = max(1, int(obj["h"] * sy))
            kind = obj.get("kind", "box")

            if kind == "image" and obj.get("imagePath"):
                import os
                ip = obj["imagePath"]
                if os.path.exists(ip) and ip.lower().endswith((".png", ".jpg", ".jpeg", ".gif", ".bmp")):
                    shp = slide.shapes.add_picture(ip, left, top, width=width, height=height)
                    _set_shape_name(shp, obj["id"])
                    continue

            if kind == "text":
                shp = slide.shapes.add_textbox(left, top, width, height)
            elif kind == "pill":
                shp = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, left, top, width, height)
                shp.adjustments[0] = 0.5
            else:
                shp = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, left, top, width, height)
                shp.adjustments[0] = 0.08

            _set_shape_name(shp, obj["id"])

            if kind != "text":
                f_hex = obj.get("fill")
                if f_hex and f_hex != "transparent" and f_hex != "none":
                    shp.fill.solid()
                    shp.fill.fore_color.rgb = _rgb(f_hex, (22, 30, 55))
                else:
                    shp.fill.background()

                s_hex = obj.get("stroke")
                if s_hex and s_hex != "transparent" and s_hex != "none":
                    shp.line.color.rgb = _rgb(s_hex)
                    shp.line.width = Pt(obj.get("strokeWidth", 1.8) * 0.75)
                else:
                    shp.line.fill.background()

            tf = shp.text_frame
            tf.word_wrap = True
            align = {"left": PP_ALIGN.LEFT, "right": PP_ALIGN.RIGHT}.get(obj.get("align", "center"), PP_ALIGN.CENTER)

            if kind == "code":
                p0 = tf.paragraphs[0]
                p0.text = obj.get("text", "code")
                p0.font.name = "Menlo"
                p0.font.size = Pt(11)
                p0.font.bold = True
                p0.font.color.rgb = _rgb("#94A3B8")
                for line in obj.get("lines", []):
                    p = tf.add_paragraph()
                    p.text = line
                    p.font.name = "Menlo"
                    p.font.size = Pt(max(9, obj.get("fontSize", 17) * 0.62))
                    p.font.color.rgb = _rgb("#F1F5F9")
            elif obj.get("text"):
                p = tf.paragraphs[0]
                p.alignment = align
                p.text = obj["text"]
                p.font.name = "Menlo" if obj.get("fontStyle") == "mono" else "Helvetica Neue"
                p.font.size = Pt(max(10, obj.get("fontSize", 22) * 0.68))
                p.font.bold = bool(obj.get("bold", True))
                p.font.color.rgb = _rgb(obj.get("textColor"), (241, 245, 249))
                if obj.get("subtext"):
                    ps = tf.add_paragraph()
                    ps.alignment = align
                    ps.text = obj["subtext"]
                    ps.font.name = "Menlo" if obj.get("fontStyle") == "mono" else "Helvetica Neue"
                    ps.font.size = Pt(max(9, obj.get("fontSize", 22) * 0.48))
                    ps.font.color.rgb = _rgb("#CBD5E1")

    prs.save(out_pptx)
    print(f"PPTX (Morph-enabled with !!id matching) saved: {out_pptx}")
