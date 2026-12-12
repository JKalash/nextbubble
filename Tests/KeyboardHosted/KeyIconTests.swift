import SwiftUI
import XCTest
@testable import KeyboardHost

extension XCTestCase {
    // Use the reference size even when running on a smaller simulator.
    @MainActor fileprivate func render(_ view: some View, height: CGFloat) throws -> CGContext {
        let size = CGSize(width: 440, height: height)
        let keys = view
            .frame(width: size.width, height: size.height)
            .background(Style.keyboard)
            .environment(\.displayScale, 3)
            .environment(\.colorScheme, .dark)
        let host = UIHostingController(rootView: keys)
        host.safeAreaRegions = []
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        try XCTSkipUnless(scene.screen.scale == 3, "The reference uses the 3× system symbols.")
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 120, width: size.width, height: size.height)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let result = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            XCTAssertTrue(host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true))
        }
        let image = try XCTUnwrap(result.cgImage)
        XCTAssertEqual(image.width, 1320)
        XCTAssertEqual(image.height, Int(height * 3))
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(origin: .zero, size: CGSize(width: image.width, height: image.height)))
        return context
    }

    @MainActor func checkKeyboard(_ state: KeyboardState) throws {
        // The extension ends 225 px above the bottom of the supplied screen.
        // Include the toolbar so changes to its height or padding are caught.
        let height = KeyboardViewController.Heights.height(for: state, compact: false)
        XCTAssertEqual(height, state.showsInlineReplies ? 324 : 272)
        let keyboard = KeyboardSurface(state: state)
        let context = try render(keyboard, height: height)
        try checkPortraitFaces(in: context, firstRow: 1983 - (2868 - 225 - context.height))
    }
}

final class KeyIconTests: XCTestCase {
    @MainActor func testAllPortraitFacesAtReferenceSize() throws {
        try checkKeyboard(KeyboardState())
    }

    @MainActor func testPortraitSymbols() throws {
        let keys = TypingKeys(compact: false, type: { _ in }, delete: {},
                              returnAction: .search(enabled: true)) { EmptyView() }
            .padding(.horizontal, 10.0 / 3)
        let context = try render(keys, height: 224)
        defer { withExtendedLifetime(context) {} }
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // The visible face begins 16 pixels below the top of each tap area.
        func check(_ name: String, row: Int, x: Int, top: Int, height: Int) throws {
            let origin = 16 + 168 * row
            let rows = (0..<135).filter { y in
                (x-45...x+45).contains { column in bytes[((y + origin) * context.width + column) * 4 + 1] > 176 }
            }
            let first = try XCTUnwrap(rows.first, name)
            let last = try XCTUnwrap(rows.last, name)
            XCTAssertEqual(first, top, accuracy: 1, name)
            XCTAssertEqual(last - first + 1, height, accuracy: 1, name)
        }
        try check("H", row: 1, x: 790, top: 34, height: 53)
        try check("Shift", row: 2, x: 95, top: 43, height: 52)
        try check("Delete", row: 2, x: 1225, top: 44, height: 51)
        try check("Emoji", row: 3, x: 254, top: 37, height: 57)
        try check("Search", row: 3, x: 1148, top: 35, height: 55)
    }

    @MainActor func testMagnifiedLettersStayInsideKeyboard() throws {
        // A slide keeps the same preview visible without sampling mid-animation.
        // The first row has 140 px above it. A and L also own the outside margins.
        for (letter, row, left, center) in [("q",0,10,103), ("p",0,1180,1217),
                                             ("a",1,10,140), ("h",1,725,790), ("l",1,1115,1180)] {
            let outer = letter != "h"
            let margin: CGFloat = outer && row == 1 ? 65 : 0
            let key = CharacterKey(title: letter, margin: margin / 3, leadingEdge: left == 10,
                                   firstRow: row == 0, outerKey: outer,
                                   variants: KeyVariants(base: letter, uppercase: false, opensLeft: left > 10),
                                   compact: false, sliding: true, order: KeyPressOrder()) { _ in }
                .frame(width: (130 + margin) / 3, height: 56)
                .position(x: (CGFloat(left + 65) + margin / 2) / 3, y: CGFloat(140 + 168 * row + 84) / 3)
            let context = try render(key, height: 160)
            defer { withExtendedLifetime(context) {} }
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            func green(_ x: Int, _ y: Int) -> UInt8 { bytes[(y * context.width + x) * 4 + 1] }
            let top = row == 0 ? 2 : 118
            let span = (0..<context.width).filter { green($0, top + 98) > 60 }
            XCTAssertEqual(span.first, center - 93, letter)
            XCTAssertEqual(span.count, 186, letter)
            XCTAssertLessThan(green(center, top - 1), 60, letter)
            XCTAssertGreaterThan(green(center, top), 60, letter)
            XCTAssertGreaterThan(green(center, top + 196), 60, letter)
            if letter == "h" {
                let ink = (0..<197).filter { y in
                    (center-60...center+60).contains { green($0, top + y) > 176 }
                }
                XCTAssertEqual(ink.count, 80, accuracy: 1)
                let gap = (197..<206).map { green(center, top + $0) }
                XCTAssertTrue(gap.allSatisfy { $0 < 60 })
                XCTAssertGreaterThan(green(center, top + 206), 60)
            }
        }
    }
}
