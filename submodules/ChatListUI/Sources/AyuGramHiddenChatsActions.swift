import Foundation
import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import UndoUI
import PromptUI
import SGSimpleSettings
import SGStrings

private func ayuHiddenToast(context: AccountContext, text: String, undoText: String?, present: @escaping (ViewController) -> Void, undo: (() -> Void)? = nil) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: undoText == nil ? nil : 8.0, customUndoText: undoText), elevatedLayout: false, action: { action in
        if case .undo = action {
            undo?()
        }
        return true
    }))
}

private func ayuApplyHide(context: AccountContext, peerId: EnginePeer.Id, phraseId: String, wasMuted: Bool, present: @escaping (ViewController) -> Void) {
    let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    AyuGramHiddenChats.shared.hide(peerId: peerId.toInt64(), phraseId: phraseId, wasMuted: wasMuted)
    if !wasMuted {
        let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: nil, muteInterval: Int32.max).startStandalone()
    }
    ayuHiddenToast(context: context, text: i18n("Ayu.Hidden.Done", locale), undoText: nil, present: present)
}

func ayuGramHideChat(context: AccountContext, peerId: EnginePeer.Id, wasMuted: Bool, present: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let locale = presentationData.strings.baseLanguageCode
    let phrases = AyuGramHiddenChats.shared.phrases
    if phrases.isEmpty {
        present(textAlertController(context: context, title: i18n("Ayu.Hidden.Title", locale), text: i18n("Ayu.Hidden.NeedPhrase", locale), actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: i18n("Ayu.Hidden.Setup", locale), action: {
                ayuGramPromptNewHiddenPhrase(context: context, present: present, completion: { phraseId in
                    ayuApplyHide(context: context, peerId: peerId, phraseId: phraseId, wasMuted: wasMuted, present: present)
                })
            })
        ]))
        return
    }
    if let revealed = phrases.first(where: { $0.revealed }), phrases.filter({ $0.revealed }).count == 1 {
        ayuApplyHide(context: context, peerId: peerId, phraseId: revealed.id, wasMuted: wasMuted, present: present)
        return
    }
    present(promptController(context: context, text: i18n("Ayu.Hidden.EnterPhrase", locale), value: "", placeholder: i18n("Ayu.Hidden.PhrasePlaceholder", locale), characterLimit: 128, apply: { value in
        guard let value else {
            return
        }
        guard let phraseId = AyuGramHiddenChats.shared.match(value) else {
            ayuHiddenToast(context: context, text: i18n("Ayu.Hidden.WrongPhrase", locale), undoText: nil, present: present)
            return
        }
        ayuApplyHide(context: context, peerId: peerId, phraseId: phraseId, wasMuted: wasMuted, present: present)
    }))
}

func ayuGramUnhideChat(context: AccountContext, peerId: EnginePeer.Id, present: @escaping (ViewController) -> Void) {
    let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    guard let wasMuted = AyuGramHiddenChats.shared.unhide(peerId: peerId.toInt64()) else {
        return
    }
    if !wasMuted {
        let _ = context.engine.peers.updatePeerMuteSetting(peerId: peerId, threadId: nil, muteInterval: nil).startStandalone()
    }
    ayuHiddenToast(context: context, text: i18n("Ayu.Hidden.Restored", locale), undoText: nil, present: present)
}

public func ayuGramPromptNewHiddenPhrase(context: AccountContext, present: @escaping (ViewController) -> Void, completion: @escaping (String) -> Void) {
    let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    present(promptController(context: context, text: i18n("Ayu.Hidden.NewPhrase", locale), subtitle: i18n("Ayu.Hidden.NewPhraseInfo", locale), value: "", placeholder: i18n("Ayu.Hidden.PhrasePlaceholder", locale), characterLimit: 128, apply: { value in
        guard let value else {
            return
        }
        guard let phraseId = AyuGramHiddenChats.shared.addPhrase(value) else {
            ayuHiddenToast(context: context, text: i18n("Ayu.Hidden.PhraseInvalid", locale), undoText: nil, present: present)
            return
        }
        completion(phraseId)
    }))
}

public func ayuGramPresentHiddenRevealed(context: AccountContext, present: @escaping (ViewController) -> Void) {
    let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    ayuHiddenToast(context: context, text: i18n("Ayu.Hidden.Revealed", locale), undoText: i18n("Ayu.Hidden.Conceal", locale), present: present, undo: {
        AyuGramHiddenChats.shared.concealAll()
    })
}

func ayuGramCheckHiddenPhrase(context: AccountContext, text: String, present: @escaping (ViewController) -> Void, dismissSearch: @escaping () -> Void) -> Bool {
    guard !AyuGramHiddenChats.shared.phrases.isEmpty, let phraseId = AyuGramHiddenChats.shared.match(text) else {
        return false
    }
    AyuGramHiddenChats.shared.reveal(id: phraseId)
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    DispatchQueue.main.async {
        dismissSearch()
        ayuGramPresentHiddenRevealed(context: context, present: present)
    }
    return true
}
