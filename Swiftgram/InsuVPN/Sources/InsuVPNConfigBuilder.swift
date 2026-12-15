import Foundation
import LibXray

enum InsuVPNLibXrayBridge {
    private static func invoke(method: String, payload: [String: Any] = [:]) -> (success: Bool, data: Any?, error: String?) {
        var request: [String: Any] = [
            "apiVersion": 3,
            "method": method
        ]
        if !payload.isEmpty {
            request["payload"] = payload
        }
        guard let reqData = try? JSONSerialization.data(withJSONObject: request),
              let reqString = String(data: reqData, encoding: .utf8) else {
            return (false, nil, "Failed to encode LibXray request")
        }
        let resultPtr = reqString.withCString { cStr in
            return CGoInvoke(UnsafeMutablePointer(mutating: cStr))
        }
        guard let resultPtr else {
            return (false, nil, "LibXray returned nil")
        }
        defer {
            CGoFree(resultPtr)
        }
        let responseString = String(cString: resultPtr)
        guard let respData = responseString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            return (false, nil, "Invalid LibXray response")
        }
        let success = (json["success"] as? Bool) ?? false
        let error = json["error"] as? String
        return (success, json["data"], error)
    }

    static func getFreePort() -> Int? {
        let res = self.invoke(method: "getFreePorts", payload: ["count": 1])
        guard res.success,
              let data = res.data as? [String: Any],
              let ports = data["ports"] as? [Int],
              let port = ports.first else {
            return nil
        }
        return port
    }

    static func convertShareLinksToXrayJSON(_ text: String) -> String? {
        let res = self.invoke(method: "convertShareLinksToXrayJson", payload: ["text": text])
        guard res.success, let data = res.data as? [String: Any] else {
            return nil
        }
        if let xrayJson = data["xrayJson"] as? String, !xrayJson.isEmpty {
            return xrayJson
        }
        if let serialized = try? JSONSerialization.data(withJSONObject: data),
           let str = String(data: serialized, encoding: .utf8) {
            return str
        }
        return nil
    }

    static func runXray(configJSON: String) -> String? {
        let res = self.invoke(method: "runXray", payload: ["xrayJson": configJSON])
        if res.success {
            return nil
        }
        return res.error ?? "Failed to start Xray"
    }

    static func stopXray() {
        _ = self.invoke(method: "stopXray")
    }

    static func isRunning() -> Bool {
        let res = self.invoke(method: "getXrayState")
        if res.success, let data = res.data as? [String: Any], let running = data["running"] as? Bool {
            return running
        }
        return false
    }
}

struct InsuVPNParsedNodes {
    let wsCount: Int
    let otherCount: Int
    let outbounds: [[String: Any]]

    var totalCount: Int {
        return self.wsCount + self.otherCount
    }
}

enum InsuVPNConfigBuilder {
    private static let ignoredProtocols: Set<String> = ["freedom", "blackhole", "dns", "loopback"]

