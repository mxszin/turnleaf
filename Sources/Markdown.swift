import Foundation
import SwiftUI

struct MarkdownBlock {
    var id: Int
    var body = AttributedString()
    var header = 0, depth = 0
    var marker = ""
    var quote = false, rule = false
    var language: String?
    var table = [[AttributedString]]()
    var columns = [Alignment]()
    var text: String { String(body.characters) }
    var tsv: String {
        table.map { $0.map { String($0.characters) }.joined(separator: "\t") }.joined(separator: "\n")
    }
}
enum MarkdownReader {
    static func parse(_ raw: String, root: String) -> [MarkdownBlock] {
        guard
            let parsed = try? AttributedString(
                markdown: raw,
                options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible))
        else { return [MarkdownBlock(id: 0, body: AttributedString(raw))] }
        var result = [MarkdownBlock]()
        var seen = Set<Int>()
        for r in parsed.runs {
            var chunk = AttributedString(parsed[r.range])
            let parts = r.presentationIntent?.components ?? []
            chunk.presentationIntent = nil
            var b = MarkdownBlock(id: parts.first?.identity ?? 0)
            var row = 0
            var col = 0
            var isOrdered = false
            var ordinal = 0
            var listID = 0
            for part in parts {
                switch part.kind {
                case .header(let level): b.header = level
                case .codeBlock(let lang): b.language = lang ?? ""
                case .blockQuote: b.quote = true
                case .thematicBreak: b.rule = true
                case .orderedList:
                    if b.depth == 0 { isOrdered = true }
                    b.depth += 1
                case .unorderedList: b.depth += 1
                case .listItem(let i):
                    if listID == 0 {
                        ordinal = i
                        listID = part.identity
                    }
                case .table(let columns):
                    b.id = part.identity
                    b.columns = columns.map { c in
                        switch c.alignment {
                        case .center: return .center
                        case .right: return .trailing
                        default: return .leading
                        }
                    }
                case .tableRow(let i): row = i
                case .tableCell(let i): col = i
                default: break
                }
            }
            if listID != 0 && seen.insert(listID).inserted { b.marker = isOrdered ? "\(ordinal)." : "•" }
            if b.language == nil {
                let text = String(chunk.characters)
                if let url = r.imageURL { chunk.link = url }
                if r.inlinePresentationIntent?.contains(.code) == true {
                    chunk.backgroundColor = Color.secondary.opacity(0.13)
                    if r.link == nil, CodeLocation.looksLikeFile(text),
                        let f = CodeLocation(text, root: root), fm.fileExists(atPath: f.path)
                    {
                        var u = URLComponents()
                        u.path = text
                        chunk.link = u.url
                    }
                }
                if r.inlinePresentationIntent?.contains(.softBreak) == true { chunk = AttributedString("\n") }
            }
            if result.last?.id != b.id { result.append(b) }
            let index = result.count - 1
            if !b.columns.isEmpty && col < b.columns.count {
                while result[index].table.count <= row {
                    result[index].table.append(Array(repeating: AttributedString(), count: b.columns.count))
                }
                result[index].table[row][col].append(chunk)
            } else {
                result[index].body.append(chunk)
            }
        }
        if result.isEmpty && !raw.isEmpty { return [MarkdownBlock(id: 0, body: AttributedString(raw))] }
        return result
    }
}
struct MarkdownTable: View {
    let b: MarkdownBlock
    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(b.table.indices, id: \.self) { i in
                        GridRow {
                            ForEach(b.columns.indices, id: \.self) { j in
                                Text(b.table[i][j]).font(
                                    .system(size: 14, weight: i == 0 ? .semibold : .regular)
                                )
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                .frame(minWidth: 55, idealWidth: nil, maxWidth: 310, alignment: b.columns[j])
                                .padding(.horizontal, 11).padding(.vertical, 8)
                                .gridColumnAlignment(b.columns[j].horizontal)
                            }
                        }
                        if i < b.table.count - 1 {
                            Rectangle().fill(Color.white.opacity(i == 0 ? 0.19 : 0.095)).frame(height: 0.75)
                                .gridCellUnsizedAxes(.horizontal)
                        }
                    }
                }
            }
            Button {
                copyText(b.tsv)
            } label: {
                Label(tr("Copy table", "Скопировать таблицу"), systemImage: "doc.on.doc").font(.caption)
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
    }
}
struct MarkdownText: View, Equatable {
    let raw: String
    let root: String
    var body: some View {
        let parts = MarkdownReader.parse(raw, root: root)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(parts.indices, id: \.self) { i in
                let block = parts[i]
                if block.rule {
                    Divider().padding(.vertical, 5)
                } else if !block.table.isEmpty {
                    MarkdownTable(b: block)
                } else if let lang = block.language {
                    CodeBlock(source: lang + "\n" + block.text)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if block.depth > 0 {
                            Text(block.marker).foregroundStyle(.secondary).frame(
                                minWidth: 15, alignment: .trailing)
                        }
                        Text(block.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            .font(
                                block.header == 0
                                    ? .system(size: 15)
                                    : .system(
                                        size: block.header == 1 ? 23 : (block.header == 2 ? 19 : 16),
                                        weight: .semibold))
                    }.padding(.top, block.header > 0 && i > 0 ? 8 : 0).padding(
                        .leading, CGFloat(max(0, block.depth - 1)) * 15 + (block.quote ? 12 : 0)
                    )
                    .overlay(alignment: .leading) {
                        if block.quote { Capsule().fill(sea.opacity(0.55)).frame(width: 3) }
                    }
                }
            }
        }
    }
}
