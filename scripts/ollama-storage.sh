#!/usr/bin/env bash
# ollama-storage.sh - after a reboot, mount the Ollama model volume, then start Ollama.
#
# The models live in a disk image (AIStorage.sparsebundle) on the external Extreme drive.
# macOS mounts the drive by itself but never the image inside it, so Ollama's own login
# item starts against a dangling ~/.ollama symlink and does not stay up. Order matters:
# mount first, start second.
#
# Run by launchd (com.robroy.ollamastorage.plist) at login and whenever a volume mounts.
# Once Ollama is up it leaves it alone until the next boot, so quitting Ollama on purpose
# sticks. The exception is the image being unmounted: that gets remounted and Ollama
# restarted. Everything is overridable by environment so it can be tested on a throwaway.
set -euo pipefail

IMAGE="${IMAGE:-/Volumes/Extreme/AIStorage.sparsebundle}"
VOLUME="${VOLUME:-/Volumes/AIStorage}"
MODELS_DIR="${MODELS_DIR:-${VOLUME}/ollama/models}"
OLLAMA_APP="${OLLAMA_APP:-/Applications/Ollama.app}"
OLLAMA_URL="${OLLAMA_URL:-http://127.0.0.1:11434}"
STATE_FILE="${STATE_FILE:-${HOME}/.ollama-storage.state}"
NOTIFY_CMD="${NOTIFY_CMD:-${HOME}/Projects/HomeLab/scripts/k8-notify.sh}"
DRIVE_WAIT="${DRIVE_WAIT:-180}"   # seconds for the external drive to appear
START_WAIT="${START_WAIT:-90}"    # seconds for the Ollama API to answer

boot_id="$(sysctl -n kern.bootsessionuuid)"
previous="$(cat "${STATE_FILE}" 2>/dev/null || true)"

log() { printf '%s %s\n' "$(date '+%F %T')" "$*"; }

# Notify once per distinct failure per boot; the job reruns on every mount.
fail() {
  log "FAILED: $1"
  if [ "${previous}" != "${boot_id} $1" ]; then
    "${NOTIFY_CMD}" "Ollama is down on $(hostname -s)" "$1" || true
  fi
  printf '%s' "${boot_id} $1" > "${STATE_FILE}"
  exit 1
}

is_mounted() { [[ "$(mount)" == *" on ${VOLUME} ("* ]]; }
app_running() { pgrep -f "${OLLAMA_APP}/Contents/" >/dev/null; }
api_up() { curl -fsS -m 3 -o /dev/null "${OLLAMA_URL}/api/version" 2>/dev/null; }

# wait_for SECONDS COMMAND...
wait_for() {
  local deadline=$((SECONDS + $1))
  shift
  until "$@"; do
    [ "${SECONDS}" -lt "${deadline}" ] || return 1
    sleep 2
  done
}

# hdiutil on purpose, despite its deprecation warning. Under launchd, macOS 27 refuses the
# replacement (diskutil image attach) access to an image on an external drive: "Operation
# not permitted". It works from a terminal, so test any change here under launchd.
attach() { is_mounted || { hdiutil attach -noautoopen "${IMAGE}" >/dev/null && is_mounted; }; }

if is_mounted; then
  if [ "${previous}" = "${boot_id} ok" ]; then
    exit 0
  fi
  attached_now=no
else
  wait_for "${DRIVE_WAIT}" test -d "${IMAGE}" || fail "${IMAGE} not found. Is the drive connected?"
  log "attaching ${IMAGE}"
  # Retried because an image is briefly busy while macOS checks it after a hard shutdown.
  wait_for 60 attach || fail "Could not mount ${IMAGE} at ${VOLUME}."
  attached_now=yes
fi

[ -d "${MODELS_DIR}" ] || fail "${MODELS_DIR} is missing from the mounted volume."

# An Ollama that launched before the volume did has no models, or is running with a dead
# server; replace it. A healthy one is left alone.
if app_running && { [ "${attached_now}" = yes ] || ! wait_for 20 api_up; }; then
  log "stopping the Ollama that started without its volume"
  pkill -f "${OLLAMA_APP}/Contents/" || true
  wait_for 20 eval '! app_running' || fail "Ollama would not quit after its volume mounted."
fi

if ! api_up; then
  log "starting ${OLLAMA_APP}"
  open -g -j -a "${OLLAMA_APP}" || fail "Could not open ${OLLAMA_APP}."
  wait_for "${START_WAIT}" api_up || fail "Ollama started but ${OLLAMA_URL} is not answering."
fi

printf '%s' "${boot_id} ok" > "${STATE_FILE}"
log "ok: ${VOLUME} mounted, Ollama answering at ${OLLAMA_URL}"
