"""Standard ISO BMFF helper: set tkhd alternate_group=1 on all audio tracks for universal player selection."""
import struct


def _find_boxes(buf: bytes, start: int, end: int):
    pos = start
    while pos + 8 <= end:
        sz, typ = struct.unpack(">I4s", buf[pos:pos + 8])
        hdr = 8
        if sz == 1:
            if pos + 16 > end:
                break
            sz = struct.unpack(">Q", buf[pos + 8:pos + 16])[0]
            hdr = 16
        elif sz == 0:
            sz = end - pos
        if sz < hdr or pos + sz > end:
            break
        yield typ, pos, pos + hdr, pos + sz
        pos += sz


def tag_audio_alternate_group(mp4_path: str, group_id: int = 1) -> int:
    """Marks every 'soun' track in an MP4 with the same tkhd alternate_group ID so QuickTime/VLC/Safari show a language picker."""
    with open(mp4_path, "rb") as f:
        data = bytearray(f.read())

    patched = 0
    for typ, _, cstart, cend in _find_boxes(data, 0, len(data)):
        if typ != b"moov":
            continue
        for ttyp, _, tstart, tend in _find_boxes(data, cstart, cend):
            if ttyp != b"trak":
                continue
            tkhd_ag_off = None
            is_audio = False
            for styp, _, sstart, send in _find_boxes(data, tstart, tend):
                if styp == b"tkhd":
                    ver = data[sstart]
                    # ISO BMFF tkhd: ver/flags(4)+times(8)+id(4)+res(4)+dur(4)+res(8)+layer(2) = 34 (ver 0) / 46 (ver 1)
                    tkhd_ag_off = sstart + (34 if ver == 0 else 46)
                elif styp == b"mdia":
                    for mtyp, _, mstart, mend in _find_boxes(data, sstart, send):
                        if mtyp == b"hdlr" and mend >= mstart + 12:
                            if data[mstart + 8:mstart + 12] == b"soun":
                                is_audio = True
            if is_audio and tkhd_ag_off is not None and tkhd_ag_off + 2 <= len(data):
                struct.pack_into(">H", data, tkhd_ag_off, group_id)
                patched += 1

    if patched > 1:
        with open(mp4_path, "wb") as f:
            f.write(data)
    return patched
