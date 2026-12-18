import XCTest

final class LanguageTests: FirstRunCase {
    func testSpanishReaderOnEnglishPhone() {
        app.launchArguments = ["-AppleLanguages", "(en, es)", "-AppleLocale", "en_ES"]
        start()
        XCTAssertEqual(button("maya.start").label, "Start")
        tap("account.explanationLanguage")
        tap("Español")
        tap("maya.start")
        see("Maya, vale no te enfades")
        XCTAssertFalse(app.staticTexts["Maya, ok don’t be mad"].exists)
    }

    func testSpanishFirstRunReadsEnglishAndInsertsOnlyEnglish() {
        app.launchArguments = ["-AppleLanguages", "(es, en)", "-AppleLocale", "es_ES"]
        start()
        XCTAssertEqual(button("maya.start").label, "Empezar")
        shot("SpanishWelcome", settle: 1.6)
        tap("maya.start")
        see("Maya, vale no te enfades")
        for (i, answer) in ["que ha pasado", "jaja en serio", "que venga"].enumerated() {
            type(answer, into: "maya.message")
            tap("maya.send")
            if i == 0, app.alerts.buttons["Sin conexión"].waitForExistence(timeout: 1) { tap("Sin conexión") }
        }
        see("¿Seguimos aprendiendo cómo escribes?")
        shot("SpanishLearning")
        tap("maya.decline")
        tap("Abrir Ajustes")
        see("oye sigues libre el sábado?")
        focusLive()
        tap("Activar")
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
