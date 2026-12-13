#!/usr/bin/env python3
"""Package L4D2 SourceMod plugins collection into AlliedModders-compatible zip archives."""

from __future__ import annotations

import zipfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
PLUGINS_DIR = ROOT_DIR / "plugins"
DIST_DIR = ROOT_DIR / "dist"
PARTICLES = ROOT_DIR / "shared/include/l4d_plugins_particles.inc"
PARTICLES_PATH = "addons/sourcemod/scripting/include/" + PARTICLES.name

MACHINE_DIR = PLUGINS_DIR / "l4d_machine"
VOICE_DIR = PLUGINS_DIR / "l4d2_voice_audio"
WHEELCHAIR_DIR = PLUGINS_DIR / "l4d2_wheelchair"
DUAL_MAGNUM_DIR = PLUGINS_DIR / "l4d2_dual_magnum"
VOICE_ADDONS = VOICE_DIR / "sourcemod" / "addons"


def add_tree(zf: zipfile.ZipFile, src_dir: Path, prefix: str = "", exclude_suffixes: tuple[str, ...] = ()) -> None:
    if not src_dir.exists():
        return
    for path in sorted(src_dir.rglob("*")):
        if not path.is_file():
            continue
        if exclude_suffixes and path.name.lower().endswith(exclude_suffixes):
            continue
        rel = path.relative_to(src_dir).as_posix()
        arcname = f"{prefix}/{rel}" if prefix else rel
        zf.write(path, arcname)


def add_file(zf: zipfile.ZipFile, src_file: Path, arcname: str) -> None:
    if src_file.is_file():
        zf.write(src_file, arcname)


def build_bundle_zip(filename: str, exclude_suffixes: tuple[str, ...] = ()) -> Path:
    out_path = DIST_DIR / filename
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        add_tree(zf, MACHINE_DIR / "addons", "addons", exclude_suffixes)
        zf.write(PARTICLES, PARTICLES_PATH)
        add_tree(zf, MACHINE_DIR / "cfg", "cfg", exclude_suffixes)
        add_tree(zf, WHEELCHAIR_DIR / "addons", "addons", exclude_suffixes)
        add_tree(zf, WHEELCHAIR_DIR / "cfg", "cfg", exclude_suffixes)
        add_tree(zf, DUAL_MAGNUM_DIR / "addons", "addons", exclude_suffixes)
        add_tree(zf, DUAL_MAGNUM_DIR / "cfg", "cfg", exclude_suffixes)
        add_tree(zf, VOICE_ADDONS, "addons", exclude_suffixes)
        add_file(zf, ROOT_DIR / "README.md", "README.md")
        add_file(zf, MACHINE_DIR / "README.md", "docs/l4d_machine-README.md")
        add_file(zf, VOICE_DIR / "README.md", "docs/l4d2_voice_audio-README.md")
        add_file(zf, WHEELCHAIR_DIR / "README.md", "docs/l4d2_wheelchair-README.md")
        add_file(zf, DUAL_MAGNUM_DIR / "README.md", "docs/l4d2_dual_magnum-README.md")
    return out_path


def build_machine_zip(filename: str) -> Path:
    out_path = DIST_DIR / filename
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        add_tree(zf, MACHINE_DIR)
        zf.write(PARTICLES, PARTICLES_PATH)
    return out_path


def build_voice_zip(filename: str) -> Path:
    out_path = DIST_DIR / filename
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        add_tree(zf, VOICE_ADDONS, "addons")
        add_file(zf, VOICE_DIR / "README.md", "README.md")
    return out_path


def build_wheelchair_zip(filename: str) -> Path:
    out_path = DIST_DIR / filename
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        add_tree(zf, WHEELCHAIR_DIR)
        zf.write(PARTICLES, PARTICLES_PATH)
    return out_path


def build_dual_magnum_zip(filename: str) -> Path:
    out_path = DIST_DIR / filename
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        add_tree(zf, DUAL_MAGNUM_DIR)
        zf.write(PARTICLES, PARTICLES_PATH)
    return out_path


def main() -> None:
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    outputs = [
        build_bundle_zip("l4d2-plugins-all.zip"),
        build_bundle_zip("l4d2-plugins-linux.zip", exclude_suffixes=(".dll",)),
        build_bundle_zip("l4d2-plugins-windows.zip", exclude_suffixes=(".so",)),
        build_machine_zip("l4d_machine-v1.23.zip"),
        build_voice_zip("l4d2_voice_audio-all.zip"),
        build_wheelchair_zip("l4d2_wheelchair-v1.2.1.zip"),
        build_dual_magnum_zip("l4d2_dual_magnum-v1.0.0.zip"),
    ]
    for p in outputs:
        print(f"Created {p} ({p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
