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
