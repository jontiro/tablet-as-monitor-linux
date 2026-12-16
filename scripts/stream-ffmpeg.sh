#!/usr/bin/env bash
# HEVC stream for the custom Android client (stage 1, see docs/5-custom-client.md).
#
# Encodes on the GPU with VAAPI and serves raw Annex-B HEVC over TCP.
# The tablet connects to it, either through `adb reverse` or over USB tethering.
#
# Modes:
#   --selftest   Encode 3 s of a test pattern to a temp file and check it. No network, no tablet.
#   --test       Serve a moving test pattern (no screen capture, no root needed).
#   (default)    Capture the screen with kmsgrab and serve it.
#                kmsgrab needs CAP_SYS_ADMIN: run with sudo, or once:
#                sudo setcap cap_sys_admin+ep "$(command -v ffmpeg)"
#
# Environment (defaults in brackets):
#   PORT [5555]  WIDTH [2560]  HEIGHT [1600]  FPS [60]  BITRATE [20M]
#   RENDER_NODE [/dev/dri/renderD128]  CARD [/dev/dri/card0]
#   CRTC_ID [unset: first active CRTC] - pick the virtual output's CRTC (see `drm_info`)
set -euo pipefail

PORT="${PORT:-5555}"
WIDTH="${WIDTH:-2560}"
HEIGHT="${HEIGHT:-1600}"
FPS="${FPS:-60}"
BITRATE="${BITRATE:-20M}"
RENDER_NODE="${RENDER_NODE:-/dev/dri/renderD128}"
CARD="${CARD:-/dev/dri/card0}"
MODE="capture"

case "${1:-}" in
    --selftest) MODE="selftest" ;;
    --test) MODE="test" ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    "") ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
esac

command -v ffmpeg >/dev/null || { echo "ffmpeg not found." >&2; exit 1; }

# Low-latency HEVC: no B-frames, a keyframe every 2 s, and parameter sets
# (VPS/SPS/PPS) repeated on every keyframe so a client can join at any time.
ENCODE=(
    -c:v hevc_vaapi -bf 0 -g "$((FPS * 2))"
    -b:v "$BITRATE" -maxrate "$BITRATE"
    -bsf:v dump_extra=freq=keyframe
)
SERVE=(-f hevc -flush_packets 1 "tcp://0.0.0.0:${PORT}?listen=1&tcp_nodelay=1")

# ffmpeg serves one client and exits when it disconnects: start it again so the
# tablet can reconnect. Ctrl+C stops the loop.
serve_forever() {
    local pid=""
    # Stop the running ffmpeg too, or it keeps the port open after we exit.
    trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; exit 0' INT TERM
    while true; do
        ffmpeg -nostdin -hide_banner -loglevel error "$@" &
        pid=$!
        wait "$pid" || true
        echo "Client disconnected; waiting for the next connection on port $PORT..."
        sleep 0.5
    done
}
TEST_SOURCE=(-f lavfi -i "testsrc2=size=${WIDTH}x${HEIGHT}:rate=${FPS}")
UPLOAD=(-vaapi_device "$RENDER_NODE" -vf 'format=nv12,hwupload')

case "$MODE" in
    selftest)
        out="$(mktemp --suffix=.hevc)"
        trap 'rm -f "$out"' EXIT
        ffmpeg -hide_banner -loglevel error -y "${TEST_SOURCE[@]}" -t 3 \
            "${UPLOAD[@]}" "${ENCODE[@]}" -f hevc "$out"
        frames="$(ffprobe -v error -count_frames -select_streams v:0 \
            -show_entries stream=codec_name,width,height,nb_read_frames -of csv=p=0 "$out")"
        echo "Encoded with hevc_vaapi: $frames (codec,width,height,frames)"
        echo "Expected about $((FPS * 3)) frames. GPU encoding works."
        ;;
    test)
        echo "Serving a test pattern on TCP port $PORT (waiting for the tablet to connect)..."
        serve_forever -re "${TEST_SOURCE[@]}" "${UPLOAD[@]}" "${ENCODE[@]}" "${SERVE[@]}"
        ;;
    capture)
        echo "Capturing ${CRTC_ID:+CRTC $CRTC_ID of }$CARD on TCP port $PORT (waiting for the tablet to connect)..."
        serve_forever \
            -device "$CARD" -f kmsgrab ${CRTC_ID:+-crtc_id "$CRTC_ID"} -framerate "$FPS" -i - \
            -vf "hwmap=derive_device=vaapi,scale_vaapi=w=${WIDTH}:h=${HEIGHT}:format=nv12" \
            "${ENCODE[@]}" "${SERVE[@]}"
        ;;
esac
