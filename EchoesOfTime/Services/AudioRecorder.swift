//
//  AudioRecorder.swift
//  EchoesOfTime
//
//  本地录音服务：AVAudioRecorder 输出 m4a(AAC)，用于照片旁白 / 章节旁白 / 人物旁白。
//  录音文件写入 App 沙盒 Media/<personID>/voice_xxxx.m4a。
//

import Foundation
import AVFoundation
import Observation

enum RecorderError: LocalizedError {
    case startFailed

    var errorDescription: String? {
        switch self {
        case .startFailed:
            return String(localized: "recorder.start.failed")
        }
    }
}

@Observable
final class AudioRecorder {

    private var recorder: AVAudioRecorder?

    var isRecording = false
    var startDate: Date?
    var errorMessage: String?
    /// 录音权限被系统拒绝（区别于录音器启动失败），界面据此提供“打开设置”入口
    var permissionDenied = false

    /// 本次录音产物
    private(set) var lastFileName: String?
    private(set) var lastDuration: Double = 0

    /// 当前录音所属档案（用于取消 / 丢弃时定位文件）
    private var currentPersonID: UUID?

    /// 已录时长（秒），供界面计时显示
    var elapsed: TimeInterval {
        guard let startDate, isRecording else { return lastDuration }
        return Date().timeIntervalSince(startDate)
    }

    // MARK: - 权限

    func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - 录制

    /// 有效录音的最短时长（秒），短于该值视为误触，自动丢弃，不留空文件
    private let minValidDuration: TimeInterval = 0.5

    @discardableResult
    func start(personID: UUID) async -> Bool {
        guard !isRecording else { return true }
        guard await requestPermission() else {
            errorMessage = String(localized: "recorder.permission.denied")
            permissionDenied = true
            return false
        }
        permissionDenied = false
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)

            let fileName = "voice_\(UUID().uuidString).m4a"
            let url = MediaStore.url(fileName: fileName, personID: personID)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]

            let r = try AVAudioRecorder(url: url, settings: settings)
            guard r.prepareToRecord(), r.record() else {
                // 录音器未能启动：回退会话并清掉可能已建的空文件
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                MediaStore.deleteFile(fileName: fileName, personID: personID)
                throw RecorderError.startFailed
            }

            recorder = r
            currentPersonID = personID
            lastFileName = fileName
            lastDuration = 0
            startDate = Date()
            isRecording = true
            errorMessage = nil
            return true
        } catch {
            // 失败时回退音频会话，避免占用麦克风；清掉上一次残留产物
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            recorder = nil
            isRecording = false
            lastFileName = nil
            lastDuration = 0
            startDate = nil
            currentPersonID = nil
            errorMessage = error.localizedDescription
            permissionDenied = false
            return false
        }
    }

    func stop() {
        guard let r = recorder else { return }
        let duration = r.currentTime
        r.stop()
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        // 过短或空录音：删除产物并清空，避免在沙盒留下无效 m4a
        if duration < minValidDuration {
            discardLast()
        } else {
            lastDuration = duration
        }
    }

    /// 删除当前已录文件并清空状态（不停止录音时先 stop）
    func discardLast() {
        if let name = lastFileName, let pid = currentPersonID {
            MediaStore.deleteFile(fileName: name, personID: pid)
        }
        lastFileName = nil
        lastDuration = 0
        startDate = nil
    }

    /// 取消并删除已录文件
    func cancel(personID: UUID) {
        if isRecording { stop() }
        if let name = lastFileName {
            MediaStore.deleteFile(fileName: name, personID: personID)
        }
        lastFileName = nil
        lastDuration = 0
        startDate = nil
        currentPersonID = nil
    }
}
