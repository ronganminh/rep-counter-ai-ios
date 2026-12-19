"""Render numbered contact sheets (bottom + top frame per rep) for PM
ground-truth confirmation. Offline QA tool, not app code.

Usage: contact_sheet.py VIDEO REPS.json OUT_PREFIX [--per-page 25] [--cols 5]
"""
import argparse
import datetime as dt
import json
import os

import cv2
from PIL import Image, ImageDraw, ImageFont

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FONT_B = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"


def font(size, bold=False):
    try:
        return ImageFont.truetype(FONT_B if bold else FONT, size)
    except OSError:
        return ImageFont.load_default()


def grab(cap, t_s, height):
    # seek by timestamp: frame-index seeking is wrong on variable-frame-rate
    # recordings (pushup-rest-regression averages 56.6 fps, nominal 60).
    cap.set(cv2.CAP_PROP_POS_MSEC, t_s * 1000.0)
    ok, fr = cap.read()
    if not ok:
        return Image.new("RGB", (int(height * 9 / 16), height), "gray")
    h, w = fr.shape[:2]
    s = height / h
    fr = cv2.resize(fr, (int(w * s), height))
    return Image.fromarray(cv2.cvtColor(fr, cv2.COLOR_BGR2RGB))


def fmt(t):
    m, s = divmod(t, 60)
    return f"{int(m):02d}:{s:05.2f}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("video")
    ap.add_argument("reps")
    ap.add_argument("out_prefix")
    ap.add_argument("--per-page", type=int, default=25)
    ap.add_argument("--cols", type=int, default=5)
    ap.add_argument("--height", type=int, default=300)
    ap.add_argument("--title", default="")
    args = ap.parse_args()

    R = json.load(open(args.reps))
    reps = R["reps"]
    cap = cv2.VideoCapture(args.video)
    total = len(reps)
    pages = max(1, (total + args.per_page - 1) // args.per_page)
    f_small, f_big, f_lbl = font(15), font(26, True), font(18, True)
    gap, pad = 6, 14
    label_h = 64
    header_h = 70
    for p in range(pages):
        chunk = reps[p * args.per_page:(p + 1) * args.per_page]
        # measure a frame to get width
        first = grab(cap, chunk[0]["bottom_t"], args.height)
        fw = first.width
        cell_w = 2 * fw + gap
        cell_h = args.height + label_h
        rows = (len(chunk) + args.cols - 1) // args.cols
        W = pad * 2 + args.cols * cell_w + (args.cols - 1) * pad
        H = header_h + pad + rows * (cell_h + pad)
        sheet = Image.new("RGB", (W, H), "white")
        dr = ImageDraw.Draw(sheet)
        title = args.title or os.path.basename(args.video)
        kept = sum(1 for r in reps if not r.get("qa_exclude"))
        dr.text((pad, 10), f"{title}  —  máy phát hiện {total}, QA giữ {kept} rep (trang {p + 1}/{pages})",
                fill="black", font=f_big)
        dr.text((pad, 44),
                f"Mỗi ô: trái = ĐÁY (bottom), phải = ĐỈNH (top). Thời gian mm:ss.ss. "
                f"Tín hiệu: {R['signal']}; ngưỡng {R['thresholds']}. "
                f"Tạo {dt.date.today().isoformat()}", fill=(80, 80, 80), font=f_small)
        for k, r in enumerate(chunk):
            row, col = divmod(k, args.cols)
            x = pad + col * (cell_w + pad)
            y = header_h + pad + row * (cell_h + pad)
            b = grab(cap, r["bottom_t"], args.height)
            t = grab(cap, r["top_t"], args.height)
            sheet.paste(b, (x, y))
            sheet.paste(t, (x + fw + gap, y))
            # frame badges
            dr.rectangle([x, y, x + 70, y + 26], fill=(200, 30, 30))
            dr.text((x + 6, y + 4), "ĐÁY", fill="white", font=f_lbl)
            dr.rectangle([x + fw + gap, y, x + fw + gap + 70, y + 26], fill=(30, 120, 30))
            dr.text((x + fw + gap + 6, y + 4), "ĐỈNH", fill="white", font=f_lbl)
            arm = {"L": " tay TRÁI", "R": " tay PHẢI"}.get(r.get("arm", ""), "")
            if r.get("qa_exclude"):
                dr.rectangle([x + cell_w // 2 - 60, y + 30, x + cell_w // 2 + 60, y + 60], fill=(90, 90, 90))
                dr.text((x + cell_w // 2 - 52, y + 34), "QA LOẠI", fill="yellow", font=f_lbl)
            elif r.get("qa_doubt"):
                dr.rectangle([x + cell_w // 2 - 60, y + 30, x + cell_w // 2 + 60, y + 60], fill=(200, 120, 0))
                dr.text((x + cell_w // 2 - 52, y + 34), "PM XÉT ?", fill="white", font=f_lbl)
            dr.rectangle([x, y + args.height, x + cell_w, y + cell_h], fill=(240, 240, 240))
            dr.text((x + 6, y + args.height + 2), f"#{r['n']}{arm}", fill="black", font=f_lbl)
            dr.text((x + 6, y + args.height + 24),
                    f"đáy {fmt(r['bottom_t'])}   đỉnh {fmt(r['top_t'])}",
                    fill=(60, 60, 60), font=f_small)
            note = r.get("qa_note", "")
            dr.text((x + 6, y + args.height + 44),
                    note if note else f"khuỷu {r['bottom_angle']}° → {r['top_angle']}°",
                    fill=(160, 0, 0) if note else (120, 120, 120), font=f_small)
            dr.rectangle([x, y, x + cell_w - 1, y + cell_h - 1], outline=(180, 180, 180))
        out = f"{args.out_prefix}_p{p + 1}.jpg"
        sheet.save(out, quality=82)
        print(out, sheet.size)
    cap.release()


if __name__ == "__main__":
    main()
