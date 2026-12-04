import Foundation

#if os(iOS)
import MetricKit

public final class CrashReportCollector: NSObject, MXMetricManagerSubscriber {
    public static let shared = CrashReportCollector()
    private var started = false

    public static var diagnosticsDirectory: URL? {
        guard !Bundle.main.bundlePath.hasSuffix(".appex"), let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else {
            return nil
        }
        return library.appendingPathComponent("ayu-diagnostics", isDirectory: true)
    }

    private static func storeDiagnostic(kind: String, data: Data, date: Date) {
        guard let directory = CrashReportCollector.diagnosticsDirectory else {
            return
        }
        let manager = FileManager.default
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        var name = "\(kind)-\(formatter.string(from: date))"
        var index = 1
        while manager.fileExists(atPath: directory.appendingPathComponent(name + ".json").path) {
            index += 1
            name = "\(kind)-\(formatter.string(from: date))-\(index)"
        }
        try? data.write(to: directory.appendingPathComponent(name + ".json"), options: .atomic)
        if let files = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]), files.count > 40 {
            let sorted = files.sorted(by: { lhs, rhs in
                let left = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
                let right = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
                return left < right
            })
            for file in sorted.prefix(files.count - 40) {
                try? manager.removeItem(at: file)
            }
        }
    }

    public func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            CrashReportCollector.storeDiagnostic(kind: "metrics", data: payload.jsonRepresentation(), date: payload.timeStampEnd)
        }
    }

    public func start() {
        precondition(Thread.isMainThread)
        guard !self.started else {
            return
        }
        self.started = true
        let manager = MXMetricManager.shared
        manager.add(self)
        let pastPayloads = manager.pastDiagnosticPayloads
        let pastMetrics = manager.pastPayloads
        DispatchQueue.global(qos: .utility).async {
            self.didReceive(pastPayloads)
            self.didReceive(pastMetrics)
        }
    }

    public func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            if !(payload.cpuExceptionDiagnostics ?? []).isEmpty || !(payload.diskWriteExceptionDiagnostics ?? []).isEmpty || !(payload.hangDiagnostics ?? []).isEmpty {
                CrashReportCollector.storeDiagnostic(kind: "diagnostics", data: payload.jsonRepresentation(), date: payload.timeStampEnd)
            }
            let inputs = (payload.crashDiagnostics ?? []).map { diagnostic in
                return CrashReportInput(diagnosticJSON: diagnostic.jsonRepresentation(), metadata: CrashReportMetadata(
                    applicationVersion: diagnostic.applicationVersion,
                    buildVersion: diagnostic.metaData.applicationBuildVersion,
                    osVersion: diagnostic.metaData.osVersion,
                    deviceType: diagnostic.metaData.deviceType,
                    architecture: diagnostic.metaData.platformArchitecture
                ))
            }
            do {
                try CrashReportStore.shared.importDiagnostics(inputs, intervalStart: payload.timeStampBegin, intervalEnd: payload.timeStampEnd)
            } catch {
                NSLog("MetricKit: could not persist crash diagnostics (%@)", String(describing: type(of: error)))
            }
        }
    }
}
#endif
