import XCTest

final class LanguageTests: FirstRunCase {
    func testSpanishReaderOnEnglishPhone() {
        app.launchArguments = ["-AppleLanguages", "(en, es)", "-AppleLocale", "en_ES"]
        start()
        XCTAssertEqual(button("maya.start").label, "Agree & start")
        tap("account.explanationLanguage")
        tap("Español")
        tap("maya.start")
        see("Maya, vale siéntate un momento")
        XCTAssertFalse(app.staticTexts["Maya, ok sit down for a sec"].exists)
    }

    func testSpanishFirstRunReadsEnglishAndInsertsOnlyEnglish() {
        app.launchArguments = ["-AppleLanguages", "(es, en)", "-AppleLocale", "es_ES"]
        start()
        XCTAssertEqual(button("maya.start").label, "Aceptar y empezar")
        shot("SpanishWelcome", settle: 1.6)
        tap("maya.start")
        see("Maya, vale siéntate un momento")
        for answer in ["que ha pasado", "jaja en serio", "que venga"] {
            type(answer, into: "maya.message")
            tap("maya.send")
            XCTAssertFalse(app.alerts.firstMatch.exists)
        }
        see("Tu Bubbleprint crece mientras escribes.")
        shot("SpanishLearning")
        tap("maya.decline")
        tap("Abrir Ajustes")
        see("oye sigues libre el sábado?")
        focusLive()
        XCTAssertFalse(app.buttons["Activar"].exists)
        type("si", into: "live.field")
        let suggestion = button("live.suggestion")
        XCTAssertTrue(suggestion.label.contains("el sábado me va bien"))
        suggestion.tap()
        tap("live.send")
        tap("Siguiente")
        tap("first.signIn.later")
        XCTAssertTrue(button("paste.message").label.contains("Does Saturday at 8 work for you?"))
        tap("paste.message")
        tap("paste.copy")
        see("¿Te viene bien el sábado a las 8?")
        shot("SpanishCopy", settle: 1.6)
        tap("paste.insert")
        XCTAssertEqual(app.descendants(matching: .any)["paste.draft"].firstMatch.value as? String, "Yes, perfect. See you!")
        XCTAssertFalse(app.staticTexts["Sí, perfecto. ¡Nos vemos!"].exists)
        finishSample(spanish: true)
        button("Comprobar pegado")
        tap("Más tarde")
        tap("Listo")
        button("Cuenta y plan")
        shot("SpanishHome")
    }
}
