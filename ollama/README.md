# ollama

[Ollama](https://github.com/ollama/ollama) serving local LLMs on the server's GPUs (2x RTX 3090). Native API and an OpenAI-compatible API (`/v1`) on port `11434`. Used by LibreChat (over the `llm` network as `ollama:11434`), by opencode on the dev PC and by agents (over the LAN as `<server>:11434`).

## Allocations

- Port: `${OLLAMA_PORT:-11434}` -> container `11434` (Ollama's well-known port, kept from the old deployment).
- UID/GID: `10015:65534` (dedicated stack UID; `10014` = landing). The image normally runs as root with models in `/root/.ollama`; here `HOME=/data` and `OLLAMA_MODELS=/data/models` so it runs as the stack UID. `./data` must be owned by `10015`.
- Tier: `12` cpus / `32gb` (heavy-service tier). The model weights live in VRAM; system RAM holds only what doesn't fit.
- Image: `ollama/ollama:0.40.21` (pinned; first release with Qwen 4 support). Bump deliberately; models in `./data` survive image changes, so rollback = pin the previous tag.
- GPUs: all, via `deploy.resources.reservations.devices` (`driver: nvidia`). Works with the server's nvidia runtime and with CDI on the dev PC.
- Network: external `llm` (create once with `docker network create llm`). The server's legacy `opencode` container also joins it.
- Data: `./data` bind mount (`models/` holds the blobs and manifests; also `.ollama/` keys).

## Models

- `qwen4` (default for LibreChat, opencode and agents): an alias of `qwen4:35b-a3b-q4_K_M` (Qwen4-35B-A3B, Q4_K_M, 37 GB, text + images) with `num_ctx` pinned so it stays fully on the two GPUs. Created with the Modelfile below.
- `qwen3.8:27b` and older models carried over from the old deployment.

Only one large model fits in VRAM at a time; Ollama unloads one to load another (a few seconds on the first request after a switch).

```
# Modelfile for the qwen4 alias (the context value is the one measured on the server)
FROM qwen4:35b-a3b-q4_K_M
PARAMETER num_ctx <see Migration notes>
```

`docker exec -i ollama ollama create qwen4 -f - < Modelfile`

## Start / stop

First time, create the data folder owned by the stack UID (Docker would otherwise create it as root and Ollama can't write it):

```
mkdir -p data && sudo chown 10015:65534 data   # or: docker run --rm -v ./data:/d busybox chown 10015:65534 /d
cp .env.example .env
```

Then Up / Down from Arcane. The health check runs `ollama list` in the container. Pull models with `docker exec ollama ollama pull <model>`.

## Env

See `.env.example`. No secrets: port, flash attention, KV cache type (`q8_0`), spreading across both GPUs, default context length, keep-alive.

## Security

No authentication: anyone who can reach port `11434` can run and pull models. Keep it on the LAN (not forwarded through nginx to the internet).

## Migration notes

Migrated from the legacy compose in `~/dev/ollama` on the server (`ollama/ollama:latest` as root, 62g / 12 cpus, plus a locally built `litellm` that had been stopped and unused). Changes:

- Pinned `0.40.21` (was `:latest`, running 0.33.2).
- Runs as `10015` instead of root; models moved from `~/dev/ollama/data` (`/root/.ollama`) to `./data` (`/data`).
- Memory limit `32g` (tier) instead of `62g`.
- LiteLLM retired, not migrated: nothing used it.

## Deviations

- None from the template beyond the GPU reservation and the `llm` network, which the template allows for the LLM network.