    static func normalizeSubscriptionPayload(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
            return trimmed
        }
        if let decoded = decodeBase64Flexible(trimmed),
           let decodedText = String(data: decoded, encoding: .utf8) {
            let inner = decodedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if inner.hasPrefix("[") || inner.hasPrefix("{") {
                return inner
            }
            if let converted = InsuVPNLibXrayBridge.convertShareLinksToXrayJSON(inner) {
                return converted
            }
        }
        if let converted = InsuVPNLibXrayBridge.convertShareLinksToXrayJSON(trimmed) {
            return converted
        }
        return nil
    }

    static func parseNodes(from normalizedJSON: String) -> InsuVPNParsedNodes {
        guard let data = normalizedJSON.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return InsuVPNParsedNodes(wsCount: 0, otherCount: 0, outbounds: [])
        }

        var rawOutbounds: [[String: Any]] = []
        if let array = parsed as? [[String: Any]] {
            for item in array {
                if let nested = item["outbounds"] as? [[String: Any]] {
                    rawOutbounds.append(contentsOf: nested)
                } else if item["protocol"] is String {
                    rawOutbounds.append(item)
                }
            }
        } else if let dict = parsed as? [String: Any] {
            if let nested = dict["outbounds"] as? [[String: Any]] {
                rawOutbounds.append(contentsOf: nested)
            } else if dict["protocol"] is String {
                rawOutbounds.append(dict)
            }
        }

        var wsOutbounds: [[String: Any]] = []
        var otherOutbounds: [[String: Any]] = []

        for outbound in rawOutbounds {
            guard let proto = (outbound["protocol"] as? String)?.lowercased(),
                  !self.ignoredProtocols.contains(proto) else {
                continue
            }
            var copy = outbound
            let stream = outbound["streamSettings"] as? [String: Any]
            let network = (stream?["network"] as? String)?.lowercased() ?? "tcp"
            if network == "ws" {
                copy["tag"] = "ws-\(wsOutbounds.count)"
                wsOutbounds.append(copy)
            } else {
                copy["tag"] = "fb-\(otherOutbounds.count)"
                otherOutbounds.append(copy)
            }
        }

        return InsuVPNParsedNodes(
            wsCount: wsOutbounds.count,
            otherCount: otherOutbounds.count,
            outbounds: wsOutbounds + otherOutbounds
        )
    }

    static func buildXrayConfig(nodes: InsuVPNParsedNodes, socksPort: Int, preferCDNFirst: Bool) -> String? {
        guard nodes.totalCount > 0 else {
            return nil
        }

        var outbounds = nodes.outbounds
        outbounds.append(["tag": "direct", "protocol": "freedom"])
        outbounds.append(["tag": "block", "protocol": "blackhole"])

        let balancers: [[String: Any]]
        let activeBalancerTag: String

        if preferCDNFirst && nodes.wsCount > 0 && nodes.otherCount > 0 {
            balancers = [
                [
                    "tag": "primary-ws",
                    "selector": ["ws-"],
                    "strategy": ["type": "leastPing"],
                    "fallbackTag": "fallback-other"
                ],
                [
                    "tag": "fallback-other",
                    "selector": ["fb-"],
                    "strategy": ["type": "leastPing"]
                ]
            ]
            activeBalancerTag = "primary-ws"
        } else {
            var selectors: [String] = []
            if nodes.wsCount > 0 {
                selectors.append("ws-")
            }
            if nodes.otherCount > 0 {
                selectors.append("fb-")
            }
            balancers = [
                [
                    "tag": "all-nodes",
                    "selector": selectors,
                    "strategy": ["type": "leastPing"]
                ]
            ]
            activeBalancerTag = "all-nodes"
        }

        var subjectSelectors: [String] = []
        if nodes.wsCount > 0 {
            subjectSelectors.append("ws-")
        }
        if nodes.otherCount > 0 {
            subjectSelectors.append("fb-")
        }

        let config: [String: Any] = [
            "log": ["loglevel": "warning"],
            "inbounds": [
                [
                    "tag": "socks-in",
                    "listen": "127.0.0.1",
                    "port": socksPort,
                    "protocol": "socks",
                    "settings": [
                        "auth": "noauth",
                        "udp": true
                    ]
                ]
            ],
            "outbounds": outbounds,
            "observatory": [
                "subjectSelector": subjectSelectors,
                "probeURL": "https://www.gstatic.com/generate_204",
                "probeInterval": "90s",
                "enableConcurrency": false
            ],
            "routing": [
                "domainStrategy": "AsIs",
                "balancers": balancers,
                "rules": [
                    [
                        "type": "field",
                        "inboundTag": ["socks-in"],
                        "balancerTag": activeBalancerTag
                    ]
                ]
            ]
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: config),
              let jsonString = String(data: data, encoding: .utf8) else {
            return nil
        }
        return jsonString
    }

    private static func decodeBase64Flexible(_ value: String) -> Data? {
        var str = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = str.count % 4
        if remainder > 0 {
            str += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: str)
    }
}
