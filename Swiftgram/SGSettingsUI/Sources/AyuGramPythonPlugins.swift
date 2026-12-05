import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import PromptUI
import AppBundle
import SGStrings

public let ayuGramPythonKind = "python"

final class AyuGramPythonEngine {
    static let shared = AyuGramPythonEngine()

    let env: String?
    let brython: String?
    let stdlib: String?
    let host: String?
    let modules: String?
    private let bundledCachePath: String?
    private let cacheName: String
    private let lock = NSLock()
    private var cacheText: String?
    private var cacheKeys = Set<String>()
    private var cacheLoaded = false

    var isAvailable: Bool {
        return self.env != nil && self.brython != nil && self.stdlib != nil && self.host != nil && self.modules != nil
    }

    private init() {
        let bundle = getAppBundle()
        let read: (String, String) -> String? = { name, type in
            guard let path = bundle.path(forResource: name, ofType: type) else {
                return nil
            }
            return try? String(contentsOfFile: path, encoding: .utf8)
        }
        self.env = read("AyuPythonEnv", "js")
        self.brython = read("AyuPythonBrython", "js")
        self.stdlib = read("AyuPythonStdlib", "js")
        self.host = read("AyuPythonHost", "js")
        var sources: [String: String] = [:]
        for path in bundle.paths(forResourcesOfType: "py", inDirectory: nil) {
            let file = (path as NSString).lastPathComponent
            guard file.hasPrefix("AyuPy_"), let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                continue
            }
            sources[String(file.dropFirst(6).dropLast(3))] = text
        }
        var modules: [String: [Any]] = [:]
        for (name, text) in sources {
            let isPackage = sources.keys.contains(where: { $0.hasPrefix(name + ".") })
            modules[name] = [text, isPackage ? 1 : 0]
        }
        if !modules.isEmpty, let data = try? JSONSerialization.data(withJSONObject: modules, options: [.sortedKeys]) {
            self.modules = String(decoding: data, as: UTF8.self)
        } else {
            self.modules = nil
        }
        self.bundledCachePath = bundle.path(forResource: "AyuPythonCache", ofType: "json")
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in (self.modules ?? "").utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x100000001b3
        }
        self.cacheName = "python-cache-" + String(hash, radix: 16) + ".json"
    }

    private var cacheURL: URL {
        return AyuGramPluginManager.baseDirectory.appendingPathComponent(self.cacheName)
    }

    private func loadCacheLocked() {
        if self.cacheLoaded {
            return
        }
        self.cacheLoaded = true
        if let items = try? FileManager.default.contentsOfDirectory(at: AyuGramPluginManager.baseDirectory, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent.hasPrefix("python-cache-") && item.lastPathComponent != self.cacheName {
                try? FileManager.default.removeItem(at: item)
            }
        }
        var data = try? Data(contentsOf: self.cacheURL)
        if data == nil, let path = self.bundledCachePath {
            data = try? Data(contentsOf: URL(fileURLWithPath: path))
        }
        guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        self.cacheText = String(decoding: data, as: UTF8.self)
        self.cacheKeys = Set(object.keys)
    }

    func cache() -> (text: String, known: String) {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        self.loadCacheLocked()
        var known: [String: Int] = [:]
        for key in self.cacheKeys {
            known[key] = 1
        }
        let knownText = (try? JSONSerialization.data(withJSONObject: known)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return (self.cacheText ?? "", knownText)
    }

    func merge(_ snapshot: String) {
        guard !snapshot.isEmpty, let data = snapshot.data(using: .utf8), let added = try? JSONSerialization.jsonObject(with: data) as? [String: Any], !added.isEmpty else {
            return
        }
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        self.loadCacheLocked()
        var current: [String: Any] = [:]
        if let text = self.cacheText, let existing = text.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            current = object
        }
        for (key, value) in added {
            current[key] = value
        }
        guard var output = try? JSONSerialization.data(withJSONObject: current) else {
            return
        }
        if output.count > 24 * 1024 * 1024 {
            current = current.filter { !$0.key.hasPrefix("_ayup_") }
            guard let trimmed = try? JSONSerialization.data(withJSONObject: current) else {
                return
            }
            output = trimmed
        }
        try? FileManager.default.createDirectory(at: AyuGramPluginManager.baseDirectory, withIntermediateDirectories: true)
        try? output.write(to: self.cacheURL, options: .atomic)
        self.cacheText = String(decoding: output, as: UTF8.self)
        self.cacheKeys = Set(current.keys)
    }
}

