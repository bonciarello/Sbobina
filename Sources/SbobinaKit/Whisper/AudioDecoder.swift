import AVFoundation

/// Legge l'audio di un file (anche di un video) nel formato che vuole Whisper:
/// campioni Float32, mono, 16 kHz.
enum AudioDecoder {
    static let sampleRate = 16_000

    static func decode(_ url: URL) async throws -> [Float] {
        guard FileManager.default.isReadableFile(atPath: url.path) else { throw MediaError.unreadable }

        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw MediaError.unsupportedLocally
        }
        guard !tracks.isEmpty else {
            // Un contenitore che AVFoundation apre ma senza audio, oppure uno che non sa leggere.
            let all = (try? await asset.load(.tracks)) ?? []
            throw all.isEmpty ? MediaError.unsupportedLocally : MediaError.noAudioTrack
        }

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw MediaError.unsupportedLocally
        }

        // AVFoundation pensa a decodifica, ricampionamento e mix dei canali.
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw MediaError.unsupportedLocally }
        reader.add(output)

        let duration = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 0
        // Funzione `nonisolated async`: gira fuori dal thread principale.
        return try read(output, from: reader, estimatedSeconds: duration)
    }

    private static func read(
        _ output: AVAssetReaderAudioMixOutput,
        from reader: AVAssetReader,
        estimatedSeconds: Double
    ) throws -> [Float] {
        guard reader.startReading() else { throw MediaError.unsupportedLocally }
        defer { if reader.status == .reading { reader.cancelReading() } }

        var samples: [Float] = []
        if estimatedSeconds.isFinite, estimatedSeconds > 0 {
            samples.reserveCapacity(Int(estimatedSeconds * Double(sampleRate)) + sampleRate)
        }

        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            let count = length / MemoryLayout<Float>.size
            guard count > 0 else { continue }

            let start = samples.count
            samples.append(contentsOf: repeatElement(0, count: count))
            let status = samples.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(
                    block,
                    atOffset: 0,
                    dataLength: count * MemoryLayout<Float>.size,
                    destination: raw.baseAddress! + start * MemoryLayout<Float>.size
                )
            }
            guard status == kCMBlockBufferNoErr else { throw MediaError.unreadable }
        }

        guard reader.status == .completed else {
            throw reader.status == .cancelled ? CancellationError() : MediaError.unsupportedLocally
        }
        return samples
    }
}
