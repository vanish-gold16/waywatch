//
//  VideoJoiner.swift
//  waywatch
//
//  Puts the pieces of an episode into one MP4 file, frame by frame and without any loss
//
import AVFoundation
import Foundation

nonisolated final class VideoJoiner {

    private let writer: AVAssetWriter
    private var video: AVAssetWriterInput?
    private var audio: AVAssetWriterInput?
    private var pictureFormat: CMFormatDescription?
    private var soundFormat: CMFormatDescription?

    /// The last picture waits for the next one, which tells how long it is shown
    private var waiting: (packet: TransportStream.Packet, sample: Data, isKey: Bool)?
    /// The clock can start anew in the middle of an episode
    private var shift: Int64 = 0
    private var lastDecoded: Int64?
    /// Sound that came before the first picture
    private var early: [TransportStream.Packet] = []

    private init(file: URL) throws {
        writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
    }

    /// Not on the main thread: an episode is hundreds of megabytes
    @concurrent
    static func join(_ pieces: [URL], into file: URL) async throws {
        try? FileManager.default.removeItem(at: file)
        let joiner = try VideoJoiner(file: file)
        do {
            for piece in pieces {
                try Task.checkCancellation()
                try await joiner.add(TransportStream.packets(in: Data(contentsOf: piece)))
            }
            try await joiner.finish()
        } catch {
            joiner.writer.cancelWriting()
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    // MARK: - Pieces

    private func add(_ packets: [TransportStream.Packet]) async throws {
        // the file is started by the first picture, and its sound may come a little later
        if soundFormat == nil, let sound = packets.first(where: { !$0.isVideo }) {
            soundFormat = try Self.frames(in: sound.data).format
        }
        if let first = packets.first(where: \.isVideo)?.decoded, let lastDecoded {
            let jump = first + shift - lastDecoded
            // half a second is more than any picture lasts
            if jump <= 0 || jump > Int64(TransportStream.ticks) / 2 { shift += 3750 - jump }
        }
        for packet in packets {
            if packet.isVideo {
                try await addPicture(packet)
                lastDecoded = packet.decoded + shift
            } else if writer.status == .writing {
                try await addSound(packet)
            } else {
                early.append(packet)
            }
        }
    }

    private func finish() async throws {
        // as long as the usual one, at 24 pictures a second
        if let waiting { try await write(waiting.packet, waiting.sample, isKey: waiting.isKey, lasting: 3750) }
        guard writer.status == .writing else { throw writer.error ?? TransportStream.Failure.unknownFormat }
        video?.markAsFinished()
        audio?.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    /// The writer wants to know both formats before it starts
    private func start(at time: CMTime) throws {
        guard let pictureFormat else { throw TransportStream.Failure.unknownFormat }
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: pictureFormat)
        video.expectsMediaDataInRealTime = true
        writer.add(video)
        self.video = video
        if let soundFormat {
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: soundFormat)
            audio.expectsMediaDataInRealTime = true
            writer.add(audio)
            self.audio = audio
        }
        guard writer.startWriting() else { throw writer.error ?? TransportStream.Failure.unknownFormat }
        writer.startSession(atSourceTime: time)
    }

    private func append(_ sample: CMSampleBuffer, to input: AVAssetWriterInput) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        guard input.append(sample) else { throw writer.error ?? TransportStream.Failure.unknownFormat }
    }

    private static func time(_ ticks: Int64) -> CMTime { CMTime(value: ticks, timescale: TransportStream.ticks) }

    // MARK: - Pictures

    /// Between the pictures the stream has marks "0 0 1"; a file has their lengths instead,
    /// and keeps the settings of the decoder apart
    private func addPicture(_ packet: TransportStream.Packet) async throws {
        var sample = Data(capacity: packet.data.count + 16)
        var settings: [UInt8: [UInt8]] = [:]
        var isKey = false
        for unit in Self.units(in: [UInt8](packet.data)) {
            let kind = unit[unit.startIndex] & 0x1F
            switch kind {
            case 7, 8: settings[kind] = settings[kind] ?? Array(unit)
            case 9: continue
            default:
                if kind == 5 { isKey = true }
                withUnsafeBytes(of: UInt32(unit.count).bigEndian) { sample.append(contentsOf: $0) }
                sample.append(contentsOf: unit)
            }
        }
        if pictureFormat == nil, let sequence = settings[7], let picture = settings[8] {
            pictureFormat = try Self.pictureFormat(sequence, picture)
        }
        // nothing can be decoded before the first key picture
        guard !sample.isEmpty, waiting != nil || (isKey && pictureFormat != nil) else { return }

        let moved = TransportStream.Packet(isVideo: true, shown: packet.shown + shift, decoded: packet.decoded + shift, data: Data())
        if let waiting {
            try await write(waiting.packet, waiting.sample, isKey: waiting.isKey, lasting: moved.decoded - waiting.packet.decoded)
        }
        waiting = (moved, sample, isKey)
    }

    private func write(_ packet: TransportStream.Packet, _ sample: Data, isKey: Bool, lasting ticks: Int64) async throws {
        if writer.status == .unknown {
            try start(at: Self.time(packet.shown))
            let sounds = early
            early = []
            // sound from before the first picture would have nothing to go with
            for sound in sounds where sound.shown + shift >= packet.shown { try await addSound(sound) }
        }
        guard let video, let pictureFormat else { return }
        var timing = CMSampleTimingInfo(duration: Self.time(ticks), presentationTimeStamp: Self.time(packet.shown),
                                        decodeTimeStamp: Self.time(packet.decoded))
        var size = sample.count
        var buffer: CMSampleBuffer?
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: try Self.block(sample), formatDescription: pictureFormat,
                                  sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                  sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &buffer)
        guard let buffer else { throw TransportStream.Failure.unknownFormat }
        if !isKey, let marks = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true) as? [NSMutableDictionary] {
            // seeking needs to know where the picture doesn't depend on others
            marks.first?[kCMSampleAttachmentKey_NotSync] = true
        }
        try await append(buffer, to: video)
    }

    private static func units(in bytes: [UInt8]) -> [ArraySlice<UInt8>] {
        var units: [ArraySlice<UInt8>] = []
        var start: Int?
        var place = 0
        func close(at end: Int) {
            guard let start else { return }
            // zeros before the next mark belong to the mark
            var end = end
            while end > start, bytes[end - 1] == 0 { end -= 1 }
            if end > start { units.append(bytes[start..<end]) }
        }
        while place + 2 < bytes.count {
            if bytes[place + 2] > 1 {
                place += 3
            } else if bytes[place] == 0, bytes[place + 1] == 0, bytes[place + 2] == 1 {
                close(at: place)
                place += 3
                start = place
            } else {
                place += 1
            }
        }
        close(at: bytes.count)
        return units
    }

    private static func pictureFormat(_ sequence: [UInt8], _ picture: [UInt8]) throws -> CMFormatDescription {
        var format: CMFormatDescription?
        sequence.withUnsafeBufferPointer { sequence in
            picture.withUnsafeBufferPointer { picture in
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: 2, parameterSetPointers: [sequence.baseAddress!, picture.baseAddress!],
                    parameterSetSizes: [sequence.count, picture.count], nalUnitHeaderLength: 4, formatDescriptionOut: &format
                )
            }
        }
        guard let format else { throw TransportStream.Failure.unknownFormat }
        return format
    }

    // MARK: - Sound

    private func addSound(_ packet: TransportStream.Packet) async throws {
        guard let audio, let soundFormat else { return }
        let (data, frames, _) = try Self.frames(in: packet.data)
        guard !frames.isEmpty else { return }
        var buffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: try Self.block(data), formatDescription: soundFormat, sampleCount: frames.count,
            presentationTimeStamp: Self.time(packet.shown + shift), packetDescriptions: frames, sampleBufferOut: &buffer
        )
        guard let buffer else { throw TransportStream.Failure.unknownFormat }
        try await append(buffer, to: audio)
    }

    /// Every frame of sound carries a header, which a file keeps once for all of them
    private static func frames(in data: Data) throws -> (data: Data, frames: [AudioStreamPacketDescription], format: CMFormatDescription) {
        let bytes = [UInt8](data)
        var sound = Data(capacity: bytes.count)
        var frames: [AudioStreamPacketDescription] = []
        var format: CMFormatDescription?
        var place = 0
        while place + 7 < bytes.count, bytes[place] == 0xFF, bytes[place + 1] & 0xF0 == 0xF0 {
            let header = bytes[place + 1] & 1 == 1 ? 7 : 9
            let length = Int(bytes[place + 3] & 3) << 11 | Int(bytes[place + 4]) << 3 | Int(bytes[place + 5]) >> 5
            guard length > header, place + length <= bytes.count else { break }
            if format == nil {
                format = try soundFormat(kind: bytes[place + 2] >> 6 + 1, rate: bytes[place + 2] >> 2 & 0x0F,
                                         channels: (bytes[place + 2] & 1) << 2 | bytes[place + 3] >> 6)
            }
            frames.append(AudioStreamPacketDescription(mStartOffset: Int64(sound.count), mVariableFramesInPacket: 0,
                                                       mDataByteSize: UInt32(length - header)))
            sound.append(contentsOf: bytes[(place + header)..<(place + length)])
            place += length
        }
        guard let format else { throw TransportStream.Failure.unknownFormat }
        return (sound, frames, format)
    }

    private static func soundFormat(kind: UInt8, rate: UInt8, channels: UInt8) throws -> CMFormatDescription {
        let rates: [Double] = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]
        guard Int(rate) < rates.count, channels > 0 else { throw TransportStream.Failure.unknownFormat }
        var description = AudioStreamBasicDescription(
            mSampleRate: rates[Int(rate)], mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: UInt32(kind), mBytesPerPacket: 0,
            mFramesPerPacket: 1024, mBytesPerFrame: 0, mChannelsPerFrame: channels == 7 ? 8 : UInt32(channels), mBitsPerChannel: 0, mReserved: 0
        )
        // The same three facts for the decoder, in the wrapping an MP4 file wants around them:
        // stream (3) > decoder (4), AAC sound (0x40, 0x15) > settings (5), and a fixed ending (6).
        // Without it the sound is written, but nothing plays it
        let settings: [UInt8] = [5, 2, kind << 3 | rate >> 1, (rate & 1) << 7 | channels << 3]
        let decoder: [UInt8] = [4, 17, 0x40, 0x15] + Array(repeating: 0, count: 11) + settings
        let config: [UInt8] = [3, 25, 0, 0, 0] + decoder + [6, 1, 2]
        var format: CMFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: config.count,
                                       magicCookie: config, extensions: nil, formatDescriptionOut: &format)
        guard let format else { throw TransportStream.Failure.unknownFormat }
        return format
    }

    // MARK: - Memory

    private static func block(_ data: Data) throws -> CMBlockBuffer {
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: data.count, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: data.count, flags: 0, blockBufferOut: &block)
        guard let block else { throw TransportStream.Failure.unknownFormat }
        data.withUnsafeBytes { bytes in
            _ = CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count)
        }
        return block
    }
}
