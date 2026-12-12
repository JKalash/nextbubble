import XCTest
@testable import KeyboardHost

@MainActor final class KeyPressOrderTests: XCTestCase {
    func testDeleteAndReplacementSettleInPressOrder() {
        let keys = KeyPressOrder()
        let finger = NSObject()
        let id = ObjectIdentifier(finger)
        var typed = "havr"
        let delete = DeleteKey.Coordinator(order:keys) {
            _ = typed.popLast()
        }
        for liftDeleteFirst in [false,true] {
            typed = "havr"
            delete.startRepeating()
            keys.begin(id, canHold:false, change:{ _,_ in }) { _,_ in typed += "e" }
            XCTAssertEqual(typed,"hav")
            if liftDeleteFirst { delete.finishPress() }
            keys.end(id,.zero)
            if !liftDeleteFirst { delete.finishPress() }
            XCTAssertEqual(typed,"have")
        }
        keys.begin(id, canHold:false, change:{ _,_ in }) { _,_ in typed += "x" }
        delete.startRepeating()
        XCTAssertEqual(typed,"havex")
        delete.finishPress()
        keys.end(id,.zero)
        XCTAssertEqual(typed,"have")
    }

    func testNewKeyStopsHeldDeleteAndLateLiftCannotDeleteAgain() async throws {
        let keys = KeyPressOrder()
        let finger = NSObject()
        let id = ObjectIdentifier(finger)
        var typed = "a"
        let first = expectation(description:"Delete repeated")
        let delete = DeleteKey.Coordinator(order:keys) {
            if typed == "a" { first.fulfill() }
            _ = typed.popLast()
        }
        delete.startRepeating()
        await fulfillment(of:[first],timeout:2)
        keys.begin(id, canHold:false, change:{ _,_ in }) { _,_ in typed += "b" }
        keys.end(id,.zero)
        try await Task.sleep(for:.milliseconds(180))
        XCTAssertEqual(typed,"b")
        delete.finishPress()
        XCTAssertEqual(typed,"b")
        delete.startRepeating()
        delete.cancel()
        delete.finishPress()
        XCTAssertEqual(typed,"b")
    }

    func testFasterSecondThumbNeverReversesAPair() {
        let keys = KeyPressOrder()
        let fingers = [NSObject(), NSObject()]
        let first = ObjectIdentifier(fingers[0]), second = ObjectIdentifier(fingers[1])
        var typed = ""
        for pair in ["th","ht","ll","ma","a3","3 "," y","yo","u?"] {
            let previous = typed
            keys.begin(first, canHold: true, change: { _,_ in }) { _,_ in typed.append(pair.first!) }
            XCTAssertEqual(typed, previous)
            keys.begin(second, canHold: true, change: { _,_ in }) { _,_ in typed.append(pair.last!) }
            XCTAssertEqual(typed, previous + String(pair.first!))
            keys.end(second, .zero)
            keys.end(first, .zero)
            XCTAssertEqual(typed, previous + pair)
        }
    }

    func testOldMovesAndCancelsCannotAffectANewerTouch() {
        let keys = KeyPressOrder()
        let first = NSObject(), second = NSObject()
        let a = ObjectIdentifier(first), b = ObjectIdentifier(second)
        var typed = ""
        var highlighted = false
        keys.begin(a, canHold:false, change:{ _,_ in }) { _,_ in typed += "a" }
        keys.begin(b, canHold:false, change:{ drag,_ in highlighted = drag != nil }) { drag,_ in
            XCTAssertEqual(drag, .zero)
            typed += "b"
        }
        keys.move(a, CGSize(width:400, height:400))
        keys.cancel(a)
        keys.end(a, .zero)
        XCTAssertTrue(highlighted)
        keys.end(b, .zero)
        XCTAssertFalse(highlighted)
        keys.end(b, .zero)
        XCTAssertEqual(typed, "ab")
    }

    func testCancelledHoldCannotReopenOrInsert() async throws {
        let keys = KeyPressOrder()
        let finger = NSObject()
        let id = ObjectIdentifier(finger)
        for interrupted in [false, true] {
            keys.begin(id, canHold:true, change:{ _,open in XCTAssertFalse(open) }) { _,_ in
                XCTFail("Cancelled touch typed")
            }
            if interrupted { keys.finish(cancelled:true) } else { keys.cancel(id) }
            keys.end(id, .zero)
        }
        try await Task.sleep(for:.milliseconds(580))
    }

    func testSelectedAccentSettlesBeforeNextLetter() async throws {
        let keys = KeyPressOrder()
        let first = NSObject(), second = NSObject()
        let e = ObjectIdentifier(first), t = ObjectIdentifier(second)
        let choices = KeyVariants(base:"e", uppercase:false, opensLeft:false)
        var typed = ""
        let opened = expectation(description:"accent picker")
        keys.begin(e, canHold:true, change:{ drag,open in
            if open && drag == .zero { opened.fulfill() }
        }) { drag, open in
            XCTAssertTrue(open)
            typed += choices.choices[choices.index(drag:drag.width, step:40)]
        }
        await fulfillment(of:[opened],timeout:2)
        keys.move(e, CGSize(width:40,height:0))
        keys.begin(t, canHold:false, change:{ _,_ in }) { _,_ in typed += "t" }
        keys.end(t,.zero)
        keys.end(e,.zero)
        XCTAssertEqual(typed,"ét")
    }
}
