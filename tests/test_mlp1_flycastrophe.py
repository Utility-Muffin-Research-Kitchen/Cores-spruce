"""Host-side tests for the Flycastrophe MLP1 lane (no Docker required)."""

from __future__ import annotations

import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import unittest


REPO_ROOT = Path(__file__).resolve().parents[1]
BUILD_SCRIPT = REPO_ROOT / "build-mlp1.sh"
RECIPE_SCRIPT = REPO_ROOT / "scripts" / "mlp1-flycastrophe-recipe.sh"
CACHE_TOOL = REPO_ROOT / "scripts" / "mlp1-core-cache.py"
CORE_LOCK_PATH = REPO_ROOT / "config" / "mlp1-core-lock.json"
FLYCASTROPHE_LOCK_PATH = REPO_ROOT / "config" / "mlp1-flycastrophe.lock.json"
INFO_PATH = REPO_ROOT / "info" / "mlp1" / "flycastrophe_libretro.info"


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def core_lock() -> dict:
    return json.loads(read_text(CORE_LOCK_PATH))


def flycastrophe_lock() -> dict:
    return json.loads(read_text(FLYCASTROPHE_LOCK_PATH))


def bash_array(name: str) -> list[str]:
    script = read_text(BUILD_SCRIPT)
    start = script.index(f"{name}=(")
    body = script[start:].split(")", 1)[0]
    return [line.strip() for line in body.splitlines()[1:] if line.strip()]


def is_hex(value: object, length: int) -> bool:
    return (
        isinstance(value, str)
        and len(value) == length
        and all(ch in "0123456789abcdef" for ch in value)
    )


def write_profile_tar(path: Path, members: dict[str, bytes]) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    # gzip puts the time in its header, so that is fixed too: the same members
    # must give the same archive.
    with path.open("wb") as raw, gzip.GzipFile(
        filename="", fileobj=raw, mode="wb", mtime=0
    ) as packed, tarfile.open(fileobj=packed, mode="w") as archive:
        for name, data in sorted(members.items()):
            info = tarfile.TarInfo(name)
            info.size = len(data)
            info.mtime = 0
            archive.addfile(info, io.BytesIO(data))
    return sha256_file(path)


