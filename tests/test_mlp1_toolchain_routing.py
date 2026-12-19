"""Exercise the real host dispatcher without compiling cores or touching Docker."""
import importlib.util
import json
import os
from argparse import Namespace
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import test_mlp1_flycastrophe as flyc_tests

ROOT = Path(__file__).resolve().parents[1]
GENERIC = "ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local"
GENERIC_ID = "sha256:" + "a" * 64

DOCKER = r"""
import json, os, pathlib, sys
a = sys.argv[1:]
log = pathlib.Path(os.environ["DOCKER_TEST_LOG"])
with log.open("a") as out:
    out.write(json.dumps(a) + "\n")
if a[:2] == ["image", "inspect"]:
    if os.environ.get("DOCKER_TEST_MISSING"):
        sys.exit(1)
    if "--format" in a:
        print(os.environ["DOCKER_TEST_ID"])
elif a[0] == "run":
    env = dict(a[i + 1].split("=", 1) for i, v in enumerate(a) if v == "-e")
    mounts = [a[i + 1] for i, v in enumerate(a) if v == "-v"]
    output = next(v.rsplit(":", 1)[0] for v in mounts if v.endswith(":/workspace/output/mlp1"))
    report = pathlib.Path(output) / env["REPORT_JSON_PATH"].removeprefix("/workspace/output/mlp1/")
    report.parent.mkdir(parents=True, exist_ok=True)
    report.write_text(json.dumps({"cores": [{"build_action": "compiled"}]}))
else:
    sys.exit("unexpected fake docker command")
"""


class HostRoutingTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        docker = self.root / "docker"
        docker.write_text("#!" + sys.executable + "\n" + DOCKER)
        docker.chmod(0o755)
        self.log = self.root / "docker.jsonl"
        self.env = dict(os.environ,
                        PATH=str(self.root) + os.pathsep + os.environ["PATH"],
                        DOCKER_TEST_LOG=str(self.log),
                        DOCKER_TEST_ID=GENERIC_ID,
                        OUTPUT_DIR=str(self.root / "output"),
                        TOOLCHAIN_REPO=str(self.root),
                        TOOLCHAIN_IMAGE=GENERIC)
        for key in ("IN_MLP1_CONTAINER", "REPORT_PATH", "REPORT_JSON_PATH",
                    "MLP1_TOOLCHAIN_ID"):
            self.env.pop(key, None)

    def run_builder(self, *args, success=True, **env):
        result = subprocess.run([str(ROOT / "build-mlp1.sh"), *args], cwd=ROOT,
                                env=dict(self.env, **env), capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        if not self.log.exists():
            return []
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_spoofed_toolchain_identity_is_ignored(self):
        calls = self.run_builder("flycastrophe", MLP1_TOOLCHAIN_ID="forged")
        runs = [c for c in calls if c[0] == "run"]
        self.assertEqual(len(runs), 1)
        self.assertIn(GENERIC, runs[0])
        self.assertIn("MLP1_TOOLCHAIN_ID=" + GENERIC_ID, runs[0])

    def test_generic_only_keeps_existing_toolchain(self):
        runs = [c for c in self.run_builder("genesis_plus_gx") if c[0] == "run"]
        self.assertEqual(len(runs), 1)
        self.assertIn(GENERIC, runs[0])

    def test_no_arguments_keeps_default_core(self):
        runs = [c for c in self.run_builder() if c[0] == "run"]
        self.assertEqual(len(runs), 1)
        self.assertIn(GENERIC, runs[0])

    def test_mixed_and_stock_parity_run_in_one_container(self):
        for args in (("flycastrophe", "genesis_plus_gx"), ("--stock-parity",)):
            with self.subTest(args=args):
                self.log.unlink(missing_ok=True)
                runs = [c for c in self.run_builder(*args) if c[0] == "run"]
                self.assertEqual(len(runs), 1)
                self.assertIn(GENERIC, runs[0])

    def test_report_cannot_escape_output_directory(self):
        calls = self.run_builder("genesis_plus_gx", success=False,
                                 REPORT_PATH=str(self.root / "output/../escaped.txt"))
        self.assertFalse(any(c[0] == "run" for c in calls))

    def test_missing_image_is_rejected_before_run(self):
        calls = self.run_builder("flycastrophe", success=False, DOCKER_TEST_MISSING="1")
        self.assertFalse(any(c[0] == "run" for c in calls))


class DedicatedCacheIsolationTests(unittest.TestCase):
    setUp = flyc_tests.CacheFingerprintTest.setUp
    copy = flyc_tests.CacheFingerprintTest.copy
    run_cache = flyc_tests.CacheFingerprintTest.run_cache
    fingerprint = flyc_tests.CacheFingerprintTest.fingerprint

    def test_shared_builder_edit_leaves_flycastrophe_fingerprint_unchanged(self):
        before = self.fingerprint("flycastrophe")
        with (self.root / "build-mlp1.sh").open("a") as out:
            out.write("\n# Unrelated orchestration edit\n")
        self.assertEqual(before, self.fingerprint("flycastrophe"))

    def test_toolchain_change_invalidates_flycastrophe_and_generic(self):
        spec = importlib.util.spec_from_file_location("cache", ROOT / "scripts/mlp1-core-cache.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        args = Namespace(patch_dir=self.root / "patches/mlp1",
                         info_source_dir=self.root / "info/mlp1", recipe_root=self.root,
                         libretro_super_url="test", libretro_super_commit="test",
                         toolchain_id="old", target_soc="rk3566", target_cpu="cortex-a55",
                         build_profile="release", cflags="-O2", cxxflags="-O2", ldflags="")
        entries = json.loads((self.root / "config/mlp1-core-lock.json").read_text())["cores"]
        flyc = module.input_fingerprint(args, "flycastrophe", entries["flycastrophe"])
        generic = module.input_fingerprint(args, "genesis_plus_gx", entries["genesis_plus_gx"])
        args.toolchain_id = "new"
        self.assertNotEqual(flyc, module.input_fingerprint(args, "flycastrophe", entries["flycastrophe"]))
        self.assertNotEqual(generic, module.input_fingerprint(args, "genesis_plus_gx", entries["genesis_plus_gx"]))


if __name__ == "__main__":
    unittest.main()
