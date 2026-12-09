#!/usr/bin/env bash
# oMPX Ubuntu/Debian installer. Installs only components present and wired in
# this repository; hardware-dependent broadcast processing is deliberately not
# enabled until ALSA/Icecast inputs are configured.
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ENCODER_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd -- "${ENCODER_DIR}/.." && pwd)"
source "${SCRIPT_DIR}/common.sh"

NO_START=0
SKIP_NGINX=0
for arg in "$@"; do
  case "$arg" in
    --no-start) NO_START=1 ;;
    --skip-nginx) SKIP_NGINX=1 ;;
    --non-interactive) ;;
    -h|--help)
      cat <<'EOF'
Usage: sudo ./install install [--no-start] [--skip-nginx] [--non-interactive]

Installs the oMPX Web UI backend, Nginx reverse-proxy configuration, and
Liquidsoap preview runtime. It does not enable hardware-dependent ALSA/Icecast
broadcast processing automatically.
  --no-start       Install files and units but do not start/enable services.
  --skip-nginx     Do not install or configure Nginx.
  --non-interactive Do not prompt; currently the default behavior.
EOF
      exit 0
      ;;
    *) echo "[ERROR] Unknown installer option: $arg" >&2; exit 2 ;;
  esac
done

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] Run the installer with sudo: sudo ./install install" >&2
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  echo "[ERROR] Cannot identify Linux distribution." >&2
  exit 1
fi
. /etc/os-release
case "${ID:-}" in
  ubuntu|debian) ;;
  *) echo "[ERROR] This installer currently supports Ubuntu and Debian only (detected: ${ID:-unknown})." >&2; exit 1 ;;
esac

export DEBIAN_FRONTEND=noninteractive
apt-get update
packages=(python3 python3-requests liquidsoap ffmpeg)
if (( SKIP_NGINX == 0 )); then packages+=(nginx); fi
apt-get install -y "${packages[@]}"

if ! getent group "${OMPX_USER}" >/dev/null; then
  groupadd --system "${OMPX_USER}"
fi
if ! id "${OMPX_USER}" >/dev/null 2>&1; then
  useradd --system --gid "${OMPX_USER}" --create-home --home-dir "${OMPX_HOME}" --shell "${OMPX_SHELL}" "${OMPX_USER}"
fi
install -d -o "${OMPX_USER}" -g "${OMPX_USER}" -m 0750 "${OMPX_HOME}" "${OMPX_LOG_DIR}" "${OMPX_HOME}/rds/prog1" "${OMPX_HOME}/rds/prog2"
install -d -o root -g root -m 0755 "${SYS_SCRIPTS_DIR}"

# Deploy the files the web service imports or serves. Avoid copying the
# repository wholesale into /opt, and keep runtime ownership explicit.
runtime_files=(
  ompx-web-ui.py
  rds_utils.py
  index.html
  main.js
  preloader.css
  ompx-preview.liq
  ompx-processing.liq
)
for file in "${runtime_files[@]}"; do
  if [[ ! -f "${ENCODER_DIR}/${file}" ]]; then
    echo "[ERROR] Required runtime file is missing: ${ENCODER_DIR}/${file}" >&2
    exit 1
  fi
  install -o root -g "${OMPX_USER}" -m 0640 "${ENCODER_DIR}/${file}" "${SYS_SCRIPTS_DIR}/${file}"
done
chown -R root:"${OMPX_USER}" "${SYS_SCRIPTS_DIR}"
chmod 0750 "${SYS_SCRIPTS_DIR}"
chmod 0640 "${SYS_SCRIPTS_DIR}"/*

# Install the actual unit files from their repository locations.
install -o root -g root -m 0644 "${ENCODER_DIR}/ompx-web-ui.service" "${SYSTEMD_DIR}/ompx-web-ui.service"
install -o root -g root -m 0644 "${SCRIPT_DIR}/ompx-liquidsoap-preview.service" "${SYSTEMD_DIR}/ompx-liquidsoap-preview.service"

if (( SKIP_NGINX == 0 )); then
  install -d -m 0755 /etc/nginx/sites-available /etc/nginx/sites-enabled
  install -o root -g root -m 0644 "${ENCODER_DIR}/ompx-nginx.conf" /etc/nginx/sites-available/ompx
  ln -sfn /etc/nginx/sites-available/ompx /etc/nginx/sites-enabled/ompx
  nginx -t
fi

if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
  systemctl daemon-reload
  if (( NO_START == 0 )); then
    systemctl enable --now ompx-web-ui.service
    if (( SKIP_NGINX == 0 )); then systemctl enable --now nginx.service; fi
  else
    echo "[INFO] --no-start selected; services were installed but not started or enabled."
  fi
else
  echo "[INFO] No running systemd detected; service units were installed but not started."
fi

echo
echo "[SUCCESS] oMPX Web UI runtime installed in ${SYS_SCRIPTS_DIR}."
echo "[INFO] Backend: http://127.0.0.1:5000"
if (( SKIP_NGINX == 0 )); then echo "[INFO] Nginx proxy: http://127.0.0.1:8082"; fi
echo "[INFO] Preview service unit installed but not enabled automatically."
echo "[IMPORTANT] The ALSA/Icecast broadcast chain is hardware/configuration dependent and has NOT been enabled."
