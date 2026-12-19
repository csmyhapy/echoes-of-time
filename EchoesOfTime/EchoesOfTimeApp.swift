//
//  EchoesOfTimeApp.swift
//  EchoesOfTime
//
//  App 入口：本地 SwiftData 容器 + 全局状态
//

import SwiftUI
import SwiftData

@main
struct EchoesOfTimeApp: App {

    @State private var appState = AppState()
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(
                for: Person.self, Node.self, Photo.self, VoiceNote.self, Message.self
            )
        } catch {
            fatalError("Failed to create local model container: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .environment(\.locale, Locale(identifier: appState.language.rawValue))
        }
        .modelContainer(container)
    }
}

// MARK: - 根视图

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @State private var lock = PrivacyLock()

    var body: some View {
        ZStack {
            if appState.isReaderMode {
                ReaderRootView()
            } else {
                EditorRootView()
            }

            if lock.isLocked {
                LockScreenView(lock: lock)
            }
        }
        .onAppear {
            // 触发内购单例初始化（启动交易监听、拉取商品），并核对 Apple 端已购权益
            _ = PurchaseManager.shared
            Task { await PurchaseManager.shared.refreshPurchased() }
            lock.lockIfNeeded()
            seedDemoIfNeeded()
            #if DEBUG
            importDebugArchivesIfNeeded()
            applyDebugCoverAndBgm()
            debugBackupRoundtrip()
            debugDuplicateCheck()
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { lock.lockIfNeeded() }
        }
        .onChange(of: appState.language) { _, _ in
            seedDemoIfNeeded()
        }
    }

    /// 首页直接展示示例档案；若唯一档案是另一语言的示例，则换成当前语言的那一份。
    @MainActor
    private func seedDemoIfNeeded() {
        let persons = (try? context.fetch(FetchDescriptor<Person>())) ?? []

        // 兼容旧数据：按名字识别内置示例，补上 isDemo 标记
        var patched = false
        for person in persons where !person.isDemo {
            if DemoData.demoLanguage(of: person) != nil {
                person.isDemo = true
                patched = true
            }
        }
        if patched { try? context.save() }

        // 空库：首次启动放入当前语言的示例档案
        if persons.isEmpty, !UserDefaults.standard.bool(forKey: "demoSeeded") {
            DemoData.insert(into: context, language: appState.language)
            UserDefaults.standard.set(true, forKey: "demoSeeded")
            return
        }

        // 旧版示例档案（照片少、无人声旁白）：删除后重新播种，让新内容生效
        if let demo = persons.first(where: { $0.isDemo && DemoData.demoLanguage(of: $0) == appState.language }) {
            let hasPersonVoice = demo.voiceNotes.contains { $0.scope == .person }
            if demo.photos.count < 12 || !hasPersonVoice {
                MediaStore.deleteFolder(for: demo.id)
                context.delete(demo)
                try? context.save()
                DemoData.insert(into: context, language: appState.language)
                return
            }
        }

        // 示例档案语言与当前界面语言不一致：换成当前语言那份。
        // 只处理 isDemo 记录，正式档案一律不动；不再要求「库里只有一份档案」，
        // 否则只要多一条记录（空档案、导入的档案包等）就会静默不替换。
        let demos = persons.filter { $0.isDemo }
        let hasCurrentDemo = demos.contains { DemoData.demoLanguage(of: $0) == appState.language }
        if !hasCurrentDemo,
           let stale = demos.first(where: {
               guard let demoLanguage = DemoData.demoLanguage(of: $0) else { return false }
               return demoLanguage != appState.language
           }) {
            MediaStore.deleteFolder(for: stale.id)
            context.delete(stale)
            try? context.save()
            DemoData.insert(into: context, language: appState.language)
        }
    }

    #if DEBUG
    /// 调试用：把沙盒 Documents 里的 .zip 档案包自动导入，用于核对真实数据的排版
    @MainActor
    private func importDebugArchivesIfNeeded() {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let files = try? FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil) else { return }
        let zips = files.filter { $0.pathExtension == "zip" }
        guard !zips.isEmpty else { return }

        // 带 reset-import 启动时，先清掉所有正式档案（保留示例），再重新导入
        if ProcessInfo.processInfo.arguments.contains("reset-import") {
            let all = (try? context.fetch(FetchDescriptor<Person>())) ?? []
            for person in all where !person.isDemo {
                MediaStore.deleteFolder(for: person.id)
                context.delete(person)
            }
            try? context.save()
        }

        var outcomes: [ArchiveImporter.Outcome] = []
        for url in zips {
            if let outcome = try? ArchiveImporter.importArchive(at: url, context: context) {
                outcomes.append(outcome)
            }
            try? FileManager.default.removeItem(at: url)
        }
        let report = outcomes.map { o in
            "\(o.personName) | nodes=\(o.nodeCount) photos=\(o.photoCount) skippedPhotos=\(o.skippedPhotos) voices=\(o.voiceCount) skippedVoices=\(o.skippedVoices) messages=\(o.messageCount) skippedCovers=\(o.skippedCovers) skippedPhotoAudio=\(o.skippedPhotoAudio)"
        }
        try? report.joined(separator: "\n").write(to: docs.appendingPathComponent("debug-import.txt"),
                                                atomically: true, encoding: .utf8)
    }

    /// 调试用：验证「设为章节封面」与「BGM 曲名」两条链路
    @MainActor
    func applyDebugCoverAndBgm() {
        let args = ProcessInfo.processInfo.arguments

        if args.contains("debug-set-cover") {
            let persons = (try? context.fetch(FetchDescriptor<Person>())) ?? []
            if let person = persons.first(where: { !$0.isDemo }),
               let node = person.nodes.sorted(by: { $0.sortOrder < $1.sortOrder }).first {
                let photos = person.photos
                    .filter { $0.belongs(to: node) }
                    .sorted { $0.sortOrder < $1.sortOrder }
                if photos.count >= 4 {
                    node.coverImageFileName = photos[3].imageFileName
                    try? context.save()
                }
            }
        }

        if args.contains("debug-test-reply") {
            let payload = #"{"v":1,"person":"戴老师的前半生","photo":"AI生成的小时候照片","name":"李阿姨","text":"看到这张照片就想起你妈妈年轻的时候，真好。","date":"2026-11-18"}"#
            let b64 = Data(payload.utf8).base64EncodedString()
            let raw = ShareExporter.replyPrefix + b64
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            var out = "no parse"
            if let r = ShareExporter.parseReply(raw) {
                out = "name=\(r.name) | content=\(r.content) | date=\(r.date)"
            }
            // 再测一次「微信转发时带说明文字」的情况
            var out2 = "no parse"
            if let r = ShareExporter.parseReply("转发给你的回信：\n" + raw + "\n谢谢！") {
                out2 = "name=\(r.name) | content=\(r.content)"
            }
            var out3 = "no parse"
            if let r = ShareExporter.parseReply("张阿姨：看到这张照片就想起你妈妈年轻的时候，真好。\n那年她还在纺织厂。") {
                out3 = "name=\(r.name) | content=\(r.content)"
            }
            var out4 = "no parse"
            if let r = ShareExporter.parseReply("看到这张照片，我眼泪都下来了。") {
                out4 = "name=\(r.name) | content=\(r.content)"
            }
            try? ([out, "---", out2, "---", out3, "---", out4].joined(separator: "\n")).write(to: docs.appendingPathComponent("debug-reply.txt"),
                                                  atomically: true, encoding: .utf8)
        }

        if args.contains("debug-share") {
            let persons = (try? context.fetch(FetchDescriptor<Person>())) ?? []
            if let person = persons.first(where: { !$0.isDemo }),
               let photo = person.photos.sorted(by: { $0.sortOrder < $1.sortOrder }).first {
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                if let page = ShareExporter.makePage(photo: photo, person: person, personID: person.id) {
                    try? FileManager.default.removeItem(at: docs.appendingPathComponent("debug-share.html"))
                    try? FileManager.default.copyItem(at: page, to: docs.appendingPathComponent("debug-share.html"))
                }
                if let card = ShareExporter.makeCard(photo: photo, person: person, personID: person.id),
                   let cardURL = ShareExporter.writeCard(card, person: person, caption: photo.caption) {
                    try? FileManager.default.removeItem(at: docs.appendingPathComponent("debug-card.jpg"))
                    try? FileManager.default.copyItem(at: cardURL, to: docs.appendingPathComponent("debug-card.jpg"))
                }
                if let pdf = ShareExporter.makePhotoPDF(photo: photo, person: person, personID: person.id) {
                    try? FileManager.default.removeItem(at: docs.appendingPathComponent("debug-page.pdf"))
                    try? FileManager.default.copyItem(at: pdf, to: docs.appendingPathComponent("debug-page.pdf"))
                }
                if let noteImg = ShareExporter.makeNoteCard(person: person),
                   let data = noteImg.jpegData(compressionQuality: 0.9) {
                    try? data.write(to: docs.appendingPathComponent("debug-note.jpg"))
                }
            }
        }

        if args.contains("debug-set-bgm") {
            let persons = (try? context.fetch(FetchDescriptor<Person>())) ?? []
            if let person = persons.first(where: { !$0.isDemo }) {
                if person.bgmFileName == nil,
                   let demo = Bundle.main.url(forResource: "bgm_demo", withExtension: "m4a"),
                   let name = MediaStore.saveAudioFile(from: demo, personID: person.id) {
                    person.bgmFileName = name
                }
                person.bgmTitle = "岁月回声（原站默认曲）"
                try? context.save()
            }
        }
    }

    /// DEBUG：档案包 导出→删档→导入 闭环自检，前后快照写入 Documents/debug-roundtrip.txt
    @MainActor
    private func debugBackupRoundtrip() {
        guard ProcessInfo.processInfo.arguments.contains("debug-backup-roundtrip") else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let reportURL = docs.appendingPathComponent("debug-roundtrip.txt")

        func snapshot(_ person: Person) -> [String] {
            var lines: [String] = []
            lines.append("name=\(person.name)")
            let unassigned = person.photos.filter { $0.node == nil && $0.taggedNodeIDs.isEmpty }.count
            lines.append("photos=\(person.photos.count) unassigned=\(unassigned) voices=\(person.voiceNotes.count) messages=\(person.messages.count)")
            let vp = person.voiceNotes.filter { $0.scope == .person }.count
            let vn = person.voiceNotes.filter { $0.scope == .node }.count
            let vph = person.voiceNotes.filter { $0.scope == .photo }.count
            let pv = person.photos.filter { $0.audioFileName != nil }.count
            lines.append("voices person=\(vp) node=\(vn) photo=\(vph) | photoVoices=\(pv)")
            lines.append("bgm=\(person.bgmFileName ?? "nil") title=\(person.bgmTitle ?? "nil")")
            for node in person.nodes.sorted(by: { Node.displaysBefore($0, $1) }) {
                let count = person.photos.filter { $0.belongs(to: node) }.count
                lines.append("node[\(node.name)]=\(count)")
            }
            return lines
        }

        let persons = (try? context.fetch(FetchDescriptor<Person>())) ?? []
        guard !persons.isEmpty else {
            try? "no person".write(to: reportURL, atomically: true, encoding: .utf8)
            return
        }

        // debug-multitag：给第一份档案的第一张照片额外挂到第二个章节，验证多章节标签还原
        if ProcessInfo.processInfo.arguments.contains("debug-multitag"),
           let p = persons.first,
           let n1 = p.nodes.first,
           let n2 = p.nodes.dropFirst().first,
           let photo = p.photos.first {
            photo.node = n1
            photo.setTaggedNodes([n1, n2])
            try? context.save()
        }

        var sections: [String] = []
        for person in persons {
            let name = person.name
            let before = snapshot(person)

            guard let archiveURL = ArchiveExporter.makeArchive(for: person) else {
                sections.append("=== \(name) ===\nexport failed")
                continue
            }

            let pid = person.id
            MediaStore.deleteFolder(for: pid)
            context.delete(person)
            try? context.save()

            let outcome = try? ArchiveImporter.importArchive(at: archiveURL, context: context)

            let afterPersons = (try? context.fetch(FetchDescriptor<Person>())) ?? []
            let restored = afterPersons.first { $0.name == name }
            let after = restored.map { snapshot($0) } ?? ["import failed / not found"]

            var section = "=== \(name) ===\nBEFORE\n" + before.joined(separator: "\n")
                + "\n\nAFTER\n" + after.joined(separator: "\n")
            if let o = outcome {
                section += "\noutcome: \(o.nodeCount) nodes, \(o.photoCount) photos, \(o.skippedPhotos) skipped, \(o.voiceCount) voices, \(o.skippedVoices) voice missing, \(o.messageCount) messages"
            }
            sections.append(section)
        }

        try? sections.joined(separator: "\n\n---\n").write(to: reportURL, atomically: true, encoding: .utf8)
    }

    /// DEBUG：同源重复导入自检——不删档，把首份非 demo 档案导出后再次导入，核对是否被跳过
    @MainActor
    private func debugDuplicateCheck() {
        guard ProcessInfo.processInfo.arguments.contains("debug-duplicate") else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let reportURL = docs.appendingPathComponent("debug-duplicate.txt")

        let persons = (try? context.fetch(FetchDescriptor<Person>())) ?? []
        guard let person = persons.first(where: { !$0.isDemo }) ?? persons.first else {
            try? "no person".write(to: reportURL, atomically: true, encoding: .utf8)
            return
        }
        let beforeCount = persons.count
        guard let archiveURL = ArchiveExporter.makeArchive(for: person) else {
            try? "export failed".write(to: reportURL, atomically: true, encoding: .utf8)
            return
        }

        let outcome = try? ArchiveImporter.importArchive(at: archiveURL, context: context)
        let afterCount = (try? context.fetch(FetchDescriptor<Person>()))?.count ?? 0

        var report = "before=\(beforeCount) after=\(afterCount)"
        if let o = outcome {
            report += "\nduplicateSkipped=\(o.duplicateSkipped) sameName=\(o.sameNameExists) photos=\(o.photoCount)"
        }
        try? report.write(to: reportURL, atomically: true, encoding: .utf8)
    }
    #endif
}

