#!/usr/bin/env bash
# Shared path, Proton, and Linux host helpers for LarpCity.

if [[ -n "${LARP_COMMON_SH_LOADED:-}" ]]; then
  return 0
fi
LARP_COMMON_SH_LOADED=1

LARP_LINUX_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

larp_root() {
  cd "$LARP_LINUX_SCRIPT_DIR/.." && pwd -P
}

larp_abs() {
  local path="$1"
  if [[ "$path" != /* ]]; then
    path="$PWD/$path"
  fi
  local dir base
  dir="$(dirname "$path")"
  base="$(basename "$path")"
  dir="$(cd "$dir" 2>/dev/null && pwd -P)" || return 1
  printf '%s/%s\n' "$dir" "$base"
}

larp_load_config() {
  local config="${LARP_LINUX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/larp/linux.env}"
  if [[ -f "$config" ]]; then
    # The config is deliberately shell syntax so paths with spaces work.
    set -a
    # shellcheck disable=SC1090
    source "$config"
    set +a
  fi

  local home_dir="${LARP_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/larp}"
  export LARP_LINUX_DATA="${LARP_LINUX_DATA:-$home_dir}"
  export LARP_LINUX_CACHE="${LARP_LINUX_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/larp}"

  if [[ -z "${STEAM_COMPAT_DATA_PATH:-}" && -n "${WINEPREFIX:-}" ]]; then
    export STEAM_COMPAT_DATA_PATH="$(dirname "$WINEPREFIX")"
  else
    export STEAM_COMPAT_DATA_PATH="${STEAM_COMPAT_DATA_PATH:-$LARP_LINUX_DATA/compatdata}"
  fi
  export WINEPREFIX="${WINEPREFIX:-$STEAM_COMPAT_DATA_PATH/pfx}"
}

larp_steam_root() {
  local candidate
  for candidate in \
    "$HOME/.local/share/Steam" \
    "$HOME/.steam/root" \
    "$HOME/.steam/steam" \
    "$HOME/.var/app/com.valvesoftware.Steam/data/Steam" \
    "${STEAM_COMPAT_CLIENT_INSTALL_PATH:-}"; do
    if [[ -n "$candidate" && -d "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

larp_find_proton() {
  local explicit="${PROTONPATH:-${LARP_PROTON_PATH:-}}"
  if [[ -n "$explicit" ]]; then
    if [[ -x "$explicit/proton" ]]; then
      printf '%s\n' "$explicit"
      return 0
    fi
    if [[ -x "$explicit" && "$(basename "$explicit")" == "proton" ]]; then
      dirname "$explicit"
      return 0
    fi
    printf 'Configured Proton path has no executable proton script: %s\n' "$explicit" >&2
    return 1
  fi

  local roots=()
  local steam_root
  steam_root="$(larp_steam_root 2>/dev/null || true)"
  if [[ -n "$steam_root" ]]; then
    roots+=(
      "$steam_root/compatibilitytools.d"
      "$steam_root/steamapps/common"
    )
  fi
  roots+=(
    "$HOME/.local/share/Steam/compatibilitytools.d"
    "$HOME/.steam/root/compatibilitytools.d"
    "$HOME/.steam/steam/compatibilitytools.d"
    "$HOME/.var/app/com.valvesoftware.Steam/data/Steam/compatibilitytools.d"
    "/usr/share/steam/compatibilitytools.d"
    "/usr/lib/steam/compatibilitytools.d"
  )

  local root path pattern
  # Prefer Valve Experimental, then GE, then numbered Valve Proton versions.
  for root in "${roots[@]}"; do
    [[ -d "$root" ]] || continue
    for pattern in \
      "Proton - Experimental" \
      "GE-Proton*" \
      "Proton-GE*" \
      "Proton *"; do
      for path in "$root"/$pattern; do
        if [[ -x "$path/proton" ]]; then
          printf '%s\n' "$path"
          return 0
        fi
      done
    done
  done
  return 1
}

larp_detect_gpu() {
  local forced="${LARP_LINUX_GPU:-auto}"
  case "${forced,,}" in
    amd|nvidia|intel) printf '%s\n' "${forced,,}"; return 0 ;;
    auto|'') ;;
    *) printf 'Invalid LARP_LINUX_GPU=%s; expected auto, amd, nvidia, or intel.\n' "$forced" >&2; return 2 ;;
  esac

  local pci=""
  if command -v lspci >/dev/null 2>&1; then
    pci="$(lspci 2>/dev/null || true)"
  fi
  if grep -Eqi 'AMD|ATI|Radeon' <<<"$pci"; then
    printf 'amd\n'
  elif grep -Eqi 'NVIDIA' <<<"$pci"; then
    printf 'nvidia\n'
  else
    printf 'unknown\n'
  fi
}

larp_win_path() {
  local path
  path="$(larp_abs "$1")" || return 1
  printf 'Z:%s\n' "${path//\//\\}"
}

larp_prepare_dirs() {
  mkdir -p "$LARP_LINUX_DATA" "$LARP_LINUX_CACHE" "$STEAM_COMPAT_DATA_PATH" "$WINEPREFIX"
}

larp_check_proton() {
  local proton="$1"
  if [[ ! -x "$proton/proton" ]]; then
    printf 'Proton executable not found below: %s\n' "$proton" >&2
    return 1
  fi
}

larp_pressure_paths() {
  local paths=() path
  for path in "$@"; do
    [[ -n "$path" && -e "$path" ]] && paths+=("$(larp_abs "$path")")
  done
  local IFS=,
  printf '%s\n' "${paths[*]}"
}
