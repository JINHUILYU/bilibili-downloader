import Foundation

enum EngineBridgeError: LocalizedError {
    case engineNotFound(String)
    case executionFailed(message: String, hint: String?)
    case invalidJSONOutput(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .engineNotFound(let detail):
            return "未找到内置下载引擎: \(detail)"
        case .executionFailed(let message, _):
            return message
        case .invalidJSONOutput(let raw):
            return "引擎返回了无法解析的数据: \(raw.prefix(240))"
        case .cancelled:
            return "任务已取消"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .executionFailed(_, let hint):
            return hint
        case .engineNotFound:
            return "请重新安装完整版 BiliDownloader.app，或检查开发环境中的 .venv。"
        default:
            return nil
        }
    }
}

struct EngineCommandSpec {
    let executableURL: URL
    let prefixArguments: [String]
}

final class RunningEngineProcess {
    private let process: Process
    private let lock = NSLock()
    private(set) var wasCancelled = false

    init(process: Process) {
        self.process = process
    }

    func cancel() {
        lock.lock()
        wasCancelled = true
        lock.unlock()

        guard process.isRunning else { return }
        process.interrupt()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let proc = self?.process, proc.isRunning else { return }
            proc.terminate()
        }
    }
}

enum EngineBridge {
    /// Locate bundled PyInstaller `bili-engine` inside `.app/Contents/Resources/engine/` or fall back to workspace `.venv`.
    static func resolveEngineCommand() throws -> EngineCommandSpec {
        let fm = FileManager.default
        let env = ProcessInfo.processInfo.environment

        if let customBin = env["BILI_ENGINE_BIN"], fm.isExecutableFile(atPath: customBin) {
            return EngineCommandSpec(executableURL: URL(fileURLWithPath: customBin), prefixArguments: [])
        }

        if let resURL = Bundle.main.resourceURL {
            let candidates = [
                resURL.appendingPathComponent("engine/bili-engine/bili-engine").path,
                resURL.appendingPathComponent("bili-engine/bili-engine").path,
                resURL.appendingPathComponent("bili-engine").path,
            ]
            for path in candidates where fm.isExecutableFile(atPath: path) {
                return EngineCommandSpec(executableURL: URL(fileURLWithPath: path), prefixArguments: [])
            }
        }

        // Development fallback: locate repository root relative to executable or current directory
        var searchRoots: [URL] = [
            URL(fileURLWithPath: fm.currentDirectoryPath),
            Bundle.main.bundleURL,
            Bundle.main.bundleURL.deletingLastPathComponent(),
        ]
        var cursor = URL(fileURLWithPath: fm.currentDirectoryPath)
        for _ in 0..<5 {
            searchRoots.append(cursor)
            cursor.deleteLastPathComponent()
        }
        var bundleCursor = Bundle.main.bundleURL
        for _ in 0..<6 {
            searchRoots.append(bundleCursor)
            bundleCursor.deleteLastPathComponent()
        }

        for root in searchRoots {
            let script = root.appendingPathComponent("bili_cli.py").path
            guard fm.fileExists(atPath: script) else { continue }
            let venvPython = root.appendingPathComponent(".venv/bin/python3").path
            if fm.isExecutableFile(atPath: venvPython) {
                return EngineCommandSpec(
                    executableURL: URL(fileURLWithPath: venvPython),
                    prefixArguments: [script]
                )
            }
            if fm.isExecutableFile(atPath: "/usr/bin/python3") {
                return EngineCommandSpec(
                    executableURL: URL(fileURLWithPath: "/usr/bin/python3"),
                    prefixArguments: [script]
                )
            }
        }

        throw EngineBridgeError.engineNotFound("Checked Bundle.main.resourceURL and workspace bili_cli.py")
    }

