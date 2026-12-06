# Upscaler shaders

The player's **Picture** menu offers these upscaling modes next to Standard and Sharp. The app ships them; if a
file is missing, its row shows "not installed" and the player falls back to Sharp.
They are mpv GLSL user shaders (libplacebo), so they work on Windows and macOS with any GPU.

| Mode | File | Source (fetched 2026-12-07) | License |
|---|---|---|---|
| AMD FSR | `FSR.glsl` | https://gist.github.com/agyild/82219c545228d70c5604f865ce0b0ce5 | MIT (AMD), notice at the top of the file |
| NVIDIA Image Scaling | `NVScaler.glsl` | https://gist.github.com/agyild/7e8951915b2bf24526a9343d951db214 | MIT (NVIDIA), notice at the top of the file |
| AI super resolution | `FSRCNNX_x2_8-0-4-1.glsl` | https://github.com/igv/FSRCNN-TensorFlow/releases/tag/1.1 | LGPL-3.0, shipped unmodified; text in `LICENSE-LGPL-3.0.txt` (it builds on the GPL-3.0 in the repo's `LICENSE`) |

Each one only runs when the picture is being enlarged (its `//!WHEN` lines): FSR up to 2x per side, then mpv's
scalers take over; FSRCNNX when the picture grows by more than 1.3x.

Read a shader before adding or updating it: it runs on the GPU inside the player. These were read in full
(texture reads and arithmetic only) and checked in the real render path: every pass registers with libplacebo on
OpenGL, the picture changes, and no frames are dropped on a 640x360 to 1920x1080 test.
