import SwiftUI

/// Block-level AST parsed from Markdown for crisp, native Antigravity rendering.
enum MarkdownBlock: Identifiable, Equatable {
    case heading(level: Int, text: String)
    case codeBlock(language: String, code: String)
    case bulletItem(text: String)
    case numberedItem(number: String, text: String)
    case blockquote(text: String)
    case divider
    case table(headers: [String], rows: [[String]])
    case paragraph(text: String)

    var id: String {
        switch self {
        case .heading(let l, let t): return "h\(l)-\(t.prefix(32))"
        case .codeBlock(let lang, let c): return "code-\(lang)-\(c.prefix(32))-\(c.count)"
        case .bulletItem(let t): return "b-\(t.prefix(40))"
        case .numberedItem(let n, let t): return "n\(n)-\(t.prefix(40))"
        case .blockquote(let t): return "q-\(t.prefix(40))"
        case .divider: return "div"
        case .table(let h, let r): return "tbl-\(h.joined())-\(r.count)"
        case .paragraph(let t): return "p-\(t.prefix(48))-\(t.count)"
        }
    }
}

enum MarkdownParser {
    static func parse(_ source: String) -> [MarkdownBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var i = 0
        var paraBuf: [String] = []

        func flushParagraph() {
            let joined = paraBuf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(text: joined))
            }
            paraBuf.removeAll()
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Fenced code block ```lang
            if trimmed.hasPrefix("```") {
                flushParagraph()
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.codeBlock(language: lang.isEmpty ? "text" : lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // Blank line flushes paragraph
            if trimmed.isEmpty {
                flushParagraph()
                i += 1
                continue
            }

            // Horizontal rule
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.divider)
                i += 1
                continue
            }

            // Headings (#, ##, ###)
            if let h = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(h)
                i += 1
                continue
            }

            // Markdown table (| a | b | followed by | --- | --- |)
            if trimmed.hasPrefix("|"), i + 1 < lines.count,
               lines[i + 1].trimmingCharacters(in: .whitespaces).hasPrefix("|"),
               lines[i + 1].contains("---") {
                flushParagraph()
                let headers = splitTableRow(trimmed)
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let rowTrim = lines[i].trimmingCharacters(in: .whitespaces)
                    if !rowTrim.hasPrefix("|") { break }
                    rows.append(splitTableRow(rowTrim))
                    i += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            // Blockquote
            if trimmed.hasPrefix("> ") {
                flushParagraph()
                blocks.append(.blockquote(text: String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            // Bullet list
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                flushParagraph()
                blocks.append(.bulletItem(text: String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            // Numbered list (e.g. "1. item")
            if let dotIdx = trimmed.firstIndex(of: "."),
               dotIdx != trimmed.startIndex,
               trimmed[trimmed.startIndex..<dotIdx].allSatisfy(\.isNumber),
               trimmed.index(after: dotIdx) < trimmed.endIndex,
               trimmed[trimmed.index(after: dotIdx)] == " " {
                flushParagraph()
                let num = String(trimmed[trimmed.startIndex..<dotIdx])
                let rest = String(trimmed[trimmed.index(dotIdx, offsetBy: 2)...])
                blocks.append(.numberedItem(number: num, text: rest))
                i += 1
                continue
            }

            paraBuf.append(line)
            i += 1
        }
        flushParagraph()
        return blocks
    }

    private static func parseHeading(_ s: String) -> MarkdownBlock? {
        if s.hasPrefix("### ") { return .heading(level: 3, text: String(s.dropFirst(4))) }
        if s.hasPrefix("## ") { return .heading(level: 2, text: String(s.dropFirst(3))) }
        if s.hasPrefix("# ") { return .heading(level: 1, text: String(s.dropFirst(2))) }
        return nil
    }

    private static func splitTableRow(_ row: String) -> [String] {
        var r = row.trimmingCharacters(in: .whitespaces)
        if r.hasPrefix("|") { r.removeFirst() }
        if r.hasSuffix("|") { r.removeLast() }
        return r.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Formats inline Markdown (bold, italic, inline `code` pills, `[file](file:///...)` links)
    /// into a richly styled AttributedString matching Antigravity Web's dark theme.
    static func styledInline(_ raw: String) -> AttributedString {
        // Rewrite [label](file:///...) to cleaner display label with doc icon
        let cleaned = prettifyFileLinks(raw)

        // Attempt Apple's built-in inline Markdown parser first, then style inline code & links
        if var attr = try? AttributedString(
            markdown: cleaned,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            for run in attr.runs {
                if run.inlinePresentationIntent?.contains(.code) == true {
                    attr[run.range].font = .system(.callout, design: .monospaced)
                    attr[run.range].foregroundColor = Color(red: 0.67, green: 0.77, blue: 0.99)
                    attr[run.range].backgroundColor = Color(red: 0.11, green: 0.13, blue: 0.19)
                }
                if run.link != nil {
                    attr[run.range].foregroundColor = Color(red: 0.42, green: 0.66, blue: 1.0)
                }
            }
            return attr
        }
        return AttributedString(cleaned)
    }

    /// Converts `[AppStore.swift](file:///Users/...)` into `[📄 AppStore.swift](file:///...)`
    /// so raw file paths never clutter the UI.
    private static func prettifyFileLinks(_ text: String) -> String {
        guard text.contains("](file://") else { return text }
        var out = ""
        var idx = text.startIndex
        while idx < text.endIndex {
            if text[idx] == "[",
               let closeBracket = text[idx...].firstIndex(of: "]"),
               text.index(after: closeBracket) < text.endIndex,
               text[text.index(after: closeBracket)] == "(",
               let closeParen = text[closeBracket...].firstIndex(of: ")") {
                let label = String(text[text.index(after: idx)..<closeBracket])
                let urlStr = String(text[text.index(closeBracket, offsetBy: 2)..<closeParen])
                if urlStr.hasPrefix("file://") {
                    out += "[📄 \(label)](\(urlStr))"
                } else {
                    out += String(text[idx...closeParen])
                }
                idx = text.index(after: closeParen)
            } else {
                out.append(text[idx])
                idx = text.index(after: idx)
            }
        }
        return out
    }
}

/// Relative timestamp formatter ("just now", "4m ago", "2h ago", etc.) matching official Web UI.
enum AGYTimestampFormatter {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()

    static func relative(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t == "just now" { return t }
        guard let date = isoFrac.date(from: t) ?? isoPlain.date(from: t) else {
            return t
        }
        let delta = Int(Date().timeIntervalSince(date))
        if delta < 45 { return "just now" }
        if delta < 3600 { return "\(max(1, delta / 60))m ago" }
        if delta < 86400 { return "\(delta / 3600)h ago" }
        return shortDate.string(from: date)
    }
}

/// Rich native Markdown view with Antigravity-style code block cards, one-tap copy,
/// inline code pills, clean file links, lists, headings, and tables.
struct MarkdownMessageView: View {
    let text: String
    var onMentionCode: ((String) -> Void)? = nil

    var body: some View {
        let blocks = MarkdownParser.parse(text)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let content):
                    Text(MarkdownParser.styledInline(content))
                        .font(level == 1 ? .title3.bold() : (level == 2 ? .headline.bold() : .subheadline.bold()))
                        .foregroundStyle(.white)
                        .padding(.top, level == 1 ? 6 : 4)
                        .textSelection(.enabled)

                case .codeBlock(let lang, let code):
                    CodeBlockCard(language: lang, code: code, onMention: onMentionCode)

                case .bulletItem(let content):
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .font(.body.bold())
                            .foregroundStyle(AGYTheme.textSecondary)
                        Text(MarkdownParser.styledInline(content))
                            .font(.body)
                            .foregroundStyle(Color.white.opacity(0.93))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    .padding(.leading, 4)

                case .numberedItem(let num, let content):
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(num).")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(AGYTheme.textSecondary)
                        Text(MarkdownParser.styledInline(content))
                            .font(.body)
                            .foregroundStyle(Color.white.opacity(0.93))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    .padding(.leading, 4)

                case .blockquote(let content):
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(AGYTheme.accentBlue)
                            .frame(width: 3)
                        Text(MarkdownParser.styledInline(content))
                            .font(.callout)
                            .foregroundStyle(AGYTheme.textSecondary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)

                case .divider:
                    Divider().overlay(AGYTheme.border).padding(.vertical, 4)

                case .table(let headers, let rows):
                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 0) {
                                ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                                    Text(MarkdownParser.styledInline(h))
                                        .font(.caption.bold())
                                        .foregroundStyle(.white)
                                        .frame(minWidth: 100, alignment: .leading)
                                        .padding(8)
                                }
                            }
                            .background(AGYTheme.elevated)
                            Divider().overlay(AGYTheme.border)
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                                HStack(spacing: 0) {
                                    ForEach(Array(r.enumerated()), id: \.offset) { _, cell in
                                        Text(MarkdownParser.styledInline(cell))
                                            .font(.caption)
                                            .foregroundStyle(Color.white.opacity(0.88))
                                            .frame(minWidth: 100, alignment: .leading)
                                            .padding(8)
                                            .textSelection(.enabled)
                                    }
                                }
                                Divider().overlay(AGYTheme.borderSubtle)
                            }
                        }
                        .background(AGYTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
                    }

                case .paragraph(let content):
                    Text(MarkdownParser.styledInline(content))
                        .font(.body)
                        .foregroundStyle(Color.white.opacity(0.93))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Official Antigravity Code Block Card (Screenshot 3):
/// Header bar with language label + `@` mention + one-tap Copy button with green checkmark confirmation.
private struct CodeBlockCard: View {
    let language: String
    let code: String
    var onMention: ((String) -> Void)?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(language)
                    .font(.caption.monospaced())
                    .foregroundStyle(AGYTheme.textSecondary)
                Spacer()
                if let onMention {
                    Button {
                        onMention(code)
                    } label: {
                        Image(systemName: "at")
                            .font(.caption)
                            .foregroundStyle(AGYTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    UIPasteboard.general.string = code
                    withAnimation { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        withAnimation { copied = false }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                        if copied {
                            Text("已複製").font(.caption2)
                        }
                    }
                    .foregroundStyle(copied ? AGYTheme.onlineGreen : AGYTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.03))

            Divider().overlay(AGYTheme.borderSubtle)

            Text(code)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineSpacing(3)
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AGYTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AGYTheme.border, lineWidth: 1))
    }
}