    private static func configuredEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extraPaths = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/opt/local/bin",
            "\(NSHomeDirectory())/.local/bin",
            "\(NSHomeDirectory())/miniconda3/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        let existing = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var merged: [String] = []
        for p in extraPaths + existing where !p.isEmpty && !merged.contains(p) {
            merged.append(p)
        }
        env["PATH"] = merged.joined(separator: ":")
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONIOENCODING"] = "utf-8"
        env["LANG"] = env["LANG"] ?? "zh_CN.UTF-8"
        return env
    }

    /// Run a short JSON command (e.g. `info`, `doctor`, `auth`) and decode its JSON output.
    static func runJSON<T: Decodable>(_ arguments: [String], as type: T.Type) async throws -> T {
        let spec = try resolveEngineCommand()
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = spec.executableURL
                process.arguments = spec.prefixArguments + arguments
                process.environment = configuredEnvironment()

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()

                let outText = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                if process.terminationStatus != 0 {
                    let cleanErr = errText.replacingOccurrences(of: "^Error:\\s*", with: "", options: .regularExpression)
                    let message = cleanErr.isEmpty ? (outText.isEmpty ? "命令执行失败 (退出码 \(process.terminationStatus))" : outText) : cleanErr
                    var hint: String? = nil
                    if message.contains("412") {
                        hint = "触发了 B 站 HTTP 412 风控拦截，请在「账号与设置」中扫码登录或切换浏览器 Cookie。"
                    }
                    continuation.resume(throwing: EngineBridgeError.executionFailed(message: message, hint: hint))
                    return
                }

                guard let jsonData = outText.data(using: .utf8) else {
                    continuation.resume(throwing: EngineBridgeError.invalidJSONOutput(outText))
                    return
                }

                do {
                    let decoded = try JSONDecoder().decode(T.self, from: jsonData)
                    continuation.resume(returning: decoded)
                } catch {
                    continuation.resume(throwing: EngineBridgeError.invalidJSONOutput(outText))
                }
            }
        }
    }

    /// Run a streaming JSON-Lines export task with live progress callbacks and cancellation handle.
    static func runStreamingExport(
        arguments: [String],
        onRegisterProcess: @escaping @Sendable (RunningEngineProcess) -> Void,
        onEvent: @escaping @Sendable (EngineProgressEvent) -> Void
    ) async throws {
        let spec = try resolveEngineCommand()

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = spec.executableURL
                process.arguments = spec.prefixArguments + arguments
                process.environment = configuredEnvironment()

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                let handleWrapper = RunningEngineProcess(process: process)
                onRegisterProcess(handleWrapper)

                let decoder = JSONDecoder()
                var lastStructuredError: (message: String, hint: String?)?
                let bufferLock = NSLock()
                var lineBuffer = Data()

                func consumeLines(from chunk: Data, flushRemainder: Bool = false) {
                    bufferLock.lock()
                    lineBuffer.append(chunk)
                    while let newlineIndex = lineBuffer.firstIndex(of: 0x0A) {
                        let lineData = lineBuffer.subdata(in: 0..<newlineIndex)
                        lineBuffer.removeSubrange(0...newlineIndex)
                        if let event = try? decoder.decode(EngineProgressEvent.self, from: lineData) {
                            if event.event == "error", let msg = event.message {
                                lastStructuredError = (msg, event.hint)
                            }
                            onEvent(event)
                        }
                    }
                    if flushRemainder, !lineBuffer.isEmpty {
                        if let event = try? decoder.decode(EngineProgressEvent.self, from: lineBuffer) {
                            if event.event == "error", let msg = event.message {
                                lastStructuredError = (msg, event.hint)
                            }
                            onEvent(event)
                        }
                        lineBuffer.removeAll()
                    }
                    bufferLock.unlock()
                }

                outPipe.fileHandleForReading.readabilityHandler = { fileHandle in
                    let data = fileHandle.availableData
                    if !data.isEmpty {
                        consumeLines(from: data)
                    }
                }

                do {
                    try process.run()
                } catch {
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                    return
                }

                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                outPipe.fileHandleForReading.readabilityHandler = nil
                let remainingOut = outPipe.fileHandleForReading.readDataToEndOfFile()
                consumeLines(from: remainingOut, flushRemainder: true)

                if handleWrapper.wasCancelled || process.terminationStatus == 130 {
                    continuation.resume(throwing: EngineBridgeError.cancelled)
                    return
                }

                if process.terminationStatus != 0 {
                    if let structured = lastStructuredError {
                        continuation.resume(
                            throwing: EngineBridgeError.executionFailed(
                                message: structured.message,
                                hint: structured.hint
                            )
                        )
                        return
                    }
                    let errText = String(data: errData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: "^Error:\\s*", with: "", options: .regularExpression) ?? ""
                    continuation.resume(
                        throwing: EngineBridgeError.executionFailed(
                            message: errText.isEmpty ? "导出失败 (退出码 \(process.terminationStatus))" : errText,
                            hint: nil
                        )
                    )
                    return
                }

                continuation.resume(returning: ())
            }
        }
    }
}
