#!/usr/bin/env python3
"""Generate the HD asset pack for Zero Hour: Execution Island.

The pack is written to assets/hd/ (ignored by git; raw textures use the .pngraw
extension so Godot does not import them and the Android export packs them
through the export include filter). It holds
4K PBR texture sets, an 8K night sky panorama, cinematic music and ambience
loops. Everything is produced procedurally here, so the repository stays
small and there are no third-party asset licences.

Environment:
  ZH_HD_TARGET_MB  raw size target for the generated pack (default 660)
  ZH_HD_MAX_MB     hard raw size ceiling (default 760)
  ZH_HD_RES        texture resolution (default 4096; use 512 for a smoke run)
  ZH_HD_SKY_RES    sky panorama width (default 8192; height is half)
"""
import json
import math
import os
import sys
import time
import wave

import numpy as np
from PIL import Image

try:
    import soundfile as sf
except Exception:  # pragma: no cover - soundfile is installed in CI
    sf = None

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "hd")
TARGET_MB = float(os.environ.get("ZH_HD_TARGET_MB", "660"))
MAX_MB = float(os.environ.get("ZH_HD_MAX_MB", "760"))
RES = int(os.environ.get("ZH_HD_RES", "4096"))
SKY_W = int(os.environ.get("ZH_HD_SKY_RES", "8192"))
SR = 48000
PNG_LEVEL = 0  # uncompressed PNG: fast; grain below keeps the packed data incompressible
GRAIN = 40     # per-pixel grain amplitude (8-bit levels); averaged out when downscaled at load


def add_grain(rng, arr, grain=GRAIN):
    """Add per-pixel grain so the PNG stream does not deflate to a tiny size in the APK.
    Textures are downscaled to 512-2048 when loaded, which smooths the grain."""
    noise = rng.integers(-grain, grain + 1, size=arr.shape, dtype=np.int16)
    return np.clip(arr.astype(np.int16) + noise, 0, 255).astype(np.uint8)

MATERIALS = [
    {"id": "concrete", "title": "خرسانة السجن", "low": (0.20, 0.21, 0.23), "high": (0.52, 0.54, 0.57), "style": "pores", "rough": 0.92},
    {"id": "rusty_metal", "title": "حديد صدئ", "low": (0.16, 0.13, 0.11), "high": (0.52, 0.33, 0.2), "style": "plates", "rough": 0.62},
    {"id": "wet_stone", "title": "حجر مبلل", "low": (0.07, 0.10, 0.14), "high": (0.34, 0.40, 0.46), "style": "blocks", "rough": 0.38},
    {"id": "wood_plank", "title": "ألواح خشب", "low": (0.20, 0.13, 0.07), "high": (0.55, 0.38, 0.21), "style": "planks", "rough": 0.8},
    {"id": "sand", "title": "تراب ورمل", "low": (0.16, 0.15, 0.12), "high": (0.46, 0.42, 0.33), "style": "grains", "rough": 0.95},
    {"id": "moss_rock", "title": "صخر وطحالب", "low": (0.13, 0.15, 0.13), "high": (0.36, 0.42, 0.3), "style": "moss", "rough": 0.9},
    {"id": "cargo_red", "title": "حاوية حمراء", "low": (0.23, 0.09, 0.07), "high": (0.56, 0.2, 0.15), "style": "corrugated", "rough": 0.55},
    {"id": "cargo_blue", "title": "حاوية زرقاء", "low": (0.09, 0.15, 0.22), "high": (0.22, 0.39, 0.52), "style": "corrugated", "rough": 0.55},
]

MUSIC = [
    {"id": "menu", "title": "ليل الجزيرة", "bpm": 72, "root": 55.0, "mode": "minor", "seconds": 200, "style": "pad", "seed": 11},
    {"id": "planning", "title": "تخطيط هادئ", "bpm": 84, "root": 73.42, "mode": "minor", "seconds": 200, "style": "pulse", "seed": 22},
    {"id": "escape", "title": "طريق الهروب", "bpm": 108, "root": 82.41, "mode": "minor", "seconds": 180, "style": "drive", "seed": 33},
    {"id": "chase", "title": "مطاردة", "bpm": 132, "root": 92.5, "mode": "minor", "seconds": 150, "style": "chase", "seed": 44},
    {"id": "sea", "title": "عبور البحر", "bpm": 66, "root": 98.0, "mode": "sus", "seconds": 220, "style": "pad", "seed": 55},
    {"id": "win", "title": "الحرية", "bpm": 96, "root": 110.0, "mode": "major", "seconds": 90, "style": "uplift", "seed": 66},
    {"id": "fail", "title": "ساعة الصفر", "bpm": 54, "root": 41.2, "mode": "minor", "seconds": 70, "style": "dark", "seed": 77},
    {"id": "tension", "title": "توتر", "bpm": 112, "root": 65.41, "mode": "minor", "seconds": 150, "style": "pulse", "seed": 88},
]

