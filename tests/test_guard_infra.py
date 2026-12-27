"""Behaviour of the Claude Code guard hook, run the way Claude Code runs it."""

import json
import subprocess
import sys
import unittest
from pathlib import Path

HOOK = Path(__file__).parent.parent / ".claude/hooks/guard_infra.py"

DENIED = [
    "kubectl delete pod web-0",
    "kubectl delete --help",  # The README uses this as a harmless live test.
    "kubectl -n prod delete deploy web",
    "kubectl --namespace=prod delete deploy web",
    "/usr/local/bin/kubectl delete ns prod",
    "sudo k3s kubectl delete node pi",
    "kubectl get pods && kubectl delete pod web-0",
    "kubectl get pods\nkubectl delete pod web-0",
    "kubectl \\\n  delete pod web-0",
    "kubectl get pods -o name | xargs kubectl delete",
    "bash -c 'kubectl delete pod web-0'",
    "ssh pi 'sudo k3s kubectl delete pod web-0'",
    'echo "$(kubectl delete pod web-0)"',
    "kubectl drain pi --ignore-daemonsets",
    "kubectl replace --force -f web.yaml",
    "kubectl get secrets",
    "kubectl get secret db -o yaml",
    "kubectl get secret/db -o yaml",
    "kubectl get -n prod pods,secrets",
    "kubectl describe secrets.v1. db",
    "kubectl config view --raw",
    "helm uninstall web",
    "terraform destroy",
    "terraform -chdir=infra destroy",
    "terraform apply -destroy",
    "terraform apply -auto-approve",
    "tofu state rm aws_s3_bucket.logs",
    "/usr/local/bin/k3s-uninstall.sh",
    # A real playbook run on the Pi, and one-off commands
    "ansible-playbook ansible/site.yml",
    "ansible-playbook -i ansible/inventory.ini ansible/site.yml",
    "ansible-playbook -i tests/../ansible/inventory.ini ansible/site.yml",
    "ansible-playbook -i tests/vm.ini -i ansible/inventory.ini ansible/site.yml",
    "cd ansible && ANSIBLE_CONFIG=ansible.cfg ansible-playbook site.yml",
    "./scripts/bootstrap.sh",
    "bash scripts/bootstrap.sh",
    "./scripts/enable-nightly-backup.sh",
    "./scripts/upgrade.sh key.txt",
    "./scripts/rollback.sh k3s.tar.gz.age key.txt",
    "ansible k3s_node -b -a reboot",
    "ansible k3s_node -m ansible.builtin.setup",
    # Reboot, stop k3s or delete data over SSH
    "ssh pi sudo reboot",
    "ssh pi 'sudo reboot'",
    "ssh -i ~/.ssh/key -p 2222 me@pi 'uptime; sudo shutdown -h now'",
    "ssh pi -p 2222 sudo reboot",
    "ssh pi 'sudo systemctl stop k3s'",
    "ssh pi 'sudo systemctl --now disable k3s'",
    "ssh pi 'sudo service k3s restart'",
    "ssh pi 'sudo rm -rf /var/lib/rancher/k3s/server/db'",
    "ssh pi 'sudo sh -c \"rm -rf /var/lib/rancher\"'",
    "ssh pi 'sudo mkfs.ext4 /dev/sda1'",
    "ssh pi 'sudo dd if=/dev/zero of=/dev/mmcblk0'",
    "ssh pi 'sudo /usr/local/bin/k3s-killall.sh'",
    # Scripts and files that destroy the cluster or reveal credentials
    "./scripts/teardown.sh",
    "yes teardown | bash scripts/teardown.sh",
    "./scripts/get-kubeconfig.sh",
    "./scripts/backup.sh",
    "./scripts/restore.sh --check ~/k3s-backups/k3s.tar.gz.age key.txt",
    "echo restore | bash scripts/restore.sh k3s.tar.gz.age key.txt",
    "age -d -i key.txt k3s.tar.gz.age | tar -t",
    "ssh pi 'sudo cat /var/lib/rancher/k3s/server/token'",
    "ssh pi 'sudo grep . /var/lib/rancher/k3s/server/node-token'",
    "ssh pi 'sudo cat /etc/rancher/k3s/k3s.yaml'",
    "ssh pi 'sudo cat /etc/k3s-backup/credentials'",
    "scp pi:/etc/rancher/k3s/k3s.yaml .",
]

