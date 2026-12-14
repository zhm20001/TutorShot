import Darwin
import Foundation

public enum UnixSocketError: Error, LocalizedError {
    case socketPathTooLong(String)
    case socketCreateFailed(Int32)
    case bindFailed(Int32)
    case listenFailed(Int32)
    case connectFailed(String, Int32)
    case writeFailed(Int32)
    case readFailed
    case responseDecodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .socketPathTooLong(path):
            return "Socket 路径超过系统限制：\(path)"
        case let .socketCreateFailed(code):
            return "创建本机 IPC Socket 失败（errno \(code)）。"
        case let .bindFailed(code):
            return "绑定本机 IPC Socket 失败（errno \(code)）。"
        case let .listenFailed(code):
            return "监听本机 IPC Socket 失败（errno \(code)）。"
        case let .connectFailed(path, code):
            return "无法连接到 TutorShot.app（\(path), errno \(code)）。请先启动 TutorShot.app，或去掉 --via-app 使用默认无头直连模式。"
        case let .writeFailed(code):
            return "写入 IPC 数据失败（errno \(code)）。"
        case .readFailed:
            return "读取 IPC 响应失败（连接已提前关闭）。"
        case let .responseDecodingFailed(reason):
            return "解析 IPC JSON 响应失败：\(reason)"
        }
    }
}

public final class UnixSocketServer: @unchecked Sendable {
    public typealias RequestHandler = @Sendable (AutomationRequest) async -> AutomationResponse

    public let socketPath: String
    private let handler: RequestHandler
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var isRunning = false
    private let acceptQueue = DispatchQueue(label: "com.tutorshot.ipc.accept", qos: .userInitiated)

    public init(socketPath: String = AutomationConfig.defaultSocketPath(), handler: @escaping RequestHandler) {
        self.socketPath = socketPath
        self.handler = handler
    }

    public func start() throws {
        var addr = try Self.makeSockAddr(path: socketPath)

        // Remove any stale socket file left by an unexpected crash
        unlink(socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw UnixSocketError.socketCreateFailed(errno)
        }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            let err = errno
            close(fd)
            throw UnixSocketError.bindFailed(err)
        }

        // Restrict IPC socket to current user only (owner rw)
        chmod(socketPath, 0o600)

        guard listen(fd, 16) == 0 else {
            let err = errno
            close(fd)
            unlink(socketPath)
            throw UnixSocketError.listenFailed(err)
        }

        lock.lock()
        listenFD = fd
        isRunning = true
        lock.unlock()

        acceptQueue.async { [weak self] in
            self?.acceptLoop(listenFD: fd)
        }
    }

    public func stop() {
        lock.lock()
        let fd = listenFD
        listenFD = -1
        isRunning = false
        lock.unlock()

        if fd >= 0 {
            shutdown(fd, SHUT_RDWR)
            close(fd)
        }
        unlink(socketPath)
    }

    private func acceptLoop(listenFD: Int32) {
        while true {
            lock.lock()
            let active = isRunning
            lock.unlock()
            if !active { break }

            let clientFD = accept(listenFD, nil, nil)
            if clientFD < 0 {
                if errno == EINTR { continue }
                break
            }

            var yes: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

            let handlerCopy = self.handler
            Task.detached(priority: .userInitiated) {
                await Self.handleClient(fd: clientFD, handler: handlerCopy)
            }
        }
    }

    private static func handleClient(fd: Int32, handler: RequestHandler) async {
        defer { close(fd) }

        guard let lineData = UnixSocketIO.readLine(fd: fd, maxBytes: 2 * 1024 * 1024) else {
            return
        }

        let response: AutomationResponse
        do {
            let req = try AutomationConfig.makeDecoder().decode(AutomationRequest.self, from: lineData)
            response = await handler(req)
        } catch {
            response = .failure("无效的 JSON 请求：\(error.localizedDescription)")
        }

        if var payload = try? AutomationConfig.makeEncoder(pretty: false).encode(response) {
            payload.append(0x0A)
            _ = try? UnixSocketIO.writeAll(fd: fd, data: payload)
        }
    }

    fileprivate static func makeSockAddr(path: String) throws -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let utf8 = Array(path.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard utf8.count < maxLen else {
            throw UnixSocketError.socketPathTooLong(path)
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { rawBuf in
            rawBuf.initializeMemory(as: UInt8.self, repeating: 0)
            for (i, byte) in utf8.enumerated() {
                rawBuf[i] = byte
            }
        }
        return addr
    }
}

public enum UnixSocketClient {
    public static func send(
        _ request: AutomationRequest,
        socketPath: String = AutomationConfig.defaultSocketPath(),
        timeoutSeconds: Int = 30
    ) throws -> AutomationResponse {
        var addr = try UnixSocketServer.makeSockAddr(path: socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw UnixSocketError.socketCreateFailed(errno)
        }
        defer { close(fd) }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectResult == 0 else {
            throw UnixSocketError.connectFailed(socketPath, errno)
        }

        var data = try AutomationConfig.makeEncoder(pretty: false).encode(request)
        data.append(0x0A)
        try UnixSocketIO.writeAll(fd: fd, data: data)

        guard let respData = UnixSocketIO.readLine(fd: fd, maxBytes: 8 * 1024 * 1024) else {
            throw UnixSocketError.readFailed
        }

        do {
            return try AutomationConfig.makeDecoder().decode(AutomationResponse.self, from: respData)
        } catch {
            throw UnixSocketError.responseDecodingFailed(error.localizedDescription)
        }
    }
}

private enum UnixSocketIO {
    static func writeAll(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var totalSent = 0
            while totalSent < data.count {
                let n = Darwin.write(fd, base.advanced(by: totalSent), data.count - totalSent)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw UnixSocketError.writeFailed(errno)
                }
                if n == 0 {
                    throw UnixSocketError.writeFailed(EPIPE)
                }
                totalSent += n
            }
        }
    }

    static func readLine(fd: Int32, maxBytes: Int) -> Data? {
        var result = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while result.count < maxBytes {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if n == 0 {
                return result.isEmpty ? nil : result
            }
            if let newlineIdx = chunk[0..<n].firstIndex(of: 0x0A) {
                result.append(contentsOf: chunk[0..<newlineIdx])
                return result
            }
            result.append(contentsOf: chunk[0..<n])
        }
        return result
    }
}
