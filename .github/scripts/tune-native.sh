#!/usr/bin/env bash
# Luki2421: build Niagram's own native code for speed instead of size, tuned for
# Snapdragon 8 Gen 5 (SM8845, Oryon). Runs in CI right before Gradle, so the CMake
# files in the repository stay identical to upstream and syncs do not conflict.
#
# - every -Oz in Niagram's CMake files becomes -O2, including the per-target options
#   (the last -O flag wins, so changing only CMAKE_C_FLAGS is not enough)
# - arm64 code may use ARMv8.6 extensions that Oryon and recent Cortex-X cores have
#   (no SVE, so it also runs on Dimensity 9400+)
# Third-party libraries that come prebuilt are not affected.
set -euo pipefail

JNI=TMessagesProj/jni
FILES=(
  "$JNI/CMakeLists.txt"
  "$JNI/voip/CMakeLists.txt"
  "$JNI/twidget/twidget.cmake"
)
ARCH_FLAGS="-march=armv8.6-a+crypto+fp16+dotprod+i8mm+bf16"

for f in "${FILES[@]}"; do
  [ -f "$f" ] || { echo "::warning::$f not found, skipped"; continue; }
  before=$({ grep -o -- '-Oz' "$f" || true; } | wc -l)
  sed -i -E 's/-Oz([^A-Za-z0-9_]|$)/-O2\1/g' "$f"
  after=$({ grep -o -- '-Oz' "$f" || true; } | wc -l)
  echo "$f: -Oz -> -O2 ($before replaced, $after left)"
  if [ "$after" -ne 0 ]; then
    echo "::error::$f still has -Oz"; exit 1
  fi
done

ROOT="$JNI/CMakeLists.txt"
if ! grep -q "NIAGRAM_ARM64_TUNE" "$ROOT"; then
  # add_compile_options is inherited by every subdirectory added later (voip, libyuv, ...)
  awk -v flags="$ARCH_FLAGS" '
    { print }
    !done && /^cmake_minimum_required/ {
      print ""
      print "# NIAGRAM_ARM64_TUNE (added by .github/scripts/tune-native.sh)"
      print "if (ANDROID_ABI STREQUAL \"arm64-v8a\")"
      print "    add_compile_options(" flags ")"
      print "endif()"
      done = 1
    }' "$ROOT" > "$ROOT.tmp" && mv "$ROOT.tmp" "$ROOT"
fi
grep -q "NIAGRAM_ARM64_TUNE" "$ROOT" || { echo "::error::could not add arm64 tuning"; exit 1; }
echo "arm64 tuning: $ARCH_FLAGS"
