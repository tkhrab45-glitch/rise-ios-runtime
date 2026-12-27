#!/bin/bash
# Builds librexgpu-xenos-metal.dylib for iOS 26 from XeniOS and the driver of AmazingSpidermaniOS.
# usage: build.sh <XeniOS source> <XeniOS iOS build> <driver folder> <ReXGlue source> <folder with librexbase and librexgpu> <output>
set -eo pipefail
XS=$1 XB=$2 D=$3 RS=$4 REX=$5 OUT=$6
OBJ=$PWD/metal-objs; mkdir -p "$OBJ"
python3 "$D/recompile.py" "$XB" "$D/shim" "$OBJ" | tee recompile.log
grep -q ' 0 failed$' recompile.log
FLAGS=$(python3 "$D/flags.py" "$XB" xenia-gpu ucode.cc)
test -n "$FLAGS"
GEN=$(dirname "$(dirname "$(find "$PWD/build" -path '*include/rex/version.h' | head -1)")")
test -f "$GEN/rex/version.h"
cd "$XB"
OBJCXX="xcrun clang++ -x objective-c++ -fblocks"
REXFLAGS="-std=gnu++23 -I$RS/include -I$GEN -I$RS/thirdparty/imgui -Wno-error"
eval xcrun clang++ "-I$D/shim" $FLAGS -c "$D/shim/host_shim.cc" -o "$OBJ/host_shim.o"
eval xcrun clang -x c $(echo "$FLAGS" | sed 's/-std=gnu++20//') "-I$XS/third_party" -c "$D/shim/stb_image_write.c" -o "$OBJ/stb_image_write.o"
for f in surface_ios metal_presenter_surface_ios; do
  eval $OBJCXX "-I$D/shim" $FLAGS -c "$XS/src/xenia/ui/ios/game/$f.mm" -o "$OBJ/$f.o"
done
for f in metal_pass_metrics metal_pass_formats; do
  eval xcrun clang++ "-I$D/shim" $FLAGS -c "$XS/src/xenia/ui/ios/gpu_lab/$f.cc" -o "$OBJ/$f.o"
done
failed=0
eval $OBJCXX "-I$D/shim" $FLAGS $REXFLAGS -c "$D/metal_driver.mm" -o "$OBJ/metal_driver.o" || failed=1
# This file must see the ImGui of the runtime, whose draw data it reads.
eval $OBJCXX "-I$RS/thirdparty/imgui" "-I$RS/include" "-I$GEN" $FLAGS -std=gnu++23 "-I$D" -Wno-error -c "$D/imgui_overlay.mm" -o "$OBJ/imgui_overlay.o" || failed=1
test $failed = 0
LIBS=()
for l in xenia-ui-metal xenia-ui xenia-base spirv2air airbc mtlb glslang-spirv fmt snappy xxhash zlib-ng; do
  f=$(find "$XB" -name "lib$l.a" | head -1)
  if [ -n "$f" ]; then LIBS+=("$f"); else echo "no lib$l.a"; fi
done
xcrun --sdk iphoneos clang++ -dynamiclib -arch arm64 -miphoneos-version-min=26.0 -dead_strip \
  -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -install_name @rpath/librexgpu-xenos-metal.dylib \
  -o "$OUT" "$OBJ"/*.o "${LIBS[@]}" "$REX/librexbase.dylib" "$REX/librexgpu.dylib" \
  -framework Foundation -framework Metal -framework MetalKit -framework MetalFX -framework QuartzCore \
  -framework UIKit -framework IOKit -framework CoreFoundation -framework CoreGraphics
ls -l "$OUT"; otool -L "$OUT"
