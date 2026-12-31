import Foundation
import AVFoundation

final class RecordingService {
    private var recorder: AVAudioRecorder?
    private var url: URL?
    private var limit: Timer?
    private var generation = 0
    private var pendingStart: ((Bool, String?) -> Void)?

    private func clearRecorder(resetSession: Bool) {
        limit?.invalidate()
        limit = nil
        let hadRecorder = recorder != nil
        recorder?.stop()
        recorder = nil
        if let file = url { try? FileManager.default.removeItem(at: file) }
        url = nil
        if resetSession && hadRecorder {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        }
    }

    func start(completion: @escaping (Bool, String?) -> Void) {
        generation += 1
        let token = generation
        if let pending = pendingStart { pendingStart = nil; pending(false, "录音已取消") }
        pendingStart = completion
        AVAudioSession.sharedInstance().requestRecordPermission { allowed in
            DispatchQueue.main.async {
                // cancel() may have completed this request while the system permission sheet was open.
                guard token == self.generation else { return }
                self.pendingStart = nil
                guard allowed else { completion(false, "麦克风权限被拒绝，请在系统设置中允许"); return }
                self.clearRecorder(resetSession: false)
                var file: URL?
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
                    try session.setActive(true)
                    let target = FileManager.default.temporaryDirectory.appendingPathComponent("emptybox-" + UUID().uuidString + ".wav")
                    file = target
                    let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
                    let recorder = try AVAudioRecorder(url: target, settings: settings)
                    guard recorder.record() else { throw NSError(domain: "Recording", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法启动录音"]) }
                    self.recorder = recorder
                    self.url = target
                    self.limit = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in self?.recorder?.stop() }
                    completion(true, nil)
                } catch {
                    if let target = file { try? FileManager.default.removeItem(at: target) }
                    self.clearRecorder(resetSession: false)
                    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
                    completion(false, error.localizedDescription)
                }
            }
        }
    }

    func stop() throws -> [String: Any] {
        generation += 1
        if let pending = pendingStart { pendingStart = nil; pending(false, "录音已取消") }
        guard let file = url, recorder != nil else { throw NSError(domain: "Recording", code: 2, userInfo: [NSLocalizedDescriptionKey: "当前没有录音"]) }
        recorder?.stop()
        limit?.invalidate()
        defer { clearRecorder(resetSession: true) }
        let bytes = try Data(contentsOf: file)
        guard bytes.count > 44 else { throw NSError(domain: "Recording", code: 3, userInfo: [NSLocalizedDescriptionKey: "录音为空"]) }
        return ["data": bytes.base64EncodedString(), "type": "audio/wav", "bytes": bytes.count]
    }

    func cancel() {
        generation += 1
        if let pending = pendingStart { pendingStart = nil; pending(false, "录音已取消") }
        clearRecorder(resetSession: true)
    }
}
