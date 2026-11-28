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

enum SMCDataType: String {
    case UI8 = "ui8 "
    case UI16 = "ui16"
    case UI32 = "ui32"
    case SP1E = "sp1e"
    case SP3C = "sp3c"
    case SP4B = "sp4b"
    case SP5A = "sp5a"
    case SP69 = "sp69"
    case SP78 = "sp78"
    case SP87 = "sp87"
    case SP96 = "sp96"
    case SPA5 = "spa5"
    case SPB4 = "spb4"
    case SPF0 = "spf0"
    case FLT = "flt "
    case FPE2 = "fpe2"
}

enum SMCKeys: UInt8 {
    case kernelIndex = 2
    case readBytes = 5
    case readIndex = 8
    case readKeyInfo = 9
}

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

struct SMCVal_t {
    var key: String
    var dataSize: UInt32 = 0
    var dataType: String = ""
    var bytes: [UInt8] = Array(repeating: 0, count: 32)

    init(_ key: String) {
        self.key = key
    }
}

extension FourCharCode {
    init(fromString str: String) {
        precondition(str.count == 4)
        self = str.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    func toString() -> String {
        String(UnicodeScalar(self >> 24 & 0xff)!) +
        String(UnicodeScalar(self >> 16 & 0xff)!) +
        String(UnicodeScalar(self >> 8 & 0xff)!) +
        String(UnicodeScalar(self & 0xff)!)
    }
}

extension UInt16 {
    init(bytes: (UInt8, UInt8)) {
        self = UInt16(bytes.0) << 8 | UInt16(bytes.1)
    }
}

extension UInt32 {
    init(bytes: (UInt8, UInt8, UInt8, UInt8)) {
        self = UInt32(bytes.0) << 24 | UInt32(bytes.1) << 16 | UInt32(bytes.2) << 8 | UInt32(bytes.3)
    }
}

extension Int {
    init(fromFPE2 bytes: (UInt8, UInt8)) {
        self = (Int(bytes.0) << 6) + (Int(bytes.1) >> 2)
    }
}

extension Float {
    init?(bytes: [UInt8]) {
        self = bytes.withUnsafeBytes { $0.load(fromByteOffset: 0, as: Self.self) }
    }
}

public final class SMC {
    public static let shared = SMC()
    private var conn: io_connect_t = 0
    private let opened: Bool

    public init() {
        var result: kern_return_t
        var iterator: io_iterator_t = 0

        let matchingDictionary: CFMutableDictionary = IOServiceMatching("AppleSMC")
        result = IOServiceGetMatchingServices(kIOMainPortDefault, matchingDictionary, &iterator)
        guard result == kIOReturnSuccess else {
            opened = false
            return
        }

        let device = IOIteratorNext(iterator)
        IOObjectRelease(iterator)
        guard device != 0 else {
            opened = false
            return
        }

        result = IOServiceOpen(device, mach_task_self_, 0, &conn)
        IOObjectRelease(device)
        opened = result == kIOReturnSuccess
    }

    deinit {
        if opened {
            IOServiceClose(conn)
        }
    }

