import Foundation

/// 快照与连续记录共用一套格式。空字段表示未获取，原始温度始终用摄氏度。
public enum SensorCSV {
    public static let header = "timestamp_utc,system_total_w,tb1t_c,tb2t_c,external_connected,is_charging,segment_start\n"

    // 统一四舍五入到毫秒，避免二进制浮点时间在重新导出时被截到上一毫秒。
    private static let timestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    public static func row(_ sample: SensorSample, first: Bool = false) -> String {
        func number(_ value: Double?) -> String { value.map { String($0) } ?? "" }
        func flag(_ value: Bool?) -> String { value.map { $0 ? "1" : "0" } ?? "" }
        let r = sample.reading
        let time = timestamp.string(from: sample.date)
        return [time, number(r.systemWatts), number(r.battery1), number(r.battery2),
                flag(r.externalConnected), flag(r.isCharging), flag(first || sample.startsSegment)]
            .joined(separator: ",") + "\n"
    }

    public static func export(_ samples: [SensorSample], to url: URL) throws {
        var text = header
        for (index, sample) in samples.enumerated() {
            text += row(sample, first: index == 0)
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}

/// 用户主动启动后逐行写入，不依赖菜单打开，也不受内存中 30 分钟窗口限制。
public final class SensorRecorder {
    private let url: URL
    private let handle: FileHandle
    private var first = true

    public init(url: URL) throws {
        self.url = url
        try SensorCSV.export([], to: url)
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    public func isRecording(to destination: URL) -> Bool {
        if destination.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() { return true }
        let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let active = try? url.resourceValues(forKeys: keys).fileResourceIdentifier,
              let target = try? destination.resourceValues(forKeys: keys).fileResourceIdentifier else { return false }
        return active.isEqual(target)
    }

    public func append(_ sample: SensorSample) throws {
        let line = SensorCSV.row(sample, first: first)
        try handle.write(contentsOf: Data(line.utf8))
        first = false
    }

    public func close() throws {
        try handle.close()
    }
}
