import AudioPriorityCore
@testable import AudioPriority
import SwiftUI
import Testing

@MainActor
struct PanelTests {
    @Test func levelsAndRowsStayWithinThePanel() throws {
        let model = AppModel(isDryRun: true)
        let devices = (0..<16).map { index in
            AudioDevice(
                id: DeviceID(.output, "speaker-\(index)"),
                name: "An exceptionally long name for a conference room speaker \(index)",
                transport: .usb, category: .speakers
            )
        }
        var demo = AppModel.Demo(
            connected: devices, current: [.output: "speaker-0"],
            volume: [.output: 1.1], bluetooth: [:]
        )
        func panelSize() -> CGSize {
            let content = PanelView(model: model).environment(\.drawsSwitchesForPictures, true)
            return NSHostingView(rootView: content).fittingSize
        }

        model.show(demo)
        #expect(model.volume[.output] == 1)
        let size = panelSize()
        #expect(size.width == PanelMetrics.width)
        #expect(size.height > CGFloat(devices.count) * PanelMetrics.rowHeight)

        demo.volume[.output] = .nan
        model.show(demo)
        #expect(model.volume[.output] == nil)
        #expect(panelSize() == size)

        let last = try #require(devices.last)
        model.setHidden(true, last)
        #expect(panelSize().height == size.height - PanelMetrics.rowHeight - PanelMetrics.rowGap)
        model.showsHidden = true
        #expect(panelSize() == size)
        model.setHidden(false, last)
        #expect(model.hiddenCount == 0)
        #expect(!model.showsHidden)
    }
}
