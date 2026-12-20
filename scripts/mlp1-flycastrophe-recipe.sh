#!/usr/bin/env bash
# Dedicated Flycastrophe recipe. Keeps effective PGO build inputs apart from
# shared orchestration in build-mlp1.sh so unrelated builder edits do not
# invalidate this core's cache fingerprint.

FLYCASTROPHE_LOCK_FILE="${FLYCASTROPHE_LOCK_FILE:-$REPO_ROOT/config/mlp1-flycastrophe.lock.json}"

flycastrophe_lock_get() {
    local lock_file="$1"
    shift
    python3 -I - "$lock_file" "$@" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as fh:
    value = json.load(fh)
for key in sys.argv[2:]:
    value = value[key]
if isinstance(value, list):
    print(" ".join(str(item) for item in value))
else:
    print(value)
PY
}

flycastrophe_lock_lines() {
    local lock_file="$1"
    shift
    python3 -I - "$lock_file" "$@" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as fh:
    value = json.load(fh)
for key in sys.argv[2:]:
    value = value[key]
if not isinstance(value, list):
    raise SystemExit(f"expected list at {'.'.join(sys.argv[2:])}")
for item in value:
    print(item)
PY
}

flycastrophe_lock_submodules() {
    local lock_file="$1"
    python3 -I - "$lock_file" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
for sub in data["submodules"]["list"]:
    print(f"{sub['path']}\t{sub['commit']}")
PY
}

flycastrophe_sha256() {
    python3 -I - "$1" <<'PY'
import hashlib
import sys

digest = hashlib.sha256()
with open(sys.argv[1], "rb") as fh:
    for chunk in iter(lambda: fh.read(1024 * 1024), b""):
        digest.update(chunk)
print(digest.hexdigest())
PY
}

flycastrophe_check_profile() {
    local lock_file="${1:-$FLYCASTROPHE_LOCK_FILE}"
    local repo_root="${2:-$REPO_ROOT}"
    local source_commit trained_commit profile_rel profile_path expected_sha actual_sha

    source_commit="$(flycastrophe_lock_get "$lock_file" core source_commit)" || return 1
    trained_commit="$(flycastrophe_lock_get "$lock_file" pgo trained_commit)" || return 1
    if [[ "$trained_commit" != "$source_commit" ]]; then
        echo "flycastrophe: profile was trained on $trained_commit, lock builds $source_commit" >&2
        return 1
    fi

    profile_rel="$(flycastrophe_lock_get "$lock_file" pgo profile)" || return 1
    profile_path="$repo_root/$profile_rel"
    if [[ ! -f "$profile_path" ]]; then
        echo "flycastrophe: missing PGO profile archive: $profile_path" >&2
        return 1
    fi

    expected_sha="$(flycastrophe_lock_get "$lock_file" pgo profile_sha256)" || return 1
    actual_sha="$(flycastrophe_sha256 "$profile_path")" || return 1
    if [[ "$actual_sha" != "$expected_sha" ]]; then
        echo "flycastrophe: $profile_rel sha256 $actual_sha, lock expects $expected_sha" >&2
        return 1
    fi
}