private func ayuGramPythonMetadata(_ source: String) -> [String: String] {
    var fields: [String: String] = [:]
    let pattern = "^__(id|name|description|author|version|min_version|icon|app_version)__\\s*=\\s*(?:\"\"\"([\\s\\S]*?)\"\"\"|'''([\\s\\S]*?)'''|\"((?:[^\"\\\\\\n]|\\\\.)*)\"|'((?:[^'\\\\\\n]|\\\\.)*)')"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else {
        return fields
    }
    let text = source as NSString
    for match in regex.matches(in: source, options: [], range: NSRange(location: 0, length: min(text.length, 200_000))) {
        let key = text.substring(with: match.range(at: 1))
        if fields[key] != nil {
            continue
        }
        for index in 2 ... 5 {
            let range = match.range(at: index)
            if range.location != NSNotFound {
                fields[key] = text.substring(with: range).replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\'", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
    }
    return fields
}

public func ayuGramLooksLikePythonPlugin(_ source: String) -> Bool {
    let head = String(source.prefix(400_000))
    return head.contains("BasePlugin") && (head.contains("__id__") || head.contains("__name__")) && (head.contains("import ") || head.contains("class "))
}

public func ayuGramParsePythonPluginSource(_ source: String, fallbackName: String) -> AyuGramPluginInfo {
    let fields = ayuGramPythonMetadata(source)
    let name = fields["name"].flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName
    let rawId = fields["id"] ?? name.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
    let cleaned = String(rawId.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }.prefix(80))
    let id = cleaned.isEmpty ? UUID().uuidString : "py." + cleaned
    let description = String((fields["description"] ?? "").prefix(300))
    return AyuGramPluginInfo(id: id, name: String(name.prefix(60)), version: fields["version"] ?? "1.0", description: description, author: String((fields["author"] ?? "").prefix(80)), permissions: ["messages.read", "messages.send", "messages.intercept", "account.basic", "ui.inject", "network.client", "notifications"], domains: ["*"], enabled: true, installedAt: Date().timeIntervalSince1970, kind: ayuGramPythonKind)
}

private let ayuGramPythonAvailableModules: Set<String> = ["abc", "android_utils", "annotationlib", "argparse", "array", "ast", "asyncio", "atexit", "base64", "base_plugin", "binascii", "bisect", "browser", "builtins", "calendar", "client_utils", "codecs", "collections", "colorsys", "compression", "concurrent", "contextlib", "contextvars", "copy", "copyreg", "csv", "dataclasses", "datetime", "decimal", "difflib", "dis", "email", "encodings", "enum", "errno", "extera_utils", "file_utils", "fnmatch", "fractions", "functools", "gc", "genericpath", "getopt", "gettext", "glob", "gzip", "hashlib", "heapq", "hmac", "hook_utils", "html", "http", "importlib", "inspect", "io", "ipaddress", "itertools", "json", "keyword", "linecache", "locale", "log_utils", "logging", "markdown_utils", "marshal", "math", "mimetypes", "multiprocessing", "ntpath", "numbers", "operator", "os", "pathlib", "pickle", "platform", "plugin_settings", "posix", "posixpath", "pprint", "pwd", "py_compile", "python_re", "queue", "quopri", "random", "re", "reprlib", "requests", "secrets", "select", "selectors", "shlex", "shutil", "signal", "socket", "stat", "statistics", "string", "struct", "subprocess", "sys", "tarfile", "tempfile", "textwrap", "threading", "time", "token", "tokenize", "traceback", "types", "typing", "ui", "unicodedata", "urllib", "uuid", "warnings", "weakref", "zipfile", "zlib", "java", "javax", "android", "androidx", "org", "com", "dalvik", "de", "kotlin", "kotlinx", "okhttp3", "okio", "__future__"]

public struct AyuGramPythonCompatibility {
    public enum Level {
        case full
        case partial
        case unsupported
    }

    public let level: Level
    public let missing: [String]
    public let androidOnly: [String]
}

public func ayuGramPythonCompatibility(_ source: String) -> AyuGramPythonCompatibility {
    var imports = Set<String>()
    var guarded = Set<String>()
    var inTry = false
    for raw in source.components(separatedBy: .newlines) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("try:") {
            inTry = true
            continue
        }
        if line.hasPrefix("except") {
            inTry = false
            continue
        }
        var names: [String] = []
        if line.hasPrefix("from ") {
            let parts = line.split(separator: " ")
            if parts.count >= 2 {
                names.append(String(parts[1]))
            }
        } else if line.hasPrefix("import ") {
            for chunk in line.dropFirst(7).split(separator: ",") {
                if let first = chunk.trimmingCharacters(in: .whitespaces).split(separator: " ").first {
                    names.append(String(first))
                }
            }
        }
        for name in names {
            guard let top = name.split(separator: ".").first.map(String.init), !top.isEmpty, !top.hasPrefix(".") else {
                continue
            }
            imports.insert(top)
            if inTry {
                guarded.insert(top)
            }
        }
    }
    let missing = imports.filter { !ayuGramPythonAvailableModules.contains($0) && !guarded.contains($0) }.sorted()
    var androidOnly: [String] = []
    let checks: [(String, [String])] = [
        ("hooks", ["hook_method", "hook_all_methods", "hook_all_constructors", "hook_call_site", "hook_field_read", "hook_return_value", "add_file_hook", "add_intent_hook"]),
        ("ui", ["LinearLayout", "FrameLayout", "TextView(", "addView(", "BottomSheet", "set_view(", "setContentView"]),
        ("requests", ["send_request(", "TL_messages_", "TL_account_", "TL_users_", "TL_contacts_", "TL_channels_"]),
        ("media", ["send_photo(", "send_document(", "send_video(", "send_audio(", "edit_message("]),
        ("files", ["FileOutputStream", "getExternalFilesDir", "getFilesDir", "Environment.getExternal"])
    ]
    for (key, markers) in checks where markers.contains(where: { source.contains($0) }) {
        androidOnly.append(key)
    }
    let level: AyuGramPythonCompatibility.Level
    if !missing.isEmpty {
        level = .unsupported
    } else if androidOnly.contains("hooks") || androidOnly.count >= 2 {
        level = .partial
    } else if androidOnly.isEmpty {
        level = .full
    } else {
        level = .partial
    }
    return AyuGramPythonCompatibility(level: level, missing: missing, androidOnly: androidOnly)
}

