# Porting the bandaid performance work

Working notes for bringing the measured CPU-work cuts from the `bandaid`
reference tree into this fork. Nothing here is user-facing.

## What the reference is

- Squashed snapshot: root `98502da7`, head `efa018ba`, 9 commits, ~888
  files / 1.05M lines.
- Credits name larpcity/larp v1.3.0, but its tree does not match any upstream
  commit: the closest is `b8c34eb5` (2026-12-05) with 222 differing source
  files. There is no merge base, so every port is a hand merge, not a cherry
  pick.
- This fork: base `4cca8375` (2026-12-08), main `3b5cd5d1` (2026-12-09).
  Upstream head is `7158a12f` (2026-12-09), i.e. the fork's base is one day
  behind, not one release behind.
- The reference's own conclusion: while streaming, a frame is bound by the
  total processor work in it, not by any one wait. Moving work or changing
  priorities did not shorten frames; doing less work did. Its default
  switches are therefore mostly work *cuts*.

## What the fork already has

These are already equivalent or stronger, so they are not on the port list:

| Reference | Fork equivalent |
| --- | --- |
| `LARP_FEED_SEND=prepared` | `host/sendprep.rs` (submission split, groups sent as prepared) |
| `LARP_COPY_FAST` | `copy_stream.rs` + `LARP_OPT_COPY_BATCH` (sort/cluster/coalesce) |
| `LARP_TEX_AHEAD` | `mips.rs` (level uploads and card copies queued ahead of the submission) |
| `LARP_UPLOAD_AHEAD`, `LARP_UPLOAD_SINGLEFLIGHT`, `LARP_COPIES_PLACED` | `ahead.rs`, `ownedslab.rs`, `texevents.rs`, `heaps.rs` |
| `LARP_PIPE_PRELOAD`, `LARP_KEEP_DRAWN_PIPELINES` | `pipeline/created.rs` + `manifest.rs` + `drawn-pipelines.txt` (stronger) |
| `LARP_FIRST_DRAW` | `LARP_KEEP_DRAWN_PIPELINES` |
| `LARP_EXEC_BATCH` | cut-at-waits + `submit_cut` + `sendprep` (different model) |
| `LARP_PIPELINE_WAIT_MS=0`, `LARP_QUAD_VARIANT_WAIT` | already present, opt-in |
| `LARP_OPT_RELEASE_HELD`, list reuse, skip untouched lists | `perf_flags.rs` |
| Frame generation (MVFG, DLSS-G, FSR, DittoSR), HDR, sharpening, exposure | `mvfg.rs`, `dlfg.rs`/`slfg.rs`/`fsrfg.rs`, `hdr.rs`, `sharpen.rs` |
| DualSense, prompts, HUD placement, mouse camera | present |

## Gaps, by expected value on a CPU-bound frame

Frame profile used for the ratings: RTX 4070, Ryzen 5 7600, 1080p-class
output, Series S preset, ~34 ms/frame, ~7,500 draws, card busy 74-82 %, i.e.
processor-bound with the card waiting for lists.

