#!/usr/bin/env python3
"""Generate a minimal EDID 1.4 for a virtual monitor (no dependencies).

The timing uses VESA CVT reduced blanking (v1), which any GPU accepts, and the
EDID declares an HDMI digital input with a single preferred mode.

Usage:
    make-edid.py WIDTH HEIGHT [REFRESH] [-o FILE] [--name NAME] [--size-mm W H]
    make-edid.py 2560 1600 -o tablet-2560x1600.bin
    make-edid.py --check FILE        decode and verify an existing EDID
"""
import argparse
import math
import struct
import sys

# CVT reduced blanking v1 constants (VESA CVT 1.2).
RB_H_BLANK = 160
RB_H_SYNC = 32
RB_H_FRONT = 48
RB_V_FRONT = 3
RB_MIN_V_BLANK_US = 460.0
RB_MIN_V_BACK = 6
CLOCK_STEP_MHZ = 0.25


def cvt_vsync_lines(width, height):
    """CVT encodes the aspect ratio in the vertical sync width."""
    for (aw, ah), lines in {(4, 3): 4, (16, 9): 5, (16, 10): 6, (5, 4): 7, (15, 9): 7}.items():
        if width * ah == height * aw:
            return lines
    return 10


def cvt_rb(width, height, refresh):
    """Return the timing of a CVT reduced-blanking mode."""
    v_sync = cvt_vsync_lines(width, height)
    h_period_us = (1_000_000.0 / refresh - RB_MIN_V_BLANK_US) / height
    vbi_lines = math.floor(RB_MIN_V_BLANK_US / h_period_us) + 1
    vbi_lines = max(vbi_lines, RB_V_FRONT + v_sync + RB_MIN_V_BACK)
    v_total = height + vbi_lines
    h_total = width + RB_H_BLANK
    pixel_clock_mhz = CLOCK_STEP_MHZ * math.floor(
        refresh * v_total * h_total / 1_000_000 / CLOCK_STEP_MHZ
    )
    return {
        "pixel_clock_khz": round(pixel_clock_mhz * 1000),
        "h_active": width, "h_blank": RB_H_BLANK, "h_front": RB_H_FRONT, "h_sync": RB_H_SYNC,
        "v_active": height, "v_blank": vbi_lines, "v_front": RB_V_FRONT, "v_sync": v_sync,
        "h_total": h_total, "v_total": v_total,
        "refresh": pixel_clock_mhz * 1_000_000 / (h_total * v_total),
    }


