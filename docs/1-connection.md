# 1. USB connection without internet

**Status: ✅ tested** (Galaxy Tab S7 FE, Debian, NetworkManager).

The cable carries a local network between laptop and tablet. No internet is involved.

## USB tethering (recommended)

1. Plug the tablet in with a USB-C cable that carries data.
2. On the tablet: *Settings › Connections › Mobile Hotspot and Tethering › USB tethering*.
3. On the laptop a new network interface appears, named `enx…` (driver `rndis_host` or
   `cdc_ncm`). Check it with:

   ```sh
   ./scripts/check-setup.sh
   ```

The Wi-Fi-only Galaxy Tab S7 FE does offer USB tethering. Measured round trip over USB 2.0:
about 1.5 ms.

## Fix the default route

When the tethering interface comes up, NetworkManager gives it a better route metric (100)
than Wi-Fi (600). From that moment **all of the laptop's internet traffic goes through the
tablet**. If the tablet has no internet, the laptop goes offline.

Android (Samsung at least) also uses a **new random MAC address every time tethering
starts**, so the interface is named `enx<MAC>` differently each time and a profile bound to
the MAC stops matching after a reconnect. `scripts/setup-usb-tether.sh` identifies the tablet
by its **USB serial number** instead:

1. A systemd `.link` file (`/etc/systemd/network/10-tablet0.link`, applied by udev, no
   systemd-networkd needed) gives the interface a fixed name, `tablet0`, only for that serial
   number. Other phones and Ethernet adapters keep their usual names.
2. A NetworkManager profile bound to `tablet0` sets `ipv4.never-default` and
   `ipv6.never-default`, so the cable is only used to talk to the tablet.

```sh
./scripts/setup-usb-tether.sh --dry-run   # show what it would do
./scripts/setup-usb-tether.sh             # do it (asks for sudo to write the .link file)
IFNAME=tab0 CON_NAME="My tablet" ./scripts/setup-usb-tether.sh enx0123456789ab   # custom names
```

The new name applies the next time the interface appears: turn USB tethering off and on
again on the tablet. `./scripts/check-setup.sh` then shows `tablet0` and the default route
via Wi-Fi.

To undo it:

```sh
sudo rm /etc/systemd/network/10-tablet0.link
nmcli connection delete "Android tablet USB"
```

## ADB over USB (alternative)

With *USB debugging* enabled, `adb reverse` forwards a TCP port from the tablet to the laptop:

```sh
adb reverse tcp:5555 tcp:5555
```

An app on the tablet that connects to `127.0.0.1:5555` reaches port 5555 on the laptop.
**It only forwards TCP.** It works for VNC and for the custom client, but not for Moonlight,
whose video travels over UDP.

## Wi-Fi hotspot from the laptop (alternative)

```sh
nmcli device wifi hotspot ssid TabletMonitor password "choose-a-password"
```

No cable needed. While it is active, the laptop's Wi-Fi cannot join another network.
