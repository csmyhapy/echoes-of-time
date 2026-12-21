//
//  ArchiveExporter.swift
//  EchoesOfTime
//
//  导出档案包：data.json + media/ 打成一个 .echosarchive.zip。
//  该格式同时作为 P6「从网站迁移」的导入格式。
//

import Foundation

enum ArchiveExporter {

    static func makeArchive(for person: Person) -> URL? {
        guard let json = try? JSONEncoder.archive.encode(makeDTO(for: person)) else { return nil }

        var entries: [(String, Data)] = [("data.json", json)]

        let folder = MediaStore.folder(for: person.id)
        if let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            // 递归遍历（兼容目录下可能存在的子目录），包内保留相对路径
            var stack: [URL] = files
            while let dir = stack.popLast() {
                let values = try? dir.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                if values?.isDirectory == true {
                    if let sub = try? FileManager.default.contentsOfDirectory(
                        at: dir,
                        includingPropertiesForKeys: [.isDirectoryKey],
                        options: [.skipsHiddenFiles]
                    ) {
                        stack.append(contentsOf: sub)
                    }
                    continue
                }
                guard FileManager.default.fileExists(atPath: dir.path) else { continue }
                guard let data = try? Data(contentsOf: dir), !data.isEmpty else { continue }
                let rel = dir.path.replacingOccurrences(of: folder.path + "/", with: "")
                entries.append(("media/" + rel, data))
            }
        }

        let zipData = ZipWriter.make(entries: entries)
        let name = PDFExporter.safeFileName(person.name)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name).echosarchive.zip")
        do {
            try zipData.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - DTO

    private static func makeDTO(for person: Person) -> PersonArchiveDTO {
        let sortedNodes = person.nodes.sorted { $0.sortOrder < $1.sortOrder }

        // 节点：包内 ID 直接用本机 UUID 字符串，导入后按 ID 重映射章节关联
        let nodes = sortedNodes.map { node in
            NodeArchiveDTO(
                id: node.id.uuidString,
                name: node.name,
                yearRange: node.yearRange,
                summary: node.summary,
                story: node.story,
                coverImageFileName: node.coverImageFileName,
                sortOrder: node.sortOrder,
                webOrder: node.webOrder,
                isVisible: node.isVisible,
                createdAt: node.createdAt,
                photos: []
            )
        }

        // 照片全集：以 person.photos 为准、按文件名去重，避免只按主章节关系漏照片
        var seenFileNames: Set<String> = []
        var allPhotos: [PhotoArchiveDTO] = []
        var unassigned: [PhotoArchiveDTO] = []

        for photo in person.photos.sorted(by: { $0.sortOrder < $1.sortOrder }) {
            if seenFileNames.contains(photo.imageFileName) { continue }
            seenFileNames.insert(photo.imageFileName)

            // 归属章节 = 主章节 + 标签章节，去重后用包内 ID 列出
            var nodeIDs: [String] = []
            if let main = photo.node?.id.uuidString { nodeIDs.append(main) }
            nodeIDs.append(contentsOf: photo.taggedNodeIDs.map { $0.uuidString })
            nodeIDs = Array(Set(nodeIDs))

            let dto = PhotoArchiveDTO(
                id: photo.id.uuidString,
                imageFileName: photo.imageFileName,
                audioFileName: photo.audioFileName,
                caption: photo.caption,
                story: photo.story,
                tags: photo.tags,
                nodeIDs: nodeIDs,
                primaryNodeID: photo.node?.id.uuidString,
                sortOrder: photo.sortOrder,
                pairWithNext: photo.pairWithNext,
                createdAt: photo.createdAt
            )
            allPhotos.append(dto)
            if nodeIDs.isEmpty { unassigned.append(dto) }
        }

        // 节点内嵌 photos 留空：新格式照片全集在 person.photos，按 nodeIDs 还原归属；
        // 旧版 / 网站包的内嵌照片由导入侧回退路径读取。

        let voices = person.voiceNotes
            .sorted { $0.createdAt < $1.createdAt }
            .map { note in
                VoiceArchiveDTO(
                    id: note.id.uuidString,
                    scope: note.scopeRaw,
                    targetID: note.targetID?.uuidString,
                    audioFileName: note.audioFileName,
                    duration: note.duration,
                    createdAt: note.createdAt
                )
            }

        let messages = person.messages
            .filter { !$0.isDeleted }
            .sorted { $0.createdAt < $1.createdAt }
            .map { msg in
                MessageArchiveDTO(
                    id: msg.id.uuidString,
                    parentID: msg.parentID?.uuidString,
                    userName: msg.userName,
                    content: msg.content,
                    role: msg.role,
                    createdAt: msg.createdAt,
                    nodeID: msg.node?.id.uuidString,
                    photoID: msg.photo?.id.uuidString,
                    nodeName: msg.node?.name,
                    photoCaption: msg.photo?.caption,
                    isPersonLevel: msg.node == nil && msg.photo == nil
                )
            }

        return PersonArchiveDTO(
            app: "EchoesOfTime",
            version: 1,
            exportedAt: Date(),
            personID: person.id.uuidString,
            name: person.name,
            birthYear: person.birthYear,
            summary: person.summary,
            story: person.story,
            coverImageFileName: person.coverImageFileName,
            bgmFileName: person.bgmFileName,
            bgmTitle: person.bgmTitle,
            createdAt: person.createdAt,
            nodes: nodes,
            photos: allPhotos,
            voiceNotes: voices,
            messages: messages,
            unassignedPhotos: unassigned
        )
    }
}

