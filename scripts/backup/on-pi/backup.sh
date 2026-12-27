#!/usr/bin/env bash
set -euo pipefail

# Runs on the Pi as root. ../backup.sh sends it there, so do not run it yourself.
# Prints an encrypted backup on stdout. k3s keeps running.

data=/var/lib/rancher/k3s
work=

die() { echo "error: $*" >&2; exit 1; }

# Everything is in a function, so that bash has read the whole script before it starts.
main() {
  local public_key="$1" tool used free status attempt version volumes=()

  for tool in age sqlite3; do
    command -v "${tool}" > /dev/null || die "${tool} is missing on the Pi. See docs/BACKUP.md for how to install it."
  done
  # Before any other work: an older age does not know the newer kind of key.
  age -r "${public_key}" < /dev/null > /dev/null || die "age $(age --version) on the Pi cannot use this public key." \
    "Post-quantum keys, which start with age1pq1, need age 1.3 or later. See docs/BACKUP.md."
  [[ -f "${data}/server/db/state.db" ]] || die "there is no k3s with a SQLite database on this machine"
  [[ -d "${data}/storage" ]] && volumes=(-C "${data}" storage)

  # In KiB. Room for one copy of the database, and for a compressed archive that did not get any smaller.
  used="$(du -skc "${data}/server/db" "${data}/storage" 2> /dev/null | tail -n 1 | cut -f 1 || true)"
  free="$(df --output=avail -k "${data}" | tail -n 1)"
  (( free > used * 2 )) || die "not enough disk space: a backup needs $(( used * 2 / 1024 )) MiB free"

  umask 077
  work="$(mktemp -d /var/lib/rancher/k3s-backup.XXXXXX)"
  trap 'rm -rf "${work}"' EXIT
  mkdir -p "${work}/files/server/db" "${work}/files/reference"
  cd "${work}/files"

  # Not .backup: it starts again each time k3s writes, which can be faster than an SD card can copy.
  sqlite3 -cmd '.timeout 10000' "${data}/server/db/state.db" "VACUUM INTO 'server/db/state.db'"
  [[ "$(sqlite3 server/db/state.db 'PRAGMA integrity_check')" == ok ]] || die "the k3s database is damaged"

  cp -pL "${data}/server/token" server/token
  cp -p /etc/rancher/node/password node-password
  # restore.sh does not use these. They show how k3s was set up.
  cp -p /etc/systemd/system/k3s.service /etc/rancher/k3s/{config,registries}.yaml reference/ 2> /dev/null || true

  read -r _ _ version _ <<< "$(/usr/local/bin/k3s --version)"
  printf '%s\n' "host=$(hostname)" "version=${version}" "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)" > info

  for attempt in 1 2 3; do
    status=0
    tar -czf "${work}/archive" --numeric-owner info node-password reference server \
      "${volumes[@]}" || status=$?
    # tar returns 1 when a file changed while it was read.
    [[ "${status}" -eq 1 && "${attempt}" -lt 3 ]] || break
    sleep 5
  done
  [[ "${status}" -le 1 ]] || die "could not create the archive"
  if [[ "${status}" -eq 1 ]]; then
    echo "WARNING: the files named above changed while they were copied, and may be unusable in this backup." >&2
  fi

  age -r "${public_key}" < "${work}/archive"
}

main "$@"
