#!/usr/bin/env bash
# Safely remove oMPX-owned runtime files and service units only.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

if [ "$(id -u)" -ne 0 ]; then
  echo "[ERROR] Run uninstall with sudo/root." >&2
  exit 1
fi

echo "[UNINSTALL] This removes oMPX service units and /opt/mpx-radio."
echo "[UNINSTALL] It preserves the ompx account/home, Nginx, Icecast, ALSA,"
echo "[UNINSTALL] Liquidsoap packages, shared configuration, and other websites."
if [ "${OMPX_UNINSTALL_CONFIRM:-}" != "YES" ]; then
  if [ ! -t 0 ]; then
    echo "[ERROR] Non-interactive uninstall requires OMPX_UNINSTALL_CONFIRM=YES." >&2
    exit 1
  fi
  read -r -p "Type YES to remove oMPX runtime files: " CONFIRM
  [ "$CONFIRM" = "YES" ] || { echo "[UNINSTALL] Cancelled."; exit 1; }
fi

services=(
  mpx-processing-alsa.service mpx-watchdog.service mpx-stream-pull.service
  mpx-source1.service mpx-source2.service rds-sync-prog1.service
  rds-sync-prog2.service stereo-tool-enterprise.service
  ompx-web-ui.service ompx-web-kiosk.service
  ompx-liquidsoap.service ompx-liquidsoap-preview.service
)
for svc in "${services[@]}"; do
  service_action stop "$svc"
  service_action disable "$svc"
  rm -f "$SYSTEMD_DIR/$svc"
done

rm -f "$STEREO_TOOL_ENTERPRISE_LAUNCHER" "$OMPX_ADD"
rm -f "$OMPX_AUDIO_UDEV_RULE"
rm -f "$ASOUND_MAP_HELPER" "$ASOUND_SWITCH_HELPER"
rm -rf "$SYS_SCRIPTS_DIR"
rm -rf "$OMPX_LOG_DIR"
if command -v crontab >/dev/null 2>&1 && id -u "$OMPX_USER" >/dev/null 2>&1; then
  current_cron="$(crontab -u "$OMPX_USER" -l 2>/dev/null || true)"
  if [ -n "$current_cron" ]; then
    printf '%s\n' "$current_cron" | grep -vF "$SYS_SCRIPTS_DIR/" | crontab -u "$OMPX_USER" - || true
  fi
fi
if has_systemd; then
  systemctl daemon-reload
fi
echo "[UNINSTALL] oMPX runtime removed. The ompx account and shared system packages were preserved."