flycastrophe_fetch_source() {
    local lock_file="${1:-$FLYCASTROPHE_LOCK_FILE}"
    local src_dir="${2:-$CORES_WORKDIR/src/flycastrophe}"
    local source_url source_commit actual_commit existing_tags tag
    local submodules path commit parent sub probe actual_sub

    source_url="$(flycastrophe_lock_get "$lock_file" core source_url)" || return 1
    source_commit="$(flycastrophe_lock_get "$lock_file" core source_commit)" || return 1

    mkdir -p "$(dirname "$src_dir")"
    # Mirror the Flycastrophe package's shallow tagless clone so git describe
    # falls back to the short commit and produces byte-identical version strings.
    if [[ ! -d "$src_dir/.git" ]]; then
        rm -rf "$src_dir"
        git init -q "$src_dir" || return 1
        git -C "$src_dir" remote add origin "$source_url" || return 1
    else
        git -C "$src_dir" remote set-url origin "$source_url" || return 1
    fi
    existing_tags="$(git -C "$src_dir" tag -l)" || return 1
    while IFS= read -r tag; do
        if [[ -n "$tag" ]]; then
            git -C "$src_dir" tag -d "$tag" >/dev/null || return 1
        fi
    done <<<"$existing_tags"

    git -C "$src_dir" fetch -q --no-tags --depth 1 origin "$source_commit" || return 1
    git -C "$src_dir" -c advice.detachedHead=false checkout -q --force FETCH_HEAD || return 1
    git -C "$src_dir" clean -q -fdx || return 1

    actual_commit="$(git -C "$src_dir" rev-parse HEAD)" || return 1
    if [[ "$actual_commit" != "$source_commit" ]]; then
        echo "flycastrophe: checked out $actual_commit, lock says $source_commit" >&2
        return 1
    fi

    submodules="$(flycastrophe_lock_submodules "$lock_file")" || return 1
    while IFS=$'\t' read -r path commit; do
        if [[ -z "$path" ]]; then
            continue
        fi
        parent="."
        sub="$path"
        probe="$(dirname "$path")"
        while [[ "$probe" != "." && "$probe" != "/" ]]; do
            if [[ -e "$src_dir/$probe/.git" ]]; then
                parent="$probe"
                sub="${path#"$probe"/}"
                break
            fi
            probe="$(dirname "$probe")"
        done
        git -C "$src_dir/$parent" submodule sync -q -- "$sub" || return 1
        git -C "$src_dir/$parent" submodule update --init --depth 1 -q -- "$sub" || return 1
        actual_sub="$(git -C "$src_dir/$path" rev-parse HEAD)" || return 1
        if [[ "$actual_sub" != "$commit" ]]; then
            echo "flycastrophe: submodule $path is at $actual_sub, lock says $commit" >&2
            return 1
        fi
    done <<<"$submodules"
}

flycastrophe_verify_artifact() {
    local lock_file="$1"
    local artifact_path="$2"
    local readelf_bin="$3"
    local expected_needed actual_needed expected_sha actual_sha

    expected_needed="$(flycastrophe_lock_get "$lock_file" artifact needed)" || return 1
    actual_needed="$("$readelf_bin" -d "$artifact_path" \
        | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' \
        | LC_ALL=C sort \
        | tr '\n' ' ')" || return 1
    actual_needed="${actual_needed% }"
    if [[ "$actual_needed" != "$expected_needed" ]]; then
        echo "flycastrophe: NEEDED is '$actual_needed', lock expects '$expected_needed'" >&2
        return 1
    fi

    expected_sha="$(flycastrophe_lock_get "$lock_file" artifact sha256)" || return 1
    actual_sha="$(flycastrophe_sha256 "$artifact_path")" || return 1
    if [[ "$actual_sha" != "$expected_sha" ]]; then
        echo "flycastrophe: sha256 mismatch (built $actual_sha, locked $expected_sha)" >&2
        return 1
    fi
}

