import XCTest

final class LibraryUITests: XCTestCase {
    @MainActor
    func testCourseLearningPaths() throws { try verifyPaths(pdfOnly: false) }

    @MainActor
    func testPDFAttachment() throws { try verifyPaths(pdfOnly: true) }

    @MainActor
    func testPlayingSliderDragContinuesHighlighting() throws {
        try verifyPaths(pdfOnly: false, dragProbe: true)
    }

    @MainActor
    private func verifyPaths(pdfOnly: Bool, dragProbe: Bool = false) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if pdfOnly { app.launchArguments.append("-M1PDFDiagnostic") }
        if dragProbe { app.launchArguments.append("-M2DragProbe") }
        if !pdfOnly && !dragProbe { app.launchArguments.append("-M1PDFFixture") }
        app.launch()
        addTeardownBlock {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.lifetime = .keepAlways
            self.add(image)
            let tree = XCTAttachment(string: app.debugDescription)
            tree.lifetime = .keepAlways
            self.add(tree)
        }

        func openPicker(_ type: String, attach: Bool = false) {
            let menu = app.buttons[attach ? "关联文件" : "导入"]
            XCTAssertTrue(menu.waitForExistence(timeout: 10))
            // XCTest reports an invalid hit point for this visible SwiftUI toolbar item.
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            app.buttons[type].tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        }

