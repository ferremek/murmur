import Foundation
import AVFoundation
import CoreAudio
import CoreMedia
import Accelerate
import os.log

public struct AudioInputDevice: Identifiable, Hashable, Sendable {
    public let id: String       // CoreAudio UID
    public let deviceID: AudioDeviceID
    public let name: String
    public let transportType: UInt32

    public init(id: String, deviceID: AudioDeviceID, name: String, transportType: UInt32 = 0) {
        self.id = id
        self.deviceID = deviceID
        self.name = name
        self.transportType = transportType
    }

    public var isBluetooth: Bool {
        transportType == kAudioDeviceTransportTypeBluetooth ||
        transportType == kAudioDeviceTransportTypeBluetoothLE
    }

    public var isBuiltIn: Bool {
        transportType == kAudioDeviceTransportTypeBuiltIn
    }

    public var isWiredExternal: Bool {
        transportType == kAudioDeviceTransportTypeUSB ||
        transportType == kAudioDeviceTransportTypeThunderbolt ||
        transportType == kAudioDeviceTransportTypeFireWire ||
        transportType == kAudioDeviceTransportTypePCI ||
        transportType == kAudioDeviceTransportTypeDisplayPort ||
        transportType == kAudioDeviceTransportTypeHDMI
    }

    public static func defaultInputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &devID
        )
        guard status == noErr, devID != 0, devID != kAudioObjectUnknown else { return nil }
        return devID
    }

    public static func availableInputs() -> [AudioInputDevice] {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize
        ) == noErr else { return [] }

        let deviceCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)

        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize,
            &deviceIDs
        ) == noErr else { return [] }

        var results: [AudioInputDevice] = []
        for id in deviceIDs {
            // Check input stream count
            var streamAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streamAddress, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else {
                continue
            }

            let name = stringProperty(id, selector: kAudioObjectPropertyName) ?? "Microphone"
            let uid = stringProperty(id, selector: kAudioDevicePropertyDeviceUID) ?? "\(id)"
            let transport = uint32Property(id, selector: kAudioDevicePropertyTransportType) ?? 0
            results.append(AudioInputDevice(id: uid, deviceID: id, name: name, transportType: transport))
        }
        return results
    }

    /// Resolves which physical input device Murmur should bind to.
    /// - If `preferredUID` is explicitly chosen by the user, honors that exact mic.
    /// - Otherwise ("System Default"), if `avoidBluetoothHeadset` is enabled and macOS's default
    ///   input is a Bluetooth headset (e.g. WH-1000XM3 / AirPods), automatically routes capture to a
    ///   wired external mic or the Mac's built-in microphone so Bluetooth headphones NEVER drop out
    ///   of high-quality A2DP stereo music mode into tinny 16kHz HFP call mode.
    public static func resolveInputDevice(
        preferredUID: String,
        avoidBluetoothHeadset: Bool
    ) -> AudioInputDevice? {
        resolveInputDevice(
            from: availableInputs(),
            defaultDeviceID: defaultInputDeviceID(),
            preferredUID: preferredUID,
            avoidBluetoothHeadset: avoidBluetoothHeadset
        )
    }

    public static func resolveInputDevice(
        from inputs: [AudioInputDevice],
        defaultDeviceID: AudioDeviceID?,
        preferredUID: String,
        avoidBluetoothHeadset: Bool
    ) -> AudioInputDevice? {
        if !preferredUID.isEmpty,
           let explicit = inputs.first(where: { $0.id == preferredUID }) {
            return explicit
        }

        guard avoidBluetoothHeadset,
              let defaultID = defaultDeviceID,
              let defaultInput = inputs.first(where: { $0.deviceID == defaultID }),
              defaultInput.isBluetooth else {
            return nil // Use system default unchanged
        }

        // Prefer a wired external mic (USB / Thunderbolt) if connected, else Mac's built-in mic.
        // Never pick Virtual (e.g. Teams) or Unknown/Continuity devices as automatic fallback.
        if let wired = inputs.first(where: { $0.isWiredExternal }) {
            return wired
        }
        if let builtIn = inputs.first(where: { $0.isBuiltIn }) {
            return builtIn
        }
        return nil
    }

    private static func stringProperty(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfStr)
        guard status == noErr, let str = cfStr?.takeRetainedValue() else { return nil }
        return str as String
    }

    private static func uint32Property(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        guard status == noErr else { return nil }
        return value
    }
}

