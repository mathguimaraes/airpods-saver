# AirPods Saver

A small Mac menu bar app that turns off power-hungry AirPods features when they connect.

**[Website](https://mathguimaraes.github.io/airpods-saver/)**

<img src="docs/panel.png" width="290" alt="The AirPods Saver panel, shown with sample data">

## What it does

- Turns noise control (ANC, Transparency, Adaptive) off
- Turns “Hey Siri” on the AirPods off
- Moves the default microphone off the AirPods
- Works with AirPods 3, AirPods 4, AirPods Pro (1, 2 and 3) and AirPods Max, with a separate history per model
- Shows left, right and case battery, with an optional percentage in the menu bar
- Predicts time left from your own drain rate, and keeps a history so you can see the trend
- Lists the features it can't change, so you can turn them off by hand

## Install

[Download the app](https://github.com/mathguimaraes/airpods-saver/releases/latest/download/AirPodsSaver.zip) (macOS 15 or later, notarized), unzip it and drag it to Applications.

Or build it with Apple's command line tools (`xcode-select --install`):

```bash
git clone https://github.com/mathguimaraes/airpods-saver.git
```

```bash
./airpods-saver/build.sh
```

```bash
open ~/Applications/"AirPods Saver.app"
```

Allow Bluetooth access when asked, then turn on **Start at login** in the panel.

## Good to know

- Developed on macOS 27 on Apple silicon with AirPods 4 (ANC). Support for the other models is new and untested on real hardware, as are other macOS versions and Intel Macs. Reports are welcome.
- On AirPods Pro 2 and Pro 3 you may need to enable Off Listening Mode in the AirPods settings.
- It uses undocumented IOBluetooth properties, so a macOS update can break it. It can't go on the Mac App Store as it is.
- Settings changed on the AirPods can stay changed on your other devices. The app does not restore them.
- Time left and history are estimates, not a battery health reading.
- History is stored only on your Mac, in `~/Library/Application Support/AirPodsSaver/`. The log is `~/Library/Logs/AirPodsSaver.log`. The app makes no network requests.

## License

[MIT](LICENSE). Not affiliated with or endorsed by Apple. AirPods is a trademark of Apple Inc.