    public func getValue(_ key: String) -> Double? {
        guard opened else { return nil }
        var val = SMCVal_t(key)

        let result = read(&val)
        guard result == kIOReturnSuccess else { return nil }

        guard val.dataSize > 0 else { return nil }
        if val.bytes.first(where: { $0 != 0 }) == nil {
            return nil
        }

        switch val.dataType {
        case SMCDataType.UI8.rawValue:
            return Double(val.bytes[0])
        case SMCDataType.UI16.rawValue:
            return Double(UInt16(bytes: (val.bytes[0], val.bytes[1])))
        case SMCDataType.UI32.rawValue:
            return Double(UInt32(bytes: (val.bytes[0], val.bytes[1], val.bytes[2], val.bytes[3])))
        case SMCDataType.SP1E.rawValue:
            return Double(UInt16(val.bytes[0]) * 256 + UInt16(val.bytes[1])) / 16384
        case SMCDataType.SP3C.rawValue:
            return Double(UInt16(val.bytes[0]) * 256 + UInt16(val.bytes[1])) / 4096
        case SMCDataType.SP4B.rawValue:
            return Double(UInt16(val.bytes[0]) * 256 + UInt16(val.bytes[1])) / 2048
        case SMCDataType.SP5A.rawValue:
            return Double(UInt16(val.bytes[0]) * 256 + UInt16(val.bytes[1])) / 1024
        case SMCDataType.SP69.rawValue:
            return Double(UInt16(val.bytes[0]) * 256 + UInt16(val.bytes[1])) / 512
        case SMCDataType.SP78.rawValue:
            let intValue = Double(Int(val.bytes[0]) * 256 + Int(val.bytes[1]))
            return intValue / 256
        case SMCDataType.SP87.rawValue:
            let intValue = Double(Int(val.bytes[0]) * 256 + Int(val.bytes[1]))
            return intValue / 128
        case SMCDataType.SP96.rawValue:
            let intValue = Double(Int(val.bytes[0]) * 256 + Int(val.bytes[1]))
            return intValue / 64
        case SMCDataType.SPA5.rawValue:
            return Double(UInt16(val.bytes[0]) * 256 + UInt16(val.bytes[1])) / 32
        case SMCDataType.SPB4.rawValue:
            let intValue = Double(Int(val.bytes[0]) * 256 + Int(val.bytes[1]))
            return intValue / 16
        case SMCDataType.SPF0.rawValue:
            return Double(Int(val.bytes[0]) * 256 + Int(val.bytes[1]))
        case SMCDataType.FLT.rawValue:
            let value = Float(bytes: val.bytes)
            return value.map { Double($0) }
        case SMCDataType.FPE2.rawValue:
            return Double(Int(fromFPE2: (val.bytes[0], val.bytes[1])))
        default:
            return nil
        }
    }

    public func getAllKeys() -> [String] {
        var list: [String] = []
        guard opened, let keysNum = getValue("#KEY") else { return list }

        var input = SMCKeyData_t()
        var output = SMCKeyData_t()

        for i in 0..<Int(keysNum) {
            input = SMCKeyData_t()
            output = SMCKeyData_t()
            input.data8 = SMCKeys.readIndex.rawValue
            input.data32 = UInt32(i)

            if call(SMCKeys.kernelIndex.rawValue, input: &input, output: &output) == kIOReturnSuccess {
                list.append(output.key.toString())
            }
        }
        return list
    }

    private func read(_ value: UnsafeMutablePointer<SMCVal_t>) -> kern_return_t {
        var input = SMCKeyData_t()
        var output = SMCKeyData_t()

        input.key = FourCharCode(fromString: value.pointee.key)
        input.data8 = SMCKeys.readKeyInfo.rawValue

        var result = call(SMCKeys.kernelIndex.rawValue, input: &input, output: &output)
        if result != kIOReturnSuccess {
            return result
        }

        value.pointee.dataSize = UInt32(output.keyInfo.dataSize)
        value.pointee.dataType = output.keyInfo.dataType.toString()
        input.keyInfo.dataSize = output.keyInfo.dataSize
        input.data8 = SMCKeys.readBytes.rawValue

        result = call(SMCKeys.kernelIndex.rawValue, input: &input, output: &output)
        if result != kIOReturnSuccess {
            return result
        }

        memcpy(&value.pointee.bytes, &output.bytes, min(Int(value.pointee.dataSize), value.pointee.bytes.count))
        return kIOReturnSuccess
    }

    private func call(_ index: UInt8, input: inout SMCKeyData_t, output: inout SMCKeyData_t) -> kern_return_t {
        let inputSize = MemoryLayout<SMCKeyData_t>.stride
        var outputSize = MemoryLayout<SMCKeyData_t>.stride
        return IOConnectCallStructMethod(conn, UInt32(index), &input, inputSize, &output, &outputSize)
    }
}
