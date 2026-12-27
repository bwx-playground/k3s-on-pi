#!/usr/bin/env bash
set -euo pipefail

# k3s-backup.service runs this on the Pi every night, as root. ansible/backup.yml installs it.
#
# Uploads an encrypted backup to one of three names, in turn, so each upload replaces the one from three days ago.
# Nothing is ever deleted by age: if this stops working, the last three backups stay.

# shellcheck source=/dev/null
source /etc/k3s-backup/settings
: "${public_key:?}" "${r2_url:?}" "${ping_url:?}"

umask 077
file="$(mktemp /var/lib/rancher/k3s-nightly.XXXXXX)"
trap 'rm -f "${file}"' EXIT
"$(dirname "${BASH_SOURCE[0]}")/backup.sh" "${public_key}" > "${file}"

# The number of the local day, so that a late run and the next one never use the same name.
day=$(( $(date -u -d "$(date +%F)" +%s) / 86400 ))
name="k3s-$(hostname)-$(( day % 3 + 1 )).tar.gz.age"

# With the checksum, a damaged upload is refused instead of replacing a good backup.
# The credentials file is a curl configuration file, which keeps the secret out of the process list.
if ! curl -fsS --retry 5 --retry-connrefused --config /etc/k3s-backup/credentials --aws-sigv4 aws:amz:auto:s3 \
  -H "Content-MD5: $(openssl dgst -md5 -binary "${file}" | base64)" -H "Content-Type: application/octet-stream" \
  -T "${file}" "${r2_url%/}/${name}"; then
  echo "error: could not upload ${name}. For error 403, check the token. It can also mean that today's backup is" \
    "already there, and the bucket lock protects it." >&2
  exit 1
fi
echo "Uploaded ${name}, $(du -h "${file}" | cut -f 1)"

# The monitor raises the alarm when this message stops coming, so it also notices a Pi that is off.
curl -fsS -o /dev/null --max-time 20 --retry 5 "${ping_url}" \
  || echo "WARNING: the backup is safe, but the monitor could not be told" >&2
