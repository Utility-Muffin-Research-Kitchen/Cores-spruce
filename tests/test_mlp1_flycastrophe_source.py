"""Host-side tests for scripts/mlp1-flycastrophe-source.sh (no network or Docker)."""

from __future__ import annotations

import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest


REPO_ROOT = Path(__file__).resolve().parents[1]
SOURCE_SCRIPT = REPO_ROOT / "scripts" / "mlp1-flycastrophe-source.sh"
RECIPE_SCRIPT = REPO_ROOT / "scripts" / "mlp1-flycastrophe-recipe.sh"
ARCHIVE_TOOL = REPO_ROOT / "scripts" / "make-archive.py"


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def git_env(extra: dict[str, str] | None = None) -> dict[str, str]:
    env = dict(os.environ)
    for key in (
        "GIT_DIR",
        "GIT_WORK_TREE",
        "GIT_INDEX_FILE",
        "GIT_CONFIG_PARAMETERS",
        "FLYCASTROPHE_LOCK_FILE",
        "FLYCASTROPHE_SOURCE_CACHE",
    ):
        env.pop(key, None)
    # Set git identity and file transport allowance through the environment only.
    env.update(
        {
            "GIT_AUTHOR_NAME": "Fixture",
            "GIT_AUTHOR_EMAIL": "fixture@example.invalid",
            "GIT_COMMITTER_NAME": "Fixture",
            "GIT_COMMITTER_EMAIL": "fixture@example.invalid",
            "GIT_AUTHOR_DATE": "2026-11-30T12:00:00Z",
            "GIT_COMMITTER_DATE": "2026-11-30T12:00:00Z",
            "GIT_CONFIG_COUNT": "2",
            "GIT_CONFIG_KEY_0": "protocol.file.allow",
            "GIT_CONFIG_VALUE_0": "always",
            "GIT_CONFIG_KEY_1": "uploadpack.allowAnySHA1InWant",
            "GIT_CONFIG_VALUE_1": "true",
        }
    )
    if extra:
        env.update(extra)
    return env


def git_run(repo: Path, *args: str, env: dict[str, str] | None = None) -> str:
    result = subprocess.run(
        ["git", "-C", str(repo), *args],
        check=False,
        capture_output=True,
        text=True,
        env=git_env(env),
    )
    if result.returncode != 0:
        raise AssertionError(f"git {' '.join(args)} failed: {result.stderr}")
    return result.stdout.strip()


def init_git_repo(repo: Path, files: dict[str, str]) -> str:
    repo.mkdir(parents=True, exist_ok=True)
    git_run(repo, "init", "-q")
    for rel, content in files.items():
        target = repo / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
    git_run(repo, "add", ".")
    git_run(repo, "commit", "-qm", "fixture commit")
    return git_run(repo, "rev-parse", "HEAD")


def write_profile_tar(path: Path, members: dict[str, bytes]) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as raw, gzip.GzipFile(
        filename="", fileobj=raw, mode="wb", mtime=0
    ) as packed, tarfile.open(fileobj=packed, mode="w") as archive:
        for name, data in sorted(members.items()):
            info = tarfile.TarInfo(name)
            info.size = len(data)
            info.mtime = 0
            archive.addfile(info, io.BytesIO(data))
    return sha256_file(path)


def flip_hex(digest: str) -> str:
    return ("0" if digest[0] != "0" else "1") + digest[1:]


