import JavaScriptCore
import XCTest
@testable import LitraKit

/// Runs the page script's pure text functions in JavaScriptCore (no web view needed).
final class WebScriptTests: XCTestCase {
    private var context: JSContext!

    override func setUp() {
        super.setUp()
        context = JSContext()
        context.exceptionHandler = { _, exception in
            XCTFail("JS exception: \(exception?.toString() ?? "?")")
        }
        // Minimal DOM stubs so the script installs outside a browser.
        context.evaluateScript("var window = this; var document = { addEventListener: function () {} };")
        context.evaluateScript(WebScript.source)
    }

    private func locate(_ text: String, _ offset: Int) -> String? {
        let result = context.objectForKeyedSubscript("__litraKit")
            .objectForKeyedSubscript("locate")
            .call(withArguments: [text, offset])
        guard let result, !result.isNull else { return nil }
        return result.objectForKeyedSubscript("word").toString()
    }

    private func sentence(_ block: String, at substring: String) -> String {
        let index = (block as NSString).range(of: substring).location
        return context.objectForKeyedSubscript("__litraKit")
            .objectForKeyedSubscript("sentenceAround")
            .call(withArguments: [block, index])
            .toString()
    }

    func testScriptInstallsOnce() {
        context.evaluateScript("window.__litraKit.marker = 1;")
        context.evaluateScript(WebScript.source)
        XCTAssertEqual(context.evaluateScript("window.__litraKit.marker").toInt32(), 1)
    }

    func testLocateFindsWordAnywhereInside() {
        let text = "“Chemistry,” Dr. Smile said."
        let start = (text as NSString).range(of: "Chemistry").location
        XCTAssertEqual(locate(text, start), "Chemistry")
        XCTAssertEqual(locate(text, start + 4), "Chemistry")
        XCTAssertEqual(locate(text, start + 8), "Chemistry")
    }

    func testLocateReturnsNilOnPunctuationAndSpace() {
        let text = "“Chemistry,” Dr. Smile said."
        XCTAssertNil(locate(text, 0))                                   // opening quote
        XCTAssertNil(locate(text, (text as NSString).range(of: " Dr").location))
        XCTAssertNil(locate(text, -1))
        XCTAssertNil(locate(text, (text as NSString).length))
    }

    func testLocateKeepsApostrophesAndNonLatin() {
        XCTAssertEqual(locate("you don't remember", 6), "don't")
        XCTAssertEqual(locate("Grüße aus Köln", 11), "Köln")
        XCTAssertEqual(locate("Привет мир", 8), "мир")
    }

    func testSentenceAroundPicksTheRightSentence() {
        let block = "The river bank was quiet. She opened an account at the bank. Then she left."
        XCTAssertEqual(sentence(block, at: "account"), "She opened an account at the bank.")
        XCTAssertEqual(sentence(block, at: "river"), "The river bank was quiet.")
        XCTAssertEqual(sentence(block, at: "left"), "Then she left.")
    }

    func testParseLookupResult() {
        XCTAssertEqual(
            WebLookup.parse(#"{"word":"bank","sentence":"The river bank was quiet."}"#),
            WebLookup.Found(word: "bank", sentence: "The river bank was quiet.")
        )
        XCTAssertEqual(WebLookup.parse(#"{"word":"bank","sentence":""}"#)?.sentence, "bank")
        XCTAssertNil(WebLookup.parse(nil))
        XCTAssertNil(WebLookup.parse(NSNull()))
        XCTAssertNil(WebLookup.parse(#"{"word":""}"#))
    }

    func testCSSColor() {
        XCTAssertEqual(WebLookup.cssColor(UIColor(red: 216 / 255, green: 77 / 255, blue: 58 / 255, alpha: 0.6)),
                       "rgba(216, 77, 58, 0.60)")
    }
}
