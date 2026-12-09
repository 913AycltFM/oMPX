#!/usr/bin/env bash
# Configure Icecast without relying on developer-workspace paths or replacing
# the service account's entire shell profile.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] Run this configuration step with sudo/root." >&2
  exit 1
fi

ICECAST_HOST="${ICECAST_HOST:-127.0.0.1}"
ICECAST_PORT="${ICECAST_PORT:-8000}"
ICECAST_SOURCE_USER="${ICECAST_SOURCE_USER:-source}"
ICECAST_MOUNT="${ICECAST_MOUNT:-/mpx}"

if [[ -t 0 ]] && command -v whiptail >/dev/null 2>&1; then
  ICECAST_HOST="$(whiptail --title "Icecast Config" --inputbox "Enter Icecast host/IP:" 10 60 "${ICECAST_HOST}" 3>&1 1>&2 2>&3)" || exit 1
  ICECAST_PORT="$(whiptail --title "Icecast Config" --inputbox "Enter Icecast port:" 10 60 "${ICECAST_PORT}" 3>&1 1>&2 2>&3)" || exit 1
  ICECAST_SOURCE_USER="$(whiptail --title "Icecast Config" --inputbox "Enter Icecast source username:" 10 60 "${ICECAST_SOURCE_USER}" 3>&1 1>&2 2>&3)" || exit 1
  ICECAST_PASSWORD="$(whiptail --title "Icecast Config" --passwordbox "Enter Icecast source/admin password (blank generates one):" 10 70 3>&1 1>&2 2>&3)" || exit 1
  ICECAST_MOUNT="$(whiptail --title "Icecast Config" --inputbox "Enter Icecast mountpoint:" 10 60 "${ICECAST_MOUNT}" 3>&1 1>&2 2>&3)" || exit 1
else
  read -r -p "Icecast host/IP [${ICECAST_HOST}]: " value || true; ICECAST_HOST="${value:-${ICECAST_HOST}}"
  read -r -p "Icecast port [${ICECAST_PORT}]: " value || true; ICECAST_PORT="${value:-${ICECAST_PORT}}"
  read -r -p "Icecast source username [${ICECAST_SOURCE_USER}]: " value || true; ICECAST_SOURCE_USER="${value:-${ICECAST_SOURCE_USER}}"
  read -r -s -p "Icecast password (blank generates one): " ICECAST_PASSWORD; echo
  read -r -p "Icecast mountpoint [${ICECAST_MOUNT}]: " value || true; ICECAST_MOUNT="${value:-${ICECAST_MOUNT}}"
fi

if [[ -z "${ICECAST_PASSWORD:-}" ]]; then
  ICECAST_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
fi
[[ "${ICECAST_PORT}" =~ ^[0-9]{1,5}$ ]] && (( ICECAST_PORT >= 1 && ICECAST_PORT <= 65535 )) || { echo "[ERROR] Invalid Icecast port." >&2; exit 1; }
[[ "${ICECAST_MOUNT}" == /* && "${ICECAST_MOUNT}" != *[[:space:]]* ]] || { echo "[ERROR] Mountpoint must start with / and contain no spaces." >&2; exit 1; }

ICECAST_ETC_DIR="/etc/icecast2"
ICECAST_XML="${ICECAST_ETC_DIR}/icecast.xml"
ICECAST_TEMPLATE="${SCRIPT_DIR}/../icecast.xml.example"
install -d -m 0755 "${ICECAST_ETC_DIR}"
if [[ ! -f "${ICECAST_XML}" ]]; then
  [[ -f "${ICECAST_TEMPLATE}" ]] || { echo "[ERROR] Icecast template not found: ${ICECAST_TEMPLATE}" >&2; exit 1; }
  install -m 0640 "${ICECAST_TEMPLATE}" "${ICECAST_XML}"
fi

# Update only the relevant XML elements using the standard-library parser;
# values are escaped correctly and the existing Icecast structure is retained.
python3 - "${ICECAST_XML}" "${ICECAST_HOST}" "${ICECAST_PORT}" "${ICECAST_PASSWORD}" <<'PY'
import sys
import xml.etree.ElementTree as ET

path, host, port, password = sys.argv[1:]
tree = ET.parse(path)
root = tree.getroot()
def required(parent, name):
    node = parent.find(name)
    if node is None:
        node = ET.SubElement(parent, name)
    return node

required(root, "hostname").text = host
auth = required(root, "authentication")
required(auth, "source-password").text = password
required(auth, "admin-password").text = password
required(auth, "relay-password").text = password
socket_node = root.find("listen-socket")
if socket_node is None:
    socket_node = ET.SubElement(root, "listen-socket")
required(socket_node, "port").text = port
tree.write(path, encoding="utf-8", xml_declaration=True)
PY
chmod 0640 "${ICECAST_XML}"

# Keep oMPX connection settings separate from and non-destructive to .profile.
CONFIG_DIR="${OMPX_HOME}/.config/ompx"
install -d -o "${OMPX_USER}" -g "${OMPX_USER}" -m 0700 "${CONFIG_DIR}"
CONFIG_FILE="${CONFIG_DIR}/icecast.env"
umask 077
cat > "${CONFIG_FILE}" <<EOF
ICECAST_HOST='${ICECAST_HOST}'
ICECAST_PORT='${ICECAST_PORT}'
ICECAST_SOURCE_USER='${ICECAST_SOURCE_USER}'
ICECAST_PASSWORD='${ICECAST_PASSWORD}'
ICECAST_MOUNT='${ICECAST_MOUNT}'
EOF
chown "${OMPX_USER}:${OMPX_USER}" "${CONFIG_FILE}"
chmod 0600 "${CONFIG_FILE}"

# Existing oMPX runtime scripts source ~/.profile. Preserve unrelated profile
# content while replacing only the block managed by this configuration step.
PROFILE="${OMPX_HOME}/.profile"
python3 - "${PROFILE}" "${ICECAST_HOST}" "${ICECAST_PORT}" "${ICECAST_SOURCE_USER}" "${ICECAST_PASSWORD}" "${ICECAST_MOUNT}" <<'PY'
from pathlib import Path
import shlex
import sys

path = Path(sys.argv[1])
keys = ("ICECAST_HOST", "ICECAST_PORT", "ICECAST_SOURCE_USER", "ICECAST_PASSWORD", "ICECAST_MOUNT")
values = dict(zip(keys, sys.argv[2:]))
begin = "# BEGIN oMPX managed Icecast settings"
end = "# END oMPX managed Icecast settings"
old = path.read_text() if path.exists() else ""
lines = old.splitlines()
kept = []
inside = False
for line in lines:
    if line == begin:
        inside = True
        continue
    if line == end:
        inside = False
        continue
    if not inside:
        kept.append(line)
block = [begin] + [f"{key}={shlex.quote(values[key])}" for key in keys] + [end]
while kept and not kept[-1].strip():
    kept.pop()
updated = "\\n".join(kept + ([""] if kept else []) + block) + "\\n"
path.write_text(updated)
PY
chown "${OMPX_USER}:${OMPX_USER}" "${PROFILE}"
chmod 0600 "${PROFILE}"

echo "[ICECAST] Configuration saved to ${ICECAST_XML}."
echo "[ICECAST] oMPX connection settings saved to ${CONFIG_FILE} (mode 0600)."
if command -v whiptail >/dev/null 2>&1 && [[ -t 0 ]]; then
  whiptail --title "Icecast Config" --msgbox "Icecast configuration updated. Review the Icecast service status before starting the audio pipeline." 10 70
fi
