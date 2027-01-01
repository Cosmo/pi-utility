# Pi Utility

See what every pin and port of your Raspberry Pi can do, and choose how it starts.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/window-dark.png">
  <img src=".github/window-light.png" alt="A Raspberry Pi 5 in 3D with a name on every port, and a list of what they can do below.">
</picture>

## Pins and ports

- **Click a pin** to see its jobs, which program uses it, and whether it has voltage.
- **Search** for a name, a number or a signal such as SDA. The pins light up on the board.
- **Choose a port.** The board turns to it, and the right cable or card slides in.
- **Drag the board** to see it from every side. Scroll or pinch to get closer.
- **Connect an I²C device.** It appears with its name.

## Startup

- **Boot order.** Drag the disks into the order that your Raspberry Pi tries them.
- **EEPROM.** Change its settings, update it, or go back to an older version.
- **Hardware and startup settings.** Everything in plain words, with a checkbox for each. You see what changes before you save, and can keep a backup.

## Boards

- Raspberry Pi 5
- Raspberry Pi 500 and 500+
- Compute Module 5, with and without its IO Board

The app shows the board it runs on. To look at another one, use the menu at the bottom of the sidebar.

## Install

1. Download the newest version from [Releases](https://github.com/Cosmo/pi-utility/releases).
2. Open the zip file and drag the app to your Applications folder.
3. Open the app. macOS blocks it the first time, because it isn't signed with an Apple developer certificate.
4. Go to System Settings > Privacy & Security, scroll down and click Open Anyway.

Pi Utility needs macOS 26 or later:

| | Boards and startup files | Live information and EEPROM |
| --- | :---: | :---: |
| Raspberry Pi with [Pectin](https://github.com/Cosmo/pectin) | ✓ | ✓ |
| Mac with Apple silicon | ✓ | |

## Contribute

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to build the app and how to add an I²C device.

## Credits

- The 3D model of the Raspberry Pi 5 is from Raspberry Pi, under the [MIT License](Resources/BOARD-LICENSE.txt). Some of its parts are also in the models of the Compute Module 5 and its IO Board. All other models are made for this app.
- Thanks to Raspberry Pi for [rpi-eeprom](https://github.com/raspberrypi/rpi-eeprom). Pi Utility prepares changes to the EEPROM in the same format, and downloads the bootloader from there.

Raspberry Pi is a trademark of Raspberry Pi Ltd.

## License

[MIT](LICENSE)
