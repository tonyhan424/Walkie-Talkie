import Foundation

/// @mention autocomplete and resolution for a single-line input.
public enum MentionParser {
    /// The `@query` being typed at the end of `text`, if any.
    /// "hey @an" → "an"; "hey @" → ""; "hey @ana " → nil.
    public static func activeQuery(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at != text.startIndex {
            let before = text[text.index(before: at)]
            guard before.isWhitespace else { return nil } // e.g. an email address
        }
        let query = text[text.index(after: at)...]
        if query.contains(where: { $0.isWhitespace }) { return nil }
        return String(query)
    }

    /// Members whose handle or name starts with (then contains) the query.
    public static func suggestions(for query: String, among members: [Member], limit: Int = 5) -> [Member] {
        let q = query.lowercased()
        guard !q.isEmpty else { return Array(members.sorted { $0.displayName.lowercased() < $1.displayName.lowercased() }.prefix(limit)) }
        let prefix = members.filter { $0.mentionHandle.lowercased().hasPrefix(q) || $0.displayName.lowercased().hasPrefix(q) }
        let contains = members.filter { m in
            !prefix.contains(m) && m.mentionHandle.lowercased().contains(q)
        }
        return Array((prefix + contains).prefix(limit))
    }

    /// Replace the trailing `@query` with `@Handle `.
    public static func complete(_ text: String, with member: Member) -> String {
        guard activeQuery(in: text) != nil, let at = text.lastIndex(of: "@") else { return text }
        return String(text[..<at]) + "@" + member.mentionHandle + " "
    }

    /// User ids for every `@Handle` token in the text (case-insensitive, de-duplicated, in order).
    public static func resolve(_ text: String, members: [Member]) -> [UserID] {
        var byHandle: [String: UserID] = [:]
        for m in members where !m.mentionHandle.isEmpty { byHandle[m.mentionHandle.lowercased()] = m.userId }
        var result: [UserID] = []
        for token in text.split(whereSeparator: { $0.isWhitespace }) where token.hasPrefix("@") {
            let handle = token.dropFirst().trimmingCharacters(in: .punctuationCharacters).lowercased()
            if let id = byHandle[handle], !result.contains(id) { result.append(id) }
        }
        return result
    }
}
