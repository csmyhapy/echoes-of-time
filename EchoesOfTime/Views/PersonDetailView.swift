//
//  PersonDetailView.swift
//  EchoesOfTime
//
//  人物档案详情：时间线（章节 + 照片）
//

import SwiftUI
import SwiftData

struct PersonDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    let person: Person
    var isReader: Bool = false

    @State private var showingEditPerson = false
    @State private var showingNewNode = false
    @State private var editingNode: Node?
    @State private var showVoiceRecorder = false
    @State private var exportItem: ExportItem?
    @State private var showExportError = false
    @State private var orderWarning: String?
    @State private var storyExpanded = false
    @State private var timelineExpanded = false
    @State private var showingPaywall = false
    @AppStorage("bgmEnabled") private var bgmEnabled = true

    // MARK: - 背景音乐开关（仅人物页有音乐；开关位于底部栏）

    private var sortedNodes: [Node] {
        // 与 PDF 目录共用同一套排序（Node.displaysBefore），保证 App 显示顺序 = PDF 目录顺序
        person.nodes.filter { $0.isVisible }.sorted { Node.displaysBefore($0, $1) }
    }

    /// 导出前章节顺序检查：返回需提醒的问题文本，无问题返回 nil
    /// 检测：起始年相同的并列章节；纯年代兜底模式下的年代倒退
    private var chapterOrderIssue: String? {
        let nodes = sortedNodes
        guard nodes.count >= 2 else { return nil }

        let order = orderWarningText

        // 同年并列：起始年相同的章节成组
        var sameYear = [String]()
        let groups = Dictionary(grouping: nodes, by: { $0.displayStartYear })
        for (year, group) in groups where group.count >= 2 {
            let names = group.map { $0.name }.joined(separator: order.nameSep)
            sameYear.append("\(year)\(order.yearSuffix)：\(names)")
        }

        // 仅当没有手动顺序（sortOrder/webOrder 全0，纯按年代排）时检查年代倒退
        var regress = [String]()
        if nodes.allSatisfy({ $0.sortOrder == 0 && $0.webOrder == 0 }) {
            for i in 1..<nodes.count where nodes[i].displayStartYear < nodes[i - 1].displayStartYear {
                regress.append("\(nodes[i - 1].name) → \(nodes[i].name)")
            }
        }

        if sameYear.isEmpty && regress.isEmpty { return nil }
        var parts = [String]()
        if !sameYear.isEmpty { parts.append(order.sameTitle + sameYear.joined(separator: order.itemSep)) }
        if !regress.isEmpty { parts.append(order.regTitle + regress.joined(separator: order.itemSep)) }
        return parts.joined(separator: "\n")
    }

    /// 章节顺序提醒的分语言模板
    private var orderWarningText: (yearSuffix: String, nameSep: String, itemSep: String, sameTitle: String, regTitle: String) {
        switch appState.language {
        case .zhHans:
            return ("年", "、", "；", "起始年相同（按创建先后排列）：", "年代排列倒退：")
        case .zhTW, .zhHK:
            return ("年", "、", "；", "起始年相同（按建立先後排列）：", "年代排列倒退：")
        default:
            return ("", ", ", "; ", "Same start year (ordered by creation): ", "Chronological regression: ")
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                coverBlock
                infoBlock
                summaryBlock

                if !person.story.isEmpty {
                    storySection
                }

                voiceSection

                timelineSection

                MessageSection(person: person, isReader: isReader)

                overviewCard
            }
            .padding(20)
            .readableCentered()
        }

        if !isReader {
            NavigationLink {
                PhotoLibraryView(person: person)
            } label: {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Color.brown, in: Circle())
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
            }
            .padding(.trailing, 18)
            .padding(.bottom, 150)
        }
        }
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isReader {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.edit") { showingEditPerson = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if PDFExporter.featureEnabled {
                            Button {
                                exportPDF()
                            } label: {
                                Label("export.pdf", systemImage: "doc.richtext")
                            }
                        }
                        Button {
                            exportArchive()
                        } label: {
                            Label("export.archive", systemImage: "archivebox")
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .sheet(isPresented: $showingEditPerson) {
            PersonEditView(person: person)
        }
        .sheet(isPresented: $showingNewNode) {
            NodeEditView(person: person, node: nil)
        }
        .sheet(item: $editingNode) { node in
            NodeEditView(person: person, node: node)
        }
        .sheet(isPresented: $showVoiceRecorder) {
            RecorderSheet(personID: person.id, titleKey: "recorder.person.title") { name, duration in
                saveVoice(fileName: name, duration: duration)
            }
        }
        .sheet(item: $exportItem) { item in
            ActivityView(url: item.url)
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallView()
        }
        .alert("export.failed", isPresented: $showExportError) {
            Button("common.save", role: .cancel) {}
        }
        .alert("chapter.order.reminder", isPresented: Binding(get: { orderWarning != nil }, set: { if !$0 { orderWarning = nil } })) {
            Button("chapter.order.proceed") { orderWarning = nil; performExportPDF() }
            Button("common.cancel", role: .cancel) { orderWarning = nil }
        } message: {
            Text(orderWarning ?? "")
        }
        .onAppear {
            if bgmEnabled {
                BGMManager.shared.play(fileName: person.bgmFileName, personID: person.id)
            }
        }
        // 注意：push 到节点/照片页时不在此停止，保持背景音乐连续；
        // 返回藏书列表由 LibraryView 统一停止。
        .onChange(of: showVoiceRecorder) { _, isShowing in
            if isShowing {
                BGMManager.shared.stop()
            } else if bgmEnabled {
                BGMManager.shared.play(fileName: person.bgmFileName, personID: person.id)
            }
        }
    }

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("person.section.timeline")
                    .font(.system(size: isReader ? 26 : 20, weight: .semibold))
                Spacer()
                if !isReader {
                    Button {
                        if PurchaseManager.shared.canAddNode(currentCount: person.nodes.count) {
                            showingNewNode = true
                        } else {
                            showingPaywall = true
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.brown)
                    }
                    .buttonStyle(.borderless)
                }
            }

            if !isReader && !sortedNodes.isEmpty {
                Text("chapter.menu.hint")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            if sortedNodes.isEmpty {
                Text("person.empty.nodes")
                    .font(.system(size: isReader ? 22 : 15))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(visibleNodes) { node in
                    NavigationLink {
                        NodeDetailView(node: node, isReader: isReader)
                    } label: {
                        NodeCard(
                            node: node,
                            personID: person.id,
                            large: isReader,
                            trailingMenu: isReader ? nil : AnyView(chapterMenu(for: node))
                        )
                    }
                    .buttonStyle(.plain)
                }

                if sortedNodes.count > 3 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { timelineExpanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(timelineMoreText)
                            Image(systemName: timelineExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .font(.system(size: isReader ? 18 : 14, weight: .medium))
                        .foregroundStyle(.brown)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    /// 时间线默认只显示前 3 章，展开看全部
    private var visibleNodes: [Node] {
        timelineExpanded ? sortedNodes : Array(sortedNodes.prefix(3))
    }

    private var timelineMoreText: String {
        let hidden = max(0, sortedNodes.count - 3)
        switch appState.language {
        case .zhHans:
            return timelineExpanded ? "收起" : "展开全部 \(sortedNodes.count) 个章节（还有 \(hidden) 个）"
        case .zhTW, .zhHK:
            return timelineExpanded ? "收起" : "展開全部 \(sortedNodes.count) 個章節（還有 \(hidden) 個）"
        default:
            return timelineExpanded ? "Show less" : "Show all \(sortedNodes.count) chapters"
        }
    }

    // MARK: - 人生故事（折叠）

    private var storySection: some View {
        let body = ArchiveText.parse(person.story)
        let expanded = isReader || storyExpanded
        return VStack(alignment: .leading, spacing: 10) {
            Text("person.section.story")
                .font(.system(size: isReader ? 26 : 20, weight: .semibold))

            ArchiveParagraphView(
                paragraphs: body.paragraphs,
                expanded: expanded,
                fontSize: isReader ? 24 : 16,
                lineSpacing: 6
            )

            if body.hasSignature && expanded {
                signatureBlock(body)
            }

            if !isReader {
                Button(storyExpanded ? "person.story.collapse" : "person.story.expand") {
                    withAnimation(.easeInOut(duration: 0.2)) { storyExpanded.toggle() }
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.brown)
                .buttonStyle(.borderless)
            }
        }
    }

    /// 落款：分隔线 + 署名，整体右对齐
    private func signatureBlock(_ body: ArchiveText.Body) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            if !body.separator.isEmpty {
                Text(body.separator)
                    .font(.system(size: isReader ? 15 : 12))
                    .foregroundStyle(.secondary)
            }
            Text(body.signature)
                .font(.system(size: isReader ? 18 : 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, 2)
    }

    // MARK: - 人物旁白

    private var personVoiceNote: VoiceNote? {
        person.voiceNotes.first { $0.scope == .person }
    }

    private var voiceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("person.voice.title")
                    .font(.system(size: isReader ? 26 : 18, weight: .semibold))
                Spacer()
                if !isReader {
                    Button {
                        if personVoiceNote != nil
                            || PurchaseManager.shared.canAddVoice(currentCount: person.voiceNotes.count) {
                            showVoiceRecorder = true
                        } else {
                            showingPaywall = true
                        }
                    } label: {
                        Label("voice.record", systemImage: "mic.circle.fill")
                            .font(.system(size: isReader ? 22 : 15))
                    }
                    .buttonStyle(.borderless)
                }
            }

            if let note = personVoiceNote {
                VoiceNotePlayButton(fileName: note.audioFileName, personID: person.id)
            } else {
                Text("voice.empty")
                    .font(.system(size: isReader ? 20 : 14))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func saveVoice(fileName: String, duration: Int) {
        if let existing = personVoiceNote {
            MediaStore.deleteFile(fileName: existing.audioFileName, personID: person.id)
            existing.audioFileName = fileName
            existing.duration = duration
        } else {
            let note = VoiceNote(scope: .person, audioFileName: fileName, duration: duration)
            note.person = person
            context.insert(note)
        }
        try? context.save()
    }

    // MARK: - 导出

    private func exportPDF() {
        guard PurchaseManager.shared.canExport else { showingPaywall = true; return }
        if let issue = chapterOrderIssue {
            orderWarning = issue   // 顺序存疑，先提醒，确认后再导出
            return
        }
        performExportPDF()
    }

    private func performExportPDF() {
        if let url = PDFExporter.makePDF(for: person) {
            exportItem = ExportItem(url: url)
        } else {
            showExportError = true
        }
    }

    private func exportArchive() {
        guard PurchaseManager.shared.canExport else { showingPaywall = true; return }
        if let url = ArchiveExporter.makeArchive(for: person) {
            exportItem = ExportItem(url: url)
        } else {
            showExportError = true
        }
    }

    private func delete(_ node: Node) {
        context.delete(node)
        try? context.save()
    }

    /// 上移(-1)/下移(+1)一个章节：在展示序列里与相邻交换，整组重写连续 sortOrder；App列表与PDF目录都按 sortOrder 优先
    private func moveNode(_ node: Node, direction: Int) {
        var arr = sortedNodes
        guard let i = arr.firstIndex(of: node) else { return }
        let j = i + direction
        guard arr.indices.contains(j) else { return }
        arr.swapAt(i, j)
        for (k, n) in arr.enumerated() { n.sortOrder = k }
        try? context.save()
    }

    /// 章节卡片右侧竖排三点菜单（对齐安卓）：编辑 / 上移 / 下移 / 删除
    @ViewBuilder
    private func chapterMenu(for node: Node) -> some View {
        let idx = sortedNodes.firstIndex(of: node) ?? 0
        Menu {
            Button("common.edit") { editingNode = node }
            Button("chapter.move.up") { moveNode(node, direction: -1) }
                .disabled(idx == 0)
            Button("chapter.move.down") { moveNode(node, direction: 1) }
                .disabled(idx == sortedNodes.count - 1)
            Button("common.delete", role: .destructive) { delete(node) }
        } label: {
            VStack(spacing: 3) {
                Circle().fill(Color.secondary).frame(width: 5, height: 5)
                Circle().fill(Color.secondary).frame(width: 5, height: 5)
                Circle().fill(Color.secondary).frame(width: 5, height: 5)
            }
            .frame(width: 28, height: 44)
            .contentShape(Rectangle())
        }
    }

    private var coverBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if let img = MediaStore.loadImage(fileName: person.resolvedCoverFileName, personID: person.id) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [Color.brown.opacity(0.35), Color.brown.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: 48))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: isReader ? 260 : 200)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private var infoBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
                Text(person.name)
                    .font(.system(size: isReader ? 32 : 26, weight: .bold))

                HStack(alignment: .center, spacing: 10) {
                    if !person.birthYear.isEmpty {
                        Text(person.birthYear)
                            .font(.system(size: isReader ? 20 : 15))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    statsRow
                }

                if let title = person.bgmTitle, !title.isEmpty {
                    Label(title, systemImage: "music.note")
                        .font(.system(size: isReader ? 16 : 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
        }
    }

    private var summaryBlock: some View {
        Group {
            if !person.summary.isEmpty {
                Text(ArchiveText.inline(person.summary))
                    .font(.system(size: isReader ? 22 : 15))
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, isReader ? 44 : 30)
            }
        }
    }

    // MARK: - 创作进度与统计概览卡

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("progress.title")
                    .font(.system(size: isReader ? 22 : 17, weight: .semibold))
                Spacer()
                Text("\(progressPercent)%")
                    .font(.system(size: isReader ? 24 : 20, weight: .bold))
                    .foregroundStyle(.brown)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.brown.opacity(0.15))
                    Capsule().fill(Color.brown)
                        .frame(width: max(0, geo.size.width * CGFloat(progressPercent) / 100))
                }
            }
            .frame(height: 8)

            ForEach(Array(progressItems.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 8) {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(item.done ? Color.brown : Color.secondary.opacity(0.5))
                        .font(.system(size: 15))
                    Text(item.title)
                        .font(.system(size: isReader ? 18 : 14))
                        .foregroundStyle(item.done ? .primary : .secondary)
                }
            }

            HStack(spacing: 28) {
                statBlock("\(totalChars)", "stats.chars")
                statBlock(audioDurationText, "stats.audio")
            }
            .padding(.top, 2)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func statBlock(_ value: String, _ key: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: isReader ? 22 : 19, weight: .bold))
                .foregroundStyle(.brown)
            Text(key)
                .font(.system(size: isReader ? 15 : 12))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 统计与创作进度

    /// 全册总字数：人生故事 + 各章节故事/简介 + 各照片说明/故事
    private var totalChars: Int {
        var n = person.story.count
        for node in person.nodes {
            n += node.story.count + node.summary.count
        }
        for photo in person.photos {
            n += photo.caption.count + photo.story.count
        }
        return n
    }

    /// 全部语音旁白总时长（秒）
    private var totalAudioSeconds: Int {
        person.voiceNotes.reduce(0) { $0 + $1.duration }
    }

    /// 音频时长 mm:ss / 超过1小时用 h:mm
    private var audioDurationText: String {
        let s = totalAudioSeconds
        if s <= 0 { return "0:00" }
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%d:%02d", m, sec)
    }

    /// 创作进度：简介 / 人生故事 / 至少一章 / 至少一张照片 / 人生旁白，各占 20%
    private var progressItems: [(done: Bool, title: LocalizedStringKey)] {
        [
            (!person.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "progress.item.summary"),
            (!person.story.isEmpty, "progress.item.story"),
            (!sortedNodes.isEmpty, "progress.item.chapter"),
            (!person.photos.isEmpty, "progress.item.photo"),
            (personVoiceNote != nil, "progress.item.voice")
        ]
    }

    private var progressPercent: Int {
        progressItems.filter(\.done).count * 20
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            statValue(person.nodes.count, "unit.chapters")

            if isReader {
                statValue(person.photos.count, "unit.photos")
            } else {
                NavigationLink {
                    PhotoLibraryView(person: person)
                } label: {
                    HStack(spacing: 2) {
                        statValue(person.photos.count, "unit.photos")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.brown.opacity(0.72))
                    }
                }
                .buttonStyle(.plain)
            }

            statValue(person.messages.filter { !$0.isDeleted }.count, "unit.messages")
        }
    }

    private func statValue(_ count: Int, _ key: LocalizedStringKey) -> some View {
        (Text("\(count) ").foregroundColor(.brown) + Text(key).foregroundColor(.brown.opacity(0.72)))
            .font(.system(size: isReader ? 18 : 13, weight: .medium))
    }
}

struct NodeCard: View {
    let node: Node
    let personID: UUID
    var large: Bool = false
    var trailingMenu: AnyView? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Group {
                    if let img = MediaStore.thumbnailImage(fileName: node.resolvedCoverFileName, personID: personID) {
                        Image(uiImage: img).resizable().scaledToFill()
                    } else {
                        ZStack {
                            Color.brown.opacity(0.12)
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: large ? 28 : 20))
                                .foregroundStyle(.brown)
                        }
                    }
                }
                .frame(width: large ? 88 : 64, height: large ? 88 : 64)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 4) {
                    Text(node.name)
                        .font(.system(size: large ? 26 : 18, weight: .semibold))
                    if !node.yearRange.isEmpty {
                        Text(node.yearRange)
                            .font(.system(size: large ? 20 : 14))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let trailingMenu {
                    trailingMenu
                }
            }

            if !node.summary.isEmpty {
                Text(ArchiveText.inline(node.summary))
                    .font(.system(size: large ? 22 : 15))
                    .foregroundStyle(.secondary)
                    .lineSpacing(5)
            }
        }
        .padding(14)
        .background(Color.brown.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }
}
