#!/usr/bin/env bash
set -euo pipefail
PROFILE="/home/ompx/.profile"
[ -f "${PROFILE}" ] && . "${PROFILE}"
STEREO_TOOL_CMD="/usr/local/bin/stereo-tool"
SAMPLE_RATE=192000
PROG1_ALSA_IN="${PROG1_ALSA_IN:-ompx_prg1in_cap}"
PROG2_ALSA_IN="${PROG2_ALSA_IN:-ompx_prg2in_cap}"
PROGRAM2_ENABLED="${PROGRAM2_ENABLED:-false}"
SYS_SCRIPTS_DIR="/opt/mpx-radio"
OMPX_LOG_DIR="/home/ompx/logs"
LOOPBACK_CARD_REF="${LOOPBACK_CARD_REF:-}"
MPX_LEFT_MONO="/tmp/mpx_left.pcm"; MPX_RIGHT_MONO="/tmp/mpx_right.pcm"
MPX_LEFT_OUT="${MPX_LEFT_MONO}.out"; MPX_RIGHT_OUT="${MPX_RIGHT_MONO}.out"
MPX_STEREO_FIFO="/tmp/mpx_stereo.pcm"
_log(){ logger -t mpx "$*"; echo "$(date +'%F %T') $*"; }
detect_loopback_card(){
  local card_ref=""
  card_ref=$(aplay -l 2>/dev/null | awk '/\[Loopback\]/{gsub(":", "", $2); print $2; exit}')
  if [ -n "${card_ref}" ]; then echo "${card_ref}"; return 0; fi
  card_ref=$(awk -F'[][]' '/Loopback/ {gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1); split($1, a, /[[:space:]]+/); print a[1]; exit}' /proc/asound/cards 2>/dev/null)
  if [ -n "${card_ref}" ]; then echo "${card_ref}"; return 0; fi
  echo "Loopback"
}
wait_for_alsa_endpoint(){
  local mode="$1"
  local endpoint="$2"
  local timeout_sec="${3:-30}"
  local waited=0
  while [ "${waited}" -lt "${timeout_sec}" ]; do
    if [ "${mode}" = "capture" ]; then
      if arecord -L 2>/dev/null | grep -q "^${endpoint}$"; then return 0; fi
    else
      if aplay -L 2>/dev/null | grep -q "^${endpoint}$"; then return 0; fi
    fi
    sleep 1
    waited=$((waited + 1))
  done
  return 1
}
mkdir -p "${OMPX_LOG_DIR}" || true
if [ -z "${LOOPBACK_CARD_REF}" ]; then
  LOOPBACK_CARD_REF="$(detect_loopback_card)"
  _log "Auto-detected loopback card: ${LOOPBACK_CARD_REF}"
fi
PROGRAM2_ENABLED="${PROGRAM2_ENABLED,,}"

for n in 1 2; do
  wrapper="${SYS_SCRIPTS_DIR}/source${n}.sh"
  log_file="${OMPX_LOG_DIR}/radio-source${n}.log"
  if [ -x "${wrapper}" ] && ! pgrep -f "${wrapper}" >/dev/null 2>&1; then
    nohup "${wrapper}" >>"${log_file}" 2>&1 &
    _log "Started ${wrapper} for upstream ingest"
  fi
done

wait_for_alsa_endpoint capture "${PROG1_ALSA_IN}" 60 || true
if ! arecord -L 2>/dev/null | grep -q "^${PROG1_ALSA_IN}$"; then
  PROG1_ALSA_IN="hw:${LOOPBACK_CARD_REF},1,0"
  _log "Fallback capture endpoint for Program 1: ${PROG1_ALSA_IN}"
fi
if [ "${PROGRAM2_ENABLED}" = "true" ]; then
  wait_for_alsa_endpoint capture "${PROG2_ALSA_IN}" 60 || true
  if ! arecord -L 2>/dev/null | grep -q "^${PROG2_ALSA_IN}$"; then
    PROG2_ALSA_IN="hw:${LOOPBACK_CARD_REF},1,1"
    _log "Fallback capture endpoint for Program 2: ${PROG2_ALSA_IN}"
  fi
else
  PROG2_ALSA_IN=""
  _log "PROGRAM2_ENABLED=false; Program 2 capture disabled"
