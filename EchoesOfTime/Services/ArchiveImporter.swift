//
//  ArchiveImporter.swift
//  EchoesOfTime
//
//  导入档案包（.echosarchive.zip）：data.json + media/
//  包内为 Stored（无压缩）ZIP，读取后媒体落盘到 Media/<personID>/
//

import Foundation
import SwiftData
import Compression

// MARK: - 最小 ZIP 读取器（stored / deflate）

enum ZipReader {

    struct Entry {
        let name: String
        let data: Data
    }

    enum Failure: Error {
        case notZip
        case unsupportedCompression
        case corruptEntry
    }

    static func read(_ raw: Data) throws -> [Entry] {
        guard let eocd = findEOCD(raw) else { throw Failure.notZip }
        let count = Int(raw.u16(eocd + 10))
        let cdOffset = Int(raw.u32(eocd + 16))

        var entries: [Entry] = []
        var p = cdOffset

        for _ in 0..<count {
            guard p + 46 <= raw.count, raw.u32(p) == 0x0201_4B50 else { break }
            let method = raw.u16(p + 10)
            let compressedSize = Int(raw.u32(p + 20))
            let uncompressedSize = Int(raw.u32(p + 24))
            let nameLen = Int(raw.u16(p + 28))
            let extraLen = Int(raw.u16(p + 30))
            let commentLen = Int(raw.u16(p + 32))
            let localOffset = Int(raw.u32(p + 42))

            let nameStart = p + 46
            guard nameStart + nameLen <= raw.count else { break }
            let name = String(data: raw.subdata(in: nameStart..<(nameStart + nameLen)),
                              encoding: .utf8) ?? ""
            p = nameStart + nameLen + extraLen + commentLen

            guard method == 0 || method == 8 else { throw Failure.unsupportedCompression }
            guard localOffset + 30 <= raw.count, raw.u32(localOffset) == 0x0403_4B50 else { continue }

            let localNameLen = Int(raw.u16(localOffset + 26))
            let localExtraLen = Int(raw.u16(localOffset + 28))
            let start = localOffset + 30 + localNameLen + localExtraLen
            guard start >= 0, start + compressedSize <= raw.count else { continue }

            let src = raw.subdata(in: start..<(start + compressedSize))
            let data: Data
            switch method {
            case 0:
                data = src
            case 8:
                data = try inflateDeflate(src, expectedSize: uncompressedSize)
            default:
                throw Failure.unsupportedCompression
            }
            entries.append(Entry(name: name, data: data))
        }
        return entries
    }

    /// ZIP 方法 8 为 raw deflate（无 zlib 头），用 Compression 框架解压。
    private static func inflateDeflate(_ src: Data, expectedSize: Int) throws -> Data {
        let capacity = expectedSize > 0 ? expectedSize : max(1024, src.count * 8)
        var dst = Data(count: capacity)
        let dstLen = dst.count

        let written = dst.withUnsafeMutableBytes { dstRaw -> Int in
            src.withUnsafeBytes { srcRaw in
                guard let dstBase = dstRaw.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let srcBase = srcRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                // ZIP 方法 8 为 raw deflate；Compression 的 ZLIB 解码器可直接解裸 deflate 流
                return compression_decode_buffer(dstBase, dstLen,
                                                 srcBase, src.count,
                                                 nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { throw Failure.corruptEntry }
        dst.removeSubrange(written..<dst.count)
        return dst
    }

    private static func findEOCD(_ raw: Data) -> Int? {
        guard raw.count >= 22 else { return nil }
        let lower = max(0, raw.count - 65_558)
        var i = raw.count - 22
        while i >= lower {
            if raw.u32(i) == 0x0605_4B50 { return i }
            i -= 1
        }
        return nil
    }
}

private extension Data {
    func u16(_ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= count else { return 0 }
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self) }
    }

    func u32(_ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }
}

extension JSONDecoder {
    static var archive: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

// MARK: - 导入

enum ArchiveImporter {

    struct Outcome {
        let personName: String
        let nodeCount: Int
        let photoCount: Int
        let skippedPhotos: Int
        let voiceCount: Int
        let skippedVoices: Int
        let messageCount: Int
        /// 检测到同源档案已存在，本次跳过未导入
        let duplicateSkipped: Bool
        /// 已有同名（非同源）档案，提示用户留意重复
        let sameNameExists: Bool
        /// 封面文件缺失（人物封面 + 章节封面）
        let skippedCovers: Int
        /// 照片引用的语音文件缺失
        let skippedPhotoAudio: Int
        /// 媒体文件写盘失败的数量
        let mediaWriteFailed: Int
    }

