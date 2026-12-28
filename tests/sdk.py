# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Exercise Photon’s previous SDK layout without fetching or compiling anything."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


class SDKUpgrade(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="photon checkout ")
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        script = Path(__file__).resolve().parents[1] / "scripts/dependencies.sh"
        self.revision = re.search(r"^  revision=([a-f0-9]{40})$", script.read_text(), re.M)[1]
        (self.root / "scripts").mkdir()
        shutil.copy(script, self.root / "scripts")
        self.sdk = self.root / ".execute/djinn-runtime/nil-sdk"
        self.sdk.parent.mkdir(parents=True)

    def publish_old(self, *, dirty=False, revision=None):
        target = Path(".nil-sdk.store/versions") / ("a" * 64)
        version = self.sdk.parent / target
        (version / "nilstd").mkdir(parents=True)
        for name in ("nilbuild", "nilinterpreter"):
            (version / name).touch(mode=0o755)
        source = {"revision": revision or self.revision, "worktree_dirty": dirty}
        (version / "manifest.json").write_text(json.dumps({"source": source, "build": {"llvm": "ON"}}))
        self.sdk.symlink_to(target)
        return version.stat().st_ino

    def upgrade(self):
        return subprocess.run(
            ["sh", "scripts/dependencies.sh", "sdk"], cwd=self.root,
            env=dict(os.environ, GIT_ALLOW_PROTOCOL="", NIL_RUN_TESTS="OFF"),
            capture_output=True, text=True, timeout=15,
        )

    def test_previous_publication_moves_intact(self):
        inode = self.publish_old()
        result = self.upgrade()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.sdk.is_symlink())
        self.assertEqual((self.sdk / "bin").stat().st_ino, inode)
        self.assertFalse((self.sdk.parent / ".nil-sdk.store").exists())

    def test_dirty_publication_stays_in_place(self):
        inode = self.publish_old(dirty=True)
        self.assertNotEqual(self.upgrade().returncode, 0)
        self.assertTrue(self.sdk.is_symlink())
        self.assertEqual(self.sdk.stat().st_ino, inode)

    def test_previous_pin_is_preserved_but_does_not_satisfy_the_upgrade(self):
        inode = self.publish_old(revision="76668871ca2a4da85434397f6640cb777ea52cdb")
        # Git is offline in this fixture. A real upgrade must try to fetch
        # the new source instead of reporting success with the old SDK.
        result = self.upgrade()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Moved the existing Photon development SDK", result.stdout)
        self.assertEqual((self.sdk / "bin").stat().st_ino, inode)

    def test_manual_sdk_and_external_link_stay_in_place(self):
        external = self.root / "external"
        external.mkdir()
        (external / "nilbuild").touch()
        self.sdk.symlink_to(external)
        self.assertNotEqual(self.upgrade().returncode, 0)
        self.assertEqual(self.sdk.readlink(), external)
        self.sdk.unlink()
        external.rename(self.sdk)
        self.assertNotEqual(self.upgrade().returncode, 0)
        self.assertEqual(list(self.sdk.iterdir()), [self.sdk / "nilbuild"])


if __name__ == "__main__":
    unittest.main()
