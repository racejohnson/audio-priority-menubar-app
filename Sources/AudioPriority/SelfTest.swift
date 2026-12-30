import AppKit
import AudioPriorityCore

/// `--selftest <folder>`: opens the real panel and drives it with synthetic
/// mouse events, the way a hand would, then says what happened. Dry run only,
/// so the clicks change nothing on the Mac. It checks the parts unit tests
/// cannot reach: that a click on a row selects it, that dragging a row
/// re-ranks it, and that the level slider follows the pointer.
@MainActor
enum SelfTest {
    static var devices: AppModel.Demo {
        let outputs = [
            AudioDevice(id: DeviceID(.output, "headphones"), name: "Headphones", transport: .usb, category: .headphones),
            AudioDevice(id: DeviceID(.output, "speakers"), name: "MacBook Pro Speakers", transport: .builtIn, category: .speakers),
        ]
        let inputs = (1...3).map { index in
            AudioDevice(id: DeviceID(.input, "mic-\(index)"), name: "Microphone \(index)", transport: .usb, category: .microphones)
        }
        return AppModel.Demo(
            connected: outputs + inputs, current: [.output: "headphones", .input: "mic-1"],
            volume: [.output: 0.55, .input: 0.8], bluetooth: [:]
        )
    }

    static func run(model: AppModel, panel: PanelController, button: NSStatusBarButton, folder: URL) {
        guard model.isDryRun else {
            print("selftest: refused. Run it with AUDIO_PRIORITY_DRY_RUN=1 so it cannot change your audio devices.")
            NSApp.terminate(nil)
            return
        }
        panel.dismissesForOutsideActivity = false
        Task {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? await Task.sleep(for: .milliseconds(900))
            panel.show(below: button)
            try? await Task.sleep(for: .milliseconds(450))
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0 is FloatingPanel }) as? FloatingPanel,
                  let view = window.contentView else {
                print("selftest: FAIL. No visible panel.")
                exit(1)
            }
            var failures = 0
            func check(_ name: String, _ passed: Bool, _ detail: String) {
                print("selftest: \(passed ? "pass" : "FAIL") · \(name) · \(detail)")
                if !passed { failures += 1 }
            }
            capture(view, to: folder.appendingPathComponent("selftest-1-open.png"))

            let sliderLeft = PanelMetrics.inset
            let sliderWidth = PanelMetrics.width - 2 * sliderLeft
            let sliderY = PanelMetrics.inset + PanelMetrics.trackHeight / 2
            let outputs = model.visibleDevices(.headphones) + model.visibleDevices(.speakers)
            let inputs = model.visibleDevices(.microphones)
            let step = PanelMetrics.rowHeight + PanelMetrics.rowGap
            let header = PanelMetrics.headerHeight + PanelMetrics.rowGap
            let outputTop = PanelMetrics.inset + 2 * PanelMetrics.trackHeight + PanelMetrics.trackGap + 6 + header
            func rowY(_ index: Int, top: CGFloat) -> CGFloat { top + CGFloat(index) * step + PanelMetrics.rowHeight / 2 }
            let inputTop = outputTop + CGFloat(outputs.count) * step - PanelMetrics.rowGap + 15 + header

            for (index, role) in [Role.output, .input].enumerated() {
                let y = sliderY + CGFloat(index) * (PanelMetrics.trackHeight + PanelMetrics.trackGap)
                await click(window, x: sliderLeft + sliderWidth * 0.25, y: y)
                let low = model.volume[role] ?? -1
                // The speaker or mic sits just outside the percentage's fine-drag target.
                let symbolX = sliderWidth - 52
                await click(window, x: sliderLeft + symbolX, y: y)
                let atSymbol = model.volume[role] ?? -1
                check("\(role) symbol sets the level", abs(atSymbol - Float(symbolX / sliderWidth)) < 0.01, "gave \(atSymbol)")
                await click(window, x: sliderLeft + sliderWidth * 0.75, y: y)
                let high = model.volume[role] ?? -1
                await click(window, x: PanelMetrics.width - sliderLeft - 23, y: y)
                check("click a percentage", model.volume[role] == high, "level stayed at \(high)")
                check("\(role) slider", abs(low - 0.25) < 0.01 && abs(high - 0.75) < 0.01, "25% gave \(low), 75% gave \(high)")
            }

            await drag(window, x: PanelMetrics.width - sliderLeft - 32, fromY: sliderY, toY: sliderY, dx: 20)
            let fine = model.volume[.output] ?? -1
            check("fine adjustment", abs(fine - 0.80) < 0.001, "20 pt from 75% gave \(fine)")

            guard outputs.count == 2, inputs.count == 3, let last = inputs.last else {
                print("selftest: FAIL. Expected two outputs and three inputs.")
                exit(1)
            }
            let before = Log.count
            await click(window, x: 150, y: rowY(1, top: outputTop))
            let line = Log.lines.dropFirst(before).first { $0.contains("would switch output to \(outputs[1].name)") }
            check("click a row", line != nil, line ?? "no switch to \(outputs[1].name) requested")

