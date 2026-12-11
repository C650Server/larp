#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/common.sh"
ROOT="$(larp_root)"
larp_load_config

PROFILE="${LARP_LINUX_PROFILE:-release}"
GPU=""
DRY_RUN=0
GAME_INPUT=""
PASS_ARGS=()

usage() {
  cat <<'EOF'
Usage: linux/run.sh [options] [game.exe|game-directory] [-- larp run options]

The executable may be a source-tree target or the bin/larp.exe in a staged
Linux package. Proton and all writable state are selected per host.

Options:
  --profile NAME       release, diag, or tracy
  --gpu NAME           auto, amd, nvidia, or intel
  --dry-run            Print the resolved command without launching
  -h, --help           Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) PROFILE="${2:?--profile needs a value}"; shift 2 ;;
    --gpu) GPU="${2:?--gpu needs a value}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; PASS_ARGS+=("$@"); break ;;
    -*) PASS_ARGS+=("$1"); shift ;;
    *)
      if [[ -z "$GAME_INPUT" ]]; then GAME_INPUT="$1"; else PASS_ARGS+=("$1"); fi
      shift
      ;;
  esac
done

case "$PROFILE" in
  release|diag|tracy) ;;
  *) printf 'error: unsupported profile: %s\n' "$PROFILE" >&2; exit 2 ;;
esac

if [[ -z "$GAME_INPUT" ]]; then
  GAME_INPUT="${LARP_GAME_EXE:-}"
fi

if [[ -n "$GPU" ]]; then export LARP_LINUX_GPU="$GPU"; fi
GPU="$(larp_detect_gpu)"

if [[ -z "$GAME_INPUT" ]]; then
  printf 'error: pass the game executable or set LARP_GAME_EXE in linux.env.\n' >&2
  exit 2
fi
if [[ -d "$GAME_INPUT" ]]; then
  if [[ -f "$GAME_INPUT/game_scarlett_master.exe" ]]; then
    GAME_EXE="$GAME_INPUT/game_scarlett_master.exe"
  elif [[ -f "$GAME_INPUT/game/game_scarlett_master.exe" ]]; then
    GAME_EXE="$GAME_INPUT/game/game_scarlett_master.exe"
  else
    printf 'error: no game_scarlett_master.exe found below %s\n' "$GAME_INPUT" >&2
    exit 1
  fi
else
  GAME_EXE="$GAME_INPUT"
fi
GAME_EXE="$(larp_abs "$GAME_EXE")"
[[ -f "$GAME_EXE" ]] || { printf 'error: game executable not found: %s\n' "$GAME_EXE" >&2; exit 1; }
GAME_EXE_WIN="$(larp_win_path "$GAME_EXE")"

LARP_EXE="$ROOT/target/x86_64-pc-windows-msvc/$PROFILE/larp.exe"
[[ -f "$ROOT/bin/larp.exe" ]] && LARP_EXE="$ROOT/bin/larp.exe"
[[ -f "$LARP_EXE" ]] || {
  printf 'error: larp.exe not found. Run linux/build.sh or use a staged package.\n' >&2
  exit 1
}
LARP_EXE="$(larp_abs "$LARP_EXE")"

PROTON_DIR="$(larp_find_proton || true)"
[[ -n "$PROTON_DIR" ]] || {
  printf 'error: no Proton installation found. Set PROTONPATH=/path/to/Proton.\n' >&2
  exit 1
}
larp_check_proton "$PROTON_DIR"
larp_prepare_dirs

STEAM_ROOT="$(larp_steam_root 2>/dev/null || true)"
[[ -n "$STEAM_ROOT" ]] && export STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_ROOT"
export GAMEID="${GAMEID:-umu-larpcity}"
export PROTONPATH="$PROTON_DIR"
export STEAM_COMPAT_DATA_PATH
export WINEPREFIX
export LARP_CACHE_DIR="$(larp_win_path "$LARP_LINUX_CACHE/cache")"
export LARP_DATA_DIR="$(larp_win_path "$LARP_LINUX_DATA/data")"

SHADER_DIR="$ROOT/target/shader-replace"
[[ -d "$ROOT/bin/shader-replace" ]] && SHADER_DIR="$ROOT/bin/shader-replace"
if [[ -d "$SHADER_DIR" ]]; then
  export LARP_SHADER_REPLACE="$(larp_win_path "$SHADER_DIR")"
fi

if [[ -f "$ROOT/bin/fsr/amd_fidelityfx_loader_dx12.dll" && -z "${LARP_FSR_PATH:-}" ]]; then
  export LARP_FSR_PATH="$(larp_win_path "$ROOT/bin/fsr")"
fi

if [[ "$GPU" == amd ]]; then
  export AMD_VULKAN_ICD="${AMD_VULKAN_ICD:-RADV}"
  # This is independent of frame generation and protects the AMD glass path
  # from being accidentally omitted under Linux/Proton.
  export LARP_AMD_GLASS_PREPASS="${LARP_AMD_GLASS_PREPASS:-1}"
  if [[ "${LARP_RADV_TRANSFER_QUEUE:-0}" == 1 ]]; then
    case ",${RADV_EXPERIMENTAL:-}," in
      *,transfer_queue,*) ;;
      ,,) export RADV_EXPERIMENTAL=transfer_queue ;;
      *) export RADV_EXPERIMENTAL="${RADV_EXPERIMENTAL},transfer_queue" ;;
    esac
  fi
fi

blobs="${LARP_PIPELINE_BLOBS:-1}"
if [[ "${blobs,,}" != 0 && "${blobs,,}" != off ]]; then
  export VKD3D_CONFIG="${VKD3D_CONFIG:-pipeline_library_app_cache}"
fi

PRESSURE_RW="$(larp_pressure_paths "$ROOT" "$(dirname "$GAME_EXE")" "$LARP_LINUX_DATA" "$LARP_LINUX_CACHE")"
export PRESSURE_VESSEL_FILESYSTEMS_RW="$PRESSURE_RW"

command=(run "$GAME_EXE_WIN" --execute "${PASS_ARGS[@]}")
printf 'Larp:       %s\n' "$LARP_EXE"
printf 'Game:       %s\n' "$GAME_EXE"
printf 'Proton:     %s\n' "$PROTON_DIR"
printf 'GPU:        %s\n' "$GPU"
printf 'Prefix:     %s\n' "$WINEPREFIX"
printf 'Data/cache: %s / %s\n' "$LARP_LINUX_DATA" "$LARP_LINUX_CACHE"

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'Environment:\n  LARP_CACHE_DIR=%s\n  LARP_DATA_DIR=%s\n  LARP_SHADER_REPLACE=%s\n  VKD3D_CONFIG=%s\n' \
    "$LARP_CACHE_DIR" "$LARP_DATA_DIR" "${LARP_SHADER_REPLACE:-}" "${VKD3D_CONFIG:-}"
  printf 'Command:'
  printf ' %q' "$LARP_EXE" "${command[@]}"
  printf '\n'
  exit 0
fi

if command -v umu-run >/dev/null 2>&1; then
  umu-run "$LARP_EXE" "${command[@]}"
else
  "$PROTON_DIR/proton" run "$LARP_EXE" "${command[@]}"
fi
