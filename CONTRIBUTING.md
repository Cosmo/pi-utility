# Contribute to Pi Utility

## Build

Put [PinoutKit](https://github.com/Cosmo/PinoutKit) next to this folder, then build the app:

```sh
git clone https://github.com/Cosmo/PinoutKit
git clone https://github.com/Cosmo/pi-utility
cd pi-utility
./build.sh
```

This makes `build/Pi Utility.app`. Run the tests with `swift test`.

GitHub also builds every change on `main`. To publish a version, push a tag such as `v0.2`.

## Add a language

Copy [zh-Hans.json](Sources/PiUtility/Languages/zh-Hans.json) to a new UTF-8 JSON file in the same folder. Use a BCP 47 language tag as its name, for example `fr.json` or `zh-Hant.json`. Both SwiftPM and the app build copy the whole folder. Settings lists these files automatically, with English built in.

Keep the English keys and translate the values. Preserve Markdown, significant spaces and placeholders such as `{value}` and `{total}`. Omit untranslated entries to use the English fallback. Keep hardware identifiers, configuration keys, file names and user input unchanged.

In Swift, call `tr("Boot Volume")` at the point of display. For dynamic text use a complete phrase such as `tr("Pin {value}", String(number))`. Keep the original value for comparisons, file writes and saved preferences.

Run `swift test` and `./build.sh`. Switch languages in Settings and check the sidebar, board labels, pin search, settings descriptions and change preview. Reopen the app to verify the preference.

## Add an I²C device

[devices.json](Resources/devices.json) lists the devices that the app knows by name:

```json
{"name": "Climate Sensor", "model": "BME280", "addresses": ["0x76", "0x77"], "id": {"register": "0xD0", "value": "0x60"}}
```

| | |
| --- | --- |
| `name` | What it is, in plain words |
| `model` | The name of the chip |
| `addresses` | All addresses it can have |
| `id` | Optional. A register with a fixed value, from the data sheet |

Many devices share an address. With an `id`, the app can tell them apart. Without one, it lists everything that could be at the address.

**Registers are only read at some addresses.** To read one, the app has to send its number first. A port expander would take that as a command and switch its outputs. `Catalog.addressesWithModel` has the addresses where that can't happen.
