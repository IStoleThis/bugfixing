# AI Screenshot Studio

The feature is being developed as an on-device visual research workspace for engine and component analysis.

## Implemented foundation

- AI Screenshot Studio entry in the YouTube tweak settings.
- Project creation, listing and deletion.
- App-private project storage under `Documents/AIScreenshotStudio/`.
- Screenshot capture of the active YouTube app window into a project.
- Screenshot export through the iOS share sheet; no silent Photos writes.
- Qwen3-VL model manager with sequential downloads of the language model and matching vision encoder.
- SHA-256 verification for both downloaded GGUF files.
- Qwen3-VL chat UI with an image attachment picker for PNG/JPEG screenshots.
- Direct project flow: choose a saved screenshot from a project and open it in Qwen3-VL for local analysis.
- Objective-C++ llama.cpp multimodal runtime integration using `libmtmd` image tokenization and evaluation.

## Selected local model

- Model: `Qwen/Qwen3-VL-2B-Instruct-GGUF`
- Language model: `Qwen3VL-2B-Instruct-Q4_K_M.gguf` (about 1.11 GB)
- Vision encoder: `mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf` (about 445 MB)
- Both files are pinned to the same Hugging Face repository revision and SHA-256 checked after download.
- Combined download: about 1.56 GB.
- License: Apache 2.0.

Both files are stored under the app's Application Support model directory. Network access is used only to download model files; prompts and screenshots are intended to remain on-device.

## Multimodal iOS runtime

The runtime requires the llama.cpp iOS device XCFramework with `libmtmd` enabled. The build helper clones the official llama.cpp source and adjusts the upstream XCFramework archive merge to include the Wuffs static archive required by `libmtmd`.

On a macOS/Xcode runner:

```sh
make qwen-runtime
make package
```

The upstream framework build currently targets iOS 16.4 or later. The repository's normal IPA build also requires its existing decrypted YouTube IPA input. The Qwen framework workflow builds only the runtime framework; it does not produce the full YouTube IPA.

## Measurement limitations and planned workflow

Qwen3-VL can interpret images and identify visible engine features, but it cannot derive reliable physical dimensions from an uncalibrated screenshot. Real-world measurement requires a known scale in the same image (ruler, calibrated target, or known reference spacing) and ideally a near-perpendicular view. Perspective correction and image-processing measurement tools will be added separately.

The assistant must label measurements as:
- **Measured**: derived from a calibrated image with stated scale and method.
- **Estimated**: visual approximation, not suitable for machining.
- **Unknown**: no valid scale or sufficient image evidence.

For cylinder-head work, all critical machining dimensions must be confirmed with physical metrology, OEM drawings or validated CAD data. AI output is a research aid, not a machining specification.

## Current validation status

The model manager and runtime integration have been committed, but the updated multimodal framework build has not yet passed GitHub Actions and the app has not yet been built/tested on the iPhone 13 Pro. Do not treat the vision chat as working until the framework build, Theos build, model load and actual screenshot inference are all verified.

Capture still uses UIKit view rendering. Protected/DRM video surfaces may be blank or unavailable. No full-device control is provided; future agent actions remain restricted to explicit allowlisted YouTube-app capabilities.
