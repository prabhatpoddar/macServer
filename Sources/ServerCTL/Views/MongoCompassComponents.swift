import SwiftUI

// MARK: - Compass Syntax Highlighter
enum CompassSyntaxHighlighter {
    static func highlight(_ json: String) -> AttributedString {
        var result = AttributedString()
        let lines = json.components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() {
            var lineAttr = AttributedString()
            highlightLine(line, into: &lineAttr)
            result.append(lineAttr)
            if idx < lines.count - 1 {
                result.append(AttributedString("\n"))
            }
        }
        return result
    }

    private static func highlightLine(_ line: String, into attr: inout AttributedString) {
        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if ch.isWhitespace {
                let start = idx
                while idx < line.endIndex && line[idx].isWhitespace {
                    idx = line.index(after: idx)
                }
                var spaceStr = AttributedString(String(line[start..<idx]))
                spaceStr.foregroundColor = STT.zinc500
                attr.append(spaceStr)
            } else if ch == "{" || ch == "}" || ch == "[" || ch == "]" || ch == "," {
                var pStr = AttributedString(String(ch))
                pStr.foregroundColor = STT.zinc500
                attr.append(pStr)
                idx = line.index(after: idx)
            } else if ch == ":" {
                var pStr = AttributedString(":")
                pStr.foregroundColor = STT.zinc500
                attr.append(pStr)
                idx = line.index(after: idx)
            } else if ch == "\"" {
                let start = idx
                idx = line.index(after: idx)
                var escaped = false
                while idx < line.endIndex {
                    let c = line[idx]
                    if escaped {
                        escaped = false
                    } else if c == "\\" {
                        escaped = true
                    } else if c == "\"" {
                        idx = line.index(after: idx)
                        break
                    }
                    idx = line.index(after: idx)
                }
                let strToken = String(line[start..<idx])

                var lookAhead = idx
                while lookAhead < line.endIndex && line[lookAhead].isWhitespace {
                    lookAhead = line.index(after: lookAhead)
                }
                let isKey = (lookAhead < line.endIndex && line[lookAhead] == ":")

                var strAttr = AttributedString(strToken)
                if isKey {
                    strAttr.foregroundColor = Color(red: 0.90, green: 0.90, blue: 0.92)
                } else {
                    if strToken.hasPrefix("\"$oid\"") || strToken.hasPrefix("\"$date\"") {
                        strAttr.foregroundColor = Color(red: 0.96, green: 0.66, blue: 0.22)
                    } else {
                        strAttr.foregroundColor = Color(red: 0.22, green: 0.82, blue: 0.62)
                    }
                }
                attr.append(strAttr)
            } else {
                let start = idx
                while idx < line.endIndex && !line[idx].isWhitespace && line[idx] != "," && line[idx] != "}" && line[idx] != "]" && line[idx] != ":" {
                    idx = line.index(after: idx)
                }
                let word = String(line[start..<idx])
                var wordAttr = AttributedString(word)
                if word == "true" || word == "false" {
                    wordAttr.foregroundColor = Color(red: 0.96, green: 0.66, blue: 0.22)
                } else if word == "null" {
                    wordAttr.foregroundColor = STT.zinc500
                } else if Double(word) != nil {
                    wordAttr.foregroundColor = Color(red: 0.22, green: 0.74, blue: 0.98)
                } else {
                    wordAttr.foregroundColor = STT.zinc300
                }
                attr.append(wordAttr)
            }
        }
    }
}

// MARK: - Compass Document Card
struct CompassDocumentCard: View {
    let doc: MongoDocument
    let isExpanded: Bool
    let onToggle: () -> Void
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onClone: () -> Void
    let onDelete: () -> Void

