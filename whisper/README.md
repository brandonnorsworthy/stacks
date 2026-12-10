# whisper

Self-hosted speech-to-text ([Speaches](https://github.com/speaches-ai/speaches), faster-whisper) with an OpenAI-compatible API. Used by LibreChat's mic button (Firefox has no built-in speech recognition) and by `aura` (the desktop helper sends short 16 kHz mono WAV voice clips from Brandon's PC).

## Allocations

- Port: `10030` -> container `8000` (next free slot after librechat's `10020`)
- UID/GID: `10016:1000` (dedicated stack UID; `10015` ollama, `10016` = this). GID `1000` is the image's own group, not `nogroup`: the image's Python lives in a `750` home dir, so other groups cannot start it
- Image (pinned): `ghcr.io/speaches-ai/speaches:0.8.3-cuda`
- Limits: `3 cpus / 8g` (inference runs on the GPU)
- Default model: `deepdml/faster-whisper-large-v3-turbo-ct2` (Whisper large-v3-turbo; ~2.3 GiB VRAM while loaded, unloaded after `STT_MODEL_TTL` = 600 s idle). Every request must name it in the `model` field.
- Measured on the dev PC (RTX 4070), 3 s clip: 1.9 s cold (model load), 0.4 s warm
- Data: `./data` (Hugging Face model cache), must be owned by `10016:1000`

## First-time setup

0. Needs an NVIDIA GPU with `nvidia-container-toolkit` and a CDI spec (`/var/run/cdi/nvidia.yaml`). The compose file uses `devices: nvidia.com/gpu=all`.
1. `cp .env.example .env` (no secrets).
2. `mkdir -p data/huggingface/hub && sudo chown -R 10016:1000 data`
3. Deploy via Arcane and wait for the healthcheck to pass.
4. Download the model once (about 1.6 GB, it persists in `./data`; the call blocks about 40 s): `curl -X POST http://localhost:10030/v1/models/deepdml/faster-whisper-large-v3-turbo-ct2`
5. Test: `curl http://localhost:10030/v1/audio/transcriptions -F file=@clip.wav -F model=deepdml/faster-whisper-large-v3-turbo-ct2`

## Users

- `aura`: POST WAV clips to `http://192.168.5.100:10030/v1/audio/transcriptions` with `model=deepdml/faster-whisper-large-v3-turbo-ct2`.
- LibreChat's mic button (below).

## LibreChat

`stacks/librechat/librechat.yaml` has a `speech:` section pointing at `http://host.docker.internal:10030/v1/audio/transcriptions`. Redeploy librechat after changing it. It names the model `Systran/faster-whisper-small`, so that model must also be downloaded (same POST as above with that id) for the mic button to work.

## Notes

- No auth: the API is open to anything that can reach port `10030`. Keep it LAN-only.
- Microphone access in the browser needs `localhost` or HTTPS; plain `http://<lan-ip>` will be blocked.

## Deviations

- GID `1000` instead of `nogroup` (see Allocations).
- The model is downloaded by a one-time API call, not at startup (`PRELOAD_MODELS` is not honored in this version).
