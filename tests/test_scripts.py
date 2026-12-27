"""Run the scripts with a fake ssh, so nothing connects to a Pi."""

import os
import shutil
import stat
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent

FAKE_SSH = """#!/bin/sh
echo "$@" >> "$HOME/ssh.log"
case "$*" in
  *k3s.yaml*) echo "server: https://127.0.0.1:6443" ;;
  *"mktemp -d"*) echo /var/lib/rancher/k3s-restore.abc123 ;;
  *"tar -x"*) cat > /dev/null ;;
  *"bash -s -- age1"*) echo "${FAKE_BACKUP:-age-encryption.org/v1}" ;;
esac
exit "${FAKE_SSH_EXIT:-0}"
"""

# Leaves the archive as it is, and "fails" for a private key file named wrong.
FAKE_AGE = """#!/bin/sh
case "$3" in *wrong) echo "no identity matched" >&2; exit 1 ;; esac
cat "$4"
"""
FAKE_ANSIBLE = """#!/bin/sh
echo "$@" >> "$HOME/ansible.log"
"""
BACKUP_FILES = ("info", "node-password", "server/token", "server/db/state.db")
UNDO_FOLDER = "/var/lib/rancher/k3s-before-restore.20270131-120000"


class ScriptsTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.project = self.home / "project"
        shutil.copytree(ROOT / "scripts", self.project / "scripts")
        (self.project / "ansible").mkdir()
        (self.home / "bin").mkdir()
        for name, text in (("ssh", FAKE_SSH), ("age", FAKE_AGE), ("ansible-playbook", FAKE_ANSIBLE)):
            fake = self.home / "bin" / name
            fake.write_text(text)
            fake.chmod(0o755)
        (self.home / "key").touch()
        self.write_inventory()

    def write_inventory(self, **changes):
        values = {"pi_host": "192.0.2.10", "pi_user": "me", "pi_ssh_key": "~/key", "backup_public_key": "age1abc"} | changes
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
        result = self.run_script("setup/get-kubeconfig.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        saved = self.home / ".kube/config-k3s-on-pi"
        self.assertEqual(saved.read_text(), "server: https://192.0.2.10:6443\n")
        self.assertEqual(saved.stat().st_mode & 0o777, 0o600)
        self.assertIn(f"-i {self.home}/key -o IdentitiesOnly=yes me@192.0.2.10", self.ssh_log())

    def test_failed_download_keeps_the_old_kubeconfig(self):
        saved = self.home / ".kube/config-k3s-on-pi"
        saved.parent.mkdir()
        saved.write_text("old")
        self.assertNotEqual(self.run_script("setup/get-kubeconfig.sh", FAKE_SSH_EXIT="1").returncode, 0)
        self.assertEqual(saved.read_text(), "old")
        self.assertEqual(list(saved.parent.iterdir()), [saved])

    def test_default_kubeconfig_is_never_replaced(self):
        result = self.run_script("setup/get-kubeconfig.sh", str(self.home / ".kube/config"))
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.ssh_log(), "")

    def test_teardown_needs_the_exact_word(self):
        for answer in ("", "y\n", "Teardown\n"):
            with self.subTest(answer=answer):
                self.assertNotEqual(self.run_script("setup/teardown.sh", stdin=answer).returncode, 0)
                self.assertEqual(self.ssh_log(), "")
        self.assertEqual(self.run_script("setup/teardown.sh", stdin="teardown\n").returncode, 0)
        self.assertIn("k3s-uninstall.sh", self.ssh_log())

    def test_incomplete_inventory_stops_before_connecting(self):
        for changes, message in (
            ({"pi_host": "CHANGEME"}, "set pi_host"),
            ({"pi_user": ""}, "set pi_user"),
            ({"pi_ssh_key": "~/missing"}, "does not exist"),
        ):
            with self.subTest(changes=changes):
                self.write_inventory(**changes)
                result = self.run_script("setup/teardown.sh", stdin="teardown\n")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertEqual(self.ssh_log(), "")

    def test_backup_is_private_and_complete_or_absent(self):
        result = self.run_script("backup/backup.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        [saved] = (self.home / "k3s-backups").iterdir()
        self.assertRegex(saved.name, r"^k3s-\d{8}-\d{6}\.tar\.gz\.age$")
        self.assertEqual(stat.S_IMODE(saved.stat().st_mode), 0o600)
        saved.unlink()
        for env in ({"FAKE_SSH_EXIT": "1"}, {"FAKE_BACKUP": "not encrypted"}):
            with self.subTest(env=env):
                self.assertNotEqual(self.run_script("backup/backup.sh", **env).returncode, 0)
                self.assertEqual(list(saved.parent.iterdir()), [])

    def test_backup_needs_a_public_key(self):
        for key in ("", "age1CHANGEME", "AGE-SECRET-KEY-1ABC", "age1abc;reboot"):
            with self.subTest(key=key):
                self.write_inventory(backup_public_key=key)
                self.assertNotEqual(self.run_script("backup/backup.sh").returncode, 0)
                self.assertEqual(self.ssh_log(), "")

    def write_backup(self, files=BACKUP_FILES):
        path = self.home / "k3s.tar.gz.age"
        with tarfile.open(path, "w:gz") as archive:
            for name in files:
                source = self.home / "content"
                source.write_text("host=pi\nversion=v1.36.2+k3s1\n")
                archive.add(source, name)
        return str(path)

    def test_restore_check_stays_on_this_computer(self):
        result = self.run_script("backup/restore.sh", "--check", self.write_backup(), "key")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("host=pi", result.stdout)
        self.assertEqual(self.ssh_log(), "")

    def test_restore_rejects_a_bad_backup_before_connecting(self):
        good = self.write_backup()
        self.assertNotEqual(self.run_script("backup/restore.sh", good, "wrong", stdin="restore\n").returncode, 0)
        for missing in BACKUP_FILES:
            with self.subTest(missing=missing):
                bad = self.write_backup([name for name in BACKUP_FILES if name != missing])
                result = self.run_script("backup/restore.sh", bad, "key", stdin="restore\n")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"{missing} is missing", result.stderr)
        self.assertEqual(self.ssh_log(), "")

    def test_restore_needs_the_exact_word(self):
        backup = self.write_backup()
        for answer in ("", "yes\n", "Restore\n"):
            with self.subTest(answer=answer):
                self.assertNotEqual(self.run_script("backup/restore.sh", backup, "key", stdin=answer).returncode, 0)
                self.assertNotIn("apply", self.ssh_log())
                self.assertIn("rm -rf /var/lib/rancher/k3s-restore.abc123", self.ssh_log().splitlines()[-1])
        result = self.run_script("backup/restore.sh", backup, "key", stdin="restore\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("apply /var/lib/rancher/k3s-restore.abc123", self.ssh_log().splitlines()[-1])

    def test_undo_accepts_only_a_folder_that_restore_made(self):
        for folder in ("/", "/var/lib/rancher/k3s", f"{UNDO_FOLDER}/..", f"{UNDO_FOLDER};reboot"):
            with self.subTest(folder=folder):
                result = self.run_script("backup/restore.sh", "--undo", folder, stdin="restore\n")
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(self.ssh_log(), "")
        self.assertEqual(self.run_script("backup/restore.sh", "--undo", UNDO_FOLDER, stdin="restore\n").returncode, 0)
        self.assertIn(f"apply {UNDO_FOLDER}", self.ssh_log())

    def ansible_log(self):
        log = self.home / "ansible.log"
        return log.read_text().splitlines() if log.exists() else []

    def test_rollback_needs_the_exact_word(self):
        backup = self.write_backup()
        for answer in ("", "yes\n", "restore\n"):
            with self.subTest(answer=answer):
                self.assertNotEqual(self.run_script("upgrade/rollback.sh", backup, "key", stdin=answer).returncode, 0)
                self.assertEqual((self.ansible_log(), self.ssh_log()), ([], ""))
        result = self.run_script("upgrade/rollback.sh", backup, "key", stdin="rollback\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.ansible_log(), ["ansible/rollback.yml -e k3s_version=v1.36.2+k3s1 -e k3s_backup_host=pi"])
        self.assertIn("apply", self.ssh_log())

    def test_upgrade_without_a_good_backup_stops_after_the_dry_run(self):
        key = str(self.home / "key")
        self.assertNotEqual(self.run_script("upgrade/upgrade.sh", "missing", stdin="upgrade\n").returncode, 0)
        self.assertEqual(self.ansible_log(), [])
        # The fake Pi sends something that is not a complete backup.
        self.assertNotEqual(self.run_script("upgrade/upgrade.sh", key, stdin="upgrade\n").returncode, 0)
        self.assertEqual(self.ansible_log(), ["--check ansible/upgrade.yml"])

    def test_verify_needs_an_explicit_kubeconfig(self):
        result = self.run_script("setup/verify-cluster.sh")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("set KUBECONFIG", result.stderr)


if __name__ == "__main__":
    unittest.main()