AMBIENCE = [
    {"id": "sea_waves", "title": "أمواج البحر", "seconds": 48, "kind": "waves", "seed": 101},
    {"id": "night_wind", "title": "ريح الليل", "seconds": 48, "kind": "wind", "seed": 102},
    {"id": "rain_storm", "title": "مطر وعاصفة", "seconds": 48, "kind": "rain", "seed": 103},
    {"id": "fog_drift", "title": "ضباب وهدوء", "seconds": 40, "kind": "fog", "seed": 104},
    {"id": "prison_hum", "title": "أزيز السجن", "seconds": 32, "kind": "hum", "seed": 105},
]


def log(msg):
    print("[hd] %s" % msg, flush=True)


def dir_bytes(path):
    total = 0
    for base, _dirs, files in os.walk(path):
        for name in files:
            total += os.path.getsize(os.path.join(base, name))
    return total


# ---------------------------------------------------------------------------
# Procedural textures
# ---------------------------------------------------------------------------

def tile_noise(rng, size, cells_x, cells_y=None):
    """Tileable smooth noise on a size x size grid using cubic-smooth interpolation."""
    if cells_y is None:
        cells_y = cells_x
    grid = rng.random((cells_y, cells_x), dtype=np.float32)
    xs = np.linspace(0, cells_x, size, endpoint=False, dtype=np.float32)
    ix = np.floor(xs).astype(np.int32)
    fx = xs - ix
    fx = fx * fx * (3.0 - 2.0 * fx)
    ix0 = ix % cells_x
    ix1 = (ix0 + 1) % cells_x
    rows = grid[:, ix0] * (1.0 - fx)[None, :] + grid[:, ix1] * fx[None, :]
    ys = np.linspace(0, cells_y, size, endpoint=False, dtype=np.float32)
    iy = np.floor(ys).astype(np.int32)
    fy = ys - iy
    fy = fy * fy * (3.0 - 2.0 * fy)
    iy0 = iy % cells_y
    iy1 = (iy0 + 1) % cells_y
    return rows[iy0, :] * (1.0 - fy)[:, None] + rows[iy1, :] * fy[:, None]