public func ayuGramPythonCompatibilityText(_ compatibility: AyuGramPythonCompatibility, locale: String) -> String {
    var lines: [String] = []
    switch compatibility.level {
    case .full:
        lines.append(i18n("Ayu.Py.Compat.Full", locale))
    case .partial:
        lines.append(i18n("Ayu.Py.Compat.Partial", locale))
    case .unsupported:
        lines.append(i18n("Ayu.Py.Compat.Unsupported", locale, compatibility.missing.prefix(6).joined(separator: ", ")))
    }
    for key in compatibility.androidOnly {
        lines.append("• " + i18n("Ayu.Py.Compat." + key, locale))
    }
    return lines.joined(separator: "\n")
}

func ayuGramDialogId(_ peerId: EnginePeer.Id) -> Int64 {
    let id = peerId.id._internalGetInt64Value()
    switch peerId.namespace {
    case Namespaces.Peer.CloudUser:
        return id
    case Namespaces.Peer.CloudGroup, Namespaces.Peer.CloudChannel:
        return -id
    default:
        return peerId.toInt64()
    }
}

func ayuGramDialogId(raw: Any?) -> Int64 {
    var value: Int64?
    if let text = raw as? String {
        value = Int64(text)
    } else if let number = raw as? NSNumber {
        value = number.int64Value
    }
    guard let value else {
        return 0
    }
    return ayuGramDialogId(EnginePeer.Id(value))
}

func ayuGramResolveDialog(context: AccountContext, dialogId: Int64, completion: @escaping (EnginePeer.Id?) -> Void) {
    if dialogId > 0 {
        completion(EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(dialogId)))
        return
    }
    if dialogId == 0 {
        completion(nil)
        return
    }
    let raw = -dialogId
    let channelId = EnginePeer.Id(namespace: Namespaces.Peer.CloudChannel, id: EnginePeer.Id.Id._internalFromInt64Value(raw > 1_000_000_000_000 ? raw - 1_000_000_000_000 : raw))
    let groupId = EnginePeer.Id(namespace: Namespaces.Peer.CloudGroup, id: EnginePeer.Id.Id._internalFromInt64Value(raw))
    let _ = (context.engine.data.get(EngineDataList([channelId, groupId].map(TelegramEngine.EngineData.Item.Peer.Peer.init)))
    |> deliverOnMainQueue).startStandalone(next: { peers in
        if peers.first.flatMap({ $0 }) != nil {
            completion(channelId)
        } else if peers.count > 1, peers[1] != nil {
            completion(groupId)
        } else {
            completion(channelId)
        }
    })
}

