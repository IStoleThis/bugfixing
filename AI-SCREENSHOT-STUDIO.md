# AI Screenshot Studio

This is the first native foundation for the planned local-AI research workspace in uYouEnhanced.

## Implemented in this branch

- An **AI Screenshot Studio** entry in the uYouEnhanced settings section.
- Project creation, listing, and deletion.
- App-private project storage under `Documents/AIScreenshotStudio/`.
- Screenshot capture of the active app window into the selected project.
- Screenshot export through the iOS share sheet, allowing the user to choose a Files or other supported destination.
- A project index stored as a property list. Each project has its own folder and PNG captures.

## Current limitations (not yet implemented)

- No Qwen model is bundled or loaded yet. The current screen is a project/screenshot foundation, not a working AI chat.
- No video search, transcript retrieval, timestamp extraction, or playback-seeking agent yet.
- Capture uses UIKit view rendering. Protected/DRM video surfaces may be blank or unavailable; this must be tested on-device.
- Screenshots are stored in the app container. Export is user initiated through the share sheet; the feature does not silently write to Photos.
- No full-device control is provided or intended. Future agent actions must be restricted to explicit allowlisted controls inside YouTube.

## Planned local model integration

The intended runtime is a local on-device Qwen model, with no cloud inference. A model download may require network access, but prompts and inference should remain on-device. The next engineering step is to select and pin a compatible Qwen GGUF model and llama.cpp iOS/Metal build, then add a model manager (download, verify, storage, load/unload, context limits, and memory warnings). Do not enable model-dependent UI until the runtime is actually present and tested on supported devices.

## Build and device validation

This branch has not yet been built into an IPA or tested on an iPhone. Validate compilation with the repository's Theos build workflow, then test project persistence, screenshot capture, app relaunch, deletion, and export on-device. Check protected playback separately and do not promise capture where iOS/YouTube prevents it.
