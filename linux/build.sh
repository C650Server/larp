#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/common.sh"
ROOT="$(larp_root)"

PROFILE="release"
TARGET_CPU="${LARP_TARGET_CPU:-x86-64-v3}"
PACKAGE_DIR="${LARP_LINUX_PACKAGE_DIR:-$ROOT/target/linux-proton}"
CHECK_ONLY=0
INSTALL_TOOLCHAIN=0
FEATURES=()

usage() {
  cat <<'EOF'
Usage: linux/build.sh [options]

Cross-build the Windows PE executable and stage a Linux/Proton package under
target/linux-proton/ (or LARP_LINUX_PACKAGE_DIR).

Options:
  --profile NAME       Cargo profile: release (default), diag, or tracy
  --target-cpu NAME    Rust target CPU; use generic for a wider x86-64 build
  --diag               Include the diagnostics feature
  --tracy              Include the tracy feature
  --check-deps         Check tools without building
  --install-toolchain  Install cargo-xwin and the Windows target with rustup
  -h, --help           Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) PROFILE="${2:?--profile needs a value}"; shift 2 ;;
    --target-cpu) TARGET_CPU="${2:?--target-cpu needs a value}"; shift 2 ;;
    --diag) FEATURES+=(diagnostics); PROFILE="diag"; shift ;;
    --tracy) FEATURES+=(tracy); PROFILE="tracy"; shift ;;
    --check-deps) CHECK_ONLY=1; shift ;;
    --install-toolchain) INSTALL_TOOLCHAIN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'error: unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$PROFILE" in
  release|diag|tracy) ;;
  *) printf 'error: unsupported profile: %s\n' "$PROFILE" >&2; exit 2 ;;
esac

if [[ "$INSTALL_TOOLCHAIN" -eq 1 ]]; then
  command -v rustup >/dev/null 2>&1 || { printf 'rustup is required.\n' >&2; exit 1; }
  rustup target add x86_64-pc-windows-msvc
  if ! command -v cargo-xwin >/dev/null 2>&1; then
    cargo install cargo-xwin --locked
  fi
fi

missing=()
for tool in cargo rustup cargo-xwin clang-cl lld-link dxc; do
  command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
done
if [[ "${#missing[@]}" -ne 0 ]]; then
  printf 'Missing Linux cross-build tools: %s\n' "${missing[*]}" >&2
  printf 'Install Rust, cargo-xwin, clang-cl, lld-link, and dxc; see docs/linux.md.\n' >&2
  exit 1
fi

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  printf 'Linux cross-build dependencies are available.\n'
  exit 0
fi

if [[ "$TARGET_CPU" != generic && "$TARGET_CPU" != none ]]; then
  if [[ "${RUSTFLAGS:-}" != *target-cpu=* ]]; then
    export RUSTFLAGS="${RUSTFLAGS:-} -C target-cpu=$TARGET_CPU"
  fi
fi

args=(xwin build --locked --profile "$PROFILE" -p larp --target x86_64-pc-windows-msvc --xwin-arch x86_64)
if [[ "${#FEATURES[@]}" -gt 0 ]]; then
  args+=(--features "$(IFS=,; printf '%s' "${FEATURES[*]}")")
fi

printf 'Building larp.exe for Linux/Proton (%s, target-cpu=%s)...\n' "$PROFILE" "$TARGET_CPU"
(cd "$ROOT" && cargo "${args[@]}")

exe="$ROOT/target/x86_64-pc-windows-msvc/$PROFILE/larp.exe"
shader_dir="$ROOT/target/shader-replace"
if [[ ! -f "$exe" ]]; then
  printf 'Build succeeded but executable is missing: %s\n' "$exe" >&2
  exit 1
fi
if [[ ! -d "$shader_dir" ]]; then
  printf 'Build succeeded but compiled replacement shaders are missing: %s\n' "$shader_dir" >&2
  exit 1
fi

mkdir -p "$PACKAGE_DIR/bin" "$PACKAGE_DIR/bin/shader-replace" "$PACKAGE_DIR/linux"
cp -f "$exe" "$PACKAGE_DIR/bin/larp.exe"
cp -a "$shader_dir/." "$PACKAGE_DIR/bin/shader-replace/"
cp -f "$ROOT/docs/controls.example.ini" "$PACKAGE_DIR/controls.example.ini"
cp -f "$ROOT/docs/linux.md" "$PACKAGE_DIR/README-LINUX.md"
cp -f "$ROOT/linux/common.sh" "$ROOT/linux/run.sh" "$ROOT/linux/setup.sh" "$ROOT/linux/config.example.env" "$PACKAGE_DIR/linux/"
chmod +x "$PACKAGE_DIR/linux/"*.sh

printf '\nLinux/Proton package staged at:\n  %s\n' "$PACKAGE_DIR"
printf '  executable: %s\n' "$PACKAGE_DIR/bin/larp.exe"
printf '  shaders:    %s files\n' "$(find "$PACKAGE_DIR/bin/shader-replace" -type f | wc -l)"
printf '\nRun it with:\n  %s/linux/run.sh /path/to/game_scarlett_master.exe\n' "$PACKAGE_DIR"
