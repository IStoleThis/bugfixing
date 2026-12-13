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
# Qwen3-VL requires llama.cpp's multimodal library (libmtmd).
# The upstream Apple framework combiner currently omits libvendor-wuffs.a,
# even though libmtmd links vendor::wuffs. Add that archive to the static merge.
python3 - <<'PY'
from pathlib import Path
p = Path("build-xcframework.sh")
t = p.read_text()
if "LLAMA_BUILD_MTMD=ON" not in t:
    raise SystemExit("Upstream build script does not enable LLAMA_BUILD_MTMD; review the new build script before continuing")
needle = '"${base_dir}/${build_dir}/vendor/hash/${release_dir}/libvendor-hash.a"'
addition = '"${base_dir}/${build_dir}/vendor/wuffs/${release_dir}/libvendor-wuffs.a"'
if addition not in t:
    if needle not in t:
        raise SystemExit("Could not find the vendor archive list in upstream build script")
    t = t.replace(needle, addition + "\\n" + needle, 1)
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
