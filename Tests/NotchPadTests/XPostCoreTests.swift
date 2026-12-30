import CryptoKit
import XCTest
@testable import NotchPadCore

final class XPostCoreTests: XCTestCase {
    // Reference vectors for X weighted character counting and URL/grapheme splitting
    func testWeightedLengthMatchesOfficialExamples() {
        XCTAssertEqual(XWeightedTextCounter.analyze("Hello, world! 👋").weightedLength, 16)
        XCTAssertEqual(XWeightedTextCounter.analyze("界").weightedLength, 2)
        for emoji in ["👾", "🙋🏽", "👨‍🎤", "👨‍👩‍👧‍👦"] {
            XCTAssertEqual(XWeightedTextCounter.analyze(emoji).weightedLength, 2, "Failed for \(emoji)")
        }
    }

    func testURLsAlwaysCountAs23() {
        XCTAssertEqual(XWeightedTextCounter.analyze("https://example.com").weightedLength, 23)
        let longURL = "https://example.com/" + String(repeating: "path/", count: 100)
        XCTAssertEqual(XWeightedTextCounter.analyze(longURL).weightedLength, 23)
    }

    func testNFCCanonicalNormalization() {
        let composed = XWeightedTextCounter.analyze("café")
        let decomposed = XWeightedTextCounter.analyze("cafe\u{0301}")
        XCTAssertEqual(composed.weightedLength, 4)
        XCTAssertEqual(decomposed.weightedLength, 4)
        XCTAssertEqual(decomposed.normalizedText, composed.normalizedText)
    }

    func testSplitBoundariesKeepURLsAndGraphemesWhole() {
        let family = "👨‍👩‍👧‍👦"
        let url = "https://example.com/" + String(repeating: "a", count: 200)
        let analysis = XWeightedTextCounter.analyze("A\(family) \(url) Z")
        var pieces: [String] = []
        var prev = 0
        let utf16 = analysis.normalizedText.utf16
        for b in analysis.boundaries {
            let s = utf16.index(utf16.startIndex, offsetBy: prev)
            let e = utf16.index(utf16.startIndex, offsetBy: b.utf16End)
            pieces.append(String(utf16[s..<e]) ?? "")
            prev = b.utf16End
        }
        XCTAssertTrue(pieces.contains(family))
        XCTAssertTrue(pieces.contains(url))
        XCTAssertEqual(analysis.boundaries.last?.weightedLength, analysis.weightedLength)
    }

    func testGurmukhiViramaGraphemeBoundaries() {
        let analysis = XWeightedTextCounter.analyze("\u{0915}\u{0A4D}\u{0915}")
        XCTAssertEqual(analysis.boundaries.map(\.utf16End), [2, 3])
    }

    func testSplitIntoPostsRespectsLimitAndBreaksCleanly() {
        let longText = Array(repeating: "This is a clear sentence about shipping NotchPad.", count: 10).joined(separator: " ")
        let posts = XWeightedTextCounter.splitIntoPosts(longText, maxLength: 140)
        XCTAssertGreaterThan(posts.count, 1)
        for post in posts {
            XCTAssertLessThanOrEqual(XWeightedTextCounter.analyze(post).weightedLength, 140)
        }
    }

    // Public RFC 5849 worked-example documentation vectors (ported from thread-studio/src/oauth1.test.ts), not live credentials.
    func testOAuth1CanonicalSignatureVectors() {
        let creds = XOAuth1Credentials(
            consumerKey: "xvz1evFS4wEEPTGEFPHBog", // gitleaks:allow
            consumerSecret: "kAcSOqF21Fu85e7zjz7ZN2U4ZRhfV3WpwPAoE3Z7kBw", // gitleaks:allow
            accessToken: "370773112-GmHxMAgYyLbNEtIKZeRNFsMKPR9EyMZeS9weJAEb", // gitleaks:allow
            accessTokenSecret: "LswwdoUaIvS8ltyTt5jkRh4J50vUPVVHtR2YPi5kE" // gitleaks:allow
        )
        let params = [
            "include_entities": "true",
            "status": "Hello Ladies + Gentlemen, a signed OAuth request!",
        ]
        let hmac: (Data, Data) -> Data = { key, message in
            Data(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: key)))
        }

        let cases: [(String, String)] = [
            ("https://api.twitter.com/1/statuses/update.json", #"oauth_signature="tnnArxj06cWHq44gCs1OSKk%2FjLY%3D""#), // gitleaks:allow
            ("https://api.twitter.com/1.1/statuses/update.json", #"oauth_signature="hCtSmYh%2BiHYCEqBWrE7C7hYmtUk%3D""#), // gitleaks:allow
            ("https://api.x.com/1.1/statuses/update.json", #"oauth_signature="Ls93hJiZbQ3akF3HF3x1Bz8%2FzU4%3D""#), // gitleaks:allow
        ]

        for (url, expectedSig) in cases {
            let header = XOAuth1SignatureBase.buildAuthorizationHeader(
                method: "POST",
                url: url,
                credentials: creds,
                params: params,
                timestamp: 1_318_622_958,
                nonce: "kYjzVBB8Y0ZFabxSWbWovY3uYSQ2pTgmZeNu2VS4cg",
                hmacSHA1: hmac
            )
            XCTAssertTrue(header.hasPrefix("OAuth "))
            XCTAssertTrue(header.contains(expectedSig), "Unexpected header for \(url): \(header)")
            XCTAssertFalse(header.contains("status="))
            XCTAssertFalse(header.contains("include_entities="))
        }
    }

    func testPercentEncodeRFC3986() {
        XCTAssertEqual(
            XOAuth1SignatureBase.percentEncode("Hello Ladies + Gentlemen, a signed OAuth request!"),
            "Hello%20Ladies%20%2B%20Gentlemen%2C%20a%20signed%20OAuth%20request%21"
        )
        XCTAssertEqual(XOAuth1SignatureBase.percentEncode("!'()*"), "%21%27%28%29%2A")
        XCTAssertEqual(XOAuth1SignatureBase.percentEncode("Az0-9-._~"), "Az0-9-._~")
    }

    func testExtractApiErrorPriority() {
        let v2 = Data(#"{"errors":[{"message":"Duplicate content"}],"title":"Forbidden","detail":"Fallback"}"#.utf8)
        XCTAssertEqual(XOAuth1SignatureBase.extractApiError(status: 403, bodyData: v2), "Duplicate content")
        let problem = Data(#"{"title":"Too Many Requests","detail":"Rate limit exceeded"}"#.utf8)
        XCTAssertEqual(XOAuth1SignatureBase.extractApiError(status: 429, bodyData: problem), "Too Many Requests")
        XCTAssertEqual(XOAuth1SignatureBase.extractApiError(status: 500, bodyData: nil), "HTTP 500")
    }

    func testObsidianThreadRoundTrip() {
        let posts = [
            XThreadPostDraft(text: "First post\nwith two lines"),
            XThreadPostDraft(text: "Second post"),
        ]
        let md = XThreadDocument.formatAsObsidianThread(posts)
        XCTAssertTrue(md.hasPrefix("THREAD START\n\n"))
        XCTAssertTrue(md.hasSuffix("\n\nTHREAD END"))
        let parsed = XThreadDocument.parseObsidianThread("Notes before\n\n\(md)\n\nNotes after")
        XCTAssertEqual(parsed, ["First post\nwith two lines", "Second post"])
    }
}
