# BatteryBro

A macOS menu bar app that shows the battery level of each half of a split ZMK keyboard that uses a USB dongle.

- The level of both halves in the menu bar, or just an icon. It turns red when a half is low.
- Notifications when a half, or both, fall below a level you choose, repeated as often as you choose.
- Statistics for each half: battery health, days per charge, days left, and time to a full charge.

It reads the battery interfaces of the dongle and never opens its keyboard interface.

## Firmware

The dongle has to report each half over USB, which needs [ZMK PR #3458](https://github.com/zmkfirmware/zmk/pull/3458) and these options on the dongle:

```
CONFIG_ZMK_SPLIT_BLE_CENTRAL_BATTERY_LEVEL_FETCHING=y
CONFIG_ZMK_BATTERY_PROXY=y
CONFIG_ZMK_BATTERY_PROXY_REPORT_LOWEST_CHARGE=n
CONFIG_ZMK_BATTERY_REPORTING_USB=y
CONFIG_ZMK_BATTERY_REPORTING_USB_SEPARATE_INTERFACES=y
CONFIG_USB_HID_DEVICE_COUNT=3
```

The PR also describes the `zmk,battery-proxy` and `zmk,battery-charge-status` devicetree nodes. BatteryBro looks for ZMK's default USB IDs (1D50:615E).

## Install

Requires macOS 13 or later and the Xcode command line tools.

```bash
./build.sh
```

Move `build/BatteryBro.app` to Applications and open it. If the halves are the wrong way round, choose **Swap Left and Right**.

## How the numbers work

ZMK turns the cell voltage into a percentage in a straight line from 3.45 to 4.2 V. A real cell does not drain in a straight line, so BatteryBro shows steps of 5% and learns the rest:

- **Level:** once about one full cycle has been seen, in one go or in parts, the level is the share of its running time that a half still has.
- **Days per charge and days left** come from how long a half took to fall through each 5% band, nights and weekends included. They are rough until the level is calibrated.
- **Time to full charge** comes from charges watched from start to full.
- **Battery health** compares the latest full charges with the first ones, after six of them. The charger supplies a fixed current, so a worn cell is full sooner. It is relative to when BatteryBro was first used, not to a new cell.

BatteryBro only learns while it runs, the Mac is awake and the dongle is connected. The history is kept in `~/Library/Application Support/BatteryBro/history.json`.

## Development

```bash
./build.sh test     # tests, including a simulated cell
./build.sh preview  # draws the interface with sample data to build/preview.png
build/BatteryBro.app/Contents/MacOS/BatteryBro --watch 10  # prints the raw reports
```
