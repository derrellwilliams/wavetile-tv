#if os(iOS)
import Foundation
import Darwin

/// Add a timed-text track to a temporary APFS clone. The original file is
/// never opened for writing. Video, audio and HDR samples stay byte-for-byte
/// at their original offsets. Unsupported containers fall back to the overlay.
public enum CaptionMovie {
    enum Failure: Error { case unsupported }
    private static let limit = 32 * 1024 * 1024

    // A terminated process may leave a clone behind. Run once, before this
    // process has created any copies, even if several players start together.
    private static let cleanup: Void = {
        let manager = FileManager.default
        let files = try? manager.contentsOfDirectory(at: manager.temporaryDirectory, includingPropertiesForKeys: nil)
        for file in files ?? [] where file.lastPathComponent.wholeMatch(of: /wt-captions-[A-F0-9-]{36}\.mp4/) != nil {
            try? manager.removeItem(at: file)
        }
    }()

    @concurrent public static func prepare(_ url: URL, cues: [Cue], offset: Double, size: Double) async throws -> URL {
        _ = cleanup
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("wt-captions-" + UUID().uuidString + ".mp4")
        guard clonefile(url.path, copy.path, 0) == 0 else { throw Failure.unsupported }
        do {
            let file = try FileHandle(forUpdating: copy)
            defer { try? file.close() }
            try append(to: file, cues: cues, offset: offset, size: size)
            try Task.checkCancellation()
            return copy
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
    }

    static func append(to file: FileHandle, cues: [Cue], offset: Double, size: Double) throws {
        let length = try file.seekToEnd()
        var pos: UInt64 = 0
        var movie: (UInt64, Data)?
        var boxes = 0
        while pos < length {
            try Task.checkCancellation()
            try file.seek(toOffset: pos)
            guard boxes < 10000, let header = try file.read(upToCount: 16), header.count >= 8 else { throw Failure.unsupported }
            boxes += 1
            var count = UInt64(header.word(0))
            if count == 1 {
                guard header.count == 16 else { throw Failure.unsupported }
                count = UInt64(header.word(8)) << 32 | UInt64(header.word(12))
                guard count >= 16 else { throw Failure.unsupported }
            }
            guard count >= 8, count <= length - pos else { throw Failure.unsupported }
            if header[4..<8] == Data("moov".utf8) {
                guard movie == nil, count <= limit, header.word(0) != 1 else { throw Failure.unsupported }
                try file.seek(toOffset: pos)
                guard let data = try file.read(upToCount: Int(count)), data.count == count else { throw Failure.unsupported }
                movie = (pos, data)
            }
            pos += count
        }
        guard let (position, movieData) = movie else { throw Failure.unsupported }
        var body = Data(movieData.dropFirst(8))
        var cursor = 0
        var scale: UInt32 = 0
        var nextID = 0
        while cursor < body.count {
            guard cursor + 8 <= body.count else { throw Failure.unsupported }
            let count = Int(body.word(cursor))
            guard count >= 8, count <= body.count - cursor else { throw Failure.unsupported }
            if body[(cursor + 4)..<(cursor + 8)] == Data("mvhd".utf8) {
                guard count >= 108, body[cursor + 8] <= 1 else { throw Failure.unsupported }
                scale = body.word(cursor + (body[cursor + 8] == 1 ? 28 : 20))
                nextID = cursor + count - 4
            }
            cursor += count
        }
        guard scale > 0, nextID > 0 else { throw Failure.unsupported }
        let id = body.word(nextID)
        guard id > 0, id < UInt32.max else { throw Failure.unsupported }
        body.replaceSubrange(nextID..<(nextID + 4), with: bytes(id + 1))
        let samples = try timeline(cues, offset: offset)
        var payload = Data(), timing = Data(), sizes = Data()
        var total: UInt64 = 0
        for (duration, text) in samples {
            let value = Data(text.utf8)
            guard value.count <= 65535, payload.count < limit else { throw Failure.unsupported }
            total += UInt64(duration)
            payload += bytes(UInt16(value.count)) + value
            timing += words(1, duration)
            sizes += bytes(UInt32(value.count + 2))
        }
        let duration = total * UInt64(scale) / 1000
        guard duration <= UInt32.max else { throw Failure.unsupported }
        let matrix = words(65536, 0, 0, 0, 65536, 0, 0, 0, 1073741824)
        let tkhd = box("tkhd", words(3, 0, 0, id, 0, UInt32(duration), 0, 0, 0, 0) + matrix + words(0, 0))
        let mdhd = box("mdhd", words(0, 0, 0, 1000, UInt32(total), 0x55c40000))
        let hdlr = box("hdlr", words(0, 0) + Data("sbtl".utf8) + words(0, 0, 0) + Data("Wavetile Captions\0".utf8))
        let dinf = box("dinf", box("dref", words(0, 1) + box("url ", words(1))))
        let font = box("ftab", Data([0, 1, 0, 1, 5]) + Data("Arial".utf8))
        let fontSize = UInt8(18 * min(2, max(0.5, size.isFinite ? size : 1)))
        var style = words(0, 1, 0) + Data([1, 255]) + words(0, 0, 0, 0)
        style += Data([0, 1, 0, fontSize, 239, 224, 199, 255])
        let stsd = box("stsd", words(0, 1) + box("tx3g", style + font))
        let n = UInt32(samples.count)
        var tables = stsd + box("stts", words(0, n) + timing)
        tables += box("stsc", words(0, 1, 1, n, 1))
        tables += box("stsz", words(0, 0, n) + sizes)
        tables += box("co64", words(0, 1) + bytes(length + 8))
        let minf = box("minf", box("nmhd", words(0)) + dinf + box("stbl", tables))
        body += box("trak", tkhd + box("mdia", mdhd + hdlr + minf))
        try file.seek(toOffset: position + 4)
        try file.write(contentsOf: Data("free".utf8))
        try file.seekToEnd()
        try file.write(contentsOf: box("mdat", payload))
        try file.write(contentsOf: box("moov", body))
    }

    static func timeline(_ cues: [Cue], offset: Double) throws -> [(UInt32, String)] {
        guard offset.isFinite, abs(offset) <= 60, cues.count <= 20000 else { throw Failure.unsupported }
        var marks: Set<UInt32> = [0]
        var previous = -1.0
        for cue in cues {
            guard cue.start >= 0, cue.start >= previous, cue.end > cue.start, cue.end <= 360000,
                  cue.text.utf8.count <= 12000 else { throw Failure.unsupported }
            previous = cue.start
            for time in [cue.start, cue.end] { marks.insert(UInt32(max(0, ((time + offset) * 1000).rounded()))) }
        }
        let times = marks.sorted()
        guard times.count > 1 else { throw Failure.unsupported }
        var result = [(UInt32, String)]()
        var byteCount = 0
        for (start, end) in zip(times, times.dropFirst()) {
            let text = Cues.text(cues, at: (Double(start) + Double(end)) / 2000 - offset) ?? ""
            byteCount += text.utf8.count
            guard byteCount <= limit else { throw Failure.unsupported }
            result.append((end - start, text))
        }
        return result
    }

    private static func bytes<T: FixedWidthInteger>(_ number: T) -> Data {
        withUnsafeBytes(of: number.bigEndian) { Data($0) }
    }

    private static func words(_ values: UInt32...) -> Data {
        values.reduce(into: Data()) { $0 += bytes($1) }
    }

    private static func box(_ type: String, _ content: Data) -> Data {
        bytes(UInt32(8 + content.count)) + Data(type.utf8) + content
    }
}

private extension Data {
    func word(_ at: Int) -> UInt32 {
        self[at..<(at + 4)].reduce(0) { ($0 << 8) | UInt32($1) }
    }
}
#endif
