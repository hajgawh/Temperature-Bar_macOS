import XCTest
@testable import TempBarKit

final class SMCDecoderTests: XCTestCase {
    func testSP78Positive() {
        XCTAssertEqual(SMCDecoder.decode(type: "sp78", bytes: [0x24, 0x80]), 36.5)
    }

    func testSP78IsSigned() {
        // 0xFF80 = -128 → -0.5 °C；旧实现会解析成 255.5
        XCTAssertEqual(SMCDecoder.decode(type: "sp78", bytes: [0xFF, 0x80]), -0.5)
        XCTAssertEqual(SMCDecoder.decode(type: "sp96", bytes: [0xFF, 0xC0]), -1)
    }

    func testUnsignedIntegers() {
        XCTAssertEqual(SMCDecoder.decode(type: "ui8 ", bytes: [200]), 200)
        XCTAssertEqual(SMCDecoder.decode(type: "ui16", bytes: [0x01, 0x02]), 258)
        XCTAssertEqual(SMCDecoder.decode(type: "ui32", bytes: [0, 0, 0x01, 0x00]), 256)
    }

    func testFloatLittleEndian() {
        let bits = Float(36.5).bitPattern
        let bytes = [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24 & 0xff)]
        XCTAssertEqual(SMCDecoder.decode(type: "flt ", bytes: bytes), 36.5)
    }

    func testFPE2() {
        XCTAssertEqual(SMCDecoder.decode(type: "fpe2", bytes: [0x1F, 0x40]), Double((0x1F << 6) + (0x40 >> 2)))
    }

    func testInvalidInput() {
        XCTAssertNil(SMCDecoder.decode(type: "sp78", bytes: [0x24]))
        XCTAssertNil(SMCDecoder.decode(type: "zzzz", bytes: [0x24, 0x80]))
        XCTAssertNil(SMCDecoder.decode(type: "flt ", bytes: [0, 0, 0xC0, 0x7F])) // NaN
    }

    func testSmartBatteryDecoder() {
        XCTAssertEqual(SmartBatteryDecoder.celsius(fromRaw: 3071), 30.71)
        XCTAssertNil(SmartBatteryDecoder.celsius(fromRaw: 0))
        XCTAssertNil(SmartBatteryDecoder.celsius(fromRaw: 50000))
    }
}

final class TemperatureScaleTests: XCTestCase {
    let scale = TemperatureScale.default

    func testRawLevelBoundaries() {
        XCTAssertEqual(scale.rawLevel(for: 29.99), .cool)
        XCTAssertEqual(scale.rawLevel(for: 30), .normal)
        XCTAssertEqual(scale.rawLevel(for: 36.99), .normal)
        XCTAssertEqual(scale.rawLevel(for: 37), .warm)
        XCTAssertEqual(scale.rawLevel(for: 38.99), .warm)
        XCTAssertEqual(scale.rawLevel(for: 39), .hot)
        XCTAssertEqual(scale.rawLevel(for: 39.99), .hot)
        XCTAssertEqual(scale.rawLevel(for: 40), .critical)
        XCTAssertEqual(scale.rawLevel(for: 55), .critical)
    }

    func testRisingIsImmediate() {
        XCTAssertEqual(scale.level(for: 40.0, previous: .hot), .critical)
        XCTAssertEqual(scale.level(for: 37.0, previous: .normal), .warm)
    }

    func testHysteresisHoldsLevelNearBoundary() {
        // 在 40 附近抖动时保持爆表档，不再红紫来回切
        XCTAssertEqual(scale.level(for: 39.9, previous: .critical), .critical)
        XCTAssertEqual(scale.level(for: 39.75, previous: .critical), .critical)
        XCTAssertEqual(scale.level(for: 36.8, previous: .warm), .warm)
    }

    func testHysteresisReleasesBelowMargin() {
        XCTAssertEqual(scale.level(for: 39.6, previous: .critical), .hot)
        XCTAssertEqual(scale.level(for: 36.6, previous: .warm), .normal)
        // 大幅降温时直接落到正确档位，而不是一次只降一档
        XCTAssertEqual(scale.level(for: 33, previous: .critical), .normal)
        // 从爆表降到 36.8：仍在 37 的迟滞余量内，停在 warm；再低一点才回到 normal
        XCTAssertEqual(scale.level(for: 36.8, previous: .critical), .warm)
        XCTAssertEqual(scale.level(for: 36.6, previous: .critical), .normal)
    }

    func testFraction() {
        XCTAssertEqual(scale.fraction(for: 25, level: .cool), 0.10)
        XCTAssertEqual(scale.fraction(for: 30.5, level: .normal), 0.10)
        XCTAssertEqual(scale.fraction(for: 35, level: .normal), 0.5, accuracy: 1e-9)
        XCTAssertEqual(scale.fraction(for: 39.95, level: .hot), 0.99, accuracy: 1e-9)
        // 迟滞保持爆表时仍占满
        XCTAssertEqual(scale.fraction(for: 39.8, level: .critical), 1)
    }