    @State private var cachedHighlight: AttributedString?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Row
            HStack(spacing: 8) {
                Button(action: onToggle) {
                    HStack(spacing: 6) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color(red: 0.96, green: 0.66, blue: 0.20))
                            .frame(width: 14, height: 14)

                        Text(displayDocID(doc.objectID))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(red: 0.96, green: 0.66, blue: 0.20))
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 12) {
                    Button(action: onCopy) {
                        Image(systemName: "square.on.square")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.zinc400)
                    }
                    .buttonStyle(.plain)
                    .help("Copy JSON to clipboard")

                    Button(action: onEdit) {
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.zinc400)
                    }
                    .buttonStyle(.plain)
                    .help("Edit document")

                    Button(action: onClone) {
                        Image(systemName: "plus.square.on.square")
                            .font(.system(size: 11))
                            .foregroundStyle(STT.zinc400)
                    }
                    .buttonStyle(.plain)
                    .help("Clone document")

                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(red: 0.90, green: 0.35, blue: 0.35))
                    }
                    .buttonStyle(.plain)
                    .help("Delete document")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            // Content Body
            if isExpanded {
                Divider().background(Color(red: 0.16, green: 0.18, blue: 0.22))

                Text(cachedHighlight ?? CompassSyntaxHighlighter.highlight(doc.pretty))
                    .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .task(id: doc.pretty) {
                        cachedHighlight = CompassSyntaxHighlighter.highlight(doc.pretty)
                    }
            } else {
                Button(action: onToggle) {
                    Text(singleLinePreview(doc.pretty))
                        .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(STT.zinc300)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 24)
                        .padding(.trailing, 12)
                        .padding(.bottom, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.11))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(red: 0.18, green: 0.20, blue: 0.25), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func displayDocID(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("ObjectId(\"") && s.hasSuffix("\")") {
            s = String(s.dropFirst(10).dropLast(2))
        } else if s.hasPrefix("\"") && s.hasSuffix("\"") && s.count > 1 {
            s = String(s.dropFirst(1).dropLast(1))
        }
        return s
    }

    private func singleLinePreview(_ text: String) -> String {
        let line = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        if line.count <= 260 { return line }
        return String(line.prefix(260)) + "…"
    }
}

// MARK: - Query Suggestions Model
enum MongoSuggestionKind: String, CaseIterable, Identifiable {
    case all = "All"
    case field = "Fields"
    case operatorKind = "Operators"
    case type = "Types"
    case snippet = "Snippets"
    case history = "History"
    var id: String { rawValue }
}

struct MongoSuggestionItem: Identifiable, Hashable {
    let id: String
    let kind: MongoSuggestionKind
    let title: String
    let desc: String
    let insertText: String
    let badgeText: String
}

// MARK: - Query Suggestions Library
enum MongoSuggestionsCatalog {
    static let operators: [MongoSuggestionItem] = [
        MongoSuggestionItem(
            id: "op_regex",
            kind: .operatorKind,
            title: "$regex",
            desc: "Regular expression pattern match (e.g. search substring)",
            insertText: "\"$regex\": \".*\", \"$options\": \"i\"",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_in",
            kind: .operatorKind,
            title: "$in",
            desc: "Matches any value specified in an array: [ ... ]",
            insertText: "\"$in\": [ ]",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_nin",
            kind: .operatorKind,
            title: "$nin",
            desc: "Matches none of the values specified in array",
            insertText: "\"$nin\": [ ]",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_exists",
            kind: .operatorKind,
            title: "$exists",
            desc: "Matches documents that have the specified field: true / false",
            insertText: "\"$exists\": true",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_gt",
            kind: .operatorKind,
            title: "$gt",
            desc: "Matches values that are greater than value (>)",
            insertText: "\"$gt\": ",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_gte",
            kind: .operatorKind,
            title: "$gte",
            desc: "Matches values greater than or equal to value (>=)",
            insertText: "\"$gte\": ",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_lt",
            kind: .operatorKind,
            title: "$lt",
            desc: "Matches values that are less than value (<)",
            insertText: "\"$lt\": ",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_lte",
            kind: .operatorKind,
            title: "$lte",
            desc: "Matches values less than or equal to value (<=)",
            insertText: "\"$lte\": ",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_ne",
            kind: .operatorKind,
            title: "$ne",
            desc: "Matches all values that are not equal (!=)",
            insertText: "\"$ne\": ",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_eq",
            kind: .operatorKind,
            title: "$eq",
            desc: "Matches values equal to the specified value",
            insertText: "\"$eq\": ",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_or",
            kind: .operatorKind,
            title: "$or",
            desc: "Joins clauses with a logical OR: [ { }, { } ]",
            insertText: "\"$or\": [ { }, { } ]",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_and",
            kind: .operatorKind,
            title: "$and",
            desc: "Joins clauses with a logical AND: [ { }, { } ]",
            insertText: "\"$and\": [ { }, { } ]",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_elemMatch",
            kind: .operatorKind,
            title: "$elemMatch",
            desc: "Matches if array element satisfies all conditions",
            insertText: "\"$elemMatch\": { }",
            badgeText: "OP"
        ),
        MongoSuggestionItem(
            id: "op_size",
            kind: .operatorKind,
            title: "$size",
            desc: "Matches if array field contains specified number of elements",
            insertText: "\"$size\": ",
            badgeText: "OP"
        )
    ]

