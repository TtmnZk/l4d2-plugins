#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEPS_DIR="${ROOT_DIR}/deps"
BUILD_DIR="${ROOT_DIR}/build/linux"
THIRD_PARTY_DIR="${ROOT_DIR}/extension/third_party"
SM_ROOT="${ROOT_DIR}/sourcemod/addons/sourcemod"

mkdir -p "${DEPS_DIR}" "${BUILD_DIR}" "${THIRD_PARTY_DIR}" "${SM_ROOT}/plugins" "${SM_ROOT}/extensions"

echo "=== [1/5] Fetching SDK dependencies ==="
if [ ! -d "${DEPS_DIR}/hl2sdk-l4d2/.git" ]; then
    git clone --depth=1 --branch l4d2 https://github.com/alliedmodders/hl2sdk.git "${DEPS_DIR}/hl2sdk-l4d2"
fi
if [ ! -d "${DEPS_DIR}/mmsource/.git" ]; then
    git clone --depth=1 --branch 1.11-dev https://github.com/alliedmodders/metamod-source.git "${DEPS_DIR}/mmsource"
fi
if [ ! -d "${DEPS_DIR}/sourcemod/.git" ]; then
    git clone --depth=1 --branch 1.11-dev https://github.com/alliedmodders/sourcemod.git "${DEPS_DIR}/sourcemod"
fi
git -C "${DEPS_DIR}/sourcemod" submodule update --init --depth=1 sourcepawn public/amtl
if [ ! -d "${DEPS_DIR}/faad2/.git" ]; then
    git clone --depth=1 https://github.com/knik0/faad2.git "${DEPS_DIR}/faad2"
fi

echo "=== [2/5] Fetching single-header audio decoders ==="
if [ ! -f "${THIRD_PARTY_DIR}/dr_mp3.h" ]; then
    curl -fsSL https://raw.githubusercontent.com/mackron/dr_libs/master/dr_mp3.h -o "${THIRD_PARTY_DIR}/dr_mp3.h"
fi
if [ ! -f "${THIRD_PARTY_DIR}/stb_vorbis.c" ]; then
    curl -fsSL https://raw.githubusercontent.com/nothings/stb/master/stb_vorbis.c -o "${THIRD_PARTY_DIR}/stb_vorbis.c"
fi

echo "=== [3/5] Building Linux 32-bit extension (voice_audio.ext.2.l4d2.so) ==="
cmake -S "${ROOT_DIR}/extension" -B "${BUILD_DIR}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DDEPS_ROOT="${DEPS_DIR}"
cmake --build "${BUILD_DIR}" -j"$(nproc)"

cp -f "${BUILD_DIR}/voice_audio.ext.2.l4d2.so" "${SM_ROOT}/extensions/voice_audio.ext.2.l4d2.so"

echo "=== [4/5] Compiling SourcePawn plugin (l4d2_voice_audio.smx) ==="
SM_ARCHIVE_NAME="$(curl -fsSL https://sm.alliedmods.net/smdrop/1.11/sourcemod-latest-linux)"
SM_BIN_DIR="${DEPS_DIR}/sm-bin-linux"
if [ ! -x "${SM_BIN_DIR}/addons/sourcemod/scripting/spcomp" ]; then
    mkdir -p "${SM_BIN_DIR}"
    curl -fsSL "https://sm.alliedmods.net/smdrop/1.11/${SM_ARCHIVE_NAME}" -o "${DEPS_DIR}/${SM_ARCHIVE_NAME}"
    tar -xzf "${DEPS_DIR}/${SM_ARCHIVE_NAME}" -C "${SM_BIN_DIR}"
fi

SPCOMP="${SM_BIN_DIR}/addons/sourcemod/scripting/spcomp"
SM_INC="${SM_BIN_DIR}/addons/sourcemod/scripting/include"

"${SPCOMP}" "${SM_ROOT}/scripting/l4d2_voice_audio.sp" \
    -i "${SM_ROOT}/scripting/include" \
    -i "${SM_INC}" \
    -o "${SM_ROOT}/plugins/l4d2_voice_audio.smx"

echo "=== [5/5] Packaging Linux release archive ==="
python3 "${ROOT_DIR}/scripts/package.py" --platform linux
echo "Done! Output in ${ROOT_DIR}/dist"
