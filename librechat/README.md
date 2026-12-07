# librechat

LibreChat web UI (API + client) backed by the self-hosted Ollama server ([`../ollama`](../ollama/README.md)), with MongoDB and Meilisearch (chat search). Registers two MCP servers: `browser` ([`../playwright-mcp`](../playwright-mcp/README.md), over the external `mcp` network) and `spokes` (the production Spokes to-do MCP on the server, `http://192.168.5.100:10050/mcp`, over the LAN).

Models: `librechat.yaml` lists `qwen4:latest` first (the default; Qwen4-35B-A3B, see the Ollama README) and `qwen3.8:27b`, and fetches whatever else Ollama has. `tokenConfig` sets each model's real context window because LibreChat assumes 32k for models it doesn't know; keep it equal to the model's `num_ctx` in Ollama. Ollama reports the alias as `qwen4:latest`, so that exact name is used in `default` and `tokenConfig`. A `modelSpecs` entry (`Qwen 4`, `default: true`, `enforce: false`) makes new chats open on it, and `addedEndpoints: ['Ollama']` keeps every Ollama model in the menu (with specs defined LibreChat otherwise shows only the specs); without one LibreChat can open a new chat on the Agents endpoint with no agent picked and show "Unable to load this chat's model or agent". The spec also lists `mcpServers: ['spokes', 'browser']`: LibreChat replaces a chat's MCP selection with the spec's list whenever the spec is applied (an unset list means none), so without it Qwen 4 chats sent no MCP tools even with the servers toggled on. Models picked from the plain `Ollama` menu are not covered by the spec; toggle the servers on in `Attach and tools`.

## Allocations

- Port: `${LIBRECHAT_PORT:-10020}` -> container `3080`
- UID/GID: `10005:65534` (dedicated stack UID; all three services share it)
- Images (pinned): `ghcr.io/librechat-ai/librechat:v0.8.9` (the project moved from `danny-avila` to the `LibreChat-AI` org; version tags are published there), `mongo:8.0.20`, `getmeili/meilisearch:v1.35.1` (the versions upstream's compose pins for v0.8.9)
- Limits: librechat `3 cpus / 8g`, mongodb `1 / 4g`, meilisearch `0.5 / 2g` (template tiers)
- Networks: `llm` (reach Ollama as `ollama:11434`), `mcp` (reach `playwright-mcp:8931`). Both external.
- Data: one external named volume `librechat` with per-service subpaths `mongo`, `meili`, `images`, `uploads`, `logs` (all owned by `10005:65534`). Each mount sets `nocopy: true`: without it Docker copies the image's own directory owner (mongo `999`, meilisearch `root`, librechat `1000`) onto the subpath on every start, and the services can't write.
- Config: `librechat.yaml` (committed, no secrets); secrets in `.env` (server only, see `.env.example`)

## First-time setup

1. `cp .env.example .env`, fill in real secrets (`openssl rand -hex 32` for keys, `-hex 16` for `CREDS_IV`) and set `DOMAIN_CLIENT`/`DOMAIN_SERVER` to the address people use (e.g. `http://<server>:10020`).
2. Create the volume and its folders, owned by the stack UID:
    `docker volume create librechat`
    `docker run --rm -v librechat:/d busybox sh -c 'mkdir -p /d/mongo /d/meili /d/images /d/uploads /d/logs && chown -R 10005:65534 /d'`
3. Make sure the `llm` and `mcp` networks exist (the `ollama` and `playwright-mcp` stacks use them; `docker network create llm`, `docker network create mcp`).
4. Deploy via Arcane, open `http://<host>:10020`, register your account (the first account is the admin), then set `ALLOW_REGISTRATION=false` and redeploy.

## Env notes

- `SESSION_COOKIE_SECURE=false`: LibreChat is served over plain HTTP on the LAN. Without it the browser drops the login cookie and every reload signs you out. Set it to `true` once LibreChat is behind HTTPS.
- On a SELinux host (the Fedora dev PC) no relabel is needed for the named volume.

## Speech to text (mic button)

Firefox has no built-in speech recognition, so `librechat.yaml` (`speech:`) records audio and sends it to the `whisper` stack at `host.docker.internal:10030`. The mic button works only where that stack is deployed (see `../whisper/README.md`).

## Migration notes

Replaced the legacy LibreChat compose in `~/dev/LibreChat` on the server (`librechat-dev:latest` on port `3080`, with rag_api, vectordb, admin-panel, and the `python-mcp` / `playwright-mcp` containers in the same compose) on 2026-12-05. **Fresh install by Brandon's choice: no users, chats or files were carried over.** The browser tool moved to the `playwright-mcp` stack; the Python tool waits for `python-sandbox` to be published.

## Compose project name

The stack's compose project is `librechat` (from the folder name). The old LibreChat compose used the same project name, so the first `Up` on the server replaced its `mongodb` and `meilisearch` service containers instead of starting new ones beside them. That was harmless here (a fresh install was wanted), but never run two composes with the same project name.

## Deviations

- Dropped upstream's `rag_api` + `vectordb` (pgvector) and admin panel; add later if you use file RAG. LibreChat logs a warning that the RAG API is unreachable; image upload to the model works without it.
- MongoDB runs without auth (`--noauth`, as upstream does), bound to this stack's private network only and not published.
- LibreChat logs `[schedules] scheduler NOT started` at startup (no Redis); scheduled agent runs are unavailable. Chat, tools and uploads are unaffected.