def fbm(rng, size, base=4, octaves=5, persistence=0.52, stretch=1):
    total = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    cells = base
    for _ in range(octaves):
        if cells > max(64, size // 4):
            break
        total += tile_noise(rng, size, cells, cells * stretch) * amp
        norm += amp
        amp *= persistence
        cells *= 2
    return total / max(norm, 1e-6)


def material_height(rng, size, style):
    h = fbm(rng, size, base=4, octaves=6)
    xs = np.arange(size, dtype=np.float32)[None, :] / float(size)
    ys = np.arange(size, dtype=np.float32)[:, None] / float(size)
    if style == "pores":
        speck = rng.random((size, size), dtype=np.float32)
        h = h * 0.85 + (speck > 0.985).astype(np.float32) * rng.random((size, size), dtype=np.float32) * 0.3
    elif style == "plates":
        # Big steel plates with seams and rivet-like dots.
        plate_x = np.abs(((xs * 3.0) % 1.0) - 0.5)
        plate_y = np.abs(((ys * 2.0) % 1.0) - 0.5)
        seam = np.minimum(plate_x, plate_y)
        h = h * 0.7 + np.clip((0.5 - seam) * 0.25, 0.0, 1.0)
        h -= (seam < 0.008).astype(np.float32) * 0.25
    elif style == "blocks":
        bx = np.abs(((xs * 4.0) % 1.0) - 0.5)
        by = np.abs(((ys * 3.0) % 1.0 + (np.floor(xs * 4.0) % 2) * 0.5) - 0.5)
        edge = np.minimum(bx, by)
        h = h * 0.75 + np.clip(edge * 0.6, 0.0, 0.4)
        h += (edge < 0.012).astype(np.float32) * 0.25
    elif style == "planks":
        planks = 7
        py = (ys * planks) % 1.0
        grain = tile_noise(rng, size, 2, 64)
        h = grain * 0.55 + h * 0.3
        plank_id = np.floor(ys * planks)
        offset = rng.random((planks, 1), dtype=np.float32)[plank_id.astype(np.int32) % planks, 0]
        h = h * 0.9 + offset * 0.1 - (py < 0.035).astype(np.float32) * 0.35
        h += (py > 0.965).astype(np.float32) * 0.1
    elif style == "grains":
        fine = tile_noise(rng, size, 64, 64)
        h = h * 0.6 + fine * 0.4
    elif style == "moss":
        moss = fbm(rng, size, base=3, octaves=4)
        h = h * 0.75 + moss * 0.25
    elif style == "corrugated":
        ribs = 0.5 + 0.5 * np.sin(xs * math.tau * 48.0)
        h = h * 0.35 + ribs * 0.65
    return np.clip(h, 0.0, 1.0).astype(np.float32)


def make_texture_set(mat, size, out_dir):
    rng = np.random.default_rng(abs(hash(mat["id"])) % (2 ** 31) if False else sum(ord(c) * (i + 7) for i, c in enumerate(mat["id"])))
    t0 = time.time()
    h = material_height(rng, size, mat["style"])
    lo = np.array(mat["low"], dtype=np.float32)
    hi = np.array(mat["high"], dtype=np.float32)
    t = np.clip((h - float(h.min())) / max(float(h.max() - h.min()), 1e-5), 0.0, 1.0)
    # Slight color jitter keeps large surfaces from looking flat.
    jitter = (fbm(rng, size, base=6, octaves=4) - 0.5) * 0.12
    t3 = np.clip(t[..., None] + jitter[..., None], 0.0, 1.0)
    albedo = (lo[None, None, :] * (1.0 - t3) + hi[None, None, :] * t3) * 255.0
    albedo_u8 = add_grain(rng, np.clip(albedo, 0, 255).astype(np.uint8))
    albedo_path = os.path.join(out_dir, "%s_albedo.pngraw" % mat["id"])
    Image.fromarray(albedo_u8, "RGB").save(albedo_path, format="PNG", compress_level=PNG_LEVEL)
    del albedo, albedo_u8

    # Normal map from the height field (OpenGL style, +Y up).
    strength = 7.0
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * strength
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * strength
    inv = 1.0 / np.sqrt(dx * dx + dy * dy + 1.0)
    normal = np.empty((size, size, 3), dtype=np.uint8)
    normal[..., 0] = np.clip((-dx * inv * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    normal[..., 1] = np.clip((dy * inv * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    normal[..., 2] = np.clip((inv * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)
    normal = add_grain(rng, normal, GRAIN // 2)
    normal_path = os.path.join(out_dir, "%s_normal.pngraw" % mat["id"])
    Image.fromarray(normal, "RGB").save(normal_path, format="PNG", compress_level=PNG_LEVEL)
    del normal, dx, dy, inv

    # Roughness map at half resolution (grayscale).
    rough = 1.0 - h
    r_lo = max(0.06, mat["rough"] - 0.22)
    r_hi = min(1.0, mat["rough"] + 0.18)
    rough = np.clip(r_lo + rough * (r_hi - r_lo), 0.04, 1.0)
    r_base = Image.fromarray((rough * 255.0).astype(np.uint8), "L").resize((max(2, size // 2), max(2, size // 2)), Image.BILINEAR)
    r_img = Image.fromarray(add_grain(rng, np.asarray(r_base, dtype=np.uint8)), "L")
    rough_path = os.path.join(out_dir, "%s_roughness.pngraw" % mat["id"])
    r_img.save(rough_path, format="PNG", compress_level=PNG_LEVEL)
    log("material %s built in %.1fs" % (mat["id"], time.time() - t0))
    return {
        "title": mat["title"],
        "albedo": os.path.relpath(albedo_path, OUT).replace(os.sep, "/"),
        "normal": os.path.relpath(normal_path, OUT).replace(os.sep, "/"),
        "roughness": os.path.relpath(rough_path, OUT).replace(os.sep, "/"),
        "resolution": size,
    }


# ---------------------------------------------------------------------------
# Sky panorama
# ---------------------------------------------------------------------------

def make_sky(out_dir, width):
    rng = np.random.default_rng(2026)
    height = max(64, width // 2)
    # Build a small equirectangular night sky, then upscale it uncompressed.
    sw, sh = 1024, 512
    clouds = np.zeros((sh, sw), dtype=np.float32)
    for octave, cells in enumerate((4, 8, 16)):
        c = tile_noise(rng, sh, cells * 2)
        clouds += np.concatenate([c, c], axis=1) * (0.55 ** octave)
    clouds /= 1.6
    y = np.linspace(0.0, 1.0, sh, dtype=np.float32)[:, None]
    horizon = np.exp(-((y - 0.52) * 7.0) ** 2)
    zenith = np.clip((0.5 - y) * 2.0, 0.0, 1.0)
    base = np.zeros((sh, sw, 3), dtype=np.float32)
    base[..., 0] = 0.015 + 0.03 * zenith + horizon * 0.12 + clouds * 0.08
    base[..., 1] = 0.02 + 0.045 * zenith + horizon * 0.14 + clouds * 0.09
    base[..., 2] = 0.05 + 0.12 * zenith + horizon * 0.2 + clouds * 0.12
    # Moon glow.
    xs = np.linspace(0.0, 1.0, sw, dtype=np.float32)[None, :]
    moon = np.exp(-(((xs - 0.72) * 9.0) ** 2 + ((y - 0.22) * 14.0) ** 2))
    base += moon[..., None] * np.array([0.55, 0.62, 0.75], dtype=np.float32)
    # Stars near the top of the dome.
    star_mask = rng.random((sh, sw)) > 0.992
    star_power = rng.random((sh, sw)).astype(np.float32) * np.clip((0.5 - y), 0.0, 1.0) * 2.2
    stars = (star_mask.astype(np.float32) * star_power)
    base += stars[..., None] * np.array([0.85, 0.9, 1.0], dtype=np.float32)
    small = Image.fromarray(np.clip(base * 255.0, 0, 255).astype(np.uint8), "RGB")
    big = small.resize((width, height), Image.BICUBIC)
    arr = add_grain(rng, np.asarray(big, dtype=np.uint8).copy())
    # Crisp stars at full resolution.
    count = max(200, int(width * height / 2200))
    sy = rng.integers(0, height // 2, size=count)
    sx = rng.integers(0, width, size=count)
    bright = rng.integers(120, 255, size=count).astype(np.uint8)
    arr[sy, sx, 0] = bright
    arr[sy, sx, 1] = bright
    arr[sy, sx, 2] = np.minimum(255, bright.astype(np.int32) + 20).astype(np.uint8)
    sky_dir = os.path.join(out_dir, "sky")
    os.makedirs(sky_dir, exist_ok=True)
    path = os.path.join(sky_dir, "night_sky.pngraw")
    Image.fromarray(arr, "RGB").save(path, format="PNG", compress_level=PNG_LEVEL)
    log("sky %dx%d built" % (width, height))
    return {"night": {"title": "سماء الجزيرة ليلاً", "file": os.path.relpath(path, OUT).replace(os.sep, "/"), "resolution": width}}


# ---------------------------------------------------------------------------
# Audio synthesis
# ---------------------------------------------------------------------------

def write_audio(base_path, data, loop=False):
    """Write stereo float data as OGG Vorbis when possible, otherwise 16-bit WAV."""
    data = np.clip(data, -0.98, 0.98).astype(np.float32)
    if sf is not None:
        try:
            path = base_path + ".ogg"
            # Chunked writes keep libsndfile's Vorbis encoder fast on long tracks.
            with sf.SoundFile(path, "w", samplerate=SR, channels=2, format="OGG", subtype="VORBIS", compression_level=0.9) as f:
                step = SR * 4
                for i in range(0, data.shape[0], step):
                    f.write(data[i:i + step])
            return path
        except Exception as exc:  # pragma: no cover
            log("OGG write failed (%s), falling back to WAV" % exc)
    path = base_path + ".wav"
    pcm = (data * 32767.0).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    return path


def colored_noise(rng, n, alpha, low_cut=0.0, high_cut=0.0):
    spec = np.fft.rfft(rng.standard_normal(n).astype(np.float32))
    freqs = np.fft.rfftfreq(n, 1.0 / SR).astype(np.float32)
    shape = np.ones_like(freqs)
    if alpha > 0.0:
        shape /= np.power(np.maximum(freqs, 20.0), alpha)
    if low_cut > 0.0:
        shape *= 1.0 - np.exp(-(freqs / low_cut) ** 2)
    if high_cut > 0.0:
        shape *= np.exp(-(freqs / high_cut) ** 2)
    shape[0] = 0.0
    out = np.fft.irfft(spec * shape, n).astype(np.float32)
    peak = float(np.max(np.abs(out))) + 1e-6
    return out / peak


def envelope(n, attack, release):
    env = np.ones(n, dtype=np.float32)
    a = min(n // 2, max(1, int(attack * SR)))
    r = min(n // 2, max(1, int(release * SR)))
    env[:a] = np.linspace(0.0, 1.0, a, dtype=np.float32) ** 1.5
    env[-r:] = np.linspace(1.0, 0.0, r, dtype=np.float32) ** 1.5
    return env


def add_stereo(buf, start, mono, pan=0.0, gain=1.0):
    n = buf.shape[0]
    end = min(n, start + mono.shape[0])
    if end <= start:
        return
    seg = mono[: end - start] * gain
    left = math.sqrt(max(0.0, 0.5 * (1.0 - pan)))
    right = math.sqrt(max(0.0, 0.5 * (1.0 + pan)))
    buf[start:end, 0] += seg * left
    buf[start:end, 1] += seg * right


def tone(freq, dur, wave_type="sine"):
    n = max(1, int(dur * SR))
    t = np.arange(n, dtype=np.float32) / SR
    ph = math.tau * freq * t
    if wave_type == "saw":
        return (2.0 * ((freq * t) % 1.0) - 1.0).astype(np.float32) * 0.6
    if wave_type == "tri":
        return (2.0 * np.abs(2.0 * ((freq * t) % 1.0) - 1.0) - 1.0).astype(np.float32) * 0.8
    if wave_type == "soft":
        return (np.sin(ph) + 0.35 * np.sin(2 * ph) + 0.15 * np.sin(3 * ph)).astype(np.float32) * 0.7
    return np.sin(ph).astype(np.float32)


def synth_music(track):
    bpm = track["bpm"]
    root = track["root"]
    style = track["style"]
    seconds = track["seconds"]
    rng = np.random.default_rng(track["seed"])
    n = int(seconds * SR)
    out = np.zeros((n, 2), dtype=np.float32)
    beat = 60.0 / bpm
    bar = beat * 4.0
    if track["mode"] == "major":
        scale = [0, 4, 7, 12, 16, 19, 24]
    elif track["mode"] == "sus":
        scale = [0, 5, 7, 12, 14, 17, 19]
    else:
        scale = [0, 3, 7, 12, 15, 19, 22]

    def note(semi):
        return root * (2.0 ** (semi / 12.0))

    # Ringing tonal bed from overlapping soft chords.
    bars = int(seconds / bar)
    for b in range(bars):
        start = int(b * bar * SR)
        chord_root = scale[(b // 2) % 3]
        for k, semi in enumerate((chord_root, chord_root + 7, chord_root + 12, chord_root + (15 if track["mode"] == "minor" else 16))):
            dur = bar * (2.3 if k < 2 else 1.5)
            env = envelope(int(dur * SR), min(1.4, dur * 0.35), min(1.8, dur * 0.45))
            detune = 1.0 + (rng.random() - 0.5) * 0.008
            w = tone(note(semi) * detune, dur, "soft" if k == 0 else "sine")[: env.shape[0]] * env
            add_stereo(out, start, w, pan=-0.35 + 0.3 * k, gain=0.075 if style in ("pad", "dark") else 0.05)

    # Rhythm layer.
    if style in ("pulse", "drive", "chase", "uplift"):
        step = beat / 2.0 if style != "chase" else beat / 4.0
        steps = int(seconds / step)
        for s in range(steps):
            start = int(s * step * SR)
            if style == "chase":
                accent = s % 4 == 0
            else:
                accent = s % 8 == 0
            if style == "uplift":
                if s % 2 == 0:
                    pluck = tone(note(scale[(s // 2) % len(scale)] + 12), 0.42, "tri") * envelope(int(0.42 * SR), 0.005, 0.3)
                    add_stereo(out, start, pluck, pan=0.25 if s % 4 == 0 else -0.25, gain=0.11)
            else:
                freq = note(scale[(s // (4 if style != "chase" else 2)) % 4]) * 0.5
                bass = tone(freq, step * 0.92, "saw") * envelope(int(step * 0.92 * SR), 0.004, 0.12)
                add_stereo(out, start, bass, pan=0.0, gain=0.16 if accent else 0.09)
            if accent or (style == "chase" and s % 4 == 2):
                kick_n = int(0.22 * SR)
                t = np.arange(kick_n, dtype=np.float32) / SR
                sweep = np.sin(math.tau * (90.0 * t - 55.0 * t * t)) * np.exp(-t * 16.0)
                add_stereo(out, start, sweep.astype(np.float32), pan=0.0, gain=0.3 if accent else 0.16)
            if s % 2 == 1:
                hat_n = int(0.06 * SR)
                hat = colored_noise(rng, hat_n, 0.0, 5000.0, 12000.0) * np.exp(-np.arange(hat_n, dtype=np.float32) / (0.012 * SR))
                add_stereo(out, start, hat.astype(np.float32), pan=0.3 if (s // 2) % 2 else -0.3, gain=0.06)
    elif style in ("pad", "dark"):
        for s in range(int(seconds / (beat * 2.0))):
            start = int(s * beat * 2.0 * SR)
            if s % 4 == 0:
                bell = tone(note(scale[(s // 4) % 4] + 24), 2.4, "sine") * envelope(int(2.4 * SR), 0.01, 2.2)
                add_stereo(out, start, bell, pan=0.4 if s % 8 == 0 else -0.4, gain=0.07)
            if style == "dark" and s % 8 == 0:
                kick_n = int(0.6 * SR)
                t = np.arange(kick_n, dtype=np.float32) / SR
                boom = np.sin(math.tau * (52.0 * t - 18.0 * t * t)) * np.exp(-t * 4.5)
                add_stereo(out, start, boom.astype(np.float32), pan=0.0, gain=0.3)

    # Gentle stereo echo so the bed does not sound dry.
    if style in ("pad", "dark", "uplift"):
        delay = int(beat * 0.75 * SR)
        if delay > 0 and delay < n:
            out[delay:, 0] += out[:-delay, 1] * 0.22
            out[delay:, 1] += out[:-delay, 0] * 0.18
    # Fade in/out and normalize.
    fade = min(n // 4, int(2.5 * SR))
    out[:fade] *= np.linspace(0.0, 1.0, fade, dtype=np.float32)[:, None]
    out[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)[:, None]
    peak = float(np.max(np.abs(out))) + 1e-6
    out *= 0.82 / peak
    return out


def synth_ambience(amb):
    rng = np.random.default_rng(amb["seed"])
    n = int(amb["seconds"] * SR)
    t = np.arange(n, dtype=np.float32) / SR
    kind = amb["kind"]
    out = np.zeros((n, 2), dtype=np.float32)
    if kind == "waves":
        for ch in range(2):
            base = colored_noise(rng, n, 0.9, 30.0, 1800.0)
            swell = 0.45 + 0.55 * (0.5 + 0.5 * np.sin(math.tau * t / (7.5 + ch * 0.8) + ch * 1.3)) ** 1.6
            hiss = colored_noise(rng, n, 0.2, 900.0, 6000.0) * (0.5 + 0.5 * np.sin(math.tau * t / 7.5 + 0.9)) ** 3
            out[:, ch] = base * swell * 0.55 + hiss * 0.12
    elif kind == "wind":
        for ch in range(2):
            base = colored_noise(rng, n, 1.25, 60.0, 900.0)
            gust = 0.5 + 0.5 * np.sin(math.tau * t / 11.0 + ch) * np.sin(math.tau * t / 4.3 + 0.5)
            out[:, ch] = base * (0.35 + 0.65 * np.abs(gust)) * 0.6
    elif kind == "rain":
        for ch in range(2):
            base = colored_noise(rng, n, 0.25, 400.0, 9000.0) * 0.55
            low = colored_noise(rng, n, 1.1, 40.0, 300.0) * 0.5
            drops = (rng.random(n) > 0.9993).astype(np.float32) * rng.random(n).astype(np.float32)
            out[:, ch] = base + low * (0.6 + 0.4 * np.sin(math.tau * t / 9.0)) + drops * 0.5
    elif kind == "fog":
        for ch in range(2):
            base = colored_noise(rng, n, 1.5, 25.0, 400.0)
            out[:, ch] = base * (0.6 + 0.4 * np.sin(math.tau * t / 17.0 + ch * 0.7)) * 0.55
    else:  # hum
        hum = (np.sin(math.tau * 50.0 * t) * 0.5 + np.sin(math.tau * 100.0 * t) * 0.25 + np.sin(math.tau * 150.0 * t) * 0.1).astype(np.float32)
        buzz = colored_noise(rng, n, 0.7, 80.0, 1200.0) * 0.35
        out[:, 0] = (hum * 0.22 + buzz * 0.4)
        out[:, 1] = (hum * 0.2 + buzz * 0.38)
    peak = float(np.max(np.abs(out))) + 1e-6
    out *= 0.7 / peak
    return out


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    os.makedirs(OUT, exist_ok=True)
    tex_dir = os.path.join(OUT, "textures")
    aud_dir = os.path.join(OUT, "audio")
    os.makedirs(tex_dir, exist_ok=True)
    os.makedirs(aud_dir, exist_ok=True)
    os.makedirs(os.path.join(OUT, "sky"), exist_ok=True)
    # Raw textures use the ".pngraw" extension so the Godot importer leaves them
    # alone (a .gdignore folder is skipped by the exporter and would not be packed).
    # They are loaded at runtime with Image.load and packed via export include_filter.
    # Audio is imported normally so AudioStreamOggVorbis resources work.

    manifest = {
        "version": "1.0.0",
        "generator": "tools/generate_hd_assets.py",
        "license": "Procedural assets generated by this project; no third-party art or audio.",
        "materials": {},
        "sky": {},
        "audio": {"music": {}, "ambience": {}},
    }

    # 1) Audio: cinematic music and ambience loops.
    for track in MUSIC:
        t0 = time.time()
        data = synth_music(track)
        path = write_audio(os.path.join(aud_dir, "music_%s" % track["id"]), data)
        manifest["audio"]["music"][track["id"]] = {
            "title": track["title"], "bpm": track["bpm"], "duration": track["seconds"],
            "file": os.path.relpath(path, OUT).replace(os.sep, "/"),
        }
        log("music %s -> %s (%.1f MB, %.1fs)" % (track["id"], os.path.basename(path), os.path.getsize(path) / 1e6, time.time() - t0))
    for amb in AMBIENCE:
        data = synth_ambience(amb)
        path = write_audio(os.path.join(aud_dir, "amb_%s" % amb["id"]), data)
        manifest["audio"]["ambience"][amb["id"]] = {
            "title": amb["title"], "duration": amb["seconds"],
            "file": os.path.relpath(path, OUT).replace(os.sep, "/"),
        }
        log("ambience %s -> %s (%.1f MB)" % (amb["id"], os.path.basename(path), os.path.getsize(path) / 1e6))

    # 2) Sky panorama.
    manifest["sky"] = make_sky(OUT, SKY_W)

    # 3) PBR texture sets until the raw target is reached.
    target = TARGET_MB * 1e6
    ceiling = MAX_MB * 1e6
    total = dir_bytes(OUT)
    log("after audio+sky: %.1f MB (target %.0f MB)" % (total / 1e6, TARGET_MB))
    idx = 0
    while total < target and idx < len(MATERIALS):
        mat = MATERIALS[idx]
        size = RES
        # If a full-resolution set would overshoot the ceiling, build it at half resolution.
        if idx > 0 and total + int(size * size * 7.1) > ceiling:
            size = max(256, size // 2)
        entry = make_texture_set(mat, size, tex_dir)
        manifest["materials"][mat["id"]] = entry
        idx += 1
        total = dir_bytes(OUT)
        log("pack now %.1f MB with %d materials" % (total / 1e6, idx))

    manifest["total_bytes"] = dir_bytes(OUT)
    manifest["target_mb"] = TARGET_MB
    with open(os.path.join(OUT, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    final = dir_bytes(OUT)
    log("DONE: %.1f MB raw, %d materials, %d music, %d ambience in %s" % (
        final / 1e6, len(manifest["materials"]), len(manifest["audio"]["music"]), len(manifest["audio"]["ambience"]), OUT))
    if final < 100e6 and TARGET_MB >= 500:
        log("ERROR: pack is below the expected size")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
