# 4. Compositor setup (niri)

**Status: ✅ defaults tested.** niri 26.04 picked up the virtual output with no configuration:
2560×1600 at 59.97 Hz, scale 1.75 (a 1462×914 logical desktop), placed next to the other
monitors. Moonlight's touch input worked without `map-to-output`, because Moonlight sends it as
an absolute mouse. Everything below is optional and untested.

Once the virtual output exists, configure it like any monitor. A full example is in
[`config/niri-tablet.kdl`](../config/niri-tablet.kdl).

```kdl
output "HDMI-A-1" {
    mode "2560x1600@60"
    scale 1.75
    position x=3840 y=0
}
```

- Check the real names and positions with `niri msg outputs` before setting `position`.
- A scale of 1.75–2 keeps text readable on a 12.4" screen.
- Optional: a named workspace with `open-on-output "HDMI-A-1"` for documentation or chat.
- Without the automatic service from [step 2](2-virtual-output.md#automatically-while-the-tablet-is-tethered),
  the virtual output stays on when the tablet is unplugged. A key can at least disable it in niri:

  ```kdl
  binds {
      Mod+Shift+T { spawn "niri" "msg" "output" "HDMI-A-1" "off"; }
  }
  ```

## Input from the tablet

Sunshine and the custom client create virtual input devices on the laptop. For touch and pen
devices, `map-to-output` keeps them on the tablet's output instead of the whole desktop:

```kdl
input {
    touch  { map-to-output "HDMI-A-1"; }
    tablet { map-to-output "HDMI-A-1"; }
}
```

Other compositors: sway can create a headless output with `swaymsg create_output` and skip
[step 2](2-virtual-output.md) entirely; Hyprland has `hyprctl output create headless`.
