# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Check SDK migration and package path refusals without network access."""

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
            env=dict(os.environ, GIT_ALLOW_PROTOCOL="", NIL_RUN_TESTS="OFF", LC_ALL="C"),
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

    def test_previous_pins_are_preserved_but_do_not_satisfy_the_upgrade(self):
        for pin in ("76668871ca2a4da85434397f6640cb777ea52cdb",
                    "90ecc754f80c968d79467a7621bfd86791c39acc",
                    "48df389d897ee9e1b37909c7af1898496d860786",
                    "9deb08819a5c110c0a2e342130a7b4b9ae28e3d5",
                    "08d7349d0a4d47c2295b1cfe5ff746521b660500"):
            with self.subTest(pin=pin):
                inode = self.publish_old(revision=pin)
                # With Git offline, an upgrade must try to fetch the new SDK
                # instead of reporting success with the old publication.
                result = self.upgrade()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Moved the existing Photon development SDK", result.stdout)
                self.assertEqual((self.sdk / "bin").stat().st_ino, inode)
                shutil.rmtree(self.sdk)

    def test_prior_source_checkout_is_never_replaced(self):
        old = self.root / ".execute/djinn-void/deps/nilf"
        old.mkdir(parents=True)
        (old / "notes").write_text("preserve this checkout")
        result = self.upgrade()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("transport", result.stderr)
        self.assertEqual((old / "notes").read_text(), "preserve this checkout")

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


class PackagePaths(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="photon package ")
        self.addCleanup(folder.cleanup)
        base = Path(folder.name)
        self.project = base / "checkout [1]"
        self.project.mkdir()
        self.sdk = base / "sdk"
        self.generation = base / "sdk.store/generation"
        self.generation.mkdir(parents=True)
        self.sdk.symlink_to(self.generation)
        self.web = base / "web"
        self.web.mkdir()
        self.webview = base / "renderer/src"
        self.webview.mkdir(parents=True)
        self.native = base / "renderer/native"
        self.native.mkdir()
        self.browser = base / "photon.native"
        self.provider = base / "libnilwebview.so"
        self.browser.write_bytes(b"\0main.ny:42\0")
        self.provider.write_bytes(b"\0provider.cpp\0")

    def check_paths(self):
        recipe = Path(__file__).resolve().parents[1] / "scripts/environment.sh"
        return subprocess.run(
            ["bash", "-euc", 'source "$1"; check_package_paths "$2" "$3"', "test",
             recipe, self.browser, self.provider], cwd=self.project,
            env=dict(os.environ, NIL_SDK=self.sdk, DIMENSION_DIR=self.web,
                     NILWEB_SRC=self.web, NILWEBVIEW_SRC=self.webview),
            capture_output=True, text=True, timeout=10)

    def test_labels_and_similar_directory_names_are_allowed(self):
        self.browser.write_bytes(b"main.ny:42\0" + os.fsencode(self.sdk) + b"-other/file")
        result = self.check_paths()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_paths_after_binary_data_refuse_either_object(self):
        for obj in (self.browser, self.provider):
            original = obj.read_bytes()
            for directory in (self.project, self.sdk, self.generation, self.web, self.webview):
                with self.subTest(binary=obj.name, root=directory):
                    obj.write_bytes(original + os.fsencode(directory / "module.ny") + b"\0")
                    result = self.check_paths()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(obj.name + " contains a local build path", result.stderr)
            obj.write_bytes(original)

    def test_external_provider_uses_sibling_native_sources(self):
        source = self.native / "src/provider_linux.cpp"
        self.provider.write_bytes(b"provider\0" + os.fsencode(source) + b"\0")
        for direction in ("direct", "linked"):
            if direction == "linked":
                link = self.project / "external-book"
                link.symlink_to(self.webview)
                self.webview = link
            with self.subTest(direction=direction):
                result = self.check_paths()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("libnilwebview.so contains a local build path", result.stderr)

    def test_missing_object_fails_closed(self):
        self.provider.unlink()
        result = self.check_paths()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Cannot check build paths", result.stderr)


if __name__ == "__main__":
    unittest.main()