private final class AyuGramPySettingsArguments {
    let toggle: (String, Bool) -> Void
    let select: (String, String, [String], Int) -> Void
    let input: (String, String, String, Bool) -> Void
    let open: (Int, Bool) -> Void
    let action: (String) -> Void

    init(toggle: @escaping (String, Bool) -> Void, select: @escaping (String, String, [String], Int) -> Void, input: @escaping (String, String, String, Bool) -> Void, open: @escaping (Int, Bool) -> Void, action: @escaping (String) -> Void) {
        self.toggle = toggle
        self.select = select
        self.input = input
        self.open = open
        self.action = action
    }
}

private enum AyuGramPySettingsEntry: ItemListNodeEntry {
    case header(Int, Int32, String)
    case toggle(Int, Int32, String, String, String?, Bool)
    case selector(Int, Int32, String, String, [String], Int)
    case input(Int, Int32, String, String, String, Bool)
    case text(Int, Int32, Int, String, String?, Bool, Bool, Bool, Bool)
    case action(Int, Int32, String, String, String?)
    case footer(Int, Int32, String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, section, _), let .toggle(_, section, _, _, _, _), let .selector(_, section, _, _, _, _), let .input(_, section, _, _, _, _), let .text(_, section, _, _, _, _, _, _, _), let .action(_, section, _, _, _), let .footer(_, section, _):
            return section
        }
    }

    var stableId: Int {
        switch self {
        case let .header(id, _, _), let .toggle(id, _, _, _, _, _), let .selector(id, _, _, _, _, _), let .input(id, _, _, _, _, _), let .text(id, _, _, _, _, _, _, _, _), let .action(id, _, _, _, _), let .footer(id, _, _):
            return id
        }
    }

    static func < (lhs: AyuGramPySettingsEntry, rhs: AyuGramPySettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! AyuGramPySettingsArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(_, _, key, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 3, sectionId: self.section, style: .blocks, updated: { updated in
                args.toggle(key, updated)
            })
        case let .selector(_, _, key, title, items, index):
            let label = index >= 0 && index < items.count ? items[index] : ""
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                args.select(key, title, items, index)
            })
        case let .input(_, _, key, title, value, multiline):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                args.input(key, title, value, multiline)
            })
        case let .text(_, _, index, title, subtitle, accent, red, sub, clickable):
            if red {
                return ItemListActionItem(presentationData: presentationData, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                    args.open(index, sub)
                })
            }
            var action: (() -> Void)?
            if sub || clickable {
                action = {
                    args.open(index, sub)
                }
            }
            return ItemListDisclosureItem(presentationData: presentationData, title: title, enabled: true, titleColor: accent ? .accent : .primary, label: subtitle ?? "", sectionId: self.section, style: .blocks, disclosureStyle: sub ? .arrow : .none, action: action)
        case let .action(_, _, id, title, subtitle):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, titleColor: .accent, label: subtitle ?? "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                args.action(id)
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func ayuGramPySettingsEntries(_ schema: [[String: Any]], locale: String) -> [AyuGramPySettingsEntry] {
    var entries: [AyuGramPySettingsEntry] = []
    var section: Int32 = 0
    var id = 0
    var sectionHasItems = false
    var actionsStarted = false
    for item in schema {
        id += 1
        let type = (item["type"] as? String ?? "").lowercased()
        let title = item["text"] as? String ?? ""
        let subtitle = (item["subtext"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let key = item["key"] as? String ?? ""
        let index = (item["index"] as? NSNumber)?.intValue ?? -1
        switch type {
        case "header":
            if sectionHasItems {
                section += 1
                sectionHasItems = false
            }
            entries.append(.header(id, section, title.uppercased()))
        case "divider":
            if !title.isEmpty {
                entries.append(.footer(id, section, title))
            }
            section += 1
            sectionHasItems = false
        case "switch":
            let value = (item["value"] as? Bool) ?? (item["default"] as? Bool) ?? false
            entries.append(.toggle(id, section, key, title, subtitle, value))
            sectionHasItems = true
        case "selector":
            let items = item["items"] as? [String] ?? []
            let value = (item["value"] as? NSNumber)?.intValue ?? (item["default"] as? NSNumber)?.intValue ?? 0
            entries.append(.selector(id, section, key, title, items, value))
            sectionHasItems = true
        case "input", "edit_text":
            let value: String
            if let text = item["value"] as? String {
                value = text
            } else if let number = item["value"] as? NSNumber {
                value = number.stringValue
            } else {
                value = item["default"] as? String ?? ""
            }
            let label = title.isEmpty ? (item["hint"] as? String ?? key) : title
            entries.append(.input(id, section, key, label, value, (item["multiline"] as? Bool) ?? false))
            sectionHasItems = true
        case "text":
            entries.append(.text(id, section, index, title, subtitle, (item["accent"] as? Bool) ?? false, (item["red"] as? Bool) ?? false, (item["sub"] as? Bool) ?? false, (item["clickable"] as? Bool) ?? false))
            sectionHasItems = true
        case "custom":
            if (item["sub"] as? Bool) == true || (item["clickable"] as? Bool) == true {
                entries.append(.text(id, section, index, title.isEmpty ? i18n("Ayu.Py.Custom", locale) : title, subtitle, false, false, (item["sub"] as? Bool) ?? false, (item["clickable"] as? Bool) ?? false))
                sectionHasItems = true
            }
        case "action":
            if !actionsStarted {
                actionsStarted = true
                if sectionHasItems {
                    section += 1
                }
                id += 1
                entries.append(.header(id, section, i18n("Ayu.Py.Actions", locale).uppercased()))
                id += 1
            }
            entries.append(.action(id, section, item["id"] as? String ?? "", title, subtitle))
            sectionHasItems = true
        default:
            break
        }
    }
    return entries
}

public func ayuGramPythonSettingsController(context: AccountContext, pluginId: String, title: String, path: [Int] = []) -> ViewController {
    let reload = ValuePromise<Int>(0, ignoreRepeated: false)
    var counter = 0
    var presentImpl: ((ViewController) -> Void)?
    var pushImpl: ((ViewController) -> Void)?
    let refresh: () -> Void = {
        counter += 1
        reload.set(counter)
    }
    let arguments = AyuGramPySettingsArguments(toggle: { key, value in
        AyuGramPluginManager.shared.pythonSettingChanged(pluginId, key: key, value: value, completion: refresh)
    }, select: { key, title, items, current in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: presentationData)
        var buttons: [ActionSheetItem] = [ActionSheetTextItem(title: title)]
        for (index, item) in items.enumerated() {
            buttons.append(ActionSheetButtonItem(title: (index == current ? "✓ " : "") + item, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                AyuGramPluginManager.shared.pythonSettingChanged(pluginId, key: key, value: index, completion: refresh)
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: buttons),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        presentImpl?(sheet)
    }, input: { key, title, value, _ in
        presentImpl?(promptController(context: context, text: title, value: value, placeholder: "", characterLimit: 4000, apply: { updated in
            guard let updated else {
                return
            }
            AyuGramPluginManager.shared.pythonSettingChanged(pluginId, key: key, value: updated, completion: refresh)
        }))
    }, open: { index, sub in
        if sub {
            pushImpl?(ayuGramPythonSettingsController(context: context, pluginId: pluginId, title: title, path: path + [index]))
        } else {
            AyuGramPluginManager.shared.pythonSettingClicked(pluginId, path: path + [index], completion: refresh)
        }
    }, action: { id in
        AyuGramPluginManager.shared.pythonAction(pluginId, id: id)
    })
    let schema = reload.get()
    |> mapToSignal { _ -> Signal<[[String: Any]]?, NoError> in
        return Signal { subscriber in
            AyuGramPluginManager.shared.pythonSettings(pluginId, path: path, completion: { value in
                subscriber.putNext(value)
                subscriber.putCompletion()
            })
            return EmptyDisposable
        }
    }
    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, schema)
    |> map { presentationData, schema -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let locale = presentationData.strings.baseLanguageCode
        var entries = ayuGramPySettingsEntries(schema ?? [], locale: locale)
        if entries.isEmpty {
            entries.append(.footer(1, 0, i18n(schema == nil ? "Ayu.Py.SettingsUnavailable" : "Ayu.Py.SettingsEmpty", locale)))
        }
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    pushImpl = { [weak controller] next in
        (controller?.navigationController as? NavigationController)?.pushViewController(next)
    }
    return controller
}
