import SwiftUI
import WidgetKit

@main
struct ACAwakeControlBundle: WidgetBundle {
    var body: some Widget {
        KeepAwakeControl()
        DisplayAwakeControl()
    }
}
