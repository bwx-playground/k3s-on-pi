# shellcheck shell=bash
# Shared by the tests that use a virtual machine. Source it from the root of the repository, do not run it.
# shellcheck disable=SC2016,SC2034

vm=k3s-test
config="${HOME}/.lima/${vm}/ssh.config"
log="$(mktemp)"
work="$(mktemp -d)"
created=

step() { printf '\n=== %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
# The machine reboots during the test, so do not reuse Lima's own connection to it.
in_vm() { ssh -F "${config}" -o ControlPath=none "lima-${vm}" "$@"; }
playbook() { ./scripts/setup/bootstrap.sh -i tests/vm/vm.ini "$@" 2>&1 | tee "${log}"; }

expect_changed() {
  grep -qE "changed=$1 " "${log}" || fail "expected changed=$1"
}

expect_refusal() {
  local message="$1"
  shift
  if playbook "$@"; then
    fail "the playbook ran, but should have stopped"
  fi
  # Ansible may wrap the message over several lines.
  grep -qF "${message}" <<< "$(tr -s '[:space:]' ' ' < "${log}")" || fail "expected the message: ${message}"
  expect_changed 0
}

# A copy of the scripts, with an inventory and an ssh that lead to the virtual machine.
script() { PATH="${work}/bin:${PATH}" "${work}/scripts/$1" "${@:2}"; }
kube() { in_vm "sudo k3s kubectl -n backup-test $*"; }

# What is in the volume, and which of the two test objects exist.
expect_state() {
  local marker="" objects
  for _ in {1..40}; do
    marker="$(kube exec deploy/app -- cat /data/marker 2> /dev/null)" && break
    sleep 5
  done
  [[ "${marker}" == "$1" ]] || fail "expected '$1' in the volume, but found '${marker}'"
  objects="$(kube get secret,configmap -o name | grep /test- || true)"
  [[ "${objects}" == "$2" ]] || fail "expected only $2, but found: ${objects}"
  echo "As expected: '$1' in the volume, and $2"
}

cleanup() {
  local status=$?
  trap - EXIT
  rm -rf "${log}" "${work}"
  if [[ -n "${created}" ]]; then
    if [[ ${status} -ne 0 ]]; then
      step "The last k3s log lines"
      in_vm 'systemctl is-active k3s; sudo journalctl -u k3s -n 30 --no-pager' || true
    fi
    if [[ -n "${KEEP_VM:-}" ]]; then
      echo "Kept the virtual machine. Delete it with: limactl delete --force ${vm}"
    else
      limactl delete --force "${vm}"
    fi
  fi
  exit "${status}"
}
trap cleanup EXIT

command -v limactl > /dev/null || fail "install Lima first: https://lima-vm.io"
command -v age-keygen > /dev/null || fail "install age first: https://age-encryption.org"
if grep -qx "${vm}" <<< "$(limactl list --quiet 2> /dev/null)"; then
  fail "a virtual machine named ${vm} already exists. Delete it with: limactl delete --force ${vm}"
fi

create_vm() {
  step "Create the virtual machine"
  created=1
  # --plain leaves out the folders shared from this computer.
  limactl start --tty=false --name="${vm}" --cpus=2 --memory=2 --disk=10 --plain template:debian-13
}

# A copy of the project, with an inventory and an ssh that lead to the virtual machine, and a new key.
create_project() {
  mkdir "${work}/bin"
  # Without the real inventory, so that no test can reach a real Pi.
  tar -c --exclude=inventory.ini scripts ansible | tar -x -C "${work}"
  printf '#!/bin/sh\nexec /usr/bin/ssh -F "%s" -o ControlPath=none "$@"\n' "${config}" > "${work}/bin/ssh"
  chmod +x "${work}/bin/ssh"
  age-keygen -o "${work}/key" 2> /dev/null
  grep -q 'AGE-SECRET-KEY-PQ-' "${work}/key" || fail "this needs age 1.4 or later on this computer"
  sed -e "s|^pi_host=.*|pi_host=lima-${vm}|" -e "s|^pi_ssh_key=.*|pi_ssh_key=${HOME}/.lima/_config/user|" \
    -e "s|^pi_user=.*|pi_user=$(ssh -G -F "${config}" "lima-${vm}" | sed -n 's/^user //p')|" \
    -e "s|^#backup_public_key=.*|backup_public_key=$(age-keygen -y "${work}/key")|" \
    ansible/inventory.ini.example > "${work}/ansible/inventory.ini"
}

# A pod with a volume, and a Secret. See expect_state.
create_workload() {
  in_vm 'sudo k3s kubectl apply -f -' < tests/vm/workload.yaml
  kube rollout status deploy/app --timeout=180s
  kube "exec deploy/app -- sh -c 'echo before > /data/marker'"
  kube create secret generic test-before --from-literal=key=value
  expect_state before secret/test-before
}

change_workload() {
  kube "exec deploy/app -- sh -c 'echo after > /data/marker'"
  kube delete secret test-before
  kube create configmap test-after
  expect_state after configmap/test-after
}