fi
_log "Using capture endpoints: PROG1_ALSA_IN=${PROG1_ALSA_IN}, PROG2_ALSA_IN=${PROG2_ALSA_IN}"

for p in "$MPX_LEFT_MONO" "$MPX_RIGHT_MONO" "$MPX_LEFT_OUT" "$MPX_RIGHT_OUT" "$MPX_STEREO_FIFO"; do rm -f "$p" || true; mkfifo "$p"; done
ffmpeg -hide_banner -loglevel warning -f alsa -thread_queue_size 10240 -i "${PROG1_ALSA_IN}" -filter_complex "[0:a]pan=mono|c0=0.5*c0+0.5*c1[out]" -map "[out]" -f s16le -ac 1 -ar ${SAMPLE_RATE} - > "${MPX_LEFT_MONO}" &
FF_PROG1_MONO_PID=$!; _log "Spawned PROG1 mono extractor pid $FF_PROG1_MONO_PID"
if [ "${PROGRAM2_ENABLED}" = "true" ] && (arecord -L 2>/dev/null | grep -q "^${PROG2_ALSA_IN}$" || [[ "${PROG2_ALSA_IN}" == hw:Loopback,* ]]); then
ffmpeg -hide_banner -loglevel warning -f alsa -thread_queue_size 10240 -i "${PROG2_ALSA_IN}" -filter_complex "[0:a]pan=mono|c0=0.5*c0+0.5*c1[out]" -map "[out]" -f s16le -ac 1 -ar ${SAMPLE_RATE} - > "${MPX_RIGHT_MONO}" &
FF_PROG2_MONO_PID=$!; _log "Spawned PROG2 mono extractor pid ${FF_PROG2_MONO_PID:-0}"
else
( while :; do dd if=/dev/zero bs=4096 count=256 status=none; sleep 0.1; done ) > "${MPX_RIGHT_MONO}" &
SILENCE_PID=$!
_log "Program 2 not active/available; injecting silence on right channel"
fi
"${STEREO_TOOL_CMD}" --mode live --left-fifo "${MPX_LEFT_MONO}" --right-fifo "${MPX_RIGHT_MONO}" --out-left-fifo "${MPX_LEFT_OUT}" --out-right-fifo "${MPX_RIGHT_OUT}" &
STEREO_PID=$!; _log "Started stereo-tool wrapper pid ${STEREO_PID}"
ffmpeg -hide_banner -loglevel warning -f s16le -ar ${SAMPLE_RATE} -ac 1 -i "${MPX_LEFT_OUT}" -f s16le -ar ${SAMPLE_RATE} -ac 1 -i "${MPX_RIGHT_OUT}" -filter_complex "[0:a][1:a]join=inputs=2:channel_layout=stereo[aout]" -map "[aout]" -f s16le -ar ${SAMPLE_RATE} -ac 2 - > "${MPX_STEREO_FIFO}" &
FF_MERGE_PID=$!; _log "ffmpeg merge pid $FF_MERGE_PID"
ALSA_OUTPUT="${ALSA_OUTPUT:-}"
if [ -z "$ALSA_OUTPUT" ]; then
if wait_for_alsa_endpoint playback "ompx_prg1mpx" 20; then
ALSA_OUTPUT="ompx_prg1mpx"
elif aplay -l 2>/dev/null | grep -qi loopback; then
ALSA_OUTPUT="hw:${LOOPBACK_CARD_REF},0,0"
fi
fi
if [ -z "$ALSA_OUTPUT" ]; then _log "No ALSA output selected."; exit 1; fi
ffmpeg -hide_banner -loglevel warning -f s16le -ar ${SAMPLE_RATE} -ac 2 -i "${MPX_STEREO_FIFO}" -f alsa "${ALSA_OUTPUT}" &
PLAY_PID=$!; _log "MPX playback started (pid ${PLAY_PID:-0})"
wait ${PLAY_PID:-0} || true
for pid in "${FF_PROG1_MONO_PID:-}" "${FF_PROG2_MONO_PID:-}" "${SILENCE_PID:-}" "${STEREO_PID:-}" "${FF_MERGE_PID:-}"; do
  if [[ "$pid" =~ ^[1-9][0-9]*$ ]]; then kill "$pid" 2>/dev/null || true; fi
done
_log "run_processing_alsa.sh exiting"
