import SwiftUI

/// The first page: what this Raspberry Pi is, and what is going on at each of its ports.
struct Overview: View {
    let model: Model
    /// Nothing if the board is not this computer.
    let status: HeaderStatus?
    let go: (Page) -> Void

    var body: some View {
        Form {
            Section {
                ForEach(status == nil ? model.about : model.aboutThis + (status?.facts[.fan]?.filter { $0.name == "Chip Temperature" } ?? [])) { fact in
                    LabeledContent(tr(fact.name)) { Text(tr(fact.value)).monospacedDigit().contentTransition(.numericText()).textSelection(.enabled) }
                }
            }
            Section {
                row(.pins, status.map { $0.pins.isEmpty ? "" : tr("{value} available", String($0.pins.values.count { $0 == .free })) } ?? (model.hasPorts ? "40 pins" : tr("{value} contacts", String(model.header.pins.count))))
                ForEach(model.sections.dropFirst().flatMap(\.pages)) { page in
                    row(page, page == .volume ? VolumePage.state(of: .shared) : page == .eeprom ? (status == nil ? nil : EEPROM.version).map { $0.formatted(.dateTime.year().month().day().locale(Language.shared.locale)) } ?? "" : status.flatMap { $0.facts[page] }.flatMap { Ports.summary(of: page, $0) } ?? model.specs(for: page).first { $0.value.count < 25 }?.value ?? (model.pins(for: page).isEmpty ? "" : tr("{value} contacts", String(model.pins(for: page).count))))
                }
            }
        }
        .formStyle(.grouped)
        .animation(.default, value: status?.facts)
    }

    private func row(_ page: Page, _ value: String) -> some View {
        Button { go(page) } label: {
            LabeledContent {
                HStack(spacing: 6) {
                    Text(tr(value)).monospacedDigit().contentTransition(.numericText())
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            } label: { Label(tr(page.rawValue), systemImage: page.symbol) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

extension Model {
    /// What Raspberry Pi says about the model.
    var about: [Fact] {
        let memory = switch id {
        case "pi500": "8 GB"
        case "pi500plus": "16 GB"
        default: "Up to 16 GB"
        }
        return [Fact(name: "Processor", value: Self.processor), Fact(name: "Memory", value: memory)]
    }
    /// The same for the one that the app runs on.
    @MainActor var aboutThis: [Fact] {
        [Fact(name: "Model", value: Ports.name ?? name), Fact(name: "Processor", value: Self.processor), Fact(name: "Memory", value: "\(ProcessInfo.processInfo.physicalMemory >> 30) GB")]
    }
    private static let processor = "BCM2712, 4 cores, 2.4 GHz"
}

extension Ports {
    /// The most important fact in one or two words. Nothing if the port has none.
    static func summary(of page: Page, _ facts: [Fact]) -> String? {
        func value(_ name: String) -> String? { facts.first { $0.name == name }?.value }
        return switch page {
        case .ethernet: value("Speed") ?? "Not Connected"
        case .usb: facts.isEmpty ? "No Devices" : facts.count == 1 ? facts[0].name : tr("{value} devices", String(facts.count))
        case .card: facts.first?.value ?? "No Card"
        case .hdmi: facts.isEmpty ? "Not Connected" : facts.map(\.name).joined(separator: ", ")
        case .camera: facts.isEmpty ? "Not Connected" : facts.map(\.value).joined(separator: ", ")
        case .pcie: facts.first?.value ?? "Not Connected"
        case .power: value("Chip Power Usage") ?? value("Input Voltage")
        case .fan, .battery: facts.first?.value
        default: nil
        }
    }
}
