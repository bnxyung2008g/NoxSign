import Foundation
import Network
import Darwin

final class LocalHTTPServer {
    enum ServerError: LocalizedError {
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .failed(let message): return message
            }
        }
    }

    private final class ResumeBox {
        private let lock = NSLock()
        private var done = false

        func once(_ action: () -> Void) {
            lock.lock()
            defer { lock.unlock() }
            guard !done else { return }
            done = true
            action()
        }
    }

    let host: String
    var hostDisplay: String { host }
    private(set) var port: UInt16 = 0
    var onEvent: ((String) -> Void)?

    private let ipaURL: URL
    private let iconURL: URL?
    private let title: String
    private let bundleId: String
    private let version: String
    private let queue = DispatchQueue(label: "com.bnxyung7.noxsign.local-server")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    init(
        ipaURL: URL,
        iconURL: URL?,
        title: String,
        bundleId: String,
        version: String,
        useLocalIP: Bool
    ) {
        self.ipaURL = ipaURL
        self.iconURL = iconURL
        self.title = title
        self.bundleId = bundleId
        self.version = version
        self.host = useLocalIP ? (LocalHTTPServer.localIP() ?? "127.0.0.1") : "127.0.0.1"
    }

    var manifestURL: String {
        "http://\(host):\(port)/manifest.plist"
    }

    var installURL: String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encoded = manifestURL.addingPercentEncoding(withAllowedCharacters: allowed) ?? manifestURL
        return "itms-services://?action=download-manifest&url=\(encoded)"
    }

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, Error>) in
            queue.async {
                do {
                    let params = NWParameters.tcp
                    params.allowLocalEndpointReuse = true
                    let newListener = try NWListener(using: params, on: .any)
                    self.listener = newListener
                    let box = ResumeBox()
                    newListener.stateUpdateHandler = { [weak self] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            let boundPort = newListener.port?.rawValue ?? 0
                            self.port = boundPort
                            box.once {
                                if boundPort == 0 {
                                    continuation.resume(throwing: ServerError.failed("No se pudo asignar un puerto local."))
                                } else {
                                    continuation.resume(returning: boundPort)
                                }
                            }
                        case .failed(let error):
                            box.once {
                                continuation.resume(throwing: ServerError.failed(error.localizedDescription))
                            }
                        case .cancelled:
                            box.once {
                                continuation.resume(throwing: ServerError.failed("El servidor local fue cancelado."))
                            }
                        default:
                            break
                        }
                    }
                    newListener.newConnectionHandler = { [weak self] connection in
                        self?.accept(connection)
                    }
                    newListener.start(queue: self.queue)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
            for connection in self.connections.values {
                connection.cancel()
            }
            self.connections.removeAll()
        }
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        connections[key] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.close(connection)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func close(_ connection: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }
            if let headerRange = accumulated.range(of: Data("\r\n\r\n".utf8)) {
                let headData = accumulated.subdata(in: 0..<headerRange.lowerBound)
                let head = String(decoding: headData, as: UTF8.self)
                self.respond(connection, request: head)
            } else if isComplete || error != nil || accumulated.count > 65536 {
                self.close(connection)
            } else {
                self.receive(connection, buffer: accumulated)
            }
        }
    }

    private func respond(_ connection: NWConnection, request: String) {
        let lines = request.components(separatedBy: "\r\n")
        guard let first = lines.first else {
            close(connection)
            return
        }
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimple(connection, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
            return
        }
        guard parts[0] == "GET" else {
            sendSimple(connection, status: "405 Method Not Allowed", contentType: "text/plain", body: Data("Method Not Allowed".utf8))
            return
        }
        let rawTarget = String(parts[1])
        let path = rawTarget.components(separatedBy: "?").first ?? rawTarget
        var rangeHeader: String?
        for line in lines.dropFirst() {
            if line.lowercased().hasPrefix("range:") {
                rangeHeader = line.components(separatedBy: ":").dropFirst().joined(separator: ":").trimmed
            }
        }
        switch path {
        case "/manifest.plist":
            notify("Enviando manifest al instalador…")
            sendSimple(connection, status: "200 OK", contentType: "text/xml", body: manifestData())
        case "/app.ipa":
            notify("Enviando IPA al instalador…")
            streamFile(connection, url: ipaURL, rangeHeader: rangeHeader)
        case "/icon.png":
            if let iconURL, let data = try? Data(contentsOf: iconURL) {
                sendSimple(connection, status: "200 OK", contentType: "image/png", body: data)
            } else {
                sendSimple(connection, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
            }
        case "/":
            sendSimple(connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(installPageHTML().utf8))
        case "/install":
            notify("Página de instalación abierta en el navegador")
            sendSimple(connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(installPageHTML().utf8))
        default:
            sendSimple(connection, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
        }
    }

    private static func htmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private func installPageHTML() -> String {
        let safeTitle = LocalHTTPServer.htmlEscape(title)
        let safeBundle = LocalHTTPServer.htmlEscape(bundleId)
        let safeVersion = LocalHTTPServer.htmlEscape(version)
        let safeInstall = LocalHTTPServer.htmlEscape(installURL)
        let safeHost = LocalHTTPServer.htmlEscape("\(host):\(port)")
        return """
        <!doctype html>
        <html lang="es">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>NoxSign · Instalar \(safeTitle)</title>
        <style>
        :root { color-scheme: dark; }
        * { box-sizing: border-box; }
        body { margin: 0; min-height: 100vh; background: #000; color: #fff; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Rounded", "Segoe UI", sans-serif; display: flex; align-items: center; justify-content: center; padding: 28px 20px; }
        body::before { content: ""; position: fixed; inset: 0; pointer-events: none; background: radial-gradient(circle at 15% 10%, rgba(139,92,246,0.28), transparent 55%), radial-gradient(circle at 90% 95%, rgba(25,227,255,0.14), transparent 50%); }
        .wrap { position: relative; width: 100%; max-width: 420px; text-align: center; }
        .badge { display: inline-block; font-size: 10px; font-weight: 800; letter-spacing: 1.6px; color: #19E3FF; border: 1px solid rgba(25,227,255,0.35); background: rgba(139,92,246,0.14); border-radius: 999px; padding: 6px 12px; margin-bottom: 18px; }
        h1 { margin: 0 0 6px; font-size: 28px; font-weight: 900; line-height: 1.15; word-break: break-word; }
        .meta { margin: 0 0 26px; font-size: 12px; color: #9BA0B3; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; word-break: break-all; }
        .btn { display: block; width: 100%; padding: 17px 20px; border-radius: 18px; background: linear-gradient(135deg, #8B5CF6, #19E3FF); color: #fff; font-size: 17px; font-weight: 800; text-decoration: none; box-shadow: 0 14px 40px rgba(139,92,246,0.45); }
        .btn:active { opacity: 0.8; }
        .hint { margin: 16px 6px 0; font-size: 13px; line-height: 1.45; color: #9BA0B3; }
        .card { margin-top: 22px; padding: 16px; text-align: left; border-radius: 18px; background: #0B0B10; border: 1px solid rgba(255,255,255,0.09); }
        .card b { display: block; font-size: 13px; margin-bottom: 4px; color: #fff; }
        .card span { display: block; font-size: 12px; line-height: 1.5; color: #9BA0B3; }
        code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; color: #19E3FF; font-size: 11px; }
        .brand { margin-top: 26px; font-size: 11px; font-weight: 700; letter-spacing: 1.2px; color: #666B7A; }
        </style>
        </head>
        <body>
        <div class="wrap">
          <div class="badge">NOXSIGN · OTA LOCAL</div>
          <h1>\(safeTitle)</h1>
          <p class="meta">v\(safeVersion) · \(safeBundle)</p>
          <a class="btn" href="\(safeInstall)">Instalar ahora</a>
          <p class="hint">Pulsa «Instalar ahora» y confirma «Instalar» cuando iOS lo pida. Mantén NoxSign abierta hasta que termine la instalación.</p>
          <div class="card">
            <b>¿No inicia la instalación?</b>
            <span>Abre esta página en Safari en este mismo iPhone con el servidor activo (<code>\(safeHost)</code>). Si el enlace no responde, activa «Usar IP local para instalar» en Ajustes de NoxSign y vuelve a abrir esta página.</span>
          </div>
          <div class="brand">NOXSIGN · IPA SIGNER ON-DEVICE</div>
        </div>
        </body>
        </html>
        """
    }

    private func manifestData() -> Data {
        let payloadURL = "http://\(host):\(port)/app.ipa"
        let iconURLValue = "http://\(host):\(port)/icon.png"
        var assets: [[String: String]] = [
            ["kind": "software-package", "url": payloadURL]
        ]
        if iconURL != nil {
            assets.append(["kind": "display-image", "url": iconURLValue])
            assets.append(["kind": "full-size-image", "url": iconURLValue])
        }
        let manifest: [String: Any] = [
            "items": [
                [
                    "assets": assets,
                    "metadata": [
                        "bundle-identifier": bundleId,
                        "bundle-version": version,
                        "kind": "software",
                        "title": title
                    ]
                ]
            ]
        ]
        return (try? PropertyListSerialization.data(fromPropertyList: manifest, format: .xml, options: 0)) ?? Data()
    }

    private func sendSimple(_ connection: NWConnection, status: String, contentType: String, body: Data) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(content: payload, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.close(connection)
        })
    }

    private func streamFile(_ connection: NWConnection, url: URL, rangeHeader: String?) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let total = (attrs[.size] as? NSNumber)?.int64Value, total > 0 else {
            sendSimple(connection, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
            return
        }
        var start: Int64 = 0
        var end: Int64 = total - 1
        var status = "200 OK"
        var extraHeaders = ""
        if let rangeHeader, rangeHeader.lowercased().hasPrefix("bytes=") {
            let spec = rangeHeader.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            if spec.count == 2, let requestedStart = Int64(spec[0]) {
                start = requestedStart
                if !spec[1].isEmpty, let requestedEnd = Int64(spec[1]) {
                    end = min(requestedEnd, total - 1)
                }
                if start < 0 || start > end || start >= total {
                    let headers = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(total)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    connection.send(content: Data(headers.utf8), contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                        self?.close(connection)
                    })
                    return
                }
                status = "206 Partial Content"
                extraHeaders = "Content-Range: bytes \(start)-\(end)/\(total)\r\n"
            }
        }
        let length = end - start + 1
        let headers = "HTTP/1.1 \(status)\r\nContent-Type: application/octet-stream\r\nContent-Length: \(length)\r\n\(extraHeaders)Accept-Ranges: bytes\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
        connection.send(content: Data(headers.utf8), contentContext: .defaultMessage, isComplete: false, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            if error != nil {
                self.close(connection)
                return
            }
            do {
                let handle = try FileHandle(forReadingFrom: url)
                try handle.seek(toOffset: UInt64(start))
                self.streamChunks(connection, handle: handle, remaining: length)
            } catch {
                self.close(connection)
            }
        })
    }

    private func streamChunks(_ connection: NWConnection, handle: FileHandle, remaining: Int64) {
        if remaining <= 0 {
            try? handle.close()
            connection.send(content: nil, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                self?.notify("IPA enviada. Confirma la instalación en iOS.")
                self?.close(connection)
            })
            return
        }
        let chunkSize = Int(min(remaining, 262_144))
        do {
            guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else {
                try? handle.close()
                close(connection)
                return
            }
            connection.send(content: chunk, contentContext: .defaultMessage, isComplete: false, completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                if error != nil {
                    try? handle.close()
                    self.close(connection)
                    return
                }
                self.streamChunks(connection, handle: handle, remaining: remaining - Int64(chunk.count))
            })
        } catch {
            try? handle.close()
            close(connection)
        }
    }

    private func notify(_ event: String) {
        if let onEvent {
            DispatchQueue.main.async {
                onEvent(event)
            }
        }
    }

    static func localIP() -> String? {
        var wifi: String?
        var cellular: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            if let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "pdp_ip0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(
                        addr,
                        socklen_t(addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    ) == 0 {
                        let value = String(cString: hostname)
                        if name == "en0" {
                            wifi = wifi ?? value
                        } else {
                            cellular = cellular ?? value
                        }
                    }
                }
            }
            pointer = current.pointee.ifa_next
        }
        return wifi ?? cellular
    }
}
