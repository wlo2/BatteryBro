<h1 align="center">BatteryBro</h1>

<p align="center">
  A native macOS menu bar app that shows the battery level of <b>each half</b> of a split ZMK keyboard with a USB dongle.
</p>

<p align="center">
  <img src="docs/panel.png" alt="The BatteryBro panel: a battery for each half with its percentage inside, notification settings, and options" width="300">
</p>

## Features

- A battery for each half with the percentage inside. It turns green with a bolt while charging, and red when low.
- The levels in the menu bar, or only an icon. Both turn red when a half is low.
- Low battery notifications: below 5–50%, for either half or only when both are low, repeated every 30 minutes to once a day. They say which half is low.
- A notification when a half is fully charged, which is when its charger stops. Unplugging it just before that can also trigger it.
- Statistics for each half: battery health, days per charge, days left and time to a full charge. They can be moved to another Mac.
- Open at login.

The levels move in steps of 5%, because the voltage they come from is too rough for single percents.

BatteryBro reads only the battery interfaces of the dongle, never its keyboard interface.

## Statistics

Click the menu bar icon, then **Statistics…**

<p align="center">
  <img src="docs/statistics.png" alt="The Statistics window with sample data: battery health, days per charge, days left and time to full charge for each half, with Export, Import and Reset buttons" width="560">
</p>

BatteryBro learns these from how each half drains and charges. Until it has seen enough, a figure says **Learning…** and what it still needs.

| Figure | What it means | Needs |
|--------|---------------|-------|
| Level | The share of its running time that a half still has. Before calibration, it is the level ZMK reports. | About one full cycle, in one go or in parts |
| Lasts on a full charge | Days from full to empty in your normal use, nights and weekends included | A quarter of a charge; rough until the level is calibrated |
| Left on this charge | Days until the half is empty | The same |
| Time to full charge | From the current level, if you plug it in now or while it charges | One charge watched from start to full |
| Battery health | How long the latest full charges took compared with the first ones. The charger supplies a fixed current, so a worn battery is full sooner. | Six full charges |

Limits:

- BatteryBro only learns while it runs, the Mac is awake and the dongle is connected.
- Battery health is relative to when you started using BatteryBro, not to a new battery.
- Unplugging a half just before it is full can count as a full charge.
- The estimates are tested with a simulated battery. They have not been compared with measurements of a real one yet.

To move the statistics to a new Mac, click **Export…** on the old one and **Import…** on the new one. An import replaces what the new Mac has learned so far. Your settings are not part of the file, so turn on **Swap left and right** again if you need it.

**Reset…** forgets the statistics of both halves, for example after replacing the batteries.

The history is kept in `~/Library/Application Support/BatteryBro/history.json`.

## Firmware

The dongle has to report each half over USB. ZMK can't do this yet: it needs [zmkfirmware/zmk#3458](https://github.com/zmkfirmware/zmk/pull/3458), which is still open. The [`totem-dongle-battery`](https://github.com/wlo2/zmk/tree/totem-dongle-battery) branch has that PR and fixes for the two firmware problems under [Known issues](#known-issues).

Options for the dongle:

```
CONFIG_ZMK_SPLIT_BLE_CENTRAL_BATTERY_LEVEL_FETCHING=y
CONFIG_ZMK_BATTERY_PROXY=y
CONFIG_ZMK_BATTERY_PROXY_REPORT_LOWEST_CHARGE=n
CONFIG_ZMK_BATTERY_REPORTING_USB=y
CONFIG_ZMK_BATTERY_REPORTING_USB_SEPARATE_INTERFACES=y
CONFIG_USB_HID_DEVICE_COUNT=3
```

All three boards also need `CONFIG_ZMK_BATTERY_REPORTING=y`, and the dongle needs a `zmk,battery-proxy` devicetree node. [This TOTEM config](https://github.com/wlo2/zmk-totem-dongle) is a complete example, including the charging status of a XIAO nRF52840.

BatteryBro looks for ZMK's default USB IDs (1D50:615E). It has only been tested with that TOTEM.

## Known issues

- **Left and right are swapped.** The dongle numbers the halves in the order they were paired and can't tell which is which. Turn on **Swap left and right**.
- **A half connects and shows its level, but its keys do nothing.** This can happen after flashing a half with firmware that adds battery reporting, because the dongle still uses the half's old Bluetooth layout. Replug the dongle. The fix is proposed in [zmkfirmware/zmk#3603](https://github.com/zmkfirmware/zmk/pull/3603).
- **The level stands still while a half charges.** ZMK stops measuring 30 seconds after the last key press, also on a charger. Press a key on that half to get a new level.
- **The dongle wakes a sleeping Mac.** With #3458 alone, a battery report can do this, for example when a half switches off. The fix is proposed in [zampierilucas/zmk#1](https://github.com/zampierilucas/zmk/pull/1), and [zampierilucas/zmk#2](https://github.com/zampierilucas/zmk/pull/2) sends the levels again once the Mac is awake.

## Install

Requires macOS 13 or later on Apple silicon.

1. Download `BatteryBro.zip` from the [latest release](https://github.com/wlo2/BatteryBro/releases/latest), unzip it and move BatteryBro to Applications.
2. The app is not notarized by Apple, so macOS blocks it the first time. Open **System Settings → Privacy & Security** and click **Open Anyway**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/BatteryBro.app
```

If the icon is hidden behind the notch, open the app again to show the panel.

If macOS refuses **Open at login**, remove BatteryBro from Login Items in System Settings and try again.

## Development

Needs the Xcode command line tools, or all of Xcode to change the app icon.

```bash
./build.sh          # builds build/BatteryBro.app
./build.sh release  # the same, plus build/BatteryBro.zip
./build.sh test     # tests, including a simulated battery
./build.sh preview  # draws the interface with sample data to build/*.png
./build.sh icon     # compiles Icon/AppIcon.icon after a change
build/BatteryBro.app/Contents/MacOS/BatteryBro --watch 10  # prints the raw reports
```

## License

GPL-3.0, see [LICENSE](LICENSE).