    enum ImportError: LocalizedError {
        case missingData
        case unreadable

        var errorDescription: String? {
            switch self {
            case .missingData: return "This archive package has no data.json."
            case .unreadable: return "The archive package could not be read."
            }
        }
    }

    static func importArchive(at url: URL, context: ModelContext) throws -> Outcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let raw = try? Data(contentsOf: url) else { throw ImportError.unreadable }
        let entries = try ZipReader.read(raw)

        guard let jsonData = entries.first(where: { $0.name == "data.json" })?.data else {
            throw ImportError.missingData
        }
        let dto = try JSONDecoder.archive.decode(PersonArchiveDTO.self, from: jsonData)

        let existingPersons = (try? context.fetch(FetchDescriptor<Person>())) ?? []
        let sameNameExists = existingPersons.contains { !$0.isDemo && $0.name == dto.name }

        // 同源重复：包内原始档案 ID 已存在于本机 → 跳过，不新建、不落盘媒体
        if let sourceID = dto.personID, !sourceID.isEmpty,
           existingPersons.contains(where: { !$0.isDemo && $0.id.uuidString == sourceID }) {
            return Outcome(
                personName: dto.name,
                nodeCount: 0, photoCount: 0, skippedPhotos: 0,
                voiceCount: 0, skippedVoices: 0, messageCount: 0,
                duplicateSkipped: true, sameNameExists: true,
                skippedCovers: 0, skippedPhotoAudio: 0, mediaWriteFailed: 0
            )
        }

        var skippedCovers = 0
        var skippedPhotoAudio = 0
        var mediaWriteFailed = 0

        let person = Person(
            name: dto.name.isEmpty ? "Untitled" : ArchiveText.inline(dto.name),
            birthYear: ArchiveText.inline(dto.birthYear),
            summary: ArchiveText.inline(dto.summary),
            story: ArchiveText.clean(dto.story),
            createdAt: dto.createdAt ?? .now
        )
        context.insert(person)

        // 媒体落盘：兼容第三方包的 media/ 子目录，统一按文件名（basename）平铺；
        // 引用名以 basename 为准，包内重名文件落盘时追加序号避免覆盖
        let folder = MediaStore.folder(for: person.id)
        var writtenMedia: Set<String> = []
        var takenDiskNames: Set<String> = []
        for entry in entries where entry.name.hasPrefix("media/") {
            let rel = String(entry.name.dropFirst("media/".count))
            guard !rel.isEmpty else { continue }
            let baseName = (rel as NSString).lastPathComponent
            guard !baseName.isEmpty, !baseName.contains("/") else { continue }
            // 跳过空条目（0 字节），避免无效文件落盘
            guard !entry.data.isEmpty else { continue }
            var diskName = baseName
            if takenDiskNames.contains(diskName) {
                let stem = (baseName as NSString).deletingPathExtension
                let ext = (baseName as NSString).pathExtension
                var i = 2
                while takenDiskNames.contains("\(stem)-\(i).\(ext)") { i += 1 }
                diskName = "\(stem)-\(i).\(ext)"
            }
            do {
                try entry.data.write(to: folder.appendingPathComponent(diskName), options: .atomic)
                takenDiskNames.insert(diskName)
                // 同时记录引用名与实际磁盘名：重名改名后，按任一名字都能命中
                writtenMedia.insert(baseName)
                writtenMedia.insert(diskName)
            } catch {
                mediaWriteFailed += 1
                continue
            }
        }

        if let cover = dto.coverImageFileName {
            if writtenMedia.contains(cover) {
                person.coverImageFileName = cover
            } else {
                skippedCovers += 1
            }
        }
        // BGM：优先还原自定义曲；旧包 / 无自定义曲时回退内置示例曲，保持默认氛围
        if let bgm = dto.bgmFileName, writtenMedia.contains(bgm) {
            person.bgmFileName = bgm
            person.bgmTitle = dto.bgmTitle
        } else {
            person.bgmFileName = "bgm_demo.m4a"
            person.bgmTitle = dto.bgmTitle
        }

