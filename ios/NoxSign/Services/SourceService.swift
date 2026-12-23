import Foundation

final class DownloadClient: NSObject, URLSessionDownloadDelegate {
    private let onProgress: (Double) -> Void
    private let completion: (Result<URL, Error>) -> Void
    private var session: URLSession?
    private var finished = false
    private var selfRef: DownloadClient?

    init(onProgress: @escaping (Double) -> Void, completion: @escaping (Result<URL, Error>) -> Void) {
        self.onProgress = onProgress
        self.completion = completion
    }

    func start(url: URL) {
        selfRef = self
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 3600
        let newSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = newSession
        var request = URLRequest(url: url)
        request.setValue("NoxSign/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        newSession.downloadTask(with: request).resume()
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        session?.finishTasksAndInvalidate()
        session = nil
        let done = completion
        selfRef = nil
        done(result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(min(1.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            finish(.failure(AppError.message("El servidor respondió HTTP \(http.statusCode).")))
            return
        }
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("noxsign-dl-\(UUID().uuidString).ipa")
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: location, to: dest)
            finish(.success(dest))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            finish(.failure(AppError.message("Descarga cancelada.")))
        } else {
            finish(.failure(error))
        }
    }

    static func download(url: URL, onProgress: @escaping (Double) -> Void) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let client = DownloadClient(onProgress: onProgress) { result in
                continuation.resume(with: result)
            }
            client.start(url: url)
        }
    }
}

enum SourceService {
    static func fetch(url: URL) async throws -> SourceIndexResponse {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("NoxSign/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AppError.message("No se pudo conectar con la fuente: \(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AppError.message("La fuente respondió con un error HTTP.")
        }
        do {
            let decoded = try JSONDecoder().decode(SourceIndexResponse.self, from: data)
            guard decoded.apps != nil else {
                throw AppError.message("La fuente no incluye la lista de apps.")
            }
            return decoded
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.message("La fuente no tiene formato AltStore válido.")
        }
    }
}