// MARK: - 编辑模式（子女使用）

struct EditorRootView: View {
    @State private var selected = 0
    @AppStorage("bgmEnabled") private var bgmEnabled = true

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if selected == 0 {
                    NavigationStack { LibraryView() }
                } else {
                    NavigationStack {
                        SettingsView()
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button { selected = 0 } label: {
                                        Image(systemName: "chevron.left")
                                            .font(.system(size: 17, weight: .semibold))
                                    }
                                }
                            }
                    }
                }
            }

            VStack(spacing: 14) {
                if selected == 0 {
                    fab("gearshape", active: false) { selected = 1 }
                }
                fab(bgmEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill", active: bgmEnabled) {
                    bgmEnabled.toggle()
                    if !bgmEnabled {
                        BGMManager.shared.stop()
                    }
                }
            }
            .padding(.trailing, 18)
            .padding(.bottom, 24)
        }
    }

    private func fab(_ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(active ? Color.white : Color.primary)
                .frame(width: 52, height: 52)
                .background(active ? Color.brown : Color(.secondarySystemBackground), in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 长辈浏览模式（超大字号、只读）

struct ReaderRootView: View {
    var body: some View {
        NavigationStack {
            LibraryView(isReader: true)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            SettingsView()
                        } label: {
                            Image(systemName: "gearshape")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
        }
    }
}
