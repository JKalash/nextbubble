import SwiftUI
import XCTest
@testable import KeyboardHost

final class KeyIconTests: XCTestCase {
    // Use the reference size even when running on a smaller simulator.
    @MainActor func testPortraitSymbols() throws {
        let keys = TypingKeys(compact: false, type: { _ in }, delete: {},
                              returnAction: .search(enabled: true)) { EmptyView() }
            .padding(.horizontal, 10.0 / 3)
            .frame(width: 440, height: 224)
            .background(Style.keyboard)
            .environment(\.displayScale, 3)
            .environment(\.colorScheme, .dark)
        let host = UIHostingController(rootView: keys)
        host.safeAreaRegions = []
        let size = CGSize(width: 440, height: 224)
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
        guard image.width == 1320, image.height == 672 else { return XCTFail("Unexpected key grid size") }
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(origin: .zero, size: CGSize(width: image.width, height: image.height)))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // The visible face begins 16 pixels below the top of each tap area.
        func check(_ name: String, row: Int, x: Int, top: Int, height: Int) throws {
            let origin = 16 + 168 * row
            let rows = (0..<135).filter { y in
                (x-45...x+45).contains { column in bytes[((y + origin) * image.width + column) * 4 + 1] > 176 }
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
}
