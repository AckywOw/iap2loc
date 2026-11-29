import Foundation

enum TransportError: LocalizedError {
    case closed
    case writeFailed(String)
    case readFailed(String)
    case connectFailed(String)

    var errorDescription: String? {
        switch self {
        case .closed: return "连接已关闭"
        case let .writeFailed(reason): return "写入失败：\(reason)"
        case let .readFailed(reason): return "读取失败：\(reason)"
        case let .connectFailed(reason): return "连接失败：\(reason)"
        }
    }
}

/// The private-framework enum values. They are undocumented and version dependent, which is why the
/// settings screen can override all three.
struct VirtualAccessoryOptions {
    /// 0 = virtual connection.
    var connectionType = 0
    /// 5 = generic transport.
    var transportType = 5
    /// 4 = iAP2.
    var protocolType = 4
    /// Wait for the detect sequence to come back before declaring the endpoint usable.
    var probe = true
    var probeTimeout: TimeInterval = 1.2
}

enum VirtualAccessoryError: LocalizedError {
    case unavailable(String)
    case endpointNotReady(String)

    var errorDescription: String? {
        switch self {
        case let .unavailable(reason): return "虚拟配件不可用：\(reason)"
        case let .endpointNotReady(reason): return "虚拟配件端点未就绪：\(reason)"
        }
    }
}

/// Namespace for the CoreAccessories shim: availability, diagnostics and endpoint creation.
enum VirtualAccessory {
    /// Creation and destruction are serialised: a previous endpoint's teardown must never overlap
    /// the next one's creation, or the UUIDs cross over.
    static let queue = DispatchQueue(label: "iap2.virtual-accessory")

    static var isAvailable: Bool { ACCEndpointAvailable() }

    static var loadError: String? { ACCEndpointLoadError() }

    static var diagnostics: String { ACCEndpointDiagnostics() }

    static func makeTransport(options: VirtualAccessoryOptions) throws -> VirtualAccessoryTransport {
        try queue.sync { try VirtualAccessoryTransport(options: options) }
    }
}

/// The socketpair behind a published virtual accessory endpoint, seen as a plain byte stream.
final class VirtualAccessoryTransport: Transport {
    private let endpoint: ACCEndpointRef
    private let endpointUUID: String
    private let lock = NSLock()
    private var closed = false

    let describe: String

    init(options: VirtualAccessoryOptions) throws {
        guard ACCEndpointAvailable() else {
            throw VirtualAccessoryError.unavailable(ACCEndpointLoadError() ?? "CoreAccessories 不可用")
        }

        var error: NSError?
        guard let endpoint = ACCEndpointOpen(options.connectionType,
                                             options.transportType,
                                             options.protocolType,
                                             options.probe,
                                             options.probeTimeout,
                                             &error) else {
            throw VirtualAccessoryError.endpointNotReady(error?.localizedDescription ?? "未知错误")
        }

        self.endpoint = endpoint
        self.endpointUUID = ACCEndpointUUID(endpoint)
        let short = endpointUUID.isEmpty ? "unknown" : String(endpointUUID.prefix(8))
        self.describe = "虚拟配件端点 \(short)"
    }

    func read(maxLength: Int) throws -> Bytes {
        var buffer = Bytes(repeating: 0, count: max(1, maxLength))
        while true {
            if isClosed { throw TransportError.closed }
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Int(ACCEndpointRead(endpoint, base, raw.count))
            }
            if count > 0 { return Array(buffer[0..<count]) }
            if count < 0 { throw TransportError.closed }
            // 0 means "no data in this 100 ms slice": loop and check the closed flag again.
        }
    }

    func write(_ bytes: Bytes) throws {
        guard !bytes.isEmpty else { return }
        let ok = bytes.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return true }
            return ACCEndpointWrite(endpoint, base, raw.count)
        }
        if !ok { throw TransportError.writeFailed("端点写入超时") }
    }

    func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        lock.unlock()

        let handle = endpoint
        VirtualAccessory.queue.sync {
            ACCEndpointClose(handle)
        }
    }

    private var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }
}

/// A TCP byte stream: used by the interop tests and by "connect to a local test server".
final class TcpTransport: Transport {
    private var descriptor: Int32
    private let lock = NSLock()
    private var closed = false

    let describe: String

    init(host: String, port: UInt16, timeout: TimeInterval = 5) throws {
        descriptor = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw TransportError.connectFailed("socket() 失败") }

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else {
            Darwin.close(descriptor)
            throw TransportError.connectFailed("地址无效：\(host)")
        }

        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))

        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.connect(descriptor, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            let reason = String(cString: strerror(errno))
            Darwin.close(descriptor)
            throw TransportError.connectFailed("\(host):\(port) \(reason)")
        }

        describe = "TCP \(host):\(port)"
    }

    func read(maxLength: Int) throws -> Bytes {
        var buffer = Bytes(repeating: 0, count: max(1, maxLength))
        while true {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Int(Darwin.recv(descriptor, base, raw.count, 0))
            }
            if count > 0 { return Array(buffer[0..<count]) }
            if count == 0 { throw TransportError.closed }
            if errno == EINTR { continue }
            if errno == EAGAIN || errno == EWOULDBLOCK { continue }
            throw TransportError.readFailed(String(cString: strerror(errno)))
        }
    }

    func write(_ bytes: Bytes) throws {
        guard !bytes.isEmpty else { return }
        var offset = 0
        while offset < bytes.count {
            let count = bytes.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Int(Darwin.send(descriptor, base.advanced(by: offset), raw.count - offset, 0))
            }
            if count > 0 {
                offset += count
                continue
            }
            if count < 0 && errno == EINTR { continue }
            throw TransportError.writeFailed(String(cString: strerror(errno)))
        }
    }

    func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        lock.unlock()
        shutdown(descriptor, SHUT_RDWR)
        Darwin.close(descriptor)
    }
}