    func testValidity() {
        XCTAssertTrue(scale.isValid)
        XCTAssertFalse(TemperatureScale(barMin: 30, warm: 39, hot: 38, critical: 40).isValid)
    }

    func testPlausibility() {
        XCTAssertTrue(TemperatureScale.isPlausible(36.8))
        XCTAssertTrue(TemperatureScale.isPlausible(-5))
        XCTAssertFalse(TemperatureScale.isPlausible(0))
        XCTAssertFalse(TemperatureScale.isPlausible(255.5))
        XCTAssertFalse(TemperatureScale.isPlausible(.nan))
    }

    func testCodableRoundTrip() throws {
        let custom = TemperatureScale(barMin: 28, warm: 35, hot: 38.5, critical: 42)
        let decoded = try JSONDecoder().decode(TemperatureScale.self, from: JSONEncoder().encode(custom))
        XCTAssertEqual(decoded, custom)
    }
}

final class TemperatureSmootherTests: XCTestCase {
    func testFirstSamplePassesThrough() {
        var s = TemperatureSmoother()
        XCTAssertEqual(s.add(36, interval: 2), 36)
    }

    func testMovesTowardSample() throws {
        var s = TemperatureSmoother(timeConstant: 6)
        s.add(36, interval: 2)
        let v = try XCTUnwrap(s.add(37, interval: 2))
        XCTAssertGreaterThan(v, 36)
        XCTAssertLessThan(v, 37)
    }

    func testNilResets() {
        var s = TemperatureSmoother()
        s.add(36, interval: 2)
        XCTAssertNil(s.add(nil, interval: 2))
        XCTAssertEqual(s.add(38, interval: 2), 38)
    }

    func testLargeJumpSnaps() {
        var s = TemperatureSmoother(snapThreshold: 3)
        s.add(30, interval: 2)
        XCTAssertEqual(s.add(36, interval: 2), 36)
    }
}

final class TemperatureHistoryTests: XCTestCase {
    func testPrunesOutsideWindow() {
        var h = TemperatureHistory(window: 60)
        let t0 = Date(timeIntervalSince1970: 1_000)
        h.append(30, at: t0)
        h.append(31, at: t0.addingTimeInterval(30))
        h.append(32, at: t0.addingTimeInterval(90))
        XCTAssertEqual(h.samples.map(\.value), [31, 32])
        XCTAssertEqual(h.range, 31...32)
    }

    func testSkipsInvalidValues() {
        var h = TemperatureHistory()
        h.append(nil)
        h.append(0)
        h.append(36.5)
        XCTAssertEqual(h.samples.count, 1)
    }

    func testPruneEverything() {
        var h = TemperatureHistory(window: 10)
        let t0 = Date(timeIntervalSince1970: 1_000)
        h.append(30, at: t0)
        h.prune(now: t0.addingTimeInterval(100))
        XCTAssertTrue(h.samples.isEmpty)
        XCTAssertNil(h.range)
    }
}

final class ReadingTests: XCTestCase {
    func testMaxAndSingleSources() {
        let r = BatteryMonitor.Reading(battery1: 35, battery2: 36.5, pack: 34)
        XCTAssertEqual(r.value(for: .battery1), 35)
        XCTAssertEqual(r.value(for: .battery2), 36.5)
        XCTAssertEqual(r.value(for: .max), 36.5)
        XCTAssertFalse(r.isUsingFallback(for: .max))
    }

    func testFallbackToRegistry() {
        let r = BatteryMonitor.Reading(battery1: 35, battery2: nil, pack: 34)
        XCTAssertEqual(r.value(for: .battery2), 34)
        XCTAssertTrue(r.isUsingFallback(for: .battery2))
        XCTAssertFalse(r.isAvailable(.battery2))
        XCTAssertTrue(r.isAvailable(.max))
    }

    func testNothingAvailable() {
        let r = BatteryMonitor.Reading()
        XCTAssertNil(r.value(for: .max))
        XCTAssertFalse(r.isUsingFallback(for: .max))
    }
}

final class TemperatureUnitTests: XCTestCase {
    func testConversion() {
        XCTAssertEqual(TemperatureUnit.fahrenheit.convert(fromCelsius: 40), 104)
        XCTAssertEqual(TemperatureUnit.celsius.convert(fromCelsius: 36.8), 36.8)
    }

    func testFormatting() {
        XCTAssertEqual(TemperatureUnit.celsius.format(36.84), "36.8 °C")
        XCTAssertEqual(TemperatureUnit.fahrenheit.compactFormat(40), "104.0°")
    }
}
