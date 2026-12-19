#!/usr/bin/env bash
# Sourced by start.sh. The steps the official image's own entrypoint (docker/stage2-hook.sh)
# runs at boot that we still need, since start.sh replaces that entrypoint.
#
# Every step fails OPEN and is time-limited: Railway gives the service 300 s to answer
# /health, so the limits add up to 270 s, and a gateway without its memory plugin is better than no gateway.

HERMES_APP="${HERMES_APP:-/opt/hermes}"
HERMES_APP_PYTHON="${HERMES_APP_PYTHON:-$HERMES_APP/.venv/bin/python}"

# Hermes's own migration: backs up config.yaml and .env under backups/config/, then upgrades.
hermes_migrate_settings() {
  timeout 30 "$HERMES_APP_PYTHON" "$HERMES_APP/scripts/docker_config_migrate.py" \
    || echo "WARN: hermes settings migration failed (rc=$?) — continuing with the existing config.yaml" >&2
}

# Hermes 1.x hands dashboard chats to the gateway and starts a cut-down one (no messaging, no cron)
# when none is up yet. Ours starts beside the dashboard, so on a large state.db the cut-down one won
# the race and held the real one back. "legacy" keeps chats in the dashboard, as before 1.x. A value
# the user set stays.
hermes_keep_dashboard_chats_local() {
  python3 - "$HERMES_HOME/config.yaml" <<'PY' || echo "WARN: could not set dashboard.sessions — the gateway may start late" >&2
import os, shutil, sys, yaml
path = sys.argv[1]
with open(path) as f:
    config = yaml.safe_load(f) or {}
dashboard = config.get("dashboard") or {}
if dashboard.get("sessions") is None:
    config["dashboard"] = {**dashboard, "sessions": "legacy"}
    with open(path + ".tmp", "w") as f:
        yaml.safe_dump(config, f, sort_keys=False, allow_unicode=True)
    shutil.copymode(path, path + ".tmp")
    os.replace(path + ".tmp", path)
PY
}

# superpowers ships manifests for other tools in hidden folders. Hermes 1.x reads these two as
# broken plugins of its own and then refuses to install ANY plugin, Hindsight included.
_hermes_set_aside_foreign_manifests() {
  local dir aside="$HERMES_HOME/backups/foreign-plugin-manifests"
  for dir in "$HERMES_HOME"/plugins/superpowers/{.muse-plugin,.antigravity-plugin}; do
    [ -d "$dir" ] || continue
    mkdir -p "$aside" && rm -rf "${aside:?}/${dir##*/}" && mv "$dir" "$aside/" \
      || echo "WARN: could not move $dir aside — plugin installs may be refused" >&2
  done
}

# $1 = seconds before giving up, $2 = seconds to wait for another installer
_hermes_install_hindsight() {
  timeout "$1" "$HERMES_APP_PYTHON" -c \
    "import sys; from pathlib import Path; from hermes_cli import memory_provider_migration as m; h = Path(sys.argv[1]); sys.exit(0 if m.migrate_home(h, install=m._install_into(h, consent=True), wait=float(sys.argv[2])) else 1)" \
    "$HERMES_HOME" "$2" \
    && echo "hermes_prepare: installed the hindsight plugin"
}

hermes_prepare_plugins() {
  _hermes_set_aside_foreign_manifests
  timeout 30 "$HERMES_APP_PYTHON" "$HERMES_APP/tools/skills_sync.py" \
    || echo "WARN: hermes skills sync failed (rc=$?) — continuing" >&2
  timeout 60 "$HERMES_APP_PYTHON" -c \
    "import sys; from pathlib import Path; from pm.recovery import refresh_dependencies; print('hermes dependencies:', refresh_dependencies(Path(sys.argv[1])))" \
    "$HERMES_APP" \
    || echo "WARN: hermes dependency refresh failed (rc=$?) — continuing" >&2

  # Hindsight left Hermes's core in 0.21.5 and is now a catalog plugin on the volume. Installing
  # it before the gateway starts means no conversation begins without memory. The first install
  # downloads its libraries, so one that runs out of time is finished beside the running gateway.
  if [ "${HERMES_MEMORY_PROVIDER:-}" = hindsight ] && [ ! -d "$HERMES_HOME/plugins/hindsight" ]; then
    if ! _hermes_install_hindsight 150 30; then
      echo "WARN: the hindsight plugin is not installed yet — Hermes has no long-term memory until it is. Trying again in the background; by hand: hermes plugins install hindsight" >&2
      _hermes_install_hindsight 900 600 &
    fi
  fi
}
