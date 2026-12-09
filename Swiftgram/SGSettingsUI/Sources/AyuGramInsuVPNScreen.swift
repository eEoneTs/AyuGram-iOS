import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import PromptUI
import UndoUI
import InsuVPN

private final class InsuVPNArguments {
    let toggleEnabled: (Bool) -> Void
    let toggleAutoPause: (Bool) -> Void
    let togglePreferCDN: (Bool) -> Void
    let editSubscription: () -> Void
    let loginEmail: () -> Void
    let loginBot: () -> Void
    let refreshNodes: () -> Void
    let editHWID: () -> Void

    init(
        toggleEnabled: @escaping (Bool) -> Void,
        toggleAutoPause: @escaping (Bool) -> Void,
        togglePreferCDN: @escaping (Bool) -> Void,
        editSubscription: @escaping () -> Void,
        loginEmail: @escaping () -> Void,
        loginBot: @escaping () -> Void,
        refreshNodes: @escaping () -> Void,
        editHWID: @escaping () -> Void
    ) {
        self.toggleEnabled = toggleEnabled
        self.toggleAutoPause = toggleAutoPause
        self.togglePreferCDN = togglePreferCDN
        self.editSubscription = editSubscription
        self.loginEmail = loginEmail
        self.loginBot = loginBot
        self.refreshNodes = refreshNodes
        self.editHWID = editHWID
    }
}

private enum InsuVPNEntry: ItemListNodeEntry {
    case headerMain(Int, String)
    case toggleEnabled(Int, String, Bool)
    case statusInfo(Int, String, String)
    case toggleAutoPause(Int, String, String, Bool)
    case togglePreferCDN(Int, String, String, Bool)
    case footerMain(Int, String)

    case headerAccount(Int, String)
    case subscriptionURL(Int, String, String)
    case loginEmail(Int, String)
    case loginBot(Int, String)
    case refreshNodes(Int, String, String)
    case customHWID(Int, String, String)
    case footerAccount(Int, String)

    var section: ItemListSectionId {
        switch self {
        case .headerMain, .toggleEnabled, .statusInfo, .toggleAutoPause, .togglePreferCDN, .footerMain:
            return 0
        case .headerAccount, .subscriptionURL, .loginEmail, .loginBot, .refreshNodes, .customHWID, .footerAccount:
            return 1
        }
    }

    var stableId: Int {
        switch self {
        case let .headerMain(id, _),
             let .toggleEnabled(id, _, _),
             let .statusInfo(id, _, _),
             let .toggleAutoPause(id, _, _, _),
             let .togglePreferCDN(id, _, _, _),
             let .footerMain(id, _),
             let .headerAccount(id, _),
             let .subscriptionURL(id, _, _),
             let .loginEmail(id, _),
             let .loginBot(id, _),
             let .refreshNodes(id, _, _),
             let .customHWID(id, _, _),
             let .footerAccount(id, _):
            return id
        }
    }

