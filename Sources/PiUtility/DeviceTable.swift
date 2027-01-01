import SwiftUI

struct DeviceTable: View {
    let status: HeaderStatus, change: (String) -> Void
    @State private var selection: Int?
    @State private var naming: Device?
    @State private var name = ""

    var body: some View {
        Table(status.devices ?? [], selection: $selection) {
            TableColumn("Address") { Text($0.address).monospacedDigit() }.width(90)
            TableColumn("Device") { Text($0.name).foregroundStyle($0.isCertain ? .primary : .secondary) }
            TableColumn("Model") { device in
                if device.isRecognized { Text(device.model ?? "—").foregroundStyle(.secondary) } else { matches(device) }
            }
        }
        .alternatingRowBackgrounds(.disabled)
        .overlay { NoDevices(status: status) { change(Page.i2c.settings[0]) } }
        .alert("Name This Device", isPresented: Binding { naming != nil } set: { if !$0 { naming = nil } }, presenting: naming) { device in
            TextField("Name", text: $name)
            Button("Save") { status.choose(DeviceChoice(name: name, model: nil), for: device.id) }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: { Text("This name appears whenever a device is connected at \($0.address).") }
    }

    /// Several kinds of devices can share an address. The user knows which one is on the desk.
    private func matches(_ device: Device) -> some View {
        Menu {
            if !device.matches.isEmpty {
                Section("Choose Device") {
                    ForEach(device.matches, id: \.self) { kind in
                        Button("\(kind.name) (\(kind.model))") { status.choose(DeviceChoice(name: kind.name, model: kind.model), for: device.id) }
                    }
                }
            }
            Button("Other…") {
                name = device.choice?.name ?? ""
                naming = device
            }
            if device.choice != nil { Button("Forget") { status.choose(nil, for: device.id) } }
        } label: {
            Text(device.choice != nil ? device.model ?? "Custom Name" : device.matches.isEmpty ? "Add Name…" : device.matches.count == 1 ? "Probably \(device.matches[0].model)" : "\(device.matches.count) possible matches")
        }
        .menuStyle(.borderlessButton).fixedSize().tint(.secondary)
    }
}
