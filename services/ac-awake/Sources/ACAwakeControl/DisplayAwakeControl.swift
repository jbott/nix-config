import SwiftUI
import WidgetKit

struct DisplayAwakeControl: ControlWidget {
    static let kind = "org.nixos.ac-awake.control.display"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: DisplayAwakeValueProvider()) { isOn in
            ControlWidgetToggle("Display Awake", isOn: isOn, action: SetDisplayAwakeControlIntent()) { isOn in
                Label(isOn ? "Awake" : "Normal", systemImage: isOn ? "sun.max.fill" : "display")
            }
        }
        .displayName("Display Awake")
        .description("Prevent the display from sleeping.")
    }
}

private struct DisplayAwakeValueProvider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        guard let state = IPC.readState() else { return false }
        return state.daemonRunning && state.displayAwake
    }
}
