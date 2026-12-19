#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_TOOLCHAIN_REPO=""
if [[ -d "$REPO_ROOT/../xylem-toolchain" ]]; then
    DEFAULT_TOOLCHAIN_REPO="$(cd "$REPO_ROOT/../xylem-toolchain" && pwd)"
fi
# A Git worktree's sibling directory is not necessarily the umbrella workspace.
if [[ -z "$DEFAULT_TOOLCHAIN_REPO" ]]; then
    common_dir="$(git -C "$REPO_ROOT" rev-parse --git-common-dir 2>/dev/null || true)"
    if [[ -n "$common_dir" && -d "$common_dir/../../xylem-toolchain" ]]; then
        DEFAULT_TOOLCHAIN_REPO="$(cd "$common_dir/../../xylem-toolchain" && pwd)"
    fi
fi
DEFAULT_SPRUCE_OS_DIR=""
if [[ -d "$REPO_ROOT/../spruceOS" ]]; then
    DEFAULT_SPRUCE_OS_DIR="$(cd "$REPO_ROOT/../spruceOS" && pwd)"
fi

TOOLCHAIN_IMAGE="${TOOLCHAIN_IMAGE:-ghcr.io/utility-muffin-research-kitchen/xylem-toolchain:local}"
TOOLCHAIN_REPO="${TOOLCHAIN_REPO:-$DEFAULT_TOOLCHAIN_REPO}"
SPRUCE_OS_DIR="${SPRUCE_OS_DIR:-$DEFAULT_SPRUCE_OS_DIR}"
CORES_WORKDIR="${CORES_WORKDIR:-$REPO_ROOT/workdir}"
LIBRETRO_SUPER_SRC_DIR="${LIBRETRO_SUPER_SRC_DIR:-$CORES_WORKDIR/src/libretro-super}"
LIBRETRO_SUPER_URL="${LIBRETRO_SUPER_URL:-https://github.com/libretro/libretro-super.git}"
LIBRETRO_SUPER_REF="${LIBRETRO_SUPER_REF:-b344383eb04aae786d8a9565fe2a61d940a574c0}"
OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/output/mlp1}"
if [[ "${IN_MLP1_CONTAINER:-0}" != "1" ]]; then
    OUTPUT_DIR="$(python3 -c 'import os,sys; print(os.path.abspath(sys.argv[1]))' "$OUTPUT_DIR")"
fi
CORES_OUTPUT_DIR="${CORES_OUTPUT_DIR:-$OUTPUT_DIR/cores}"
INFO_OUTPUT_DIR="${INFO_OUTPUT_DIR:-$OUTPUT_DIR/info}"
REPORT_PATH_EXPLICIT="${REPORT_PATH+1}"
REPORT_JSON_PATH_EXPLICIT="${REPORT_JSON_PATH+1}"
REPORT_PATH="${REPORT_PATH:-$OUTPUT_DIR/build-report.txt}"
REPORT_JSON_PATH="${REPORT_JSON_PATH:-${REPORT_PATH%.txt}.json}"
CORE_INFO_PROBE_PATH="${CORE_INFO_PROBE_PATH:-$OUTPUT_DIR/tools/mlp1-core-info-probe}"
CORE_INFO_PROBE_LIBRARY_DIR="${CORE_INFO_PROBE_LIBRARY_DIR:-$OUTPUT_DIR/tools/lib}"
MLP1_CORE_LOCK="${MLP1_CORE_LOCK:-$REPO_ROOT/config/mlp1-core-lock.json}"
MLP1_CORE_CACHE="${MLP1_CORE_CACHE:-$OUTPUT_DIR/core-cache.json}"
MLP1_CORE_CACHE_TOOL="${MLP1_CORE_CACHE_TOOL:-$REPO_ROOT/scripts/mlp1-core-cache.py}"
MLP1_PROFILE_TOOL="${MLP1_PROFILE_TOOL:-$REPO_ROOT/scripts/mlp1-flycast-fast-umrk-profile.py}"
MLP1_TOOLCHAIN_ID="${MLP1_TOOLCHAIN_ID:-}"
FORCE_REBUILD_CORES="${FORCE_REBUILD_CORES:-0}"
MLP1_CACHE_ONLY="${MLP1_CACHE_ONLY:-0}"
JOBS="${JOBS:-}"
MLP1_BUILD_PROFILE="${MLP1_BUILD_PROFILE:-release}"

# shellcheck source=scripts/mlp1-flycast-fast-umrk-recipe.sh
. "$REPO_ROOT/scripts/mlp1-flycast-fast-umrk-recipe.sh"
STOCK_PARITY_CORES=(
    mednafen_ngp
    mednafen_pce_fast
    mednafen_wswan
    dosbox_pure
    easyrpg
    fake08
    fbalpha2012
    fbneo
    fceumm
    flycast
    flycast_fast_umrk
    gambatte
    genesis_plus_gx
    gw
    handy
    mame2003_plus
    mame2010
    mame
    mgba
    gpsp
    mupen64plus_next
    np2kai
    pcsx_rearmed
    picodrive
    pokemini
    prosystem
    puae
    puae2021
    snes9x
    stella2014
    swanstation
    yabasanshiro
)

# These core ids have a local dedicated build lane. They are buildable when
# requested through the Spruce inventory, but must not be treated as generic
# libretro-super builds.
MLP1_CUSTOM_SPRUCE_CORES=(
    fake08
    gpsp
    mgba
)

SPRUCE_INSTALLED_CORES_FALLBACK=(
    2048
    81
    a5200
    ardens
    arduous
    atari800
    bk
    bluemsx
    cap32
    chailove
    chimerasnes
    crocods
    daphne
    dosbox_pure
    easyrpg
    ecwolf
    fake08
    fbalpha2012
    fbneo
    fceumm
    ffmpeg
    flycast
    fmsx
    freechaf
    freeintv
    frodo
    fuse
    gambatte
    gearboy
    gearcoleco
    gearsystem
    genesis_plus_gx
    genesis_plus_gx_wide
    gme
    gpsp
    gw
    handy
    hatari
    km_duckswanstation_xtreme_amped
    km_flycast_xtreme
    km_ludicrousn64_2k22_xtreme_amped
    km_parallel_n64_xtreme_amped_turbo
    libgametank
    lowresnx
    lutro
    mame2003_plus
    mednafen_lynx
    mednafen_ngp
    mednafen_pce_fast
    mednafen_pcfx
    mednafen_supafaust
    mednafen_supergrafx
    mednafen_vb
    mednafen_wswan
    mgba
    mkxp-z
    mu
    mupen64plus
    mupen64plus_next
    neocd
    nestopia
    np2kai
    numero
    o2em
    opera
    parallel_n64
    pcsx_rearmed
    picodrive
    pokemini
    potator
    prboom
    prosystem
    puae
    puae2021
    puzzlescript
    px68k
    quasi88
    quicknes
    race
    reminiscence
    retro8
    sameduck
    scummvm
    snes9x
    snes9x2002
    snes9x2005
    snes9x2005_plus
    snes9x2010
    squirreljme
    stella2014
    swanstation
    tgbdual
    theodore
    tic80
    tyrquake
    uae4arm
    uw8
    uzem
    vecx
    vemulator
    vice_x64
    vice_xvic
    x1
    yabasanshiro
    yabasanshiro_a133p
    yabasanshiro_smartpros
)

SPRUCE_LIBRETRO_SUPER_CORES=(
    2048
    81
    a5200
    ardens
    arduous
    atari800
    bk
    bluemsx
    cap32
    chailove
    chimerasnes
    crocods
    daphne
    dosbox_pure
    easyrpg
    ecwolf
    fbalpha2012
    fbneo
    fceumm
    ffmpeg
    flycast
    fmsx
    freechaf
    freeintv
    frodo
    fuse
    gambatte
    gearboy
    gearcoleco
    gearsystem
    genesis_plus_gx
    genesis_plus_gx_wide
    gme
    gw
    handy
    hatari
    lowresnx
    lutro
    mame2003_plus
    mednafen_lynx
    mednafen_ngp
    mednafen_pce_fast
    mednafen_pcfx
    mednafen_supafaust
    mednafen_supergrafx
    mednafen_vb
    mednafen_wswan
    mu
    mupen64plus_next
    neocd
    nestopia
    np2kai
    numero
    o2em
    opera
    parallel_n64
    pcsx_rearmed
    picodrive
    pokemini
    potator
    prboom
    prosystem
    puae
    puae2021
    puzzlescript
    px68k
    quasi88
    quicknes
    race
    reminiscence
    retro8
    sameduck
    snes9x
    snes9x2002
    snes9x2005
    snes9x2005_plus
    snes9x2010
    squirreljme
    stella2014
    swanstation
    tgbdual
    theodore
    tic80
    tyrquake
    uae4arm
    uw8
    uzem
    vecx
    vemulator
    vice_x64
    vice_xvic
    x1
    yabasanshiro
)

usage() {
    cat <<EOF
Usage:
  ./build-mlp1.sh [core ...]
  ./build-mlp1.sh --stock-parity
  MLP1_CACHE_ONLY=1 ./build-mlp1.sh --stock-parity
  ./build-mlp1.sh --check-stock-parity-cache
  ./build-mlp1.sh --adopt-stock-parity-cache --reference-zip ZIP --reference-sha256 SHA256
  ./build-mlp1.sh --flycast-fast-umrk-profile-gen
  ./build-mlp1.sh --spruce-all
  ./build-mlp1.sh --spruce-buildable
  ./build-mlp1.sh --list-stock-parity
  ./build-mlp1.sh --list-spruce-installed
  ./build-mlp1.sh --list-spruce-buildable
  ./build-mlp1.sh --list-spruce-deferred

Default with no core arguments builds genesis_plus_gx for the first MLP1 slice.
MLP1_CACHE_ONLY checks all stock-parity cache entries before running a container,
then writes a reused-only report without fetching sources or changing the cache.
Outputs:
  $CORES_OUTPUT_DIR
  $INFO_OUTPUT_DIR
  $REPORT_PATH
  $REPORT_JSON_PATH
  $MLP1_CORE_CACHE
  $CORE_INFO_PROBE_PATH
  $CORE_INFO_PROBE_LIBRARY_DIR

--flycast-fast-umrk-profile-gen is a maintainer-only PGO generation build. It
stages an instrumented flycast_fast_umrk core under
  $OUTPUT_DIR/profile-gen/
for device training. It reads and writes no core cache entry and never touches
the canonical build report, so a training run cannot ship an instrumented core.
EOF
}

print_array() {
    printf '%s\n' "$@"
}

array_contains() {
    local needle="$1"
    shift
    local item
    for item in "$@"; do
        if [[ "$item" == "$needle" ]]; then
            return 0
        fi
    done
    return 1
}

