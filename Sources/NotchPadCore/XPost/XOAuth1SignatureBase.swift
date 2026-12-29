import Foundation

public struct XOAuth1Credentials: Equatable, Sendable {
    public var consumerKey: String
    public var consumerSecret: String
    public var accessToken: String
    public var accessTokenSecret: String

    public init(
        consumerKey: String = "",
        consumerSecret: String = "",
        accessToken: String = "",
        accessTokenSecret: String = ""
    ) {
        self.consumerKey = consumerKey
        self.consumerSecret = consumerSecret
        self.accessToken = accessToken
        self.accessTokenSecret = accessTokenSecret
    }

    public var isComplete: Bool {
        !consumerKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !consumerSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !accessTokenSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Pure-Foundation OAuth 1.0a (RFC 5849) signature base builder & X API error parser.
/// Actual HMAC-SHA1 computation is injected so `NotchPadCore` keeps zero crypto/platform imports.
public enum XOAuth1SignatureBase {
    /// RFC 3986 strict percent-encoding (encodes `!`, `'`, `(`, `)`, `*` too).
    public static func percentEncode(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.utf8.count)
        for byte in value.utf8 {
            if isUnreserved(byte) {
                out.append(Character(UnicodeScalar(byte)))
            } else {
                out.append(String(format: "%%%02X", byte))
            }
        }
        return out
    }

    public static func buildAuthorizationHeader(
        method: String,
        url: String,
        credentials: XOAuth1Credentials,
        params: [String: String] = [:],
        timestamp: Int = Int(Date().timeIntervalSince1970),
        nonce: String? = nil,
        hmacSHA1: (_ key: Data, _ message: Data) -> Data
    ) -> String {
        let resolvedNonce = nonce ?? randomNonceHex()
        let oauthParams: [String: String] = [
            "oauth_consumer_key": credentials.consumerKey,
            "oauth_nonce": resolvedNonce,
            "oauth_signature_method": "HMAC-SHA1",
            "oauth_timestamp": String(timestamp),
            "oauth_token": credentials.accessToken,
            "oauth_version": "1.0",
        ]

        var allEncoded: [(String, String)] = []
        allEncoded.reserveCapacity(params.count + oauthParams.count)
        for (k, v) in params {
            allEncoded.append((percentEncode(k), percentEncode(v)))
        }
        for (k, v) in oauthParams {
            allEncoded.append((percentEncode(k), percentEncode(v)))
        }
        allEncoded.sort { lhs, rhs in
            if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
            return lhs.1 < rhs.1
        }

        let paramString = allEncoded.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
        let baseString = [
            method.uppercased(),
            percentEncode(url),
            percentEncode(paramString),
        ].joined(separator: "&")

        let signingKey = "\(percentEncode(credentials.consumerSecret))&\(percentEncode(credentials.accessTokenSecret))"
        let signatureBytes = hmacSHA1(Data(signingKey.utf8), Data(baseString.utf8))
        let signatureBase64 = signatureBytes.base64EncodedString()

        var headerParams = oauthParams
        headerParams["oauth_signature"] = signatureBase64
        let rendered = headerParams
            .sorted { $0.key < $1.key }
            .map { "\(percentEncode($0.key))=\"\(percentEncode($0.value))\"" }
            .joined(separator: ", ")
        return "OAuth \(rendered)"
    }

    /// Extracts the most specific error reason returned by X API v2 responses.
    public static func extractApiError(status: Int, bodyData: Data?) -> String {
        if let bodyData,
           let obj = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any] {
            if let errors = obj["errors"] as? [[String: Any]], let first = errors.first {
                if let msg = first["message"] as? String, !msg.isEmpty { return msg }
                if let detail = first["detail"] as? String, !detail.isEmpty { return detail }
            }
            if let title = obj["title"] as? String, !title.isEmpty { return title }
            if let detail = obj["detail"] as? String, !detail.isEmpty { return detail }
            if let message = obj["message"] as? String, !message.isEmpty { return message }
        }
        return "HTTP \(status)"
    }

    private static func isUnreserved(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A) || // A-Z
        (b >= 0x61 && b <= 0x7A) || // a-z
        (b >= 0x30 && b <= 0x39) || // 0-9
        b == 0x2D || b == 0x2E || b == 0x5F || b == 0x7E // - . _ ~
    }

    private static func randomNonceHex() -> String {
        var rng = SystemRandomNumberGenerator()
        let hi = rng.next()
        let lo = rng.next()
        return String(format: "%016llx%016llx", hi, lo)
    }
}
