#!/usr/bin/env bash
# oMPX master installer: supported Linux distribution and role dispatcher.
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
oMPX installer

Usage:
  sudo ./install [install] [--no-start] [--skip-nginx] [--non-interactive]
  sudo ./install --help

The supported baseline installation is the oMPX Web UI, Nginx reverse proxy,
and Liquidsoap preview runtime on Ubuntu/Debian. Hardware-dependent ALSA and
Icecast broadcast processing is not enabled automatically.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ ! -r /etc/os-release ]]; then
  echo "[ERROR] Cannot identify Linux distribution." >&2
  exit 1
fi
. /etc/os-release
case "${ID:-}" in
  ubuntu|debian) ;;
  *) echo "[ERROR] oMPX installation currently supports Ubuntu and Debian only (detected: ${ID:-unknown})." >&2; exit 1 ;;
esac

ROLE="install"
if [[ "${1:-}" != "" && "${1:-}" != --* ]]; then
  ROLE="$1"
  shift
fi

case "$ROLE" in
  install|full|encoding)
    exec "${SCRIPT_DIR}/encoder/scripts/install.sh" "$@"
    ;;
  processing|decoding)
    echo "[ERROR] The '$ROLE' role is not independently implemented yet." >&2
    echo "[INFO] Use 'install' for the supported baseline runtime." >&2
    exit 2
    ;;
  icecast)
    exec "${SCRIPT_DIR}/encoder/scripts/configure_icecast.sh" "$@"
    ;;
  alsa)
    exec "${SCRIPT_DIR}/encoder/scripts/configure_alsa.sh" "$@"
    ;;
  *)
    echo "[ERROR] Unknown install role: $ROLE" >&2
    usage >&2
    exit 2
    ;;
esac