def git_run(repo: Path, *args: str) -> str:
    result = subprocess.run(
        ["git", "-C", str(repo), *args],
        check=False,
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        raise AssertionError(f"git {' '.join(args)} failed: {result.stderr}")
    return result.stdout.strip()


def init_git_repo(repo: Path, files: dict[str, str]) -> str:
    repo.mkdir(parents=True, exist_ok=True)
    git_run(repo, "init", "-q")
    git_run(repo, "config", "user.email", "fixture@example.invalid")
    git_run(repo, "config", "user.name", "Fixture")
    git_run(repo, "config", "uploadpack.allowAnySHA1InWant", "true")
    for rel, content in files.items():
        target = repo / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
    git_run(repo, "add", ".")
    git_run(repo, "commit", "-qm", "fixture commit")
    return git_run(repo, "rev-parse", "HEAD")


class ListsAndWiringTest(unittest.TestCase):
    def test_stock_parity_lists_flycastrophe_with_30_cores(self) -> None:
        cores = bash_array("STOCK_PARITY_CORES")
        self.assertEqual(len(cores), 30)
        self.assertEqual(len(set(cores)), 30)
        self.assertIn("flycastrophe", cores)
        for removed in ("flycast", "flycast_fast_umrk", "yabasanshiro"):
            self.assertNotIn(removed, cores)
        self.assertEqual(sorted(cores), sorted(core_lock()["cores"]))

    def test_spruce_inventories_keep_upstream_names_without_fast_umrk(self) -> None:
        installed = bash_array("SPRUCE_INSTALLED_CORES_FALLBACK")
        super_cores = bash_array("SPRUCE_LIBRETRO_SUPER_CORES")
        for expected in (
            "flycast",
            "km_flycast_xtreme",
            "yabasanshiro",
            "yabasanshiro_a133p",
            "yabasanshiro_smartpros",
        ):
            self.assertIn(expected, installed)
        for expected in ("flycast", "yabasanshiro"):
            self.assertIn(expected, super_cores)
        self.assertNotIn("flycast_fast_umrk", installed)
        self.assertNotIn("flycast_fast_umrk", super_cores)

    def test_builder_dispatches_flycastrophe_and_drops_removed_lanes(self) -> None:
        script = read_text(BUILD_SCRIPT)
        self.assertIn('. "$REPO_ROOT/scripts/mlp1-flycastrophe-recipe.sh"', script)
        self.assertIn("build_flycastrophe_core && build_status=0", script)
        self.assertIn("printf 'custom-flycastrophe-pgo'", script)
        self.assertIn("printf 'a55-pgo-contract'", script)
        self.assertIn('MLP1_INFO_SOURCE_DIR="${MLP1_INFO_SOURCE_DIR:-$REPO_ROOT/info/mlp1}"', script)
        self.assertIn('if [[ -f "$MLP1_INFO_SOURCE_DIR/$info_file" ]]; then', script)
        for forbidden in (
            "flycast_fast_umrk",
            "flycast-fast-umrk",
            "MLP1_FAST_",
            "build_flycast_core",
            "build_yabasanshiro_core",
            "--flycast-fast-umrk-profile-gen",
            "flycast-profile-gen",
        ):
            self.assertNotIn(forbidden, script)

    def test_repo_info_file_names_flycastrophe(self) -> None:
        info = read_text(INFO_PATH)
        self.assertIn('corename = "Flycastrophe"', info)
        self.assertIn('hw_render = "true"', info)
        self.assertIn('required_hw_api = "OpenGL ES >= 3.0"', info)


class LockShapeTest(unittest.TestCase):
    def test_flycastrophe_lock_shape_and_profile_integrity(self) -> None:
        data = flycastrophe_lock()
        self.assertEqual(data.get("schema"), 1)
        self.assertNotIn("toolchain", data)

        core = data["core"]
        self.assertEqual(core["id"], "flycastrophe")
        self.assertIsInstance(core["source_url"], str)
        self.assertTrue(core["source_url"])
        self.assertTrue(is_hex(core["source_commit"], 40))
        self.assertNotIn("license", core)
        self.assertNotIn("license_path_in_source", core)

        submodules = data["submodules"]["list"]
        self.assertIsInstance(submodules, list)
        self.assertGreater(len(submodules), 0)
        for item in submodules:
            rel = Path(item["path"])
            self.assertFalse(rel.is_absolute())
            self.assertNotIn("..", rel.parts)
            self.assertTrue(item["url"])
            self.assertTrue(is_hex(item["commit"], 40))

        build = data["build"]
        self.assertIsInstance(build["cmake_flags"], list)
        self.assertGreater(len(build["cmake_flags"]), 0)
        self.assertIsInstance(build["extra_compiler_flags"], list)
        self.assertIsInstance(build["target"], str)
        self.assertTrue(build["target"])

        pgo = data["pgo"]
        self.assertNotIn("generate_flags", pgo)
        profile_rel = Path(pgo["profile"])
        self.assertFalse(profile_rel.is_absolute())
        self.assertNotIn("..", profile_rel.parts)
        profile_path = REPO_ROOT / profile_rel
        self.assertTrue(profile_path.is_file(), f"missing profile: {profile_path}")
        self.assertTrue(is_hex(pgo["profile_sha256"], 64))
        self.assertEqual(sha256_file(profile_path), pgo["profile_sha256"])
        self.assertEqual(pgo["trained_commit"], core["source_commit"])
        self.assertIn("-fprofile-use=/tmp/pgo", pgo["use_flags"])

        artifact = data["artifact"]
        self.assertEqual(artifact["file_name"], "flycastrophe_libretro.so")
        self.assertTrue(is_hex(artifact["sha256"], 64))
        needed = artifact["needed"]
        self.assertIsInstance(needed, list)
        self.assertGreater(len(needed), 0)
        self.assertEqual(needed, sorted(needed))

    def test_core_lock_delegates_flycastrophe_pins(self) -> None:
        entry = core_lock()["cores"]["flycastrophe"]
        self.assertEqual(entry["lock"], "config/mlp1-flycastrophe.lock.json")
        self.assertEqual(
            entry["build_recipe"],
            {
                "source": "scripts/mlp1-flycastrophe-recipe.sh",
                "function": "build_flycastrophe_core",
            },
        )
        self.assertNotIn("url", entry)
        self.assertNotIn("commit", entry)

    def test_pins_are_not_repeated_in_code_or_tests(self) -> None:
        data = flycastrophe_lock()
        hash_pins = [
            data["core"]["source_commit"],
            data["pgo"]["profile_sha256"],
            data["artifact"]["sha256"],
            *(sub["commit"] for sub in data["submodules"]["list"]),
        ]
        for path in (
            BUILD_SCRIPT,
            RECIPE_SCRIPT,
            CACHE_TOOL,
            CORE_LOCK_PATH,
            Path(__file__).resolve(),
            REPO_ROOT / "tests" / "test_mlp1_toolchain_routing.py",
        ):
            text = read_text(path)
            for pin in hash_pins:
                self.assertNotIn(pin, text, f"pin {pin} repeated in {path.name}")

        recipe_text = read_text(RECIPE_SCRIPT)
        for lock_value in (
            data["core"]["source_url"],
            data["build"]["target"],
            data["artifact"]["file_name"],
            data["pgo"]["profile"],
            data["pgo"]["use_flags"],
            *data["build"]["cmake_flags"],
            *data["build"]["extra_compiler_flags"],
            *data["artifact"]["needed"],
        ):
            self.assertNotIn(
                lock_value,
                recipe_text,
                f"lock value {lock_value!r} should be read from lock, not hardcoded in recipe",
            )


class RecipeBehaviorTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        self.root = Path(self.temp_dir.name).resolve()

    def run_recipe(self, snippet: str, *, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
        run_env = dict(os.environ)
        for key in (
            "CROSS_TRIPLE",
            "STRIP",
            "READELF",
            "IN_MLP1_CONTAINER",
            "FLYCASTROPHE_LOCK_FILE",
            "FLYCASTROPHE_TMP_ROOT",
            "TOOLCHAIN_DIR",
            "SYSROOT",
            "JOBS",
        ):
            run_env.pop(key, None)
        run_env.update(
            {
                "GIT_CONFIG_COUNT": "1",
                "GIT_CONFIG_KEY_0": "protocol.file.allow",
                "GIT_CONFIG_VALUE_0": "always",
            }
        )
        if env:
            run_env.update(env)
        script = f'set -euo pipefail\n. "{RECIPE_SCRIPT}"\n{snippet}\n'
        return subprocess.run(
            ["bash", "-c", script],
            check=False,
            capture_output=True,
            text=True,
            env=run_env,
        )

    def make_minimal_lock(self, *, commit: str, trained_commit: str, profile_rel: str, profile_sha: str) -> Path:
        lock_path = self.root / "flycastrophe.lock.json"
        lock_data = {
            "schema": 1,
            "core": {
                "id": "flycastrophe",
                "source_url": "file:///unused",
                "source_commit": commit,
            },
            "submodules": {"list": []},
            "build": {
                "cmake_flags": ["-DTEST=ON"],
                "extra_compiler_flags": ["-fno-stack-protector"],
                "target": "test_target",
            },
            "pgo": {
                "profile": profile_rel,
                "profile_sha256": profile_sha,
                "trained_commit": trained_commit,
                "use_flags": "-fprofile-use=/tmp/pgo",
            },
            "artifact": {
                "file_name": "test_libretro.so",
                "sha256": "0" * 64,
                "needed": ["libc.so.6"],
            },
        }
        lock_path.write_text(json.dumps(lock_data), encoding="utf-8")
        return lock_path

    def test_wrong_profile_hash_stops_build(self) -> None:
        profile_rel = "profiles/profile.tar.gz"
        actual_sha = write_profile_tar(self.root / profile_rel, {"unit.gcda": b"data"})
        wrong_sha = ("0" if actual_sha[0] != "0" else "1") + actual_sha[1:]
        commit = "a" * 40
        lock_path = self.make_minimal_lock(
            commit=commit,
            trained_commit=commit,
            profile_rel=profile_rel,
            profile_sha=wrong_sha,
        )
        result = self.run_recipe(
            "build_flycastrophe_core",
            env={
                "REPO_ROOT": str(self.root),
                "CORES_WORKDIR": str(self.root / "workdir"),
                "OUTPUT_DIR": str(self.root / "output"),
                "CORES_OUTPUT_DIR": str(self.root / "output" / "cores"),
                "FLYCASTROPHE_LOCK_FILE": str(lock_path),
            },
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("sha256", result.stderr)

    def test_profile_trained_on_other_commit_stops_build(self) -> None:
        profile_rel = "profiles/profile.tar.gz"
        actual_sha = write_profile_tar(self.root / profile_rel, {"unit.gcda": b"data"})
        lock_path = self.make_minimal_lock(
            commit="a" * 40,
            trained_commit="b" * 40,
            profile_rel=profile_rel,
            profile_sha=actual_sha,
        )
        result = self.run_recipe(
            "build_flycastrophe_core",
            env={
                "REPO_ROOT": str(self.root),
                "CORES_WORKDIR": str(self.root / "workdir"),
                "OUTPUT_DIR": str(self.root / "output"),
                "CORES_OUTPUT_DIR": str(self.root / "output" / "cores"),
                "FLYCASTROPHE_LOCK_FILE": str(lock_path),
            },
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("trained on", result.stderr)

    def test_wrong_submodule_commit_is_rejected_and_nested_submodules_succeed(self) -> None:
        sub1 = self.root / "remotes" / "asio"
        sub1_c1 = init_git_repo(sub1, {"asio.h": "v1\n"})
        wrong_sub1_sha = ("0" if sub1_c1[0] != "0" else "1") + sub1_c1[1:]

        nested = self.root / "remotes" / "tinycmmc"
        nested_c1 = init_git_repo(nested, {"cm.txt": "nested\n"})

        tiny = self.root / "remotes" / "tinygettext"
        init_git_repo(tiny, {"tg.h": "tg\n"})
        git_run(tiny, "-c", "protocol.file.allow=always", "submodule", "add", "-q", nested.as_uri(), "external/tinycmmc")
        git_run(tiny, "commit", "-qm", "add tinycmmc")
        tiny_c1 = git_run(tiny, "rev-parse", "HEAD")

        main = self.root / "remotes" / "flycastrophe"
        init_git_repo(main, {"CMakeLists.txt": "project(test)\n"})
        git_run(main, "-c", "protocol.file.allow=always", "submodule", "add", "-q", sub1.as_uri(), "core/deps/asio")
        git_run(main, "-c", "protocol.file.allow=always", "submodule", "add", "-q", tiny.as_uri(), "core/deps/tinygettext")
        git_run(main, "commit", "-qm", "pin submodules")
        main_sha = git_run(main, "rev-parse", "HEAD")

        bad_lock = self.root / "bad-sub.lock.json"
        lock_payload = {
            "schema": 1,
            "core": {"id": "flycastrophe", "source_url": main.as_uri(), "source_commit": main_sha},
            "submodules": {
                "list": [
                    {"path": "core/deps/asio", "url": sub1.as_uri(), "commit": wrong_sub1_sha},
                    {"path": "core/deps/tinygettext", "url": tiny.as_uri(), "commit": tiny_c1},
                    {"path": "core/deps/tinygettext/external/tinycmmc", "url": nested.as_uri(), "commit": nested_c1},
                ]
            },
        }
        bad_lock.write_text(json.dumps(lock_payload), encoding="utf-8")

        checkout = self.root / "checkout"
        failed = self.run_recipe(
            f'flycastrophe_fetch_source "{bad_lock}" "{checkout}"',
            env={"REPO_ROOT": str(self.root)},
        )
        self.assertNotEqual(failed.returncode, 0)
        self.assertIn("core/deps/asio", failed.stderr)

        lock_payload["submodules"]["list"][0]["commit"] = sub1_c1
        good_lock = self.root / "good-sub.lock.json"
        good_lock.write_text(json.dumps(lock_payload), encoding="utf-8")
        passed = self.run_recipe(
            f'flycastrophe_fetch_source "{good_lock}" "{checkout}"',
            env={"REPO_ROOT": str(self.root)},
        )
        self.assertEqual(passed.returncode, 0, passed.stderr)

    def test_recipe_reads_every_pin_from_lock_and_checks_needed_and_sha(self) -> None:
        sub = self.root / "remotes" / "sub"
        sub_sha = init_git_repo(sub, {"sub.h": "ok\n"})
        main = self.root / "remotes" / "main"
        init_git_repo(main, {"CMakeLists.txt": "project(custom)\n"})
        git_run(main, "-c", "protocol.file.allow=always", "submodule", "add", "-q", sub.as_uri(), "deps/sub")
        git_run(main, "commit", "-qm", "add sub")
        main_sha = git_run(main, "rev-parse", "HEAD")

        profile_rel = "profiles/custom-profile.tar.gz"
        profile_sha = write_profile_tar(self.root / profile_rel, {"renderer.gcda": b"profile-bytes"})

        stripped_bytes = b"stripped-custom-core-bytes"
        stripped_sha = hashlib.sha256(stripped_bytes).hexdigest()

        lock_data = {
            "schema": 1,
            "core": {
                "id": "flycastrophe",
                "source_url": main.as_uri(),
                "source_commit": main_sha,
            },
            "submodules": {
                "list": [{"path": "deps/sub", "url": sub.as_uri(), "commit": sub_sha}]
            },
            "build": {
                "cmake_flags": ["-DCUSTOM_LOCK_FLAG=ON", "-DSECOND_LOCK_FLAG=42"],
                "extra_compiler_flags": ["-fcustom-extra-flag"],
                "target": "custom_lock_target",
            },
            "pgo": {
                "profile": profile_rel,
                "profile_sha256": profile_sha,
                "trained_commit": main_sha,
                "use_flags": "-fprofile-use=/tmp/pgo -fcustom-pgo-flag",
            },
            "artifact": {
                "file_name": "custom_core_libretro.so",
                "sha256": stripped_sha,
                "needed": ["liba.so.1", "libb.so.2"],
            },
        }
        lock_path = self.root / "custom.lock.json"
        lock_path.write_text(json.dumps(lock_data), encoding="utf-8")

        tc_bin = self.root / "tc" / "bin"
        shim_bin = self.root / "shims"
        tc_bin.mkdir(parents=True)
        shim_bin.mkdir(parents=True)
        calls_log = self.root / "calls.jsonl"
        tmp_root = self.root / "tmp-build"
        output_dir = self.root / "output"
        cores_dir = output_dir / "cores"
        cores_dir.mkdir(parents=True)

        def write_exe(path: Path, body: str) -> None:
            path.write_text(f"#!{sys.executable}\n{body}\n", encoding="utf-8")
            path.chmod(0o755)

        write_exe(tc_bin / "aarch64-buildroot-linux-gnu-gcc", "pass")
        write_exe(tc_bin / "aarch64-buildroot-linux-gnu-g++", "pass")
        write_exe(
            shim_bin / "cmake",
            f"""
import json, os, pathlib, sys
tmp_root = pathlib.Path({str(tmp_root)!r})
assert (tmp_root / "src" / "deps" / "sub" / "sub.h").is_file()
assert (tmp_root / "pgo" / "renderer.gcda").read_bytes() == b"profile-bytes"
(tmp_root / "build").mkdir(parents=True, exist_ok=True)
with open({str(calls_log)!r}, "a", encoding="utf-8") as out:
    out.write(json.dumps({{
        "tool": "cmake",
        "argv": sys.argv[1:],
        "CC": os.environ.get("CC", ""),
        "CXX": os.environ.get("CXX", ""),
        "CFLAGS": os.environ.get("CFLAGS", ""),
        "CXXFLAGS": os.environ.get("CXXFLAGS", ""),
        "LDFLAGS": os.environ.get("LDFLAGS", ""),
    }}) + "\\n")
""",
        )
        write_exe(
            shim_bin / "ninja",
            f"""
import json, pathlib, sys
build_dir = pathlib.Path(sys.argv[sys.argv.index("-C") + 1])
(build_dir / "custom_core_libretro.so").write_bytes(b"unstripped-core-bytes")
with open({str(calls_log)!r}, "a", encoding="utf-8") as out:
    out.write(json.dumps({{"tool": "ninja", "argv": sys.argv[1:]}}) + "\\n")
""",
        )
        write_exe(
            tc_bin / "aarch64-buildroot-linux-gnu-strip",
            f"""
import json, pathlib, sys
assert sys.argv[1] == "--strip-unneeded"
pathlib.Path(sys.argv[2]).write_bytes({stripped_bytes!r})
with open({str(calls_log)!r}, "a", encoding="utf-8") as out:
    out.write(json.dumps({{"tool": "strip", "argv": sys.argv[1:]}}) + "\\n")
""",
        )
        write_exe(
            tc_bin / "aarch64-buildroot-linux-gnu-readelf",
            """
import sys
assert sys.argv[1] == "-d"
print(" 0x0000000000000001 (NEEDED)             Shared library: [libb.so.2]")
print(" 0x0000000000000001 (NEEDED)             Shared library: [liba.so.1]")
""",
        )

        env = {
            "REPO_ROOT": str(self.root),
            "CORES_WORKDIR": str(self.root / "workdir"),
            "OUTPUT_DIR": str(output_dir),
            "CORES_OUTPUT_DIR": str(cores_dir),
            "FLYCASTROPHE_LOCK_FILE": str(lock_path),
            "FLYCASTROPHE_TMP_ROOT": str(tmp_root),
            "TOOLCHAIN_DIR": str(self.root / "tc"),
            "SYSROOT": str(self.root / "sysroot"),
            "UMRK_MLP1_PROFILE_CFLAGS": "-O2 -mcpu=cortex-a55",
            "UMRK_MLP1_PROFILE_CXXFLAGS": "-O2 -mcpu=cortex-a55",
            "UMRK_MLP1_PROFILE_LDFLAGS": "-Wl,--gc-sections",
            "JOBS": "2",
            "PATH": f"{shim_bin}{os.pathsep}{tc_bin}{os.pathsep}{os.environ['PATH']}",
        }

        result = self.run_recipe(
            'build_flycastrophe_core\nprintf "TUNING=%s\\n" "$CURRENT_CORE_TUNING"',
            env=env,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("TUNING=a55-pgo-contract", result.stdout)
        staged = cores_dir / "custom_core_libretro.so"
        self.assertEqual(staged.read_bytes(), stripped_bytes)
        self.assertFalse((tmp_root / "src").exists())
        self.assertFalse((tmp_root / "build").exists())
        self.assertFalse((tmp_root / "pgo").exists())

        calls = [json.loads(line) for line in calls_log.read_text(encoding="utf-8").splitlines()]
        cmake_call = next(c for c in calls if c["tool"] == "cmake")
        self.assertIn("-G", cmake_call["argv"])
        self.assertIn("Ninja", cmake_call["argv"])
        self.assertIn("-DCUSTOM_LOCK_FLAG=ON", cmake_call["argv"])
        self.assertIn("-DSECOND_LOCK_FLAG=42", cmake_call["argv"])
        self.assertIn(f"-DCMAKE_SYSROOT={self.root / 'sysroot'}", cmake_call["argv"])
        self.assertIn("-fcustom-extra-flag", cmake_call["CFLAGS"])
        self.assertIn("-fcustom-pgo-flag", cmake_call["CFLAGS"])
        self.assertIn("-fcustom-extra-flag", cmake_call["CXXFLAGS"])
        self.assertIn("-fcustom-pgo-flag", cmake_call["CXXFLAGS"])
        self.assertIn("-fcustom-pgo-flag", cmake_call["LDFLAGS"])
        self.assertNotIn("-fcustom-extra-flag", cmake_call["LDFLAGS"])
        ninja_call = next(c for c in calls if c["tool"] == "ninja")
        self.assertIn("custom_lock_target", ninja_call["argv"])

        # Wrong NEEDED stops staging.
        staged.unlink()
        bad_needed = json.loads(json.dumps(lock_data))
        bad_needed["artifact"]["needed"] = ["liba.so.1"]
        bad_needed_path = self.root / "bad-needed.lock.json"
        bad_needed_path.write_text(json.dumps(bad_needed), encoding="utf-8")
        res_needed = self.run_recipe(
            "build_flycastrophe_core",
            env=dict(env, FLYCASTROPHE_LOCK_FILE=str(bad_needed_path)),
        )
        self.assertNotEqual(res_needed.returncode, 0)
        self.assertIn("NEEDED", res_needed.stderr)
        self.assertFalse(staged.exists())

        # Wrong artifact sha256 stops staging.
        bad_sha = json.loads(json.dumps(lock_data))
        bad_sha["artifact"]["sha256"] = ("0" if stripped_sha[0] != "0" else "1") + stripped_sha[1:]
        bad_sha_path = self.root / "bad-sha.lock.json"
        bad_sha_path.write_text(json.dumps(bad_sha), encoding="utf-8")
        res_sha = self.run_recipe(
            "build_flycastrophe_core",
            env=dict(env, FLYCASTROPHE_LOCK_FILE=str(bad_sha_path)),
        )
        self.assertNotEqual(res_sha.returncode, 0)
        self.assertIn("sha256 mismatch", res_sha.stderr)
        self.assertFalse(staged.exists())


class CacheFingerprintTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        self.root = Path(self.temp_dir.name).resolve()
        for rel in (
            "config/mlp1-core-lock.json",
            "config/mlp1-flycastrophe.lock.json",
            "scripts/mlp1-flycastrophe-recipe.sh",
            "info/mlp1/flycastrophe_libretro.info",
            "build-mlp1.sh",
        ):
            self.copy(rel)
        (self.root / "patches" / "mlp1").mkdir(parents=True, exist_ok=True)
        lock_data = json.loads(read_text(self.root / "config" / "mlp1-flycastrophe.lock.json"))
        self.profile_rel = lock_data["pgo"]["profile"]
        write_profile_tar(self.root / self.profile_rel, {"unit.gcda": b"fixture-profile"})
        self.cores = sorted(core_lock()["cores"])

    def copy(self, relative: str) -> None:
        target = self.root / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes((REPO_ROOT / relative).read_bytes())

    def run_cache(self, command: str, *extra: str, toolchain_id: str = "sha256:" + "a" * 64) -> subprocess.CompletedProcess[str]:
        cmd = [
            sys.executable,
            str(CACHE_TOOL),
            command,
            "--lock", str(self.root / "config" / "mlp1-core-lock.json"),
            "--cache", str(self.root / "cache.json"),
            "--cores-dir", str(self.root / "cores"),
            "--info-dir", str(self.root / "info"),
            "--patch-dir", str(self.root / "patches" / "mlp1"),
            "--info-source-dir", str(self.root / "info" / "mlp1"),
            "--recipe-root", str(self.root),
            "--libretro-super-url", "https://example.invalid/libretro-super.git",
            "--libretro-super-commit", "c" * 40,
            "--toolchain-id", toolchain_id,
            "--target-soc", "rk3566",
            "--target-cpu", "cortex-a55",
            "--build-profile", "release",
            "--cflags=-O2 -mcpu=cortex-a55 -mtune=cortex-a55",
            "--cxxflags=-O2 -mcpu=cortex-a55 -mtune=cortex-a55",
            "--ldflags=-Wl,--gc-sections",
            *extra,
        ]
        for name in self.cores:
            cmd.extend(("--core", name))
        return subprocess.run(cmd, check=False, capture_output=True, text=True)

    def fingerprint(self, core: str, toolchain_id: str = "sha256:" + "a" * 64) -> str:
        result = self.run_cache("fingerprint", "--selected-core", core, toolchain_id=toolchain_id)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def test_fingerprint_changes_for_every_flycastrophe_input(self) -> None:
        baseline_flyc = self.fingerprint("flycastrophe")
        baseline_gen = self.fingerprint("genesis_plus_gx")

        def reset_files() -> None:
            for rel in (
                "config/mlp1-flycastrophe.lock.json",
                "scripts/mlp1-flycastrophe-recipe.sh",
                "info/mlp1/flycastrophe_libretro.info",
                "build-mlp1.sh",
            ):
                self.copy(rel)
            write_profile_tar(self.root / self.profile_rel, {"unit.gcda": b"fixture-profile"})

        mutations = {
            "lock": lambda: (self.root / "config" / "mlp1-flycastrophe.lock.json").write_text(
                read_text(FLYCASTROPHE_LOCK_PATH) + "\n", encoding="utf-8"
            ),
            "profile": lambda: write_profile_tar(
                self.root / self.profile_rel, {"unit.gcda": b"changed-profile"}
            ),
            "recipe": lambda: (self.root / "scripts" / "mlp1-flycastrophe-recipe.sh").write_text(
                read_text(RECIPE_SCRIPT) + "\n# recipe edit\n", encoding="utf-8"
            ),
            "info": lambda: (self.root / "info" / "mlp1" / "flycastrophe_libretro.info").write_text(
                read_text(INFO_PATH) + "\n", encoding="utf-8"
            ),
        }
        for label, mutate in mutations.items():
            with self.subTest(label):
                reset_files()
                mutate()
                self.assertNotEqual(self.fingerprint("flycastrophe"), baseline_flyc)
                self.assertEqual(self.fingerprint("genesis_plus_gx"), baseline_gen)

        reset_files()
        self.assertNotEqual(
            self.fingerprint("flycastrophe", toolchain_id="sha256:" + "b" * 64),
            baseline_flyc,
        )
        self.assertNotEqual(
            self.fingerprint("genesis_plus_gx", toolchain_id="sha256:" + "b" * 64),
            baseline_gen,
        )

        # Unrelated orchestration edits do not invalidate flycastrophe.
        (self.root / "build-mlp1.sh").write_text(
            read_text(BUILD_SCRIPT) + "\n# orchestration edit\n", encoding="utf-8"
        )
        self.assertEqual(self.fingerprint("flycastrophe"), baseline_flyc)

    def test_lock_value_resolves_external_lock_and_rejects_duplicate_pins(self) -> None:
        ext = flycastrophe_lock()
        for field, expected in (
            ("url", ext["core"]["source_url"]),
            ("commit", ext["core"]["source_commit"]),
        ):
            res = self.run_cache("lock-value", "--selected-core", "flycastrophe", "--field", field)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(res.stdout.strip(), expected)

        dup = core_lock()
        dup["cores"]["flycastrophe"]["commit"] = ext["core"]["source_commit"]
        (self.root / "config" / "mlp1-core-lock.json").write_text(
            json.dumps(dup), encoding="utf-8"
        )
        res = self.run_cache("fingerprint", "--selected-core", "flycastrophe")
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("must not repeat url or commit", res.stderr)


if __name__ == "__main__":
    unittest.main()
