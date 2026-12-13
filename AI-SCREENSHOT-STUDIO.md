# AI Screenshot Studio

This is the first native foundation for the planned local-AI research workspace in uYouEnhanced.

## Implemented in this branch

- An **AI Screenshot Studio** entry in the uYouEnhanced settings section.
- Project creation, listing, and deletion.
- App-private project storage under `Documents/AIScreenshotStudio/`.
- Screenshot capture of the active app window into the selected project.
- Screenshot export through the iOS share sheet, allowing the user to choose a Files or other supported destination.
- A Qwen model manager screen in each project workspace.
- Download of the pinned `ggml-org/Qwen3-1.7B-GGUF` Q4_K_M model (about 1.28 GB) into app-private Application Support storage.
- SHA-256 verification of the downloaded model before it is marked installed; failed downloads are not kept.
- A project index stored as a property list. Each project has its own folder and PNG captures.

## Current limitations (not yet implemented)

- A llama.cpp runtime bridge and local chat screen are now present in source. The chat screen attempts to load the downloaded GGUF and generate replies locally. It is not usable in a packaged build until the iOS/Metal llama framework has been built and linked using the steps below, and it still requires an actual Theos build and iPhone test.
- No video search, transcript retrieval, timestamp extraction, or playback-seeking agent yet.
- Capture uses UIKit view rendering. Protected/DRM video surfaces may be blank or unavailable; this must be tested on-device.
- Screenshots are stored in the app container. Export is user initiated through the share sheet; the feature does not silently write to Photos.
- No full-device control is provided or intended. Future agent actions must be restricted to explicit allowlisted controls inside YouTube.

## Planned local model integration

The selected model is `ggml-org/Qwen3-1.7B-GGUF` in Q4_K_M quantization, pinned to repository revision `daeb8e2d528a760970442092f6bf1e55c3b659eb`. The downloader verifies SHA-256 `d2387ca2dbfee2ffabce7120d3770dadca0b293052bc2f0e138fdc940d9bc7b5` after download. The model is about 1.28 GB and is stored under `Application Support/AIScreenshotStudio/Models/`. Network access is used only to download the model; this feature does not upload prompts.

The Objective-C++ bridge uses llama.cpp's C API, a 2,048-token context, greedy decoding, and a 384-token generation cap. The chat UI loads the local model on entry and exposes an unload action to free memory. Build the official llama.cpp iOS device XCFramework before building the tweak:

```sh
# On macOS with Xcode command-line tools and CMake installed
make qwen-runtime
make package
```

`tools/build-qwen-runtime.sh` clones the official `ggml-org/llama.cpp` repository, resolves the selected ref (default `master`) to a concrete commit, records that commit in `vendor/llama.cpp/LLAMA_CPP_COMMIT`, and runs the upstream `build-xcframework.sh ios-device` Metal build. Set `LLAMA_CPP_REF` to a reviewed tag or commit to pin a known version. The upstream XCFramework script currently sets an iOS 16.4 deployment minimum, so the Qwen runtime requires iOS 16.4 or later. The generated framework is local build output and is not committed to this repository. The Makefile detects and embeds it alongside Alderis when present. The bridge compiles in a clear unavailable state when the framework headers are absent.

The first inference implementation is intentionally single-turn: chat history is not yet retained between prompts, streaming tokens are not yet displayed, and memory/performance still require validation on the iPhone 13 Pro. Do not present the model as usable for chat until that runtime is linked and tested.

## Build and device validation

This branch has not yet been built into an IPA or tested on an iPhone. Validate compilation with the repository's Theos build workflow, then test project persistence, screenshot capture, app relaunch, deletion, and export on-device. Check protected playback separately and do not promise capture where iOS/YouTube prevents it.
