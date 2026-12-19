import Foundation
import Network

public final class NetworkMonitor: @unchecked Sendable {
    private let monitor: NWPathMonitor
    private let queue = DispatchQueue(label: "com.local.nasdaqticker.networkmonitor")
    private let lock = NSLock()
    private var currentConnected: Bool = true
    private var onChangeHandler: (@Sendable (Bool) -> Void)?

    public init() {
        self.monitor = NWPathMonitor()
    }

    public var isConnected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return currentConnected
    }

    public func start(onChange: @escaping @Sendable (Bool) -> Void) {
        lock.lock()
        onChangeHandler = onChange
        lock.unlock()

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let connected = (path.status == .satisfied)
            self.lock.lock()
            let changed = (self.currentConnected != connected)
            self.currentConnected = connected
            let handler = self.onChangeHandler
            self.lock.unlock()

            if changed {
                handler?(connected)
            }
        }
        monitor.start(queue: queue)
    }

    public func stop() {
        monitor.cancel()
        lock.lock()
        onChangeHandler = nil
        lock.unlock()
    }
}