def detailed_timing(t, width_mm, height_mm):
    """18-byte detailed timing descriptor. CVT-RB: +hsync, -vsync."""
    d = bytearray(18)
    struct.pack_into("<H", d, 0, t["pixel_clock_khz"] // 10)
    d[2] = t["h_active"] & 0xFF
    d[3] = t["h_blank"] & 0xFF
    d[4] = ((t["h_active"] >> 8) << 4) | (t["h_blank"] >> 8)
    d[5] = t["v_active"] & 0xFF
    d[6] = t["v_blank"] & 0xFF
    d[7] = ((t["v_active"] >> 8) << 4) | (t["v_blank"] >> 8)
    d[8] = t["h_front"] & 0xFF
    d[9] = t["h_sync"] & 0xFF
    d[10] = ((t["v_front"] & 0xF) << 4) | (t["v_sync"] & 0xF)
    d[11] = (((t["h_front"] >> 8) & 3) << 6) | (((t["h_sync"] >> 8) & 3) << 4) \
        | (((t["v_front"] >> 4) & 3) << 2) | ((t["v_sync"] >> 4) & 3)
    d[12] = width_mm & 0xFF
    d[13] = height_mm & 0xFF
    d[14] = ((width_mm >> 8) << 4) | (height_mm >> 8)
    d[17] = 0x18 | 0x02  # digital separate sync, hsync positive, vsync negative
    return bytes(d)


def text_descriptor(tag, text):
    body = text.encode("ascii")[:13]
    if len(body) < 13:
        body += b"\n" + b" " * (12 - len(body))
    return bytes([0, 0, 0, tag, 0]) + body


def range_descriptor(t):
    h_khz = t["pixel_clock_khz"] / t["h_total"]
    return bytes([
        0, 0, 0, 0xFD, 0,
        max(1, math.floor(t["refresh"]) - 10), math.ceil(t["refresh"]) + 1,  # V Hz
        max(1, math.floor(h_khz) - 10), math.ceil(h_khz) + 1,              # H kHz
        math.ceil(t["pixel_clock_khz"] / 10_000),                          # max clock, 10 MHz
        0x01,  # range limits only, no GTF/CVT formula
    ]) + b"\n" + b" " * 6


def make_edid(width, height, refresh, name, width_mm, height_mm):
    t = cvt_rb(width, height, refresh)
    if t["pixel_clock_khz"] // 10 > 0xFFFF:
        sys.exit("pixel clock too high for a detailed timing descriptor")
    e = bytearray(128)
    e[0:8] = b"\x00\xff\xff\xff\xff\xff\xff\x00"
    vendor = "LNX"  # the ID the kernel's own generated EDIDs used
    struct.pack_into(">H", e, 8, sum((ord(c) - 64) << s for c, s in zip(vendor, (10, 5, 0))))
    struct.pack_into("<H", e, 10, 0x0001)  # product code
    e[17] = 2026 - 1990                    # model year
    e[18], e[19] = 1, 4                    # EDID 1.4
    e[20] = 0x80 | 0x20 | 0x02             # digital, 8 bits per color, HDMI-a
    e[21] = round(width_mm / 10)           # cm
    e[22] = round(height_mm / 10)
    e[23] = 120                            # gamma 2.2
    e[24] = 0x06                           # sRGB default, preferred timing is native
    e[25:35] = bytes.fromhex("ee91a3544c99260f5054")  # sRGB chromaticity
    e[38:54] = b"\x01" * 16                # no standard timings
    e[54:72] = detailed_timing(t, width_mm, height_mm)
    e[72:90] = range_descriptor(t)
    e[90:108] = text_descriptor(0xFC, name)
    e[108:126] = bytes([0, 0, 0, 0x10, 0]) + bytes(13)  # dummy descriptor
    e[126] = 0                             # no extension blocks
    e[127] = (-sum(e[:127])) & 0xFF
    return bytes(e), t


def decode(edid):
    """Decode the fields this script writes, verifying header and checksum."""
    if len(edid) < 128 or edid[:8] != b"\x00\xff\xff\xff\xff\xff\xff\x00":
        raise ValueError("not an EDID (bad header)")
    if sum(edid[:128]) & 0xFF:
        raise ValueError("bad checksum")
    d = edid[54:72]
    pclk_khz = struct.unpack_from("<H", d, 0)[0] * 10
    h_active = d[2] | ((d[4] >> 4) << 8)
    h_blank = d[3] | ((d[4] & 0xF) << 8)
    v_active = d[5] | ((d[7] >> 4) << 8)
    v_blank = d[6] | ((d[7] & 0xF) << 8)
    name = ""
    for off in range(72, 126, 18):
        if edid[off:off + 3] == b"\x00\x00\x00" and edid[off + 3] == 0xFC:
            name = edid[off + 5:off + 18].split(b"\n")[0].decode("ascii").strip()
    return {
        "version": f"{edid[18]}.{edid[19]}",
        "mode": f"{h_active}x{v_active}",
        "refresh_hz": round(pclk_khz * 1000 / ((h_active + h_blank) * (v_active + v_blank)), 3),
        "pixel_clock_mhz": pclk_khz / 1000,
        "totals": f"{h_active + h_blank}x{v_active + v_blank}",
        "name": name,
    }


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("width", type=int, nargs="?")
    p.add_argument("height", type=int, nargs="?")
    p.add_argument("refresh", type=float, nargs="?", default=60.0)
    p.add_argument("-o", "--output", help="output file (default: edid-WIDTHxHEIGHT.bin)")
    p.add_argument("--name", default="Tablet", help="monitor name, up to 13 characters")
    p.add_argument("--size-mm", nargs=2, type=int, metavar=("W", "H"),
                   help="physical size in mm (default: 267 x 167, a 12.4-inch 16:10 screen)")
    p.add_argument("--check", metavar="FILE", help="decode and verify an existing EDID")
    a = p.parse_args()

    if a.check:
        with open(a.check, "rb") as f:
            for k, v in decode(f.read()).items():
                print(f"{k:16} {v}")
        return
    if not (a.width and a.height):
        p.error("WIDTH and HEIGHT are required")

    width_mm, height_mm = a.size_mm or (267, 167)
    edid, t = make_edid(a.width, a.height, a.refresh, a.name, width_mm, height_mm)
    out = a.output or f"edid-{a.width}x{a.height}.bin"
    with open(out, "wb") as f:
        f.write(edid)
    print(f"{out}: {a.width}x{a.height} @ {t['refresh']:.3f} Hz, "
          f"{t['pixel_clock_khz'] / 1000:.2f} MHz, total {t['h_total']}x{t['v_total']} (CVT-RB)")


if __name__ == "__main__":
    main()
