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
    private let queue = DispatchQueue(label: "com.bnxyung7.firmax.local-server")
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
        let encoded = manifestURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? manifestURL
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
            let html = "<html><body style=\"background:#0A0C14;color:#fff;font-family:-apple-system;text-align:center;padding-top:80px\"><h1>Firma X</h1><p>Servidor local listo.</p></body></html>"
            sendSimple(connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
        default:
            sendSimple(connection, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
        }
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
