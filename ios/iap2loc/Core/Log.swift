import Foundation

/// One console line. The id is monotonic, so the UI can ask for "everything after 42".
struct LogLine: Identifiable, Equatable {
    let id: Int
    let time: Date
    let level: String
    let text: String

    var timeText: String { Log.format(time) }

    /// "12:00:00.123 info  message", the same layout the desktop console prints.
    var line: String {
        let padded = level.padding(toLength: 5, withPad: " ", startingAt: 0)
        return "\(timeText) \(padded) \(text)"
    }
}

/// The same levels and messages as the desktop build, so logs from both read alike.
enum Log {
    private static let lock = NSLock()
    /// A Calendar is a value type and safe to read from every thread, unlike DateFormatter.
    private static let clock: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        return calendar
    }()

    private static var nextId = 0
    private static var buffer: [LogLine] = []
    private static var listeners: [UUID: (LogLine) -> Void] = [:]
    private static let capacity = 1200

    /// Protocol tracing, off unless the user asks for it in settings.
    static var verbose = false

    static func format(_ date: Date) -> String {
        let parts = clock.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        return String(format: "%02d:%02d:%02d.%03d",
                      parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0,
                      (parts.nanosecond ?? 0) / 1_000_000)
    }

    static func info(_ message: String) { write("info", message) }
    static func step(_ message: String) { write("step", message) }
    static func warn(_ message: String) { write("warn", message) }
    static func error(_ message: String) { write("error", message) }
    static func ok(_ message: String) { write("ok", message) }

    static func trace(_ message: String) {
        guard verbose else { return }
        write("trace", message)
    }

    private static func write(_ level: String, _ message: String) {
        let now = Date()
        var snapshot: [(LogLine) -> Void] = []

        lock.lock()
        nextId += 1
        let line = LogLine(id: nextId, time: now, level: level, text: message)
        buffer.append(line)
        if buffer.count > capacity {
            buffer.removeFirst(buffer.count - capacity)
        }
        snapshot = Array(listeners.values)
        lock.unlock()

        print(line.line)
        for listener in snapshot {
            // A broken handler must never take the engine down.
            listener(line)
        }
    }

    /// Registers a listener and returns its token, for `removeListener`.
    @discardableResult
    static func addListener(_ listener: @escaping (LogLine) -> Void) -> UUID {
        let token = UUID()
        lock.lock()
        listeners[token] = listener
        lock.unlock()
        return token
    }

    static func removeListener(_ token: UUID) {
        lock.lock()
        listeners.removeValue(forKey: token)
        lock.unlock()
    }

    static func since(_ id: Int) -> [LogLine] {
        lock.lock()
        defer { lock.unlock() }
        if buffer.isEmpty { return [] }
        return buffer.filter { $0.id > id }
    }

    static func snapshot() -> [LogLine] {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }

    /// Plain-text copy of the buffered log, for "share logs".
    static func exportText() -> String {
        snapshot().map(\.line).joined(separator: "\n")
    }

    static func clear() {
        lock.lock()
        buffer.removeAll()
        lock.unlock()
    }
}

/// A multicast callback list: the Swift counterpart of a C# event.
final class Event<T> {
    private let lock = NSLock()
    private var handlers: [UUID: (T) -> Void] = [:]

    @discardableResult
    func add(_ handler: @escaping (T) -> Void) -> UUID {
        let token = UUID()
        lock.lock()
        handlers[token] = handler
        lock.unlock()
        return token
    }

    func remove(_ token: UUID?) {
        guard let token else { return }
        lock.lock()
        handlers.removeValue(forKey: token)
        lock.unlock()
    }

    func raise(_ value: T) {
        lock.lock()
        let snapshot = Array(handlers.values)
        lock.unlock()
        for handler in snapshot { handler(value) }
    }
}

/// Monotonic milliseconds: the counterpart of Environment.TickCount64 / System.nanoTime.
enum Monotonic {
    static func millis() -> Int64 {
        var info = mach_timebase_info_data_t()
        if info.denom == 0 {
            mach_timebase_info(&info)
        }
        let ticks = mach_absolute_time()
        let nanos = Double(ticks) * Double(info.numer) / Double(info.denom)
        return Int64(nanos / 1_000_000)
    }

    static func seconds() -> Double { Double(millis()) / 1000.0 }
}
