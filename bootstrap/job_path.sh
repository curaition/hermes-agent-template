# shellcheck shell=bash
# Sourced by every non-interactive bash through BASH_ENV (see Dockerfile).
# Hermes 1.x puts its private Python 3.14 first on PATH for script jobs. That Python has none
# of the libraries our jobs import, so drop those folders and let `python3` be 3.12 again.
# Only Hermes's own folders go: a job's activated virtualenv keeps its place.
_hermes_job_path() {
  local entry kept="" IFS=:
  set -f
  for entry in $PATH; do
    case "$entry" in
      /opt/hermes/tools/python-*/bin | */.hermes/installs/*/environments/*/venv/bin) ;;
      *) kept="${kept:+$kept:}$entry" ;;
    esac
  done
  set +f
  PATH="$kept"
}
case "$-" in *f*) ;; *) _hermes_job_path ;; esac
unset -f _hermes_job_path
