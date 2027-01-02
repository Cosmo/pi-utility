# Pi Utility

See what every pin and port of your Raspberry Pi can do, and choose how it starts.

Use Pi Utility to find out where each wire goes, see what's connected to your Raspberry Pi, and change its boot order, EEPROM, and startup settings.

Live information and the EEPROM are available on a Raspberry Pi with [Pectin](https://github.com/Cosmo/pectin). On other Mac computers with Apple silicon, you can view the boards and edit startup files.

Click the gear at the bottom of the sidebar or press **⌘,** to switch between English, Simplified Chinese, and the system language. Changes take effect immediately.

点击侧边栏底部的齿轮或按 **⌘,** 打开设置，在“语言”中选择“简体中文”“English”或“跟随系统”。切换后立即生效，下次打开时会保留选择。

---

<a href="https://youtu.be/qTBR4Wt1q6M#gh-light-mode-only"><img src=".github/window-light.png" alt="Watch the video of Pi Utility. The picture shows a Raspberry Pi 5 in 3D with a name on every port."></a>
<a href="https://youtu.be/qTBR4Wt1q6M#gh-dark-mode-only"><img src=".github/window-dark.png" alt="Watch the video of Pi Utility. The picture shows a Raspberry Pi 5 in 3D with a name on every port."></a>

## Pins

<a href=".github/pins-light.png#gh-light-mode-only"><img src=".github/pins-light.png" alt="The header of a Raspberry Pi 5. One pin is blue, and a window next to it lists its seven functions."></a>
<a href=".github/pins-dark.png#gh-dark-mode-only"><img src=".github/pins-dark.png" alt="The header of a Raspberry Pi 5. One pin is blue, and a window next to it lists its seven functions."></a>

- **View the functions of a pin:** Click the pin. You also see what's using it, and whether it's on or off.
- **Find a pin:** Enter a name, number, or signal in the search field. Matching pins light up on the board. To look for only a pin number or only a GPIO number, enter `pin:7` or `gpio:7`.
- **Identify I²C devices:** Click I²C in the sidebar. Connected devices appear by name.

## Ports

<a href=".github/ports-light.png#gh-light-mode-only"><img src=".github/ports-light.png" alt="The HDMI ports of a Raspberry Pi 5 from close up. One cable is plugged in, another one waits in front of its port."></a>
<a href=".github/ports-dark.png#gh-dark-mode-only"><img src=".github/ports-dark.png" alt="The HDMI ports of a Raspberry Pi 5 from close up. One cable is plugged in, another one waits in front of its port."></a>

- **View a port:** Click the port in the sidebar. The board turns to it and shows the matching cable or card.
- **Rotate the board:** Drag it. To zoom, scroll or pinch.

## EEPROM

<a href=".github/eeprom-light.png#gh-light-mode-only"><img src=".github/eeprom-light.png" alt="The boot order as a list: microSD card, USB drive, NVMe SSD and network, each with a checkbox."></a>
<a href=".github/eeprom-dark.png#gh-dark-mode-only"><img src=".github/eeprom-dark.png" alt="The boot order as a list: microSD card, USB drive, NVMe SSD and network, each with a checkbox."></a>

- **Change the boot order:** Drag the disks into the order you want.
- **Change settings:** Choose options for power, disks, network, and troubleshooting.
- **Change the version:** Click Versions, then choose a newer or older version. Your settings stay the same.

## Hardware and Startup

<a href=".github/settings-light.png#gh-light-mode-only"><img src=".github/settings-light.png" alt="The Hardware page. Raspberry Pi 5 is selected, and I²C, SPI and the serial port are on."></a>
<a href=".github/settings-dark.png#gh-dark-mode-only"><img src=".github/settings-dark.png" alt="The Hardware page. Raspberry Pi 5 is selected, and I²C, SPI and the serial port are on."></a>

- **Change settings in config.txt and cmdline.txt:** Select or deselect the checkbox next to a setting.
- **Apply settings to several models:** Select the models at the top of the Hardware page.
- **Review your changes:** Click Apply. You see every change before it's saved, and can keep a backup.

## Boards

<a href=".github/boards-light.png#gh-light-mode-only"><img src=".github/boards-light.png" alt="Raspberry Pi 5, 500 and 500+ next to each other, and a Compute Module 5 that floats above its IO Board."></a>
<a href=".github/boards-dark.png#gh-dark-mode-only"><img src=".github/boards-dark.png" alt="Raspberry Pi 5, 500 and 500+ next to each other, and a Compute Module 5 that floats above its IO Board."></a>

Pi Utility shows the Raspberry Pi you're using. To view another model, choose it from the menu at the bottom of the sidebar. Compute Module 5 is available with and without its IO Board.

## Install

1. Download the latest version from [Releases](https://github.com/Cosmo/pi-utility/releases).
2. Open the zip file, then drag Pi Utility to your Applications folder.
3. Open Pi Utility. The first time, macOS blocks it because it isn't signed with an Apple developer certificate.
4. Go to System Settings > Privacy & Security, scroll down, then click Open Anyway.

Requires macOS 26 or later.

| | Boards and startup files | Live information and EEPROM |
| --- | :---: | :---: |
| Raspberry Pi with [Pectin](https://github.com/Cosmo/pectin) | ✓ | ✓ |
| Mac with Apple silicon | ✓ | |

## Contribute

To build the app or add an I²C device, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

- The 3D model of the Raspberry Pi 5 is from Raspberry Pi, under the [MIT License](Resources/BOARD-LICENSE.txt). Some of its parts are also in the models of the Compute Module 5 and its IO Board. All other models are made for this app.
- Thanks to Raspberry Pi for [rpi-eeprom](https://github.com/raspberrypi/rpi-eeprom). Pi Utility prepares changes to the EEPROM in the same format, and downloads the bootloader from there.

Raspberry Pi is a trademark of Raspberry Pi Ltd.

## License

[MIT](LICENSE)
