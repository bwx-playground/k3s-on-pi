"""Follow the README's steps for removing the infrastructure parts, then run the other checks."""

import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parent.parent
SECTION = re.compile(r"^## Infrastructure \(optional\)\n.*?(?=^## |\Z)", re.MULTILINE | re.DOTALL)


class InfrastructureIsOptionalTest(unittest.TestCase):
    def test_checks_pass_after_following_the_removal_steps(self):
        command = re.search(r"```bash\n( *rm .*?)```", (ROOT / "README.md").read_text(), re.DOTALL)[1]
        with tempfile.TemporaryDirectory() as folder:
            project = Path(folder) / "project"
            ignored = shutil.ignore_patterns(".git", ".kube", "__pycache__")
            shutil.copytree(ROOT, project, symlinks=True, ignore=ignored)

            settings_path = project / ".claude/settings.json"
            settings = json.loads(settings_path.read_text())
            del settings["env"], settings["hooks"]
            settings_path.write_text(json.dumps(settings))
            subprocess.run(["bash", "-euc", command], cwd=project, check=True)
            for name in ("AGENTS.md", "README.md"):
                text, count = SECTION.subn("", (project / name).read_text())
                self.assertEqual(count, 1, name)
                (project / name).write_text(text)

            checks = subprocess.run(
                [sys.executable, "-m", "unittest", "discover", "-s", "tests"],
                cwd=project, capture_output=True, text=True,
            )
            self.assertEqual(checks.returncode, 0, checks.stderr)
            self.assertNotIn("kubectl", (project / "AGENTS.md").read_text())


if __name__ == "__main__":
    unittest.main()
