#!/usr/bin/env python3
"""Build the movement demo clips in the app (plan 07 PR A, plan 11).

    python3 tool/fetch_guide_clips.py --source-dir ~/repcoach-clips

For each entry of `tool/guide_clips_manifest.json`:

1. **Source.** `<source-dir>/<pexels_id>.mp4`. When it is missing the script
   downloads it with the official "Free download" link of pexels.com
   (`https://www.pexels.com/download/video/<id>/`), with retries. No API, no
   key, no page scraping. `--offline` never downloads: put the files there
   by hand (Free download button on pexels.com, saved as `<id>.mp4`).
2. **One rep.** `in`/`out` (seconds in the source) from the manifest. When
   they are null, `--auto` finds them: pose landmarks (MediaPipe, optional
   dependency) give a per-exercise signal; a rep runs from one start
   position to the next (push-up top, squat standing, pull-up dead hang,
   ...), and the rep whose two ends look most alike (seamless loop) wins.
   The chosen times are written back to the manifest, so later runs need
   no MediaPipe and give the same cut.
3. **Encode.** One rep, slowed down to at least 4 s when the rep is
   shorter (the `speed` actually used is recorded), at most 8 s. MP4 H.264
   1280x720 30 fps, no audio, `faststart`. A portrait source is centred on
   a blurred copy of itself. Plus a poster JPG (first frame, 640 px wide).
4. **Record.** Size and SHA-256 of each file go to
   `lib/features/exercises/data/exercise_guide_clip_files.g.dart` (read by
   `exercise_guide_clips.dart`, checked by a test) and to
   `docs/licenses/GUIDE_CLIPS.md`.
5. **Preview.** `--preview-dir` gets a contact sheet (JPG, 8 frames) and a
   small GIF per clip, for the owner to check before merge. Not committed.

Needs `ffmpeg`/`ffprobe`. `--auto` also needs `pip install mediapipe numpy`
and the pose model (downloaded once to ~/.cache/repcoach/).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "rep-counter-ai-main" / "rep_counter_app"
MANIFEST = ROOT / "tool" / "guide_clips_manifest.json"
ASSETS = APP / "assets" / "guide"
GENERATED = APP / "lib" / "features" / "exercises" / "data" / \
    "exercise_guide_clip_files.g.dart"
LICENSES = ROOT / "docs" / "licenses" / "GUIDE_CLIPS.md"

DOWNLOAD = "https://www.pexels.com/download/video/{id}/{query}"
# Try landscape 1080p, portrait 1080p, then the original (may be 4K).
QUERIES = ("?w=1920&h=1080", "?w=1080&h=1920", "?w=1366&h=720",
           "?w=720&h=1366", "")
USER_AGENT = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/537.36"
              " (KHTML, like Gecko) Chrome/126.0 Safari/537.36")
POSE_MODEL_URL = ("https://storage.googleapis.com/mediapipe-models/"
                  "pose_landmarker/pose_landmarker_full/float16/latest/"
                  "pose_landmarker_full.task")

MIN_SECONDS, MAX_SECONDS, TARGET_SECONDS, MAX_SLOWDOWN = 4.0, 8.0, 4.4, 3.0
WIDTH, HEIGHT, FPS = 1280, 720, 30

# Signal per exercise: y of landmark group A minus y of group B (image
# coordinates, y grows downwards), and where the start position is: "min"
# = the signal is smallest there. A difference of two body parts does not
# move when the person walks or the framing changes. MediaPipe indices:
# 11/12 shoulders, 13/14 elbows, 15/16 wrists, 23/24 hips, 27/28 ankles.
SIGNALS = {
    "push_up": ((11, 12), (15, 16), "min"),   # shoulders high above hands
    "squat": ((23, 24), (27, 28), "min"),     # hips high above ankles
    "lunge": ((23, 24), (27, 28), "min"),     # standing tall
    "pull_up": ((11, 12), (15, 16), "max"),   # dead hang: shoulders far below
    "curl": ((15, 16), (11, 12), "max"),      # wrists far below shoulders
    "overhead_extension": ((15, 16), (11, 12), "min"),  # wrists overhead
    "situp": ((11, 12), (23, 24), "max"),     # lying: shoulders level with hips
    "jumping_jack": ((15, 16), (11, 12), "max"),  # arms down by the sides
}


def log(*a):
    print(*a, file=sys.stderr, flush=True)


def run(cmd, **kw):
    return subprocess.run(cmd, check=True, **kw)


def probe(path):
    out = run(["ffprobe", "-v", "error", "-select_streams", "v:0",
               "-show_entries", "stream=width,height,r_frame_rate:"
               "stream_side_data=rotation:format=duration",
               "-of", "json", str(path)], capture_output=True, text=True)
    d = json.loads(out.stdout)
    s = d["streams"][0]
    w, h = s["width"], s["height"]
    rot = 0
    for sd in s.get("side_data_list", []) or []:
        rot = int(sd.get("rotation", 0) or 0)
    if abs(rot) in (90, 270):
        w, h = h, w
    num, den = s["r_frame_rate"].split("/")
    return {"width": w, "height": h, "fps": float(num) / float(den),
            "duration": float(d["format"]["duration"])}


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# ----------------------------------------------------------------- source

def download(pexels_id, dest, tries=3):
    """Official Free download link; follows the redirect to the file."""
    for query in QUERIES:
        url = DOWNLOAD.format(id=pexels_id, query=query)
        for attempt in range(tries):
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            try:
                with urllib.request.urlopen(req, timeout=120) as r, \
                        open(f"{dest}.part", "wb") as f:
                    shutil.copyfileobj(r, f)
                os.replace(f"{dest}.part", dest)
                return
            except urllib.error.HTTPError as e:
                if e.code == 404:
                    break  # this size does not exist for the clip
                log(f"  {pexels_id}: HTTP {e.code}, retry {attempt + 1}")
            except (urllib.error.URLError, TimeoutError, OSError) as e:
                log(f"  {pexels_id}: {e}, retry {attempt + 1}")
            time.sleep(2 * (attempt + 1))
    pathlib.Path(f"{dest}.part").unlink(missing_ok=True)
    raise SystemExit(
        f"error: could not download Pexels video {pexels_id}. Download it by "
        f"hand (https://www.pexels.com/video/{pexels_id}/ > Free download) "
        f"and save it as {dest}, then run again with --offline.")


def source_for(entry, source_dir, offline):
    path = source_dir / f"{entry['pexels_id']}.mp4"
    if not path.exists():
        if offline:
            raise SystemExit(f"error: missing {path} (--offline). Save the "
                             f"Pexels video {entry['pexels_id']} there.")
        log(f"  downloading {entry['pexels_id']}")
        download(entry["pexels_id"], path)
    return path


# ------------------------------------------------------------- auto cut

def _pose_model():
    cache = pathlib.Path.home() / ".cache" / "repcoach"
    model = cache / "pose_landmarker_full.task"
    if not model.exists():
        cache.mkdir(parents=True, exist_ok=True)
        log("  downloading the MediaPipe pose model")
        urllib.request.urlretrieve(POSE_MODEL_URL, model)
    return model


def _frames(path, fps, width, window=None):
    """Yield (t, rgb ndarray) sampled at `fps`, `width` px wide."""
    import numpy as np
    info = probe(path)
    height = int(round(info["height"] * width / info["width"] / 2) * 2)
    t0 = window[0] if window else 0.0
    cut = ["-ss", f"{t0:.3f}", "-t", f"{window[1] - t0:.3f}"] if window else []
    proc = subprocess.Popen(
        ["ffmpeg", "-v", "error", *cut, "-i", str(path), "-vf",
         f"fps={fps},scale={width}:{height}", "-f", "rawvideo",
         "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE)
    size = width * height * 3
    i = 0
    while True:
        buf = proc.stdout.read(size)
        if len(buf) < size:
            break
        yield t0 + i / fps, np.frombuffer(buf, np.uint8).reshape(height, width, 3)
        i += 1
    proc.wait()


def auto_cut(path, app_id, window=None, rate=15.0):
    """(in, out) of the most seamless single rep, in source seconds.

    `window` ([from, to] seconds) limits the search to one part of the
    source, e.g. the full-body shot of a video with several shots."""
    import mediapipe as mp
    import numpy as np
    group_a, group_b, start = SIGNALS[app_id]
    opts = mp.tasks.vision.PoseLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(model_asset_path=str(_pose_model())),
        running_mode=mp.tasks.vision.RunningMode.VIDEO)
    ts, sig, thumbs = [], [], []
    with mp.tasks.vision.PoseLandmarker.create_from_options(opts) as lm:
        for t, rgb in _frames(path, rate, 480, window):
            res = lm.detect_for_video(
                mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb.copy()),
                int(t * 1000))
            g = rgb.mean(axis=2)
            h, w = g.shape
            thumbs.append(g[: h - h % 8, : w - w % 8]
                          .reshape(h // 8, 8, w // 8, 8).mean(axis=(1, 3)))
            ts.append(t)
            if not res.pose_landmarks:
                sig.append(np.nan)
                continue
            p = res.pose_landmarks[0]
            ya = [p[i].y for i in group_a if p[i].visibility > 0.5]
            yb = [p[i].y for i in group_b if p[i].visibility > 0.5]
            sig.append(float(np.mean(ya) - np.mean(yb)) if ya and yb
                       else np.nan)
    s = np.array(sig)
    ok = ~np.isnan(s)
    if ok.sum() < 10:
        raise SystemExit(f"error: no pose found in {path.name}; set in/out "
                         "in the manifest by hand")
    s = np.interp(np.arange(len(s)), np.flatnonzero(ok), s[ok])
    s = np.convolve(s, np.ones(3) / 3, mode="same")
    if start == "max":
        s = -s  # start position is now always a minimum
    span = np.percentile(s, 95) - np.percentile(s, 5)
    # Local minima that are well below the surrounding maxima.
    minima = []
    for i in range(2, len(s) - 2):
        if s[i] == s[max(0, i - 4): i + 5].min():
            lo, hi = max(0, i - int(rate * 3)), min(len(s), i + int(rate * 3))
            if min(s[lo:i].max() if i > lo else s[i],
                   s[i + 1:hi].max() if hi > i + 1 else s[i]) - s[i] \
                    > 0.25 * span:
                minima.append(i)
    # Keep the minima at the start position (drop shallow turnarounds).
    if minima:
        level = float(np.percentile(s[minima], 25))
        minima = [i for i in minima if s[i] - level < 0.3 * span]
    if os.environ.get("GUIDE_CLIPS_DEBUG"):
        log(f"  span={span:.3f} minima at " +
            ", ".join(f"{ts[i]:.1f}s({s[i]:.3f})" for i in minima))
    best = None
    pairs = [(a, b) for a, b in zip(minima, minima[1:])
             if 0.8 <= ts[b] - ts[a] <= MAX_SECONDS]
    swing = [s[a:b].max() - max(s[a], s[b]) for a, b in pairs]
    typical = float(np.median(swing)) if swing else 0.0
    for (a, b), sw in zip(pairs, swing):
        # One full rep: a swing like the others (not a half rep or a
        # pause), and both ends at the same start position.
        if sw < 0.6 * typical or sw < 0.2 * span:
            continue
        if abs(s[a] - s[b]) > 0.25 * sw:
            continue
        # Seam: refine both ends +-2 samples for the most alike frames.
        for da in range(-2, 3):
            for db in range(-2, 3):
                i, j = a + da, b + db
                if i < 0 or j >= len(ts) or j <= i:
                    continue
                seam = float(np.abs(thumbs[i] - thumbs[j]).mean())
                cost = seam + 20 * abs(s[i] - s[j]) / max(typical, 1e-6)
                if best is None or cost < best[0]:
                    best = (cost, ts[i], ts[j])
    if best is None:
        raise SystemExit(f"error: no clean rep found in {path.name}; set "
                         "in/out in the manifest by hand")
    return round(best[1], 3), round(best[2], 3)


# ---------------------------------------------------------------- encode

def _filters(info, speed, crop):
    chain = []
    if crop:  # normalised x, y, w, h of the source
        chain.append("crop=iw*{w}:ih*{h}:iw*{x}:ih*{y}".format(**crop))
    chain.append(f"setpts={speed:.4f}*PTS")
    if speed > 1.2:
        # Blend between source frames so slow motion stays smooth.
        chain.append(f"framerate=fps={FPS}")
    portrait = (info["width"] * (crop["w"] if crop else 1)) / \
        (info["height"] * (crop["h"] if crop else 1)) < 1.3
    if not portrait:
        chain.append(f"scale={WIDTH}:{HEIGHT}:force_original_aspect_ratio="
                     f"increase:flags=lanczos,crop={WIDTH}:{HEIGHT}")
        return ",".join(chain + [f"fps={FPS}", "format=yuv420p"])
    base = ",".join(chain)
    return (f"{base},split[a][b];"
            f"[b]scale={WIDTH}:{HEIGHT}:force_original_aspect_ratio=increase,"
            f"crop={WIDTH}:{HEIGHT},boxblur=24:2,eq=brightness=-0.12[bg];"
            f"[a]scale=-2:{HEIGHT}:flags=lanczos[fg];"
            f"[bg][fg]overlay=(W-w)/2:0,fps={FPS},format=yuv420p")


def encode(src, entry, out_mp4, out_jpg):
    info = probe(src)
    a, b = entry["in"], entry["out"]
    rep = b - a
    speed = entry.get("speed") or max(1.0, round(TARGET_SECONDS / rep, 2))
    if speed > MAX_SLOWDOWN:
        raise SystemExit(f"error: {entry['slug']}: rep of {rep:.2f} s needs "
                         f"{speed}x slow motion (max {MAX_SLOWDOWN})")
    seconds = rep * speed
    if not (MIN_SECONDS - 0.05 <= seconds <= MAX_SECONDS + 0.05):
        raise SystemExit(f"error: {entry['slug']}: {seconds:.2f} s is outside "
                         f"{MIN_SECONDS}-{MAX_SECONDS} s")
    vf = _filters(info, speed, entry.get("crop"))
    run(["ffmpeg", "-v", "error", "-y", "-ss", f"{a:.3f}", "-t", f"{rep:.3f}",
         "-i", str(src), "-filter_complex" if ";" in vf else "-vf", vf,
         "-an", "-c:v", "libx264", "-profile:v", "high", "-level", "4.0",
         "-preset", "slow", "-crf", str(entry.get("crf", 26)),
         "-g", str(FPS), "-movflags", "+faststart",
         "-map_metadata", "-1", "-fflags", "+bitexact",
         "-flags:v", "+bitexact", str(out_mp4)])
    run(["ffmpeg", "-v", "error", "-y", "-i", str(out_mp4), "-vf",
         "scale=640:-1", "-frames:v", "1", "-q:v", "4", "-map_metadata", "-1",
         "-fflags", "+bitexact", str(out_jpg)])
    return speed, round(probe(out_mp4)["duration"], 2)


def preview(mp4, dest_dir, label):
    dest_dir.mkdir(parents=True, exist_ok=True)
    dur = probe(mp4)["duration"]
    sheet = dest_dir / f"{label}.jpg"
    run(["ffmpeg", "-v", "error", "-y", "-i", str(mp4), "-vf",
         f"fps=8/{dur:.3f},scale=320:-1,tile=4x2:padding=4:color=white",
         "-frames:v", "1", "-q:v", "3", str(sheet)])
    gif = dest_dir / f"{label}.gif"
    run(["ffmpeg", "-v", "error", "-y", "-i", str(mp4), "-vf",
         "fps=10,scale=360:-1:flags=lanczos,split[a][b];[a]palettegen="
         "max_colors=96[p];[b][p]paletteuse=dither=bayer", "-loop", "0",
         str(gif)])
    return sheet, gif


# ---------------------------------------------------------------- record

def write_generated(entries):
    lines = [
        "// GENERATED by tool/fetch_guide_clips.py. Do not edit by hand.",
        "// Size and SHA-256 of the bundled demo clips (assets/guide/).",
        "",
        "/// One bundled clip: Pexels source, the cut, and the files.",
        "class GuideClipFile {",
        "  const GuideClipFile({",
        "    required this.pexelsId,",
        "    required this.slug,",
        "    required this.seconds,",
        "    required this.speed,",
        "    required this.videoBytes,",
        "    required this.videoSha256,",
        "    required this.posterBytes,",
        "    required this.posterSha256,",
        "  });",
        "",
        "  final int pexelsId;",
        "  final String slug;",
        "  final double seconds;",
        "",
        "  /// Slow-motion factor (1 = real time).",
        "  final double speed;",
        "  final int videoBytes;",
        "  final String videoSha256;",
        "  final int posterBytes;",
        "  final String posterSha256;",
        "}",
        "",
        "const guideClipFiles = <String, GuideClipFile>{",
    ]
    for e in entries:
        f = e["files"]
        lines += [
            f"  '{e['app_id']}': GuideClipFile(",
            f"    pexelsId: {e['pexels_id']},",
            f"    slug: '{e['slug']}',",
            f"    seconds: {e['seconds']},",
            f"    speed: {float(e['speed'])},",
            f"    videoBytes: {f['video_bytes']},",
            f"    videoSha256:",
            f"        '{f['video_sha256']}',",
            f"    posterBytes: {f['poster_bytes']},",
            f"    posterSha256:",
            f"        '{f['poster_sha256']}',",
            "  ),",
        ]
    lines += ["};", ""]
    GENERATED.write_text("\n".join(lines))
    # Keep the file as `dart format` (CI) leaves it.
    dart = shutil.which("dart")
    if dart:
        subprocess.run([dart, "format", str(GENERATED)], check=False,
                       capture_output=True)


def write_licenses(entries):
    rows = "\n".join(
        f"| `{e['app_id']}` | [{e['pexels_id']}](https://www.pexels.com/video/"
        f"{e['pexels_id']}/) | pexels.com/video/{e['pexels_id']} | "
        f"`{e['slug']}.mp4` | {e['in']:.2f}–{e['out']:.2f} s | "
        f"{float(e['speed']):g}× | {e['seconds']:g} s | "
        f"`{e['files']['video_sha256']}` |"
        for e in entries)
    LICENSES.parent.mkdir(parents=True, exist_ok=True)
    LICENSES.write_text(f"""# Movement demo clips: sources and licence