// MARK: - 数据结构

struct PersonArchiveDTO: Codable {
    var app: String
    var version: Int
    var exportedAt: Date
    /// 原始档案 UUID（包内稳定 ID），导入时用于识别同源重复档案
    var personID: String? = nil
    var name: String
    var birthYear: String
    var summary: String
    var story: String
    var coverImageFileName: String?
    /// 自定义背景音乐文件名与曲名（旧包缺失时导入侧回退默认示例曲）
    var bgmFileName: String? = nil
    var bgmTitle: String? = nil
    var createdAt: Date? = nil
    var nodes: [NodeArchiveDTO]
    /// 照片全集（新格式）：每张照片只序列化一次，归属章节见 PhotoArchiveDTO.nodeIDs
    var photos: [PhotoArchiveDTO]? = nil
    var voiceNotes: [VoiceArchiveDTO]
    var messages: [MessageArchiveDTO]
    /// 只在照片库、未分配到任何章节的照片（网站 tags 为空的那批）
    var unassignedPhotos: [PhotoArchiveDTO]? = nil
}

struct NodeArchiveDTO: Codable {
    /// 包内稳定 ID（本机 UUID 字符串），导入后按此重映射章节关联
    var id: String? = nil
    /// 来源网站的节点 ID，导入时用于把照片的多章节标签映射回本机节点
    var webID: Int? = nil
    var name: String
    var yearRange: String
    var summary: String
    var story: String
    var coverImageFileName: String?
    var sortOrder: Int
    var webOrder: Int? = nil
    var isVisible: Bool
    var createdAt: Date? = nil
    var photos: [PhotoArchiveDTO]
}

struct PhotoArchiveDTO: Codable {
    /// 包内稳定 ID（本机 UUID 字符串），导入后用于语音 / 留言回填关联
    var id: String? = nil
    var imageFileName: String
    var audioFileName: String?
    var caption: String
    var story: String
    /// 旧版逗号分隔标签串（保留兼容，新逻辑以 nodeIDs 为准）
    var tags: String
    /// 全部归属章节的包内 ID（主章节 + 多章节标签），导入后映射为新节点
    var nodeIDs: [String]? = nil
    /// 主章节包内 ID（与 node 主关系对应），缺省回退到 nodeIDs 第一个
    var primaryNodeID: String? = nil
    var sortOrder: Int
    /// 导出画册时与下一张并排（旧档案缺省为 false）
    var pairWithNext: Bool? = nil
    var createdAt: Date? = nil
    /// 来源网站的 tags 字段（可属于多个章节），导入时映射为 App 内的节点 UUID 列表
    var webNodeIDs: [Int]? = nil
}