        // 章节：先全部建好，建立包内 ID → 新节点映射
        var nodeByID: [String: Node] = [:]
        var nodeByWebID: [Int: Node] = [:]
        var nodeByName: [String: Node] = [:]

        for nodeDTO in dto.nodes {
            let nodeCover = nodeDTO.coverImageFileName.flatMap { writtenMedia.contains($0) ? $0 : nil }
            if nodeDTO.coverImageFileName != nil, nodeCover == nil { skippedCovers += 1 }
            let node = Node(
                name: ArchiveText.inline(nodeDTO.name),
                yearRange: ArchiveText.inline(nodeDTO.yearRange),
                summary: ArchiveText.inline(nodeDTO.summary),
                story: ArchiveText.clean(nodeDTO.story),
                coverImageFileName: nodeCover,
                sortOrder: nodeDTO.sortOrder,
                isVisible: nodeDTO.isVisible,
                createdAt: nodeDTO.createdAt ?? .now
            )
            node.person = person
            node.webOrder = nodeDTO.webOrder ?? nodeDTO.webID ?? 0
            context.insert(node)
            if let sid = nodeDTO.id, !sid.isEmpty { nodeByID[sid] = node }
            if nodeByName[nodeDTO.name] == nil { nodeByName[nodeDTO.name] = node }
            if let webID = nodeDTO.webID { nodeByWebID[webID] = node }
        }

        // 收集照片 DTO：新格式读全集；旧包回退到节点内嵌 + 未分配
        var photoDTOs: [PhotoArchiveDTO] = []
        var seenPhotoFiles: Set<String> = []
        func addPhotoDTO(_ d: PhotoArchiveDTO) {
            guard !seenPhotoFiles.contains(d.imageFileName) else { return }
            seenPhotoFiles.insert(d.imageFileName)
            photoDTOs.append(d)
        }
        if let full = dto.photos {
            full.forEach(addPhotoDTO)
        } else {
            for n in dto.nodes { n.photos.forEach(addPhotoDTO) }
            (dto.unassignedPhotos ?? []).forEach(addPhotoDTO)
        }

        var photoByID: [String: Photo] = [:]
        var photoByFileName: [String: Photo] = [:]
        var photoByCaption: [String: Photo] = [:]
        var photoTotal = 0
        var skipped = 0

        /// 解析照片归属章节：稳定 nodeIDs 优先，网站 webNodeIDs 次之，主章节兜底
        func mappedNodes(for photoDTO: PhotoArchiveDTO, fallbackPrimary: Node?) -> [Node] {
            var nodes: [Node] = []
            var seen = Set<UUID>()
            func append(_ n: Node?) {
                guard let n, !seen.contains(n.id) else { return }
                seen.insert(n.id); nodes.append(n)
            }
            if let ids = photoDTO.nodeIDs {
                for sid in ids { append(nodeByID[sid]) }
            }
            if nodes.isEmpty {
                (photoDTO.webNodeIDs ?? []).compactMap { nodeByWebID[$0] }.forEach { append($0) }
            }
            if nodes.isEmpty, let fallbackPrimary { append(fallbackPrimary) }
            return nodes
        }

        func makePhoto(_ photoDTO: PhotoArchiveDTO, fallbackPrimary: Node?) -> Bool {
            guard writtenMedia.contains(photoDTO.imageFileName) else { return false }
            let mapped = mappedNodes(for: photoDTO, fallbackPrimary: fallbackPrimary)
            let primary = photoDTO.primaryNodeID.flatMap { nodeByID[$0] } ?? mapped.first ?? fallbackPrimary

            let photoAudio = photoDTO.audioFileName.flatMap { writtenMedia.contains($0) ? $0 : nil }
            if photoDTO.audioFileName != nil, photoAudio == nil { skippedPhotoAudio += 1 }

            let photo = Photo(
                imageFileName: photoDTO.imageFileName,
                audioFileName: photoAudio,
                caption: ArchiveText.inline(photoDTO.caption),
                story: ArchiveText.clean(photoDTO.story),
                tags: "",
                sortOrder: photoDTO.sortOrder,
                pairWithNext: photoDTO.pairWithNext ?? false,
                createdAt: photoDTO.createdAt ?? .now
            )
            photo.person = person
            photo.node = primary
            photo.setTaggedNodes(mapped)
            context.insert(photo)

            if let sid = photoDTO.id, !sid.isEmpty { photoByID[sid] = photo }
            if photoByFileName[photo.imageFileName] == nil { photoByFileName[photo.imageFileName] = photo }
            if !photoDTO.caption.isEmpty, photoByCaption[photoDTO.caption] == nil {
                photoByCaption[photoDTO.caption] = photo
            }
            return true
        }

