# Third-Party Single-File Decoders

These two public-domain / MIT single-file audio decoders are downloaded automatically by `scripts/build_linux.sh` and `scripts/build_windows.ps1` before compiling the C++ extension:

- **`dr_mp3.h`** (mackron/dr_libs, Public Domain / MIT-0):
  `https://raw.githubusercontent.com/mackron/dr_libs/master/dr_mp3.h`
- **`stb_vorbis.c`** (nothings/stb, Public Domain / MIT):
  `https://raw.githubusercontent.com/nothings/stb/master/stb_vorbis.c`

If building offline, place both files directly in this directory (`extension/third_party/`).

CMake verifies and builds the standalone resampler from SpeexDSP 1.2.1 on
both platforms. Windows also builds static curl 8.24.0 with Schannel.
For offline builds set FETCHCONTENT_SOURCE_DIR_SPEEXDSP and, on Windows,
FETCHCONTENT_SOURCE_DIR_CURL to the corresponding extracted source trees.
