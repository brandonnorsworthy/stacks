# comfyui

[ComfyUI](https://github.com/Comfy-Org/ComfyUI) for local image generation on the server's GPUs, with ComfyUI Manager, five model families and a saved, tested workflow for each. It has **no internet access** once models are downloaded, is reachable only from this host (`127.0.0.1`) and from containers on the internal `imagegen` network, and is opened from the LAN (desktop or phone) at `https://comfy.zcog.net`.

## Allocations

- **UID/GID:** `10017:65534` (dedicated stack UID; `10016` = whisper). All three services run as it. `./data` must be owned by it.
- **Port:** `127.0.0.1:${COMFYUI_PORT:-10090}` -> `comfyui-proxy:8080` (host-local only). `10080` was the next slot, but browsers refuse to open port 10080 (Chrome's "unsafe port" list), so the stack takes `10090`. LAN access is host nginx's generic `*.zcog.net` vhost: `comfy.zcog.net` -> `127.0.0.1:10090` (the vhost must pass WebSocket upgrades, or the UI loads but never shows progress or results).
- **Network:** external `imagegen`, created with `docker network create --internal imagegen` (no route out). Other containers reach ComfyUI as `http://comfyui:8188` by joining it.
- **Subnet:** the stack's own `default` network (proxy and downloader) is pinned to `172.16.90.0/24`. The server's Docker has used every default address block (30 bridge networks, mostly from stopped game servers), so an automatically assigned network can't be created there. 172.16.0.0/16 is outside Docker's automatic pools and unused on the server and the dev PC.
- **GPU:** one card, `${COMFYUI_GPU:-1}` (server: GPU 1, because whisper sits on GPU 0; Ollama spreads over both). ComfyUI runs one model on one GPU.
- **Tier:** `12` cpus / **`64g`**: a deviation from the tiers (approved by Brandon 2026-12-10). FLUX.2 [dev] FP8 (35.5 GB model + 18 GB text encoder) is bigger than a 24 GB card, so ComfyUI parks it in RAM and streams it to the GPU.
- **Image:** `yanwk/comfyui-boot:cu130-slim-v2-20261209` (ComfyUI v0.48.0, frontend 1.61.13, ComfyUI-Manager as a Python package; CUDA 13.0, needs NVIDIA driver 580+; 17.3 GB). Proxy: `nginxinc/nginx-unprivileged:1.31.7-alpine`.

## Services

| Service | What | Networks |
|---|---|---|
| `comfyui` | ComfyUI itself, run straight from the image's read-only program files (`/default-comfyui-bundle/ComfyUI/main.py`) with `--base-directory /data`, so it runs as the stack UID and everything it writes is under `./data`. The image's own root start script is bypassed. A tiny shell step first creates the data folders and, once, sets ComfyUI-Manager to offline mode. | `imagegen` only (no internet) |
| `comfyui-proxy` | nginx: publishes `127.0.0.1:10090`, passes the UI's WebSocket, re-resolves `comfyui` every 10 s (so a restarted ComfyUI is found again), and sends `Content-Security-Policy: connect-src 'self'` so the **browser page** can't phone home either (the frontend otherwise posts error reports to sentry.io and calls api.comfy.org, cloud.comfy.org and huggingface.co from the visitor's browser). | `imagegen` + `default` (Docker can't publish a port for an internal-only container) |
| `comfyui-models` | One-shot downloader (`download-models.sh`, list in `models.txt`). Does nothing unless `COMFYUI_DOWNLOAD=1`. Each file is downloaded to `.part`, checked against the publisher's SHA-256 and only then moved into place; verified files are recorded in `data/state/verified.txt` and skipped next time. Only `.safetensors`. | `default` (the only part with internet) |

`comfyui` waits for `comfyui-models` to exit 0 before it starts, so on the first deploy (`COMFYUI_DOWNLOAD=1`) ComfyUI starts only after every file is downloaded and verified. Arcane's Up gives up after 10 minutes ("timeout waiting for dependencies") while the downloader keeps going; `comfyui` and `comfyui-proxy` then stay "Created". When the downloader's log says "all files present and verified", set `COMFYUI_DOWNLOAD=0` and Redeploy, which starts them. Arcane shows the stack as "Partially running" once `comfyui-models` has exited 0. That is the healthy state. A changed `.env` needs `Redeploy` (it recreates the containers); `Restart` keeps the old values.

## Data (`./data`, survives rebuilds and image updates)

| Path | What |
|---|---|
| `models/{diffusion_models,text_encoders,vae,checkpoints}` | Model files (about 120 GB) |
| `output/<model>/` | Generated images |
| `input/` | Uploaded images |
| `user/default/workflows/` | Saved workflows (the five below; copies in `workflows/`) |
| `user/__manager/config.ini` | ComfyUI-Manager settings (`network_mode = offline`) |
| `custom_nodes/`, `home/.local` | Custom nodes and their Python packages (none installed besides the bundled Manager) |
| `state/verified.txt` | Downloader's list of verified files |

## First-time setup

```
docker network create --internal imagegen
mkdir -p data && docker run --rm -v ./data:/d busybox:1.37 chown 10017:65534 /d
cp .env.example .env            # no secrets; mode 644 is fine
# set COMFYUI_DOWNLOAD=1 (and COMFYUI_GPU=0 on a one-GPU machine), then Up in Arcane
```

When `comfyui-models` has finished ("all files present and verified" in its log), set `COMFYUI_DOWNLOAD=0` and Redeploy (this also starts ComfyUI if Arcane's first Up timed out). `COMFYUI_SKIP_GROUPS=flux2` leaves a model group out (groups: `flux2`, `qwen`, `zimage`, `chroma`, `sdxl`).

Editing `proxy.conf`: restart `comfyui-proxy` afterwards (it is a single-file bind mount, so editors that replace the file aren't seen by a reload).

## Models

Checked against the publishers on 2026-12-10; exact files, sizes and hashes are in `models.txt`.

| Workflow | Model | Files | Size | Source | License |
|---|---|---|---|---|---|
| `flux2-dev` | FLUX.2 [dev] FP8 | `flux2_dev_fp8mixed`, text encoder `mistral_3_small_flux2_fp8`, VAE `flux2-vae` | 53.8 GB | HF `Comfy-Org/flux2-dev` | FLUX [dev] non-commercial |
| `qwen-image-2.1` | Qwen-Image 2.1 BF16 (Sept 2026; has no FP8 file, fits a 3090 in BF16) | `qwen_image_2.1_bf16`, text encoder `qwen3vl_8b_int8_convrot`, VAE `qwen_image_2.1_vae_bf16` | 24.3 GB | HF `Comfy-Org/Qwen-Image-2.1` | Qwen research (non-commercial) |
| `z-image-turbo` | Z-Image Turbo (BF16; no official FP8) | `z_image_turbo_bf16`, text encoder `qwen_3_4b`, VAE `ae` | 20.7 GB | HF `Comfy-Org/z_image_turbo` | Apache-2.0 |
| `chroma1-hd` | Chroma1-HD (FLUX-based, uncensored; still the current release) | `Chroma1-HD-fp8mixed`, text encoder `t5xxl_fp8_e4m3fn_scaled`, VAE `ae` (shared) | 14.4 GB | HF `Comfy-Org/Chroma1-HD`, `comfyanonymous/flux_text_encoders` | Apache-2.0 |
| `juggernaut-xl` | Juggernaut XL Ragnarok (SDXL photoreal, VAE baked in) | `JuggernautXL_Ragnarok_ByRunDiffusion` | 7.1 GB | Civitai model 133005, version 1759168 | RunDiffusion (free use, credit asked) |

The RTX 3090 (Ampere) has no FP8 hardware: FP8 files save VRAM, not time.

Times for one 1024×1024 image on the server's RTX 3090 (832×1216 for Juggernaut), first run of each model: FLUX.2 130 s, Chroma 96 s, Qwen 44 s, Juggernaut 18 s, Z-Image 16 s.

## Custom nodes

Only **ComfyUI-Manager** (bundled in the image as a Python package, enabled with `--enable-manager`). It lists, installs, updates and disables custom nodes. All five models run on core ComfyUI nodes, so nothing else is installed.

The Manager runs in **offline** mode because the container has no internet, and the proxy's CSP header also stops the browser from reaching the node registry, so the Manager window opens with "Error connecting to the Comfy Node Registry". That is expected. Its *Installed* and *Missing Nodes* views still work. Installing a node is a deliberate maintenance step: temporarily add `default` to `comfyui`'s `networks`, set `network_mode = normal` in `data/user/__manager/config.ini`, comment out the `Content-Security-Policy` line in `proxy.conf`, Redeploy, install only well-known nodes, then revert all three and Redeploy.

## Sharing the GPUs with Ollama

ComfyUI uses GPU 1; Ollama can use both cards. Ollama's stack is unchanged. Checked on the server on 2026-12-10: Ollama loaded `qwen4` from cold in the middle of a FLUX.2 job, put it on GPU 0 and answered in 16.5 s, and the FLUX.2 image (130 s) was unaffected. ComfyUI's RAM peaked at 19.6 GiB during FLUX.2 (limit 64 GiB), and GPU 1 went back to about 0.7 GB after each job.

- ComfyUI runs with `--disable-smart-memory`: it gives VRAM back after every job (checked: VRAM returns to idle right after a job).
- `--reserve-vram ${COMFYUI_RESERVE_VRAM}` (6 GB on the server): during a job ComfyUI leaves that much free. Without it, ComfyUI's dynamic VRAM fills the card and an Ollama model **load** in the middle of an image job failed with CUDA out of memory (seen on the dev PC with a 1 GB reserve). With a 4 GB reserve on the 12 GB dev card, the same load worked (Ollama split the model 53/47 CPU/GPU, chat slower) and the image time didn't change.
- A model Ollama already has loaded keeps working during an image job (checked: chat answered, image unaffected).
- Ollama unloads an idle model after its default 5 minutes, which frees the GPUs for full-speed images.

## Security

- No login. Reachable only from `127.0.0.1`, containers on `imagegen`, and the LAN through the `comfy.zcog.net` vhost (LAN sources only). Never forward it.
- No internet from ComfyUI (internal network; checked: DNS and direct IPs fail from inside). The downloader is the only service with internet, and only does anything when `COMFYUI_DOWNLOAD=1`.
- The browser page is held to its own origin by the proxy's CSP (checked: sentry.io, api.comfy.org and cloud.comfy.org calls are blocked by the browser).
- No secrets anywhere in the stack (Civitai served the checkpoint without an API key).

## Testing

`workflows/test-prompt.py <workflow.api.json> [base_url]` queues an API-format workflow and waits for the image (default `http://127.0.0.1:10090`). API versions of the five workflows are in `workflows/api/` (also what an MCP server for LibreChat would use).

## Rollback

`Down` in Arcane. Nothing else depends on it. Remove the nginx map line and the DNS record (`dns` repo) to drop the name. Models stay in `./data` until deleted by hand.

## Deviations

- `mem_limit: 64g` (above the 32 GB top tier), approved 2026-12-10, for FLUX.2's RAM offload.
- Port `10090` instead of the next slot `10080` (browser-blocked port).
- A fixed subnet (`172.16.90.0/24`) for the stack's `default` network, because the server has no free default address blocks.

## Beginner guide

ComfyUI turns a text description into an image. Each saved workflow is a ready-made recipe for one model: you type a prompt, press Run, and wait.

### Opening it

- On a computer or phone on the home network: `https://comfy.zcog.net`. It does not work away from home.
- A phone works, but the canvas is small: pinch to zoom, drag with one finger. A computer is easier for changing settings.

### The parts of the screen that matter

- **Workflows panel:** click "Workflows" in the left sidebar (or press `w`). The five recipes are listed there; click one to open it.
- **Nodes:** the boxes on the canvas. Each does one job (load the model, hold the prompt, sample, save). You only touch a few. The "Start here: settings" note at the top of each workflow says which.
- **Prompt box:** the large text box in the "CLIP Text Encode (Prompt)" node (Qwen: the "prompt" box). Click inside it and type.
- **Run:** the blue button at the top right. Each press queues one job; progress shows under it.
- **Results:** the "Save Image" node at the right end shows the picture when it is done. Every image is also kept on the server in `stacks/comfyui/data/output/<model>/`, and the "Assets" sidebar lists past images.

### Running a workflow

1. Open the Workflows panel and click a workflow. Start with `z-image-turbo`: it is the fastest.
2. Read the "Start here: settings" note.
3. Type your prompt in the prompt box.
4. Press Run. The first run after switching models is slower while the model loads.
5. Look at the Save Image node. Change the prompt and run again.

### Writing prompts

- Say what the subject is, where it is, the light, and the look (photo, oil painting, illustration) or camera (35mm, close-up, wide shot). Example: "A tabby cat asleep on a windowsill, warm morning light, shallow depth of field, 35mm photo."
- FLUX.2, Qwen-Image, Z-Image and Chroma understand normal sentences; longer and more specific is fine. Chroma likes long sentences most.
- Juggernaut XL also takes short comma lists: "portrait of an old fisherman, weathered face, golden hour, 85mm, sharp focus".
- Qwen-Image is good at writing text into the picture. Put the exact words in quotes: a shop sign that says "OPEN LATE".
- Negative prompt (things to avoid): Chroma has a second box for it and Juggernaut has one (start it empty). Z-Image, Qwen-Image and FLUX.2 don't use one: describe what you want instead.
- **Seed:** the number that decides the random start. Same prompt + same seed + same settings = same image. The workflows are set to "randomize" (a new image every run). Set it to "fixed" to change one thing and compare fairly. Pressing Run with nothing changed and a fixed seed gives no new image.

### Starting settings

| Workflow | Steps | CFG / guidance | Sampler / scheduler | Size | Speed | Best for |
|---|---|---|---|---|---|---|
| `z-image-turbo` | 8 | CFG 1 | res_multistep / simple | 1024x1024 | Fast | Quick tries, everyday photos |
| `juggernaut-xl` | 30 | CFG 4.5 (3-6; lower looks more real) | dpmpp_2m_sde / karras | 832x1216 (also 1024x1024, 1216x832, 896x1152) | Fast | Realistic people and photos |
| `chroma1-hd` | 26 | CFG 3.5 (on the CFGGuider node) | euler / beta | 1024x1024 | Medium | Long descriptive prompts, uncensored |
| `qwen-image-2.1` | 25 | CFG 1 | euler / simple | 1024x1024 (2048x2048 is its native size: better, slower) | Medium | Text in images, posters, signs, exact instructions |
| `flux2-dev` | 20 | Guidance 4 (FluxGuidance node) | euler | 1024x1024 | Slow (the model streams from RAM) | Highest detail and prompt following |

CFG is how strongly the image sticks to the prompt; too high gives burnt colours and harsh contrast.

### What to change first

1. The prompt and the seed: most of the improvement comes from here.
2. Size: use the sizes in the table. **FLUX.2:** change width and height in BOTH "Flux2Scheduler" and "EmptyFlux2LatentImage".
3. Steps: a few more can add detail, fewer run faster. Don't raise Z-Image Turbo's much; it is built for few steps.
4. CFG: only on Juggernaut (3-6) and Chroma (about 3-5), in small steps.
5. Batch size (on the empty latent image node): 2-4 images per run, taking that much longer.

### Common mistakes

- Raising CFG on Z-Image Turbo or Qwen-Image: they are built for CFG 1.
- Changing only one of FLUX.2's two size nodes.
- Huge sizes on a 1024 model: pictures repeat or fall apart. Make it smaller.
- Changing many settings at once: change one, keep the seed fixed.
- Judging speed on the first run, or while LibreChat has just been used (its chat model holds the GPUs for up to 5 minutes).

## Connecting to LibreChat later (not set up)

Research from 2026-12-10, for a later decision. LibreChat can only reach ComfyUI through a container on `imagegen`.

**Option A: a ComfyUI MCP server (recommended).** LibreChat already calls MCP servers (`playwright-mcp` over `mcp`). An MCP server for ComfyUI gives the chat model a "generate image" tool and can use the five tuned workflows (`workflows/api/*.api.json`), so FLUX.2, Qwen and Z-Image all work.
- `Comfy-Org/comfy-mcp` (official, beta, AGPL-3.0 or commercial, active): runs workflows against a remote ComfyUI (`COMFYUI_URL`) and can return images inline, but speaks only stdio, so LibreChat would need a stdio-to-HTTP wrapper.
- `joenorton/comfyui-mcp-server` (Apache-2.0, Streamable HTTP, last code change Feb 2026) and `miller-joe/comfyui-mcp` (MIT, Docker image, Streamable HTTP, `COMFYUI_URL`, very small project; returns image URLs, which LibreChat does not show as images) are the HTTP options.
- Caveat: LibreChat shows MCP images only when they come back as MCP image content, and there are open reports of them showing as base64 text (LibreChat discussion #9961, Oct 2026). Test with `z-image-turbo` first.
- Rough steps: a new `comfyui-mcp` stack on `imagegen` + `mcp` with no published port and `COMFYUI_URL=http://comfyui:8188`; in `librechat.yaml` add it to `mcpSettings.allowedAddresses` and `mcpServers` (`type: streamable-http`, long `timeout`, since FLUX.2 takes minutes), and to the model spec's `mcpServers`.

**Option B: an Automatic1111-compatible backend.** LibreChat's built-in "Stable Diffusion" tool (`SD_WEBUI_URL`) posts to the A1111 API `/sdapi/v1/txt2img` with fixed 22 steps, CFG 4.5 and 1024x1024. ComfyUI doesn't speak that API, and the only bridge found (`BadCafeCode/apitools-comfyui`) was abandoned in 2023. It would mean a second backend (Forge, SD.Next) with its own models, and the fixed settings only suit an SDXL model like Juggernaut, not Z-Image, Qwen or FLUX.2.

**Security either way:** ComfyUI has no login, so keep it internal; an image tool lets the chat model queue GPU jobs (a prompt-injected chat could spam FLUX.2 runs), so enable it only where needed and expose fixed workflows rather than an "any graph" tool.

Sources: librechat.ai docs (`configuration/tools/stable_diffusion`, `features/image_gen`, `features/mcp`), LibreChat `StableDiffusion.js`, LibreChat discussion #9961, github.com/Comfy-Org/comfy-mcp, docs.comfy.org/agent-tools/local, github.com/joenorton/comfyui-mcp-server, github.com/miller-joe/comfyui-mcp, github.com/BadCafeCode/apitools-comfyui.
