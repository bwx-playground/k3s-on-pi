"""Run the scripts with a fake ssh, so nothing connects to a Pi."""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent

FAKE_SSH = """#!/bin/sh
echo "$@" >> "$HOME/ssh.log"
echo "server: https://127.0.0.1:6443"
exit "${FAKE_SSH_EXIT:-0}"
"""


class ScriptsTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.project = self.home / "project"
        shutil.copytree(ROOT / "scripts", self.project / "scripts")
        (self.project / "ansible").mkdir()
        (self.home / "bin").mkdir()
        fake = self.home / "bin/ssh"
        fake.write_text(FAKE_SSH)
        fake.chmod(0o755)
        (self.home / "key").touch()
        self.write_inventory()

    def write_inventory(self, **changes):
        values = {"pi_host": "192.0.2.10", "pi_user": "me", "pi_ssh_key": "~/key"} | changes
        text = "".join(f"{name}={value}\n" for name, value in values.items())
        (self.project / "ansible/inventory.ini").write_text(text)

    def run_script(self, name, *args, stdin="", **env):
        return subprocess.run(
            [self.project / "scripts" / name, *args],
            input=stdin, capture_output=True, text=True,
            env={"HOME": str(self.home), "PATH": f"{self.home}/bin:{os.environ['PATH']}"} | env,
        )

    def ssh_log(self):
        log = self.home / "ssh.log"
        return log.read_text() if log.exists() else ""

    def test_kubeconfig_points_to_the_pi_and_is_private(self):
        result = self.run_script("get-kubeconfig.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        saved = self.home / ".kube/config-k3s-on-pi"
        self.assertEqual(saved.read_text(), "server: https://192.0.2.10:6443\n")
        self.assertEqual(saved.stat().st_mode & 0o777, 0o600)
        self.assertIn(f"-i {self.home}/key -o IdentitiesOnly=yes me@192.0.2.10", self.ssh_log())

    def test_failed_download_keeps_the_old_kubeconfig(self):
        saved = self.home / ".kube/config-k3s-on-pi"
        saved.parent.mkdir()
        saved.write_text("old")
        self.assertNotEqual(self.run_script("get-kubeconfig.sh", FAKE_SSH_EXIT="1").returncode, 0)
        self.assertEqual(saved.read_text(), "old")
        self.assertEqual(list(saved.parent.iterdir()), [saved])

    def test_default_kubeconfig_is_never_replaced(self):
        result = self.run_script("get-kubeconfig.sh", str(self.home / ".kube/config"))
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.ssh_log(), "")

    def test_teardown_needs_the_exact_word(self):
        for answer in ("", "y\n", "Teardown\n"):
            with self.subTest(answer=answer):
                self.assertNotEqual(self.run_script("teardown.sh", stdin=answer).returncode, 0)
                self.assertEqual(self.ssh_log(), "")
        self.assertEqual(self.run_script("teardown.sh", stdin="teardown\n").returncode, 0)
        self.assertIn("k3s-uninstall.sh", self.ssh_log())

    def test_incomplete_inventory_stops_before_connecting(self):
        for changes, message in (
            ({"pi_host": "CHANGEME"}, "set pi_host"),
            ({"pi_user": ""}, "set pi_user"),
            ({"pi_ssh_key": "~/missing"}, "does not exist"),
        ):
            with self.subTest(changes=changes):
                self.write_inventory(**changes)
                result = self.run_script("teardown.sh", stdin="teardown\n")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertEqual(self.ssh_log(), "")

    def test_verify_needs_an_explicit_kubeconfig(self):
        result = self.run_script("verify-cluster.sh")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("set KUBECONFIG", result.stderr)


if __name__ == "__main__":
    unittest.main()
