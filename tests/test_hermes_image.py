"""The image keeps what the cron jobs and the service depend on when Hermes is upgraded."""
import os
import pathlib
import re
import subprocess

import yaml

ROOT = pathlib.Path(__file__).resolve().parents[1]


def test_every_base_image_is_pinned_by_digest():
    froms = re.findall(r"^FROM (\S+)", (ROOT / "Dockerfile").read_text(), flags=re.M)
    assert froms and all(re.search(r"@sha256:[0-9a-f]{64}$", f) for f in froms), froms


def _run_prepare(tmp_path, python_body, provider="hindsight"):
    home = tmp_path / "home"
    home.mkdir(exist_ok=True)
    fake = tmp_path / "python"
    fake.write_text(f"#!/bin/bash\necho \"$*\" >> {tmp_path}/calls\n{python_body}\n")
    fake.chmod(0o755)
    bindir = tmp_path / "bin"
    bindir.mkdir(exist_ok=True)
    (bindir / "timeout").write_text('#!/bin/bash\nshift\nexec "$@"\n')
    (bindir / "timeout").chmod(0o755)
    return home, subprocess.run(
        ["bash", "-c", f"set -e; source {ROOT}/bootstrap/hermes_prepare.sh; "
                       "hermes_migrate_settings; hermes_prepare_plugins; echo BOOTED"],
        env={**os.environ, "PATH": f"{bindir}:{os.environ['PATH']}", "HERMES_HOME": str(home),
             "HERMES_APP_PYTHON": str(fake), "HERMES_MEMORY_PROVIDER": provider},
        capture_output=True, text=True)


def test_failed_preparation_warns_but_never_blocks_the_boot(tmp_path):
    _, r = _run_prepare(tmp_path, "exit 1")
    assert r.returncode == 0 and "BOOTED" in r.stdout
    assert "no long-term memory" in r.stderr and "settings migration failed" in r.stderr


def test_hindsight_plugin_is_installed_only_when_missing_and_wanted(tmp_path):
    home, r = _run_prepare(tmp_path, "exit 0")
    assert "installed the hindsight plugin" in r.stdout
    (home / "plugins" / "hindsight").mkdir(parents=True)
    assert "installed the hindsight plugin" not in _run_prepare(tmp_path, "exit 0")[1].stdout
    (home / "plugins" / "hindsight").rmdir()
    assert "hindsight plugin" not in _run_prepare(tmp_path, "exit 0", provider="")[1].stdout


def test_pairing_dir_follows_hermes(tmp_path):
    """Hermes ignores an EMPTY legacy pairing/ dir; reading it hid every pending request."""
    src = (ROOT / "server.py").read_text()
    fn = src[src.index("def _pairing_dir"):src.index("PAIRING_DIR = _pairing_dir()")]
    ns = {"Path": pathlib.Path, "HERMES_HOME": str(tmp_path)}
    exec(fn, ns)
    (tmp_path / "pairing").mkdir()
    assert ns["_pairing_dir"]() == tmp_path / "platforms" / "pairing"
    (tmp_path / "pairing" / "telegram-approved.json").write_text("{}")
    assert ns["_pairing_dir"]() == tmp_path / "pairing"


def test_manifests_for_other_tools_are_set_aside_not_deleted(tmp_path):
    sp = tmp_path / "home" / "plugins" / "superpowers"
    for name in (".muse-plugin", ".antigravity-plugin", ".hermes-plugin", "skills"):
        (sp / name).mkdir(parents=True)
        (sp / name / "f").write_text(name)
    home, _ = _run_prepare(tmp_path, "exit 0")
    assert sorted(p.name for p in sp.iterdir()) == [".hermes-plugin", "skills"]
    aside = home / "backups" / "foreign-plugin-manifests"
    assert (aside / ".muse-plugin" / "f").read_text() == ".muse-plugin"
    assert (aside / ".antigravity-plugin" / "f").exists()
    sp.joinpath(".muse-plugin").mkdir()  # a plugin update brings it back
    assert "BOOTED" in _run_prepare(tmp_path, "exit 0")[1].stdout and not (sp / ".muse-plugin").exists()


def test_job_path_drops_only_hermes_private_pythons():
    keep = ["/opt/hermes/libexec", "/data/work/curaition/.venv/bin", "/opt/hermes/tools/node-26/bin", "/usr/local/bin", "/usr/bin", "/bin"]
    drop = ["/opt/hermes/tools/python-3.14.9+x/bin", "/data/.hermes/installs/a/environments/b/venv/bin"]
    path = ":".join([keep[0], drop[0], keep[1], drop[1], *keep[2:]])
    r = subprocess.run(["/bin/bash", "-c", 'echo "$PATH"'], capture_output=True, text=True,
                       env={"PATH": path, "BASH_ENV": str(ROOT / "bootstrap" / "job_path.sh")})
    assert r.stdout.strip().split(":") == keep and not r.stderr


def test_boot_time_limits_fit_railways_health_check():
    text = (ROOT / "bootstrap" / "hermes_prepare.sh").read_text()
    limits = re.findall(r"timeout (\d+) |if ! _hermes_install_hindsight (\d+) ", text)
    limits = [a or b for a, b in limits]
    health = int(re.search(r"healthcheckTimeout = (\d+)", (ROOT / "railway.toml").read_text()).group(1))
    assert len(limits) == 4 and sum(map(int, limits)) < health


def test_dashboard_chats_stay_local_unless_the_user_chose(tmp_path):
    cfg = tmp_path / "config.yaml"

    def run():
        return subprocess.run(["bash", "-c", f"set -e; source {ROOT}/bootstrap/hermes_prepare.sh; "
                               "hermes_keep_dashboard_chats_local; echo BOOTED"],
                              env={**os.environ, "HERMES_HOME": str(tmp_path)}, capture_output=True, text=True)

    cfg.write_text("model:\n  default: m\ndashboard:\n  theme: dark\n")
    cfg.chmod(0o600)
    run()
    assert yaml.safe_load(cfg.read_text()) == {"model": {"default": "m"}, "dashboard": {"theme": "dark", "sessions": "legacy"}}
    assert cfg.stat().st_mode & 0o777 == 0o600
    cfg.write_text("dashboard:\n  sessions: gateway\n")
    run()
    assert cfg.read_text() == "dashboard:\n  sessions: gateway\n"
    cfg.write_text("a: [")
    r = run()
    assert "BOOTED" in r.stdout and "WARN" in r.stderr and cfg.read_text() == "a: ["


def test_hindsight_install_that_fails_is_retried_in_the_background(tmp_path):
    flag = tmp_path / "second"
    body = f'case "$*" in *memory_provider*) [ -e {flag} ] && exit 0; touch {flag}; exit 1;; esac'
    r = _run_prepare(tmp_path, body)[1]
    assert "not installed yet" in r.stderr and "installed the hindsight plugin" in r.stdout
