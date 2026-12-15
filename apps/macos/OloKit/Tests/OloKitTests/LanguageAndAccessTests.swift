import XCTest
@testable import OloKit

final class LanguageAndAccessTests: XCTestCase {
    // MARK: Olo's language

    func testAutomaticFollowsThePreferredLanguageNotTheAppsEnglish() {
        // A German iPhone running an app that ships English only: Locale.current is "en_DE",
        // Locale.preferredLanguages is ["de-DE", ...]. Olo must listen and answer in German.
        XCTAssertEqual(OloLanguage.resolve(preference: "auto", preferred: ["de-DE", "en-GB"], region: "DE"), "de-DE")
        XCTAssertEqual(OloLanguage.resolve(preference: nil, preferred: ["de"], region: "AT"), "de-AT")
        XCTAssertEqual(OloLanguage.resolve(preference: "auto", preferred: ["pt-BR"], region: "PT"), "pt-BR")
        XCTAssertEqual(OloLanguage.resolve(preference: "auto", preferred: ["zh-Hant-TW"], region: "TW"), "zh-TW")
        XCTAssertEqual(OloLanguage.resolve(preference: "auto", preferred: ["ar"], region: "SA"), "ar-SA")
        XCTAssertEqual(OloLanguage.resolve(preference: "auto", preferred: [], region: nil), "en-GB")
    }

    func testAChosenLanguageWins() {
        XCTAssertEqual(OloLanguage.resolve(preference: "fr-FR", preferred: ["de-DE"], region: "DE"), "fr-FR")
        XCTAssertEqual(OloLanguage.resolve(preference: "es_MX", preferred: ["en-GB"], region: "GB"), "es-MX")
    }

    func testLanguageHelpers() {
        XCTAssertTrue(OloLanguage.isEnglish("en-IN"))
        XCTAssertFalse(OloLanguage.isEnglish("de-DE"))
        XCTAssertEqual(OloLanguage.base("pt-BR"), "pt")
        XCTAssertTrue(OloLanguage.isRightToLeft("ar-SA"))
        XCTAssertFalse(OloLanguage.isRightToLeft("de-DE"))
    }

