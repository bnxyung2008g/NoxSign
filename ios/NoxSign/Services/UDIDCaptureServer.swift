import Foundation
import Network

final class UDIDCaptureServer {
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

    let host = "127.0.0.1"
    private(set) var port: UInt16 = 0
    var onCapture: ((CapturedUDID) -> Void)?
    var onEvent: ((String) -> Void)?

    private let queue = DispatchQueue(label: "com.bnxyung7.noxsign.udid-server")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    var pageURL: String {
        "http://\(host):\(port)/"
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
                                continuation.resume(throwing: ServerError.failed("El servidor de registro fue cancelado."))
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
        receive(connection, buffer: Data(), head: nil)
    }

    private func close(_ connection: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }

    private func receive(_ connection: NWConnection, buffer: Data, head: String?) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }
            var parsedHead = head
            if parsedHead == nil, let headerRange = accumulated.range(of: Data("\r\n\r\n".utf8)) {
                parsedHead = String(decoding: accumulated.subdata(in: 0..<headerRange.lowerBound), as: UTF8.self)
                accumulated = accumulated.subdata(in: headerRange.upperBound..<accumulated.endIndex)
            }
            if let parsedHead {
                let needed = self.contentLength(in: parsedHead)
                if accumulated.count >= needed {
                    let body = Data(accumulated.prefix(needed))
                    self.respond(connection, head: parsedHead, body: body)
                    return
                }
                if accumulated.count > 262_144 {
                    self.sendSimple(connection, status: "413 Payload Too Large", contentType: "text/plain", body: Data("Payload Too Large".utf8))
                    return
                }
            } else if accumulated.count > 65536 {
                self.close(connection)
                return
            }
            if isComplete || error != nil {
                self.close(connection)
                return
            }
            self.receive(connection, buffer: accumulated, head: parsedHead)
        }
    }

    private func contentLength(in head: String) -> Int {
        for line in head.components(separatedBy: "\r\n").dropFirst() {
            if line.lowercased().hasPrefix("content-length:") {
                let value = line.components(separatedBy: ":").dropFirst().joined(separator: ":").trimmed
                return max(0, Int(value) ?? 0)
            }
        }
        return 0
    }

    private func respond(_ connection: NWConnection, head: String, body: Data) {
        let lines = head.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            close(connection)
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimple(connection, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
            return
        }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let path = rawTarget.components(separatedBy: "?").first ?? rawTarget
        switch (method, path) {
        case ("GET", "/"), ("GET", "/index.html"):
            sendSimple(connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(pageHTML().utf8))
        case ("GET", "/udid.mobileconfig"):
            notify("Perfil de registro enviado al dispositivo…")
            sendSimple(connection, status: "200 OK", contentType: "application/x-apple-aspen-config", body: mobileconfigData())
        case ("POST", "/udid"):
            handleCapture(connection, body: body)
        default:
            sendSimple(connection, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
        }
    }

    private func handleCapture(_ connection: NWConnection, body: Data) {
        guard !body.isEmpty,
              let raw = try? PropertyListSerialization.propertyList(from: body, options: [], format: nil) else {
            notify("Respuesta recibida sin plist legible")
            sendSimple(connection, status: "400 Bad Request", contentType: "text/plain", body: Data("Plist inválido".utf8))
            return
        }
        let values = extractDeviceValues(from: raw)
        guard let udid = values["UDID"]?.normalizedUDID, udid.isValidUDID else {
            notify("Respuesta recibida sin UDID válido")
            sendSimple(connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(resultHTML(captured: nil).utf8))
            return
        }
        let captured = CapturedUDID(
            udid: udid,
            product: values["PRODUCT"] ?? "",
            version: values["VERSION"] ?? ""
        )
        notify("UDID capturado: \(udid)")
        if let onCapture {
            DispatchQueue.main.async {
                onCapture(captured)
            }
        }
        sendSimple(connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(resultHTML(captured: captured).utf8))
    }

    private func extractDeviceValues(from value: Any) -> [String: String] {
        var result: [String: String] = [:]
        collectDeviceValues(from: value, into: &result)
        return result
    }

    private func collectDeviceValues(from value: Any, into result: inout [String: String]) {
        if let dict = value as? [String: Any] {
            for key in ["UDID", "PRODUCT", "VERSION"] {
                if result[key] == nil, let string = dict[key] as? String, !string.trimmed.isEmpty {
                    result[key] = string.trimmed
                }
            }
            for (_, child) in dict {
                collectDeviceValues(from: child, into: &result)
            }
        } else if let array = value as? [Any] {
            for child in array {
                collectDeviceValues(from: child, into: &result)
            }
        }
    }

    private func mobileconfigData() -> Data {
        let content: [String: Any] = [
            "URL": "http://\(host):\(port)/udid",
            "DeviceAttributes": ["UDID", "PRODUCT", "VERSION"]
        ]
        let root: [String: Any] = [
            "PayloadContent": content,
            "PayloadDisplayName": "NoxSign · Registro UDID",
            "PayloadDescription": "Perfil temporal para registrar el UDID de este dispositivo en NoxSign. Puedes eliminarlo después en Ajustes.",
            "PayloadIdentifier": "com.bnxyung7.noxsign.udidservice",
            "PayloadOrganization": "NoxSign",
            "PayloadType": "Profile Service",
            "PayloadUUID": "2C9F4B60-8D1A-4E7C-A3B5-5F6E8D9C0A21",
            "PayloadVersion": 1
        ]
        return (try? PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)) ?? Data()
    }

    private func pageHTML() -> String {
        """
        <!doctype html>
        <html lang="es">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>NoxSign · Registrar UDID</title>
        <style>
        :root { color-scheme: dark; }
        * { box-sizing: border-box; }
        body { margin: 0; min-height: 100vh; background: #000; color: #fff; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Rounded", "Segoe UI", sans-serif; display: flex; align-items: center; justify-content: center; padding: 28px 20px; }
        body::before { content: ""; position: fixed; inset: 0; pointer-events: none; background: radial-gradient(circle at 15% 10%, rgba(139,92,246,0.30), transparent 55%), radial-gradient(circle at 90% 95%, rgba(25,227,255,0.14), transparent 50%); }
        .wrap { position: relative; width: 100%; max-width: 420px; text-align: center; }
        .badge { display: inline-block; font-size: 10px; font-weight: 800; letter-spacing: 1.6px; color: #19E3FF; border: 1px solid rgba(25,227,255,0.35); background: rgba(139,92,246,0.14); border-radius: 999px; padding: 6px 12px; margin-bottom: 18px; }
        h1 { margin: 0 0 8px; font-size: 28px; font-weight: 900; line-height: 1.15; }
        p { margin: 0 0 22px; font-size: 14px; line-height: 1.5; color: #9BA0B3; }
        .btn { display: block; width: 100%; padding: 17px 20px; border-radius: 18px; background: linear-gradient(135deg, #8B5CF6, #19E3FF); color: #fff; font-size: 17px; font-weight: 800; text-decoration: none; box-shadow: 0 14px 40px rgba(139,92,246,0.45); }
        .btn:active { opacity: 0.8; }
        .hint { margin: 16px 6px 0; font-size: 13px; line-height: 1.45; color: #9BA0B3; }
        .card { margin-top: 22px; padding: 16px; text-align: left; border-radius: 18px; background: #0B0B10; border: 1px solid rgba(255,255,255,0.09); }
        .card b { display: block; font-size: 13px; margin-bottom: 4px; color: #fff; }
        .card span { display: block; font-size: 12px; line-height: 1.5; color: #9BA0B3; }
        .brand { margin-top: 26px; font-size: 11px; font-weight: 700; letter-spacing: 1.2px; color: #666B7A; }
        </style>
        </head>
        <body>
        <div class="wrap">
          <div class="badge">NOXSIGN · REGISTRO UDID</div>
          <h1>Registrar este dispositivo</h1>
          <p>Instala el perfil temporal para que NoxSign reciba el UDID de este iPhone o iPad. El perfil solo enlaza con este servidor local y puedes eliminarlo después.</p>
          <a class="btn" href="/udid.mobileconfig">Descargar perfil de registro</a>
          <p class="hint">Cuando iOS lo pida, pulsa «Permitir» y luego instala el perfil en Ajustes. Vuelve a NoxSign para ver el UDID registrado.</p>
          <div class="card">
            <b>No cierres NoxSign</b>
            <span>El servidor local solo funciona mientras NoxSign está abierta. Si el perfil no descarga, vuelve a la app y pulsa de nuevo «Abrir en Safari».</span>
          </div>
          <div class="brand">NOXSIGN · IPA SIGNER ON-DEVICE</div>
        </div>
        </body>
        </html>
        """
    }

    private func resultHTML(captured: CapturedUDID?) -> String {
        if let captured {
            let safeUDID = Self.htmlEscape(captured.udid)
            let detail = [captured.product, captured.version.isEmpty ? "" : "iOS \(captured.version)"]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            let safeDetail = Self.htmlEscape(detail)
            return """
            <!doctype html>
            <html lang="es">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
            <title>NoxSign · UDID registrado</title>
            <style>
            :root { color-scheme: dark; }
            * { box-sizing: border-box; }
            body { margin: 0; min-height: 100vh; background: #000; color: #fff; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Rounded", "Segoe UI", sans-serif; display: flex; align-items: center; justify-content: center; padding: 28px 20px; text-align: center; }
            body::before { content: ""; position: fixed; inset: 0; pointer-events: none; background: radial-gradient(circle at 15% 10%, rgba(139,92,246,0.30), transparent 55%), radial-gradient(circle at 90% 95%, rgba(25,227,255,0.14), transparent 50%); }
            .wrap { position: relative; width: 100%; max-width: 420px; }
            .check { width: 74px; height: 74px; margin: 0 auto 18px; border-radius: 50%; background: linear-gradient(135deg, #8B5CF6, #19E3FF); display: flex; align-items: center; justify-content: center; font-size: 34px; font-weight: 900; }
            h1 { margin: 0 0 8px; font-size: 26px; font-weight: 900; }
            .detail { margin: 0 0 22px; font-size: 13px; color: #9BA0B3; }
            .udid { padding: 16px; border-radius: 16px; background: #0B0B10; border: 1px solid rgba(139,92,246,0.35); font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 13px; color: #19E3FF; word-break: break-all; user-select: all; }
            .hint { margin-top: 18px; font-size: 13px; line-height: 1.5; color: #9BA0B3; }
            .brand { margin-top: 26px; font-size: 11px; font-weight: 700; letter-spacing: 1.2px; color: #666B7A; }
            </style>
            </head>
            <body>
            <div class="wrap">
              <div class="check">✓</div>
              <h1>UDID registrado</h1>
              <p class="detail">\(safeDetail)</p>
              <div class="udid">\(safeUDID)</div>
              <p class="hint">Ya puedes volver a NoxSign y eliminar el perfil de registro desde Ajustes si lo deseas.</p>
              <div class="brand">NOXSIGN · IPA SIGNER ON-DEVICE</div>
            </div>
            </body>
            </html>
            """
        }
        return """
        <!doctype html>
        <html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>NoxSign · Sin UDID</title>
        <style>body{margin:0;min-height:100vh;background:#000;color:#fff;font-family:-apple-system,sans-serif;display:flex;align-items:center;justify-content:center;text-align:center;padding:24px}div{max-width:380px}h1{font-size:24px;font-weight:900}p{color:#9BA0B3;font-size:14px;line-height:1.5}</style></head>
        <body><div><h1>No se recibió el UDID</h1><p>Vuelve a NoxSign, pulsa «Abrir en Safari» y descarga de nuevo el perfil de registro.</p></div></body></html>
        """
    }

    private static func htmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private func sendSimple(_ connection: NWConnection, status: String, contentType: String, body: Data) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(content: payload, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.close(connection)
        })
    }

    private func notify(_ event: String) {
        if let onEvent {
            DispatchQueue.main.async {
                onEvent(event)
            }
        }
    }
}
