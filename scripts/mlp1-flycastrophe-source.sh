#!/usr/bin/env bash
# Write the GPL corresponding-source tarball for Flycastrophe from
# config/mlp1-flycastrophe.lock.json alone, without Docker.
#
# Usage:
#   scripts/mlp1-flycastrophe-source.sh OUT.tar.gz
set -euo pipefail

usage() {
    cat <<'EOF' >&2
Usage: scripts/mlp1-flycastrophe-source.sh OUT.tar.gz
EOF
}

if [[ $# -eq 1 && ( "$1" == "-h" || "$1" == "--help" ) ]]; then
    usage
    exit 0
fi
if [[ $# -ne 1 || -z "$1" ]]; then
    usage
    exit 2
fi

OUT_ARG="$1"
if [[ -d "$OUT_ARG" ]]; then
    echo "mlp1-flycastrophe-source: output path is a directory: $OUT_ARG" >&2
    exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RECIPE_FILE="$REPO_ROOT/scripts/mlp1-flycastrophe-recipe.sh"
ARCHIVE_TOOL="$REPO_ROOT/scripts/make-archive.py"
FLYCASTROPHE_LOCK_FILE="${FLYCASTROPHE_LOCK_FILE:-$REPO_ROOT/config/mlp1-flycastrophe.lock.json}"
CACHE_DIR="${FLYCASTROPHE_SOURCE_CACHE:-$REPO_ROOT/workdir/flycastrophe-source}"

if [[ ! -f "$RECIPE_FILE" ]]; then
    echo "mlp1-flycastrophe-source: missing recipe: $RECIPE_FILE" >&2
    exit 1
fi
if [[ ! -f "$ARCHIVE_TOOL" ]]; then
    echo "mlp1-flycastrophe-source: missing archive tool: $ARCHIVE_TOOL" >&2
    exit 1
fi
if [[ ! -f "$FLYCASTROPHE_LOCK_FILE" ]]; then
    echo "mlp1-flycastrophe-source: missing lock file: $FLYCASTROPHE_LOCK_FILE" >&2
    exit 1
fi

OUT_PATH="$(python3 -I -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$OUT_ARG")"
OUT_DIR="$(dirname "$OUT_PATH")"

# Reuse the recipe's profile verification and sha256 helpers unchanged.
# shellcheck source=scripts/mlp1-flycastrophe-recipe.sh
. "$RECIPE_FILE"

# Parse and validate all required lock fields in one pass, sorting submodules
# parents before children so nested checkouts and gitlink checks run in order.
lock_meta="$(python3 -I - "$FLYCASTROPHE_LOCK_FILE" <<'PY'
import json
import pathlib
import sys

lock_path = pathlib.Path(sys.argv[1])
with lock_path.open(encoding="utf-8") as fh:
    data = json.load(fh)

def is_sha(val, length=40):
    return isinstance(val, str) and len(val) == length and all(c in "0123456789abcdef" for c in val)

def check_rel(val, label):
    if not isinstance(val, str) or not val or "\n" in val or "\t" in val:
        raise SystemExit(f"mlp1-flycastrophe-source: invalid {label}: {val!r}")
    rel = pathlib.PurePosixPath(val)
    if rel.is_absolute() or ".." in rel.parts or "." in rel.parts:
        raise SystemExit(f"mlp1-flycastrophe-source: unsafe {label}: {val!r}")
    norm = rel.as_posix()
    if norm != val.strip("/"):
        raise SystemExit(f"mlp1-flycastrophe-source: non-normalized {label}: {val!r}")
    return norm

core = data.get("core")
if not isinstance(core, dict):
    raise SystemExit("mlp1-flycastrophe-source: lock missing core section")
source_url = core.get("source_url")
source_commit = core.get("source_commit")
if not isinstance(source_url, str) or not source_url or "\n" in source_url or "\t" in source_url:
    raise SystemExit("mlp1-flycastrophe-source: invalid core.source_url")
if not is_sha(source_commit, 40):
    raise SystemExit("mlp1-flycastrophe-source: core.source_commit must be a 40-char lowercase SHA")

pgo = data.get("pgo")
if not isinstance(pgo, dict):
    raise SystemExit("mlp1-flycastrophe-source: lock missing pgo section")
profile_rel = check_rel(pgo.get("profile"), "pgo.profile")

toolchain_image = ""
tc = data.get("toolchain")
if isinstance(tc, str):
    toolchain_image = tc.strip()
elif isinstance(tc, dict):
    img = tc.get("image") or tc.get("ref") or ""
    digest = tc.get("digest") or tc.get("id") or ""
    if img and digest and digest not in img:
        toolchain_image = f"{img} ({digest})"
    else:
        toolchain_image = str(img or digest).strip()
if not toolchain_image and isinstance(data.get("build"), dict):
    bt = data["build"].get("toolchain_image")
    if isinstance(bt, str):
        toolchain_image = bt.strip()
if "\n" in toolchain_image:
    raise SystemExit("mlp1-flycastrophe-source: invalid toolchain image in lock")

sub_section = data.get("submodules")
if not isinstance(sub_section, dict) or not isinstance(sub_section.get("list"), list):
    raise SystemExit("mlp1-flycastrophe-source: lock missing submodules.list")

seen = set()
subs = []
for item in sub_section["list"]:
    if not isinstance(item, dict):
        raise SystemExit("mlp1-flycastrophe-source: invalid submodule entry")
    path = check_rel(item.get("path"), "submodule path")
    url = item.get("url")
    commit = item.get("commit")
    if path in seen:
        raise SystemExit(f"mlp1-flycastrophe-source: duplicate submodule path: {path}")
    if not isinstance(url, str) or not url or "\n" in url or "\t" in url:
        raise SystemExit(f"mlp1-flycastrophe-source: invalid url for submodule {path}")
    if not is_sha(commit, 40):
        raise SystemExit(f"mlp1-flycastrophe-source: invalid commit for submodule {path}")
    seen.add(path)
    subs.append((path, url, commit))

subs.sort(key=lambda row: (row[0].count("/"), row[0]))

print(source_url)
print(source_commit)
print(profile_rel)
print(f"TOOLCHAIN={toolchain_image}")
for path, url, commit in subs:
    print(f"{path}\t{url}\t{commit}")
PY
)"

sub_paths=()
sub_urls=()
sub_commits=()
sub_count=0
{
    IFS= read -r source_url
    IFS= read -r source_commit
    IFS= read -r profile_rel
    IFS= read -r toolchain_line
    toolchain_image="${toolchain_line#TOOLCHAIN=}"
    while IFS=$'\t' read -r sub_path sub_url sub_commit; do
        if [[ -n "$sub_path" ]]; then
            sub_paths+=("$sub_path")
            sub_urls+=("$sub_url")
            sub_commits+=("$sub_commit")
            sub_count=$((sub_count + 1))
        fi
    done
    true
} <<<"$lock_meta"

# Verify the locked PGO profile before touching git or the cache.
flycastrophe_check_profile "$FLYCASTROPHE_LOCK_FILE" "$REPO_ROOT"
profile_path="$REPO_ROOT/$profile_rel"

ensure_checkout() {
    local dir="$1"
    local url="$2"
    local commit="$3"
    local head status

    if [[ -e "$dir/.git" ]]; then
        head="$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)"
        if [[ "$head" != "$commit" ]]; then
            echo "mlp1-flycastrophe-source: cached checkout $dir is at ${head:-unknown}, lock expects $commit" >&2
            return 1
        fi
        status="$(git -C "$dir" status --porcelain 2>/dev/null)" || {
            echo "mlp1-flycastrophe-source: cannot inspect cached checkout $dir" >&2
            return 1
        }
        if [[ -n "$status" ]]; then
            echo "mlp1-flycastrophe-source: cached checkout $dir is dirty" >&2
            return 1
        fi
        return 0
    fi

    # Never delete anything outside the script's temporary folders.
    if [[ -e "$dir" ]]; then
        if [[ ! -d "$dir" ]] || [[ -n "$(ls -A "$dir")" ]]; then
            echo "mlp1-flycastrophe-source: refusing to overwrite non-empty path $dir" >&2
            return 1
        fi
    fi

    mkdir -p "$dir"
    git init -q "$dir"
    git -C "$dir" fetch -q --no-tags --depth 1 "$url" "$commit"
    git -C "$dir" -c advice.detachedHead=false checkout -q --detach FETCH_HEAD

    head="$(git -C "$dir" rev-parse HEAD)"
    if [[ "$head" != "$commit" ]]; then
        echo "mlp1-flycastrophe-source: checked out $head in $dir, lock expects $commit" >&2
        return 1
    fi
}

check_gitlink() {
    local parent_dir="$1"
    local parent_commit="$2"
    local rel_path="$3"
    local expected_commit="$4"
    local full_path="$5"
    local tree_entry mode obj_type obj_sha

    tree_entry="$(git -C "$parent_dir" ls-tree "$parent_commit" -- "$rel_path")"
    if [[ -z "$tree_entry" ]]; then
        echo "mlp1-flycastrophe-source: $parent_commit has no gitlink at $rel_path (for $full_path)" >&2
        return 1
    fi
    read -r mode obj_type obj_sha _ <<<"$tree_entry"
    if [[ "$mode" != "160000" || "$obj_type" != "commit" ]]; then
        echo "mlp1-flycastrophe-source: $rel_path in $parent_commit is $mode $obj_type, expected gitlink 160000 commit" >&2
        return 1
    fi
    if [[ "$obj_sha" != "$expected_commit" ]]; then
        echo "mlp1-flycastrophe-source: gitlink $full_path is $obj_sha, lock says $expected_commit" >&2
        return 1
    fi
}

ensure_checkout "$CACHE_DIR" "$source_url" "$source_commit"

i=0
while (( i < sub_count )); do
    sub_path="${sub_paths[$i]}"
    sub_url="${sub_urls[$i]}"
    sub_commit="${sub_commits[$i]}"

    parent_dir="$CACHE_DIR"
    parent_commit="$source_commit"
    rel_path="$sub_path"
    best_len=0
    j=0
    while (( j < i )); do
        cand_path="${sub_paths[$j]}"
        if [[ "$sub_path" == "$cand_path/"* ]] && (( ${#cand_path} > best_len )); then
            best_len="${#cand_path}"
            parent_dir="$CACHE_DIR/$cand_path"
            parent_commit="${sub_commits[$j]}"
            rel_path="${sub_path#"$cand_path"/}"
        fi
        j=$((j + 1))
    done

    check_gitlink "$parent_dir" "$parent_commit" "$rel_path" "$sub_commit" "$sub_path"
    ensure_checkout "$CACHE_DIR/$sub_path" "$sub_url" "$sub_commit"
    i=$((i + 1))
done

epoch="$(git -C "$CACHE_DIR" show -s --format=%ct "$source_commit")"
if [[ ! "$epoch" =~ ^[0-9]+$ ]]; then
    echo "mlp1-flycastrophe-source: could not read committer date for $source_commit" >&2
    exit 1
fi

work_tmp="$(mktemp -d)"
out_tmp_dir=""
cleanup() {
    rm -rf "$work_tmp"
    if [[ -n "$out_tmp_dir" ]]; then
        rm -rf "$out_tmp_dir"
    fi
}
trap cleanup EXIT

{
    echo "Flycastrophe corresponding source for Leaf on xylem (MLP1 / AArch64)."
    echo ""
    echo "License: GPL-2.0-only"
    echo "Source repository: $source_url"
    echo "Source commit: $source_commit"
    if [[ -n "$toolchain_image" ]]; then
        echo "Toolchain image: $toolchain_image"
    else
        echo "Toolchain image: not recorded in config/mlp1-flycastrophe.lock.json (Cores-spruce defaults to ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local)."
    fi
    echo ""
    echo "Archive layout:"
    echo "  flycastrophe/  Pinned Flycastrophe source tree and required submodules."
    echo "  build/         Lock file, Cores-spruce recipe, and PGO profile archive."
    echo ""
    echo "How to build in Cores-spruce:"
    echo "  ./build-mlp1.sh flycastrophe"
} >"$work_tmp/README.txt"

# Each git work tree contributes only its own files (make-archive.py uses
# git ls-files, which does not descend into nested submodule work trees).
members=(
    --member "flycastrophe=$CACHE_DIR"
)
i=0
while (( i < sub_count )); do
    sub_path="${sub_paths[$i]}"
    members+=(--member "flycastrophe/$sub_path=$CACHE_DIR/$sub_path")
    i=$((i + 1))
done
members+=(
    --member "build/$(basename "$FLYCASTROPHE_LOCK_FILE")=$FLYCASTROPHE_LOCK_FILE"
    --member "build/$(basename "$RECIPE_FILE")=$RECIPE_FILE"
    --member "build/$(basename "$profile_rel")=$profile_path"
    --member "build/README.txt=$work_tmp/README.txt"
)

mkdir -p "$OUT_DIR"
out_tmp_dir="$(mktemp -d "$OUT_DIR/.mlp1-flycastrophe-source.XXXXXX")"
tmp_archive="$out_tmp_dir/$(basename "$OUT_PATH")"

python3 "$ARCHIVE_TOOL" tar \
    --epoch "$epoch" \
    --out "$tmp_archive" \
    "${members[@]}"

mv -f "$tmp_archive" "$OUT_PATH"
archive_sha="$(flycastrophe_sha256 "$OUT_PATH")"
printf '%s  %s\n' "$archive_sha" "$OUT_PATH"
