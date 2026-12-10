#!/usr/bin/env bash
# Builds the harness engine, engine/golpo_qjs.wasm: the app's sandbox shim
# (packages/golpo_plugin_host/native/golpo_qjs.c) and the vendored, locally
# patched quickjs-ng amalgam, compiled to WebAssembly with Emscripten in a
# container pinned by digest (podman only). Then records engine/provenance.json
# and regenerates src/harness/engine-constants.g.ts.
#
# Usage: packages/plugin_sdk/scripts/build-engine.sh   (or: npm run build:engine)
# Needs podman and, the first time, network access to pull the image. The
# compile itself runs with --network=none. Nothing here runs on install or in
# `npm run check`: the check (scripts/check-engine.mjs) only compares hashes,
# so it needs no toolchain. See docs/third-party-native.md.
set -euo pipefail

# Emscripten 7.0.4, multi-arch index digest (linux/arm64 and linux/amd64).
IMAGE_TAG="docker.io/emscripten/emsdk:7.0.4"
IMAGE_DIGEST="sha256:b464d7ebaa6bd9998343abb6d79151d7c4ad3ed652113dccb3d4bd33fe2b8f8d"
IMAGE="$IMAGE_TAG@$IMAGE_DIGEST"

SDK="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$SDK/../.." && pwd)"
NATIVE="packages/golpo_plugin_host/native"

# The local engine patches must already be in the vendored sources (they are
# applied by tools/quickjs/update.sh). Refuse to build an unpatched engine.
for p in "$ROOT"/tools/quickjs/patches/*.patch; do
  [[ -e "$p" ]] || continue
  if ! git -C "$ROOT" apply --check --reverse "$p" 2>/dev/null; then
    echo "error: $(basename "$p") is not applied to $NATIVE/quickjs" >&2
    exit 1
  fi
done

# Linear memory is fixed (no growth) and sized from the shared limits: the
# plugin heap limit plus a reserve for what the shim allocates outside the
# counted heap (result and host-queue buffers, at most a few MiB), the
# allocator's own overhead and the shadow stack. The stack holds the plugin
# stack limit plus the shim's STACK_MARGIN (128 KiB) with room to spare.
read -r HEAP STACK_LIMIT < <(node -e '
  const l = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).limits.sandbox;
  console.log(l.pluginHeapLimitBytes, l.pluginStackLimitBytes);' "$SDK/policy/limits.json")
MIB=$((1 << 20))
STACK_SIZE=$(( (STACK_LIMIT * 2 + MIB - 1) / MIB * MIB ))
(( STACK_SIZE < MIB )) && STACK_SIZE=$MIB
MEMORY=$(( (HEAP + 32 * MIB + STACK_SIZE + MIB - 1) / MIB * MIB ))

# Every golpo_qjs_* function of the shim's header, plus the glue's exports.
EXPORTS="$(grep -oE '\bgolpo_qjs_[a-z_]+\(' "$ROOT/$NATIVE/golpo_qjs.h" | tr -d '(' | sort -u |
  sed 's/^/_/' | tr '\n' ',')_golpo_wasm_engine_version,_golpo_wasm_alloc,_golpo_wasm_free,_golpo_wasm_layout"

# Flags (each one is recorded in provenance.json):
#   -O2 -std=gnu11 -fno-strict-aliasing -w -DNDEBUG: as the app's release build
#     (hook/build.dart); QJS_BUILD_LIBC and BUILDING_QJS_SHARED stay undefined.
#   -g0 -ffile-prefix-map: no debug info and no build paths in the binary.
#   --no-entry -sSTANDALONE_WASM: a plain module with no JavaScript glue; its
#     only imports are the few WASI functions the loader provides (clock,
#     random, a no-op fd_write, proc_exit), checked by the loader one by one.
#   -sFILESYSTEM=0: no Emscripten file system; there is no network or
#     environment code in a standalone module either.
#   -sALLOW_MEMORY_GROWTH=0 -sINITIAL_MEMORY -sSTACK_SIZE: fixed memory.
#   -sABORTING_MALLOC=0: a failed malloc returns NULL (the shim then faults
#     the sandbox with GOLPO_QJS_E_MEMORY) instead of aborting the module.
#   -sSUPPORT_LONGJMP=0: QuickJS needs no setjmp/longjmp.
#   no -pthread, no MAIN_MODULE/SIDE_MODULE: single-threaded, no dynamic linking.
FLAGS=(
  -O2 -std=gnu11 -fno-strict-aliasing -w -DNDEBUG -g0
  -ffile-prefix-map=/src/=
  -I "/src/$NATIVE" -I "/src/$NATIVE/quickjs"
  --no-entry
  -sSTANDALONE_WASM=1
  -sFILESYSTEM=0
  -sALLOW_MEMORY_GROWTH=0
  "-sINITIAL_MEMORY=$MEMORY"
  "-sSTACK_SIZE=$STACK_SIZE"
  -sABORTING_MALLOC=0
  -sSUPPORT_LONGJMP=0
  -sERROR_ON_UNDEFINED_SYMBOLS=1
  "-sEXPORTED_FUNCTIONS=$EXPORTS"
)
SOURCES=(
  "/src/$NATIVE/quickjs/quickjs-amalgam.c"
  "/src/$NATIVE/golpo_qjs.c"
  "/src/packages/plugin_sdk/engine/src/golpo_qjs_wasm.c"
)

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

podman image exists "$IMAGE" || podman pull "$IMAGE"
EMCC_VERSION="$(podman run --rm --network=none "$IMAGE" emcc --version | head -1)"
podman run --rm --network=none \
  -v "$ROOT:/src:ro" -v "$OUT:/out" -w /tmp \
  "$IMAGE" emcc "${FLAGS[@]}" "${SOURCES[@]}" -o /out/golpo_qjs.wasm

mkdir -p "$SDK/engine"
cp "$OUT/golpo_qjs.wasm" "$SDK/engine/golpo_qjs.wasm"

FLAGS_JSON="$(printf '%s\n' "${FLAGS[@]}" | node -e '
  const lines = require("fs").readFileSync(0, "utf8").split("\n").filter(Boolean);
  console.log(JSON.stringify(lines));')"
node "$SDK/scripts/engine-provenance.mjs" --write \
  --image "$IMAGE" --emcc "$EMCC_VERSION" --flags "$FLAGS_JSON" \
  --memory "$MEMORY" --stack "$STACK_SIZE"
echo "built $SDK/engine/golpo_qjs.wasm ($(wc -c < "$SDK/engine/golpo_qjs.wasm" | tr -d ' ') bytes)"
