import XCTest

final class BikaSmokeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testSearchPaginationSortAndBackNavigation() throws {
        let app = launchApp(resetState: true)

        openSearchAndRunQuery(in: app)
        let firstResult = app.buttons["search.result.comic-search-1"]
        XCTAssertTrue(firstResult.waitForExistence(timeout: 5))

        let nextPageButton = app.buttons["pagination.next"]
        XCTAssertTrue(nextPageButton.waitForExistence(timeout: 3))
        nextPageButton.tap()

        let gammaResult = app.buttons["search.result.comic-search-3"]
        XCTAssertTrue(gammaResult.waitForExistence(timeout: 5))
        gammaResult.tap()
        XCTAssertTrue(app.buttons["comicDetail.openComments"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(gammaResult.waitForExistence(timeout: 5))

        let likedSortButton = app.buttons["search.sort.ld"]
        XCTAssertTrue(likedSortButton.waitForExistence(timeout: 3))
        likedSortButton.tap()

        XCTAssertTrue(app.staticTexts["爱心榜首"].waitForExistence(timeout: 5))
    }

    func testCommentsAndChildCommentsOpenWithoutInfiniteLoading() throws {
        let app = launchApp(resetState: true)

        openComicDetail(in: app)

        let commentsButton = app.buttons["comicDetail.openComments"]
        XCTAssertTrue(commentsButton.waitForExistence(timeout: 5))
        commentsButton.tap()

        let firstComment = app.staticTexts["第一页第一条评论"]
        XCTAssertTrue(firstComment.waitForExistence(timeout: 5))
        let lowerComment = app.staticTexts["第一页第八条评论"]
        for _ in 0..<6 where !lowerComment.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(lowerComment.waitForExistence(timeout: 5))
        XCTAssertTrue(lowerComment.isHittable)
        lowerComment.tap()

        XCTAssertTrue(app.staticTexts["子评论内容"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(app.navigationBars["评论"].waitForExistence(timeout: 5))
        XCTAssertTrue(lowerComment.waitForExistence(timeout: 5))
        XCTAssertTrue(lowerComment.isHittable)
        XCTAssertFalse(firstComment.isHittable)
    }

    func testImageCacheCanBeInspectedAndCleared() throws {
        let app = launchApp(resetState: true)

        openSettings(in: app)

        XCTAssertTrue(app.staticTexts["settings.imageCacheSize"].waitForExistence(timeout: 5))
        let clearButton = app.buttons["settings.clearImageCache"]
        XCTAssertTrue(clearButton.waitForExistence(timeout: 5))
        clearButton.tap()

        let confirmButton = app.buttons["清理"]
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 5))
        confirmButton.tap()

        XCTAssertTrue(app.staticTexts["settings.imageCacheMessage"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["settings.imageCacheMessage"].label, "图片缓存已清理")
    }

    func testSettingsShowsImageDiagnosticsAndPrivacyWarningBeforeExport() {
        let app = launchApp(resetState: true)
        openSettings(in: app)

        let count = app.staticTexts["settings.imageDiagnostics.count"]
        for _ in 0..<6 where !count.exists {
            app.swipeUp()
        }
        XCTAssertTrue(count.waitForExistence(timeout: 5))

        app.buttons["settings.imageDiagnostics.export"].tap()

        XCTAssertTrue(
            app.staticTexts["导出文件包含完整图片 URL，请只发送给可信对象。"]
                .waitForExistence(timeout: 3)
        )
        XCTAssertTrue(app.buttons["继续导出"].exists)
        app.buttons["取消"].tap()
    }

    func testReaderProgressRestoresAfterRelaunch() throws {
        var app = launchApp(resetState: true)

        openComicDetail(in: app)

        let episodeButton = app.buttons["comicDetail.episode.1"]
        XCTAssertTrue(episodeButton.waitForExistence(timeout: 5))
        episodeButton.tap()

        let toggleModeButton = app.buttons["reader.toggleMode"]
        XCTAssertTrue(toggleModeButton.waitForExistence(timeout: 5))
        toggleModeButton.tap()

        let nextEpisodeButton = app.buttons["reader.nextEpisode"]
        XCTAssertTrue(nextEpisodeButton.waitForExistence(timeout: 5))
        nextEpisodeButton.tap()

        XCTAssertTrue(app.staticTexts["第2话"].waitForExistence(timeout: 5))
        app.buttons["reader.close"].tap()

        app.terminate()

        app = launchApp(resetState: false)
        openComicDetail(in: app)

        let continueReadingButton = app.buttons["comicDetail.continueReading"]
        XCTAssertTrue(continueReadingButton.waitForExistence(timeout: 5))
        continueReadingButton.tap()

        XCTAssertTrue(app.staticTexts["第2话"].waitForExistence(timeout: 5))
    }

    func testReaderCenterTapHidesAndShowsToolbar() throws {
        let app = launchApp(resetState: true)

        openComicDetail(in: app)

        let episodeButton = app.buttons["comicDetail.episode.1"]
        XCTAssertTrue(episodeButton.waitForExistence(timeout: 5))
        episodeButton.tap()

        let closeButton = app.buttons["reader.close"]
        XCTAssertTrue(closeButton.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["1/2"].waitForExistence(timeout: 5))

        // From the page, not the app: see `testReaderKeepsItsPageWhenSwitchingFromScrollingToPaging`.
        let readerCenter = app.descendants(matching: .any)["reader.page.1"].firstMatch.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
        )
        readerCenter.tap()
        XCTAssertTrue(closeButton.waitForNonExistence(timeout: 2))

        readerCenter.tap()
        XCTAssertTrue(closeButton.waitForExistence(timeout: 2))
    }

    func testReaderKeepsItsPageWhenSwitchingFromScrollingToPaging() throws {
        let app = launchApp(resetState: true, scenario: "longChapter")
        openComicDetail(in: app)

        let episodeButton = app.buttons["comicDetail.episode.1"]
        XCTAssertTrue(episodeButton.waitForExistence(timeout: 5))
        episodeButton.tap()

        let toggleModeButton = app.buttons["reader.toggleMode"]
        XCTAssertTrue(toggleModeButton.waitForExistence(timeout: 5))
        toggleModeButton.tap()
        for _ in 0..<3 { app.swipeUp() }

        // Resizes the reader where the device allows it; a phone locked to portrait ignores it.
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 1.5)
        }

