import SwiftUI

struct DeviceTable: View {
    let status: HeaderStatus, change: (String) -> Void
    @State private var selection: Int?
    @State private var naming: Device?
    @State private var name = ""

    var body: some View {
        Table(status.devices ?? [], selection: $selection) {
            TableColumn(tr("Address")) { Text($0.address).monospacedDigit() }.width(90)
            TableColumn(tr("Device")) { Text($0.choice?.model == nil && $0.choice != nil ? $0.name : tr($0.name)).foregroundStyle($0.isCertain ? .primary : .secondary) }
            TableColumn(tr("Model")) { device in
                if device.isRecognized { Text(device.model ?? "—").foregroundStyle(.secondary) } else { matches(device) }
            }
        }
        .alternatingRowBackgrounds(.disabled)
        .overlay { NoDevices(status: status) { change(Page.i2c.settings[0]) } }
        .alert(tr("Name This Device"), isPresented: Binding { naming != nil } set: { if !$0 { naming = nil } }, presenting: naming) { device in
            TextField(tr("Name"), text: $name)
            Button(tr("Save")) { status.choose(DeviceChoice(name: name, model: nil), for: device.id) }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button(tr("Cancel"), role: .cancel) {}
        } message: { Text(tr("This name appears whenever a device is connected at {value}.", $0.address)) }
    }

    /// Several kinds of devices can share an address. The user knows which one is on the desk.
    private func matches(_ device: Device) -> some View {
        Menu {
            if !device.matches.isEmpty {
                Section(tr("Choose Device")) {
                    ForEach(device.matches, id: \.self) { kind in
                        Button("\(tr(kind.name)) (\(kind.model))") { status.choose(DeviceChoice(name: kind.name, model: kind.model), for: device.id) }
                    }
                }
            }
            Button(tr("Other…")) {
                name = device.choice?.name ?? ""
                naming = device
            }
            if device.choice != nil { Button(tr("Forget")) { status.choose(nil, for: device.id) } }
        } label: {
            Text(device.choice != nil ? device.model ?? tr("Custom Name") : device.matches.isEmpty ? tr("Add Name…") : device.matches.count == 1 ? tr("Probably {value}", device.matches[0].model) : tr("{value} possible matches", String(device.matches.count)))
        }
        .menuStyle(.borderlessButton).fixedSize().tint(.secondary)
    }
}