    static func < (lhs: InsuVPNEntry, rhs: InsuVPNEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! InsuVPNArguments
        switch self {
        case let .headerMain(_, text), let .headerAccount(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggleEnabled(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("shield.lefthalf.filled", color: AyuGramRowColor.blue), title: title, value: value, maximumNumberOfLines: 1, sectionId: self.section, style: .blocks, updated: { val in
                args.toggleEnabled(val)
            })
        case let .statusInfo(_, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("antenna.radiowaves.left.and.right", color: AyuGramRowColor.green), title: title, label: label, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {})
        case let .toggleAutoPause(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("pause.circle.fill", color: AyuGramRowColor.orange), title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { val in
                args.toggleAutoPause(val)
            })
        case let .togglePreferCDN(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("arrow.triangle.branch", color: AyuGramRowColor.purple), title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { val in
                args.togglePreferCDN(val)
            })
        case let .footerMain(_, text), let .footerAccount(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .subscriptionURL(_, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("link", color: AyuGramRowColor.teal), title: title, label: label, sectionId: self.section, style: .blocks, action: {
                args.editSubscription()
            })
        case let .loginEmail(_, title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("envelope.fill", color: AyuGramRowColor.indigo), title: title, label: "", sectionId: self.section, style: .blocks, action: {
                args.loginEmail()
            })
        case let .loginBot(_, title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("paperplane.fill", color: AyuGramRowColor.blue), title: title, label: "", sectionId: self.section, style: .blocks, action: {
                args.loginBot()
            })
        case let .refreshNodes(_, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("arrow.clockwise.circle.fill", color: AyuGramRowColor.green), title: title, label: label, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                args.refreshNodes()
            })
        case let .customHWID(_, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("iphone", color: AyuGramRowColor.gray), title: title, label: label, sectionId: self.section, style: .blocks, action: {
                args.editHWID()
            })
        }
    }
}

private func formatInsuVPNStatus(_ state: InsuVPNState) -> String {
    switch state {
    case .off:
        return "Выкл"
    case .connecting:
        return "Подключение..."
    case let .connected(wsCount, otherCount, port):
        return "Активен (:\(port)) · WS:\(wsCount) Рез:\(otherCount)"
    case .pausedSystemVPN:
        return "Пауза (системный VPN)"
    case let .error(message):
        return "Ошибка: \(message)"
    }
}

public func ayuGramInsuVPNController(context: AccountContext) -> ViewController {
    var presentImpl: ((ViewController) -> Void)?
    var botPollTimer: SwiftSignalKit.Timer?

    let showToast: (String) -> Void = { text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return true }))
    }

    let arguments = InsuVPNArguments(
        toggleEnabled: { value in
            InsuVPNManager.shared.isEnabled = value
        },
        toggleAutoPause: { value in
            InsuVPNManager.shared.autoPauseOnSystemVPN = value
        },
        togglePreferCDN: { value in
            InsuVPNManager.shared.preferCDNFirst = value
        },
        editSubscription: {
            presentImpl?(promptController(context: context, text: "Вставьте ссылку подписки InsuVPN (https://sub.insuteam.xyz/...)", value: InsuVPNManager.shared.subscriptionURL, placeholder: "https://sub.insuteam.xyz/...", characterLimit: 512, apply: { value in
                guard let value else { return }
                InsuVPNManager.shared.subscriptionURL = value
                if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    InsuVPNManager.shared.refreshSubscription { err in
                        if let err {
                            showToast("Ошибка: \(err)")
                        } else {
                            let summary = InsuVPNManager.shared.cachedNodeSummary
                            showToast("Ноды загружены: WS=\(summary.ws), Резерв=\(summary.other)")
                        }
                    }
                }
            }))
        },
        loginEmail: {
            presentImpl?(promptController(context: context, text: "Email от аккаунта web.insuteam.xyz", value: "", placeholder: "email@example.com", characterLimit: 128, apply: { email in
                guard let email, !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                presentImpl?(promptController(context: context, text: "Пароль для \(email)", value: "", placeholder: "Пароль", characterLimit: 128, apply: { password in
                    guard let password, !password.isEmpty else { return }
                    InsuVPNManager.shared.loginWithEmail(email: email, password: password) { err in
                        if let err {
                            showToast("Ошибка входа: \(err)")
                        } else {
                            let summary = InsuVPNManager.shared.cachedNodeSummary
                            showToast("Подключено! Ноды: WS=\(summary.ws), Резерв=\(summary.other)")
                        }
                    }
                }))
            }))
        },
        loginBot: {
            InsuVPNManager.shared.startBotAuth { rid, err in
                if let err {
                    showToast("Ошибка: \(err)")
                    return
                }
                guard let rid else { return }
                let botURL = "https://t.me/InsuVPNBot?start=auth_\(rid)"
                let data = context.sharedContext.currentPresentationData.with { $0 }
                let nav = context.sharedContext.mainWindow?.viewController as? NavigationController
                context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: botURL, forceExternal: false, presentationData: data, navigationController: nav, dismissInput: {})

                botPollTimer?.invalidate()
                var attempts = 0
                let timer = SwiftSignalKit.Timer(timeout: 2.0, repeat: true, completion: {
                    attempts += 1
                    if attempts > 45 {
                        botPollTimer?.invalidate()
                        botPollTimer = nil
                        return
                    }
                    InsuVPNManager.shared.pollBotAuth(rid: rid) { confirmed, pollErr in
                        if let pollErr {
                            botPollTimer?.invalidate()
                            botPollTimer = nil
                            showToast("Ошибка: \(pollErr)")
                        } else if confirmed {
                            botPollTimer?.invalidate()
                            botPollTimer = nil
                            let summary = InsuVPNManager.shared.cachedNodeSummary
                            showToast("Авторизация успешна! Ноды: WS=\(summary.ws), Резерв=\(summary.other)")
                        }
                    }
                }, queue: .mainQueue())
                botPollTimer = timer
                timer.start()
            }
        },
        refreshNodes: {
            guard !InsuVPNManager.shared.subscriptionURL.isEmpty else {
                showToast("Сначала укажите ссылку подписки или войдите")
                return
            }
            InsuVPNManager.shared.refreshSubscription { err in
                if let err {
                    showToast("Ошибка обновления: \(err)")
                } else {
                    let summary = InsuVPNManager.shared.cachedNodeSummary
                    showToast("Обновлено: WS=\(summary.ws), Резерв=\(summary.other)")
                }
            }
        },
        editHWID: {
            let current = InsuVPNManager.shared.customHWID
            presentImpl?(promptController(context: context, text: "Свой HWID (оставьте пустым для авто-HWID устройства: \(InsuVPNManager.shared.effectiveHWID.prefix(12))…)", value: current, placeholder: "Авто", characterLimit: 128, apply: { value in
                guard let value else { return }
                InsuVPNManager.shared.customHWID = value
                showToast(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Используется авто-HWID" : "Свой HWID сохранён")
            }))
        }
    )

    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: InsuVPNManager.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
            botPollTimer?.invalidate()
            botPollTimer = nil
        }
    }

    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let mgr = InsuVPNManager.shared
        let summary = mgr.cachedNodeSummary
        let subLabel = mgr.subscriptionURL.isEmpty ? "Не задана" : "Задана"
        let hwidLabel = mgr.customHWID.isEmpty ? "Авто" : String(mgr.customHWID.prefix(10)) + "…"
        let nodesLabel = summary.ws + summary.other > 0 ? "WS:\(summary.ws) · Рез:\(summary.other)" : "Нет кэша"

        let entries: [InsuVPNEntry] = [
            .headerMain(0, "Встроенный прокси (LibXray)"),
            .toggleEnabled(1, "Включить InsuVPN", mgr.isEnabled),
            .statusInfo(2, "Статус", formatInsuVPNStatus(mgr.state)),
            .toggleAutoPause(3, "Авто-пауза при системном VPN", "Автоматически ставит InsuVPN на паузу, если на iPhone уже включён системный VPN", mgr.autoPauseOnSystemVPN),
            .togglePreferCDN(4, "Приоритет WS+TLS (CDN)", "Сначала выбирает живые WS+TLS ноды; XHTTP и Hysteria2 используются как авто-резерв", mgr.preferCDNFirst),
            .footerMain(5, "Поднимает локальный SOCKS5 внутри приложения без занятия системного VPN-слота iOS."),

            .headerAccount(10, "Подписка и аккаунт"),
            .subscriptionURL(11, "Ссылка подписки", subLabel),
            .loginEmail(12, "Войти по Email (web.insuteam.xyz)"),
            .loginBot(13, "Войти через @InsuVPNBot"),
            .refreshNodes(14, "Обновить ноды сейчас", nodesLabel),
            .customHWID(15, "HWID устройства", hwidLabel),
            .footerAccount(16, "Список нод кэшируется локально на устройстве — после первой загрузки InsuVPN запускается мгновенно без внешнего VPN.")
        ]

        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text("InsuVPN"),
            leftNavigationButton: nil,
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        return (controllerState, (ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks), arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    return controller
}