    static let bsonTypes: [MongoSuggestionItem] = [
        MongoSuggestionItem(
            id: "type_oid",
            kind: .type,
            title: "ObjectId(\"...\")",
            desc: "BSON 12-byte unique identifier constructor",
            insertText: "ObjectId(\"\")",
            badgeText: "TYPE"
        ),
        MongoSuggestionItem(
            id: "type_dollar_oid",
            kind: .type,
            title: "{ \"$oid\": \"...\" }",
            desc: "Extended JSON format for MongoDB ObjectId",
            insertText: "{ \"$oid\": \"\" }",
            badgeText: "TYPE"
        ),
        MongoSuggestionItem(
            id: "type_isodate",
            kind: .type,
            title: "ISODate(\"...\")",
            desc: "BSON UTC date constructor (e.g. 2026-10-08T00:00:00Z)",
            insertText: "ISODate(\"\")",
            badgeText: "TYPE"
        ),
        MongoSuggestionItem(
            id: "type_dollar_date",
            kind: .type,
            title: "{ \"$date\": \"...\" }",
            desc: "Extended JSON format for MongoDB Date",
            insertText: "{ \"$date\": \"\" }",
            badgeText: "TYPE"
        ),
        MongoSuggestionItem(
            id: "type_numberint",
            kind: .type,
            title: "NumberInt(0)",
            desc: "32-bit signed integer value wrapper",
            insertText: "NumberInt(0)",
            badgeText: "TYPE"
        ),
        MongoSuggestionItem(
            id: "type_true",
            kind: .type,
            title: "true",
            desc: "Boolean literal true",
            insertText: "true",
            badgeText: "TYPE"
        ),
        MongoSuggestionItem(
            id: "type_false",
            kind: .type,
            title: "false",
            desc: "Boolean literal false",
            insertText: "false",
            badgeText: "TYPE"
        ),
        MongoSuggestionItem(
            id: "type_null",
            kind: .type,
            title: "null",
            desc: "Null BSON value",
            insertText: "null",
            badgeText: "TYPE"
        )
    ]

    static let snippets: [MongoSuggestionItem] = [
        MongoSuggestionItem(
            id: "snip_id",
            kind: .snippet,
            title: "{ \"_id\": ObjectId(\"...\") }",
            desc: "Query document by primary key ObjectId",
            insertText: "{ \"_id\": ObjectId(\"\") }",
            badgeText: "SNIP"
        ),
        MongoSuggestionItem(
            id: "snip_regex",
            kind: .snippet,
            title: "{ \"field\": { \"$regex\": \"pattern\", \"$options\": \"i\" } }",
            desc: "Search field by case-insensitive pattern",
            insertText: "{ \"field\": { \"$regex\": \".*\", \"$options\": \"i\" } }",
            badgeText: "SNIP"
        ),
        MongoSuggestionItem(
            id: "snip_in",
            kind: .snippet,
            title: "{ \"status\": { \"$in\": [\"active\", \"pending\"] } }",
            desc: "Filter documents where field is one of values",
            insertText: "{ \"status\": { \"$in\": [\"active\", \"pending\"] } }",
            badgeText: "SNIP"
        ),
        MongoSuggestionItem(
            id: "snip_exists",
            kind: .snippet,
            title: "{ \"field\": { \"$exists\": true } }",
            desc: "Match documents having the specified field",
            insertText: "{ \"field\": { \"$exists\": true } }",
            badgeText: "SNIP"
        ),
        MongoSuggestionItem(
            id: "snip_range",
            kind: .snippet,
            title: "{ \"field\": { \"$gte\": 0, \"$lte\": 100 } }",
            desc: "Filter numerical or date ranges",
            insertText: "{ \"field\": { \"$gte\": 0, \"$lte\": 100 } }",
            badgeText: "SNIP"
        ),
        MongoSuggestionItem(
            id: "snip_or",
            kind: .snippet,
            title: "{ \"$or\": [ { \"a\": 1 }, { \"b\": 2 } ] }",
            desc: "Match at least one clause",
            insertText: "{ \"$or\": [ { \"field1\": \"val1\" }, { \"field2\": \"val2\" } ] }",
            badgeText: "SNIP"
        )
    ]
}

// MARK: - Query Suggestions Dropdown
struct MongoQuerySuggestionsDropdown: View {
    let currentQuery: String
    let collectionFields: [String]
    let history: [MongoHistoryItem]
    let onSelect: (MongoSuggestionItem) -> Void
    let onDismiss: () -> Void

    @State private var selectedCategory: MongoSuggestionKind = .all