        toggleModeButton.tap()
        let counter = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '/12'")).firstMatch
        XCTAssertTrue(counter.waitForExistence(timeout: 5))
        let page = try XCTUnwrap(counter.label.split(whereSeparator: { "–/".contains($0) }).first)
        XCTAssertNotEqual(page, "1", "the chapter should have scrolled")

        // The page the counter names — the first of two, on a wide screen — is the one on
        // screen. Measured from the leading edge:
        // the app's own frame keeps its portrait size on an unfolded iPhone Duo.
        let shownPage = app.descendants(matching: .any)["reader.page.\(page)"].firstMatch
        XCTAssertTrue(shownPage.waitForExistence(timeout: 5))
        XCTAssertEqual(shownPage.frame.minX, 0, accuracy: 2)
    }

    func testProgressSliderJumpsToAPageInEitherMode() throws {
        let app = launchApp(resetState: true, scenario: "longChapter")
        openComicDetail(in: app)

        let episodeButton = app.buttons["comicDetail.episode.1"]
        XCTAssertTrue(episodeButton.waitForExistence(timeout: 5))
        episodeButton.tap()

        let slider = app.sliders["reader.progress"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 1)
        assertReader(isShowingPage: 12, in: app)

        app.buttons["reader.toggleMode"].tap()
        assertReader(isShowingPage: 12, in: app)
        slider.adjust(toNormalizedSliderPosition: 0)
        assertReader(isShowingPage: 1, in: app)
    }

    func testReadingRightToLeftKeepsThePageInPlaceAcrossRotation() throws {
        let app = launchApp(resetState: true, scenario: "longChapter")
        openComicDetail(in: app)

        let episodeButton = app.buttons["comicDetail.episode.1"]
        XCTAssertTrue(episodeButton.waitForExistence(timeout: 5))
        episodeButton.tap()

        app.buttons["reader.pagingMenu"].tap()
        app.buttons["从右往左翻页"].tap()
        app.swipeRight()

        let secondPage = app.descendants(matching: .any)["reader.page.2"].firstMatch
        XCTAssertTrue(secondPage.waitForExistence(timeout: 5))
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 1.5)
            // Alone it fills the screen; facing page 3 it is the right half.
            let thirdPage = app.descendants(matching: .any)["reader.page.3"].firstMatch
            let isPaired = app.staticTexts["2–3/12"].exists
            XCTAssertEqual((isPaired ? thirdPage : secondPage).frame.minX, 0, accuracy: 2)
            if isPaired {
                XCTAssertEqual(secondPage.frame.minX, thirdPage.frame.maxX, accuracy: 4)
            }
        }
    }

    private func assertReader(isShowingPage page: Int, in app: XCUIApplication, line: UInt = #line) {
        // The last pages may share the screen on a wide device: "11–12/12".
        let counter = app.staticTexts.matching(
            NSPredicate(format: "label == %@ OR label ENDSWITH %@", "\(page)/12", "–\(page)/12")
        ).firstMatch
        XCTAssertTrue(counter.waitForExistence(timeout: 5), "counter for page \(page)", line: line)
    }

    func testImageQualityPersistsAndRecordedByMockRequests() throws {
        var app = launchApp(resetState: true)

        openSettings(in: app)

        let highQualityButton = app.buttons["settings.imageQuality.high"]
        XCTAssertTrue(highQualityButton.waitForExistence(timeout: 5))
        highQualityButton.tap()

        app.terminate()

        app = launchApp(resetState: false)
        openSearchAndRunQuery(in: app)
        XCTAssertTrue(app.buttons["search.result.comic-search-1"].waitForExistence(timeout: 5))

        openSettings(in: app)

        let recordedQualityValue = app.staticTexts["settings.lastMockImageQualityValue"]
        for _ in 0..<6 where !recordedQualityValue.exists {
            app.swipeUp()
        }
        XCTAssertTrue(recordedQualityValue.waitForExistence(timeout: 5))
        XCTAssertEqual(recordedQualityValue.label, "high")
    }

    func testAuthorResultsReturnToListAfterOpeningComicDetail() throws {
        let app = launchApp(resetState: true)

        openComicDetail(in: app)

        let authorButton = app.buttons["测试作者"]
        XCTAssertTrue(authorButton.waitForExistence(timeout: 5))
        authorButton.tap()

        let authorResult = app.buttons["author.result.comic-search-1"]
        XCTAssertTrue(authorResult.waitForExistence(timeout: 5))
        authorResult.tap()

        XCTAssertTrue(app.buttons["comicDetail.openComments"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(authorResult.waitForExistence(timeout: 5))
    }

    func testFavouritesReturnToListAfterOpeningComicDetail() throws {
        let app = launchApp(resetState: true)

        tabButton("我的", in: app).tap()

        let favouritesButton = app.buttons["我的收藏"]
        XCTAssertTrue(favouritesButton.waitForExistence(timeout: 5))
        favouritesButton.tap()

        let favouriteResult = app.buttons["favourites.result.comic-favourite-1"]
        XCTAssertTrue(favouriteResult.waitForExistence(timeout: 5))
        favouriteResult.tap()

        XCTAssertTrue(app.buttons["comicDetail.openComments"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(favouriteResult.waitForExistence(timeout: 5))
    }

    @discardableResult
    private func launchApp(resetState: Bool, scenario: String = "smoke") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing", "-ui-authenticated"]
        if resetState {
            app.launchArguments += ["-ui-reset-state"]
        }
        app.launchEnvironment["UI_TEST_SCENARIO"] = scenario
        app.launchEnvironment["UI_TEST_STORE_SUITE"] = "com.noasse.bika.ui-tests"
        app.launch()

        XCTAssertTrue(tabButton("搜索", in: app).waitForExistence(timeout: 8))
        return app
    }

    /// Tabs are only inside a `TabBar` element when the bar is at the bottom; at the top of an
    /// iPad or down the side of an iPhone Duo they are plain buttons.
    private func tabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let inTabBar = app.tabBars.buttons[title]
        return inTabBar.exists ? inTabBar : app.buttons[title].firstMatch
    }

    private func openSearchAndRunQuery(in app: XCUIApplication) {
        tabButton("搜索", in: app).tap()

        let searchField = app.textFields["search.keywordField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("smoke\n")
    }

    private func openComicDetail(in app: XCUIApplication) {
        openSearchAndRunQuery(in: app)
        let firstResult = app.buttons["search.result.comic-search-1"]
        XCTAssertTrue(firstResult.waitForExistence(timeout: 5))
        firstResult.tap()
    }

    private func openSettings(in app: XCUIApplication) {
        tabButton("我的", in: app).tap()

        let settingsButton = app.buttons["profile.openSettings"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()
    }
}