The demo clips in `rep-counter-ai-main/rep_counter_app/assets/guide/` are cut
from videos on [Pexels](https://www.pexels.com) under the
[Pexels License](https://www.pexels.com/license/): free to use, also
commercially, and to modify; credit is not required; the original files may
not be sold or redistributed as they are. The app shows a cut, slowed and
re-encoded loop of one repetition, never the original file. Credit is given
anyway, as a courtesy (Settings › About › Exercise demo videos).

Generated by `tool/fetch_guide_clips.py` from `tool/guide_clips_manifest.json`
(do not edit the table by hand). Source times are in the original Pexels
file; "speed" is the slow-motion factor of the loop.

| App exercise | Pexels id | Credit | File | Source cut | Speed | Loop | SHA-256 (MP4) |
|---|---|---|---|---|---|---|---|
{rows}

Each clip is one full repetition that starts and ends in the start position,
so it loops without a jump. MP4 H.264 1280×720, 30 fps, no audio,
`faststart`; a portrait source is centred on a blurred copy of itself.
Posters (`<slug>.jpg`) are the first frame, 640 px wide.
""")


# ------------------------------------------------------------------ main

def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--source-dir", type=pathlib.Path, required=True,
                    help="folder with <pexels_id>.mp4 (downloads go there)")
    ap.add_argument("--offline", action="store_true",
                    help="never download; use the files in --source-dir")
    ap.add_argument("--auto", action="store_true",
                    help="find in/out for entries that have none (MediaPipe)")
    ap.add_argument("--preview-dir", type=pathlib.Path,
                    help="write a contact sheet and a GIF per clip here")
    ap.add_argument("--only", nargs="*", help="app ids to rebuild")
    args = ap.parse_args(argv)
    for tool in ("ffmpeg", "ffprobe"):
        if not shutil.which(tool):
            raise SystemExit(f"error: {tool} not found")
    args.source_dir = args.source_dir.expanduser()
    args.source_dir.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(MANIFEST.read_text())
    entries = manifest["clips"]
    for e in entries:
        if args.only and e["app_id"] not in args.only:
            continue
        log(f"{e['app_id']} <- pexels {e['pexels_id']}")
        src = source_for(e, args.source_dir, args.offline)
        if e.get("in") is None or e.get("out") is None:
            if not args.auto:
                raise SystemExit(f"error: {e['app_id']}: no in/out; add them "
                                 "to the manifest or run with --auto")
            e["in"], e["out"] = auto_cut(src, e["app_id"], e.get("window"))
            e.pop("speed", None)
            log(f"  auto cut {e['in']}–{e['out']} s")
        mp4 = ASSETS / f"{e['slug']}.mp4"
        jpg = ASSETS / f"{e['slug']}.jpg"
        e["speed"], e["seconds"] = encode(src, e, mp4, jpg)
        e["files"] = {"video_bytes": mp4.stat().st_size,
                      "video_sha256": sha256(mp4),
                      "poster_bytes": jpg.stat().st_size,
                      "poster_sha256": sha256(jpg)}
        log(f"  {mp4.name}: {e['seconds']} s at {e['speed']}x, "
            f"{e['files']['video_bytes']} bytes")
        if args.preview_dir:
            preview(mp4, args.preview_dir, e["app_id"])
        # Saved after each clip, so a later failure keeps the cuts found.
        MANIFEST.write_text(json.dumps(manifest, indent=2, ensure_ascii=False)
                            + "\n")
    done = [e for e in entries if "files" in e]
    if len(done) == len(entries):
        write_generated(entries)
        write_licenses(entries)
    else:
        log("note: some entries have no files yet; generated Dart and "
            "GUIDE_CLIPS.md not rewritten")
    return 0


if __name__ == "__main__":
    sys.exit(main())