            let firstY = rowY(0, top: inputTop), lastY = rowY(inputs.count - 1, top: inputTop)
            await drag(window, x: 150, fromY: lastY, toY: firstY - 6)
            try? await Task.sleep(for: .milliseconds(400))
            let now = model.visibleDevices(.microphones)
            check("drag a row up", now.first == last, "order is now \(now.map(\.name))")
            await drag(window, x: 150, fromY: firstY, toY: lastY)
            try? await Task.sleep(for: .milliseconds(400))
            check("drag a row down", model.visibleDevices(.microphones) == inputs, "back in original order")

            let height = window.frame.height, top = window.frame.maxY
            model.setHidden(true, last)
            try? await Task.sleep(for: .milliseconds(300))
            check("shrink in place", window.frame.height == height - step && window.frame.maxY == top, "\(window.frame)")
            model.setHidden(false, last)
            try? await Task.sleep(for: .milliseconds(300))
            check("grow in place", window.frame.height == height && window.frame.maxY == top, "\(window.frame)")
            capture(view, to: folder.appendingPathComponent("selftest-2-after.png"))

            panel.close()
            panel.show(below: nil)
            try? await Task.sleep(for: .milliseconds(220))
            let corner = NSScreen.main?.visibleFrame
            let atCorner = corner.map { abs(window.frame.maxX - ($0.maxX - 8)) <= 1 && abs(window.frame.maxY - ($0.maxY - 6)) <= 1 }
            check("hidden item fallback", panel.isVisible && atCorner == true, "\(window.frame)")
            let originalFrame = window.frame
            await modifiers(.command, in: window)
            check("holding Command reveals shortcuts", window.shortcuts.isShowing && !window.shortcuts.pinned, "\(window.frame)")
            await modifiers([.command, .shift], in: window)
            check("other modifiers hide the hints", !window.shortcuts.isShowing, "\(window.frame)")
            await modifiers([], in: window)
            // The keyboard button is just to the left of Quit in the footer.
            await click(window, x: PanelMetrics.width - 66, y: window.frame.height - 21)
            await modifiers(.command, in: window)
            await modifiers([], in: window)
            check("pinned hints survive release without resizing", window.shortcuts.pinned && window.frame == originalFrame, "\(window.frame)")
            let logStart = Log.count
            await command("4", code: 21, in: window)
            let switched = Log.lines.dropFirst(logStart).contains { $0.contains("would switch input to \(inputs[1].name)") }
            check("Command-4 selects the second microphone", switched, inputs[1].name)
            await command("w", code: 13, in: window)
            check("Command-W closes only the panel", !panel.isVisible, "panel visible: \(panel.isVisible)")
            panel.close()
            panel.dismissesForOutsideActivity = true
            _ = NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false)
            check("reopening clears shortcuts", !window.shortcuts.pinned, "pinned: \(window.shortcuts.pinned)")
            check("reopen shows the panel", panel.isVisible, "\(window.frame)")
            NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
            check("outside activity dismisses", !panel.isVisible, "panel visible: \(panel.isVisible)")

            print("selftest: \(failures == 0 ? "all checks passed" : "\(failures) check(s) FAILED")")
            exit(failures == 0 ? 0 : 1)
        }
    }

    // MARK: Synthetic input

    private static func modifiers(_ flags: NSEvent.ModifierFlags, in window: NSWindow) async {
        if let event = NSEvent.keyEvent(
            with: .flagsChanged, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55
        ) { NSApp.postEvent(event, atStart: false) }
        try? await Task.sleep(for: .milliseconds(100))
    }

    private static func command(_ key: String, code: UInt16, in window: NSWindow) async {
        if let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code
        ) { NSApp.postEvent(event, atStart: false) }
        try? await Task.sleep(for: .milliseconds(100))
    }

    /// `y` is measured down from the top of the panel, as the layout is.
    private static func event(_ type: NSEvent.EventType, _ window: NSWindow, x: CGFloat, y: CGFloat) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type, location: NSPoint(x: x, y: window.frame.height - y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        )
    }

    private static func post(_ type: NSEvent.EventType, _ window: NSWindow, x: CGFloat, y: CGFloat) async {
        if let event = event(type, window, x: x, y: y) { NSApp.postEvent(event, atStart: false) }
        try? await Task.sleep(for: .milliseconds(30))
    }

    private static func click(_ window: NSWindow, x: CGFloat, y: CGFloat) async {
        // Queue the whole click together so a real pointer move cannot turn it into a drag.
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = event(type, window, x: x, y: y) { NSApp.postEvent(event, atStart: false) }
        }
        try? await Task.sleep(for: .milliseconds(250))
    }

    private static func drag(_ window: NSWindow, x: CGFloat, fromY: CGFloat, toY: CGFloat, dx: CGFloat = 0) async {
        await post(.leftMouseDown, window, x: x, y: fromY)
        let steps = 12
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            await post(.leftMouseDragged, window, x: x + dx * t, y: fromY + (toY - fromY) * t)
        }
        await post(.leftMouseUp, window, x: x + dx, y: toY)
    }

    private static func capture(_ view: NSView, to url: URL) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// What the app has logged this run, kept so the self-test can read it back.
@MainActor
enum Log {
    private(set) static var lines: [String] = []
    static var count: Int { lines.count }

    static func write(_ message: String) {
        lines.append(message)
        FileHandle.standardError.write(Data("Audio Priority: \(message)\n".utf8))
    }
}
