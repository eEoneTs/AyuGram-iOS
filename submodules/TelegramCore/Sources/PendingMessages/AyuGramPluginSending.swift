import Foundation
import Postbox
import SwiftSignalKit
import SGSimpleSettings

public func ayuGramPluginTextEntities(_ entities: [AyuGramPluginEntity], text: String) -> [MessageTextEntity] {
    let limit = (text as NSString).length
    var result: [MessageTextEntity] = []
    for entity in entities {
        let lower = entity.offset
        let upper = min(limit, entity.offset + entity.length)
        guard lower >= 0, lower < upper else {
            continue
        }
        let type: MessageTextEntityType
        switch entity.kind {
        case "bold":
            type = .Bold
        case "italic":
            type = .Italic
        case "underline":
            type = .Underline
        case "strikethrough", "strike":
            type = .Strikethrough
        case "code":
            type = .Code
        case "pre":
            type = .Pre(language: entity.language)
        case "text_link", "texturl", "text_url":
            guard let url = entity.url, !url.isEmpty else {
                continue
            }
            type = .TextUrl(url: url)
        case "spoiler":
            type = .Spoiler
        case "blockquote", "quote":
            type = .BlockQuote(isCollapsed: false)
        case "expandable_blockquote":
            type = .BlockQuote(isCollapsed: true)
        case "custom_emoji":
            guard let fileId = entity.documentId else {
                continue
            }
            type = .CustomEmoji(stickerPack: nil, fileId: fileId)
        case "mention_name", "text_mention":
            guard let userId = entity.userId else {
                continue
            }
            type = .TextMention(peerId: PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(userId)))
        case "url":
            type = .Url
        case "mention":
            type = .Mention
        case "hashtag":
            type = .Hashtag
        case "email":
            type = .Email
        case "phone":
            type = .PhoneNumber
        default:
            continue
        }
        result.append(MessageTextEntity(range: lower ..< upper, type: type))
    }
    return result
}

func ayuApplyPluginSendHooks(peerId: PeerId, messages: [(Bool, EnqueueMessage)]) -> [(Bool, EnqueueMessage)] {
    guard let hook = AyuGramPluginHooks.beforeSend, peerId.namespace != Namespaces.Peer.SecretChat else {
        return messages
    }
    var result: [(Bool, EnqueueMessage)] = []
    for (transformed, message) in messages {
        guard case let .message(text, attributes, inlineStickers, mediaReference, threadId, replyToMessageId, replyToStoryId, localGroupingKey, correlationId, bubbleUpEmojiOrStickersets) = message, !text.isEmpty else {
            result.append((transformed, message))
            continue
        }
        let updated: String
        var entities: [AyuGramPluginEntity]?
        switch hook(peerId.toInt64(), text) {
        case .keep:
            result.append((transformed, message))
            AyuGramPluginHooks.didSend?(peerId.toInt64(), text)
            continue
        case .cancel:
            continue
        case let .replace(value):
            updated = value
        case let .replaceFormatted(value, list):
            updated = value
            entities = list
        }
        if updated == text && entities == nil {
            result.append((transformed, message))
            AyuGramPluginHooks.didSend?(peerId.toInt64(), text)
            continue
        }
        if updated.isEmpty && mediaReference == nil {
            continue
        }
        var cleaned = attributes.filter { !($0 is TextEntitiesMessageAttribute) }
        if let entities {
            let converted = ayuGramPluginTextEntities(entities, text: updated)
            if !converted.isEmpty {
                cleaned.append(TextEntitiesMessageAttribute(entities: converted))
            }
        }
        result.append((transformed, .message(text: updated, attributes: cleaned, inlineStickers: inlineStickers, mediaReference: mediaReference, threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets)))
        AyuGramPluginHooks.didSend?(peerId.toInt64(), updated)
    }
    return result
}
