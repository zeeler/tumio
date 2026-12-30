[English](README_EN.md) | [简体中文](README.md)

# Tumio (图苗) v0.5.0

> **System requirements**
>
> - Uses local models with MLX; currently supports **macOS 15+ only** and requires **Apple Silicon (M1 or later)**.
> - **Memory**: 24GB minimum to start (required for 4-bit models), with **32GB or more recommended**; 8-bit models need at least 32GB, and 48GB gives more headroom.

A macOS image-generation app for local Qwen-Image and FLUX 3 models, built with a SwiftUI front end and a Python/MFLUX back end.

The app interface is currently in Chinese; English UI labels in this document are translations for reference. This repository contains source code, build scripts, and documentation only; model weights are not included.

## Features

- Scans locally installed models at launch and opens the first-run setup guide when no usable model is found.
- First-run setup checks Apple Silicon, unified memory, disk space, and the Python / MLX / MFLUX runtime; you choose and download a model only after the runtime is ready.
- **Model Center**: installed and downloadable models, setting the default model, download progress, cancel/resume, and deletion of app-managed models.
- **Model update check**: checks only the default model's upstream repositories and newer releases in the same series. Compatible updates can be downloaded and replaced; unsupported new architectures are reported without replacing the current model.
- **Automatic app updates**: checks GitHub Releases at launch and periodically while running (at most 3 checks per day). When a new version is found, it shows “发现新版本” and an “更新” button next to Settings; clicking downloads, verifies, replaces the app, and relaunches it.
- **System Check**: Apple chip, CPU/GPU core counts, unified memory, macOS version, architecture, Metal, free disk space, Python/MLX/MFLUX status, and a recommended model for this Mac.
- **Default-model protection**: if the default model is unavailable, the app automatically falls back to another installed, usable model and notifies you.
- 0–6 reference images: 0 images for text-to-image, 1–6 images for reference-image editing. The order affects the result.
- Prompt auto-optimization for reference-image editing uses only the vision encoder built into Qwen-Image-2.1. No separate optimizer model is needed or offered for download. FLUX 3 uses full-scene descriptions and does not run this Qwen-specific review.
- Prompt input is a single choice between **Type** and **Import file**. Once selected, the other mode is disabled and grayed out; click **Choose again** to switch. Typed prompts are editable; imported prompts are read-only.
- Generation shows stage/denoising-step progress and a simple log. The result is previewed on the right and can be revealed in Finder.
- Below the result image, the app shows elapsed time, peak MLX memory, average CPU cores and CPU time, average/peak GPU utilization, step count, resolution, and the model name.
- The left workspace and right result preview have equal width and height.
- Default output directory: `~/Pictures/Tumio/`.

## Model catalog

The catalog contains the Qwen-Image-2.1 and FLUX 3 Image Klein models currently supported by the app:

| Model | Quantization | Size (approx.) | Notes |
|---|---|---|---:|
| Qwen-Image-2.1 · ChatR Omni 4-bit | 4-bit | 11.98GB | Community uncensored Omni fine-tune based on Qwen-Image-2.1; 4/8/35 steps; supports reference-image editing |
| Qwen-Image-2.1 Turbo 4-bit | 4-bit | 9.96GB | Official 8-step distilled model; standard weights |
| Qwen-Image-2.1 Turbo 8-bit | 8-bit | 17.79GB | Higher precision; marked “optional, test first” on 32GB machines and not auto-recommended |
| FLUX 3 Image Klein 4-bit | 4-bit | 5.33GB | Black Forest Labs 5.6B text-to-image/reference-image editing; 16 steps; MFLUX community prequantization |
| FLUX 3 Image Klein 8-bit | 8-bit | 9.92GB | Higher precision; test first on 32GB machines, more comfortable on 48GB |

The default recommendation is **Qwen-Image-2.1 · ChatR Omni 4-bit**. It is a community uncensored Omni fine-tune of Qwen-Image-2.1, not the official release; the official Turbo model can be downloaded from the list below. On 32GB machines, 8-bit models are not auto-recommended.

### FLUX 3 Image Klein

