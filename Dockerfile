# Python 3.12 + uv for everything that is NOT Hermes itself: our admin server, the
# bootstrap scripts, and the cron jobs' scripts and checkouts. Hermes 1.x runs on its own
# Python 3.14, which must not become the `python3` those jobs see: /data/work/curaition/.venv
# links to /usr/local/bin/python3 and holds 3.12 packages.
FROM ghcr.io/astral-sh/uv:0.12.3-python3.12-trixie-slim@sha256:13a15bf8da80cc7cad97711a8a2e094756a9e79feb247d0b496a8cc647fd7d3b AS python312

# The official Hermes image: Hermes, its dashboard/TUI bundles, Node, and a SQLite without
# the WAL-reset corruption bug, all prebuilt. Pinned by digest, so a build is reproducible
# and needs no GitHub download. To upgrade, change the tag and digest together:
#   docker buildx imagetools inspect nousresearch/hermes-agent:vX.Y.Z
# A HERMES_REF service variable no longer has any effect.
FROM nousresearch/hermes-agent:v1.0.7@sha256:23c880e74ba785f7a6a39455a712bf2a1d4c798d63aa29034919a1464383c68f

USER root

# The base ships /usr/bin/tini as a shim that starts its own supervisor (s6), which would
# bypass start.sh. Installing the real tini replaces it; railway.toml starts through it.
RUN apt-get -o Acquire::Retries=3 update && \
    apt-get -o Acquire::Retries=3 install -y --no-install-recommends tini openssl && \
    curl -fsSL --retry 5 --retry-all-errors --retry-max-time 60 https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        -o /usr/share/keyrings/githubcli-archive-keyring.gpg && \
    chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg && \
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends gh && \
    rm -rf /var/lib/apt/lists/* && \
    /usr/bin/tini --version

COPY --from=python312 /usr/local/bin/uv /usr/local/bin/uvx /usr/local/bin/python3.12 /usr/local/bin/
COPY --from=python312 /usr/local/lib/python3.12 /usr/local/lib/python3.12
COPY --from=python312 /usr/local/lib/libpython3.12.so.1.0 /usr/local/lib/
# Hermes's own environment reaches its Python 3.14 through /usr/local/bin/python3. Point it at
# the real interpreter first, then hand that name to 3.12. The last two lines prove both.
RUN ldconfig && \
    hermes_python="$(readlink -f /usr/local/bin/python3)" && \
    ln -sf "$hermes_python" /opt/hermes/.venv/bin/python && \
    sed -i "s|^home = .*|home = $(dirname "$hermes_python")|" /opt/hermes/.venv/pyvenv.cfg && \
    ln -sf python3.12 /usr/local/bin/python3 && \
    ln -sf python3.12 /usr/local/bin/python && \
    /usr/local/bin/python3 -c 'import sys, ssl, sqlite3; assert sys.version_info[:2] == (3, 12)' && \
    HERMES_HOME=/tmp/check HERMES_DOCKER_EXEC_AS_ROOT=1 /opt/hermes/bin/hermes cron list && rm -rf /tmp/check

COPY requirements.txt /app/requirements.txt
RUN uv pip install --python /usr/local/bin/python3.12 --system --break-system-packages --no-cache -r /app/requirements.txt

COPY server.py /app/server.py
COPY templates/ /app/templates/
COPY start.sh /app/start.sh
COPY bootstrap/ /app/bootstrap/
RUN chmod +x /app/start.sh /app/bootstrap/*.sh /app/bootstrap/*.py && mkdir -p /data/.hermes

# The volume is owned by root and the service has always run as root, so the base image's
# switch to its own user is turned off. HERMES_WRITE_SAFE_ROOT is /opt/data in the base and
# would refuse every write to /data.
ENV HOME=/data \
    HERMES_HOME=/data/.hermes \
    HERMES_DOCKER_EXEC_AS_ROOT=1 \
    HERMES_ALLOW_ROOT_GATEWAY=1 \
    HERMES_WRITE_SAFE_ROOT= \
    BASH_ENV=/app/bootstrap/job_path.sh \
    PATH=/opt/hermes/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# Login shells reset PATH; the base's version of this file would put Python 3.14 first.
RUN echo 'PATH="/opt/hermes/bin:$PATH"; export PATH' > /etc/profile.d/hermes.sh

WORKDIR /app
ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["/app/start.sh"]
