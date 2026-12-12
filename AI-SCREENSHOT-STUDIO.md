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

- The Qwen GGUF can now be downloaded and managed locally, but it is **not yet loaded for inference**. The llama.cpp iOS/Metal runtime is not yet linked, and there is no working AI chat yet.
- No video search, transcript retrieval, timestamp extraction, or playback-seeking agent yet.
- Capture uses UIKit view rendering. Protected/DRM video surfaces may be blank or unavailable; this must be tested on-device.
- Screenshots are stored in the app container. Export is user initiated through the share sheet; the feature does not silently write to Photos.
- No full-device control is provided or intended. Future agent actions must be restricted to explicit allowlisted controls inside YouTube.

## Planned local model integration

The selected model is `ggml-org/Qwen3-1.7B-GGUF` in Q4_K_M quantization, pinned to repository revision `daeb8e2d528a760970442092f6bf1e55c3b659eb`. The downloader verifies SHA-256 `d2387ca2dbfee2ffabce7120d3770dadca0b293052bc2f0e138fdc940d9bc7b5` after download. The model is about 1.28 GB and is stored under `Application Support/AIScreenshotStudio/Models/`. Network access is used only to download the model; this feature does not upload prompts.\n\nThe inference runtime is still outstanding: integrate a pinned llama.cpp iOS/Metal build into this Theos tweak, implement safe load/unload and bounded-context generation, and validate memory use on an iPhone 13 Pro. Do not present the model as usable for chat until that runtime is linked and tested.

## Build and device validation

This branch has not yet been built into an IPA or tested on an iPhone. Validate compilation with the repository's Theos build workflow, then test project persistence, screenshot capture, app relaunch, deletion, and export on-device. Check protected playback separately and do not promise capture where iOS/YouTube prevents it.
