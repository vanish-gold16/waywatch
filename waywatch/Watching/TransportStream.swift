//
//  TransportStream.swift
//  waywatch
//
//  Sites cut a video into short pieces in the MPEG-TS format, which the system plays only
//  from a server. This takes the frames out of the pieces, so that `VideoJoiner` can put
//  them into an ordinary file. Nothing is encoded again
//
import Foundation

nonisolated struct TransportStream {

    enum Failure: LocalizedError {
        case unknownFormat

        var errorDescription: String? { "This video is in a format the app can't save." }
    }

    /// One picture, or a few frames of sound
    struct Packet {
        let isVideo: Bool
        /// In ticks, 90 000 a second. When it is shown, and when it has to be decoded:
        /// pictures are stored in a different order than they are shown in
        let shown: Int64
        let decoded: Int64
        let data: Data
    }

    static let ticks: Int32 = 90_000

    private static let packetSize = 188
    private static let h264: UInt8 = 0x1B
    private static let aac: UInt8 = 0x0F

    /// All packets of one piece, in the order they are stored
    static func packets(in piece: Data) throws -> [Packet] {
        let bytes = [UInt8](piece)
        var tableId: Int?
        var videoId: Int?
        var audioId: Int?
        /// packets that are not over yet, by the id of the stream
        var open: [Int: [UInt8]] = [:]
        var result: [Packet] = []

        func close(_ id: Int) throws {
            guard let content = open.removeValue(forKey: id) else { return }
            if let packet = packet(from: content, isVideo: id == videoId) { result.append(packet) }
        }

        for start in stride(from: 0, through: bytes.count - packetSize, by: packetSize) {
            guard bytes[start] == 0x47 else { throw Failure.unknownFormat }
            let end = start + packetSize
            let id = Int(bytes[start + 1] & 0x1F) << 8 | Int(bytes[start + 2])
            let isBeginning = bytes[start + 1] & 0x40 != 0
            guard bytes[start + 3] & 0x10 != 0 else { continue } // nothing but service fields
            // scrambled video is protected, and is left alone
            guard bytes[start + 3] & 0xC0 == 0 else { throw Failure.unknownFormat }
            var place = start + 4
            if bytes[start + 3] & 0x20 != 0 { place += 1 + Int(bytes[place]) }
            guard place < end else { continue }

            if id == 0, tableId == nil, isBeginning {
                place += 1 + Int(bytes[place])
                guard place + 11 < end else { continue }
                tableId = Int(bytes[place + 10] & 0x1F) << 8 | Int(bytes[place + 11])
            } else if id == tableId, videoId == nil, isBeginning {
                place += 1 + Int(bytes[place])
                guard place + 11 < end else { continue }
                let last = min(end, place + 3 + (Int(bytes[place + 1] & 0x0F) << 8 | Int(bytes[place + 2])) - 4)
                var stream = place + 12 + (Int(bytes[place + 10] & 0x0F) << 8 | Int(bytes[place + 11]))
                while stream + 4 < last {
                    let streamId = Int(bytes[stream + 1] & 0x1F) << 8 | Int(bytes[stream + 2])
                    if bytes[stream] == h264, videoId == nil { videoId = streamId }
                    if bytes[stream] == aac, audioId == nil { audioId = streamId }
                    stream += 5 + (Int(bytes[stream + 3] & 0x0F) << 8 | Int(bytes[stream + 4]))
                }
                guard videoId != nil else { throw Failure.unknownFormat }
            } else if id == videoId || id == audioId {
                if isBeginning {
                    try close(id)
                    open[id] = []
                }
                open[id]?.append(contentsOf: bytes[place..<end])
            }
        }
        for id in [videoId, audioId].compactMap(\.self) { try close(id) }
        guard !result.isEmpty else { throw Failure.unknownFormat }
        return result
    }

    private static func packet(from content: [UInt8], isVideo: Bool) -> Packet? {
        guard content.count > 14, content[0] == 0, content[1] == 0, content[2] == 1, content[7] & 0x80 != 0 else { return nil }
        let start = 9 + Int(content[8])
        guard start < content.count else { return nil }
        // zero length means "until the next one"; otherwise the rest is stuffing
        let length = Int(content[4]) << 8 | Int(content[5])
        let end = length == 0 ? content.count : min(content.count, 6 + length)
        guard start < end else { return nil }
        let shown = time(in: content, at: 9)
        let decoded = content[7] & 0x40 != 0 && content.count > 18 ? time(in: content, at: 14) : shown
        return Packet(isVideo: isVideo, shown: shown, decoded: decoded, data: Data(content[start..<end]))
    }

    /// 33 bits spread over 5 bytes
    private static func time(in bytes: [UInt8], at place: Int) -> Int64 {
        Int64(bytes[place] & 0x0E) << 29 | Int64(bytes[place + 1]) << 22 | Int64(bytes[place + 2] & 0xFE) << 14
            | Int64(bytes[place + 3]) << 7 | Int64(bytes[place + 4]) >> 1
    }
}