spruce_installed_cores() {
    if [[ -z "$SPRUCE_OS_DIR" ]]; then
        print_array "${SPRUCE_INSTALLED_CORES_FALLBACK[@]}"
        return
    fi

    local retroarch_dir="$SPRUCE_OS_DIR/RetroArch/.retroarch"
    local core_dirs=()

    if [[ -d "$retroarch_dir/cores" ]]; then
        core_dirs+=("$retroarch_dir/cores")
    fi
    if [[ -d "$retroarch_dir/cores64" ]]; then
        core_dirs+=("$retroarch_dir/cores64")
    fi

    if [[ ${#core_dirs[@]} -gt 0 ]]; then
        find "${core_dirs[@]}" -maxdepth 1 -type f -name '*_libretro.so' -print \
            | sed 's#.*/##; s/_libretro\.so$//' \
            | sort -u
        return
    fi

    print_array "${SPRUCE_INSTALLED_CORES_FALLBACK[@]}"
}

spruce_buildable_cores() {
    local core
    while IFS= read -r core; do
        if array_contains "$core" "${SPRUCE_LIBRETRO_SUPER_CORES[@]}" \
            || array_contains "$core" "${MLP1_CUSTOM_SPRUCE_CORES[@]}"; then
            printf '%s\n' "$core"
        fi
    done < <(spruce_installed_cores)
}

spruce_deferred_reason() {
    case "$1" in
        km_duckswanstation_xtreme_amped|km_parallel_n64_xtreme_amped_turbo|libgametank)
            printf 'custom Cores-spruce workflow exists, MLP1 local builder not ported yet'
            ;;
        *)
            printf 'no generic libretro-super build lane in Cores-spruce'
            ;;
    esac
}

spruce_deferred_cores() {
    local core
    while IFS= read -r core; do
        if ! array_contains "$core" "${SPRUCE_LIBRETRO_SUPER_CORES[@]}" \
            && ! array_contains "$core" "${MLP1_CUSTOM_SPRUCE_CORES[@]}"; then
            printf '%s\n' "$core"
        fi
    done < <(spruce_installed_cores)
}

print_spruce_deferred_report() {
    local core
    while IFS= read -r core; do
        printf '%s\t%s\n' "$core" "$(spruce_deferred_reason "$core")"
    done < <(spruce_deferred_cores)
}

for arg in "$@"; do
    case "$arg" in
        --list-stock-parity)
            print_array "${STOCK_PARITY_CORES[@]}"
            exit 0
            ;;
        --list-spruce-installed|--list-spruce-all)
            spruce_installed_cores
            exit 0
            ;;
        --list-spruce-buildable)
            spruce_buildable_cores
            exit 0
            ;;
        --list-spruce-deferred)
            print_spruce_deferred_report
            exit 0
            ;;
    esac
done

load_host_build_context() {
    if [[ -f "$TOOLCHAIN_REPO/flags/umrk-build-flags.env" ]]; then
        # shellcheck source=/dev/null
        . "$TOOLCHAIN_REPO/flags/umrk-build-flags.env"
    elif [[ -f "$TOOLCHAIN_REPO/flags/mlp1-build-flags.env" ]]; then
        # shellcheck source=/dev/null
        . "$TOOLCHAIN_REPO/flags/mlp1-build-flags.env"
    else
        UMRK_MLP1_TARGET_SOC="rk3566"
        UMRK_MLP1_TARGET_CPU="cortex-a55"
        UMRK_MLP1_BUILD_PROFILE="$MLP1_BUILD_PROFILE"
        UMRK_MLP1_PROFILE_CFLAGS="-O2 -mcpu=cortex-a55 -mtune=cortex-a55 -ffunction-sections -fdata-sections -DNDEBUG"
        UMRK_MLP1_PROFILE_CXXFLAGS="-O2 -mcpu=cortex-a55 -mtune=cortex-a55 -ffunction-sections -fdata-sections -DNDEBUG"
        UMRK_MLP1_PROFILE_LDFLAGS="-Wl,--gc-sections"
    fi
}

set_cache_args() {
    CACHE_ARGS=(
        --lock "$MLP1_CORE_LOCK"
        --cache "$MLP1_CORE_CACHE"
        --cores-dir "$CORES_OUTPUT_DIR"
        --info-dir "$INFO_OUTPUT_DIR"
        --patch-dir "$REPO_ROOT/patches/mlp1"
        --profile-dir "$REPO_ROOT/profiles/mlp1"
        --info-source-dir "$FLYCAST_FAST_UMRK_INFO_DIR"
        --recipe-root "$REPO_ROOT"
        --libretro-super-url "$LIBRETRO_SUPER_URL"
        --libretro-super-commit "$LIBRETRO_SUPER_REF"
        --toolchain-id "$MLP1_TOOLCHAIN_ID"
        --target-soc "$UMRK_MLP1_TARGET_SOC"
        --target-cpu "$UMRK_MLP1_TARGET_CPU"
        --build-profile "${UMRK_MLP1_BUILD_PROFILE:-$MLP1_BUILD_PROFILE}"
        "--cflags=$UMRK_MLP1_PROFILE_CFLAGS"
        "--cxxflags=$UMRK_MLP1_PROFILE_CXXFLAGS"
        "--ldflags=$UMRK_MLP1_PROFILE_LDFLAGS"
    )
    local core
    for core in "${STOCK_PARITY_CORES[@]}"; do
        CACHE_ARGS+=(--core "$core")
    done
}

run_host_cache_command() {
    local command="$1"
    shift
    [[ -x "$MLP1_CORE_CACHE_TOOL" ]] || {
        echo "missing MLP1 core cache tool: $MLP1_CORE_CACHE_TOOL" >&2
        exit 2
    }
    [[ -n "$TOOLCHAIN_REPO" ]] || {
        echo "TOOLCHAIN_REPO is required to resolve the MLP1 build profile" >&2
        exit 2
    }
    load_host_build_context
    MLP1_TOOLCHAIN_ID="$(docker image inspect --format '{{.Id}}' "$TOOLCHAIN_IMAGE" 2>/dev/null)" || {
        echo "missing Docker image: $TOOLCHAIN_IMAGE" >&2
        exit 2
    }
    set_cache_args
    python3 "$MLP1_CORE_CACHE_TOOL" "$command" "${CACHE_ARGS[@]}" "$@"
}

case "${1:-}" in
    --check-stock-parity-cache)
        shift
        run_host_cache_command check "$@"
        exit $?
        ;;
    --adopt-stock-parity-cache)
        shift
        run_host_cache_command adopt --report "$REPORT_JSON_PATH" "$@"
        exit $?
        ;;
esac

BUILD_ARGS=("$@")
declare -a requested_cores=()
declare -a deferred_cores=()
build_mode=explicit

set_build_mode() {
    local mode="$1"
    if [[ "$build_mode" != "explicit" && "$build_mode" != "$mode" ]]; then
        echo "build modes cannot be combined." >&2
        exit 1
    fi
    build_mode="$mode"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --help|-h)
            usage
            exit 0
            ;;
        --stock-parity)
            set_build_mode stock-parity
            ;;
        --flycast-fast-umrk-profile-gen)
            set_build_mode flycast-profile-gen
            ;;
        --spruce-all|--spruce-installed)
            set_build_mode spruce-all
            ;;
        --spruce-buildable)
            set_build_mode spruce-buildable
            ;;
        --list-stock-parity|--list-spruce-installed|--list-spruce-all|--list-spruce-buildable|--list-spruce-deferred)
            case "$1" in
                --list-stock-parity)
                    print_array "${STOCK_PARITY_CORES[@]}"
                    ;;
                --list-spruce-installed|--list-spruce-all)
                    spruce_installed_cores
                    ;;
                --list-spruce-buildable)
                    spruce_buildable_cores
                    ;;
                --list-spruce-deferred)
                    print_spruce_deferred_report
                    ;;
            esac
            exit 0
            ;;
        *)
            requested_cores+=("$1")
            ;;
    esac
    shift
done

if [[ "$build_mode" != "explicit" && ${#requested_cores[@]} -gt 0 ]]; then
    echo "$build_mode cannot be combined with explicit core names." >&2
    exit 1
fi

case "$MLP1_CACHE_ONLY" in
    0) ;;
    1)
        [[ "$build_mode" == stock-parity && "$FORCE_REBUILD_CORES" == 0 ]] || {
            echo "MLP1_CACHE_ONLY=1 requires --stock-parity and FORCE_REBUILD_CORES=0" >&2
            exit 2
        }
        ;;
    *) echo "MLP1_CACHE_ONLY must be 0 or 1" >&2; exit 2 ;;
esac

