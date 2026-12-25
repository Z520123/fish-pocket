import Foundation
import Network
import Security
import UIKit

/// 手机控制的本地 HTTP 接口：智能体通过它读屏、点按、滑动、输入。
///
/// 只监听 127.0.0.1:8200；除 /whoami 外都要带 `X-Token` 头，令牌写在
/// 引擎家目录的 `~/.phonecontrol/token`（只有本 App 的沙盒能读到）。
@MainActor
final class PhoneControlServer {
    static let shared = PhoneControlServer()
    static let port: UInt16 = 8200

    private let engine = PhoneControlEngine.shared
    private var listener: NWListener?
    private(set) var token = ""
    private(set) var running = false
    private(set) var lastError: String?

    private init() {}

    // MARK: - lifecycle

    func start() {
        guard listener == nil else { return }
        loadToken()
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: Self.port)!)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.running = true
                        self.lastError = nil
                    case .failed(let error):
                        self.running = false
                        self.lastError = "监听 127.0.0.1:\(Self.port) 失败：\(error)"
                        self.listener?.cancel()
                        self.listener = nil
                    case .cancelled:
                        self.running = false
                    default:
                        break
                    }
                }
            }
            self.listener = listener
            listener.start(queue: .main)
        } catch {
            lastError = "无法启动本地服务：\(error)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        running = false
    }

    private func loadToken() {
        guard token.isEmpty else { return }
        let url = EnginePaths.real(EnginePaths.home + "/.phonecontrol/token")
        if let data = try? Data(contentsOf: url),
           let existing = String(data: data, encoding: .utf8)?
               .trimmingCharacters(in: .whitespacesAndNewlines),
           existing.count >= 32 {
            token = existing
            return
        }
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let fresh = bytes.map { String(format: "%02x", $0) }.joined()
        token = fresh
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data(fresh.utf8).write(to: url, options: [.atomic, .completeFileProtection])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: - connections

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self else { connection.cancel(); return }
                var accumulated = buffer
                if let data { accumulated.append(data) }
                if let request = Self.parse(accumulated) {
                    let response = await self.handle(request)
                    self.write(response, to: connection)
                } else if isComplete || error != nil || accumulated.count > 2_000_000 {
                    connection.cancel()
                } else {
                    self.receive(connection, buffer: accumulated)
                }
            }
        }
    }

    private func write(_ response: Response, to connection: NWConnection) {
        var head = "HTTP/1.1 \(response.status) \(Self.reason(response.status))\r\n"
        head += "Content-Type: \(response.contentType)\r\n"
        head += "Content-Length: \(response.body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var data = Data(head.utf8)
        data.append(response.body)
        connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 409: "Conflict"
        case 422: "Unprocessable Content"
        default: "Error"
        }
    }

    // MARK: - HTTP parsing

    private struct Request {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    private struct Response {
        var status = 200
        var contentType = "application/json"
        var body = Data("{}".utf8)

        static func json(_ object: [String: Any], status: Int = 200) -> Response {
            let data = (try? JSONSerialization.data(withJSONObject: object, options: [])) ?? Data("{}".utf8)
            return Response(status: status, contentType: "application/json", body: data)
        }

        static func text(_ string: String, status: Int = 200) -> Response {
            Response(status: status, contentType: "text/plain; charset=utf-8", body: Data(string.utf8))
        }
    }

    private static func parse(_ data: Data) -> Request? {
        let separator = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: separator) else { return nil }
        let headData = data[data.startIndex..<range.lowerBound]
        guard let head = String(data: headData, encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1])
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = range.upperBound
        guard data.count - data.distance(from: data.startIndex, to: bodyStart) >= length else { return nil }
        let bodyEnd = data.index(bodyStart, offsetBy: length)
        return Request(method: method, path: path, headers: headers, body: data[bodyStart..<bodyEnd])
    }

    // MARK: - routing

    private func handle(_ request: Request) async -> Response {
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path

        if path == "/whoami" {
            return Response.json([
                "service": "fish-pocket-phone-control",
                "version": 1,
                "device_id": String(token.prefix(8)),
                "state": engine.phaseSummary,
            ])
        }
        if path == "/skill" {
            return Response.text(Self.manual)
        }
        guard authorized(request) else {
            return Response.json(["ok": false, "error": "unauthorized: 带上 X-Token 头，令牌在 ~/.phonecontrol/token"], status: 401)
        }

        if request.method == "GET" {
            switch path {
            case "/status":
                return statusResponse()
            case "/screenshot", "/screenshot.png":
                await engine.waitForFreshFrame()
                do {
                    let png = try engine.screenshotPNG()
                    return Response(status: 200, contentType: "image/png", body: png)
                } catch {
                    return errorResponse(error, status: 409)
                }
            case "/ocr":
                do {
                    let lines = try await engine.ocrLines()
                    let data = try JSONSerialization.data(withJSONObject: ["ok": true, "count": lines.count, "lines": lines])
                    return Response(status: 200, contentType: "application/json", body: data)
                } catch {
                    return errorResponse(error, status: 409)
                }
            default:
                return Response.json(["ok": false, "error": "not found"], status: 404)
            }
        }

        guard request.method == "POST" else {
            return Response.json(["ok": false, "error": "method not allowed"], status: 405)
        }
        let json = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        switch path {
        case "/tap":
            guard let x = number(json["x"]), let y = number(json["y"]) else {
                return Response.json(["ok": false, "error": "need JSON {x, y} in 0..<1"], status: 400)
            }
            return await run { try await engine.tap(x: x, y: y) }
        case "/swipe":
            guard let fx = number(json["fromX"]), let fy = number(json["fromY"]),
                  let tx = number(json["toX"]), let ty = number(json["toY"]) else {
                return Response.json(["ok": false, "error": "need JSON {fromX, fromY, toX, toY, duration?}"], status: 400)
            }
            let duration = number(json["duration"]) ?? 0.5
            return await run { try await engine.swipe(fromX: fx, fromY: fy, toX: tx, toY: ty, duration: duration) }
        case "/type":
            guard let text = json["text"] as? String else {
                return Response.json(["ok": false, "error": "need JSON {text}"], status: 400)
            }
            return await run { try await engine.typeText(text) }
        case "/home":
            return await run { try await engine.pressHome() }
        case "/pair":
            engine.startPairing()
            return Response.json(["ok": true, "state": engine.phaseSummary])
        case "/connect":
            engine.connect()
            return Response.json(["ok": true, "state": engine.phaseSummary])
        case "/disconnect":
            await engine.disconnect()
            return Response.json(["ok": true, "state": engine.phaseSummary])
        case "/open_app":
            let urlString = (json["url"] as? String) ?? (DshLink.scheme + "://")
            guard let url = URL(string: urlString) else {
                return Response.json(["ok": false, "error": "need JSON {url}"], status: 400)
            }
            let opened = await UIApplication.shared.open(url)
            return Response.json(["ok": opened])
        default:
            return Response.json(["ok": false, "error": "not found"], status: 404)
        }
    }

    private func run(_ operation: () async throws -> Void) async -> Response {
        do {
            try await operation()
            return Response.json(["ok": true])
        } catch {
            return errorResponse(error, status: 422)
        }
    }

    private func errorResponse(_ error: Error, status: Int) -> Response {
        let text = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        return Response.json(["ok": false, "error": text], status: status)
    }

    private func statusResponse() -> Response {
        let age: Double? = engine.lastFrameAt.map { Date().timeIntervalSince($0) }
        var object: [String: Any] = [
            "ok": true,
            "state": engine.phaseSummary,
            "ready": engine.isReady,
            "input_ready": engine.inputReady,
            "frame_count": engine.frameCount,
            "width": Int(engine.frameSize.width),
            "height": Int(engine.frameSize.height),
            "message": engine.message,
            "port": Int(Self.port),
        ]
        if let age { object["frame_age_ms"] = Int(age * 1000) }
        if let lastError = engine.lastError { object["last_error"] = lastError }
        return Response.json(object)
    }

    private func authorized(_ request: Request) -> Bool {
        if let header = request.headers["x-token"], header == token { return true }
        if let header = request.headers["authorization"], header == "Bearer \(token)" { return true }
        return false
    }

    private func number(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: return number.doubleValue
        case let string as String: return Double(string)
        default: return nil
        }
    }

    static let manual = """
    Fish Pocket 手机控制接口（127.0.0.1:8200）
    除 /whoami 和 /skill 外都要带请求头：X-Token: $(cat ~/.phonecontrol/token)

    GET  /whoami      服务是否在跑（不用令牌）
    GET  /status      连接状态、画面尺寸、画面年龄
    GET  /screenshot  最新屏幕截图（PNG），存到文件后看图再决定坐标
    GET  /ocr         本机 OCR：返回画面里每段文字 + 归一化坐标（x,y 中心；left,top,w,h）
                      推荐先调 /ocr，直接点文字坐标；图标/布局看不清时再 /screenshot
    POST /tap         {"x":0.5,"y":0.5}                    归一化坐标，左上角 (0,0)，右下角 (1,1)
    POST /swipe       {"fromX":0.5,"fromY":0.8,"toX":0.5,"toY":0.2,"duration":0.5}
    POST /type        {"text":"hello"}                     1–32 个可打印 ASCII 字符，先点中输入框
    POST /home        回主屏幕
    POST /pair        开始配对（用户要在 设置 → 隐私与安全性 → 开发者模式 里输入 6 位配对码）
    POST /connect     连接已配对的设备（需要 LocalDevVPN 已开启）
    POST /disconnect  断开
    POST /open_app    回到 Fish Pocket：{"url":"fishpocket://"}

    坐标是归一化的：截图宽高按比例映射，不要用像素值。
    每次操作后重新拉 /screenshot 看结果再决定下一步。
    """
}
