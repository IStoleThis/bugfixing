#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/vendor/llama.cpp"
REF="${LLAMA_CPP_REF:-master}"

if ! command -v xcodebuild >/dev/null 2>&1 || ! command -v cmake >/dev/null 2>&1; then
  echo "Qwen runtime build requires macOS, Xcode command-line tools, and CMake." >&2
  exit 1
fi

mkdir -p "$ROOT/vendor"
if [[ ! -d "$VENDOR/.git" ]]; then
  git clone --filter=blob:none https://github.com/ggml-org/llama.cpp.git "$VENDOR"
fi

git -C "$VENDOR" fetch origin "$REF"
git -C "$VENDOR" checkout --detach FETCH_HEAD
RESOLVED_REF="$(git -C "$VENDOR" rev-parse HEAD)"
echo "$RESOLVED_REF" > "$VENDOR/LLAMA_CPP_COMMIT"

cd "$VENDOR"
# This app uses the text-only Qwen3 Instruct model; omit the optional multimodal
# helper library, which pulls Wuffs image-decoder symbols into the iOS link.
python3 - <<'PY'
from pathlib import Path
p = Path("build-xcframework.sh")
t = p.read_text()
old = "LLAMA_BUILD_MTMD=ON"
if old not in t:
    raise SystemExit("Could not find expected LLAMA_BUILD_MTMD setting in upstream build script")
t = t.replace(old, "LLAMA_BUILD_MTMD=OFF", 1)

# The upstream XCFramework combiner still lists libmtmd.a unconditionally.
# Remove that archive too when building this text-only runtime.
mtmd_archive = '    "${base_dir}/${build_dir}/tools/mtmd/${release_dir}/libmtmd.a"\\n'
if mtmd_archive not in t:
    raise SystemExit("Could not find the unconditional libmtmd.a entry in upstream build script")
t = t.replace(mtmd_archive, "", 1)
p.write_text(t)
PY
./build-xcframework.sh ios-device

FRAMEWORK="$VENDOR/build-apple/llama.xcframework/ios-arm64/llama.framework"
if [[ ! -d "$FRAMEWORK" ]]; then
  echo "llama.xcframework was not produced at the expected iOS device path." >&2
  exit 1
fi

echo "Built llama.cpp for iOS arm64 with Metal."
echo "Resolved llama.cpp commit: $RESOLVED_REF"
echo "Framework: $FRAMEWORK"
echo "Now run your normal Theos package command. The Makefile will link and embed this framework."
