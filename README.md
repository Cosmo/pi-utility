# Pi Utility

See what every pin and port of your Raspberry Pi can do, and choose how it starts.

Pi Utility is a Mac app that shows your Raspberry Pi in 3D. Click a pin or a port to find out what it's for, what's connected to it, and which wire goes where. You can also change the boot order, update the EEPROM, and turn on hardware such as I²C, without editing a file.

It's made for a Raspberry Pi that runs macOS with [Pectin](https://github.com/Cosmo/pectin). On any other Mac with Apple silicon, you can explore the boards and prepare the startup files.

---

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/window-dark.png">
  <img src=".github/window-light.png" alt="A Raspberry Pi 5 in 3D with a name on every port, and a list of what they can do below.">
</picture>

## Pins

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/pins-dark.png">
  <img src=".github/pins-light.png" alt="The header of a Raspberry Pi 5. One pin is blue, and a window next to it lists its seven functions.">
</picture>

- **Click a pin** to see its jobs, which program uses it, and whether it has voltage.
- **Search** for a name, a number or a signal such as SDA. The pins light up on the board.
- **Connect an I²C device.** It appears with its name.

## Ports

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/ports-dark.png">
  <img src=".github/ports-light.png" alt="The HDMI ports of a Raspberry Pi 5 from close up. One cable is plugged in, another one waits in front of its port.">
</picture>

- **Choose a port.** The board turns to it, and the right cable or card slides in.
- **Drag the board** to see it from every side. Scroll or pinch to get closer.

## EEPROM

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/eeprom-dark.png">
  <img src=".github/eeprom-light.png" alt="The boot order as a list: microSD card, USB drive, NVMe SSD and network, each with a checkbox.">
</picture>

- **Boot order.** Drag the disks into the order that your Raspberry Pi tries them.
- **Settings.** Choose how the bootloader uses power, disks and the network.
- **Versions.** Update the EEPROM, or go back to an older version. Your settings stay.

## Hardware and startup

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/settings-dark.png">
  <img src=".github/settings-light.png" alt="The Hardware page. Raspberry Pi 5 is selected, and I²C, SPI and the serial port are on.">
</picture>

- **Plain words.** The settings in config.txt and cmdline.txt, with a checkbox for each.
- **One or several boards.** Choose which models a change is for.
- **Safe to try.** You see what changes before you save, and can keep a backup.

## Boards

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/boards-dark.png">
  <img src=".github/boards-light.png" alt="Raspberry Pi 5, 500 and 500+ next to each other, and a Compute Module 5 that floats above its IO Board.">
</picture>

Pi Utility shows the Raspberry Pi it runs on. To look at another one, use the menu at the bottom of the sidebar. The Compute Module 5 is there with and without its IO Board.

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
