#!/usr/bin/env bash
set -euo pipefail

NOTIFY_CMD="${HOME}/Projects/HomeLab/scripts/k8-notify.sh"
STATE_FILE="${HOME}/.k3s-node-alert.state"
ERR_FILE="/tmp/node-watch.err"

if [ -z "${KUBECONFIG:-}" ]; then
  if [ -r "${HOME}/.kube/config" ]; then
    export KUBECONFIG="${HOME}/.kube/config"
  elif [ -r /etc/rancher/k3s/k3s.yaml ]; then
    export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
  fi
fi

notify() {
  "${NOTIFY_CMD}" "$1" "$2"
}

if ! nodes="$(kubectl get nodes --no-headers 2>"${ERR_FILE}")"; then
  state="unreachable"
else
  state="$(printf "%s\n" "${nodes}" | grep -vw Ready | tr -s " " | cut -d" " -f1 | sort | tr "\n" " " | sed "s/ *$//" || true)"
fi

touch "${STATE_FILE}"
previous="$(cat "${STATE_FILE}")"

if [ "${state}" = "${previous}" ]; then
  exit 0
fi

if [ "${state}" = "unreachable" ]; then
  notify "k3s ALERT: cluster unreachable" "kubectl could not reach the cluster at $(date). Error: $(cat "${ERR_FILE}")"
elif [ -n "${state}" ]; then
  notify "k3s ALERT: nodes NotReady: ${state}" "Nodes NotReady: ${state} at $(date)."
else
  notify "k3s recovered: all nodes Ready" "All nodes Ready again at $(date)."
fi

printf "%s" "${state}" > "${STATE_FILE}"
