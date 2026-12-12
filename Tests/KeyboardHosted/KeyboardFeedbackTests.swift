import UIKit
import XCTest
@testable import KeyboardHost

final class KeyboardFeedbackTests: XCTestCase {
    @MainActor func testKeyboardAcceptsSystemInputClicks() throws {
        let controller = KeyboardViewController()
        controller.loadViewIfNeeded()
        let input = try XCTUnwrap(controller.inputView)
        XCTAssertIdentical(input,controller.view)
        XCTAssertEqual(input.inputViewStyle,.default)
        XCTAssertFalse(input.allowsSelfSizing)
        let feedback = input as? UIInputViewAudioFeedback
        XCTAssertEqual(feedback?.enableInputClicksWhenVisible,true)
        let surface = try XCTUnwrap(controller.children.first?.view)
        for width in [375,402,440] {
            let size = CGSize(width:CGFloat(width),height:KeyboardViewController.Heights.typing)
            input.frame = CGRect(origin:.zero,size:size)
            input.setNeedsLayout()
            input.layoutIfNeeded()
            XCTAssertEqual(surface.frame,input.bounds)
            XCTAssertEqual(surface.frame.size,size)
        }
    }
}
