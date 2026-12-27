#!/usr/bin/env bash
set -Eeuo pipefail

# Runs on the Pi as root. ../restore.sh sends it there, so do not run it yourself.
#
#   check FOLDER   # is this unpacked backup complete, and does it fit this machine? Changes nothing
#   apply FOLDER   # after check: stop k3s, move its data aside, put the data from FOLDER in place, start k3s
#
# The data that apply moves aside has the same layout as a backup, so apply can also undo a restore.

data=/var/lib/rancher/k3s
k3s=/usr/local/bin/k3s
# k3s recreates tls and cred from the database. It refuses to start if the ones on disk are newer.
items=(server/db server/tls server/cred server/token storage)
log=/dev/null

die() { echo "error: $*" >&2; exit 1; }
# Keep going when the connection is gone and nobody can read this.
say() { echo "$*" >> "${log}"; echo "$*" 2> /dev/null || true; }

installed_version() {
  local version
  read -r _ _ version _ <<< "$("${k3s}" --version)"
  echo "${version}"
}

# ansible/rollback.yml has already replaced k3s when this runs, so it leaves a note about the version of the data.
rollback_note="${data}/version-before-rollback"
data_version() { cat "${rollback_note}" 2> /dev/null || installed_version; }

info() { sed -n "s/^$2=//p" "$1/info"; }

check() {
  local from="$1" file
  for file in info node-password server/token server/db/state.db; do
    [[ -s "${from}/${file}" ]] || die "the backup is incomplete: ${file} is missing"
  done
  [[ -x "${k3s}" && -x /usr/local/bin/k3s-killall.sh && -f /etc/systemd/system/k3s.service ]] \
    || die "install k3s first, with ./scripts/setup/bootstrap.sh"
  command -v sqlite3 > /dev/null || die "sqlite3 is missing on the Pi. Install it: sudo apt install sqlite3"
  [[ "$(info "${from}" version)" == "$(installed_version)" ]] \
    || die "the backup is from k3s $(info "${from}" version), but this machine has $(installed_version)"
  # Volumes belong to a node, and the name of the node is its hostname.
  [[ "$(info "${from}" host)" == "$(hostname)" ]] \
    || die "the backup is from the host $(info "${from}" host), but this machine is $(hostname)"
  [[ "$(sqlite3 "${from}/server/db/state.db" 'PRAGMA integrity_check')" == ok ]] \
    || die "the database in the backup is damaged"
}

move() {
  local from="$1" to="$2" item
  for item in "${items[@]}"; do
    [[ -e "${from}/${item}" ]] || continue
    mkdir -p "$(dirname "${to}/${item}")"
    mv "${from}/${item}" "${to}/${item}"
  done
}

wait_until_ready() {
  local since="$1" status heartbeat
  for _ in {1..60}; do
    read -r status heartbeat <<< "$("${k3s}" kubectl get node "$(hostname | tr '[:upper:]' '[:lower:]')" -o \
      jsonpath='{range .status.conditions[?(@.type=="Ready")]}{.status} {.lastHeartbeatTime}{end}' 2> /dev/null || true)"
    # The restored database can say Ready from before the backup, so look for a new report.
    if [[ "${status}" == True && ! "${heartbeat}" < "${since}" ]]; then
      return 0
    fi
    sleep 5
  done
  return 1
}

apply() {
  local from="$1" aside since version undo

  # A lost connection must not stop this halfway.
  trap '' HUP PIPE
  umask 077
  aside="/var/lib/rancher/k3s-before-restore.$(date +%Y%m%d-%H%M%S)"
  mkdir "${aside}"
  log="${aside}/restore.log"
  exec 2>> "${log}"
  trap 'say "error: stopped before the end. The previous data is in ${aside}, with the details in restore.log."' ERR

  say "Stopping k3s and every container..."
  /usr/local/bin/k3s-killall.sh >> "${log}" || true
  if systemctl is-active --quiet k3s; then
    say "error: k3s is still running. No data was moved. The backup is still unpacked in ${from}."
    exit 1
  fi

  version="$(data_version)"
  undo="To go back: ./scripts/backup/restore.sh --undo ${aside}"
  if [[ "${version}" != "$(installed_version)" ]]; then
    undo="It is from k3s ${version}, so the k3s that is installed now cannot use it."
  fi
  say "Moving the current data to ${aside}..."
  printf '%s\n' "host=$(hostname)" "version=${version}" "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "${aside}/info"
  move "${data}" "${aside}"
  mv /etc/rancher/node/password "${aside}/node-password"

  say "Putting the data from ${from} in place..."
  move "${from}" "${data}"
  mv "${from}/node-password" /etc/rancher/node/password
  rm -rf "${from}" "${rollback_note}"

  say "Starting k3s. This can take a few minutes..."
  since="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  # scripts/upgrade/rollback.sh leaves k3s disabled until its data is back.
  systemctl enable --quiet k3s
  systemctl start --no-block k3s
  if ! wait_until_ready "${since}"; then
    say "error: the node is not Ready after 5 minutes. Look at: sudo journalctl -u k3s"
    say "The previous data is in ${aside}. ${undo}"
    exit 1
  fi
  say "The node is Ready."
  say "The previous data is in ${aside}. ${undo}"
}

# Everything is in functions, so that bash has read the whole script before it starts.
"$@"
