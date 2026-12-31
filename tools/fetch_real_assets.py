#!/usr/bin/env python3
"""Download real CC0 models, textures and background photos for Zero Hour.

Sources:
  * Poly Haven (https://polyhaven.com) - CC0 1.0 Universal
  * KayKit Character Pack - Adventures 1.0 (Kay Lousberg) - CC0 1.0 Universal

The repository stores no binary assets. This script downloads them into
assets/real/ (git-ignored) from the fixed URLs and SHA-256 hashes in
tools/real_assets_lock.json, verifies every file, and writes
assets/real/manifest.json for the game (AssetLibrary).

Usage:
  python tools/fetch_real_assets.py                 # download + verify (CI / local build)
  python tools/fetch_real_assets.py --update-lock   # re-resolve Poly Haven API and rewrite lock
  python tools/fetch_real_assets.py --check         # verify files already on disk

Any missing file, HTTP error or hash mismatch makes the script exit with code 1
and a clear list of the failed assets.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOCK_PATH = ROOT / "tools" / "real_assets_lock.json"
SOURCES_PATH = ROOT / "tools" / "real_assets_sources.json"
OUT_DIR = ROOT / "assets" / "real"
MANIFEST_PATH = OUT_DIR / "manifest.json"
PH_API = "https://api.polyhaven.com"
PH_PAGE = "https://polyhaven.com/a/"
PH_LICENSE = "CC0-1.0"
PH_AUTHOR = "Poly Haven"
TEXTURE_MAPS = [("albedo", "Diffuse"), ("normal", "nor_gl"), ("roughness", "Rough")]
PH_TEXTURE_RES = "2k"
PH_MODEL_RES = "1k"


def http_get(url: str, retries: int = 4, timeout: int = 120) -> bytes:
    last = None
    for attempt in range(retries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "ZeroHourAssetFetcher/1.1"})
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return resp.read()
        except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError, OSError) as exc:
            last = exc
            time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(f"download failed: {url}: {last}")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def ph_files(asset_id: str) -> dict:
    return json.loads(http_get(f"{PH_API}/files/{asset_id}"))


def entry(kind: str, asset_id: str, page: str, author: str, license_name: str, files: list[dict], **extra) -> dict:
    out = {
        "kind": kind,
        "source": "polyhaven" if page.startswith("https://polyhaven.com") else "github",
        "asset_id": asset_id,
        "page": page,
        "author": author,
        "license": license_name,
        "files": files,
    }
    out.update(extra)
    return out


def resolve_polyhaven(sources: dict) -> dict:
    assets: dict = {}
    for logical, spec in sources.get("models", {}).items():
        aid = spec["polyhaven"]
        data = ph_files(aid)
        res = spec.get("res", PH_MODEL_RES)
        gltf = data.get("gltf", {}).get(res, {}).get("gltf")
        if not gltf:
            raise RuntimeError(f"Poly Haven model has no gltf {res}: {aid}")
        folder = f"models/{aid}"
        # Main entry file keeps its real name so the .gltf references stay valid.
        main_name = os.path.basename(gltf["url"].split("?")[0])
        files = [{
            "url": gltf["url"],
            "path": f"{folder}/{main_name}",
            "sha256": sha256_bytes(http_get(gltf["url"])),
            "size": int(gltf["size"]),
        }]
        for rel, info in sorted(gltf.get("include", {}).items()):
            rel = rel.replace("\\", "/").lstrip("/")
            if ".." in rel.split("/"):
                raise RuntimeError(f"unsafe include path in {aid}: {rel}")
            files.append({
                "url": info["url"],
                "path": f"{folder}/{rel}",
                "sha256": sha256_bytes(http_get(info["url"])),
                "size": int(info["size"]),
            })
        assets[logical] = entry(
            "model", aid, PH_PAGE + aid, PH_AUTHOR, PH_LICENSE, files,
            entry_file=f"{folder}/{main_name}", resolution=res,
        )
        print(f"  resolved model {logical} <- {aid} ({len(files)} files)")

    for logical, spec in sources.get("textures", {}).items():
        aid = spec["polyhaven"]
        data = ph_files(aid)
        res = spec.get("res", PH_TEXTURE_RES)
        files = []
        maps = {}
        for key, api_key in TEXTURE_MAPS:
            info = data.get(api_key, {}).get(res, {}).get("jpg")
            if not info:
                raise RuntimeError(f"Poly Haven texture {aid} has no {api_key} {res} jpg")
            rel = f"textures/{aid}/{aid}_{key}_{res}.jpgraw"
            files.append({
                "url": info["url"],
                "path": rel,
                "sha256": sha256_bytes(http_get(info["url"])),
                "size": int(info["size"]),
            })
            maps[key] = rel
        assets[logical] = entry(
            "texture", aid, PH_PAGE + aid, PH_AUTHOR, PH_LICENSE, files,
            resolution=res, maps=maps,
        )
        print(f"  resolved texture {logical} <- {aid}")

    for logical, spec in sources.get("ui", {}).items():
        aid = spec["polyhaven"]
        data = ph_files(aid)
        info = data.get("tonemapped")
        if not info:
            raise RuntimeError(f"Poly Haven HDRI {aid} has no tonemapped jpg")
        rel = f"ui/{logical}.jpgraw"
        files = [{
            "url": info["url"],
            "path": rel,
            "sha256": sha256_bytes(http_get(info["url"])),
            "size": int(info["size"]),
        }]
        assets[logical] = entry(
            "ui", aid, PH_PAGE + aid, PH_AUTHOR, PH_LICENSE, files,
            target_path=rel, width=int(spec.get("width", 1920)),
        )
        print(f"  resolved ui {logical} <- {aid}")

    for logical, spec in sources.get("characters", {}).items():
        raw = http_get(spec["url"])
        rel = f"characters/{spec['path']}"
        files = [{
            "url": spec["url"],
            "path": rel,
            "sha256": sha256_bytes(raw),
            "size": len(raw),
        }]
        assets[logical] = entry(
            "character", spec["asset_id"], spec["page"], spec["author"], spec["license"], files,
            entry_file=rel,
        )
        print(f"  resolved character {logical} <- {spec['asset_id']}")

    return {"schema": 1, "assets": assets}


def load_lock() -> dict:
    if not LOCK_PATH.exists():
        raise RuntimeError(f"lock file missing: {LOCK_PATH}")
    return json.loads(LOCK_PATH.read_text(encoding="utf-8"))


def verify_file(path: Path, item: dict) -> str:
    if not path.exists():
        return "missing"
    data = path.read_bytes()
    if len(data) != int(item["size"]):
        return f"size mismatch (got {len(data)}, expected {item['size']})"
    if sha256_bytes(data) != item["sha256"]:
        return "sha256 mismatch"
    return ""


def write_manifest(assets: dict, version: str) -> None:
    manifest: dict = {"version": version, "models": {}, "characters": {}, "textures": {}, "ui": {}}
    for logical, a in assets.items():
        kind = a["kind"]
        if kind in ("model", "character"):
            manifest[kind + "s" if kind == "model" else "characters"][logical] = {
                "file": a["entry_file"],
                "source": a["asset_id"],
                "license": a["license"],
                "author": a["author"],
                "page": a["page"],
            }
        elif kind == "texture":
            manifest["textures"][logical] = {
                "albedo": a["maps"]["albedo"],
                "normal": a["maps"]["normal"],
                "roughness": a["maps"]["roughness"],
                "source": a["asset_id"],
                "license": a["license"],
            }
        elif kind == "ui":
            manifest["ui"][logical] = {
                "file": a["target_path"],
                "source": a["asset_id"],
                "license": a["license"],
                "author": a["author"],
                "page": a["page"],
            }
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")


def resize_jpeg(data: bytes, width: int) -> bytes:
    try:
        import io
        from PIL import Image
    except Exception:
        return data
    img = Image.open(io.BytesIO(data))
    if img.width > width:
        h = max(1, round(img.height * width / img.width))
        img = img.resize((width, h), Image.LANCZOS)
    if img.mode != "RGB":
        img = img.convert("RGB")
    out = io.BytesIO()
    img.save(out, format="JPEG", quality=86, optimize=True)
    return out.getvalue()


def fetch(version: str, check_only: bool = False) -> int:
    lock = load_lock()
    assets: dict = lock.get("assets", {})
    failures: list[str] = []
    map_cache: dict[str, bytes] = {}

    for logical, a in assets.items():
        for item in a["files"]:
            dest = OUT_DIR / item["path"]
            if a["kind"] == "ui":
                dest = OUT_DIR / a["target_path"]
            if check_only:
                if a["kind"] == "ui":
                    if not dest.exists() or dest.stat().st_size == 0:
                        failures.append(f"{logical}: missing {dest}")
                else:
                    err = verify_file(dest, item)
                    if err:
                        failures.append(f"{logical}: {dest.relative_to(OUT_DIR)} {err}")
                continue
            if not dest.exists() or verify_file(dest, item):
                try:
                    data = http_get(item["url"])
                except Exception as exc:
                    failures.append(f"{logical}: {exc}")
                    continue
                if sha256_bytes(data) != item["sha256"]:
                    failures.append(
                        f"{logical}: sha256 mismatch for {item['url']} "
                        f"(expected {item['sha256'][:12]}..., got {sha256_bytes(data)[:12]}...)"
                    )
                    continue
                if a["kind"] == "ui":
                    data = resize_jpeg(data, int(a.get("width", 1920)))
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(data)
            map_cache[logical] = dest.read_bytes() if a["kind"] == "ui" else b""

    if failures:
        print("REAL ASSETS FAILED:")
        for f in failures:
            print("  - " + f)
        return 1
    if not check_only:
        write_manifest(assets, version)
        total = sum(p.stat().st_size for p in OUT_DIR.rglob("*") if p.is_file())
        print(f"REAL ASSETS OK: {len(assets)} assets, {total / 1_000_000:.1f} MB in assets/real")
    else:
        print(f"REAL ASSETS CHECK OK: {len(assets)} assets verified")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--update-lock", action="store_true", help="re-resolve Poly Haven API and rewrite the lock file")
    parser.add_argument("--check", action="store_true", help="verify already downloaded files")
    parser.add_argument("--version", default="1.1.0")
    args = parser.parse_args()

    if args.update_lock:
        sources = json.loads(SOURCES_PATH.read_text(encoding="utf-8"))
        print("Resolving real CC0 assets from Poly Haven and KayKit...")
        lock = resolve_polyhaven(sources)
        LOCK_PATH.write_text(json.dumps(lock, indent=1) + "\n", encoding="utf-8")
        print(f"Wrote {LOCK_PATH.relative_to(ROOT)} ({LOCK_PATH.stat().st_size} bytes)")
        return 0
    try:
        return fetch(args.version, check_only=args.check)
    except Exception as exc:
        print(f"REAL ASSETS FAILED: {exc}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