class Mlp1FlycastropheSourceTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        self.root = Path(self.temp_dir.name).resolve()

        # Build local git fixtures: nested submodule, submodule, and main repo.
        self.nested_repo = self.root / "remotes" / "tinycmmc"
        self.nested_sha = init_git_repo(
            self.nested_repo,
            {"cmake/tinycmmc.cmake": "# nested fixture\n"},
        )

        self.sub_repo = self.root / "remotes" / "tinygettext"
        init_git_repo(self.sub_repo, {"include/tinygettext.hpp": "// sub fixture\n"})
        git_run(
            self.sub_repo,
            "submodule",
            "add",
            "-q",
            str(self.nested_repo),
            "external/tinycmmc",
        )
        git_run(self.sub_repo, "commit", "-qm", "add nested submodule")
        self.sub_sha = git_run(self.sub_repo, "rev-parse", "HEAD")

        self.main_repo = self.root / "remotes" / "flycastrophe"
        init_git_repo(
            self.main_repo,
            {
                "CMakeLists.txt": "project(flycastrophe_fixture)\n",
                "core/main.cpp": "int main() { return 0; }\n",
            },
        )
        git_run(
            self.main_repo,
            "submodule",
            "add",
            "-q",
            str(self.sub_repo),
            "core/deps/tinygettext",
        )
        # Flycast's tree has a link like this one.
        (self.main_repo / "core" / "include").mkdir()
        (self.main_repo / "core" / "include" / "main.cpp").symlink_to("../main.cpp")
        git_run(self.main_repo, "add", "core/include")
        git_run(self.main_repo, "commit", "-qm", "add submodule")
        self.main_sha = git_run(self.main_repo, "rev-parse", "HEAD")

        # Copy only the needed scripts into a temporary repo root.
        self.repo = self.root / "repo"
        for src in (SOURCE_SCRIPT, RECIPE_SCRIPT, ARCHIVE_TOOL):
            dst = self.repo / "scripts" / src.name
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(src.read_bytes())

        self.profile_rel = "profiles/mlp1/flycastrophe/profile.tar.gz"
        self.profile_path = self.repo / self.profile_rel
        self.profile_sha = write_profile_tar(
            self.profile_path,
            {"renderer.gcda": b"fixture-gcda-bytes"},
        )

        self.lock_path = self.repo / "config" / "mlp1-flycastrophe.lock.json"
        self.lock_path.parent.mkdir(parents=True, exist_ok=True)
        self.write_lock(self.make_lock())

    def make_lock(self) -> dict:
        return {
            "schema": 1,
            "core": {
                "id": "flycastrophe",
                "source_url": str(self.main_repo),
                "source_commit": self.main_sha,
            },
            "submodules": {
                "list": [
                    {
                        "path": "core/deps/tinygettext",
                        "url": str(self.sub_repo),
                        "commit": self.sub_sha,
                    },
                    {
                        "path": "core/deps/tinygettext/external/tinycmmc",
                        "url": str(self.nested_repo),
                        "commit": self.nested_sha,
                    },
                ]
            },
            "pgo": {
                "profile": self.profile_rel,
                "profile_sha256": self.profile_sha,
                "trained_commit": self.main_sha,
                "use_flags": "-fprofile-use=/tmp/pgo",
            },
        }

    def write_lock(self, lock_data: dict) -> None:
        self.lock_path.write_text(json.dumps(lock_data, indent=2) + "\n", encoding="utf-8")

    def run_source(
        self,
        out_path: Path,
        *,
        cache_dir: Path | None = None,
    ) -> subprocess.CompletedProcess[str]:
        extra: dict[str, str] = {}
        if cache_dir is not None:
            extra["FLYCASTROPHE_SOURCE_CACHE"] = str(cache_dir)
        return subprocess.run(
            ["bash", str(self.repo / "scripts" / "mlp1-flycastrophe-source.sh"), str(out_path)],
            check=False,
            capture_output=True,
            text=True,
            env=git_env(extra),
        )

    def test_archive_contains_all_files_and_no_git(self) -> None:
        out_path = self.root / "out" / "flycastrophe-source.tar.gz"
        result = self.run_source(out_path)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(out_path.is_file())
        self.assertIn(sha256_file(out_path), result.stdout)

        with tarfile.open(out_path, "r:gz") as tf:
            members = tf.getmembers()
            names = {m.name for m in members}
            files = {m.name for m in members if m.isfile()}

            expected_files = {
                "flycastrophe/CMakeLists.txt",
                "flycastrophe/core/main.cpp",
                "flycastrophe/core/deps/tinygettext/include/tinygettext.hpp",
                "flycastrophe/core/deps/tinygettext/external/tinycmmc/cmake/tinycmmc.cmake",
                "build/mlp1-flycastrophe.lock.json",
                "build/mlp1-flycastrophe-recipe.sh",
                "build/profile.tar.gz",
                "build/README.txt",
            }
            for rel in expected_files:
                self.assertIn(rel, files, f"missing {rel} in archive")

            link = tf.getmember("flycastrophe/core/include/main.cpp")
            self.assertTrue(link.issym())
            self.assertEqual(link.linkname, "../main.cpp")

            for name in names:
                self.assertNotIn(".git", Path(name).parts, f"unexpected .git entry: {name}")

            readme = tf.extractfile("build/README.txt").read().decode("utf-8")
            self.assertIn(self.main_sha, readme)
            self.assertIn("./build-mlp1.sh flycastrophe", readme)
            self.assertEqual(
                tf.extractfile("build/profile.tar.gz").read(),
                self.profile_path.read_bytes(),
            )

    def test_two_runs_are_byte_identical(self) -> None:
        cache_a = self.root / "cache-a"
        cache_b = self.root / "cache-b"
        out_1 = self.root / "out1.tar.gz"
        out_2 = self.root / "out2.tar.gz"
        out_3 = self.root / "out3.tar.gz"

        res_1 = self.run_source(out_1, cache_dir=cache_a)
        self.assertEqual(res_1.returncode, 0, res_1.stderr)
        # Second run reuses the populated cache.
        res_2 = self.run_source(out_2, cache_dir=cache_a)
        self.assertEqual(res_2.returncode, 0, res_2.stderr)
        # Third run fetches into a separate fresh cache.
        res_3 = self.run_source(out_3, cache_dir=cache_b)
        self.assertEqual(res_3.returncode, 0, res_3.stderr)

        bytes_1 = out_1.read_bytes()
        self.assertEqual(bytes_1, out_2.read_bytes())
        self.assertEqual(bytes_1, out_3.read_bytes())

    def test_submodule_commit_mismatch_with_gitlink_is_refused(self) -> None:
        for idx, label in ((0, "top-level"), (1, "nested")):
            with self.subTest(label):
                lock_data = self.make_lock()
                lock_data["submodules"]["list"][idx]["commit"] = flip_hex(
                    lock_data["submodules"]["list"][idx]["commit"]
                )
                self.write_lock(lock_data)
                out_path = self.root / f"bad-gitlink-{label}.tar.gz"
                res = self.run_source(out_path, cache_dir=self.root / f"cache-{label}")
                self.assertNotEqual(res.returncode, 0)
                self.assertIn("gitlink", res.stderr)
                self.assertFalse(out_path.exists())

    def test_dirty_cached_checkout_is_refused_without_deleting(self) -> None:
        cache_dir = self.root / "dirty-cache"
        first_out = self.root / "clean.tar.gz"
        res = self.run_source(first_out, cache_dir=cache_dir)
        self.assertEqual(res.returncode, 0, res.stderr)

        # Dirty main checkout with an untracked file.
        stray = cache_dir / "stray.txt"
        stray.write_text("untracked\n", encoding="utf-8")
        second_out = self.root / "after-dirty-main.tar.gz"
        res_dirty = self.run_source(second_out, cache_dir=cache_dir)
        self.assertNotEqual(res_dirty.returncode, 0)
        self.assertIn(str(cache_dir), res_dirty.stderr)
        self.assertFalse(second_out.exists())
        self.assertTrue(stray.is_file())
        stray.unlink()

        # Dirty nested submodule checkout with a modified tracked file.
        nested_file = (
            cache_dir
            / "core"
            / "deps"
            / "tinygettext"
            / "external"
            / "tinycmmc"
            / "cmake"
            / "tinycmmc.cmake"
        )
        nested_file.write_text("# modified\n", encoding="utf-8")
        third_out = self.root / "after-dirty-nested.tar.gz"
        res_nested = self.run_source(third_out, cache_dir=cache_dir)
        self.assertNotEqual(res_nested.returncode, 0)
        self.assertIn(str(cache_dir), res_nested.stderr)
        self.assertFalse(third_out.exists())
        self.assertEqual(nested_file.read_text(encoding="utf-8"), "# modified\n")

    def test_wrong_profile_hash_is_refused(self) -> None:
        lock_data = self.make_lock()
        lock_data["pgo"]["profile_sha256"] = flip_hex(self.profile_sha)
        self.write_lock(lock_data)

        out_path = self.root / "bad-profile.tar.gz"
        res = self.run_source(out_path, cache_dir=self.root / "cache-bad-profile")
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("sha256", res.stderr)
        self.assertFalse(out_path.exists())

    def test_link_out_of_the_tree_is_refused(self) -> None:
        tree = self.root / "tree"
        (tree / "a").mkdir(parents=True)
        (tree / "a" / "up").symlink_to("../../secret")
        out_path = self.root / "links.tar.gz"
        res = subprocess.run(
            ["python3", str(ARCHIVE_TOOL), "tar", "--epoch", "0",
             "--out", str(out_path), "--member", f"src={tree}"],
            check=False, capture_output=True, text=True,
        )
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("links outside its tree", res.stderr)
        self.assertFalse(out_path.exists())


if __name__ == "__main__":
    unittest.main()
