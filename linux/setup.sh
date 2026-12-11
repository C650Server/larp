#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/common.sh"
ROOT="$(larp_root)"
larp_load_config

INSTALL_D3DCOMPILER=0
DRY_RUN=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --d3dcompiler) INSTALL_D3DCOMPILER=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help)
      printf 'Usage: linux/setup.sh [--d3dcompiler] [--dry-run]\n'
      exit 0
      ;;
    *) printf 'error: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
done

PROTON_DIR="$(larp_find_proton || true)"
if [[ -z "$PROTON_DIR" ]]; then
  printf 'No Proton installation found. Set PROTONPATH to a directory containing proton.\n' >&2
  exit 1
fi
larp_check_proton "$PROTON_DIR"
larp_prepare_dirs

STEAM_ROOT="$(larp_steam_root 2>/dev/null || true)"
if [[ -n "$STEAM_ROOT" ]]; then
  export STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_ROOT"
fi
export GAMEID="${GAMEID:-umu-larpcity}"
export PROTONPATH="$PROTON_DIR"
export STEAM_COMPAT_DATA_PATH
export WINEPREFIX

if command -v umu-run >/dev/null 2>&1; then
  runner=(umu-run cmd /c exit)
else
  runner=("$PROTON_DIR/proton" run cmd /c exit)
fi

printf 'Proton:     %s\n' "$PROTON_DIR"
printf 'Prefix:     %s\n' "$WINEPREFIX"
printf 'Data/cache: %s / %s\n' "$LARP_LINUX_DATA" "$LARP_LINUX_CACHE"

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'Init command:'
  printf ' %q' "${runner[@]}"
  printf '\n'
  exit 0
fi

env \
  GAMEID="$GAMEID" \
  PROTONPATH="$PROTONPATH" \
  STEAM_COMPAT_DATA_PATH="$STEAM_COMPAT_DATA_PATH" \
  WINEPREFIX="$WINEPREFIX" \
  PRESSURE_VESSEL_FILESYSTEMS_RW="$(larp_pressure_paths "$ROOT" "$LARP_LINUX_DATA" "$LARP_LINUX_CACHE")" \
  "${runner[@]}"

if [[ "$INSTALL_D3DCOMPILER" -eq 1 ]]; then
  if ! command -v winetricks >/dev/null 2>&1; then
    printf 'winetricks is required for --d3dcompiler.\n' >&2
    exit 1
  fi
  printf 'Installing the native d3dcompiler_47 component into the Proton prefix...\n'
  WINEPREFIX="$WINEPREFIX" winetricks -q d3dcompiler_47
fi

printf 'Proton prefix initialized.\n'
