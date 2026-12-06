# Discord Rich Presence for larp CNF

Lightweight, non-blocking Discord Rich Presence integration for **larp CNF** on both **Windows** and **Linux**.

When the game starts, it connects to Discord Desktop via local IPC, displays the game title, custom cover artwork, elapsed playtime timer, and active console profile (`Series S Profile` or `Series X Profile`). When the game closes or crashes, it clears your Discord status and terminates the background process automatically.

---

## Requirements

- **Discord Desktop** (running locally; web browser tabs do not expose local IPC sockets)
- **Python 3**
- **`pypresence`** (`pip install pypresence` or `sudo pacman -S python-pypresence` on Arch-based distros)

> **Safe Fallback:** If Python or `pypresence` is not installed, `Discord_RPC.py` exits silently and the game launchers continue running normally without errors.

---

## File Layout

Place `Discord_RPC.py` in the root of your release folder alongside `series-s.cmd`, `series-x.cmd`, and the `linux/` directory:

```text
Larp/
├── bin/
├── linux/
│   └── run.sh
├── Discord_RPC.py
├── series-s.cmd
└── series-x.cmd
```

---

## Windows Setup (`.cmd` Launchers)

Update `series-s.cmd` and `series-x.cmd` so each launcher starts `Discord_RPC.py` hidden in the background with its matching console profile and stops it automatically when `bin\launch.ps1` exits.

### `series-s.cmd`
```bat
@echo off
setlocal
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "$py = if (Get-Command python -ErrorAction SilentlyContinue) { 'python' } elseif (Get-Command py -ErrorAction SilentlyContinue) { 'py' }; if ($py) { $p = Start-Process -FilePath $py -ArgumentList @('%~dp0Discord_RPC.py', '--profile', 'Series S Profile') -WindowStyle Hidden -PassThru -ErrorAction SilentlyContinue; if ($p) { $p.Id } }"`) do set "RPC_PID=%%i"

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\launch.ps1" -SeriesS %*

if defined RPC_PID taskkill /PID %RPC_PID% /F /T >nul 2>&1
pause
```

### `series-x.cmd`
```bat
@echo off
setlocal
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "$py = if (Get-Command python -ErrorAction SilentlyContinue) { 'python' } elseif (Get-Command py -ErrorAction SilentlyContinue) { 'py' }; if ($py) { $p = Start-Process -FilePath $py -ArgumentList @('%~dp0Discord_RPC.py', '--profile', 'Series X Profile') -WindowStyle Hidden -PassThru -ErrorAction SilentlyContinue; if ($p) { $p.Id } }"`) do set "RPC_PID=%%i"

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\launch.ps1" %*

if defined RPC_PID taskkill /PID %RPC_PID% /F /T >nul 2>&1
pause
```

---

## Linux Setup (`linux/run.sh`)

Hook `Discord_RPC.py` into the `cleanup()` trap inside `linux/run.sh` so it launches automatically with `./linux/run.sh` and exits cleanly when `umu-run` finishes:

```bash
TAIL_PID=""
RPC_PID=""
cleanup() {
  if [[ -n "$RPC_PID" ]]; then
    kill "$RPC_PID" 2>/dev/null || true
    wait "$RPC_PID" 2>/dev/null || true
  fi
  if [[ -n "$TAIL_PID" ]]; then
    kill "$TAIL_PID" 2>/dev/null || true
    wait "$TAIL_PID" 2>/dev/null || true
  fi
  rm -f "$BATCH_FILE"
}
trap cleanup EXIT

RPC_SCRIPT=""
if [[ -f "$REPO_ROOT/Discord_RPC.py" ]]; then
  RPC_SCRIPT="$REPO_ROOT/Discord_RPC.py"
elif [[ -f "$SCRIPT_DIR/Discord_RPC.py" ]]; then
  RPC_SCRIPT="$SCRIPT_DIR/Discord_RPC.py"
fi

if [[ "$DRY_RUN" -eq 0 && -n "$RPC_SCRIPT" ]] && command -v python3 >/dev/null 2>&1; then
  RPC_PROFILE="Series X Profile"
  for arg in "${PASS_ARGS[@]}"; do
    if [[ "$arg" == "-SeriesS" || "$arg" == "--series-s" ]]; then
      RPC_PROFILE="Series S Profile"
    fi
  done
  python3 "$RPC_SCRIPT" --profile "$RPC_PROFILE" &
  RPC_PID=$!
fi
```

### Usage on Linux
- **Series X Profile (Default):** `./linux/run.sh`
- **Series S Profile:** `./linux/run.sh -- -SeriesS`

---

## Custom Discord Application ID (Optional)

`Discord_RPC.py` comes preconfigured with a ready-to-use Discord Application ID and cover art asset. If you want to use your own custom title or artwork:

1. Create an application in the [Discord Developer Portal](https://discord.com/developers/applications).
2. Copy the **Application ID** from **General Information** and replace `CLIENT_ID` in `Discord_RPC.py`.
3. Upload an image under **Rich Presence → Art Assets** and set `large_image` to your asset's name.
