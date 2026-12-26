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

final class SensorHistoryTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_000)
    private var history = SensorHistory()

    private func append(_ t: Double, watts: Double? = 12, connected: Bool? = true, charging: Bool? = false) {
        let reading = BatteryMonitor.Reading(battery1: 32, battery2: 35, pack: 33,
                                             systemWatts: watts, externalConnected: connected, isCharging: charging)
        history.append(reading, at: origin.addingTimeInterval(t), pollInterval: 2)
    }

    func testWindowIncludesBoundaryAndExpiresWithoutNewReadings() {
        append(0)
        append(2)
        append(1802)
        XCTAssertEqual(history.samples.map(\.date), [2, 1802].map { origin.addingTimeInterval($0) })
        history.prune(now: origin.addingTimeInterval(3603))
        XCTAssertTrue(history.samples.isEmpty)
    }

    func testSourceSelectionReusesSameSamplesAndPreservesPowerState() {
        append(0, watts: 9, connected: false)
        append(2, watts: 17)
        append(4, watts: 21, charging: true)
        let readings = history.samples.map(\.reading)
        XCTAssertEqual(readings.map(\.externalConnected), [false, true, true])
        XCTAssertEqual(readings.map(\.isCharging), [false, false, true])
        XCTAssertEqual(readings.map(\.systemWatts), [9, 17, 21])
        XCTAssertEqual(readings.map { $0.value(for: .battery1) }, [32, 32, 32])
        XCTAssertEqual(readings.map { $0.value(for: .battery2) }, [35, 35, 35])
        XCTAssertEqual(readings.map { $0.value(for: .max) }, [35, 35, 35])
    }

    func testPartialSamplePreservesMissingSensorsAndChargeState() {
        let r = BatteryMonitor.Reading(pack: 36, systemWatts: 10)
        history.append(r, at: origin, pollInterval: 2)
        let sample = history.samples.first?.reading
        XCTAssertNil(sample?.battery1)
        XCTAssertNil(sample?.battery2)
        XCTAssertNil(sample?.isCharging)
        XCTAssertNil(sample?.externalConnected)
        XCTAssertEqual(sample?.value(for: .max), 36)
        XCTAssertEqual(sample?.systemWatts, 10)
    }

    func testInvalidPowerDoesNotBecomeZeroOrBreakTemperature() {
        for (index, power) in [0.0, -1, .nan, .infinity, 10].enumerated() {
            append(Double(index) * 2, watts: power)
        }
        let power = SensorPoint.series(history.samples) { $0.systemWatts }
        let temp = SensorPoint.series(history.samples) { $0.battery1 }
        XCTAssertEqual(power.map(\.value), [0, 10])
        XCTAssertNotEqual(power.first?.segment, power.last?.segment)
        XCTAssertEqual(temp.count, 5)
        XCTAssertEqual(temp.first?.segment, temp.last?.segment)
    }

    func testNoInterpolationAcrossSleepOrMissingPolls() {
        append(0)
        append(2.5)
        history.interrupt()
        append(4)
        append(24)
        XCTAssertEqual(history.samples.map(\.startsSegment), [true, false, true, true])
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

final class HistoryAxesTests: XCTestCase {
    func testWattsUseIndependentScaleForBothUnits() {
        for unit in TemperatureUnit.allCases {
            let values = [27.6, 28.8, 40.5].map { unit.convert(fromCelsius: $0) }
            let axes = HistoryAxes(temperatures: values, maxWatts: 37.08)
            XCTAssertTrue(values.allSatisfy { axes.domain.contains($0) })
            XCTAssertEqual(axes.wattTicks, [0, 10, 20, 30, 40])
            XCTAssertEqual(axes.position(watts: 0), axes.domain.lowerBound)
            XCTAssertEqual(axes.position(watts: 40), axes.domain.upperBound)
            XCTAssertEqual(axes.position(watts: 20), (axes.domain.lowerBound + axes.domain.upperBound) / 2)
        }
    }

    func testMissingTemperatureOrZeroPowerHasFiniteScale() {
        let axes = HistoryAxes(temperatures: [], maxWatts: 0)
        XCTAssertTrue(axes.temperatureTicks.allSatisfy { $0.isFinite })
        XCTAssertTrue(axes.position(watts: 0).isFinite)
        XCTAssertGreaterThan(axes.wattTicks.last ?? 0, 0)
    }

    func testPowerSpikeDoesNotMoveTemperaturesOrForceCriticalLine() {
        let temps = [29.4, 30.2, 31.1]
        let low = HistoryAxes(temperatures: temps, maxWatts: 8)
        let high = HistoryAxes(temperatures: temps, maxWatts: 55)
        XCTAssertEqual(low.domain, high.domain)
        XCTAssertEqual(low.temperatureTicks, high.temperatureTicks)
        XCTAssertNotEqual(low.wattTicks, high.wattTicks)
        XCTAssertFalse(low.domain.contains(40))
        let hotter = HistoryAxes(temperatures: temps + [42.2], maxWatts: 8)
        XCTAssertEqual(hotter.wattTicks, low.wattTicks)
        XCTAssertTrue(hotter.domain.contains(42.2))
    }
}

final class SensorCSVTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000.125)

    func testSnapshotUsesRawTemperaturesAndEmptyFields() throws {
        var history = SensorHistory()
        history.append(.init(battery1: 31, battery2: 29), at: origin, pollInterval: 2)
        history.append(.init(battery2: 28.75, pack: 30, externalConnected: true, isCharging: false),
                       at: origin.addingTimeInterval(2), pollInterval: 2)
        history.prune(now: origin.addingTimeInterval(1801))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try SensorCSV.export(history.samples, to: url)
        let data = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(data, SensorCSV.header + "2027-01-15T08:00:02.125Z,,,28.75,1,0,1\n")
    }

    func testTimestampsRoundTripAtMillisecondPrecision() throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let time = "2026-12-16T11:07:44.800Z"
        var history = SensorHistory()
        history.append(.init(), at: try XCTUnwrap(formatter.date(from: time)), pollInterval: 2)
        XCTAssertTrue(SensorCSV.row(try XCTUnwrap(history.samples.first)).hasPrefix(time + ","))
    }

    func testContinuousRecordingSurvivesRollingWindowAndMarksGaps() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let recorder = try SensorRecorder(url: url)
        XCTAssertTrue(recorder.isRecording(to: url))
        XCTAssertFalse(recorder.isRecording(to: url.appendingPathExtension("other")))
        let alias = url.appendingPathExtension("link")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url)
        defer { try? FileManager.default.removeItem(at: alias) }
        XCTAssertTrue(recorder.isRecording(to: alias))
        var history = SensorHistory()
        let r = BatteryMonitor.Reading(battery1: 32.5, battery2: 29, systemWatts: 17.25,
                                       externalConnected: true, isCharging: true)
        for t in [0.0, 2.0, 1804.0] {
            history.append(r, at: origin.addingTimeInterval(t), pollInterval: 2)
            try recorder.append(XCTUnwrap(history.samples.last))
        }
        try recorder.close()
        XCTAssertEqual(history.samples.count, 1)
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 4)
        XCTAssertTrue(lines[1].hasSuffix(",17.25,32.5,29.0,1,1,1"))
        XCTAssertTrue(lines[2].hasSuffix(",1,1,0"))
        XCTAssertTrue(lines[3].hasSuffix(",1,1,1"))
        XCTAssertThrowsError(try recorder.append(XCTUnwrap(history.samples.last)))
    }

    func testRecordingRejectsUnwritableDestination() {
        XCTAssertThrowsError(try SensorRecorder(url: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("test.csv")))
    }
}
