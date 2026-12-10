# What the fork is doing at run time

Working notes from play tests of this fork on the test PC (Windows 11, RTX 4070,
Ryzen 5 7600, Series S preset, existing warm cache). Everything here is read out
of the run's log with `analyze-log.ps1`; nothing is guessed. Nothing in this file
is user-facing.

## The two runs this is based on

| Log | Launcher | fps (last 12 samples) | ms/frame | draws | card busy |
|---|---|---|---|---|---|
| `larp-seriess-kbm-20261210-010517.log` | Series S, keyboard+mouse | 38.6 | 26.3 | 4,255 | 93% |
| `larp-seriess-xbox-20261210-011355.log` | Series S, gamepad (xbox prompts) | 31.9 | 31.5 | 8,652 | 87% |

Both runs: menu/title at 60 fps (16.7 ms) and then the streaming-heavy in-world
scene at 30-40 fps. Frame pacing in the KBM run: median 30.7 ms, 95th 37.7 ms,
99th 39.8 ms, longest 40.0 ms over 163 frames; the second window median 30.9,
95th 42.4, 99th 51.7, longest 62.4 ms over 159 frames. Card memory grew 645 MB
to 6,690 MB of an 11,242 MB budget during the run, with 779 MB of host copies
of title memory alive. Jobs: `CopiesHeap 63/3/18 ms` (runs/mean/most), `Arena`
and `UploadHeap` with nothing failed. RAM above its floor. `shader_cache_misses=0`,
`created_without_blob=0`: the pipeline blob cache is doing its job, nothing is
translated to disk at run time.

So: **the scene is card-bound, not processor-bound** (prepare is 5-7 ms of a
26-31 ms frame). The wins left on this machine are on the card side of the
frame or in the number of draws (4,255 to 8,652 a frame), not in the CPU work
the bandaid ports target.

## Issues found, by what the log says

### 1. Audio: no output at all (P1, user-visible)

```
WARN larp::hooks: audio: the title found no audio output it could use and runs
without sound (it may stay silent until the playback device changes or the
game restarts)
```

Once per run, at exit. The title runs the whole session mute. The hook is
`aud_engine_set_no_output_q` in `apps/larp/src/hooks.rs`, which reports the
title's own decision, so the layer is only the messenger: the title did not find
a device it could open. Not seen in earlier runs of older builds on this PC, so
it is worth reproducing (`LARP_AUDIO_*` switches, another playback device)
before changing anything.

### 2. Indirect executions dropped (P2, fidelity)

```
WARN larp_gpu::list: indirect execution: dropped (said once per signature)
  stride=12 args=[[10, 0, ...]] max=1 address=Some("0x148c02320") counted=false
```

Three times in the KBM run (strides 12, 20 and 16: mesh dispatch, indexed draw,
draw). `list.rs::execute_indirect` records one per signature and drops what the
host cannot run: the kind has to match the bound pipeline (`draw.rs::execute_indirect`
`matches_kind`: mesh needs a mesh pipeline, dispatch needs a compute one) and the
host pipeline has to exist. Three per four minutes is small, but a dropped
indirect draw is missing geometry, and the only reason recorded is "pipeline
mismatch" or "no pipeline" without saying which in a release build.

Next step is already prepared: `D:\Games\Larp\3-Play-SeriesS-KBM-diag.bat` runs
the shipped diagnostics binary, whose frame reports carry `take_drops()` with the
reason and the pipeline's shader hashes, so the next session names the reason.
(The diag launcher is a local file, not part of the repo's launcher set.)

### 3. Title view slots past the provided region (P3, probably benign)

```
WARN larp_gpu::descriptor::host: host view heap: title slots past 606782 read a
null slot count=1245184 end=606782
```

The title reads view slots past the end the layer gives it (606,782 of a
1,245,184-slot heap) and gets the null slot. Needs a look at
`probe_view_limit()` (`manifest.rs::translation_settings` hashes the same
limits) to say whether the boundary is set too small or the title's read is
genuinely out of range. Nothing visible was reported missing in the run.

### 4. No SDL3 (P3, feature gap)

```
WARN larp_hle::modules::gameinput: host pads: from XInput, which sees no
DualShock 4 or DualSense: SDL3.dll not loaded from D:\Games\Larp\bin\SDL3.dll
(os error 126); LARP_SDL_PATH names its folder
```

The release does not ship `SDL3.dll`, so DualShock 4 / DualSense pads are not
seen and pads come from XInput (Xbox pads work). Either ship the DLL in the
release zip or say in the launcher README that DS4/DualSense needs
`LARP_SDL_PATH`.

### 5. Settings the layer overrides at start (P3, noted, not a bug)

```
settings the title's first settings apply: ours put in: frame_rate 60 (the
title's 30), desired_fps 60 (the title's 30), object_detail_distance 0.5 (the
title's 1)
```

The layer's first settings replace three of the title's own. `object_detail_distance`
at half means less object detail than the title asks for: that is a deliberate
perf choice in this fork, but it is the one line in the log that changes how the
game looks, so it stays on the list.

## Not issues

- `host DLL: outside the host policy, refused dll="rpcrt4.dll"` - the layer
  refusing a host DLL the title asked for; it is the policy working.
- `pipeline warm manifest: ... written anew` on the first run of each new build
  and on each launcher switch - fixed for the launcher switch by #24 (the input
  knobs no longer key the identity); the first-run-of-a-new-build case is the
  executable hash and stays.
- `LARP_D3D12_BACKGROUND=0` doing nothing without Developer Mode (#22).
- SDL/XInput pad gaps for Xbox pads.

## How we work: you play, I read the log

1. You run a launcher (the diag one when we are chasing a drop reason) for a
   few minutes in the scene we care about, then close it. Nothing else to do.
2. I run `analyze-log.ps1 -Newest 1` on the log it wrote, plus the targeted
   greps the issue needs, and answer with: what the run did, what changed, and
   what to try next.
3. Anything that looks like a fix becomes one small PR against `Yahiake/larpicity`
   with the log line as evidence, one change per PR so history stays clean.
4. Bandaid stays the reference: when a fix is proposed we check what its tree
   does about the same thing (`D:\Games\repos\bandaid`), and `bandaid-port-matrix.md`
   carries why a port is taken, deferred or dropped.

## Open questions for the next sessions

- Does the audio warning follow the machine (another playback device) or the
  build? Reproduce with the diag build and, if it repeats, check what device
  the title asks for.
- What are the three dropped indirect signatures? The diag run answers it.
- Is 606,782 the right title view-heap boundary, or is the layer short-changing
  the title by ~640k slots?
- Card-bound at 30-40 fps: the lever left is draws per frame, so the next port
  candidate is not a CPU-work cut. Bandaid's answer to draw count is
  `LARP_HOST_DEDUPE`/`LARP_TRIM` (matrix rows 8 and 14), which the matrix
  already defers as "measure first".