        @discardableResult
        func choose(_ filename: String, requireCompletion: Bool = true) -> Bool {
            // Files may reopen Recents. Browse through the actual local provider.
            if app.buttons["Browse"].exists { app.buttons["Browse"].tap() }
            let local = app.descendants(matching: .any)["On My iPhone"].firstMatch
            if !local.exists && app.buttons["Browse"].exists { app.buttons["Browse"].tap() }
            if local.waitForExistence(timeout: 5) { local.tap() }
            let folder = app.descendants(matching: .any)["M0Probe"].firstMatch
            if folder.waitForExistence(timeout: 5) { folder.tap() }
            let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filename)).firstMatch
            XCTAssertTrue(file.waitForExistence(timeout: 15), app.debugDescription)
            let trace = pdfOnly && filename == "010 - Driving Sales"
            func capture(_ stage: String) {
                guard trace else { return }
                let tree = XCTAttachment(string: app.debugDescription)
                tree.name = "PDF " + stage
                tree.lifetime = .keepAlways
                self.add(tree)
            }
            let open = app.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开"])).firstMatch
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
            capture("before tap")
            var settled = false
            for attempt in 0..<3 {
                if attempt > 0, !cancel.exists || (open.exists && open.isHittable && open.isEnabled) {
                    settled = true
                    break
                }
                if attempt == 2 {
                    let fileView = app.collectionViews["File View"]
                    if (fileView.value as? String) != "List Mode" {
                        let more = app.buttons.matching(NSPredicate(format: "label IN %@", ["More", "更多"])).firstMatch
                        if more.exists && more.isHittable {
                            more.tap()
                            let list = app.buttons.matching(NSPredicate(format: "label IN %@", ["List", "列表"])).firstMatch
                            if list.waitForExistence(timeout: 2) {
                                list.tap()
                                _ = file.waitForExistence(timeout: 5)
                            } else {
                                more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                            }
                        }
                    }
                }
                if file.exists {
                    // Column 1 (midX < 132) can be covered up to y=284 by UIRemoteKeyboardWindow{{0,0},{131,284}} in iOS 18 Simulator.
                    // Tap the cell label below y=284 first for column 1, or full-width List row center on attempt 2.
                    let inTopLeftOverlay = file.frame.midX < 132 && file.frame.minY < 285
                    let offsetY: CGFloat
                    if attempt == 2 {
                        offsetY = 0.5
                    } else if inTopLeftOverlay {
                        offsetY = attempt == 0 ? 0.65 : 0.25
                    } else {
                        offsetY = attempt == 0 ? 0.25 : 0.65
                    }
                    file.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: offsetY)).tap()
                }
                capture(attempt == 0 ? "after tap" : "after retry \(attempt)")
                let outcome = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    !cancel.exists || (open.exists && open.isHittable && open.isEnabled)
                }, object: nil)
                if XCTWaiter.wait(for: [outcome], timeout: 5) == .completed {
                    settled = true
                    break
                }
            }
            if !settled && !requireCompletion { return false }
            XCTAssertTrue(settled, app.debugDescription)
            if cancel.exists && open.exists && open.isHittable && open.isEnabled { open.tap() }
            let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                !app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch.exists
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 15), .completed, app.debugDescription)
            return true
        }

        func position() -> Int {
            let label = app.staticTexts["playbackPosition"].label
            let current = label.components(separatedBy: " / ")[0]
                .replacingOccurrences(of: "拖动到 ", with: "")
                .trimmingCharacters(in: .whitespaces)
            if let seconds = Int(current) { return seconds }
            let parts = current.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 { return parts[0] * 60 + parts[1] }
            if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
            return -1
        }

        if dragProbe {
            openPicker("MP3 / MP4")
            choose("englishpod_C0010pb")
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 30))
            let readout = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "cue-")).firstMatch
            XCTAssertTrue(readout.waitForExistence(timeout: 10))
            app.buttons["播放"].tap()
            let slider = app.sliders["playbackSlider"]
            let origin = position()
            let start = slider.coordinate(withNormalizedOffset: CGVector(dx: max(0.02, min(0.98, Double(origin) / 985)), dy: 0.5))
            let end = slider.coordinate(withNormalizedOffset: CGVector(dx: origin < 400 ? 0.5 : 0.2, dy: 0.5))
            start.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
            let landed = position()
            XCTAssertGreaterThan(abs(landed - origin), 100, "拖动未产生预期跳转")
            for cue in (landed / 5 + 1)...(landed / 5 + 2) {
                let observed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    let seconds = position()
                    let diagnostic = app.staticTexts["captionDiagnostics"]
                    return seconds / 5 == cue && diagnostic.exists && diagnostic.isHittable
                        && diagnostic.label == "应在第 \(cue + 1) 句 · 已着色 \(cue + 1)"
                        && readout.exists && readout.identifier == "cue-\(cue)-drawn-\(cue)-previewed"
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [observed], timeout: 9), .completed,
                               "播放秒数 \(position())，预期句 \(cue)，计算与着色 \(readout.exists ? readout.identifier : "无读数")")
            }
            return
        }

        if pdfOnly {
            let existing = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "englishpod_C0010pb")).firstMatch
            if existing.waitForExistence(timeout: 2) {
                existing.swipeLeft()
                let confirm = app.buttons["删除课程"]
                if !confirm.waitForExistence(timeout: 2) {
                    let deleteAction = app.buttons["删除"]
                    XCTAssertTrue(deleteAction.waitForExistence(timeout: 5), app.debugDescription)
                    deleteAction.tap()
                    XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
                }
                confirm.tap()
                let removed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !existing.exists }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 10), .completed, app.debugDescription)
            }
            openPicker("MP3 / MP4")
            choose("englishpod_C0010pb")
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 30))
            openPicker("关联 PDF", attach: true)
            if !choose("010 - Driving Sales", requireCompletion: false) {
                let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
                if cancel.exists {
                    cancel.tap()
                    let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !cancel.exists }, object: nil)
                    XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 15), .completed, app.debugDescription)
                }
                if !app.descendants(matching: .any)["lessonPDF"].firstMatch.waitForExistence(timeout: 2) {
                    openPicker("关联 PDF", attach: true)
                    choose("010 - Driving Sales")
                }
            }
            XCTAssertTrue(app.descendants(matching: .any)["lessonPDF"].firstMatch.waitForExistence(timeout: 20), app.debugDescription)
            return
        }

        XCTContext.runActivity(named: "Import cancel and duplicate via system Files") { _ in
            openPicker("MP3 / MP4")
            app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch.tap()
            XCTAssertTrue(app.staticTexts["导入 MP3、MP4 或 PDF 开始学习"].waitForExistence(timeout: 5))
            openPicker("MP3 / MP4")
            choose("englishpod_C0010pb")
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 30), app.debugDescription)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            openPicker("MP3 / MP4")
            choose("englishpod_C0010pb")
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 30))
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "englishpod_C0010pb")).count, 1)
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "englishpod_C0010pb")).firstMatch.tap()
        }

        XCTContext.runActivity(named: "Paused seeking and blind reading") { _ in
            app.buttons["播放"].tap()
            XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5))
            app.buttons["暂停"].tap()
            app.sliders["playbackSlider"].adjust(toNormalizedSliderPosition: 0.2)
            XCTAssertTrue(app.buttons["播放"].exists)
            let seeked = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in position() > 100 }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [seeked], timeout: 10), .completed)
            app.buttons["盲听"].tap()
            XCTAssertTrue(app.staticTexts["盲听中"].waitForExistence(timeout: 10), app.debugDescription)
            app.buttons["盲听"].tap()
            let blindClosed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                !app.staticTexts["盲听中"].exists
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [blindClosed], timeout: 10), .completed, app.debugDescription)
            XCTAssertTrue(app.buttons["播放"].exists)
        }

        XCTContext.runActivity(named: "PDF page and playback persistence after relaunch") { _ in
            let menu = app.buttons["关联文件"]
            XCTAssertTrue(menu.waitForExistence(timeout: 10))
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            app.buttons["关联 PDF"].tap()
            let pdf = app.otherElements["lessonPDF"]
            XCTAssertTrue(pdf.waitForExistence(timeout: 20), app.debugDescription)
            pdf.swipeUp()
            pdf.swipeUp()
            var stablePage: String?
            var lastObserved: String?
            var stableSince = Date()
            let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard let current = pdf.value as? String, current != "0" else {
                    lastObserved = nil
                    return false
                }
                if current != lastObserved {
                    lastObserved = current
                    stableSince = Date()
                    return false
                }
                if Date().timeIntervalSince(stableSince) >= 1.0 {
                    stablePage = current
                    return true
                }
                return false
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 10), .completed, app.debugDescription)
            let page = stablePage
            XCTAssertNotNil(page)
            XCTAssertNotEqual(page, "0")
            let saved = position()
            XCTAssertGreaterThan(saved, 100)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.terminate()
            app.launch()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "englishpod_C0010pb")).firstMatch.tap()
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 10))
            let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in abs(position() - saved) <= 2 }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 10), .completed)
            XCTAssertTrue(pdf.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertEqual(pdf.value as? String, page)
        }
    }
}