        // 旧内嵌路径：节点快照需要按文件名回查主章节；全集路径由 DTO 自身给出归属
        var fallbackByFileName: [String: Node] = [:]
        if dto.photos == nil {
            for nodeDTO in dto.nodes {
                guard let node = nodeByName[nodeDTO.name] else { continue }
                for p in nodeDTO.photos { fallbackByFileName[p.imageFileName] = node }
            }
        }

        for photoDTO in photoDTOs {
            let fallback = fallbackByFileName[photoDTO.imageFileName]
            if makePhoto(photoDTO, fallbackPrimary: fallback) { photoTotal += 1 } else { skipped += 1 }
        }

        // 语音旁白：人物级 / 章节级 / 照片级，按 scope 重新映射目标
        var voiceTotal = 0
        var skippedVoices = 0
        for voiceDTO in dto.voiceNotes {
            guard writtenMedia.contains(voiceDTO.audioFileName) else { skippedVoices += 1; continue }
            let note = VoiceNote(
                scope: VoiceNoteScope(rawValue: voiceDTO.scope) ?? .person,
                audioFileName: voiceDTO.audioFileName,
                duration: voiceDTO.duration,
                createdAt: voiceDTO.createdAt ?? .now
            )
            note.person = person
            switch note.scope {
            case .person:
                note.targetID = nil
            case .node:
                note.targetID = voiceDTO.targetID.flatMap { nodeByID[$0]?.id }
            case .photo:
                note.targetID = voiceDTO.targetID.flatMap { photoByID[$0]?.id }
                    ?? photoByFileName[voiceDTO.targetID ?? ""]?.id
            }
            context.insert(note)
            voiceTotal += 1
        }

        // 留言：先建对象与 ID 映射，再回填回复层级与章节 / 照片关联
        var messageByID: [String: Message] = [:]
        var messageTotal = 0
        for msgDTO in dto.messages where !msgDTO.content.isEmpty {
            let message = Message(
                userName: ArchiveText.inline(msgDTO.userName),
                content: ArchiveText.clean(msgDTO.content),
                role: msgDTO.role,
                createdAt: msgDTO.createdAt ?? .now
            )
            message.person = person
            // 章节关联：稳定 ID 优先，名称兜底
            if let sid = msgDTO.nodeID, let node = nodeByID[sid] {
                message.node = node
            } else if let nodeName = msgDTO.nodeName, let node = nodeByName[nodeName] {
                message.node = node
            }
            // 照片关联：稳定 ID 优先，caption 兜底
            if let pid = msgDTO.photoID, let photo = photoByID[pid] {
                message.photo = photo
            } else if let caption = msgDTO.photoCaption, let photo = photoByCaption[caption] {
                message.photo = photo
            }
            context.insert(message)
            if let sid = msgDTO.id, !sid.isEmpty { messageByID[sid] = message }
            messageTotal += 1
        }
        // 回填 parentID（回复层级）
        for msgDTO in dto.messages {
            guard let sid = msgDTO.id, let message = messageByID[sid],
                  let parentSID = msgDTO.parentID,
                  let parent = messageByID[parentSID] else { continue }
            message.parentID = parent.id
        }

        do {
            try context.save()
        } catch {
            // 回滚：保存失败时删除已落盘媒体与已插入的半档案，避免残留脏数据
            MediaStore.deleteFolder(for: person.id)
            context.delete(person)
            try? context.save()
            throw error
        }

        return Outcome(
            personName: person.name,
            nodeCount: dto.nodes.count,
            photoCount: photoTotal,
            skippedPhotos: skipped,
            voiceCount: voiceTotal,
            skippedVoices: skippedVoices,
            messageCount: messageTotal,
            duplicateSkipped: false,
            sameNameExists: sameNameExists,
            skippedCovers: skippedCovers,
            skippedPhotoAudio: skippedPhotoAudio,
            mediaWriteFailed: mediaWriteFailed
        )
    }
}
