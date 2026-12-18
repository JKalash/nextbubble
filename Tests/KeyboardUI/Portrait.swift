import XCTest

@MainActor extension XCTestCase {
    // Accessibility frames include the inter-key tap areas. Also check the
    // rendered faces against the 3x Pro Max portrait reference, in pixels.
    func checkPortraitFaces(_ screenshot: XCUIScreenshot, system: Bool = false) throws {
        let image = try XCTUnwrap(screenshot.image.cgImage)
        guard image.width == 1320, image.height == 2868 else { return }
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
                                              bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        try checkPortraitFaces(in: context, firstRow: 1983, system: system)
    }

    // Shared by full-device screenshots and the fixed-width extension render.
    func checkPortraitFaces(in context: CGContext, firstRow: Int, system: Bool = false) throws {
        guard context.width == 1320, context.bytesPerRow == 1320 * 4,
              firstRow > 0, firstRow + 3 * 168 + 135 < context.height else {
            return XCTFail("Unexpected portrait buffer or keyboard position")
        }
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func face(_ x: Int, _ y: Int) -> Bool { bytes[(x + context.width * y) * 4 + 1] > 49 }
        let rows = [
            [20..<131] + (1...9).map { (19 + $0 * 130)..<(131 + $0 * 130) },
            (0...8).map { (84 + $0 * 130)..<(196 + $0 * 130) },
            [20..<170] + (1...7).map { (84 + $0 * 130)..<(196 + $0 * 130) } + [1150..<1301],
            system ? [20..<164, 182..<326, 344..<976, 994..<1301] : [20..<164, 182..<976, 994..<1301]
        ]
        for (row, keys) in rows.enumerated() {
            let top = firstRow + 168 * row
            let mismatches = (0..<context.width).filter { x in
                face(x, top + 67) != keys.contains { $0.contains(x) }
            }
            XCTAssertEqual(mismatches, [], "Unexpected face or gap on row \(row)")
            for key in keys {
                let x = key.lowerBound + key.count / 2
                XCTAssertFalse(face(x, top - 1))
                XCTAssertTrue(face(x, top))
                XCTAssertTrue(face(x, top + 134))
                XCTAssertFalse(face(x, top + 135))
            }
        }
    }
}
