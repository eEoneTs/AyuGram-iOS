import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import SGSimpleSettings
import SGStrings

private enum AyuWritingStyleSection: Int32 {
    case learn
    case notes
    case reset
}

private final class AyuWritingStyleArguments {
    let toggleLearning: (Bool) -> Void
    let notesUpdated: (String) -> Void
    let reset: () -> Void

    init(toggleLearning: @escaping (Bool) -> Void, notesUpdated: @escaping (String) -> Void, reset: @escaping () -> Void) {
        self.toggleLearning = toggleLearning
        self.notesUpdated = notesUpdated
        self.reset = reset
    }
}

private enum AyuWritingStyleEntry: ItemListNodeEntry {
    case learn(Bool, String, String)
    case notesHeader(String)
    case notes(String, String)
    case notesFooter(String)
    case reset(String)
    case resetFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .learn:
            return AyuWritingStyleSection.learn.rawValue
        case .notesHeader, .notes, .notesFooter:
            return AyuWritingStyleSection.notes.rawValue
        case .reset, .resetFooter:
            return AyuWritingStyleSection.reset.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case .learn:
            return 0
        case .notesHeader:
            return 1
        case .notes:
            return 2
        case .notesFooter:
            return 3
        case .reset:
            return 4
        case .resetFooter:
            return 5
        }
    }

    static func <(lhs: AyuWritingStyleEntry, rhs: AyuWritingStyleEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    static func ==(lhs: AyuWritingStyleEntry, rhs: AyuWritingStyleEntry) -> Bool {
        switch lhs {
        case let .learn(a, b, c):
            if case let .learn(x, y, z) = rhs { return a == x && b == y && c == z }
            return false
        case let .notesHeader(a):
            if case let .notesHeader(x) = rhs { return a == x }
            return false
        case let .notes(a, b):
            if case let .notes(x, y) = rhs { return a == x && b == y }
            return false
        case let .notesFooter(a):
            if case let .notesFooter(x) = rhs { return a == x }
            return false
        case let .reset(a):
            if case let .reset(x) = rhs { return a == x }
            return false
        case let .resetFooter(a):
            if case let .resetFooter(x) = rhs { return a == x }
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuWritingStyleArguments
        switch self {
        case let .learn(value, title, text):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, text: text, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggleLearning(value)
            })
        case let .notesHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .notes(text, placeholder):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: text, placeholder: placeholder, maxLength: ItemListMultilineInputItemTextLimit(value: 900, display: true), sectionId: self.section, style: .blocks, minimalHeight: 140.0, textUpdated: { value in
                arguments.notesUpdated(value)
            })
        case let .notesFooter(text), let .resetFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .reset(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.reset()
            })
        }
    }
}

func ayuGramWritingStyleController(context: AccountContext) -> ViewController {
    let draft = ValuePromise<String>(AyuGramStyleLearning.notes, ignoreRepeated: true)
    var draftValue = AyuGramStyleLearning.notes
    let refresh = ValuePromise<Int>(0, ignoreRepeated: false)
    var presentImpl: ((ViewController) -> Void)?

    let arguments = AyuWritingStyleArguments(toggleLearning: { value in
        AyuGramStyleLearning.enabled = value
        refresh.set(0)
    }, notesUpdated: { value in
        draftValue = value
        draft.set(value)
    }, reset: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let locale = presentationData.strings.baseLanguageCode
        presentImpl?(textAlertController(context: context, title: nil, text: i18n("Ayu.AIStyleResetConfirm", locale), actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: i18n("Ayu.AIStyleReset", locale), action: {
                AyuGramStyleLearning.reset()
                draftValue = ""
                draft.set("")
                refresh.set(0)
            })
        ]))
    })

    let signal = combineLatest(context.sharedContext.presentationData, draft.get(), refresh.get())
    |> deliverOnMainQueue
    |> map { presentationData, notes, _ -> (ItemListControllerState, (ItemListNodeState, AyuWritingStyleArguments)) in
        let locale = presentationData.strings.baseLanguageCode
        var entries: [AyuWritingStyleEntry] = []
        entries.append(.learn(AyuGramStyleLearning.enabled, i18n("Ayu.AIStyleLearn", locale), i18n("Ayu.AIStyleLearnInfo", locale)))
        entries.append(.notesHeader(i18n("Ayu.AIStyle", locale).uppercased()))
        entries.append(.notes(notes, i18n("Ayu.AIStyleHint", locale)))
        entries.append(.notesFooter(i18n("Ayu.AIStyleInfo", locale) + "\n" + i18n("Ayu.AIStyleSamples", locale, "\(AyuGramStyleLearning.samples.count)")))
        entries.append(.reset(i18n("Ayu.AIStyleReset", locale)))
        entries.append(.resetFooter(i18n("Ayu.AIStyleResetInfo", locale)))
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(i18n("Ayu.AIStyle", locale)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (state, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    controller.willDisappear = { _ in
        let trimmed = draftValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != AyuGramStyleLearning.notes {
            if trimmed.isEmpty {
                AyuGramStyleLearning.notes = ""
            } else {
                AyuGramStyleLearning.notes = trimmed
            }
        }
    }
    return controller
}