build_flycastrophe_core() {
    local lock_file="$FLYCASTROPHE_LOCK_FILE"
    local src_dir="$CORES_WORKDIR/src/flycastrophe"
    local tmp_root="${FLYCASTROPHE_TMP_ROOT:-/tmp}"
    local build_src="$tmp_root/src"
    local build_dir="$tmp_root/build"
    local pgo_dir="$tmp_root/pgo"
    local pgo_in="$tmp_root/pgo-in"
    local log_dir="$OUTPUT_DIR/logs"
    local cmake_log="$log_dir/flycastrophe-cmake.log"
    local ninja_log="$log_dir/flycastrophe-ninja.log"

    local profile_rel profile_tar target artifact extra_cflags pgo_flags cmake_flags_raw
    local -a cmake_flags=()
    local flag

    flycastrophe_check_profile "$lock_file" "$REPO_ROOT" || return 1

    profile_rel="$(flycastrophe_lock_get "$lock_file" pgo profile)" || return 1
    profile_tar="$REPO_ROOT/$profile_rel"
    target="$(flycastrophe_lock_get "$lock_file" build target)" || return 1
    artifact="$(flycastrophe_lock_get "$lock_file" artifact file_name)" || return 1
    extra_cflags="$(flycastrophe_lock_get "$lock_file" build extra_compiler_flags)" || return 1
    pgo_flags="$(flycastrophe_lock_get "$lock_file" pgo use_flags)" || return 1
    cmake_flags_raw="$(flycastrophe_lock_lines "$lock_file" build cmake_flags)" || return 1
    while IFS= read -r flag; do
        if [[ -n "$flag" ]]; then
            cmake_flags+=("$flag")
        fi
    done <<<"$cmake_flags_raw"

    flycastrophe_fetch_source "$lock_file" "$src_dir" || return 1

    local cross="${CROSS_TRIPLE:-aarch64-buildroot-linux-gnu}"
    local tc_prefix="$cross"
    if [[ -n "${TOOLCHAIN_DIR:-}" && -x "$TOOLCHAIN_DIR/bin/$cross-gcc" ]]; then
        tc_prefix="$TOOLCHAIN_DIR/bin/$cross"
    elif [[ -x "/opt/xylem-toolchain/bin/$cross-gcc" ]]; then
        tc_prefix="/opt/xylem-toolchain/bin/$cross"
    fi
    local cc_bin="${tc_prefix}-gcc"
    local cxx_bin="${tc_prefix}-g++"
    local strip_bin="${STRIP:-${tc_prefix}-strip}"
    local readelf_bin="${READELF:-${tc_prefix}-readelf}"

    # Match the Flycastrophe package's container paths (/tmp/src, /tmp/build,
    # /tmp/pgo) because GCC's mangled .gcda names depend on the build paths.
    rm -rf "$build_src" "$build_dir" "$pgo_dir" "$pgo_in"
    mkdir -p "$pgo_dir" "$pgo_in" "$log_dir" || return 1

    local build_rc=0
    (
        if [[ "${IN_MLP1_CONTAINER:-0}" == "1" ]]; then
            # From /: in a git worktree the mounted .git file names a folder that
            # only exists outside the container, and git stops at it.
            git -C / config --global --add safe.directory "*" || exit 1
        fi
        cp -a "$src_dir" "$build_src" || exit 1
        tar -xzf "$profile_tar" -C "$pgo_in" || exit 1
        cp "$pgo_in"/*.gcda "$pgo_dir/" || exit 1
        rm -rf "$pgo_in" || exit 1

        if [[ -z "${UMRK_MLP1_PROFILE_CFLAGS:-}" ]]; then
            if [[ -f "${TOOLCHAIN_DIR:-/opt/xylem-toolchain}/umrk/umrk-build-flags.env" ]]; then
                . "${TOOLCHAIN_DIR:-/opt/xylem-toolchain}/umrk/umrk-build-flags.env"
            elif [[ -f "${TOOLCHAIN_DIR:-/opt/xylem-toolchain}/umrk/mlp1-build-flags.env" ]]; then
                . "${TOOLCHAIN_DIR:-/opt/xylem-toolchain}/umrk/mlp1-build-flags.env"
            fi
        fi

        CC="$cc_bin" CXX="$cxx_bin" \
        CFLAGS="${UMRK_MLP1_PROFILE_CFLAGS:-} $extra_cflags $pgo_flags" \
        CXXFLAGS="${UMRK_MLP1_PROFILE_CXXFLAGS:-} $extra_cflags $pgo_flags" \
        LDFLAGS="${UMRK_MLP1_PROFILE_LDFLAGS:-} $pgo_flags" \
            cmake -S "$build_src" -B "$build_dir" -G Ninja \
                ${cmake_flags[@]+"${cmake_flags[@]}"} \
                -DCMAKE_SYSTEM_NAME=Linux \
                -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
                -DCMAKE_SYSROOT="${SYSROOT:?SYSROOT is required}" \
                -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
                >"$cmake_log" 2>&1 || { tail -40 "$cmake_log" >&2; exit 1; }

        ninja -C "$build_dir" ${JOBS:+-j"$JOBS"} "$target" \
            >"$ninja_log" 2>&1 || {
                grep -nE "error|fatal" "$ninja_log" | head -30 >&2 || true
                tail -20 "$ninja_log" >&2
                exit 1
            }

        local built_so="$build_dir/$artifact"
        if [[ ! -f "$built_so" ]]; then
            echo "flycastrophe: build produced no $artifact" >&2
            exit 1
        fi
        local staged_tmp="$build_dir/$artifact.staged"
        cp "$built_so" "$staged_tmp" || exit 1
        "$strip_bin" --strip-unneeded "$staged_tmp" || exit 1
        flycastrophe_verify_artifact "$lock_file" "$staged_tmp" "$readelf_bin" || exit 1
        cp -f "$staged_tmp" "$CORES_OUTPUT_DIR/$artifact" || exit 1
    ) || build_rc=$?

    rm -rf "$build_src" "$build_dir" "$pgo_dir" "$pgo_in"
    if [[ "$build_rc" -ne 0 ]]; then
        return "$build_rc"
    fi
    CURRENT_CORE_TUNING="a55-pgo-contract"
}
