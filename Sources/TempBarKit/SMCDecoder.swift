import Foundation

/// SMC 原始字节 → 数值。纯函数，便于单元测试。
///
/// 命名约定：`spXY` 为**有符号**定点数（X 位整数含符号位、Y 位小数，十六进制），
/// `fpXY` 为无符号定点数，`uiNN` 为大端无符号整数，`flt ` 为本机字节序（小端）单精度浮点。
public enum SMCDecoder {
    /// 有符号定点类型 → 除数（2^小数位数）
    static let signedFixedPointDivisors: [String: Double] = [
        "sp1e": 16384, "sp3c": 4096, "sp4b": 2048, "sp5a": 1024, "sp69": 512,
        "sp78": 256, "sp87": 128, "sp96": 64, "spa5": 32, "spb4": 16, "spf0": 1,
    ]

    public static func decode(type: String, bytes: [UInt8]) -> Double? {
        if let divisor = signedFixedPointDivisors[type] {
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
            return Double(raw) / divisor
        }

        switch type {
        case "ui8 ":
            guard bytes.count >= 1 else { return nil }
            return Double(bytes[0])
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            return Double(UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
        case "fpe2":
            guard bytes.count >= 2 else { return nil }
            return Double((Int(bytes[0]) << 6) + (Int(bytes[1]) >> 2))
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            let value = Float(bitPattern: bits)
            return value.isFinite ? Double(value) : nil
        default:
            return nil
        }
    }
}

/// IORegistry `AppleSmartBattery` 的 `Temperature` 属性解码（单位 0.01 °C）
public enum SmartBatteryDecoder {
    public static func celsius(fromRaw raw: Int) -> Double? {
        let value = Double(raw) / 100
        return TemperatureScale.isPlausible(value) ? value : nil
    }
}
