#!/usr/bin/env python3
"""
Packages L4D2 Voice Audio into standard AlliedModders-compatible release archives.
Output layout inside each zip:
  addons/sourcemod/plugins/l4d2_voice_audio.smx
  addons/sourcemod/extensions/voice_audio.autoload
  addons/sourcemod/extensions/voice_audio.ext.2.l4d2.so   (linux / all)
  addons/sourcemod/extensions/voice_audio.ext.2.l4d2.dll  (windows / all)
  addons/sourcemod/configs/l4d2_voice_audio.cfg
  addons/sourcemod/gamedata/l4d2_voice_audio.games.txt
  addons/sourcemod/translations/l4d2_voice_audio.phrases.txt
  addons/sourcemod/scripting/l4d2_voice_audio.sp
  addons/sourcemod/scripting/include/voice_audio.inc
  README.md
"""

import argparse
import os
import sys
import zipfile


ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SM_ROOT = os.path.join(ROOT, "sourcemod")
EXT_DIR = os.path.join(SM_ROOT, "addons", "sourcemod", "extensions")
PLUGINS_DIR = os.path.join(SM_ROOT, "addons", "sourcemod", "plugins")
DIST_DIR = os.path.join(ROOT, "dist")

COMMON_FILES = [
    ("README.md", "README.md"),
    ("sourcemod/addons/sourcemod/extensions/voice_audio.NOTICES.txt", "addons/sourcemod/extensions/voice_audio.NOTICES.txt"),
    ("sourcemod/addons/sourcemod/extensions/voice_audio.autoload", "addons/sourcemod/extensions/voice_audio.autoload"),
    ("sourcemod/addons/sourcemod/configs/l4d2_voice_audio.cfg", "addons/sourcemod/configs/l4d2_voice_audio.cfg"),
    ("sourcemod/addons/sourcemod/gamedata/l4d2_voice_audio.games.txt", "addons/sourcemod/gamedata/l4d2_voice_audio.games.txt"),
    ("sourcemod/addons/sourcemod/translations/l4d2_voice_audio.phrases.txt", "addons/sourcemod/translations/l4d2_voice_audio.phrases.txt"),
    ("sourcemod/addons/sourcemod/scripting/l4d2_voice_audio.sp", "addons/sourcemod/scripting/l4d2_voice_audio.sp"),
    ("sourcemod/addons/sourcemod/scripting/include/voice_audio.inc", "addons/sourcemod/scripting/include/voice_audio.inc"),
]


def build_archive(platform: str, allow_missing_binaries: bool = False) -> str:
    os.makedirs(DIST_DIR, exist_ok=True)
    zip_name = f"l4d2_voice_audio-{platform}.zip"
    zip_path = os.path.join(DIST_DIR, zip_name)

    files_to_add = list(COMMON_FILES)

    smx_rel = "sourcemod/addons/sourcemod/plugins/l4d2_voice_audio.smx"
    smx_abs = os.path.join(ROOT, smx_rel)
    if os.path.isfile(smx_abs):
        files_to_add.append((smx_rel, "addons/sourcemod/plugins/l4d2_voice_audio.smx"))
    elif not allow_missing_binaries:
        raise FileNotFoundError(f"Compiled plugin missing: {smx_abs}")

    if platform in ("linux", "all"):
        so_rel = "sourcemod/addons/sourcemod/extensions/voice_audio.ext.2.l4d2.so"
        so_abs = os.path.join(ROOT, so_rel)
        if os.path.isfile(so_abs):
            files_to_add.append((so_rel, "addons/sourcemod/extensions/voice_audio.ext.2.l4d2.so"))
        elif not allow_missing_binaries:
            raise FileNotFoundError(f"Linux extension binary missing: {so_abs}")

    if platform in ("windows", "all"):
        dll_rel = "sourcemod/addons/sourcemod/extensions/voice_audio.ext.2.l4d2.dll"
        dll_abs = os.path.join(ROOT, dll_rel)
        if os.path.isfile(dll_abs):
            files_to_add.append((dll_rel, "addons/sourcemod/extensions/voice_audio.ext.2.l4d2.dll"))
        elif not allow_missing_binaries:
            raise FileNotFoundError(f"Windows extension binary missing: {dll_abs}")

    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for src_rel, arc_name in files_to_add:
            src_abs = os.path.join(ROOT, src_rel)
            if not os.path.isfile(src_abs):
                raise FileNotFoundError(f"Required file missing: {src_abs}")
            zf.write(src_abs, arcname=arc_name)

    print(f"Created package: {zip_path} ({len(files_to_add)} files)")
    return zip_path


def main() -> int:
    parser = argparse.ArgumentParser(description="Package L4D2 Voice Audio release archives")
    parser.add_argument(
        "--platform",
        choices=["linux", "windows", "all"],
        default="all",
        help="Target archive variant to generate",
    )
    parser.add_argument(
        "--allow-missing-binaries",
        action="store_true",
        help="Allow packaging without compiled .so/.dll/.smx (dry-run check)",
    )
    args = parser.parse_args()

    if args.platform == "all":
        variants = ["linux", "windows", "all"]
        for v in variants:
            # Skip missing platform archive only if dry-run wasn't asked? No, build all requested.
            so_ok = os.path.isfile(os.path.join(EXT_DIR, "voice_audio.ext.2.l4d2.so"))
            dll_ok = os.path.isfile(os.path.join(EXT_DIR, "voice_audio.ext.2.l4d2.dll"))
            if v == "linux" and not so_ok and not args.allow_missing_binaries:
                continue
            if v == "windows" and not dll_ok and not args.allow_missing_binaries:
                continue
            if v == "all" and (not so_ok or not dll_ok) and not args.allow_missing_binaries:
                continue
            build_archive(v, args.allow_missing_binaries)
    else:
        build_archive(args.platform, args.allow_missing_binaries)

    return 0


if __name__ == "__main__":
    sys.exit(main())