- 5.6B parameters; supports text-to-image, single-reference editing, and multi-reference composition (the model supports up to 10 images; the app UI currently limits this to 6).
- Uses the MFLUX community prequantized repositories: 4-bit is about 5.33GB and 8-bit about 9.92GB. These are not official conversions, and the original FLUX Kommunity License still applies. The official source repositories are gated, while the community quantized repositories can be downloaded directly.
- Uses **16 steps**. As a distilled model it does not need guidance or negative prompts. Width and height must be multiples of 16 (all current app output ratios satisfy this).
- The prompt style is a **complete scene description** (subject, clothing, pose, background, lens, lighting), not Qwen's `<image1>` tags. The app updates the on-screen hint when you switch models. FLUX 3 does not run Qwen's “reference-image prompt auto-optimization”; that toggle applies only to Qwen models.
- Speed varies widely: MFLUX documentation reports about 105 seconds for q4, 1024², 16 steps on an M4 Pro with 64GB. On our **M1 Max 32GB** test machine, q4, 512×768, 16 steps with 3 reference images took about **785 seconds (~13 minutes)**, with a 9.48GB peak. Machines with 32GB memory mark FLUX 3 as “optional, test first”; an M4 with 48GB is more comfortable. You can try `float16 compute` in Advanced settings; it may help on M1 chips.

### FLUX 3 uncensored variant survey

As of 2026-12-28, no uncensored **complete image model** for FLUX 3 Image Klein was found; the DiT is still using official weights. The community “Uncensored” releases found so far mainly modify:

