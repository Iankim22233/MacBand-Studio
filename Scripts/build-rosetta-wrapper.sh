#!/bin/bash
# Builds the Intel (x86_64) VST3 host used for plugins that have no Apple-silicon code.
# Usage: Scripts/build-rosetta-wrapper.sh <output-folder>   (writes MBVST3Wrapper and MBVST3Scan into it)
#
# The binary is a loadable bundle containing the same VST3 host the app uses (MBVST3AudioUnit + the Steinberg
# hosting sources). MacBand wraps it in a tiny .component per Intel-only plugin; macOS then runs it in its own
# audio-unit hosting process under Rosetta and passes audio, MIDI and the editor window across.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:?output folder}"
SDK=Sources/CVST3Host/vst3sdk
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
FLAGS=(-arch x86_64 -mmacosx-version-min=14.0 -fobjc-arc -std=c++17 -DRELEASE=1 -O2
       -Wno-deprecated-declarations -Wno-unused-parameter -I"$SDK" -ISources/CVST3Host/include)
# the SDK source list lives in Package.swift
SOURCES=(Sources/CVST3Host/MBVST3AudioUnit.mm)
while IFS= read -r f; do SOURCES+=("$SDK/$f"); done < <(grep -oE '"(pluginterfaces|base|public\.sdk)/[^"]+"' Package.swift | tr -d '"')
i=0
for f in "${SOURCES[@]}"; do
  i=$((i+1))
  xcrun clang++ "${FLAGS[@]}" -c "$f" -o "$WORK/$i.o" &
  # compile a handful at a time
  if (( i % 6 == 0 )); then wait; fi
done
wait
mkdir -p "$OUT"
LIBS=(-framework AudioToolbox -framework AVFoundation -framework AppKit -framework CoreAudioKit -framework CoreMIDI -framework Foundation -framework CoreGraphics)
xcrun clang++ "${FLAGS[@]}" -c Scripts/rosetta/rosetta_au.mm -o "$WORK/rosetta_au.o.x"
xcrun clang -arch x86_64 -mmacosx-version-min=14.0 -O2 -Wno-deprecated-declarations -c Scripts/rosetta/rebind.c -o "$WORK/rebind.o.x"
xcrun clang++ -arch x86_64 -mmacosx-version-min=14.0 -fobjc-arc -bundle -o "$OUT/MBVST3Wrapper" "$WORK/rosetta_au.o.x" "$WORK/rebind.o.x" "$WORK"/*.o "${LIBS[@]}"
# command-line scanner: lists the classes in an Intel VST3 (the app itself can't load one)
xcrun clang++ "${FLAGS[@]}" -c Scripts/rosetta/scan_main.mm -o "$WORK/scan_main.o.x"
xcrun clang++ -arch x86_64 -mmacosx-version-min=14.0 -o "$OUT/MBVST3Scan" "$WORK/scan_main.o.x" "$WORK"/*.o "${LIBS[@]}"
lipo -archs "$OUT/MBVST3Wrapper" | grep -q x86_64
echo "Built $OUT/MBVST3Wrapper and MBVST3Scan"