| # | Reference change | Where | Risk | Expected | Verdict |
| --- | --- | --- | --- | --- | --- |
| 1 | `LARP_INPLACE=1`: cache write-backs and transient releases are copied by the card from the title's memory where it lies, no processor copy and no upload memory | `inplace.rs` (531) + `heapfeed.rs` hooks + `xmem.rs` section hooks | medium-high | Its own note: the upload copy is ~14 ms/frame of title-thread time in a heavy scene | **Port attempt**, gated by `LARP_INPLACE` |
| 2 | `LARP_D3D12_BACKGROUND=0`: the runtime's background shader/defrag threads are off | one call in `host.rs` | low | 30-150 ms of processor a frame in bursts, on other threads competing with the frame | **Port first** |
| 3 | `LARP_ARENA_KEEP=<MB>`: given-back arena pages stay committed instead of decommit + fresh commit | `pager.rs` | low-medium | fewer `VirtualFree`/commit round trips while streaming | **Port**, 256 MB |
| 4 | Audio: `LARP_OPUS=lib`, decoders reused, `LARP_APU_AHEAD`, `LARP_DSP_AHEAD`, `LARP_AUDIO_MIX_UNLOCK` | `larp-formats`, `larp-hle` | medium | decode + mix off the title's frame thread | **Port audio-side only if INPLACE lands** |
| 5 | `LARP_INFLATE=libdeflate`, `LARP_BCPACK_AVX2=1` | new `larp-deflate`, `bcpack_fast` | medium | fewer milliseconds in streaming decompression; byte-identical | Port after 2-3 |
| 6 | Thread placement: `THREADS_AUTO`, `CORES=smt`, `XLATE_PLACE=slow-first`, `CHAIN_PRIO=title`, `LOCK_BOOST`, `NO_BOOST`, `QOS=high` | `cpus.rs` (455) + `front.rs` | medium | measured by the reference as neutral-to-small on its own; useful only when cores are contended | Port the cheap process-wide parts only |
| 7 | `LARP_HEAP_AHEAD`, `LARP_HEAP_LOOKS=lean`, `LARP_MADE_YIELD`: the frame's pass over the view heap's buffer views runs ahead on its own thread | `heapahead.rs` (354) | medium | removes a once-a-frame scan from the submitter | Evaluate against `descriptor.rs` cost |
| 8 | `LARP_HOST_DEDUPE`, `LARP_TRIM`: skip state a host list already has; drop bookkeeping nothing reads | `host.rs`, `list.rs` | medium-high | per-draw saving, but touches the state model | Defer; measure first |
| 9 | `LARP_DEFER`, `LARP_REPLAY=lean`, `LARP_EXEC_HELP` | `defer.rs` (1521) + `list.rs`/`draw.rs`/`descriptor.rs` | **high** | moves translation off the title threads and cuts lock takes, but the fork's list model (cut at waits, pooled states, sendprep) is a different design | **Abort**: no merge base, would rewrite the recording core |
| 10 | `LARP_PATCH_CLZERO`, `LARP_INSN_RECORD`: rewrite the title's zeroing loops at first fault | `hle` code patching | **high** | small, and touches title code | Abort |
| 11 | `LARP_VIEW_LEAKS`, `LARP_VIEW_FINISH_GUARD` | `titleviews`/finish job | medium-high | long-session memory, not frame time | Later |
| 12 | `LARP_DRIVER_CACHE_TRIM`, `LARP_BACKBUFFER_BUDGET` | host/present | low-medium | VRAM headroom | Later |
| 13 | `LARP_WEATHER_FIX`, vibrance postfx, DLSS-RR | ported modules | low-medium | visuals / stability, not CPU | Separate visual PRs |
| 14 | `LARP_CARD_MARKS=lists`, shards, `HELD_LATELY`, `REGIONS_FAST`, `SPIN_YIELD`, `HOT_COUNTERS`, `DSTORAGE_SCRATCH` | — | — | the reference measured these as no gain | Skip; the fork also takes card timestamps only when profiling |

## Porting rules for this fork

- Default in code stays unchanged; the launchers turn a port on with a
  `LARP_*` switch, so a bad port can be rolled back without a rebuild.
- One switch, one commit, one PR.
- Each port keeps the reference's exact output: byte-identical copies,
  identical command streams where the reference claims it.
- Per-crate tests, then the full workspace, then a play test, before a
  `perf-stack/<sha>` release with both CPU baselines.

## Order

1. `LARP_D3D12_BACKGROUND=0` (launcher-gated, low risk).
2. `LARP_ARENA_KEEP=256` (launcher-gated, low risk).
3. `LARP_INPLACE=1` (contained to `inplace.rs` + the two hook sites; abort if
   the fork's section lifetime cannot be held safely).
4. Audio and storage work only if 1-3 measure clean.
