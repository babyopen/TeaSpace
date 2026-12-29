import Foundation

/// 分类管理纯函数服务（不依赖 ObservableObject / UI 状态，便于单元测试）
enum CategoryService {

    enum AddResult: Equatable {
        case added([String], name: String)
        case empty
        case duplicate(String)
    }

    enum RenameResult: Equatable {
        case renamed([String], oldName: String, newName: String)
        case unchanged
        case duplicate(String)
        case notFound
    }

    enum DeleteResult: Equatable {
        case deleted([String], target: String, fallback: String)
        case lastCategory
    }

    /// 合并已配置分类与实际引用分类，去除空白与重复，保留配置顺序在前
    static func mergeCategories(configured: [String], used: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in configured {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        for raw in used {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    static func add(_ name: String, to existing: [String]) -> AddResult {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard !existing.contains(trimmed) else { return .duplicate(trimmed) }
        return .added(existing + [trimmed], name: trimmed)
    }

    static func rename(from oldName: String, to newName: String, in existing: [String]) -> RenameResult {
        let oldTrimmed = oldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTrimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oldTrimmed.isEmpty, !newTrimmed.isEmpty, newTrimmed != oldTrimmed else {
            return .unchanged
        }
        guard !existing.contains(newTrimmed) else {
            return .duplicate(newTrimmed)
        }
        guard let idx = existing.firstIndex(of: oldTrimmed) else {
            return .notFound
        }
        var updated = existing
        updated[idx] = newTrimmed
        return .renamed(updated, oldName: oldTrimmed, newName: newTrimmed)
    }

    static func delete(_ name: String, from existing: [String]) -> DeleteResult {
        let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard existing.count > 1 else {
            return .lastCategory
        }
        let updated = existing.filter { $0 != target }
        guard let fallback = updated.first else {
            return .lastCategory
        }
        return .deleted(updated, target: target, fallback: fallback)
    }

    static func move(from source: IndexSet, to destination: Int, in existing: [String]) -> [String] {
        var updated = existing
        updated.move(fromOffsets: source, toOffset: destination)
        return updated
    }
}
