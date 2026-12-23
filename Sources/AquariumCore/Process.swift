import Foundation

/// Bir sürecin kimliği. PID tekrar kullanılabildiği için başlangıç zamanı da kimliğin parçası.
public struct ProcessID: Hashable, Sendable {
    public let pid: Int32
    public let startTime: UInt64
    public init(pid: Int32, startTime: UInt64) {
        self.pid = pid
        self.startTime = startTime
    }
}

public struct ProcessSample: Equatable, Sendable {
    public var id: ProcessID
    public var name: String
    /// Aynı uygulamaya ait süreçler aynı grupta; grup sürü olur, rengi de grup belirler.
    public var group: String
    /// Tek çekirdeğin yüzdesi, 100'ü geçebilir.
    public var cpu: Double
    public var memory: UInt64

    public init(id: ProcessID, name: String, group: String? = nil, cpu: Double, memory: UInt64) {
        self.id = id
        self.name = name
        self.group = group ?? name
        self.cpu = cpu
        self.memory = memory
    }
}

public enum MemoryPressure: Int, Comparable, Sendable {
    case normal, warning, critical
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public struct Snapshot: Sendable {
    public var processes: [ProcessSample]
    /// Bütün makinenin CPU kullanımı, 0...1.
    public var totalCPU: Double
    public var usedMemory: UInt64
    public var totalMemory: UInt64
    public var swapUsed: UInt64
    public var pressure: MemoryPressure
    public init(processes: [ProcessSample], totalCPU: Double, usedMemory: UInt64, totalMemory: UInt64 = 0,
                swapUsed: UInt64 = 0, pressure: MemoryPressure = .normal) {
        self.processes = processes
        self.totalCPU = totalCPU
        self.usedMemory = usedMemory
        self.totalMemory = totalMemory
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
}

public protocol ProcessSource: AnyObject {
    func sample() -> Snapshot
}