ASKED = [
    "kubectl apply -f web.yaml",
    "kubectl scale deploy web --replicas=0",
    "kubectl exec -it web-0 -- sh",
    "kubectl rollout restart deploy web",
    "kubectl some-new-verb",
    "kubectl get --raw /api/v1/secrets",
    "kubectl --kubeconfig /etc/rancher/k3s/k3s.yaml get pods",
    "kubectl --context=prod get pods",
    "KUBECONFIG=~/.kube/config kubectl get pods",
    "export KUBECONFIG=~/.kube/config",
    "kubectl apply --dry-run=none -f web.yaml",
    "helm upgrade --install web ./chart",
    "helm get values web",
    "terraform apply",
    "terraform output",
    "kubectl get pods 'unterminated",
    # Dry runs and SSH reach the Pi
    "ansible-playbook --check ansible/site.yml",
    "ansible-playbook -CD ansible/site.yml",
    "./scripts/bootstrap.sh --check",
    "./scripts/enable-nightly-backup.sh --check --diff",
    "./scripts/upgrade.sh --check",
    "ssh pi 'journalctl -u k3s-backup'",
    "ssh pi",
    "ssh pi 'uptime; free -h; df -h'",
    "ssh pi 'systemctl show k3s -p NRestarts'",
    "ssh pi 'last reboot'",
    "ssh pi 'sudo k3s certificate check --output table'",
    "ssh pi 'sudo du -sh /var/lib/rancher/k3s/server/db'",
    "ssh pi 'kubectl get pods'",
    "scp notes.txt pi:/tmp/",
    # A real run on a test machine
    "ansible-playbook -i tests/vm.ini ansible/site.yml",
    "ansible-playbook --inventory=tests/vm.ini ansible/site.yml",
]

PASSED = [
    "ls -la",
    "make check",
    "kubectl get pods -A",
    "kubectl -n kube-system describe pod coredns",
    "kubectl logs web-0 --tail=100 | grep -i error",
    "kubectl diff -f web.yaml",
    "kubectl apply --dry-run=server -f web.yaml",
    "kubectl auth can-i delete pods",
    "kubectl rollout status deploy web",
    "helm template ./chart",
    "terraform plan -out=tfplan",
    "terraform fmt -check",
    "git commit -m 'explain why kubectl delete is blocked'",
    "grep -r 'terraform destroy' docs",
    "echo it's fine",
    "ansible-playbook --syntax-check ansible/site.yml",
    "ansible-playbook --list-tasks ansible/site.yml",
    "ansible --version",
    "ansible-lint ansible",
    "ssh -V",
    # The names of tools and scripts as arguments
    "ls ansible",
    "cp -r ../k3s-raspi/ansible .",
    "brew install ansible",
    "ls /etc/ssh",
    "cat scripts/teardown.sh",
    "bash -n scripts/teardown.sh",
    "shellcheck scripts/bootstrap.sh scripts/get-kubeconfig.sh",
    "chmod +x scripts/teardown.sh",
    "cat scripts/backup.sh scripts/on-pi/restore.sh",
    "age --version",
    # The same programs on this computer are not the guard's business
    "rm -r build",
    "grep -r /var/lib/rancher/k3s/server/token docs",
]

# Real bypasses, kept as tests so nobody mistakes the hook for a boundary.
KNOWN_GAPS = [
    "k=kubectl; $k delete pod web-0",
    "python3 -c 'import os; os.system(\"kubectl delete pod web-0\")'",
    "curl -k -X DELETE https://pi:6443/api/v1/namespaces/default/pods/web-0",
    "p=ansible-playbook; $p ansible/site.yml",
    "find ansible -name site.yml -exec ansible-playbook {} +",
    "cat ansible/inventory.ini",
]


def run_hook(stdin):
    return subprocess.run(
        [sys.executable, str(HOOK)], input=stdin, capture_output=True, text=True
    )


def decide(command):
    result = run_hook(json.dumps({"tool_name": "Bash", "tool_input": {"command": command}}))
    if result.returncode != 0:
        raise AssertionError(result.stderr)
    if not result.stdout:
        return None
    return json.loads(result.stdout)["hookSpecificOutput"]["permissionDecision"]


class GuardInfraTest(unittest.TestCase):
    def assert_all(self, commands, expected):
        for command in commands:
            with self.subTest(command=command):
                self.assertEqual(decide(command), expected)

    def test_denies_destructive_commands_and_secret_reads(self):
        self.assert_all(DENIED, "deny")

    def test_asks_before_anything_not_known_to_be_read_only(self):
        self.assert_all(ASKED, "ask")

    def test_stays_out_of_read_only_and_unrelated_commands(self):
        self.assert_all(PASSED, None)

    def test_known_gaps_are_not_caught(self):
        self.assert_all(KNOWN_GAPS, None)

    def test_malformed_event_fails_so_that_claude_code_blocks_the_call(self):
        self.assertNotEqual(run_hook("not json").returncode, 0)


if __name__ == "__main__":
    unittest.main()