- [AtomicChat/FLUX-3-Image-Klein-TE-Uncensored-GGUF](https://huggingface.co/AtomicChat/FLUX-3-Image-Klein-TE-Uncensored-GGUF): only changes the refusal direction of the Qwen3-VL-4B text encoder; GGUF. It notes that this does not change image safety filtering, because the open image model has no filter itself.
- [AtomicChat/FLUX-3-Image-Klein-pup-Uncensored-GGUF](https://huggingface.co/AtomicChat/FLUX-3-Image-Klein-pup-Uncensored-GGUF): only changes the 9B prompt upsampler; GGUF.
- [webmp3/Sakura-FLUX.3-Image-Klein-TextEncoder-Uncensored-GGUF](https://huggingface.co/webmp3/Sakura-FLUX.3-Image-Klein-TextEncoder-Uncensored-GGUF): another text-encoder-only variant.

These are GGUF/llama.cpp variants and are not complete image models. The app uses MFLUX's MLX q4/q8 weight-loading path, so they cannot be used directly and are **not included in the model list**. In addition, the FLUX Kommunity License prohibits circumventing BFL's protection measures; verify the license before deployment.

## Model update check

The **Model update** card at the top of Settings → Model checks only the **current default model**, not all installed models. It queries Hugging Face, ModelScope, and Civitai. The current model's weights and LoRA are hosted on Hugging Face; official releases from the same series are checked across all three sites.

- **Current-model update**: compares the latest commits of the default model's upstream repositories (for example, ChatR Omni's main model and Turbo LoRA) and looks for a newer repository/version of the same fine-tune. After confirmation, **Download and replace** downloads to a staging directory, verifies the files, and then replaces the app-managed model. Image generation is unavailable while the update is running. If replacement fails, the original model is retained. If the current model comes from `chatr_mlx`, the new version is installed into the app's model directory and takes priority; the old cache is not deleted.
- **Same-series newer versions**: also checks official higher-version releases, such as a new generation in the Qwen-Image family (for example Qwen-Image-3) or a newer FLUX version. These are currently reported with a link to the model page, without overwriting the installed model. A new generation may use a new runtime architecture and needs a compatible MFLUX build plus Tumio support before it can be downloaded and replaced safely.
- Update results live only in the current UI state; each **Check for updates** click queries again. The check reads public metadata only and downloads no model weights.

![Model update check](docs/tumio-model-updates-v040.png)

## Automatic app updates

Starting with v0.5.0, Tumio checks for and installs its own updates through GitHub Releases:

- Checks about 3 seconds after launch and every 4 hours while the app is running.
- Startup and periodic checks together make at most 3 network checks per calendar day. The count is stored in user preferences; once exhausted, no more checks run until the next day.
- Queries `https://api.github.com/repos/zeeler/tumio/releases` and selects the highest stable release (not draft, not prerelease) that is newer than the current version. Tags use the form `vX.Y.Z`.
- When an update exists, the top-right corner of the main window shows **“发现新版本 vX.Y.Z”** and an **“更新”** button next to the Settings button, without an interruptive dialog.
- Clicking **更新** downloads `Tumio-X.Y.Z.zip` and validates the SHA-256 (`Tumio-X.Y.Z.zip.sha256` or the GitHub asset digest), bundle ID, version, minimum macOS version, and `codesign --verify --deep --strict`. After validation, an independent update helper waits for the app to exit, replaces the current `Tumio.app`, and reopens it. If replacement fails, the previous version is restored.
- Updates are not installed while the app is generating images, downloading/updating models, or preparing the runtime; clicking **更新** then asks you to try again later. During the update download/install, no new generation or model operation can start.
- If the app is running from a read-only location (for example a Gatekeeper App Translocation directory), the app tells you to move `Tumio.app` to a writable directory such as Applications first.

**Versions v0.4.0 and earlier do not include the updater**; install v0.5.0 manually once. Later versions can then be installed automatically.

Builds currently use ad-hoc signing. Update packages come from GitHub Releases and are checked with the SHA-256 published in the release assets plus code-signature integrity verification; this protects against damaged downloads. For wider public distribution, use a stable Developer ID signature and notarization, or Sparkle with EdDSA-signed updates for stronger release-chain verification.

### Publishing a release

`scripts/release.sh` builds the app, creates the ZIP and `.sha256`, creates and pushes the `vX.Y.Z` tag, and creates a GitHub Release with the logged-in GitHub CLI (uploading both the ZIP and checksum):

```bash
# Commit the version and README changes, then push to main first.
RELEASE_NOTES_FILE=/path/to/notes.md ./scripts/release.sh
```

## Model storage

- An existing Qwen-Image-2.1 · ChatR Omni 4-bit + LoRA installation under `chatr_mlx/hf_cache` is detected in place as installed; it is not copied or downloaded again.
- Newly downloaded models are stored under `~/Library/Application Support/Tumio/Models/`.
- The default model is stored in user preferences; model scan results and download tasks live in the app's `Tumio/` Application Support directory.
- Downloads use the local `huggingface_hub`. The default **Auto speed test** checks the availability and speed of official Hugging Face, hf-mirror.com, and hf-mirror.net before each download, prefers the fastest source, and automatically falls back on failure.
- Downloading starts only after you click **Download and install**. Image generation does not need a network connection.
- You can pin the official Hugging Face source, hf-mirror.com, hf-mirror.net, or a custom mirror in Settings → General → Download source.

### Download sources in mainland China

Official Hugging Face may be unreachable or slow on some networks in mainland China. ModelScope hosts official Qwen-Image-2.1/Turbo mirrors, but no mirror of the ChatR Omni and mflux-community quantized repositories used by this app was found, so it is not used as a download source for these models. The current strategy is:

- Auto speed test does not assume a mainland-China source is always fastest; whichever source measures fastest is used.
- The official source and the two community mirrors are fallbacks for one another. If a download fails, the app retries the next source in speed-test order.
- The community mirrors (hf-mirror.com / hf-mirror.net) are not official Hugging Face services. You can switch back to the official source or enter a custom URL in Settings.
- Xet is disabled when using mirrors, to avoid download failures where a mirror does not proxy Xet object storage.

## Startup and system check

- A lightweight model scan runs at launch. If the default model is missing or corrupt but another installed model is available, the app falls back automatically and notifies you.
- With no models installed, the first-run setup guide appears (nothing is downloaded automatically).
- Python/MLX/MFLUX are checked at launch and when System Check is opened; the first check may request access to the Documents folder.
- Settings has three tabs: **Model / System Check / General**.

## Generation metrics

The following appear below the result image:

- **Total time** in seconds, including model loading and saving, with generation and loading times listed separately;
- **Peak memory**: peak unified memory allocated by MLX (not the machine's remaining memory);
- **Average CPU**: CPU time of the backend process divided by total elapsed time, in equivalent CPU cores; CPU time is also shown;
- **GPU utilization**: during generation the app reads whole-machine GPU utilization from `IOAccelerator PerformanceStatistics` every 0.5 seconds and shows the average and peak. It includes display and other GPU work happening at the same time, so it is labeled “whole machine”;
- The step count, output resolution, and model name for this run.

These measurements live only in the current UI state; nothing is written to disk or sent over the network.

### Pose priority and bag/accessory reassignment

When a clothing flat-lay and a pose reference disagree about left/right placement, use this priority:

1. **The pose reference wins**: it determines stance, legs, arms, and which hand is on the hip or hanging naturally. Do not mirror it, and do not change the pose to fit a bag.
2. **The clothing reference controls item appearance only**: the style, material, and color of the clothing, shoes/socks, bag, and sunglasses come from `<image2>`. A bag on the left side of a flat-lay does not mean it must stay on the left in the final image.
3. **Bags and accessories follow the pose**: if the flat-lay bag is on the same side as the hand on the hip, move it to the opposite shoulder or the free hand, and state its final position clearly in the prompt.
4. **Describe hand sides from the viewer's perspective**: use “the hand on the viewer's left/right” or “the same side as in the pose reference” instead of anatomical left/right, which can mirror the pose. If you cannot confirm the side, write “follow the pose reference exactly; do not mirror”.

With these rules in place, the built-in vision encoder's measured output explicitly says: “the hand on the viewer's left is on the hip, the hand on the viewer's right hangs naturally, and the small shoulder bag should be placed on the hand on the viewer's right,” rather than keeping the bag on the left as in the clothing flat-lay.

End-to-end validation (3 reference images, 512×512, 4 steps): prompt review took about 43 seconds, the final prompt used the correct viewer-relative hand sides and moved the bag to the viewer's right hand, and the generated image followed that pose.

## Reference-image prompt review and auto-optimization

This applies only to **Qwen-Image-2.1 series** reference-image editing (1–6 reference images) when **Auto-optimize reference prompt** is enabled (on by default in Advanced settings):

1. After loading the Qwen image model, inspect each reference image with its built-in Qwen3-VL vision encoder.
2. Decide whether the prompt lacks pose, expression, clothing, position, background, or other details that affect the edit, or fails to refer to multiple images with the `<image1>`, `<image2>`, … tags expected by the model.
3. If the prompt is already sufficient, use it unchanged; otherwise rewrite it as one detailed instruction with image indexes.
4. The rewrite must cover all reference-image tags. If the model omits a reference image, that rewrite is discarded to avoid losing reference content.
5. Only then is the prompt used for generation. The prompt in the input box is never modified. The result panel shows **“提示词已根据参考图自动优化”** (prompt auto-optimized from the reference images); expand it to see the prompt actually used and the model's reasoning.

This step uses only the locally loaded model and no network. It adds roughly 30–45 seconds, depending on the number of reference images and the model. You can turn off **Auto-optimize reference prompt** in Advanced settings. **FLUX 3 Image Klein does not run this flow**: its text encoder has no generation head, so you write a complete scene description yourself.

The official multi-image editing convention is to use tags such as `<image1>` and `<image2>`, not “image 1” or “reference image 1”. This is one reason the check was added.

### Accessory occlusion and reference-image conflicts

When attributes from different reference images fall on the same body part, resolve them by the source of that part instead of removing the accessory. For example, if the clothing/accessory image `<image2>` contains sunglasses, those sunglasses belong to `<image2>` and should be worn naturally on the face, covering the eyes. The facial identity from `<image1>` is kept only in uncovered areas; the model is not required to reveal eyes hidden behind the sunglasses, and the sunglasses are not moved to the top of the head, left floating, or removed. Hats, jewelry, bags, and other accessories are handled the same way, according to how they are worn or carried. Prompt review states these relationships explicitly when rewriting.

## Sharing with friends (first run)

The app archive contains only the app and scripts, not models, and it does not depend on the original developer's `chatr_mlx` path. Friends need:

- An Apple Silicon (M1 or later) Mac with macOS 15+. At least 24GB of unified memory is required, with 32GB+ recommended (8-bit models require 32GB+);
- **arm64 native Python 3.11+** on the system (3.12 / 3.13 recommended), with network access to install Python packages;
- At least about 4GB of free disk space for the runtime, plus about 12GB to download ChatR Omni 4-bit.

The first launch proceeds as follows:

1. Local hardware check: chip, CPU/GPU core counts, memory, macOS, and disk. Intel Macs are shown as unsupported.
2. If no usable runtime is available, select a detected Python 3.11+ interpreter and click **Prepare runtime**. The app creates an isolated virtual environment at `~/Library/Application Support/Tumio/Engine/venv` and installs `mflux==0.24.0`; it does not modify the system Python.
3. When the runtime is ready, the model list appears: **Qwen-Image-2.1 · ChatR Omni 4-bit** is recommended, with official Turbo 4-bit / 8-bit and FLUX 3 Image Klein 4-bit / 8-bit also available.
4. Model downloading starts only after you click **Download and install**. Close the setup guide when it finishes to start using the app.

Development machines that already have a `chatr_mlx` environment continue to use their original model and virtual environment in place; the old installation is not modified. New installations use the app's own Engine and Models directories.

If macOS warns that the developer cannot be verified after downloading through a chat app or cloud drive, right-click the app and choose **Open**. This Gatekeeper warning is caused by ad-hoc signing without developer notarization.

## macOS permission prompt on first generation

Old installations keep models and the Python environment under `~/Documents/.../chatr_mlx`, so macOS privacy protection asks once for access to the Documents folder. Choose **Allow** when the dialog appears on the first generation or System Check. If you accidentally clicked **Don't Allow**, open System Settings → Privacy & Security → Files and Folders and grant Tumio access to Documents. New installations use Application Support and do not need Documents access.

## Building

Building from source requires Xcode 26+ (the development environment uses Xcode 27.3). If you want to continue using the old `chatr_mlx` on the original development machine, simply keep that directory in place:

```bash
cd /path/to/tumio
./scripts/build_app.sh
open dist/Tumio.app
```

Current builds do not enable App Sandbox and use ad-hoc signing. Image generation is fully offline; network access is needed only to prepare the runtime and download models the first time.

Default paths:

- New runtime: `~/Library/Application Support/Tumio/Engine/venv/bin/python`
- Legacy development-environment detection: `~/Documents/.../chatr_mlx`

You can change paths from the gear icon in the top-right corner of the app. The backend scripts `tumio_backend.py` and `tumio_model_manager.py` are bundled with the app.

## Project files

- `Sources/Tumio/ContentView.swift`: main interface
- `Sources/Tumio/ModelCatalog.swift`: model catalog, installation validation, and app-managed model storage
- `Sources/Tumio/AppUpdateSupport.swift`: GitHub release checks, version comparison, daily check limit, validation, and safe replacement
- `Sources/Tumio/ModelUpdateSupport.swift`: update data, install records, and safe replacement
- `Sources/Tumio/ModelUpdateViews.swift`: model update UI in Settings
- `Sources/Tumio/SystemProbe.swift`: macOS hardware/software and Python/MFLUX detection
- `Sources/Tumio/PythonEnvironment.swift`: Python candidate discovery and isolated runtime installation
- `Sources/Tumio/ModelCenterViews.swift`: model list, system check, and first-run setup guide
- `Sources/Tumio/AppModel.swift`: process invocation, progress/log parsing, model state, and downloads
- `Sources/Tumio/SettingsView.swift`: three-tab settings window
- `Backend/tumio_backend.py`: loads and generates according to model, step count, and LoRA configuration
- `Backend/tumio_model_manager.py`: Hugging Face model downloads
- `Backend/tumio_model_updates.py`: multi-site update checks for the default model
- `Backend/tumio_prompt_audit.py`: Qwen reference-prompt review instructions and result parsing
- `scripts/make_icon.py`: logo and App Icon generation
- `scripts/release.sh`: build, package, tag, and create a GitHub Release

## License

Tumio is released under the [Apache License 2.0](LICENSE).
