# Linux / Proton

LarpCity is a Windows x64 PE program. On Linux it runs through Proton and
`vkd3d-proton`; the Linux build produces the Windows executable plus the
compiled replacement shaders and portable launcher scripts.

## Dependencies

Install the following from your distribution or Rust toolchain:

- Rust and `rustup`, using the toolchain in `rust-toolchain.toml`
- `cargo-xwin`
- `clang-cl`, `lld-link`, and Microsoft `dxc`
- Proton from Steam, Proton Experimental, or a GE-Proton installation
- `umu-run` (recommended) or a direct Proton installation
- `winetricks` only if you want the optional native `d3dcompiler_47` setup

On Debian/Ubuntu, the compiler tools are normally provided by the `clang`,
`lld`, and `llvm` packages. `cargo-xwin` can be installed with:

```bash
cargo install cargo-xwin --locked
```

`dxc` is the DirectX Shader Compiler. Use the x64 binary supplied by your
distribution or the official Microsoft release; do not commit it to this
repository.

## Build a portable package

From the repository root:

```bash
./linux/build.sh --install-toolchain
```

The script cross-compiles `larp.exe` for
`x86_64-pc-windows-msvc` and stages a package at
`target/linux-proton/`:

```text
target/linux-proton/
├── bin/larp.exe
├── bin/shader-replace/       # generated DXIL replacements
├── controls.example.ini
├── README-LINUX.md
└── linux/{run.sh,setup.sh,common.sh,config.example.env}
```

No game files, proprietary upscaler DLLs, or binaries are committed. To make
a wider x86-64 build, use `--target-cpu generic`; the default
`x86-64-v3` matches the existing AMD/Intel release baseline.

## First run

Optional per-user configuration:

```bash
mkdir -p ~/.config/larp
cp linux/config.example.env ~/.config/larp/linux.env
${EDITOR:-vi} ~/.config/larp/linux.env
```

Initialize the Proton prefix (this also creates it before Proton's lock file
is opened):

```bash
target/linux-proton/linux/setup.sh
```

If the game needs the native compiler component for host ray tracing:

```bash
target/linux-proton/linux/setup.sh --d3dcompiler
```

Launch with a path to the title executable or its containing folder:

```bash
target/linux-proton/linux/run.sh /path/to/game_scarlett_master.exe
```

Use `--gpu amd` to force the RADV profile, `--dry-run` to inspect the resolved
Proton/prefix/path configuration, and `--` to pass extra arguments to
`larp.exe run`. The scripts discover Proton on each machine and never use a
hard-coded home directory. Data, logs, saves, shader caches, and the Proton
prefix default to XDG locations outside the checkout.

## AMD visual glitches

The Linux launcher selects RADV when AMD is detected and enables
`LARP_AMD_GLASS_PREPASS=1`. This workaround is separate from frame generation;
turning frame generation off does not disable it. If a visual artifact remains,
run once with `--dry-run`, save the resulting `play.log`, and compare with:

```bash
LARP_AMD_GLASS_PREPASS=0 target/linux-proton/linux/run.sh --gpu amd /path/to/game_scarlett_master.exe
```

`LARP_PIPELINE_BLOBS=0` is another useful A/B test for RADV warm-cache
corruption. Delete only the user cache under `~/.cache/larp` after changing
shader or pipeline settings; the source tree is not used as a cache.
