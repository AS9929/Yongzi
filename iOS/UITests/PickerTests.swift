// Copyright © 2026 Max
// 在模拟器里实际点一遍：从「文件」里选字体包或文件夹，转换，查看结果。
//
// 用 Scripts/ui-test-ios.sh 运行，它会先把合成的字体包放进模拟器「我的 iPhone」的根目录：
// 演示包.zip、字体包/演示包.zip 和解压后的文件夹 解压的包。
import XCTest

final class PickerTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(
            atPath: "/tmp/yz-uitest", withIntermediateDirectories: true)
        app.launchArguments = ["-reset", "YES"]
        app.launch()
    }

    private func snap(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(
            to: URL(fileURLWithPath: "/tmp/yz-uitest/\(name).png"))
    }

    private func cell(_ name: String) -> XCUIElement {
        app.cells.matching(NSPredicate(format: "identifier BEGINSWITH %@", name)).firstMatch
    }

    /// 打开选取器，走到「我的 iPhone」，直到看见 name。
    private func browse(with button: String, to name: String) {
        app.buttons[button].tap()
        XCTAssertTrue(app.buttons["Browse"].waitForExistence(timeout: 30))
        app.buttons["Browse"].tap()
        let location = app.staticTexts["On My iPhone"].firstMatch
        if !cell(name).waitForExistence(timeout: 8), location.exists {
            // 第一次打开时停在位置列表。
            location.tap()
        }
        XCTAssertTrue(cell(name).waitForExistence(timeout: 20))
    }

    /// 多选或选文件夹时要再点「Open」，单选文件时点一下就直接打开了。
    private func confirm() {
        let open = app.buttons["Open"]
        if open.waitForExistence(timeout: 3), open.isEnabled { open.tap() }
    }

    private func convertAndCheck(_ name: String) {
        let convert = app.buttons["转换"]
        XCTAssertTrue(convert.waitForExistence(timeout: 60), "选完以后字体包没有出现在主界面")
        wait(
            for: [
                expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: convert)
            ], timeout: 60)
        snap("\(name)-ready")
        convert.tap()
        XCTAssertTrue(app.buttons["查看结果"].waitForExistence(timeout: 60))
        snap("\(name)-done")
    }

    func testPickFile() {
        browse(with: "选择字体包", to: "演示包")
        cell("演示包").tap()
        confirm()
        convertAndCheck("file")
    }

    func testPickFileInsideFolder() {
        browse(with: "选择字体包", to: "字体包")
        cell("字体包").tap()
        XCTAssertTrue(cell("演示包").waitForExistence(timeout: 20), "点文件夹应当进入它")
        cell("演示包").tap()
        confirm()
        convertAndCheck("nested")
    }

    func testPickFolder() {
        browse(with: "选择解压后的文件夹", to: "解压的包")
        cell("解压的包").tap()
        // 点文件夹是进入它，「Open」选的是当前所在的文件夹。
        XCTAssertTrue(cell("中文").waitForExistence(timeout: 20))
        snap("folder-inside")
        confirm()
        sleep(4)
        snap("folder-after-open")
        convertAndCheck("folder")
    }
}