struct VoiceArchiveDTO: Codable {
    /// 包内稳定 ID（本机 UUID 字符串）
    var id: String? = nil
    var scope: String
    var targetID: String?
    var audioFileName: String
    var duration: Int
    var createdAt: Date? = nil
}

struct MessageArchiveDTO: Codable {
    /// 包内稳定 ID（本机 UUID 字符串）
    var id: String? = nil
    /// 回复父留言的包内 ID（层级保留，旧包为 nil）
    var parentID: String? = nil
    var userName: String
    var content: String
    var role: String
    /// 部分第三方包留言缺时间，放宽为可选；导入时缺失兜底 .now
    var createdAt: Date? = nil
    /// 优先按稳定 ID 关联；名称 / caption 仅作旧包兜底
    var nodeID: String? = nil
    var photoID: String? = nil
    var nodeName: String?
    var photoCaption: String?
    var isPersonLevel: Bool
}

extension JSONEncoder {
    static var archive: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

// MARK: - 最小 ZIP 写入器（stored，无压缩，通用可解压）

enum ZipWriter {

    static func make(entries: [(String, Data)]) -> Data {
        var local = Data()
        var central = Data()
        let (dosTime, dosDate) = dosDateTime(Date())

        for (name, data) in entries {
            let nameData = Data(name.utf8)
            let crc = crc32(data)
            let offset = UInt32(local.count)

            // 本地文件头
            var header = Data()
            header.appendLE(UInt32(0x0403_4B50))
            header.appendLE(UInt16(20))
            header.appendLE(UInt16(0x0800))          // UTF-8 文件名
            header.appendLE(UInt16(0))               // stored
            header.appendLE(dosTime)
            header.appendLE(dosDate)
            header.appendLE(crc)
            header.appendLE(UInt32(data.count))
            header.appendLE(UInt32(data.count))
            header.appendLE(UInt16(nameData.count))
            header.appendLE(UInt16(0))
            header.append(nameData)

            local.append(header)
            local.append(data)

            // 中央目录
            var cd = Data()
            cd.appendLE(UInt32(0x0201_4B50))
            cd.appendLE(UInt16(20))
            cd.appendLE(UInt16(20))
            cd.appendLE(UInt16(0x0800))
            cd.appendLE(UInt16(0))
            cd.appendLE(dosTime)
            cd.appendLE(dosDate)
            cd.appendLE(crc)
            cd.appendLE(UInt32(data.count))
            cd.appendLE(UInt32(data.count))
            cd.appendLE(UInt16(nameData.count))
            cd.appendLE(UInt16(0))
            cd.appendLE(UInt16(0))
            cd.appendLE(UInt16(0))
            cd.appendLE(UInt16(0))
            cd.appendLE(UInt32(0))
            cd.appendLE(offset)
            cd.append(nameData)
            central.append(cd)
        }

        var eocd = Data()
        eocd.appendLE(UInt32(0x0605_4B50))
        eocd.appendLE(UInt16(0))
        eocd.appendLE(UInt16(0))
        eocd.appendLE(UInt16(entries.count))
        eocd.appendLE(UInt16(entries.count))
        eocd.appendLE(UInt32(central.count))
        eocd.appendLE(UInt32(local.count))
        eocd.appendLE(UInt16(0))

        var out = Data()
        out.append(local)
        out.append(central)
        out.append(eocd)
        return out
    }

    // MARK: - 辅助

    private static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        let comps = Calendar(identifier: .gregorian)
            .dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, comps.year ?? 1980)
        let time = UInt16(((comps.hour ?? 0) << 11) | ((comps.minute ?? 0) << 5) | ((comps.second ?? 0) / 2))
        let day = UInt16(((year - 1980) << 9) | ((comps.month ?? 1) << 5) | (comps.day ?? 1))
        return (time, day)
    }

    private static let crcTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1
            }
            table[i] = c
        }
        return table
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
