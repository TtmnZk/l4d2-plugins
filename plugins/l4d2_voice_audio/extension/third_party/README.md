# Third-Party Single-File Decoders

These two public-domain / MIT single-file audio decoders are downloaded automatically by `scripts/build_linux.sh` and `scripts/build_windows.ps1` before compiling the C++ extension:

- **`dr_mp3.h`** (mackron/dr_libs, Public Domain / MIT-0):
  `https://raw.githubusercontent.com/mackron/dr_libs/master/dr_mp3.h`
- **`stb_vorbis.c`** (nothings/stb, Public Domain / MIT):
  `https://raw.githubusercontent.com/nothings/stb/master/stb_vorbis.c`

If building offline, place both files directly in this directory (`extension/third_party/`).