    static func extractActiveWord(from query: String) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        var token = ""
        for ch in trimmed.reversed() {
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "$" {
                token.insert(ch, at: token.startIndex)
            } else {
                break
            }
        }
        return token
    }

    private var activeWord: String {
        Self.extractActiveWord(from: currentQuery)
    }

    private var allItems: [MongoSuggestionItem] {
        var items: [MongoSuggestionItem] = []

        // Dynamic collection fields
        for f in collectionFields {
            items.append(
                MongoSuggestionItem(
                    id: "field_\(f)",
                    kind: .field,
                    title: f,
                    desc: "Collection field · \"\(f)\"",
                    insertText: "\"\(f)\": \"\"",
                    badgeText: "FIELD"
                )
            )
        }

        items.append(contentsOf: MongoSuggestionsCatalog.bsonTypes)
        items.append(contentsOf: MongoSuggestionsCatalog.operators)
        items.append(contentsOf: MongoSuggestionsCatalog.snippets)

        // Recent history
        for (idx, h) in history.prefix(8).enumerated() {
            if h.kind == .find {
                items.append(
                    MongoSuggestionItem(
                        id: "hist_\(idx)",
                        kind: .history,
                        title: h.command,
                        desc: "Recent Query · \(h.database).\(h.collection)",
                        insertText: h.command,
                        badgeText: "HIST"
                    )
                )
            }
        }

        return items
    }

    private var filteredItems: [MongoSuggestionItem] {
        let needle = activeWord.trimmingCharacters(in: .whitespaces).lowercased()
        let pool: [MongoSuggestionItem]
        if selectedCategory == .all {
            pool = allItems
        } else {
            pool = allItems.filter { $0.kind == selectedCategory }
        }

        if needle.isEmpty {
            return pool
        }

        return pool.filter { item in
            item.title.lowercased().contains(needle) ||
            item.desc.lowercased().contains(needle) ||
            item.insertText.lowercased().contains(needle)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Bar
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.0, green: 0.75, blue: 0.65))

                Text("SUGGESTIONS")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(STT.zinc400)

                if !activeWord.isEmpty {
                    Text("for '\(activeWord)'")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(red: 0.96, green: 0.66, blue: 0.20))
                }

                Spacer()

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(STT.zinc500)
                        .frame(width: 18, height: 18)
                        .background(Color(red: 0.15, green: 0.17, blue: 0.22))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(red: 0.11, green: 0.13, blue: 0.17))

            // Category Filter Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(MongoSuggestionKind.allCases) { cat in
                        Button {
                            selectedCategory = cat
                        } label: {
                            Text(cat.rawValue)
                                .font(.system(size: 10, weight: selectedCategory == cat ? .semibold : .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(selectedCategory == cat ? Color(red: 0.18, green: 0.22, blue: 0.28) : Color.clear)
                                .foregroundStyle(selectedCategory == cat ? Color(red: 0.0, green: 0.85, blue: 0.70) : STT.zinc400)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .background(Color(red: 0.09, green: 0.10, blue: 0.13))
            .overlay(alignment: .bottom) {
                Color(red: 0.16, green: 0.18, blue: 0.23).frame(height: 1)
            }

            // Suggestions List
            if filteredItems.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16))
                        .foregroundStyle(STT.zinc600)
                    Text("No matching suggestions")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredItems) { item in
                            Button {
                                onSelect(item)
                            } label: {
                                suggestionRow(item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 260)
            }

            // Footer hint
            HStack {
                Text("Click to insert snippet · Esc to dismiss")
                    .font(.system(size: 9.5))
                    .foregroundStyle(STT.zinc500)
                Spacer()
                Text("\(filteredItems.count) available")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(STT.zinc600)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(red: 0.09, green: 0.10, blue: 0.13))
            .overlay(alignment: .top) {
                Color(red: 0.16, green: 0.18, blue: 0.23).frame(height: 1)
            }
        }
        .frame(width: 380)
        .background(Color(red: 0.10, green: 0.11, blue: 0.14))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(red: 0.22, green: 0.25, blue: 0.32), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: Color.black.opacity(0.5), radius: 12, x: 0, y: 6)
    }

    private func suggestionRow(_ item: MongoSuggestionItem) -> some View {
        HStack(spacing: 8) {
            badgeView(item.badgeText, kind: item.kind)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(STT.zinc100)
                    .lineLimit(1)

                Text(item.desc)
                    .font(.system(size: 10))
                    .foregroundStyle(STT.zinc400)
                    .lineLimit(1)
            }

            Spacer()

            Image(systemName: "arrow.down.left")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(STT.zinc600)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(red: 0.13, green: 0.15, blue: 0.19).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
    }

    private func badgeView(_ text: String, kind: MongoSuggestionKind) -> some View {
        let (bg, fg): (Color, Color) = {
            switch kind {
            case .field:
                return (Color.cyan.opacity(0.18), STT.cyan)
            case .operatorKind:
                return (Color.purple.opacity(0.18), Color(red: 0.75, green: 0.55, blue: 0.98))
            case .type:
                return (Color.green.opacity(0.18), Color(red: 0.25, green: 0.85, blue: 0.65))
            case .snippet:
                return (Color.orange.opacity(0.18), Color(red: 0.96, green: 0.66, blue: 0.22))
            case .history:
                return (Color.gray.opacity(0.18), STT.zinc400)
            case .all:
                return (Color.blue.opacity(0.18), STT.cyan)
            }
        }()

        return Text(text)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundStyle(fg)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
