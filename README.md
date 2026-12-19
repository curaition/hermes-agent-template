# Hermes Agent — Railway Template

> **Two-tier memory / issue-scout ops:** see [`ops/README.md`](ops/README.md) (Hindsight on Hetzner/Coolify, GBrain + Linear allowlists, cron). Pushes touching only `ops/**` or `*.md` do not redeploy.

Deploy [Hermes Agent](https://github.com/NousResearch/hermes-agent) on [Railway](https://railway.app) with a web-based admin dashboard for configuration, gateway management, and user pairing.

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/hermes-agent-ai?referralCode=QXdhdr&utm_medium=integration&utm_source=template&utm_campaign=generic)

> Hermes Agent is an autonomous AI agent by [Nous Research](https://nousresearch.com/) that lives on your server, connects to your messaging channels (Telegram, Discord, Slack, etc.), and gets more capable the longer it runs.

<!-- TODO: Add dashboard screenshot -->
<!-- ![Dashboard](docs/dashboard.png) -->

## Features

- **Admin Dashboard** — dark-themed UI to configure providers, channels, tools, and manage the gateway
- **One-Page Setup** — provider dropdown, checkbox-based channel/tool toggles — no config files to edit
- **Gateway Management** — start, stop, restart the Hermes gateway from the browser
- **Live Status** — stat cards for gateway state, uptime, model, and pending pairing requests
- **Live Logs** — streaming gateway log viewer
- **User Pairing** — approve or deny users who message your bot, revoke access anytime
- **Basic Auth** — password-protected admin panel
- **Reset Config** — one-click reset to start fresh

## Getting Started

The easiest way to get started:

### 1. Get an LLM Provider Key (free)

1. Register for free at [OpenRouter](https://openrouter.ai/)
2. Create an API key from your [OpenRouter dashboard](https://openrouter.ai/keys)
3. Pick a free model from the [model list sorted by price](https://openrouter.ai/models?order=pricing-low-to-high) (e.g. `google/gemma-3-1b-it:free`, `meta-llama/llama-3.1-8b-instruct:free`)

### 2. Set Up a Telegram Bot (fastest channel)

Hermes Agent interacts entirely through messaging channels — there is no chat UI like ChatGPT. Telegram is the quickest to set up:

1. Open Telegram and message [@BotFather](https://t.me/BotFather)
2. Send `/newbot`, follow the prompts, and copy the **Bot Token**
3. Send a message to your new bot — it will appear as a pairing request in the admin dashboard
4. To find your Telegram user ID, message [@userinfobot](https://t.me/userinfobot)

### 3. Deploy to Railway

1. Click the **Deploy on Railway** button above
2. Set the `ADMIN_PASSWORD` environment variable (or a random one will be generated and printed to deploy logs)
3. Attach a **volume** mounted at `/data` (persists config across redeploys)
4. Open your app URL — log in with username `admin` and your password

### 4. Configure in the Admin Dashboard

1. **LLM Provider** — select OpenRouter from the dropdown, paste your API key, enter the model name
2. **Messaging Channel** — check Telegram, paste the Bot Token from BotFather
3. Click **Save & Start** — the gateway will start and your bot goes live

### 5. Start Chatting

Message your Telegram bot. If you're a new user, a pairing request will appear in the admin dashboard under **Users** — click **Approve**, and you're in.

<!-- TODO: Add Telegram chat screenshot -->
<!-- ![Telegram Example](docs/telegram-example.png) -->

## Environment Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `PORT` | `8080` | Web server port (set automatically by Railway) |
| `ADMIN_USERNAME` | `admin` | Basic auth username |
| `ADMIN_PASSWORD` | *(auto-generated)* | Basic auth password — if unset, a random password is printed to logs |
| `HERMES_REF` | *(pinned in Dockerfile)* | Hermes Agent version to install (any upstream git tag/branch). Set this to override the Dockerfile default without editing code — see [Updating Hermes](#updating-hermes). |

All other configuration (LLM provider, model, channels, tools) is managed through the admin dashboard.

## Bootstrapping Credentials

When migrating a local Hermes setup to Railway, you can seed credentials, memories, and skills via environment variables. Each is written **only once** — if the target file already exists on the persistent volume, it won't be overwritten on redeploy.

### Generate the env vars (run on your local Mac)

```bash
# 1. Hermes auth.json (xAI / SuperGrok OAuth tokens)
#    Already supported — just set the raw JSON as the value.
export HERMES_AUTH_JSON_BOOTSTRAP=$(cat ~/.hermes/auth.json)

# 2. Google OAuth credentials (base64-encoded)
export HERMES_GOOGLE_TOKEN_JSON=$(cat ~/.hermes/google_token.json | base64)
export HERMES_GOOGLE_CLIENT_SECRET_JSON=$(cat ~/.hermes/google_client_secret.json | base64)

# 3. GBrain bearer token (plain text)
export HERMES_GBRAIN_TOKEN=$(cat ~/.config/gbrain/token)

# 4. Hermes memories (base64-encoded)
export HERMES_MEMORY_MD=$(cat ~/.hermes/memories/MEMORY.md | base64)
export HERMES_USER_MD=$(cat ~/.hermes/memories/USER.md | base64)

# 5. Custom skills (base64-encoded tar.gz archive)
export HERMES_SKILLS_TARGZ=$(tar -czf - -C ~/.hermes/skills . | base64)
```

Then set each as a **Railway service variable** on the Hermes Agent service (Settings → Variables, or `railway variables set`).

| Variable | Format | Written to | Overwrite? |
|----------|--------|-----------|------------|
| `HERMES_AUTH_JSON_BOOTSTRAP` | Raw JSON | `/data/.hermes/auth.json` | Once (skip if exists) |
| `HERMES_GOOGLE_TOKEN_JSON` | Base64 | `/data/.hermes/google_token.json` | Once (skip if exists) |
| `HERMES_GOOGLE_CLIENT_SECRET_JSON` | Base64 | `/data/.hermes/google_client_secret.json` | Once (skip if exists) |
| `HERMES_GBRAIN_TOKEN` | Plain text | `/data/.config/gbrain/token` + `/data/.hermes/.gbrain_token` | Every boot |
| `HERMES_MEMORY_MD` | Base64 | `/data/.hermes/memories/MEMORY.md` | Once (skip if exists) |
| `HERMES_USER_MD` | Base64 | `/data/.hermes/memories/USER.md` | Once (skip if exists) |
| `HERMES_SKILLS_TARGZ` | Base64 tar.gz | `/data/.hermes/skills/` | Once (skip if dir non-empty) |

> **Tip:** To force re-seeding a file, delete it from the Railway volume (e.g. via `railway shell` → `rm /data/.hermes/google_token.json`) and redeploy.

## Supported Providers

OpenRouter, DeepSeek, DashScope, GLM / Z.AI, Kimi, MiniMax, HuggingFace

## Supported Channels

Telegram, Discord, Slack, WhatsApp, Email, Mattermost, Matrix

## Supported Tool Integrations

Parallel (search), Firecrawl (scraping), Tavily (search), FAL (image gen), Browserbase, GitHub, OpenAI Voice (Whisper/TTS), Honcho (memory)

## Architecture

```
Railway Container
├── Python Admin Server (Starlette + Uvicorn)
│   ├── /            — Admin dashboard (Basic Auth)
│   ├── /health      — Health check (no auth)
│   └── /api/*       — Config, status, logs, gateway, pairing
└── hermes gateway   — Managed as async subprocess
```

The admin server runs on `$PORT` and manages the Hermes gateway as a child process. Config is stored in `/data/.hermes/.env` and `/data/.hermes/config.yaml`. Gateway stdout/stderr is captured into a ring buffer and streamed to the Logs panel.

## Running Locally

```bash
docker build -t hermes-agent .
docker run --rm -it -p 8080:8080 -e PORT=8080 -e ADMIN_PASSWORD=changeme -v hermes-data:/data hermes-agent
```

Open `http://localhost:8080` and log in with `admin` / `changeme`.

## Updating Hermes

This template pins a specific Hermes Agent release in the `Dockerfile` (`ARG HERMES_REF`). A `HERMES_REF` service variable in Railway overrides it, so if one is set, change it too. To upgrade:

- **Recommended:** set a `HERMES_REF` service variable in Railway to any upstream [release tag](https://github.com/NousResearch/hermes-agent/releases) (e.g. `v2026.6.19`), then redeploy. It's passed in as a Docker build arg and overrides the Dockerfile default — no code change needed.
- **Or** bump `ARG HERMES_REF` in the `Dockerfile` and redeploy.

The "Update" button inside the Hermes dashboard is a **no-op on Railway** (it detects a container install and refuses) — the image is immutable, so a runtime self-update wouldn't survive a redeploy. Bump `HERMES_REF` and redeploy instead. When jumping releases, re-check that the Dockerfile's install extras still match upstream's `pyproject.toml`.

## Credits

- [Hermes Agent](https://github.com/NousResearch/hermes-agent) by [Nous Research](https://nousresearch.com/)
- UI inspired by [OpenClaw](https://github.com/praveen-ks-2001/openclaw-railway) admin template