    func testEveryQuestionCarriesTheLanguage() throws {
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(OloAPI.AskInput(conversationId: nil, content: "Wie spät ist es?"))) as? [String: Any]
        XCTAssertNotNil(body?["language"] as? String)
    }

    // MARK: Words and sentences in other scripts

    func testJapaneseAndChineseAreReadAsCharacterPairs() {
        XCTAssertEqual(Tokenizer.tokens("東京は日本の首都です"), ["東京", "京は", "は日", "日本", "本の", "の首", "首都", "都で", "です"])
        // Latin words around them are kept whole.
        XCTAssertEqual(Tokenizer.tokens("iPhone 15の価格"), ["iphone", "15", "の価", "価格"])
        // Spaced scripts are unchanged.
        XCTAssertEqual(Tokenizer.tokens("Über die Brücke"), ["über", "die", "brücke"])
        XCTAssertEqual(Tokenizer.tokens("Москва столица России"), ["москва", "столица", "россии"])
    }

    func testFullWidthStopsEndSentencesWithNoSpaceAfter() {
        XCTAssertEqual(Sentences.split("東京は日本の首都です。人口は約1400万人です！本当ですか？"),
                       ["東京は日本の首都です。", "人口は約1400万人です！", "本当ですか？"])
        XCTAssertEqual(Sentences.split("Berlin ist die Hauptstadt. Über drei Millionen Menschen leben dort."),
                       ["Berlin ist die Hauptstadt.", "Über drei Millionen Menschen leben dort."])
    }

    func testAJapaneseAnswerIsShownWhenZeusSupportsIt() {
        let claims = [ClaimVerdict(claim: "東京は日本の首都です。", verdict: "supported", rationale: "")]
        let split = Abstain.splitShown(text: "東京は日本の首都です。", claims: claims)
        XCTAssertEqual(split.shown, ["東京は日本の首都です。"])
        XCTAssertTrue(split.hidden.isEmpty)
    }

    // MARK: Feature tips

    func testNoTipBeforeTheThirdVisitThenOneEveryTwoDaysInTurn() {
        var state = FeatureTips.State()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(FeatureTips.next(state, now: now, platform: .iphone))
        state = FeatureTips.visited(FeatureTips.visited(FeatureTips.visited(state)))
        let first = FeatureTips.next(state, now: now, platform: .iphone)
        XCTAssertEqual(first?.id, FeatureTips.all.first?.id)
        state = FeatureTips.shown(first!, state, now: now)
        XCTAssertNil(FeatureTips.next(state, now: now.addingTimeInterval(47 * 3600), platform: .iphone))
        let second = FeatureTips.next(state, now: now.addingTimeInterval(49 * 3600), platform: .iphone)
        XCTAssertNotNil(second)
        XCTAssertNotEqual(second?.id, first?.id)
    }

    func testATriedTipNeverComesBackAndTheMacSkipsPhoneOnlyTips() {
        var state = FeatureTips.State()
        state.visits = 5
        for tip in FeatureTips.all where tip.id != "braille" { state = FeatureTips.finished(tip, state) }
        XCTAssertEqual(FeatureTips.next(state, now: Date(), platform: .iphone)?.id, "braille")
        XCTAssertNil(FeatureTips.next(state, now: Date(), platform: .mac))
        state.off = true
        XCTAssertNil(FeatureTips.next(state, now: Date(), platform: .iphone))
    }

    func testTipsWriteNoDashes() {
        for tip in FeatureTips.all {
            XCTAssertFalse((tip.title + tip.body).contains("\u{2014}") || (tip.title + tip.body).contains("\u{2013}"), tip.id)
        }
    }

    // MARK: Braille

    func testLettersCapitalsAndNumbers() {
        XCTAssertEqual(Braille.cells("abc").map(\.dots), [Braille.mask([1]), Braille.mask([1, 2]), Braille.mask([1, 4])])
        XCTAssertEqual(Braille.cells("Hi").map(\.dots), [Braille.capitalSign, Braille.mask([1, 2, 5]), Braille.mask([2, 4])])
        XCTAssertEqual(Braille.cells("42").map(\.dots), [Braille.numberSign, Braille.mask([1, 4, 5]), Braille.mask([1, 2])])
        XCTAssertEqual(Braille.cells("w").first?.unicode, "\u{283A}")
        XCTAssertEqual(Braille.cells("hello world").count, 11)
    }

    func testCellsReadBackAsTheSameText() {
        for text in ["Hello world", "Call me at 5", "Is it 3.5 metres?", "yes, no; maybe: ok!", "Over 20 people"] {
            XCTAssertEqual(Braille.text(Braille.cells(text).map(\.dots)), text)
        }
    }

    func testANumberFollowedByALetterAToJIsEndedFirst() {
        XCTAssertEqual(Braille.text(Braille.cells("2a").map(\.dots)), "2a")
    }

    func testAccentsFoldAndUnknownsAreAFullCell() {
        XCTAssertEqual(Braille.cells("é").map(\.dots), [Braille.mask([1, 5])])
        XCTAssertEqual(Braille.cells("€").map(\.dots), [Braille.unknown])
        XCTAssertEqual(Braille.spoken(Braille.mask([1, 2, 5])), "dots 1 2 5")
        XCTAssertEqual(Braille.spoken(0), "space")
    }

    // MARK: Plans

    func testPlanChangeWords() {
        XCTAssertEqual(PlanChange.from(currentTier: "starter", subscribed: true, to: "growth"), .upgrade)
        XCTAssertEqual(PlanChange.from(currentTier: "growth", subscribed: true, to: "starter"), .downgrade)
        XCTAssertEqual(PlanChange.from(currentTier: "growth", subscribed: true, to: "growth"), .current)
        XCTAssertEqual(PlanChange.from(currentTier: "free", subscribed: false, to: "growth"), .subscribe)
        XCTAssertEqual(PlanChange.upgrade.label(planName: "Olo Growth"), "Upgrade to Olo Growth")
        XCTAssertTrue(PlanChange.shouldSuggestUpgrade(tier: "starter", subscribed: true, remaining: 40, limit: 500))
        XCTAssertFalse(PlanChange.shouldSuggestUpgrade(tier: "starter", subscribed: true, remaining: 60, limit: 500))
        XCTAssertFalse(PlanChange.shouldSuggestUpgrade(tier: "growth", subscribed: true, remaining: 1, limit: 5000))
    }

    // MARK: Recognition hints

    func testNamesFromAnAnswer() {
        let names = RecognitionHints.names(in: "Jensen Huang runs Nvidia. The company is based in Santa Clara and makes the GeForce cards for the iPhone era.")
        XCTAssertEqual(names, ["Jensen Huang", "Nvidia", "Santa Clara", "GeForce", "iPhone"])
        XCTAssertEqual(RecognitionHints.names(in: "The weather is fine today."), [])
    }

    func testTheRecogniserListPutsOlosNamesFirstAndStopsAtAHundred() {
        let many = (1...200).map { "Name\($0)" }
        let words = RecognitionHints.words(vocabulary: "Ibuprofen, Olo\nKwame Mensah", recent: many)
        XCTAssertEqual(Array(words.prefix(3)), ["Olo", "Hey Olo", "Zeus"])
        XCTAssertTrue(words.contains("Ibuprofen"))
        XCTAssertTrue(words.contains("Kwame Mensah"))
        XCTAssertEqual(words.filter { $0 == "Olo" }.count, 1)
        XCTAssertEqual(words.count, RecognitionHints.limit)
    }
}
