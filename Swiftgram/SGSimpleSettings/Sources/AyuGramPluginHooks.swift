import Foundation

public struct AyuGramPluginEntity: Equatable {
    public var kind: String
    public var offset: Int
    public var length: Int
    public var url: String?
    public var language: String?
    public var documentId: Int64?
    public var userId: Int64?

    public init(kind: String, offset: Int, length: Int, url: String? = nil, language: String? = nil, documentId: Int64? = nil, userId: Int64? = nil) {
        self.kind = kind
        self.offset = offset
        self.length = length
        self.url = url
        self.language = language
        self.documentId = documentId
        self.userId = userId
    }

    public init?(dictionary: [String: Any]) {
        guard let kind = dictionary["type"] as? String else {
            return nil
        }
        let offset = (dictionary["offset"] as? NSNumber)?.intValue ?? 0
        let length = (dictionary["length"] as? NSNumber)?.intValue ?? 0
        guard offset >= 0, length > 0 else {
            return nil
        }
        let number: (Any?) -> Int64? = { value in
            if let value = value as? NSNumber {
                return value.int64Value
            }
            if let value = value as? String {
                return Int64(value)
            }
            return nil
        }
        self.init(kind: kind.lowercased(), offset: offset, length: length, url: dictionary["url"] as? String, language: dictionary["language"] as? String, documentId: number(dictionary["documentId"]), userId: number(dictionary["userId"]))
    }
}

public enum AyuGramPluginSendDecision {
    case keep
    case replace(String)
    case replaceFormatted(String, [AyuGramPluginEntity])
    case cancel
}

public enum AyuGramPluginHooks {
    public static var beforeSend: ((Int64, String) -> AyuGramPluginSendDecision)?
    public static var didSend: ((Int64, String) -> Void)?
}
