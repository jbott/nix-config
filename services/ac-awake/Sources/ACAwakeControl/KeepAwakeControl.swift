import SwiftUI
import WidgetKit

struct KeepAwakeControl: ControlWidget {
    static let kind = "org.nixos.ac-awake.control.awake"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: KeepAwakeValueProvider()) { state in
            ControlWidgetToggle("Keep Awake", isOn: state.isAwake, action: SetAwakeControlIntent()) { isOn in
                Label(state.subtitle, systemImage: isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
            }
        }
        .displayName("Keep Awake")
        .description("Keep your Mac awake on AC or manually.")
    }
}

private struct KeepAwakeValueProvider: ControlValueProvider {
    struct Value: Sendable {
        let isAwake: Bool
        let subtitle: String
    }

    var previewValue: Value { Value(isAwake: true, subtitle: "AC") }

    func currentValue() async throws -> Value {
        guard let state = IPC.readState(), state.daemonRunning else {
            return Value(isAwake: false, subtitle: "Stopped")
        }

        let subtitle: String
        if state.mode == .auto && state.effectiveAwake {
            subtitle = "AC"
        } else if state.remainingMinutes > 0 {
            let duration = Duration.seconds(Int64(state.remainingMinutes) * 60)
            subtitle = "\(duration.formatted(.units(allowed: [.hours, .minutes], width: .narrow))) left"
        } else if state.mode == .on && state.effectiveAwake {
            subtitle = "Manual"
        } else if state.lowBattery {
            subtitle = "Low Battery"
        } else {
            subtitle = "Off"
        }
        return Value(isAwake: state.effectiveAwake, subtitle: subtitle)
    }
}
