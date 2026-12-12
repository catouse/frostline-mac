[← Frostline](../README.md) · **English** · [简体中文](verification.zh-CN.md)

# Verification and performance

## Run the checks

From the repository root, run the unit tests and the desktop check separately.

```sh
swift test
./Scripts/verify-desktop.sh
```

The [unit tests](../Tests) use fixed random seeds, simulated windows and isolated preferences. They cover window occlusion and restoration, brushing and shaking off snow, plow paths, blizzard timing, snooze deadlines, scheduled plowing and displays with different scale factors.

The [desktop check](../Scripts/verify-desktop.sh) opens two temporary windows on your desktop, runs the snow overlay and reports frame rates and CPU and GPU timings. The windows close automatically. To include the launch and quit checks, [build the app](../Scripts/build.sh) first and quit any running copy of Frostline.

## Recorded results

These measurements come from an earlier local run on an **Apple M2 Max running macOS 27.0.1**. The two displays rendered simultaneously at 2× scale.

| Display | Desktop size | Refresh rate | Balanced render size | Battery render size |
| --- | ---: | ---: | ---: | ---: |
| Built-in | 1728 × 1117 pt | 120 Hz | 3456 × 2234 px | 1728 × 1117 px |
| LG external | 2560 × 1440 pt | 144 Hz | 5120 × 2880 px | 2560 × 1440 px |

### Rendering

Each sample lasted four seconds and used an optimized build with the app’s simulation and rendering code. **Combined fps** counts frame submissions across both displays. A reading of 120 fps corresponds to about 60 fps per display.

| Mode | Weather | Particles | Combined fps | CPU P95 | GPU P95 | Process CPU | GPU active |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Balanced | Snowfall | 770–1,115 | 120.2 | 0.59 ms | 1.43 ms | 12.5% | 6.8% |
| Balanced | Blizzard | 4,740–4,808 | 120.2 | 1.50 ms | 1.68 ms | 14.8% | 9.4% |
| Battery | Snowfall | 1,169–1,199 | 58.7 | 0.36 ms | 0.20 ms | 5.6% | 0.8% |
| Battery | Blizzard | 4,737–4,814 | 58.7 | 1.50 ms | 0.67 ms | 7.0% | 1.3% |

Particle counts span the whole desktop. CPU and GPU frame times are measured separately at the 95th percentile. Process CPU uses one core as 100%. GPU active is the total time spent executing Frostline’s Metal commands divided by the sample duration.

With **Foreground snow** enabled, two additional Balanced blizzard samples on the same displays gave these results.

| Flake density | Buildup rate | Particles | CPU P95 | GPU P95 |
| ---: | ---: | ---: | ---: | ---: |
| 50% (default) | 50% (default) | 7,439 | 2.05 ms | 3.32 ms |
| 100% | 100% | 10,119 | 1.54 ms | 2.33 ms |

### Snow accumulation

At **10% accumulation**, an exposed ledge gained roughly one menu bar’s height of snow per hour. The simulations used fixed seeds and regular snowfall, with natural shedding enabled and plowing off.

| Setup | Accumulation | Measured depth |
| --- | ---: | --- |
| Built-in display, center of a 600 pt ledge, 33 pt menu bar | 10% | 8.17 pt at 15 min, 16.63 pt at 30 min, 32.67 pt at 1 hr |
| Both displays, heavier snow after 2 min idle | 10% | After 1 hr, 32.50 pt on the built-in display and 29.58 pt on the LG, with 33 pt and 30 pt menu bars respectively |
| Built-in display, center of a full-width ledge | 1% | 3.28 pt at 1 hr, 32.73 pt at 10 hr |

Separate simulations tested the default foreground settings with background snow enabled and wind at 30%. Across six fixed seeds, each run for 60 seconds, the visible flake count in front of a window was **50.5%** of the count in an equal area of open sky. A lower ledge collected **50.5%** as much snow as an upper ledge of the same width.

### Desktop behavior

- All 32 unit tests passed. Automated tests covered mixed display scaling and display removal.
- Two overlapping windows preserved their stacking order, received clicks through the overlay and passed minimize and restore checks. A window kept its snow when moved to the external display.
- Once the snow melted during snooze, Frostline submitted **zero frames** and made **zero window queries** over two seconds.
- Launch Services started the Release app. Opening it again reused the same process. Quitting removed both overlays.
- The login item check read the existing status and left the setting unchanged.
