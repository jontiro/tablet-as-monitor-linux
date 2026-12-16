# tablet-as-monitor-linux

Use an Android tablet as an **extended second monitor** for a Linux laptop running Wayland,
**over a USB cable, with no internet connection**.

On Windows this is a one-click install (Samsung Second Screen, ASUS GlideX, spacedesk).
On Linux there is no single app for it, but the same pieces exist. This repository
documents how to put them together, with scripts and config examples, and includes a skeleton
for a custom Android client with S Pen pressure support.

> **Status: work in progress.** Only the USB networking step has been tested end to end.
> Everything marked *untested* below is a documented plan, not a verified recipe.
> Reports and pull requests are welcome.

## Why a cable alone is not enough

The tablet's USB-C port cannot **receive** a video signal, so plugging it into the laptop never
makes it a monitor. Instead:

1. The compositor gets an extra **virtual output** (a monitor that does not physically exist).
2. A **streaming server** captures that output, encodes it on the GPU and sends it.
3. A **client app** on the tablet decodes and shows the video, and sends touch/pen input back.

The cable only carries a local network (USB tethering) or an ADB tunnel between the two.

## Status

| Step | What | Status |
| --- | --- | --- |
| 1 | USB tethering with a NetworkManager profile that never takes the default route | ✅ Tested |
| 2 | HEVC encoding on the GPU with `ffmpeg` + VAAPI (test pattern) | ✅ Tested |
| 3 | Virtual output at runtime: generated EDID + forced connector (`force-output.sh`) | ✅ Tested |
| 3b | Virtual output at boot (kernel `video=` + EDID) or an HDMI dummy plug | ⚠️ Untested |
| 4 | Streaming with Sunshine (laptop) + Moonlight (tablet) | ⚠️ Untested |
| 5 | Screen capture with `ffmpeg` `kmsgrab` | ⚠️ Untested |
| 6 | Custom Kotlin client (video + touch + S Pen) | 🚧 Skeleton, never compiled (its NAL splitting logic was checked against a real stream through a Python port) |

Tested environment: Samsung Galaxy Tab S7 FE (USB 2.0), Debian, niri 26.04,
AMD Radeon 880M/890M (Strix Point), Linux 7.2.

## Requirements

- A Linux laptop with a Wayland compositor. The guide uses [niri](https://github.com/YaLTeR/niri);
  any compositor that can configure outputs works with small changes.
- A GPU with VAAPI encoding (AMD or Intel; NVIDIA needs NVENC instead).
- NetworkManager (`nmcli`) for the USB tethering profile.
- An Android tablet with USB tethering (*Mobile Hotspot and Tethering › USB tethering*)
  or USB debugging enabled.
- Internet **once**, to install packages and the tablet app. Running it needs none.

## Quick start

```sh
git clone https://github.com/jontiro/tablet-as-monitor-linux
cd tablet-as-monitor-linux

# 1. Plug in the tablet and turn on USB tethering on it, then:
./scripts/check-setup.sh            # read-only diagnostics
./scripts/setup-usb-tether.sh       # creates the NetworkManager profile

# 2. Check that GPU encoding works (no tablet needed):
./scripts/stream-ffmpeg.sh --selftest

# 3. Create a 2560x1600 virtual monitor on an unused HDMI connector (no reboot):
./scripts/make-edid.py 2560 1600 -o tablet-2560x1600.bin
sudo ./scripts/force-output.sh on HDMI-A-1 tablet-2560x1600.bin
```

Then follow the guides in order:

1. [USB connection without internet](docs/1-connection.md) ✅
2. [Virtual output](docs/2-virtual-output.md) ✅
3. [Streaming with Sunshine + Moonlight](docs/3-streaming.md) ⚠️
4. [Compositor setup (niri)](docs/4-niri.md) ⚠️
5. [Custom client and protocol](docs/5-custom-client.md) 🚧

## Repository layout

| Path | Contents |
| --- | --- |
| `docs/` | Step-by-step guides |
| `scripts/check-setup.sh` | Read-only diagnostics: tablet, network, routes, outputs, tools |
| `scripts/setup-usb-tether.sh` | NetworkManager profile for the tablet's USB network |
| `scripts/make-edid.py` | EDID generator for a virtual monitor of any resolution (VESA CVT-RB) |
| `scripts/force-output.sh` | Turn an unused connector into a virtual monitor at runtime, and back |
| `scripts/stream-ffmpeg.sh` | HEVC stream over TCP (test pattern or screen capture) for the custom client |
| `config/` | Example `niri` and Sunshine configuration |
| `android/` | Kotlin client skeleton (Gradle project, no dependencies besides Kotlin) |

## Connection options

| Method | Works for | Notes |
| --- | --- | --- |
| USB tethering | Sunshine/Moonlight, VNC, custom client | Recommended. ~1.5 ms round trip measured over USB 2.0 |
| ADB over USB (`adb reverse`) | VNC, custom client (TCP only) | Does **not** work for Moonlight: its video uses UDP |
| Wi-Fi hotspot from the laptop | Everything | No cable, but the laptop cannot join another Wi-Fi meanwhile |

## Known limitations

- Expect 10–30 ms of added latency: fine for documents, chat and terminals; noticeable for
  games or drawing.
- With Moonlight, touch acts as a mouse. True touch and pen pressure need the custom client.
- The virtual output stays on when the tablet is unplugged; turn it off with
  `niri msg output <NAME> off`.

## License

[MIT](LICENSE)