/// Low-latency microphone capture engine powered by `AVCaptureSession` + `AVCaptureAudioDataOutput`.
///
/// Why `AVCaptureSession` instead of `AVAudioEngine`:
/// - `AVAudioEngine` always binds its internal `AUHAL` to `CADefaultDeviceAggregate` (system default
///   input + output), which forces Bluetooth headphones (e.g. Sony WH-1000XM3 / AirPods) out of
///   stereo A2DP music mode into tinny 16 kHz HFP call mode and overrides `kAudioOutputUnitProperty_CurrentDevice`.
/// - `AVCaptureSession` opens ONLY the exact chosen microphone (`MacBook Pro microfoon` / wired mic /
///   explicit selection), never touches Bluetooth output headphones, never triggers HFP call mode,
///   and delivers clean hardware-resampled 16 kHz Float32 mono PCM directly for Parakeet, Whisper,
///   Apple SpeechAnalyzer, and the 60fps FFT waveform.
public final class AudioCaptureEngine: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    public static let barCount = 15

    private static let logger = Logger(subsystem: "com.murmur.app", category: "Audio")
    private static let fftSize = 256

    private var captureSession: AVCaptureSession?
    private let captureQueue = DispatchQueue(label: "com.murmur.audio.capture", qos: .userInteractive)
    private let sessionLock = NSLock()

    // Fast state lock shared between control calls and `captureQueue`
    private let lock = NSLock()
    private var isCapturing = false
    private var receivedBufferCount = 0

    // Canonical capture format: 16 kHz mono Float32 (native input for Parakeet TDT v3 & WAV)
    private let captureFormat16kFloat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    // Optional streaming converter for Apple SpeechAnalyzer
    private var streamConverter: AVAudioConverter?
    private var streamFormat: AVAudioFormat?
    private var onStreamBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?

    // Accumulated 16 kHz mono Float32 samples for Parakeet & WAV encoding
    private var samples16kAccumulator: [Float] = []

    // Rolling 256-sample window for responsive 60fps FFT waveform bars
    private var fftWindow: [Float] = []

    // Live audio visualization state
    private var smoothedBars = [Float](repeating: 0.06, count: AudioCaptureEngine.barCount)
    private var smoothedLevel: Float = 0
    private var onLevels: (@Sendable ([Float], Float) -> Void)?
    private var lastLevelEmitTime: CFAbsoluteTime = 0

    public override init() {
        super.init()
    }

    public func start(
        preferredDeviceUID: String = "",
        avoidBluetoothHeadset: Bool = true,
        streamingFormat: AVAudioFormat?,
        onStreamBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?,
        onLevels: @escaping @Sendable ([Float], Float) -> Void
    ) throws {
        _ = stop()

        let captureDevice = try resolveCaptureDevice(
            preferredDeviceUID: preferredDeviceUID,
            avoidBluetoothHeadset: avoidBluetoothHeadset
        )

        lock.lock()
        receivedBufferCount = 0
        samples16kAccumulator.removeAll(keepingCapacity: true)
        samples16kAccumulator.reserveCapacity(16_000 * 10)
        fftWindow.removeAll(keepingCapacity: true)
        fftWindow.reserveCapacity(Self.fftSize * 2)
        smoothedBars = [Float](repeating: 0.06, count: Self.barCount)
        smoothedLevel = 0
        self.streamFormat = streamingFormat
        if let target = streamingFormat, !Self.formatsMatch(captureFormat16kFloat, target) {
            self.streamConverter = AVAudioConverter(from: captureFormat16kFloat, to: target)
        } else {
            self.streamConverter = nil
        }
        self.onStreamBuffer = onStreamBuffer
        self.onLevels = onLevels
        self.lastLevelEmitTime = 0
        self.isCapturing = true
        lock.unlock()

        sessionLock.lock()
        defer { sessionLock.unlock() }

        let session = AVCaptureSession()
        session.beginConfiguration()

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: captureDevice)
        } catch {
            lock.lock()
            self.isCapturing = false
            self.onStreamBuffer = nil
            self.onLevels = nil
            lock.unlock()
            throw error
        }

        guard session.canAddInput(input) else {
            lock.lock()
            self.isCapturing = false
            self.onStreamBuffer = nil
            self.onLevels = nil
            lock.unlock()
            throw NSError(
                domain: "Murmur.Audio",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "Could not attach microphone '\(captureDevice.localizedName)'."]
            )
        }
        session.addInput(input)

        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        output.setSampleBufferDelegate(self, queue: captureQueue)

        guard session.canAddOutput(output) else {
            lock.lock()
            self.isCapturing = false
            self.onStreamBuffer = nil
            self.onLevels = nil
            lock.unlock()
            throw NSError(
                domain: "Murmur.Audio",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: "Could not initialize audio capture output."]
            )
        }
        session.addOutput(output)
        session.commitConfiguration()

        self.captureSession = session
        session.startRunning()

        Self.logger.info("AVCaptureSession started with '\(captureDevice.localizedName, privacy: .public)' (uid: \(captureDevice.uniqueID, privacy: .public))")
    }

    public struct CapturedAudio: Sendable {
        public let wavData: Data
        public let samples16k: [Float]
    }

    public func stopWithAudio() -> CapturedAudio {
        lock.lock()
        let wasCapturing = isCapturing
        isCapturing = false
        onStreamBuffer = nil
        onLevels = nil
        streamConverter = nil
        streamFormat = nil
        let buffers = receivedBufferCount
        let floats = samples16kAccumulator
        samples16kAccumulator.removeAll(keepingCapacity: false)
        fftWindow.removeAll(keepingCapacity: false)
        lock.unlock()

        sessionLock.lock()
        let activeSession = captureSession
        captureSession = nil
        if let activeSession {
            if activeSession.isRunning {
                activeSession.stopRunning()
            }
            for output in activeSession.outputs {
                if let audioOut = output as? AVCaptureAudioDataOutput {
                    audioOut.setSampleBufferDelegate(nil, queue: nil)
                }
            }
        }
        sessionLock.unlock()

        if wasCapturing {
            Self.logger.info("AVCaptureSession stopped (buffers: \(buffers, privacy: .public), samples16k: \(floats.count, privacy: .public))")
        }

        // Convert normalized Float32 [-1, 1] at 16 kHz to Int16 PCM WAV for cloud / Whisper engines
        var pcm16Data = Data(capacity: floats.count * MemoryLayout<Int16>.size)
        if !floats.isEmpty {
            pcm16Data.count = floats.count * MemoryLayout<Int16>.size
            pcm16Data.withUnsafeMutableBytes { raw in
                let dst = raw.bindMemory(to: Int16.self)
                for i in 0..<floats.count {
                    let clamped = max(-1.0 as Float, min(1.0 as Float, floats[i]))
                    dst[i] = Int16(clamped * 32767.0)
                }
            }
        }

        let wav = WAVEncoder.encode(pcm16MonoData: pcm16Data, sampleRate: 16_000)
        return CapturedAudio(wavData: wav, samples16k: floats)
    }

    public func stop() -> Data {
        stopWithAudio().wavData
    }

    // MARK: - AVCaptureDevice Resolution

    private func resolveCaptureDevice(
        preferredDeviceUID: String,
        avoidBluetoothHeadset: Bool
    ) throws -> AVCaptureDevice {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        let devices = discovery.devices

        // 1. Honor explicit user selection or smart Bluetooth-avoidance resolution via CoreAudio metadata
        if let resolved = AudioInputDevice.resolveInputDevice(
            preferredUID: preferredDeviceUID,
            avoidBluetoothHeadset: avoidBluetoothHeadset
        ), let match = devices.first(where: { $0.uniqueID == resolved.id }) {
            return match
        }

        // 2. If avoiding Bluetooth headsets on System Default, prefer MacBook built-in mic directly
        if preferredDeviceUID.isEmpty && avoidBluetoothHeadset {
            if let builtIn = devices.first(where: { $0.transportType == Int32(kAudioDeviceTransportTypeBuiltIn) }) {
                return builtIn
            }
        }

        // 3. Fallback to macOS default audio capture device
        if let defaultDevice = AVCaptureDevice.default(for: .audio) {
            return defaultDevice
        }
        if let first = devices.first {
            return first
        }

        throw NSError(
            domain: "Murmur.Audio",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "No active microphone input available."]
        )
    }

    // MARK: - AVCaptureAudioDataOutputSampleBufferDelegate

    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0 else { return }

        lock.lock()
        guard isCapturing else {
            lock.unlock()
            return
        }
        receivedBufferCount += 1
        let sConverter = streamConverter
        let sFormat = streamFormat
        let sCallback = onStreamBuffer
        let lCallback = onLevels
        lock.unlock()

        // Extract Float32 mono 16 kHz samples from CMSampleBuffer
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        var totalLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &totalLength,
            dataPointerOut: &dataPointer
        )
        guard status == kCMBlockBufferNoErr, let rawPtr = dataPointer, totalLength >= MemoryLayout<Float>.size else {
            return
        }

        let floatCount = min(frameCount, totalLength / MemoryLayout<Float>.size)
        guard floatCount > 0 else { return }

        let floatPtr = UnsafeRawPointer(rawPtr).bindMemory(to: Float.self, capacity: floatCount)
        let incomingSamples = Array(UnsafeBufferPointer(start: floatPtr, count: floatCount))

        // 1. Append to 16 kHz Float32 accumulator & rolling FFT window
        lock.lock()
        guard isCapturing else {
            lock.unlock()
            return
        }
        samples16kAccumulator.append(contentsOf: incomingSamples)
        fftWindow.append(contentsOf: incomingSamples)
        if fftWindow.count > Self.fftSize {
            fftWindow.removeFirst(fftWindow.count - Self.fftSize)
        }
        let windowSnapshot = fftWindow
        lock.unlock()

        // 2. Compute live 15-bar voice-reactive spectrum (~60fps cap)
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastLevelEmitTime >= 0.016 {
            lastLevelEmitTime = now
            let (bars, level) = computeWaveformBars(from: windowSnapshot)
            lCallback?(bars, level)
        }

        // 3. Stream to real-time recognizer (Apple SpeechAnalyzer) if active
        if let sCallback,
           let pcmBuffer = AVAudioPCMBuffer(
               pcmFormat: captureFormat16kFloat,
               frameCapacity: AVAudioFrameCount(floatCount)
           ) {
            pcmBuffer.frameLength = AVAudioFrameCount(floatCount)
            if let dst = pcmBuffer.floatChannelData?[0] {
                dst.update(from: floatPtr, count: floatCount)
            }
            if let sConverter, let sFormat {
                if let converted = convert(buffer: pcmBuffer, using: sConverter, targetFormat: sFormat) {
                    sCallback(converted)
                }
            } else {
                sCallback(pcmBuffer)
            }
        }
    }

    private static func formatsMatch(_ lhs: AVAudioFormat, _ rhs: AVAudioFormat) -> Bool {
        lhs.sampleRate == rhs.sampleRate &&
        lhs.channelCount == rhs.channelCount &&
        lhs.commonFormat == rhs.commonFormat &&
        lhs.isInterleaved == rhs.isInterleaved
    }

    private func convert(
        buffer: AVAudioPCMBuffer,
        using converter: AVAudioConverter,
        targetFormat: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let outFrames = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 16
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrames) else {
            return nil
        }

        var error: NSError?
        var provided = false
        let status = converter.convert(to: outputBuffer, error: &error) { _, outStatus in
            if provided {
                outStatus.pointee = .noDataNow
                return nil
            }
            provided = true
            outStatus.pointee = .haveData
            return buffer
        }

        if status == .error || error != nil || outputBuffer.frameLength == 0 {
            return nil
        }
        return outputBuffer
    }

    private func computeWaveformBars(from samples: [Float]) -> ([Float], Float) {
        let frameCount = samples.count
        guard frameCount > 0 else {
            return (smoothedBars, smoothedLevel)
        }

        // Overall RMS via vDSP
        var rms: Float = 0
        samples.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            vDSP_rmsqv(base, 1, &rms, vDSP_Length(frameCount))
        }

        // Calibrated for conversational speech on MacBook / headset mics (-52dB silence .. -16dB loud speech)
        let db = 20 * log10f(max(rms, 1e-6))
        let linearLevel = max(0, min(1, (db + 52) / 34))
        // Perceptual expansion so normal speaking voice drives tall, lively movement
        let normalizedLevel = powf(linearLevel, 0.72)

        // Compute spectral energy across symmetric voice frequency bands via FFT when frameCount >= 256
        let fftSize = Self.fftSize
        var rawBands = [Float](repeating: 0.08, count: Self.barCount)

        if frameCount >= fftSize {
            var windowed = [Float](repeating: 0, count: fftSize)
            var window = [Float](repeating: 0, count: fftSize)
            vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
            samples.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return }
                vDSP_vmul(base, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))
            }

            let halfN = fftSize / 2
            var realp = [Float](repeating: 0, count: halfN)
            var imagp = [Float](repeating: 0, count: halfN)

            let log2n = vDSP_Length(log2(Float(fftSize)))
            if let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) {
                realp.withUnsafeMutableBufferPointer { rBuf in
                    imagp.withUnsafeMutableBufferPointer { iBuf in
                        var splitComplex = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                        windowed.withUnsafeBytes { rawBytes in
                            let complexPtr = rawBytes.bindMemory(to: DSPComplex.self)
                            vDSP_ctoz(complexPtr.baseAddress!, 2, &splitComplex, 1, vDSP_Length(halfN))
                        }
                        vDSP_fft_zrip(fftSetup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))

                        var mags = [Float](repeating: 0, count: halfN)
                        vDSP_zvmags(&splitComplex, 1, &mags, 1, vDSP_Length(halfN))

                        // Human speech fundamental + formants live primarily in bins 1..36
                        let halfBars = Self.barCount / 2
                        let center = halfBars
                        let normScale = Float(fftSize / 4)

                        for offset in 0...halfBars {
                            let startBin = max(1, 1 + offset * 3)
                            let endBin = min(halfN - 1, startBin + 3 + offset)
                            var peak: Float = 0
                            var sum: Float = 0
                            for b in startBin...endBin {
                                let m = sqrtf(mags[b])
                                sum += m
                                if m > peak { peak = m }
                            }
                            let avg = (sum / Float(max(1, endBin - startBin + 1))) * 0.5 + peak * 0.5
                            let bandDB = 20 * log10f(max(avg / normScale, 1e-6))
                            let bandLin = max(0, min(1, (bandDB + 48) / 34))
                            let energy = powf(bandLin, 0.72)

                            // Gentle bell profile so center bars surge tallest while outer bars dance dynamically
                            let bell = 1.0 - Float(offset) * 0.055
                            let combined = max(energy * 0.78 + normalizedLevel * 0.42, normalizedLevel * 0.85) * bell
                            let value = min(1.0, max(0.08, combined))

                            if offset == 0 {
                                rawBands[center] = value
                            } else {
                                let leftIdx = center - offset
                                let rightIdx = center + offset
                                let rightBin = min(halfN - 1, endBin + 1)
                                let rightMag = sqrtf(mags[rightBin]) / normScale
                                let rightDB = 20 * log10f(max(rightMag, 1e-6))
                                let rightEnergy = powf(max(0, min(1, (rightDB + 48) / 34)), 0.72)
                                let rightVal = min(1.0, max(0.08, max(rightEnergy * 0.65 + value * 0.50, normalizedLevel * 0.75 * bell)))

                                if leftIdx >= 0 { rawBands[leftIdx] = value }
                                if rightIdx < Self.barCount { rawBands[rightIdx] = rightVal }
                            }
                        }
                    }
                }
                vDSP_destroy_fftsetup(fftSetup)
            }
        } else {
            for i in 0..<Self.barCount {
                rawBands[i] = max(0.08, normalizedLevel)
            }
        }

        // Snappy attack (instant voice surge) + fluid organic release
        lock.lock()
        for i in 0..<Self.barCount {
            let target = rawBands[i]
            let prev = smoothedBars[i]
            let alpha: Float = target > prev ? 0.74 : 0.28
            smoothedBars[i] = prev + (target - prev) * alpha
        }
        let lvlAlpha: Float = normalizedLevel > smoothedLevel ? 0.68 : 0.26
        smoothedLevel = smoothedLevel + (normalizedLevel - smoothedLevel) * lvlAlpha
        let outBars = smoothedBars
        let outLevel = smoothedLevel
        lock.unlock()

        return (outBars, outLevel)
    }
}

public enum WAVEncoder {
    public static func encode(pcm16MonoData: Data, sampleRate: UInt32 = 16_000) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(pcm16MonoData.count)
        let riffSize = 36 + dataSize

        var wav = Data(capacity: 44 + pcm16MonoData.count)
        wav.append(contentsOf: "RIFF".utf8)
        wav.appendLittleEndian(riffSize)
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        wav.appendLittleEndian(UInt32(16))          // PCM subchunk size
        wav.appendLittleEndian(UInt16(1))           // AudioFormat = PCM
        wav.appendLittleEndian(numChannels)
        wav.appendLittleEndian(sampleRate)
        wav.appendLittleEndian(byteRate)
        wav.appendLittleEndian(blockAlign)
        wav.appendLittleEndian(bitsPerSample)
        wav.append(contentsOf: "data".utf8)
        wav.appendLittleEndian(dataSize)
        wav.append(pcm16MonoData)
        return wav
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
