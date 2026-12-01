import Foundation
import Network
import UniformTypeIdentifiers

struct HTTPRequest: Sendable {
    let method: String
    let path: String
    let query: [String: String]
    let headers: [String: String]
    let body: Data
}

struct HTTPResponse: Sendable {
    var status: Int
    var headers: [String: String]
    var body: Data

    static func json(_ text: String, status: Int = 200) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: Data(text.utf8))
    }
    static func error(_ message: String, status: Int) -> HTTPResponse {
        var s = ""; JSONEncoderHelper.write(message, into: &s)
        return .json("{\"error\":\(s)}", status: status)
    }
    static func data(_ data: Data, type: String) -> HTTPResponse {
        HTTPResponse(status: 200, headers: ["Content-Type": type, "Cache-Control": "no-store"], body: data)
    }

    /// A file (or a byte range of it) for <video>/<img>/fetch.
    static func file(_ url: URL, request: HTTPRequest) -> HTTPResponse {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .error("not found", status: 404) }
        defer { try? handle.close() }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        var headers = ["Content-Type": mime == "application/x-javascript" ? "text/javascript" : mime, "Accept-Ranges": "bytes", "Cache-Control": "no-store"]
        var start = 0, end = size - 1, status = 200
        if let range = request.headers["range"], range.hasPrefix("bytes=") {
            let spec = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
            if let s = Int(spec[0]) { start = s; if spec.count > 1, let e = Int(spec[1]) { end = min(e, size - 1) } }
            else if spec.count > 1, let suffix = Int(spec[1]) { start = max(0, size - suffix) }
            status = 206
            headers["Content-Range"] = "bytes \(start)-\(end)/\(size)"
        }
        let length = max(0, end - start + 1)
        var body = Data()
        if request.method != "HEAD", length > 0 {
            try? handle.seek(toOffset: UInt64(start))
            body = (try? handle.read(upToCount: length)) ?? Data()
        }
        return HTTPResponse(status: status, headers: headers, body: body)
    }
}

enum JSONEncoderHelper {
    static func write(_ s: String, into out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 { out += String(format: "\\u%04x", scalar.value) } else { out.unicodeScalars.append(scalar) }
            }
        }
        out += "\""
    }
}

/// Minimal HTTP/1.1 server (Network.framework). Bodies via Content-Length; one request per connection.
final class HTTPServer: @unchecked Sendable {
    private let host: String
    private let port: UInt16
    private let handler: @Sendable (HTTPRequest) async -> HTTPResponse
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "http-server", attributes: .concurrent)

    init(host: String, port: UInt16, handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse) {
        self.host = host
        self.port = port
        self.handler = handler
    }

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        if host != "0.0.0.0" {
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!)
        }
        let listener = host == "0.0.0.0" ? try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!) : try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.receive(connection, buffer: Data())
        }
        // Wait for the bind result: a port that is already taken fails asynchronously.
        let semaphore = DispatchSemaphore(value: 0)
        let outcome = OutcomeBox()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: outcome.ok = true; semaphore.signal()
            case .failed(let error): outcome.error = error; semaphore.signal()
            default: break
            }
        }
        listener.start(queue: queue)
        if semaphore.wait(timeout: .now() + 3) == .timedOut || !outcome.ok {
            listener.cancel()
            throw outcome.error ?? NWError.posix(.EADDRINUSE)
        }
        listener.stateUpdateHandler = nil
        self.listener = listener
    }

    private final class OutcomeBox: @unchecked Sendable { var ok = false; var error: NWError? }

    func stop() { listener?.cancel(); listener = nil }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let headEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<headEnd.lowerBound], as: UTF8.self)
                let lines = head.components(separatedBy: "\r\n")
                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                }
                let length = Int(headers["content-length"] ?? "0") ?? 0
                let bodyStart = headEnd.upperBound
                if buffer.count - bodyStart < length && !isComplete && error == nil {
                    self.receive(connection, buffer: buffer)
                    return
                }
                let body = buffer.count > bodyStart ? Data(buffer[bodyStart..<min(buffer.count, bodyStart + length)]) : Data()
                let parts = (lines.first ?? "").split(separator: " ")
                let target = parts.count > 1 ? String(parts[1]) : "/"
                let comps = URLComponents(string: "http://x" + target)
                var query: [String: String] = [:]
                for item in comps?.queryItems ?? [] { query[item.name] = item.value ?? "" }
                let request = HTTPRequest(method: parts.first.map(String.init) ?? "GET", path: comps?.path.removingPercentEncoding ?? "/", query: query, headers: headers, body: body)
                let handler = self.handler
                Task {
                    let response = await handler(request)
                    var text = "HTTP/1.1 \(response.status) \(Self.reason(response.status))\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n"
                    for (k, v) in response.headers { text += "\(k): \(v)\r\n" }
                    text += "Content-Length: \(response.body.count)\r\n\r\n"
                    var out = Data(text.utf8); out.append(response.body)
                    connection.send(content: out, completion: .contentProcessed { _ in connection.cancel() })
                }
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private static func reason(_ status: Int) -> String {
        [200: "OK", 204: "No Content", 206: "Partial Content", 400: "Bad Request", 401: "Unauthorized", 402: "Payment Required",
         404: "Not Found", 409: "Conflict", 500: "Internal Server Error"][status] ?? "OK"
    }
}

/// The phone's addresses on the local network (Wi-Fi / hotspot), for pairing.
func localIPv4Addresses() -> [String] {
    var result: [String] = []
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
    defer { freeifaddrs(ifaddr) }
    for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
        let flags = Int32(ptr.pointee.ifa_flags)
        guard let addr = ptr.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET), flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
            let ip = String(cString: host)
            let name = String(cString: ptr.pointee.ifa_name)
            if name.hasPrefix("en") || name.hasPrefix("bridge") || name.hasPrefix("ap") { result.append(ip) }
        }
    }
    return result
}
