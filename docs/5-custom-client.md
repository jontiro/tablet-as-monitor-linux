# 5. Custom client and protocol

**Status: 🚧 skeleton.** The Android project in [`android/`](../android) has never been compiled
or run. The laptop side of stage 1 (`scripts/stream-ffmpeg.sh`) is tested with a desktop
client; the input server does not exist yet.

## Why a custom client

Moonlight treats the tablet's pen as a mouse. A dedicated client can send **pen pressure**
(and later tilt) to the laptop, where it becomes a virtual drawing tablet through `uinput`.
niri then confines it to the tablet's output with `tablet { map-to-output … }`. The result is a
second monitor that also works as a pressure-sensitive drawing tablet.

The app does only two things: show the video the laptop sends, and send touch and pen input
back. Capture and encoding stay on the laptop.

## Stages

| Stage | Laptop | Tablet | Status |
| --- | --- | --- | --- |
| 1. Video over TCP through ADB | `stream-ffmpeg.sh` (`kmsgrab` → `hevc_vaapi` → TCP) | Decode and display | Laptop side tested; app untested |
| 2. Touch back | Small C server that injects events with `uinput` | Send normalized touch events | App side sketched; server not written |
| 3. Pen pressure | Virtual drawing tablet in `uinput` | Send stylus events with pressure | App side sketched |
| 4. UDP over USB tethering | Custom C server with framed packets | Same app, UDP transport | Not started |

## Try stage 1

On the laptop:

```sh
adb reverse tcp:5555 tcp:5555      # video
adb reverse tcp:5556 tcp:5556      # input (stage 2)
./scripts/stream-ffmpeg.sh --test  # test pattern; drop --test to capture the screen
```

Build and install the app (needs the Android SDK; see [`android/README.md`](../android/README.md)),
then start it:

```sh
adb shell am start -n io.github.jontiro.tabletmonitor/.MainActivity
```

Over USB tethering instead of ADB, pass the laptop's IP on the cable:

```sh
adb shell am start -n io.github.jontiro.tabletmonitor/.MainActivity --es host 10.0.0.2
```

| Extra | Type | Default |
| --- | --- | --- |
| `host` | string | `127.0.0.1` |
| `video_port` | int | `5555` |
| `input_port` | int | `5556` |
| `width`, `height` | int | `2560`, `1600` |

## Video protocol (stage 1)

Raw HEVC in Annex-B format (NAL units separated by `00 00 01` / `00 00 00 01` start codes) over
a TCP connection: exactly what `ffmpeg -f hevc` writes. The client splits the byte stream into
NAL units and feeds them to `MediaCodec`, flagging VPS/SPS/PPS (types 32–34) as codec config.
Parameter sets repeat on every keyframe (`dump_extra`), so a client can join at any time and
waits at most one keyframe interval (2 s).

Known cost: a NAL unit is only complete when the next start code arrives, which adds up to one
frame of latency. Stage 4 replaces this with length-prefixed frames.

## Input protocol (stages 2–3)

A TCP connection from the tablet to the laptop carrying fixed 16-byte messages,
little-endian:

| Offset | Size | Field | Values |
| --- | --- | --- | --- |
| 0 | u8 | action | 0 down, 1 move, 2 up, 3 hover, 4 cancel, 5 hover exit |
| 1 | u8 | tool | 0 finger, 1 stylus, 2 eraser, 3 mouse |
| 2 | u8 | pointer id | Android pointer id, 0–255 |
| 3 | u8 | buttons | bit 0 stylus primary button, bit 1 stylus secondary button |
| 4 | f32 | x | 0.0–1.0, left to right of the video |
| 8 | f32 | y | 0.0–1.0, top to bottom of the video |
| 12 | f32 | pressure | 0.0–1.0 |

Coordinates are normalized to the video surface, which the client stretches over the whole
screen, so they map one-to-one onto the virtual output.

## Languages

| Part | Language | Notes |
| --- | --- | --- |
| Capture, encoding, transport, input injection (laptop) | C | `libdrm` (KMS), `libva` or `libavcodec`, POSIX sockets, `uinput` |
| Client (tablet) | Kotlin | `MediaCodec` already uses the hardware decoder; no NDK needed |
| Virtual outputs inside niri | Rust | Would remove the need for step 2; not planned yet |