case "$build_mode" in
    stock-parity)
        requested_cores=("${STOCK_PARITY_CORES[@]}")
        ;;
    spruce-all)
        while IFS= read -r core; do
            requested_cores+=("$core")
        done < <(spruce_buildable_cores)
        while IFS= read -r core; do
            deferred_cores+=("$core")
        done < <(spruce_deferred_cores)
        ;;
    spruce-buildable)
        while IFS= read -r core; do
            requested_cores+=("$core")
        done < <(spruce_buildable_cores)
        ;;
    flycast-profile-gen)
        requested_cores=(flycast_fast_umrk)
        # A training build keeps its own artifacts, report and cache: it must
        # never overwrite the canonical report or seed a core cache entry.
        REPORT_PATH="$OUTPUT_DIR/profile-gen/flycast_fast_umrk-generation.txt"
        REPORT_JSON_PATH="$OUTPUT_DIR/profile-gen/flycast_fast_umrk-generation.json"
        ;;
    explicit)
        if [[ ${#requested_cores[@]} -eq 0 ]]; then
            requested_cores=(genesis_plus_gx)
        fi
        ;;
esac


if [[ "${IN_MLP1_CONTAINER:-0}" != "1" ]]; then
    if [[ "$MLP1_CACHE_ONLY" == 1 ]]; then
        run_host_cache_command check
    fi
    MLP1_FAST_BUILD_ACTION=""
    has_fast=0
    has_other=0
    for core in ${requested_cores[@]+"${requested_cores[@]}"}; do
        if [[ "$core" == "flycast_fast_umrk" ]]; then has_fast=1; else has_other=1; fi
    done
    if [[ "$has_fast" == "1" && "$MLP1_CACHE_ONLY" == 0 ]]; then
        fast_toolchain="$(python3 "$MLP1_PROFILE_TOOL" toolchain --profile-dir "$FLYCAST_FAST_UMRK_PROFILE_DIR")"
        IFS=$'\t' read -r fast_image fast_id <<<"$fast_toolchain"
        python3 "$MLP1_PROFILE_TOOL" check \
            --profile-dir "$FLYCAST_FAST_UMRK_PROFILE_DIR" --lock "$MLP1_CORE_LOCK" \
            --patch "$FLYCAST_FAST_UMRK_PATCH" --toolchain-id "$fast_id"
        if [[ "$has_other" == "0" ]]; then
            MLP1_BUILD_PROFILE=release
            # TOOLCHAIN_IMAGE remains the generic-core override. Fast always
            # uses its qualified image, including the training entry point.
            TOOLCHAIN_IMAGE="$fast_image"
            if ! docker image inspect "$TOOLCHAIN_IMAGE" >/dev/null 2>&1; then
                docker pull "$TOOLCHAIN_IMAGE"
            fi
            actual_id="$(docker image inspect --format '{{.Id}}' "$TOOLCHAIN_IMAGE")"
            if [[ "$actual_id" != "$fast_id" ]]; then
                echo "Fast toolchain identity mismatch: expected $fast_id, found $actual_id" >&2
                exit 1
            fi
            MLP1_TOOLCHAIN_ID="$actual_id"
        else
            # Docker stays on the host. The generic container consumes this
            # verified cache row instead of compiling Fast with another SDK.
            fast_report="$OUTPUT_DIR/fast-toolchain-report.json"
            MLP1_FAST_REUSE="$([[ "$build_mode" == stock-parity ]] && echo 1 || echo 0)" \
                REPORT_PATH="$OUTPUT_DIR/fast-toolchain-report.txt" \
                REPORT_JSON_PATH="$fast_report" \
                "$REPO_ROOT/build-mlp1.sh" flycast_fast_umrk
            MLP1_FAST_BUILD_ACTION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["cores"][0]["build_action"])' "$fast_report")"
        fi
    fi
    if [[ -z "$TOOLCHAIN_REPO" ]]; then
        echo "TOOLCHAIN_REPO is required when ../xylem-toolchain is not present." >&2
        exit 1
    fi
    if ! docker image inspect "$TOOLCHAIN_IMAGE" >/dev/null 2>&1; then
        echo "missing Docker image: $TOOLCHAIN_IMAGE" >&2
        echo "build it with: make -C $TOOLCHAIN_REPO image" >&2
        exit 1
    fi

    # Never accept a caller-supplied identity for the container being launched.
    MLP1_TOOLCHAIN_ID="$(docker image inspect --format '{{.Id}}' "$TOOLCHAIN_IMAGE")"
    container_report_path="/workspace/output/mlp1/build-report.txt"
    container_report_json_path="/workspace/output/mlp1/build-report.json"
    if [[ -z "$REPORT_PATH_EXPLICIT" && -z "$REPORT_JSON_PATH_EXPLICIT" ]]; then
        aggregate=0
        for arg in ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}; do
            case "$arg" in
                --stock-parity|--spruce-all|--spruce-installed|--spruce-buildable)
                    aggregate=1
                    ;;
            esac
        done
        if [[ "$aggregate" == "0" ]]; then
            container_report_path="/workspace/output/mlp1/targeted-build-report.txt"
            container_report_json_path="/workspace/output/mlp1/targeted-build-report.json"
        fi
    else
        # Explicit reports must stay within the mounted output directory.
        REPORT_PATH="$(python3 -c 'import os,sys; print(os.path.abspath(sys.argv[1]))' "$REPORT_PATH")"
        REPORT_JSON_PATH="$(python3 -c 'import os,sys; print(os.path.abspath(sys.argv[1]))' "$REPORT_JSON_PATH")"
        case "$REPORT_PATH" in
            "$OUTPUT_DIR"/*) container_report_path="/workspace/output/mlp1/${REPORT_PATH#"$OUTPUT_DIR"/}" ;;
            *) echo "REPORT_PATH must be under OUTPUT_DIR" >&2; exit 2 ;;
        esac
        case "$REPORT_JSON_PATH" in
            "$OUTPUT_DIR"/*) container_report_json_path="/workspace/output/mlp1/${REPORT_JSON_PATH#"$OUTPUT_DIR"/}" ;;
            *) echo "REPORT_JSON_PATH must be under OUTPUT_DIR" >&2; exit 2 ;;
        esac
    fi

    docker_args=(
        --rm
        -e IN_MLP1_CONTAINER=1
        -e LIBRETRO_SUPER_URL="${LIBRETRO_SUPER_URL:-}"
        -e LIBRETRO_SUPER_REF="${LIBRETRO_SUPER_REF:-}"
        -e CORES_WORKDIR=/workspace/workdir
        -e LIBRETRO_SUPER_SRC_DIR=/workspace/workdir/src/libretro-super
        -e OUTPUT_DIR=/workspace/output/mlp1
        -e CORES_OUTPUT_DIR=/workspace/output/mlp1/cores
        -e INFO_OUTPUT_DIR=/workspace/output/mlp1/info
        -e REPORT_PATH="$container_report_path"
        -e REPORT_JSON_PATH="$container_report_json_path"
        -e MLP1_CORE_LOCK=/workspace/config/mlp1-core-lock.json
        -e MLP1_CORE_CACHE=/workspace/output/mlp1/core-cache.json
        -e MLP1_CORE_CACHE_TOOL=/workspace/scripts/mlp1-core-cache.py
        -e MLP1_TOOLCHAIN_ID="$MLP1_TOOLCHAIN_ID"
        -e MLP1_FAST_BUILD_ACTION="${MLP1_FAST_BUILD_ACTION:-}"
        -e MLP1_FAST_REUSE="${MLP1_FAST_REUSE:-0}"
        -e FORCE_REBUILD_CORES="$FORCE_REBUILD_CORES"
        -e MLP1_CACHE_ONLY="$MLP1_CACHE_ONLY"
        -e CORE_INFO_PROBE_PATH=/workspace/output/mlp1/tools/mlp1-core-info-probe
        -e CORE_INFO_PROBE_LIBRARY_DIR=/workspace/output/mlp1/tools/lib
        -e JOBS="${JOBS:-}" -e MAME_JOBS="${MAME_JOBS:-}"
        -e MLP1_BUILD_PROFILE="$MLP1_BUILD_PROFILE"
        -v "$REPO_ROOT":/workspace
        -v "$OUTPUT_DIR":/workspace/output/mlp1
        -v "$TOOLCHAIN_REPO":/xylem-toolchain:ro
        -w /workspace
    )

    if [[ -d "$SPRUCE_OS_DIR" ]]; then
        docker_args+=(-e SPRUCE_OS_DIR=/spruceOS -v "$SPRUCE_OS_DIR":/spruceOS:ro)
    else
        docker_args+=(-e SPRUCE_OS_DIR="$SPRUCE_OS_DIR")
    fi

    mkdir -p "$OUTPUT_DIR"
    docker run "${docker_args[@]}" "$TOOLCHAIN_IMAGE" /workspace/build-mlp1.sh ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}
    exit $?
fi

JOBS="${JOBS:-$(nproc)}"

if [[ -f "${TOOLCHAIN_DIR:-/opt/xylem-toolchain}/umrk/mlp1-build-flags.env" ]]; then
    . "${TOOLCHAIN_DIR:-/opt/xylem-toolchain}/umrk/mlp1-build-flags.env"
elif [[ -f /xylem-toolchain/flags/umrk-build-flags.env ]]; then
    . /xylem-toolchain/flags/umrk-build-flags.env
elif [[ -f /xylem-toolchain/flags/mlp1-build-flags.env ]]; then
    . /xylem-toolchain/flags/mlp1-build-flags.env
else
    UMRK_MLP1_TARGET_SOC="rk3566"
    UMRK_MLP1_TARGET_CPU="cortex-a55"
    UMRK_MLP1_PROFILE_CFLAGS="-O2 -mcpu=cortex-a55 -mtune=cortex-a55 -ffunction-sections -fdata-sections -DNDEBUG"
    UMRK_MLP1_PROFILE_CXXFLAGS="-O2 -mcpu=cortex-a55 -mtune=cortex-a55 -ffunction-sections -fdata-sections -DNDEBUG"
    UMRK_MLP1_PROFILE_LDFLAGS="-Wl,--gc-sections"
fi

if [[ "$FORCE_REBUILD_CORES" != "0" && "$FORCE_REBUILD_CORES" != "1" ]]; then
    echo "FORCE_REBUILD_CORES must be 0 or 1" >&2
    exit 2
fi
set_cache_args

if [[ "$MLP1_CACHE_ONLY" == 1 ]]; then
    [[ "$LIBRETRO_SUPER_REF" =~ ^[0-9a-f]{40}$ ]] || {
        echo "cache-only report requires a pinned libretro-super commit" >&2
        exit 2
    }
    LIBRETRO_SUPER_RESOLVED_URL="$LIBRETRO_SUPER_URL"
    LIBRETRO_SUPER_RESOLVED_COMMIT="$LIBRETRO_SUPER_REF"
else
    "$REPO_ROOT/fetch-libretro-super.sh"
    LIBRETRO_SUPER_RESOLVED_URL="$(git -C "$LIBRETRO_SUPER_SRC_DIR" remote get-url origin)"
    LIBRETRO_SUPER_RESOLVED_COMMIT="$(git -C "$LIBRETRO_SUPER_SRC_DIR" rev-parse HEAD)"
fi

mkdir -p "$CORES_OUTPUT_DIR" "$INFO_OUTPUT_DIR" "$(dirname "$REPORT_PATH")"
: >"$REPORT_PATH"
mkdir -p "$(dirname "$REPORT_JSON_PATH")"

declare -a REPORT_ROWS=()
REPORT_SEP=$'\x1f'

json_escape() {
    local value="$1"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    value="${value//$'\n'/\\n}"
    value="${value//$'\r'/\\r}"
    value="${value//$'\t'/\\t}"
    printf '%s' "$value"
}

report_add_row() {
    local core="$1"
    local status="$2"
    local core_file="${3:-}"
    local info_file="${4:-}"
    local reason="${5:-}"
    local machine="${6:-}"
    local max_glibc="${7:-}"
    local tuning="${8:-}"
    local source_url="${9:-}"
    local source_commit="${10:-}"
    local build_lane="${11:-}"
    local sha256="${12:-}"
    local library_name="${13:-}"
    local build_action="${14:-}"
    local input_fingerprint="${15:-}"
    local library_name_source="${16:-}"

    REPORT_ROWS+=("$core$REPORT_SEP$status$REPORT_SEP$core_file$REPORT_SEP$info_file$REPORT_SEP$reason$REPORT_SEP$machine$REPORT_SEP$max_glibc$REPORT_SEP$tuning$REPORT_SEP$source_url$REPORT_SEP$source_commit$REPORT_SEP$build_lane$REPORT_SEP$sha256$REPORT_SEP$library_name$REPORT_SEP$build_action$REPORT_SEP$input_fingerprint$REPORT_SEP$library_name_source")
}

write_json_report() {
    local failed_count="${1:-0}"
    local deferred_count="${2:-0}"
    local status="passed"
    if [[ "$failed_count" -gt 0 || "$deferred_count" -gt 0 ]]; then
        status="failed"
    fi

    local built_count=0
    local compiled_count=0
    local reused_count=0
    local named_count=0
    local row row_status row_library_name row_build_action row_library_name_source
    for row in ${REPORT_ROWS[@]+"${REPORT_ROWS[@]}"}; do
        IFS="$REPORT_SEP" read -r _ row_status _ _ _ _ _ _ _ _ _ _ row_library_name row_build_action _ row_library_name_source <<<"$row"
        if [[ "$row_status" == "built" ]]; then
            built_count=$((built_count + 1))
            case "$row_build_action" in
                compiled)
                    compiled_count=$((compiled_count + 1))
                    ;;
                reused)
                    reused_count=$((reused_count + 1))
                    ;;
            esac
            if [[ -n "$row_library_name" && -n "$row_library_name_source" ]]; then
                named_count=$((named_count + 1))
            fi
        fi
    done
    local library_name_status="not-applicable"
    local library_name_count=0
    if [[ "$built_count" -gt 0 ]]; then
        library_name_status="pending"
        if [[ "$compiled_count" -eq 0 && "$named_count" -eq "$built_count" ]]; then
            library_name_status="complete"
            library_name_count="$named_count"
        fi
    fi

    {
        printf '{\n'
        printf '  "version": 2,\n'
        printf '  "platform": "mlp1",\n'
        printf '  "build_mode": "%s",\n' "$(json_escape "$build_mode")"
        printf '  "target_soc": "%s",\n' "$(json_escape "$UMRK_MLP1_TARGET_SOC")"
        printf '  "target_cpu": "%s",\n' "$(json_escape "$UMRK_MLP1_TARGET_CPU")"
        printf '  "build_profile": "%s",\n' "$(json_escape "$MLP1_BUILD_PROFILE")"
        printf '  "cflags": "%s",\n' "$(json_escape "$UMRK_MLP1_PROFILE_CFLAGS")"
        printf '  "cxxflags": "%s",\n' "$(json_escape "$UMRK_MLP1_PROFILE_CXXFLAGS")"
        printf '  "ldflags": "%s",\n' "$(json_escape "$UMRK_MLP1_PROFILE_LDFLAGS")"
        printf '  "libretro_super_url": "%s",\n' "$(json_escape "$LIBRETRO_SUPER_RESOLVED_URL")"
        printf '  "libretro_super_commit": "%s",\n' "$(json_escape "$LIBRETRO_SUPER_RESOLVED_COMMIT")"
        printf '  "status": "%s",\n' "$status"
        printf '  "requested_count": %d,\n' "${#requested_cores[@]}"
        printf '  "built_count": %d,\n' "$built_count"
        printf '  "compiled_count": %d,\n' "$compiled_count"
        printf '  "reused_count": %d,\n' "$reused_count"
        printf '  "cache_version": 1,\n'
        printf '  "failed_count": %d,\n' "$failed_count"
        printf '  "deferred_count": %d,\n' "$deferred_count"
        printf '  "library_name_status": "%s",\n' "$library_name_status"
        printf '  "library_name_count": %d,\n' "$library_name_count"
        printf '  "output_dir": "%s",\n' "$(json_escape "$OUTPUT_DIR")"
        printf '  "cores_output_dir": "%s",\n' "$(json_escape "$CORES_OUTPUT_DIR")"
        printf '  "info_output_dir": "%s",\n' "$(json_escape "$INFO_OUTPUT_DIR")"
        printf '  "text_report": "%s",\n' "$(json_escape "$REPORT_PATH")"
        printf '  "cores": [\n'
        local index=0
        for row in ${REPORT_ROWS[@]+"${REPORT_ROWS[@]}"}; do
            IFS="$REPORT_SEP" read -r core row_status core_file info_file reason machine max_glibc tuning source_url source_commit build_lane sha256 library_name build_action input_fingerprint library_name_source <<<"$row"
            if [[ "$library_name_status" != "complete" ]]; then
                library_name=""
                library_name_source=""
            fi
            if [[ "$index" -gt 0 ]]; then
                printf ',\n'
            fi
            printf '    {\n'
            printf '      "core": "%s",\n' "$(json_escape "$core")"
            printf '      "status": "%s",\n' "$(json_escape "$row_status")"
            printf '      "core_file": "%s",\n' "$(json_escape "$core_file")"
            printf '      "info_file": "%s",\n' "$(json_escape "$info_file")"
            printf '      "reason": "%s",\n' "$(json_escape "$reason")"
            printf '      "machine": "%s",\n' "$(json_escape "$machine")"
            printf '      "max_glibc": "%s",\n' "$(json_escape "$max_glibc")"
            printf '      "tuning": "%s",\n' "$(json_escape "$tuning")"
            printf '      "source_url": "%s",\n' "$(json_escape "$source_url")"
            printf '      "source_commit": "%s",\n' "$(json_escape "$source_commit")"
            printf '      "build_lane": "%s",\n' "$(json_escape "$build_lane")"
            printf '      "sha256": "%s",\n' "$(json_escape "$sha256")"
            printf '      "library_name": "%s",\n' "$(json_escape "$library_name")"
            printf '      "library_name_source": "%s",\n' "$(json_escape "$library_name_source")"
            printf '      "build_action": "%s",\n' "$(json_escape "$build_action")"
            printf '      "input_fingerprint": "%s"\n' "$(json_escape "$input_fingerprint")"
            printf '    }'
            index=$((index + 1))
        done
        printf '\n'
        printf '  ]\n'
        printf '}\n'
    } >"$REPORT_JSON_PATH"
}

echo "MLP1 core build"
echo "libretro-super: $LIBRETRO_SUPER_SRC_DIR"
echo "output:          $OUTPUT_DIR"
echo "json report:     $REPORT_JSON_PATH"
echo "core info probe: $CORE_INFO_PROBE_PATH"
echo "jobs:            $JOBS"
if [[ "$build_mode" == spruce-* ]]; then
    echo "spruceOS:        $SPRUCE_OS_DIR"
    echo "requested:       ${#requested_cores[@]}"
    echo "deferred:        ${#deferred_cores[@]}"
fi
echo

for core in ${deferred_cores[@]+"${deferred_cores[@]}"}; do
    reason="$(spruce_deferred_reason "$core")"
    printf 'deferred %s %s\n' "$core" "$reason" >>"$REPORT_PATH"
    report_add_row "$core" "deferred" "" "" "$reason" "" "" "not-built"
done

core_machine() {
    local core_path="$1"
    local readelf_bin="${READELF:-aarch64-buildroot-linux-gnu-readelf}"
    "$readelf_bin" -h "$core_path" | awk -F: '/Machine:/ {gsub(/^[ \t]+/, "", $2); print $2; exit}'
}

core_max_glibc() {
    local core_path="$1"
    local readelf_bin="${READELF:-aarch64-buildroot-linux-gnu-readelf}"
    "$readelf_bin" --version-info "$core_path" 2>/dev/null | awk '
        match($0, /GLIBC_[0-9]+\.[0-9]+/) {
            v = substr($0, RSTART + 6, RLENGTH - 6);
            print v;
        }' | sort -V | tail -n 1
}

core_sha256() {
    local core_path="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$core_path" | awk '{print $1}'
    else
        shasum -a 256 "$core_path" | awk '{print $1}'
    fi
}

verify_core() {
    local core_path="$1"
    local machine max_glibc newest

    machine="$(core_machine "$core_path")"
    if [[ "$machine" != *"AArch64"* ]]; then
        echo "unexpected core machine for $core_path: ${machine:-missing}" >&2
        return 1
    fi

    max_glibc="$(core_max_glibc "$core_path")"

    if [[ -n "${max_glibc:-}" ]]; then
        newest="$(printf '%s\n%s\n' "$max_glibc" "2.42" | sort -V | tail -n 1)"
        if [[ "$newest" != "2.42" ]]; then
            echo "core requires GLIBC_$max_glibc, newer than target GLIBC_2.42: $core_path" >&2
            return 1
        fi
    fi
}

build_core_info_probe() {
    local cc="${CC:-${CROSS_TRIPLE:-aarch64-buildroot-linux-gnu}-gcc}"
    local temp_path="$CORE_INFO_PROBE_PATH.tmp.$$"
    local -a profile_cflags=()
    local -a profile_ldflags=()

    read -r -a profile_cflags <<<"${UMRK_MLP1_PROFILE_CFLAGS:-}"
    read -r -a profile_ldflags <<<"${UMRK_MLP1_PROFILE_LDFLAGS:-}"
    mkdir -p "$(dirname "$CORE_INFO_PROBE_PATH")"
    rm -f "$temp_path"
    if ! "$cc" -std=c11 -Wall -Wextra -Werror \
        ${profile_cflags[@]+"${profile_cflags[@]}"} \
        "$REPO_ROOT/tools/mlp1-core-info-probe.c" \
        ${profile_ldflags[@]+"${profile_ldflags[@]}"} -ldl -o "$temp_path"; then
        rm -f "$temp_path"
        return 1
    fi
    if ! verify_core "$temp_path"; then
        rm -f "$temp_path"
        return 1
    fi
    mv -f "$temp_path" "$CORE_INFO_PROBE_PATH"
}

stage_core_info_probe_libraries() {
    local -a core_paths=()
    local row row_status core_file

    for row in ${REPORT_ROWS[@]+"${REPORT_ROWS[@]}"}; do
        IFS="$REPORT_SEP" read -r _ row_status core_file _ <<<"$row"
        if [[ "$row_status" == "built" ]]; then
            core_paths+=("$CORES_OUTPUT_DIR/$core_file")
        fi
    done

    if [[ ${#core_paths[@]} -eq 0 ]]; then
        mkdir -p "$CORE_INFO_PROBE_LIBRARY_DIR"
        find "$CORE_INFO_PROBE_LIBRARY_DIR" -mindepth 1 -maxdepth 1 \
            \( -type f -o -type l \) -delete
        return 0
    fi

    "$REPO_ROOT/scripts/stage-mlp1-probe-libs.sh" \
        "$CORE_INFO_PROBE_LIBRARY_DIR" "${core_paths[@]}"
}

copy_core_info() {
    local info_file="$1"
    local source_info=""

    # Repo-owned info files win: libretro-super's info directory only knows the
    # cores it builds itself and never carries flycast_fast_umrk_libretro.info.
    # easyrpg_libretro.info is libretro-super's copy plus a systemid: without
    # one, RetroArch's GET_STATUS reads a NULL system id and crashes, and
    # jawakad sends GET_STATUS on every in-game Menu tap.
    if [[ -f "$FLYCAST_FAST_UMRK_INFO_DIR/$info_file" ]]; then
        source_info="$FLYCAST_FAST_UMRK_INFO_DIR/$info_file"
    elif [[ -f "$LIBRETRO_SUPER_SRC_DIR/dist/info/$info_file" ]]; then
        source_info="$LIBRETRO_SUPER_SRC_DIR/dist/info/$info_file"
    elif [[ -n "$SPRUCE_OS_DIR" && -f "$SPRUCE_OS_DIR/RetroArch/.retroarch/info/$info_file" ]]; then
        source_info="$SPRUCE_OS_DIR/RetroArch/.retroarch/info/$info_file"
    elif [[ -n "$SPRUCE_OS_DIR" && -f "$SPRUCE_OS_DIR/RetroArch/.retroarch/cores/$info_file" ]]; then
        source_info="$SPRUCE_OS_DIR/RetroArch/.retroarch/cores/$info_file"
    else
        return 1
    fi

    if [[ "$info_file" == "puae_libretro.info" ]]; then
        if ! grep -q 'fdi|ipf' "$source_info"; then
            echo "Expected PUAE core info extension sequence fdi|ipf" >&2
            return 1
        fi
        sed 's/fdi|ipf/fdi|raw|ipf/' "$source_info" >"$INFO_OUTPUT_DIR/$info_file"
    else
        cp -f "$source_info" "$INFO_OUTPUT_DIR/$info_file"
    fi
}

stage_built_cores_since() {
    local core="$1"
    local stamp_file="$2"
    local built=0

    while IFS= read -r core_path; do
        built=1
        local core_file info_file
        core_file="$(basename "$core_path")"
        info_file="${core_file%.so}.info"
        if ! copy_core_info "$info_file"; then
            printf 'failed %s matching info file missing: %s\n' "$core" "$info_file" >>"$REPORT_PATH"
            report_add_row "$core" "failed" "$core_file" "$info_file" "matching info file missing" "" "" "${CURRENT_CORE_TUNING:-unknown}" "${CURRENT_CORE_SOURCE_URL:-}" "${CURRENT_CORE_SOURCE_COMMIT:-}" "${CURRENT_CORE_BUILD_LANE:-unknown}"
            return 1
        fi
        local machine max_glibc sha256
        machine="$(core_machine "$core_path")"
        max_glibc="$(core_max_glibc "$core_path")"
        if ! verify_core "$core_path"; then
            printf 'failed %s verifier rejected %s\n' "$core" "$core_file" >>"$REPORT_PATH"
            report_add_row "$core" "failed" "$core_file" "$info_file" "verifier rejected core" "$machine" "$max_glibc" "${CURRENT_CORE_TUNING:-unknown}" "${CURRENT_CORE_SOURCE_URL:-}" "${CURRENT_CORE_SOURCE_COMMIT:-}" "${CURRENT_CORE_BUILD_LANE:-unknown}"
            return 1
        fi
        sha256="$(core_sha256 "$core_path")"
        if [[ "$core_file" == "${core}_libretro.so" \
            && -n "${CURRENT_CORE_PREVIOUS_SHA256:-}" \
            && "$sha256" == "$CURRENT_CORE_PREVIOUS_SHA256" ]]; then
            # Legitimate for a reproducible rebuild of unchanged source, but
            # also what a lane that recycles a stale binary looks like.
            printf 'unchanged %s %s %s\n' "$core" "$core_file" "$sha256" >>"$REPORT_PATH"
            echo "note: $core staged a binary identical to the previous build: $sha256" >&2
        fi
        printf 'built %s %s\n' "$core" "$core_file" >>"$REPORT_PATH"
        report_add_row "$core" "built" "$core_file" "$info_file" "" "$machine" "$max_glibc" "${CURRENT_CORE_TUNING:-unknown}" "${CURRENT_CORE_SOURCE_URL:-}" "${CURRENT_CORE_SOURCE_COMMIT:-}" "${CURRENT_CORE_BUILD_LANE:-unknown}" "$sha256" "" "compiled" "${CURRENT_CORE_INPUT_FINGERPRINT:-}"
    done < <(find "$CORES_OUTPUT_DIR" -maxdepth 1 -type f -name '*_libretro.so' -newer "$stamp_file" | sort)

    if [[ "$built" -eq 1 ]]; then
        return 0
    fi

    printf 'failed %s no output staged\n' "$core" >>"$REPORT_PATH"
    report_add_row "$core" "failed" "" "" "no output staged" "" "" "${CURRENT_CORE_TUNING:-unknown}" "${CURRENT_CORE_SOURCE_URL:-}" "${CURRENT_CORE_SOURCE_COMMIT:-}" "${CURRENT_CORE_BUILD_LANE:-unknown}"
    return 1
}

build_fake08_core() {
    local src_dir="$CORES_WORKDIR/src/fake-08"
    prepare_locked_core fake08 || return 1

    make -C "$src_dir/platform/libretro" \
        CC="${CROSS_TRIPLE:-aarch64-buildroot-linux-gnu}-gcc" \
        CXX="${CROSS_TRIPLE:-aarch64-buildroot-linux-gnu}-g++" \
        -j"$JOBS" || return 1
    cp -f "$src_dir/platform/libretro/fake08_libretro.so" "$CORES_OUTPUT_DIR/fake08_libretro.so" || return 1
}

build_gpsp_core() {
    local src_dir="$CORES_WORKDIR/src/gpsp"
    prepare_locked_core gpsp || return 1

    (
        cd "$src_dir" || exit 1
        make clean || exit 1
        make -j"$JOBS" platform=arm64 \
            CC="$(cross_cc)" \
            CXX="$(cross_cxx)" \
            AR="$(cross_ar)" \
            RANLIB="$(cross_ranlib)" || exit 1
        cp -f gpsp_libretro.so "$CORES_OUTPUT_DIR/gpsp_libretro.so" || exit 1
    ) || return 1

}

# mGBA deleted Makefile.libretro in upstream 89404771c, so libretro-super's
# make-based rule can no longer build it. Build it through CMake, from a
# dedicated checkout that the macOS lane's patches/macos/mgba.patch never
# touches.
build_mgba_core() {
    local src_dir="$CORES_WORKDIR/src/mgba"
    local build_dir="$src_dir/build"
    local -a cmake_args=()
    prepare_locked_core mgba || return 1

    cmake_args=(
        -S "$src_dir"
        -B "$build_dir"
        -DCMAKE_BUILD_TYPE=Release
        -DBUILD_LIBRETRO=ON
        -DBUILD_QT=OFF
        -DBUILD_SDL=OFF
        -DBUILD_ROM_TEST=OFF
        -DBUILD_SUITE=OFF
        -DBUILD_PYTHON=OFF
        -DUSE_DISCORD_RPC=OFF
    )
    if [[ -n "${CMAKE_TOOLCHAIN_FILE:-}" ]]; then
        cmake_args+=("-DCMAKE_TOOLCHAIN_FILE=$CMAKE_TOOLCHAIN_FILE")
    fi

    rm -rf "$build_dir"
    CC="$(cross_cc)" CXX="$(cross_cxx)" cmake "${cmake_args[@]}" || return 1
    cmake --build "$build_dir" -j"$JOBS" || return 1
    cp -f "$build_dir/mgba_libretro.so" "$CORES_OUTPUT_DIR/mgba_libretro.so" || return 1

}

# Configure, build and install one CMake library as a static, position
# independent archive into a recipe's private prefix.
build_static_cmake_dependency() {
    local src_dir="$1"
    local build_dir="$2"
    local prefix="$3"
    shift 3
    local -a toolchain_args=()
    if [[ -n "${CMAKE_TOOLCHAIN_FILE:-}" ]]; then
        toolchain_args+=("-DCMAKE_TOOLCHAIN_FILE=$CMAKE_TOOLCHAIN_FILE")
    fi

    CC="$(cross_cc)" CXX="$(cross_cxx)" cmake \
        -S "$src_dir" \
        -B "$build_dir" \
        -DCMAKE_BUILD_TYPE=Release \
        "-DCMAKE_INSTALL_PREFIX=$prefix" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DBUILD_SHARED_LIBS=OFF \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        ${toolchain_args[@]+"${toolchain_args[@]}"} \
        "$@" || return 1
    cmake --build "$build_dir" -- -j"$JOBS" || return 1
    cmake --install "$build_dir" || return 1
}

# Stock LoongOS ships neither libinih nor fmt 10, so a core linked against the
# SDK's shared copies cannot load on the device. Its libpixman is Rockchip's
# build, which hands every composite to the RGA blitter: EasyRPG draws a map as
# thousands of small tile blits, each a synchronous RGA ioctl, and runs at about
# 9 fps. The SDK has no audio codecs at all, so without them the core plays
# only WAV and MIDI: no Ogg Vorbis, MP3 or Opus music, and the crude built-in
# resampler. All of these are built from their locked sources and linked in
# statically. liblcf, which Player otherwise clones from master at configure
# time, comes from its lock pin too.
build_easyrpg_core() {
    local src_dir="$LIBRETRO_SUPER_SRC_DIR/libretro-easyrpg"
    local deps_src="$CORES_WORKDIR/src/easyrpg-deps"
    local deps_build="$src_dir/build-deps"
    local deps_prefix="$deps_build/prefix"
    local dependency source_file
    local -a toolchain_args=()
    if [[ -n "${CMAKE_TOOLCHAIN_FILE:-}" ]]; then
        toolchain_args+=("-DCMAKE_TOOLCHAIN_FILE=$CMAKE_TOOLCHAIN_FILE")
    fi
    local cmake_args=(
        -S .
        -B build
        -DCMAKE_BUILD_TYPE=Release
        -DPLAYER_TARGET_PLATFORM=libretro
        -DBUILD_SHARED_LIBS=ON
        -DPLAYER_BUILD_LIBLCF=ON
        # The toolchain's find root leaves ${TOOLCHAIN_DIR}/lib in the
        # build-tree RPATH, a path that only exists in the container.
        -DCMAKE_SKIP_RPATH=ON
        "-Dfmt_DIR=$deps_prefix/lib/cmake/fmt"
        "-DINIH_INCLUDE_DIR=$deps_prefix/include"
        "-DINIH_LIBRARY=$deps_prefix/lib/libinih.a"
        "-DPIXMAN_INCLUDE_DIR=$deps_prefix/include/pixman-1"
        "-DPIXMAN_LIBRARY=$deps_prefix/lib/libpixman-1.a"
        "-DOgg_DIR=$deps_prefix/lib/cmake/Ogg"
        "-DVorbis_DIR=$deps_prefix/lib/cmake/Vorbis"
        "-Dmpg123_DIR=$deps_prefix/lib/cmake/mpg123"
        # Player includes <opus/opusfile.h>, which itself includes
        # <opus_multistream.h>, so the target needs both directories.
        "-DOPUSFILE_INCLUDE_DIR=$deps_prefix/include;$deps_prefix/include/opus"
        "-DOPUSFILE_LIBRARY=$deps_prefix/lib/libopusfile.a"
        "-DOGG_LIBRARY=$deps_prefix/lib/libogg.a"
        "-DOPUS_LIBRARY=$deps_prefix/lib/libopus.a"
        "-DSPEEXDSP_INCLUDE_DIR=$deps_prefix/include"
        "-DSPEEXDSP_LIBRARY=$deps_prefix/lib/libspeexdsp.a"
        "-DICU_ROOT=$deps_prefix"
        "-DICU_INCLUDE_DIR=$deps_prefix/include"
        "-DICU_I18N_LIBRARY=$deps_prefix/lib/libicui18n.a"
        "-DICU_I18N_LIBRARY_RELEASE=$deps_prefix/lib/libicui18n.a"
        "-DICU_UC_LIBRARY=$deps_prefix/lib/libicuuc.a"
        "-DICU_UC_LIBRARY_RELEASE=$deps_prefix/lib/libicuuc.a"
        "-DICU_DATA_LIBRARY=$deps_prefix/lib/libicudata.a"
        "-DICU_DATA_LIBRARY_RELEASE=$deps_prefix/lib/libicudata.a"
        ${toolchain_args[@]+"${toolchain_args[@]}"}
    )

    prepare_locked_core easyrpg || return 1
    for dependency in fmt inih liblcf pixman ogg vorbis opus opusfile mpg123 speexdsp icu; do
        prepare_locked_dependency easyrpg "$dependency" "$deps_src/$dependency" || return 1
    done

    (
        cd "$src_dir" || exit 1
        mkdir -p lib "$deps_prefix/include" "$deps_prefix/lib" || exit 1
        rm -rf lib/liblcf
        cp -R "$deps_src/liblcf" lib/liblcf || exit 1

        build_static_cmake_dependency "$deps_src/fmt" "$deps_build/fmt" "$deps_prefix" \
            -DFMT_DOC=OFF \
            -DFMT_TEST=OFF \
            -DFMT_INSTALL=ON || exit 1

        # liblcf uses only inih's C parser, which is a single file.
        "$(cross_cc)" -O2 -fPIC -c "$deps_src/inih/ini.c" -o "$deps_build/ini.o" || exit 1
        "$(cross_ar)" rcs "$deps_prefix/lib/libinih.a" "$deps_build/ini.o" || exit 1
        cp -f "$deps_src/inih/ini.h" "$deps_prefix/include/ini.h" || exit 1

        meson setup "$deps_build/pixman" "$deps_src/pixman" \
            --cross-file "${CROSS_ROOT:-${TOOLCHAIN_DIR:-/opt/xylem-toolchain}}/etc/meson/cross-compilation.conf" \
            --buildtype=release \
            --default-library=static \
            -Db_staticpic=true \
            "--prefix=$deps_prefix" \
            --libdir=lib \
            -Da64-neon=enabled \
            -Dopenmp=disabled \
            -Dgtk=disabled \
            -Dlibpng=disabled \
            -Dtests=disabled \
            -Dtimers=false || exit 1
        ninja -C "$deps_build/pixman" -j"$JOBS" install || exit 1

        # ogg 1.3.5, vorbis 1.3.7 and opus 1.4 declare cmake_minimum_required
        # below 3.5, which CMake 4+ rejects without an explicit policy floor.
        build_static_cmake_dependency "$deps_src/ogg" "$deps_build/ogg" "$deps_prefix" \
            -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
            -DINSTALL_DOCS=OFF \
            -DINSTALL_PKG_CONFIG_MODULE=OFF \
            -DBUILD_TESTING=OFF || exit 1
        # libvorbis finds Ogg through its own module, not Ogg's package config.
        build_static_cmake_dependency "$deps_src/vorbis" "$deps_build/vorbis" "$deps_prefix" \
            -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
            "-DOGG_INCLUDE_DIR=$deps_prefix/include" \
            "-DOGG_LIBRARY=$deps_prefix/lib/libogg.a" \
            -DBUILD_TESTING=OFF || exit 1
        build_static_cmake_dependency "$deps_src/opus" "$deps_build/opus" "$deps_prefix" \
            -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
            -DOPUS_BUILD_PROGRAMS=OFF \
            -DOPUS_BUILD_TESTING=OFF \
            -DOPUS_INSTALL_PKG_CONFIG_MODULE=OFF || exit 1
        # mpg123 asks CMake whether the build host has an FPU, which reads
        # /proc/cpuinfo for x86's "fpu" flag and so says no on any ARM64
        # Linux host. Without one it picks fixed-point math, which its NEON64
        # decoder refuses to build with. Every ARM64 Linux CPU has an FPU.
        local fpu_check='if(WIN32 OR (ARCH_IS_ARM64 AND APPLE))'
        if ! grep -qF "$fpu_check" "$deps_src/mpg123/ports/cmake/src/CMakeLists.txt"; then
            echo "mpg123's FPU check changed; review the ARM64 override" >&2
            exit 1
        fi
        sed -i 's/if(WIN32 OR (ARCH_IS_ARM64 AND APPLE))/if(WIN32 OR ARCH_IS_ARM64)/' \
            "$deps_src/mpg123/ports/cmake/src/CMakeLists.txt" || exit 1
        build_static_cmake_dependency "$deps_src/mpg123/ports/cmake" "$deps_build/mpg123" "$deps_prefix" \
            -DBUILD_LIBOUT123=OFF || exit 1

        # opusfile 0.12 has no CMake build. Its decoder is four C files; the
        # optional http.c (network streams) is left out.
        mkdir -p "$deps_build/opusfile" "$deps_prefix/include/opus" || exit 1
        for source_file in info internal opusfile stream; do
            "$(cross_cc)" -O2 -fPIC \
                -I"$deps_src/opusfile/include" \
                -I"$deps_prefix/include" \
                -I"$deps_prefix/include/opus" \
                -c "$deps_src/opusfile/src/$source_file.c" \
                -o "$deps_build/opusfile/$source_file.o" || exit 1
        done
        "$(cross_ar)" rcs "$deps_prefix/lib/libopusfile.a" "$deps_build"/opusfile/*.o || exit 1
        cp -f "$deps_src/opusfile/include/opusfile.h" "$deps_prefix/include/opus/opusfile.h" || exit 1

        # Player uses only speexdsp's resampler. Its autotools build generates
        # speexdsp_config_types.h; the fixed-width types make that a sed job.
        mkdir -p "$deps_prefix/include/speex" || exit 1
        cp -f "$deps_src/speexdsp/include/speex/"*.h "$deps_prefix/include/speex/" || exit 1
        sed -e 's/@INCLUDE_STDINT@/#include <stdint.h>/' \
            -e 's/@SIZE16@/int16_t/' -e 's/@USIZE16@/uint16_t/' \
            -e 's/@SIZE32@/int32_t/' -e 's/@USIZE32@/uint32_t/' \
            "$deps_src/speexdsp/include/speex/speexdsp_config_types.h.in" \
            >"$deps_prefix/include/speex/speexdsp_config_types.h" || exit 1
        "$(cross_cc)" -O2 -fPIC -DFLOATING_POINT -DUSE_NEON -DEXPORT= \
            -I"$deps_prefix/include" \
            -c "$deps_src/speexdsp/libspeexdsp/resample.c" \
            -o "$deps_build/resample.o" || exit 1
        "$(cross_ar)" rcs "$deps_prefix/lib/libspeexdsp.a" "$deps_build/resample.o" || exit 1

        # Build stripped static ICU 73.2. Prefer building native ICU tools
        # from the same pinned source with the host compiler; fall back to
        # prebuilt ICU tools from the image only when host gcc/g++ are absent
        # (the old mlp1-toolchain image had no host compiler).
        local cross_root="${CROSS_ROOT:-${TOOLCHAIN_DIR:-/opt/xylem-toolchain}}"
        local icu_cross="$deps_build/icu-cross"
        local icu_build="$deps_build/icu"
        local icu_filter="$deps_build/icu-filter.json"
        local host_cc="/usr/bin/gcc"
        local host_cxx="/usr/bin/g++"
        local icu_tool
        local -a icu_make_env=()
        local -a missing_host_compilers=()
        rm -rf "$icu_cross" "$icu_build" || exit 1
        mkdir -p "$icu_cross" "$icu_build" || exit 1
        cat >"$icu_filter" <<'EOF'
{
  "strategy": "subtractive",
  "featureFilters": {
    "ulayout": "exclude",
    "uemoji": "exclude",
    "confusables": "exclude",
    "brkitr_rules": "exclude",
    "brkitr_lstm": "exclude",
    "brkitr_adaboost": "exclude",
    "stringprep": "exclude",
    "brkitr_dictionaries": "exclude",
    "coll_ucadata": "exclude",
    "unames": "exclude",
    "misc": "exclude",
    "curr_supplemental": "exclude",
    "zone_supplemental": "exclude",
    "translit": "exclude",
    "locales_tree": "exclude",
    "curr_tree": "exclude",
    "lang_tree": "exclude",
    "region_tree": "exclude",
    "zone_tree": "exclude",
    "unit_tree": "exclude",
    "coll_tree": "exclude",
    "brkitr_tree": "exclude",
    "rbnf_tree": "exclude",
    "cnvalias": "include",
    "normalization": "include",
    "conversion_mappings": {
      "includelist": [
        "euc-jp-2007",
        "gb18030",
        "ibm-1089_P100-1995",
        "ibm-1250_P100-1995",
        "ibm-1251_P100-1995",
        "ibm-1252_P100-2000",
        "ibm-1253_P100-1995",
        "ibm-1254_P100-1995",
        "ibm-1255_P100-1995",
        "ibm-1256_P110-1997",
        "ibm-1257_P100-1995",
        "ibm-1258_P100-1997",
        "ibm-1386_P100-2001",
        "ibm-5012_P100-1999",
        "ibm-5346_P100-1998",
        "ibm-5347_P100-1998",
        "ibm-5348_P100-1997",
        "ibm-5349_P100-1998",
        "ibm-5350_P100-1998",
        "ibm-5351_P100-1998",
        "ibm-5352_P100-1998",
        "ibm-5353_P100-1998",
        "ibm-5354_P100-1998",
        "ibm-813_P100-1995",
        "ibm-874_P100-1995",
        "ibm-878_P100-1996",
        "ibm-9005_X110-2007",
        "ibm-912_P100-1995",
        "ibm-913_P100-2000",
        "ibm-914_P100-1995",
        "ibm-915_P100-1995",
        "ibm-916_P100-1995",
        "ibm-920_P100-1995",
        "ibm-921_P100-1995",
        "ibm-923_P100-1998",
        "ibm-943_P130-1999",
        "ibm-943_P15A-2003",
        "ibm-9447_P100-2002",
        "ibm-9448_X100-2005",
        "ibm-9449_P100-2002",
        "ibm-949_P110-1999",
        "ibm-949_P11A-1999",
        "ibm-950_P110-1999",
        "ibm-970_P110_P110-2006_U2",
        "iso-8859_10-1998",
        "iso-8859_11-2001",
        "iso-8859_14-1998",
        "windows-874-2000",
        "windows-936-2000",
        "windows-949-2000",
        "windows-950-2000"
      ]
    }
  }
}
EOF
        [[ -x "$host_cc" ]] || missing_host_compilers+=("$host_cc")
        [[ -x "$host_cxx" ]] || missing_host_compilers+=("$host_cxx")
        if [[ ${#missing_host_compilers[@]} -eq 0 ]]; then
            (
                cd "$icu_cross" || exit 1
                env -i \
                    PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
                    HOME="${HOME:-/tmp}" \
                    TMPDIR="${TMPDIR:-/tmp}" \
                    PYTHONUTF8=1 \
                    CC="$host_cc" \
                    CXX="$host_cxx" \
                    CFLAGS="-O2" \
                    CXXFLAGS="-O2" \
                    ICU_DATA_FILTER_FILE="$icu_filter" \
                    "$deps_src/icu/icu4c/source/configure" \
                        --disable-extras \
                        --disable-samples \
                        --disable-tests \
                        --disable-icuio \
                        --disable-layoutex \
                        --disable-dyload || exit 1
                env -i \
                    PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
                    HOME="${HOME:-/tmp}" \
                    TMPDIR="${TMPDIR:-/tmp}" \
                    PYTHONUTF8=1 \
                    make -j"$JOBS" || exit 1
            ) || exit 1
        elif [[ -x "$cross_root/bin/pkgdata" && -x "$cross_root/bin/genrb" ]] \
            && [[ -x "$cross_root/sbin/icupkg" || -x "$cross_root/bin/icupkg" ]]; then
            mkdir -p "$icu_cross/config" "$icu_cross/bin" || exit 1
            ln -sfn "$cross_root/lib" "$icu_cross/lib" || exit 1
            for icu_tool in "$cross_root/bin"/* "$cross_root/sbin"/*; do
                [[ -e "$icu_tool" ]] || continue
                ln -sfn "$icu_tool" "$icu_cross/bin/$(basename "$icu_tool")" || exit 1
            done
            cat >"$icu_cross/config/icucross.inc" <<'EOF'
CURR_FULL_DIR?=$(shell pwd | sed 's/ /\\ /g')
EOF
            cat >"$icu_cross/config/icucross.mk" <<'EOF'
CROSS_ICU_VERSION=73.2
TOOLEXEEXT=
TOOLBINDIR=$(cross_buildroot)/bin
TOOLLIBDIR=$(cross_buildroot)/lib
INVOKE=LD_LIBRARY_PATH=$(TOOLLIBDIR):$(cross_buildroot)/stubdata:$(cross_buildroot)/tools/ctestfw:$$LD_LIBRARY_PATH
PKGDATA_INVOKE=LD_LIBRARY_PATH=$(cross_buildroot)/stubdata:$(cross_buildroot)/tools/ctestfw:$(TOOLLIBDIR):$$LD_LIBRARY_PATH
EOF
            icu_make_env=(LD_LIBRARY_PATH="$cross_root/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}")
        else
            echo "easyrpg ICU cross-build requires host C/C++ compilers (missing: ${missing_host_compilers[*]}) and no prebuilt ICU tools exist in $cross_root" >&2
            exit 1
        fi
        (
            cd "$icu_build" || exit 1
            CC="$(cross_cc)" \
            CXX="$(cross_cxx)" \
            AR="$(cross_ar)" \
            RANLIB="$(cross_ranlib)" \
            CFLAGS="-O2 -fPIC" \
            CXXFLAGS="-O2 -fPIC" \
            ICU_DATA_FILTER_FILE="$icu_filter" \
            "$deps_src/icu/icu4c/source/configure" \
                --build="$(sh "$deps_src/icu/icu4c/source/config.guess")" \
                --host="$(cross_prefix)" \
                --with-cross-build="$icu_cross" \
                --prefix="$deps_prefix" \
                --enable-static \
                --disable-shared \
                --with-data-packaging=static \
                --disable-extras \
                --disable-samples \
                --disable-tests \
                --disable-icuio \
                --disable-layoutex \
                --disable-dyload \
                --disable-tools || exit 1
            env ${icu_make_env[@]+"${icu_make_env[@]}"} make -j"$JOBS" || exit 1
            env ${icu_make_env[@]+"${icu_make_env[@]}"} make install || exit 1
            if [[ ! -f "$deps_prefix/lib/libicudata.a" ]] || [[ "$(wc -c < "$deps_prefix/lib/libicudata.a")" -lt 100000 ]]; then
                echo "libicudata.a looks like stubdata instead of packaged ICU data" >&2
                exit 1
            fi
        ) || exit 1

        CC="$(cross_cc)" CXX="$(cross_cxx)" cmake "${cmake_args[@]}" || exit 1
        cmake --build build --target easyrpg_libretro --config Release -- -j"$JOBS" || exit 1

        local dynamic symbols symbol
        dynamic="$("${READELF:-$(cross_prefix)-readelf}" -d build/easyrpg_libretro.so)" || exit 1
        if grep -E 'Shared library: \[lib(inih|INIReader|fmt|pixman-1|ogg|vorbis|vorbisfile|opus|opusfile|mpg123|speexdsp|icui18n|icuuc|icudata)\.|\((RPATH|RUNPATH)\)' <<<"$dynamic" >&2; then
            echo "easyrpg_libretro.so links a shared copy of a bundled library, or carries an RPATH" >&2
            exit 1
        fi
        # Player skips a codec it cannot find without failing the configure.
        symbols="$("${NM:-$(cross_prefix)-nm}" build/easyrpg_libretro.so)" || exit 1
        for symbol in ov_open_callbacks mpg123_init op_open_callbacks speex_resampler_init; do
            if ! grep -q " [Tt] $symbol\$" <<<"$symbols"; then
                echo "easyrpg_libretro.so is missing $symbol: a bundled audio codec was not linked" >&2
                exit 1
            fi
        done
        cp -f build/easyrpg_libretro.so "$CORES_OUTPUT_DIR/easyrpg_libretro.so" || exit 1
    )
}

cross_prefix() {
    printf '%s' "${CROSS_TRIPLE:-aarch64-buildroot-linux-gnu}"
}

cross_cc() {
    printf '%s-gcc' "$(cross_prefix)"
}

cross_cxx() {
    printf '%s-g++' "$(cross_prefix)"
}

cross_ar() {
    printf '%s-ar' "$(cross_prefix)"
}

cross_ranlib() {
    printf '%s-ranlib' "$(cross_prefix)"
}

make_tool() {
    if command -v gmake >/dev/null 2>&1; then
        printf 'gmake'
    else
        printf 'make'
    fi
}

purge_stale_core_artifacts() {
    local src_dir="$1"

    if [[ -d "$src_dir" ]]; then
        find "$src_dir" -type f -name '*_libretro.so' -delete
    fi
}

core_lock_value() {
    local core="$1"
    local field="$2"
    python3 "$MLP1_CORE_CACHE_TOOL" lock-value "${CACHE_ARGS[@]}" \
        --selected-core "$core" --field "$field"
}

core_dependency_value() {
    local core="$1"
    local dependency="$2"
    local field="$3"
    python3 "$MLP1_CORE_CACHE_TOOL" lock-value "${CACHE_ARGS[@]}" \
        --selected-core "$core" --dependency "$dependency" --field "$field"
}

checkout_locked_source() {
    local source_url="$1"
    local source_commit="$2"
    local src_dir="$3"

    mkdir -p "$(dirname "$src_dir")"
    if [[ ! -d "$src_dir/.git" ]]; then
        rm -rf "$src_dir"
        git clone --no-checkout "$source_url" "$src_dir" || return 1
    fi
    git -C "$src_dir" remote set-url origin "$source_url" || return 1
    if ! git -C "$src_dir" cat-file -e "${source_commit}^{commit}" 2>/dev/null; then
        git -C "$src_dir" fetch --no-tags origin "$source_commit" || return 1
    fi
    git -C "$src_dir" -c advice.detachedHead=false checkout --detach --force "$source_commit" || return 1
    git -C "$src_dir" clean -ffdx || return 1
}

# Check out a library a dedicated recipe compiles into its core, pinned by the
# lock entry's "dependencies" the same way the core's own source is.
prepare_locked_dependency() {
    local core="$1"
    local dependency="$2"
    local src_dir="$3"
    local source_url source_commit resolved_commit
    source_url="$(core_dependency_value "$core" "$dependency" url)" || return 1
    source_commit="$(core_dependency_value "$core" "$dependency" commit)" || return 1

    checkout_locked_source "$source_url" "$source_commit" "$src_dir" || return 1
    resolved_commit="$(git -C "$src_dir" rev-parse HEAD)"
    if [[ "$resolved_commit" != "$source_commit" ]]; then
        echo "$core dependency $dependency resolved commit differs from its lock: $resolved_commit" >&2
        return 1
    fi
}

prepare_locked_core() {
    local core="$1"
    local source_url source_commit checkout src_dir resolved_commit
    source_url="$(core_lock_value "$core" url)" || return 1
    source_commit="$(core_lock_value "$core" commit)" || return 1
    checkout="$(core_lock_value "$core" checkout)" || return 1
    src_dir="$CORES_WORKDIR/src/$checkout"

    checkout_locked_source "$source_url" "$source_commit" "$src_dir" || return 1
    # Some upstream commits contain an unused gitlink without a .gitmodules
    # entry. Initialize declared dependencies, but do not invent URLs for it.
    if [[ -f "$src_dir/.gitmodules" ]]; then
        git -C "$src_dir" submodule sync --recursive || return 1
        git -C "$src_dir" submodule update --init --recursive || return 1
    fi
    resolved_commit="$(git -C "$src_dir" rev-parse HEAD)"
    if [[ "$resolved_commit" != "$source_commit" ]]; then
        echo "$core resolved commit differs from its source lock: $resolved_commit" >&2
        return 1
    fi

    CURRENT_CORE_SOURCE_URL="$source_url"
    CURRENT_CORE_SOURCE_COMMIT="$source_commit"
}

fetch_libretro_super_core() {
    local core="$1"
    prepare_locked_core "$core"
}

apply_mlp1_core_patch() {
    local core="$1"
    # Dedicated lanes keep their own checkout, so the caller can name it; the
    # generic lanes keep resolving through the libretro-super source root.
    local src_dir="${2:-$LIBRETRO_SUPER_SRC_DIR/libretro-$core}"
    local patch_file="$REPO_ROOT/patches/mlp1/$core.patch"

    if [[ ! -f "$patch_file" ]]; then
        return 0
    fi
    if [[ ! -d "$src_dir/.git" ]]; then
        echo "Expected fetched core checkout at $src_dir before applying $patch_file" >&2
        return 1
    fi
    if git -C "$src_dir" apply --reverse --ignore-space-change \
        --check "$patch_file" >/dev/null 2>&1; then
        return 0
    fi
    git -C "$src_dir" apply --ignore-space-change "$patch_file"
}

build_flycast_core() {
    local src_dir="$LIBRETRO_SUPER_SRC_DIR/libretro-flycast"

    fetch_libretro_super_core flycast unix || return 1

    rm -rf "$src_dir/build"
    (
        cd "$src_dir" || exit 1
        CC="$(cross_cc)" CXX="$(cross_cxx)" \
            cmake -S . -B build \
                -DLIBRETRO=ON \
                -DCMAKE_POSITION_INDEPENDENT_CODE=TRUE \
                -DCMAKE_BUILD_TYPE=Release \
                -DUSE_GLES=ON || exit 1
        cmake --build build --target flycast_libretro --config Release -- -j"$JOBS" || exit 1
        cp -f build/flycast_libretro.so "$CORES_OUTPUT_DIR/flycast_libretro.so" || exit 1
    )
}

build_mame_core() {
    local src_dir="$LIBRETRO_SUPER_SRC_DIR/libretro-mame"
    local make_bin
    local mame_jobs="$JOBS"
    make_bin="$(make_tool)"
    # MAME_JOBS raises the limit on a machine with the memory for it.
    if ((mame_jobs > ${MAME_JOBS:-4})); then
        mame_jobs="${MAME_JOBS:-4}"
    fi

    fetch_libretro_super_core mame unix || return 1

    (
        cd "$src_dir" || exit 1
        # MAME's makefiles and genie take the machine they run on, as uname
        # names it, for the one they build for: on an x86-64 host the ARM
        # compiler gets -m64. So uname answers here as it does on an ARM host.
        uname_dir="$(mktemp -d)" || exit 1
        trap 'rm -rf "$uname_dir"' EXIT
        cat >"$uname_dir/uname" <<'UNAME' || exit 1
#!/bin/sh
case "$1" in
-m) echo aarch64 ;;
-p) echo unknown ;;
-mps) echo "Linux aarch64 unknown" ;;
*) exec /usr/bin/uname "$@" ;;
esac
UNAME
        chmod 755 "$uname_dir/uname" || exit 1
        PATH="$uname_dir:$PATH"
        "$make_bin" -f Makefile.libretro platform=unix \
            CC="$(cross_cc)" \
            CXX="$(cross_cxx)" \
            AR="$(cross_ar)" \
            RANLIB="$(cross_ranlib)" \
            OVERRIDE_CC="$(cross_cc)" \
            OVERRIDE_CXX="$(cross_cxx)" \
            OVERRIDE_AR="$(cross_ar)" \
            clean || exit 1
        # genie writes MAME's makefiles, so it runs here, not on the device. Built
        # with the cross compiler it needs the device's glibc, which the image's
        # own system may not have. The old toolchain image has no host gcc, and a
        # glibc new enough to run the cross-built one.
        if [[ -x /usr/bin/gcc ]]; then
            "$make_bin" -C 3rdparty/genie/build/gmake.linux -f genie.make \
                CC=/usr/bin/gcc CXX=/usr/bin/gcc AR=/usr/bin/ar ARCH= || exit 1
        fi
        "$make_bin" -f Makefile.libretro platform=unix -j"$mame_jobs" \
            CC="$(cross_cc)" \
            CXX="$(cross_cxx)" \
            AR="$(cross_ar)" \
            RANLIB="$(cross_ranlib)" \
            OVERRIDE_CC="$(cross_cc)" \
            OVERRIDE_CXX="$(cross_cxx)" \
            OVERRIDE_AR="$(cross_ar)" || exit 1
        cp -f mame_libretro.so "$CORES_OUTPUT_DIR/mame_libretro.so" || exit 1
    )
}

verify_a55_compile_log() {
    local core="$1"
    local compile_log="$2"
    local compile_count mcpu_count mtune_count a53_count
    read -r compile_count mcpu_count mtune_count a53_count < <(
        awk '
            # The toolchain may invoke the compiler by absolute path
            # (${TOOLCHAIN_DIR}/bin/...), so match the basename anywhere.
            /(^|\/)aarch64-buildroot-linux-gnu-(gcc|g\+\+) / && /(^| )-c( |$)/ {
                compile++
                if (index($0, "-mcpu=cortex-a55")) mcpu++
                if (index($0, "-mtune=cortex-a55")) mtune++
                if (index($0, "-mcpu=cortex-a53") || index($0, "-mtune=cortex-a53")) a53++
            }
            END { print compile + 0, mcpu + 0, mtune + 0, a53 + 0 }
        ' "$compile_log"
    )
    if [[ "$compile_count" -eq 0 || "$mcpu_count" -ne "$compile_count" \
        || "$mtune_count" -ne "$compile_count" ]]; then
        echo "$core did not apply both Cortex-A55 flags to every captured compile command" \
            "(commands=$compile_count mcpu=$mcpu_count mtune=$mtune_count)" >&2
        return 1
    fi
    if [[ "$a53_count" -ne 0 ]]; then
        echo "$core compile commands still contain a Cortex-A53 override" >&2
        return 1
    fi
    case "$core" in
        mupen64plus_next)
            grep -Fq -- '-DEGL' "$compile_log" \
                && grep -Fq -- '-DHAVE_OPENGLES3' "$compile_log" \
                && grep -Fq -- '-DNEW_DYNAREC=4' "$compile_log" \
                && grep -Fq -- 'new_dynarec/arm64/linkage_arm64.S' "$compile_log"
            ;;
        yabasanshiro)
            grep -Fq -- '-DHAVE_OPENGLES3' "$compile_log" \
                && grep -Fq -- '-DDYNAREC_DEVMIYAX=1' "$compile_log" \
                && grep -Fq -- 'sh2_dynarec_devmiyax/dynalib_arm64.s' "$compile_log"
            ;;
        flycast_fast_umrk)
            grep -Fq -- '-DTARGET_LINUX_ARMv8' "$compile_log" \
                && grep -Fq -- '-D__NEON_OPT' "$compile_log" \
                && grep -Fq -- '-DLOW_END' "$compile_log" \
                && grep -Fq -- 'core/rec-ARM64/rec_arm64.cpp' "$compile_log"
            ;;
    esac || {
        echo "$core compile commands did not preserve its graphics/dynarec contract" >&2
        return 1
    }
}

build_mupen64plus_next_core() {
    local src_dir="$LIBRETRO_SUPER_SRC_DIR/libretro-mupen64plus_next"
    local compile_log="$OUTPUT_DIR/logs/mupen64plus_next-compile.log"
    local make_bin
    make_bin="$(make_tool)"

    fetch_libretro_super_core mupen64plus_next || return 1
    apply_mlp1_core_patch mupen64plus_next || return 1
    mkdir -p "$(dirname "$compile_log")"

    (
        cd "$src_dir" || exit 1
        "$make_bin" platform=mlp1_a55_gles3 -j"$JOBS" \
            CC="$(cross_cc)" \
            CXX="$(cross_cxx)" \
            CC_AS="$(cross_cc)" \
            AR="$(cross_ar)" \
            RANLIB="$(cross_ranlib)" \
            clean || exit 1
        "$make_bin" platform=mlp1_a55_gles3 -j"$JOBS" \
            CC="$(cross_cc)" \
            CXX="$(cross_cxx)" \
            CC_AS="$(cross_cc)" \
            AR="$(cross_ar)" \
            RANLIB="$(cross_ranlib)" 2>&1 | tee "$compile_log" || exit 1
        verify_a55_compile_log mupen64plus_next "$compile_log" || exit 1
        cp -f mupen64plus_next_libretro.so "$CORES_OUTPUT_DIR/mupen64plus_next_libretro.so" || exit 1
    ) || return 1
    CURRENT_CORE_TUNING="a55-contract"
}

build_swanstation_core() {
    local src_dir="$LIBRETRO_SUPER_SRC_DIR/libretro-swanstation"

    fetch_libretro_super_core swanstation unix || return 1
    rm -rf "$src_dir/build"
    build_libretro_super_core swanstation
}

build_yabasanshiro_core() {
    local src_dir="$LIBRETRO_SUPER_SRC_DIR/libretro-yabasanshiro/yabause/src/libretro"
    local compile_log="$OUTPUT_DIR/logs/yabasanshiro-compile.log"
    local make_bin
    make_bin="$(make_tool)"

    fetch_libretro_super_core yabasanshiro || return 1
    apply_mlp1_core_patch yabasanshiro || return 1
    mkdir -p "$(dirname "$compile_log")"

    (
        cd "$src_dir" || exit 1
        "$make_bin" platform=mlp1_a55_gles3 -j"$JOBS" \
            CC="$(cross_cc)" \
            CXX="$(cross_cxx)" \
            AR="$(cross_ar)" \
            RANLIB="$(cross_ranlib)" \
            clean || exit 1
        "$make_bin" platform=mlp1_a55_gles3 -j"$JOBS" \
            CC="$(cross_cc)" \
            CXX="$(cross_cxx)" \
            AR="$(cross_ar)" \
            RANLIB="$(cross_ranlib)" 2>&1 | tee "$compile_log" || exit 1
        verify_a55_compile_log yabasanshiro "$compile_log" || exit 1
        cp -f yabasanshiro_libretro.so "$CORES_OUTPUT_DIR/yabasanshiro_libretro.so" || exit 1
    ) || return 1
    CURRENT_CORE_TUNING="a55-contract"
}

build_libretro_super_core() {
    local core="$1"

    fetch_libretro_super_core "$core" unix || return 1
    apply_mlp1_core_patch "$core" || return 1

    # libretro-super's die() has its exit commented out, so a failed compile
    # does not stop the run: libretro-build.sh goes on to copy whatever
    # *_libretro.so the checkout still holds from a previous build and counts
    # it as "successfully processed". Drop those first so a broken build
    # produces no output instead of silently re-shipping the last good one.
    purge_stale_core_artifacts "$LIBRETRO_SUPER_SRC_DIR/libretro-$core"

    (
        cd "$LIBRETRO_SUPER_SRC_DIR" || exit 1
        platform=unix ARCH=aarch64 \
            HOST_CC="$(cross_prefix)" \
            RARCH_DIST_DIR="$CORES_OUTPUT_DIR" \
            JOBS="$JOBS" \
            ./libretro-build.sh "$core" || exit 1
    )
}

# Set before dispatch so a lane that fails early still reports where it ran.
# Everything not listed here fetches and builds through libretro-super.
core_build_lane() {
    local core="$1"
    case "$core" in
        fake08)
            printf 'custom-makefile'
            ;;
        gpsp)
            printf 'custom-arm64'
            ;;
        mgba)
            printf 'custom-cmake'
            ;;
        flycast_fast_umrk)
            printf 'custom-flycast-2022-pgo'
            ;;
        *)
            printf 'generic-libretro-super'
            ;;
    esac
}

core_tuning_status() {
    local core="$1"
    case "$core" in
        mupen64plus_next|yabasanshiro)
            printf 'a55-pending-command-proof'
            ;;
        gpsp)
            printf 'arm64-dynarec'
            ;;
        np2kai)
            printf 'mlp1-joypad-arrows'
            ;;
        puae|puae2021)
            printf 'mlp1-bios-subdir'
            ;;
        pokemini)
            printf 'mlp1-archive-save-name'
            ;;
        flycast_fast_umrk)
            printf 'a55-pgo-contract'
            ;;
        *)
            printf 'generic-aarch64'
            ;;
    esac
}

reuse_cached_core() {
    local selected_core="$1"
    local cached_row
    if ! cached_row="$(python3 "$MLP1_CORE_CACHE_TOOL" reuse "${CACHE_ARGS[@]}" \
        --selected-core "$selected_core")"; then
        return 1
    fi

    local core status core_file info_file reason machine max_glibc tuning
    local source_url source_commit build_lane sha256 library_name library_name_source build_action
    local input_fingerprint
    IFS="$REPORT_SEP" read -r core status core_file info_file reason machine \
        max_glibc tuning source_url source_commit build_lane sha256 library_name library_name_source \
        build_action input_fingerprint <<<"$cached_row"
    if [[ "$core" == flycast_fast_umrk && -n "${MLP1_FAST_BUILD_ACTION:-}" ]]; then
        build_action="$MLP1_FAST_BUILD_ACTION"
    fi
    printf 'reused %s %s\n' "$core" "$core_file" >>"$REPORT_PATH"
    echo "=== Reusing $core for MLP1 ==="
    report_add_row "$core" "$status" "$core_file" "$info_file" "$reason" \
        "$machine" "$max_glibc" "$tuning" "$source_url" "$source_commit" \
        "$build_lane" "$sha256" "$library_name" "$build_action" \
        "$input_fingerprint" "$library_name_source"
}

build_one_core() {
    local core="$1"
    local stamp_file
    local staged_core="$CORES_OUTPUT_DIR/${core}_libretro.so"
    stamp_file="$(mktemp)"

    echo "=== Building $core for MLP1 ==="

    # Never let a previous run's binary stand in for this one. With the staged
    # artifact gone, a lane that fails to produce a core reports "no output
    # staged" instead of inheriting whatever was already there.
    CURRENT_CORE_PREVIOUS_SHA256=""
    if [[ -f "$staged_core" ]]; then
        CURRENT_CORE_PREVIOUS_SHA256="$(core_sha256 "$staged_core")"
        rm -f "$staged_core"
    fi

    touch "$stamp_file"
    CURRENT_CORE_TUNING="$(core_tuning_status "$core")"
    CURRENT_CORE_SOURCE_URL="$(core_lock_value "$core" url)"
    CURRENT_CORE_SOURCE_COMMIT="$(core_lock_value "$core" commit)"
    CURRENT_CORE_BUILD_LANE="$(core_build_lane "$core")"
    CURRENT_CORE_INPUT_FINGERPRINT="$(python3 "$MLP1_CORE_CACHE_TOOL" fingerprint \
        "${CACHE_ARGS[@]}" --selected-core "$core")"

    local build_status=1
    case "$core" in
        easyrpg)
            build_easyrpg_core && build_status=0
            ;;
        fake08)
            build_fake08_core && build_status=0
            ;;
        gpsp)
            build_gpsp_core && build_status=0
            ;;
        flycast)
            build_flycast_core && build_status=0
            ;;
        flycast_fast_umrk)
            build_flycast_fast_umrk_core && build_status=0
            ;;
        mame)
            build_mame_core && build_status=0
            ;;
        mgba)
            build_mgba_core && build_status=0
            ;;
        mupen64plus_next)
            build_mupen64plus_next_core && build_status=0
            ;;
        swanstation)
            build_swanstation_core && build_status=0
            ;;
        yabasanshiro)
            build_yabasanshiro_core && build_status=0
            ;;
        *)
            build_libretro_super_core "$core" && build_status=0
            ;;
    esac

    if [[ "$build_status" -eq 0 ]]; then
        if stage_built_cores_since "$core" "$stamp_file"; then
            rm -f "$stamp_file"
            return 0
        fi
        rm -f "$stamp_file"
        return 1
    fi

    rm -f "$stamp_file"
    printf 'failed %s build failed\n' "$core" >>"$REPORT_PATH"
    report_add_row "$core" "failed" "" "" "build failed" "" "" "${CURRENT_CORE_TUNING:-unknown}" "${CURRENT_CORE_SOURCE_URL:-}" "${CURRENT_CORE_SOURCE_COMMIT:-}" "${CURRENT_CORE_BUILD_LANE:-unknown}" "" "" "compiled" "${CURRENT_CORE_INPUT_FINGERPRINT:-}"
    return 1
}

declare -a failed_cores=()
if ! build_core_info_probe; then
    echo "Failed to build the MLP1 core info probe." >&2
    exit 1
fi
for core in ${requested_cores[@]+"${requested_cores[@]}"}; do
    if [[ "$MLP1_CACHE_ONLY" == 1 ]]; then
        reuse_cached_core "$core" || {
            echo "cache-only stock-parity report stopped at stale core: $core" >&2
            exit 1
        }
        continue
    fi
    if [[ "$core" == flycast_fast_umrk && -n "${MLP1_FAST_BUILD_ACTION:-}" ]]; then
        if ! reuse_cached_core "$core"; then
            echo "Fast result from its pinned container is missing or stale" >&2
            report_add_row "$core" failed "" "" "pinned-container cache miss"
            failed_cores+=("$core")
        fi
        continue
    fi
    if [[ ( "$build_mode" == "stock-parity" || ( "$core" == flycast_fast_umrk && "${MLP1_FAST_REUSE:-0}" == 1 ) ) && "$FORCE_REBUILD_CORES" == "0" ]] \
        && reuse_cached_core "$core"; then
        continue
    fi
    if [[ "$build_mode" == "flycast-profile-gen" ]]; then
        if ! build_flycast_fast_umrk_profile_gen; then
            failed_cores+=("$core")
        fi
        continue
    fi
    if ! build_one_core "$core"; then
        failed_cores+=("$core")
    fi
done

if ! stage_core_info_probe_libraries; then
    echo "Failed to stage the MLP1 core probe dependency closure." >&2
    exit 1
fi

echo
echo "=== MLP1 core build report ==="
cat "$REPORT_PATH"
write_json_report "${#failed_cores[@]}" "${#deferred_cores[@]}"
if [[ "$build_mode" != "flycast-profile-gen" && "$MLP1_CACHE_ONLY" != 1 ]]; then
    python3 "$MLP1_CORE_CACHE_TOOL" update "${CACHE_ARGS[@]}" \
        --report "$REPORT_JSON_PATH"
    echo "JSON report: $REPORT_JSON_PATH"
fi

if [[ ${#failed_cores[@]} -gt 0 ]]; then
    echo "Failed cores: ${failed_cores[*]}" >&2
    exit 1
fi

if [[ ${#deferred_cores[@]} -gt 0 ]]; then
    echo "Deferred cores: ${deferred_cores[*]}" >&2
    exit 1
fi

echo "MLP1 cores built under: $CORES_OUTPUT_DIR"
