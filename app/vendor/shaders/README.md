# Optional upscaler shaders

The player's **Picture quality** menu turns these modes on when the file is in this folder.
Without them the menu shows "not installed" and offers Standard / Sharp only.
They are mpv GLSL user shaders, so they work on Windows and macOS (any GPU).

| Mode | File | Source | License |
|---|---|---|---|
| AMD FSR | `FSR.glsl` | https://gist.github.com/agyild/82219c545228d70c5604f865ce0b0ce5 | MIT (AMD) |
| NVIDIA Image Scaling | `NVScaler.glsl` | https://gist.github.com/agyild/7e8951915b2bf24526a9343d951db214 | MIT (NVIDIA) |
| AI super resolution | `FSRCNNX_x2_8-0-4-1.glsl` | https://github.com/igv/FSRCNN-TensorFlow/releases/tag/1.1 | LGPL-3.0: ship unmodified, with the license text |

Read a shader before adding it; it runs on the GPU inside the player.
