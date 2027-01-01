# Pi Utility

See what every pin and port of your Raspberry Pi can do and what is connected to it, and choose how it starts.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/window-dark.png">
  <img src=".github/window-light.png" alt="A Raspberry Pi 5 in 3D with a name on every port, and a list of what they can do below.">
</picture>

- **Every pin explained.** Click a pin to see all its jobs, such as I²C, PWM or a clock, which one it does at the moment for which program, and whether there is voltage on it.
- **Find a pin.** Type a name, a number or a signal such as SDA. The pins light up on the board.
- **Every port in 3D.** Choose a port and the board turns to it. The cable or card that belongs there slides in, with what the port can do below. If there are several ports of a kind, such as USB, click the one you mean. Its plug goes in and the others wait.
- **Look around.** Drag the board to turn it, all the way around and to its underside. Scroll or pinch to go to the closest port and back. Choose My Raspberry Pi, or press ⌘B, to see all of it, with a name on every part.
- **Your board.** The app shows the Raspberry Pi it runs on. Look at another one from the menu at the bottom of the sidebar: Raspberry Pi 5, 500, 500+, or Compute Module 5 with and without its IO Board.
- **How it starts.** On the EEPROM page, drag the disks into the order your Raspberry Pi tries them, and change any other setting of the bootloader. Your Raspberry Pi takes over the changes with the next restart, and until then you can cancel them. Update the bootloader in Versions, or go back to an older version, and keep your settings. Changing a setting never changes the version. The Boot Volume page mounts the volume with the startup files and shows it in Finder.
- **Your settings.** The Hardware and Startup pages have the settings in config.txt and cmdline.txt in plain words, with a checkbox for each. On the Hardware page, choose the boards that a change is for: a model, several of them, or a single Raspberry Pi. Before anything is saved, you see what changes, and you can keep a backup.
- **Your devices.** Connected I²C devices appear with their name.

Live information needs a Raspberry Pi with [Pectin](https://github.com/Cosmo/pectin). On any other Mac, the app shows the boards, their pins and what their ports can do.

## Install

Pi Utility needs macOS 26 or later, on a Mac with Apple silicon or a Raspberry Pi with Pectin. Download the newest version from [Releases](https://github.com/Cosmo/pi-utility/releases), open the zip file and drag the app to your Applications folder.

The app isn't signed with an Apple developer certificate, so macOS blocks it the first time. To open it anyway, go to System Settings > Privacy & Security, scroll down and click Open Anyway.

## Build

```sh
./build.sh
```

This makes `build/Pi Utility.app`. The folder of [PinoutKit](https://github.com/Cosmo/PinoutKit) has to be next to this one. Run the tests with `swift test`.

GitHub builds every change on `main`. To publish a version, push a tag such as `v0.2`.

## Add an I²C device

[devices.json](Resources/devices.json) lists the devices that the app knows by name:

```json
{"name": "Climate Sensor", "model": "BME280", "addresses": ["0x76", "0x77"], "id": {"register": "0xD0", "value": "0x60"}}
```

Many devices share an address. If the data sheet names a register with a fixed value, add it as `id`. The app can then tell the device apart from others. Without one, it lists everything that could be at the address.

Reading a register means sending its number first. A port expander would take that as a command and switch its outputs, so the app only asks at the addresses in `Catalog.addressesWithModel`.

## Credits

The 3D model of the Raspberry Pi 5 is from Raspberry Pi, see [BOARD-LICENSE.txt](Resources/BOARD-LICENSE.txt). Some parts of it are also in the models of the Compute Module 5 and its IO Board. All other models are made for this app.

Thanks to Raspberry Pi for [rpi-eeprom](https://github.com/raspberrypi/rpi-eeprom). Pi Utility prepares changes to the EEPROM in the same format, and downloads the bootloader from there.

Raspberry Pi is a trademark of Raspberry Pi Ltd.

## License

Pi Utility is available under the [MIT License](LICENSE).
