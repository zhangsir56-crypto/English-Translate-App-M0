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

        func browseToFixturesFolder() {
            // Files may reopen Recents. Browse through the actual local provider.
            if app.buttons["Browse"].exists { app.buttons["Browse"].tap() }
            let local = app.descendants(matching: .any)["On My iPhone"].firstMatch
            if !local.exists && app.buttons["Browse"].exists { app.buttons["Browse"].tap() }
            if local.waitForExistence(timeout: 5) { local.tap() }
            let folder = app.descendants(matching: .any)["M0Probe"].firstMatch
            if folder.waitForExistence(timeout: 5) { folder.tap() }
        }

        func choose(_ filename: String) {
            browseToFixturesFolder()
            let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filename)).firstMatch
            XCTAssertTrue(file.waitForExistence(timeout: 15), app.debugDescription)
            file.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            let open = app.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开"])).firstMatch
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
            let outcome = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                !cancel.exists || (open.exists && open.isHittable && open.isEnabled)
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [outcome], timeout: 15), .completed, app.debugDescription)
            if cancel.exists && open.exists && open.isHittable && open.isEnabled { open.tap() }
            let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                !app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch.exists
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 15), .completed, app.debugDescription)
        }

        func position() -> Int {
            parsePosition(app.staticTexts["playbackPosition"].label)
        }

        func parsePosition(_ label: String) -> Int {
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
            XCTAssertGreaterThanOrEqual(landed, 0)
            // Separate XCUI queries can cross a five-second cue boundary or reuse a stale identifier.
            for cue in (landed / 5 + 1)...(landed / 5 + 2) {
                let deadline = ProcessInfo.processInfo.systemUptime + 9
                var last = "无快照"
                var matched = false
                repeat {
                    let root = try app.snapshot()
                    var nodes = [root]
                    var seconds = -1
                    var diagnostic = ""
                    var drawn = ""
                    while let node = nodes.popLast() {
                        switch node.identifier {
                        case "playbackPosition": seconds = parsePosition(node.label)
                        case "captionDiagnostics": diagnostic = node.label
                        case let id where id.hasPrefix("cue-"): drawn = id
                        default: break
                        }
                        nodes.append(contentsOf: node.children)
                    }
                    last = "播放秒数 \(seconds)，预期句索引 \(cue)，\(diagnostic)，\(drawn)"
                    matched = seconds / 5 == cue
                        && diagnostic == "应在第 \(cue + 1) 句 · 已着色 \(cue + 1)"
                        && drawn == "cue-\(cue)-drawn-\(cue)-previewed"
                    if matched { break }
                    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
                } while ProcessInfo.processInfo.systemUptime < deadline
                XCTAssertTrue(matched, last)
            }
            XCTAssertTrue(app.staticTexts["captionDiagnostics"].isHittable)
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
            browseToFixturesFolder()
            let pdfFile = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "010 - Driving Sales")).firstMatch
            XCTAssertTrue(pdfFile.waitForExistence(timeout: 15), app.debugDescription)
            XCTAssertTrue(pdfFile.isEnabled, app.debugDescription)
            let mp3File = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "englishpod_C0010pb")).firstMatch
            if mp3File.exists { XCTAssertFalse(mp3File.isEnabled, app.debugDescription) }
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 5), app.debugDescription)
            cancel.tap()
            let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !cancel.exists }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 15), .completed, app.debugDescription)
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 10), app.debugDescription)
            return
        }

        XCTContext.runActivity(named: "Import cancel and duplicate via system Files") { _ in
            openPicker("MP3 / MP4")
            app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"])).firstMatch.tap()
            XCTAssertTrue(app.staticTexts["导入 MP3、MP4 或 PDF 开始学习"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.searchFields["搜索课程标题"].exists)
            openPicker("MP3 / MP4")
            choose("englishpod_C0010pb")
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 30), app.debugDescription)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            openPicker("MP3 / MP4")
            choose("englishpod_C0010pb")
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 30))
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "englishpod_C0010pb")).count, 1)
            XCTAssertTrue(app.buttons["课程库"].waitForExistence(timeout: 5), app.debugDescription)
            app.buttons["生词本"].tap()
            XCTAssertTrue(app.staticTexts["还没有收藏"].waitForExistence(timeout: 5), app.debugDescription)
            app.buttons["设置"].tap()
            XCTAssertTrue(app.staticTexts["设备状态"].waitForExistence(timeout: 5), app.debugDescription)
            app.buttons["课程库"].tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "englishpod_C0010pb")).firstMatch.waitForExistence(timeout: 5))
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "englishpod_C0010pb")).firstMatch.tap()
        }

        XCTContext.runActivity(named: "Paused seeking and blind reading") { _ in
            app.buttons["播放"].tap()
            XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5))
            app.buttons["lessonQuery"].tap()
            let closeQuery = app.buttons["closeLessonQuery"]
            XCTAssertTrue(closeQuery.waitForExistence(timeout: 5))
            let input = app.descendants(matching: .any)["manualQueryInput"].firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 5), app.debugDescription)
            input.tap()
            input.typeText("take care")
            app.buttons["预览选文"].tap()
            let save = app.buttons["saveVocabulary"]
            XCTAssertTrue(save.waitForExistence(timeout: 5), app.debugDescription)
            if !save.isHittable { app.swipeUp() }
            app.buttons["暂不保存"].tap()
            XCTAssertTrue(save.waitForNonExistence(timeout: 5))
            app.buttons["加入生词本？"].tap()
            XCTAssertTrue(save.waitForExistence(timeout: 5))
            if !save.isHittable { app.swipeUp() }
            save.tap()
            XCTAssertTrue(app.descendants(matching: .any)["已加入生词本"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
            closeQuery.tap()
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 5))
            app.buttons["播放"].tap()
            XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5))
            app.buttons["暂停"].tap()
            app.sliders["playbackSlider"].adjust(toNormalizedSliderPosition: 0.2)
            XCTAssertTrue(app.buttons["播放"].exists)
            let seeked = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in position() > 100 }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [seeked], timeout: 10), .completed)
            let rateButton = app.buttons["倍速"]
            let backButton = app.buttons["后退15秒"]
            XCTAssertTrue(rateButton.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertGreaterThanOrEqual(rateButton.frame.width, 43.5)
            XCTAssertGreaterThanOrEqual(rateButton.frame.height, 43.5)
            XCTAssertLessThan(rateButton.frame.maxX, backButton.frame.minX)
            let initialRateWidth = rateButton.frame.width
            func selectRate(_ title: String, expectedValue: String) {
                // XCTest reports an invalid hit point for this visible SwiftUI Menu container,
                // matching the toolbar Menu workaround in openPicker.
                rateButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                let option = app.buttons[title]
                XCTAssertTrue(option.waitForExistence(timeout: 5), app.debugDescription)
                option.tap()
                let updated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    (rateButton.value as? String) == expectedValue && !option.exists
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed, app.debugDescription)
                XCTAssertEqual(rateButton.frame.width, initialRateWidth, accuracy: 1.0)
                XCTAssertLessThan(rateButton.frame.maxX, backButton.frame.minX)
            }
            selectRate("0.5×", expectedValue: "0.5倍")
            XCTAssertTrue(app.buttons["播放"].exists)
            selectRate("1.5×", expectedValue: "1.5倍")
            XCTAssertTrue(app.buttons["播放"].exists)
            app.buttons["播放"].tap()
            XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5))
            selectRate("0.75×", expectedValue: "0.75倍")
            XCTAssertTrue(app.buttons["暂停"].exists)
            app.sliders["playbackSlider"].adjust(toNormalizedSliderPosition: 0.25)
            selectRate("1.25×", expectedValue: "1.25倍")
            XCTAssertTrue(app.buttons["暂停"].exists)
            selectRate("1×", expectedValue: "1倍")
            app.buttons["暂停"].tap()
            XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 5))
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
            app.buttons["lessonQuery"].tap()
            let close = app.buttons["closeLessonQuery"]
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            close.tap()
            XCTAssertTrue(pdf.waitForExistence(timeout: 5))
            XCTAssertEqual(pdf.value as? String, page)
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

        XCTContext.runActivity(named: "Vocabulary survives relaunch, edits and delete cancellation") { _ in
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.buttons["生词本"].tap()
            let row = app.buttons["vocabularyRow"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(row.label.contains("take care"), row.label)
            let export = app.buttons["exportVocabulary"]
            XCTAssertTrue(export.waitForExistence(timeout: 5), app.debugDescription)
            export.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            app.buttons["全部课程收藏"].tap()
            let saveFile = app.buttons["saveVocabularyFile"]
            XCTAssertTrue(saveFile.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(saveFile.isEnabled)
            app.buttons["writeVocabularyIMA"].tap()
            XCTAssertTrue(app.buttons["连接并读取可写知识库"].waitForExistence(timeout: 5))
            app.buttons["closeIMA"].tap()
            XCTAssertTrue(saveFile.waitForExistence(timeout: 5))
            app.buttons["Markdown"].tap()
            app.buttons["Excel"].tap()
            app.buttons["PDF"].tap()
            XCTAssertTrue(app.buttons["shareVocabularyFile"].isEnabled)
            XCTAssertTrue(saveFile.isEnabled)
            app.buttons["closeVocabularyExport"].tap()
            XCTAssertTrue(saveFile.waitForNonExistence(timeout: 5))
            XCTAssertTrue(row.label.contains("take care"), row.label)
            row.tap()
            let note = app.descendants(matching: .any)["vocabularyNote"].firstMatch
            XCTAssertTrue(note.waitForExistence(timeout: 5))
            note.tap()
            note.typeText("farewell")
            app.buttons["saveVocabularyEdits"].tap()
            XCTAssertTrue(note.waitForNonExistence(timeout: 5))
            row.tap()
            XCTAssertTrue(note.waitForExistence(timeout: 5))
            XCTAssertEqual(note.value as? String, "farewell")
            let remove = app.buttons["deleteVocabulary"]
            if !remove.isHittable { app.swipeUp() }
            remove.tap()
            app.alerts.buttons["取消"].tap()
            XCTAssertTrue(remove.waitForExistence(timeout: 5))
            remove.tap()
            app.alerts.buttons["删除"].tap()
            XCTAssertTrue(app.staticTexts["还没有收藏"].waitForExistence(timeout: 5), app.debugDescription)
        }
    }
}
