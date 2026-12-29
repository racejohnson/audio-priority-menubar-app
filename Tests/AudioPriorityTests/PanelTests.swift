import AudioPriorityCore
@testable import AudioPriority
import SwiftUI
import Testing

@MainActor
struct PanelTests {
    @Test func shortcutsFollowVisibleRowsAcrossBothRoles() throws {
        let model = AppModel(isDryRun: true)
        let speaker = AudioDevice(id: DeviceID(.output, "speaker"), name: "Speaker", transport: .builtIn, category: .speakers)
        let mic = AudioDevice(id: DeviceID(.input, "mic"), name: "Mic", transport: .usb, category: .microphones)
        let other = AudioDevice(id: DeviceID(.input, "other"), name: "Other", transport: .usb, category: .microphones)
        model.show(.init(connected: [speaker, mic, other], current: [.output: "speaker"], volume: [:], bluetooth: [:],
                         transmitters: ["mic": TransmitterStatus(isLinked: false, gauge: 1)]))
        #expect(model.shortcutNumber(for: speaker) == 1)
        #expect(model.shortcutNumber(for: mic) == nil)
        let number = try #require(model.shortcutNumber(for: other))
        #expect(number >= 2)
        #expect(model.chooseShortcut(number))
        #expect(!model.chooseShortcut(0))
        #expect(!model.chooseShortcut(4))
        model.setHidden(true, speaker)
        model.showsHidden = true
        #expect(model.shortcutNumber(for: speaker) == nil)
        #expect(model.shortcutNumber(for: other) == number - 1)
    }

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
        func panelSize(showHints: Bool = false) -> CGSize {
            let content = PanelView(model: model, shortcuts: PanelShortcuts(pinned: showHints)).environment(\.drawsSwitchesForPictures, true)
            return NSHostingView(rootView: content).fittingSize
        }

        model.show(demo)
        #expect(model.volume[.output] == 1)
        let size = panelSize()
        #expect(panelSize(showHints: true) == size)
        let rows = model.visibleDevices(.speakers)
        #expect(model.shortcutNumber(for: rows[8]) == 9)
        #expect(model.shortcutNumber(for: rows[9]) == nil)
        #expect(!model.chooseShortcut(10))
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
