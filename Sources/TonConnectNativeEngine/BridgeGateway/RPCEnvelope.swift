import Foundation
import TonConnectCore

/// The bridge protocol's RPC envelope: JSON, base64 and URL assembly on top of
/// SessionCrypto and the TonConnectCore DTOs; no crypto or SSE parsing of its own.
/// The bridge is untrusted: it sees only routing parameters in the query, the body
/// is end-to-end encrypted. Plaintext is never logged.
enum RPCEnvelope {

    /// GET {bridgeUrl}/events?client_id=...[&last_event_id=...]
    /// The engine passes lastEventId=nil: NativeEventSource.connect() appends
    /// last_event_id from its init parameter, so the URL never carries it twice.
    static func eventsURL(bridgeUrl: String, clientId: String, lastEventId: String?) -> String {
        var items = [URLQueryItem(name: "client_id", value: clientId)]
        if let lastEventId, !lastEventId.isEmpty {
            items.append(URLQueryItem(name: "last_event_id", value: lastEventId))
        }
        return build(base: bridgeUrl, path: "events", items: items)
    }

    /// POST {bridgeUrl}/message?client_id=...&to=...&ttl=...[&topic=...]
    /// topic = request.method (spec/bridge.md); ttl is in seconds per spec, default 300.
    static func messageURL(bridgeUrl: String, myClientId: String, to: String,
                           ttl: Int = 300, topic: String?) -> String {
        var items = [
            URLQueryItem(name: "client_id", value: myClientId),
            URLQueryItem(name: "to", value: to),
            URLQueryItem(name: "ttl", value: String(ttl)),
        ]
        if let topic {
            items.append(URLQueryItem(name: "topic", value: topic))
        }
        return build(base: bridgeUrl, path: "message", items: items)
    }

    /// POST /message body: DTO → JSON → encrypt (raw nonce||ciphertext) → base64.
    /// The raw base64 bytes, without a {"message":...} JSON wrapper. Standard
    /// RFC 4648 alphabet (as nacl.encodeBase64), not base64url.
    static func rpcBody<T: Encodable>(_ request: T, sessionCrypto: SessionCrypto,
                                      walletPublicKey: [UInt8]) throws -> Data {
        let json = try JSONEncoder().encode(request)
        let plaintext = String(decoding: json, as: UTF8.self)
        let cipherBytes = try sessionCrypto.encrypt(plaintext, to: walletPublicKey)
        return Data(cipherBytes).base64EncodedData()
    }

    /// Incoming SSE frame: { "from": "<sender's hex pk>", "message": "<base64>", "trace_id"? }
    /// trace_id is optional per spec; outgoing messages do not set it.
    struct BridgeMessageEnvelope: Decodable {
        let from: String
        let message: String
        let traceId: String?

        enum CodingKeys: String, CodingKey {
            case from, message
            case traceId = "trace_id"
        }
    }

    /// A decrypted incoming frame and the envelope's sender. The session's
    /// walletPublicKey is the envelope's `from` (the wallet's session client_id),
    /// not the publicKey of the ton_addr payload (the account key); the engine
    /// takes senderPublicKeyHex from here (SDK parity).
    struct DecodedIncoming {
        let senderPublicKeyHex: String
        let json: String
    }

    /// Envelope → base64-decode → SessionCrypto.decrypt → JSON string + from.
    /// Any crypto failure is rethrown as-is; NativeErrorMapper maps it.
    ///
    /// `expectedSender` is the wallet key pinned by the session. crypto_box only
    /// proves the frame was sealed by the owner of the key in `from`, and `from`
    /// is written by the sender. So once a wallet is pinned, a frame from any
    /// other key is refused before the ciphertext is opened: the client_id is
    /// public (in the QR and in every GET /events), and a stranger who knows it
    /// must not answer the app's requests, re-pin the session or end it.
    /// Compared as bytes, so hex case does not matter. nil = nothing pinned yet
    /// (a connect in flight): the first valid connect event decides the wallet.
    static func decodeIncoming(sseData: String, sessionCrypto: SessionCrypto,
                               expectedSender: [UInt8]? = nil) throws -> DecodedIncoming {
        let envelope = try JSONDecoder().decode(BridgeMessageEnvelope.self, from: Data(sseData.utf8))
        let senderPublicKey = try HexCoding.hexToByteArray(envelope.from)
        if let expectedSender, senderPublicKey != expectedSender {
            throw TonConnectError.internalError(message: "frame from a key other than the session's wallet")
        }
        guard let cipherData = decodeBase64Lenient(envelope.message) else {
            throw TonConnectError.decodeFailure("bad base64 in BridgeMessage.message")
        }
        let json = try sessionCrypto.decrypt(Array(cipherData), from: senderPublicKey)
        return DecodedIncoming(senderPublicKeyHex: envelope.from, json: json)
    }

    static func decode(sseData: String, sessionCrypto: SessionCrypto) throws -> String {
        try decodeIncoming(sseData: sseData, sessionCrypto: sessionCrypto).json
    }

    /// Trailing slashes are trimmed from the base: the registry may list a bridge
    /// URL ending in "/" (e.g. ".../bridge/"), and a bridge can answer
    /// "bridge//events" with a 404.
    private static func build(base: String, path: String, items: [URLQueryItem]) -> String {
        var normalizedBase = base
        while normalizedBase.hasSuffix("/") { normalizedBase.removeLast() }
        var components = URLComponents(string: "\(normalizedBase)/\(path)")
        components?.queryItems = items
        return components?.string ?? "\(normalizedBase)/\(path)"
    }
    
    /// The spec means standard RFC 4648 base64, but wallets vary: the base64url
    /// alphabet and missing padding are normalized before decoding.
    private static func decodeBase64Lenient(_ string: String) -> Data? {
        var normalized = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder != 0 { normalized += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: normalized)
    }
}
