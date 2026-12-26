//
//  SMC.swift
//  Temperature Bar
//
//  AppleSMC 用户客户端最小实现，仅读取。
//  结构体与读取协议改写自 Stats（MIT License, © 2019 Serhiy Mytrovtsiy）
//  https://github.com/exelban/stats
//

import Foundation
import IOKit

enum SMCSelector: UInt8 {
    case kernelIndex = 2
    case readBytes = 5
    case readKeyInfo = 9
}

/// 与内核 `SMCParamStruct` 对应的内存布局（沿用 Stats 的定义，已在 Apple Silicon 上验证）
struct SMCKeyData_t {
    typealias SMCBytes_t = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

    struct vers_t {
        var major: CUnsignedChar = 0
        var minor: CUnsignedChar = 0
        var build: CUnsignedChar = 0
        var reserved: CUnsignedChar = 0
        var release: CUnsignedShort = 0
    }

    struct LimitData_t {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    struct keyInfo_t {
        var dataSize: IOByteCount32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    var key: UInt32 = 0
    var vers = vers_t()
    var pLimitData = LimitData_t()
    var keyInfo = keyInfo_t()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                             0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

extension FourCharCode {
    init(fromString str: String) {
        precondition(str.utf8.count == 4)
        self = str.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    func toString() -> String {
        let bytes = [UInt8(self >> 24 & 0xff), UInt8(self >> 16 & 0xff), UInt8(self >> 8 & 0xff), UInt8(self & 0xff)]
        return String(decoding: bytes, as: UTF8.self)
    }
}

public final class SMC {
    public static let shared = SMC()

    private var conn: io_connect_t = 0
    private var lastOpenAttempt: Date?
    /// 连接失败后的重连间隔，避免每次轮询都去 IOServiceOpen
    private let reopenInterval: TimeInterval = 30
    /// keyInfo（类型 + 长度）不会变化，缓存后每次读取只需 1 次 IOKit 调用
    private var keyInfoCache: [UInt32: SMCKeyData_t.keyInfo_t] = [:]

    public init() {
        _ = open()
    }

    deinit {
        close()
    }

    public var isOpen: Bool { conn != 0 }

    public func getValue(_ key: String) -> Double? {
        guard key.utf8.count == 4, ensureOpen(), let raw = readRaw(key) else { return nil }
        return SMCDecoder.decode(type: raw.type, bytes: raw.bytes)
    }

    // MARK: - 连接管理

    private func open() -> Bool {
        lastOpenAttempt = Date()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }

        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return false }
        conn = connection
        return true
    }

    private func close() {
        if conn != 0 {
            IOServiceClose(conn)
            conn = 0
        }
        keyInfoCache.removeAll()
    }

    private func ensureOpen() -> Bool {
        if conn != 0 { return true }
        if let last = lastOpenAttempt, Date().timeIntervalSince(last) < reopenInterval { return false }
        return open()
    }

    // MARK: - 读取

    private func readRaw(_ key: String) -> (type: String, bytes: [UInt8])? {
        let code = FourCharCode(fromString: key)

        let info: SMCKeyData_t.keyInfo_t
        if let cached = keyInfoCache[code] {
            info = cached
        } else {
            var input = SMCKeyData_t()
            input.key = code
            input.data8 = SMCSelector.readKeyInfo.rawValue
            // result != 0（如 132 = kSMCKeyNotFound）表示该机型没有这个键
            guard let output = call(&input), output.result == 0, output.keyInfo.dataSize > 0 else { return nil }
            info = output.keyInfo
            keyInfoCache[code] = info
        }

        var input = SMCKeyData_t()
        input.key = code
        input.keyInfo.dataSize = info.dataSize
        input.data8 = SMCSelector.readBytes.rawValue
        guard let output = call(&input), output.result == 0 else { return nil }

        let size = min(Int(info.dataSize), 32)
        let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(size)) }
        return (info.dataType.toString(), bytes)
    }

    private func call(_ input: inout SMCKeyData_t) -> SMCKeyData_t? {
        var output = SMCKeyData_t()
        let inputSize = MemoryLayout<SMCKeyData_t>.stride
        var outputSize = MemoryLayout<SMCKeyData_t>.stride
        let result = IOConnectCallStructMethod(conn, UInt32(SMCSelector.kernelIndex.rawValue),
                                               &input, inputSize, &output, &outputSize)
        guard result == kIOReturnSuccess else {
            if Self.isConnectionError(result) { close() }
            return nil
        }
        return output
    }

    /// 只有"连接本身失效"类错误才断开重连；单个键读取失败不影响连接
    private static func isConnectionError(_ result: kern_return_t) -> Bool {
        let invalidDestination: kern_return_t = 0x10000003 // MACH_SEND_INVALID_DEST
        return result == kIOReturnNotOpen || result == kIOReturnNoDevice
            || result == kIOReturnNotAttached || result == kIOReturnOffline
            || result == invalidDestination
    }
}

/// 读取 IORegistry 中的电池温度（单位 0.01 °C）。
/// 这是公开的 IOKit 注册表数据，不依赖 SMC 私有键，用作 SMC 不可用时的兜底。
///
/// 不同机型 / 系统版本位置不同，按顺序尝试：
/// 1. `AppleSmartBattery` 顶层 `Temperature`（多数 Intel 与早期 Apple Silicon）
/// 2. `AppleSmartBatteryPack` → `BatteryData` → `Temperature`（较新的 Apple Silicon，实测 Mac17,4）
/// 3. `AppleSmartBattery` → `BatteryData` → `Temperature`
final class SmartBatteryReader {
    private var battery: io_service_t = 0
    private var pack: io_service_t = 0

    init() {
        battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        pack = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBatteryPack"))
    }

    deinit {
        if battery != 0 { IOObjectRelease(battery) }
        if pack != 0 { IOObjectRelease(pack) }
    }

    var externalConnected: Bool? { property(battery, "ExternalConnected") as? Bool }
    var isCharging: Bool? { property(battery, "IsCharging") as? Bool }

    func temperature() -> Double? {
        if let raw = property(battery, "Temperature") as? NSNumber,
           let value = SmartBatteryDecoder.celsius(fromRaw: raw.intValue) {
            return value
        }
        for service in [pack, battery] {
            if let data = property(service, "BatteryData") as? [String: Any],
               let raw = data["Temperature"] as? NSNumber,
               let value = SmartBatteryDecoder.celsius(fromRaw: raw.intValue) {
                return value
            }
        }
        return nil
    }

    private func property(_ service: io_service_t, _ key: String) -> Any? {
        guard service != 0 else { return nil }
        return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
