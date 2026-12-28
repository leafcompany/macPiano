import Foundation

// The release text of GitHub (Markdown plus the HTML that release notes use) as simple blocks for the Software Update window.
// The text comes from outside: nothing in it can run, pictures are limited to GitHub's own addresses (https), links to http(s).
// Bold, italics, code and links stay as Markdown inside a block; `attributed` turns them into styled text.
enum ReleaseNotes {
    indirect enum Block: Equatable {
        case heading(Int, String)
        case paragraph(String)
        case item(depth: Int, marker: String, text: String)   // marker: "•" or "1."
        case quote(String)
        case code(String)
        case image(URL, alt: String)
        case details(summary: String, open: Bool, [Block])
        case rule
    }

    static let maxLength = 100_000   // characters
    static let maxDepth = 6          // sections inside sections; deeper ones are shown without their own arrow

    static func blocks(from body: String) -> [Block] {
        let tokens = tokenize(String(body.prefix(maxLength)))
        var i = 0
        return parse(tokens, &i, depth: 0)
    }

    static func attributed(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var text = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
        for run in text.runs where run.link != nil && !isWebLink(run.link) { text[run.range].link = nil }
        return text
    }

    static func isWebLink(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(), url.host != nil else { return false }
        return scheme == "https" || scheme == "http"
    }

    // Pictures: https from GitHub only. `redirect`: where github.com itself sends the request for an uploaded picture.
    static func isAllowedImage(_ url: URL?, redirect: Bool = false) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              url.user == nil, url.port == nil || url.port == 443 else { return false }
        if host == "github.com" || host.hasSuffix(".githubusercontent.com") { return true }
        return redirect && host.hasPrefix("github-production-") && host.hasSuffix(".s3.amazonaws.com")
            && host.split(separator: ".").count == 4
    }

    // MARK: Text -> lines and marks

    private enum Token: Equatable {
        case line(String)
        case code(String)
        case image(String, alt: String)
        case detailsStart(open: Bool)
        case detailsEnd
        case summaryStart
        case summaryEnd
    }

    private static func tokenize(_ body: String) -> [Token] {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out: [Token] = []
        var text: [String] = []
        var code: [String] = []
        var fence: String?
        func flush() { out += tokens(inText: text.joined(separator: "\n")); text = [] }
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let f = fence {
                if t.hasPrefix(f), t.allSatisfy({ $0 == f.first }) { out.append(.code(code.joined(separator: "\n"))); code = []; fence = nil }
                else { code.append(line) }
            } else if t.hasPrefix("```") || t.hasPrefix("~~~") {
                flush()
                fence = String(t.prefix(3))
            } else {
                text.append(line)
            }
        }
        if fence != nil { out.append(.code(code.joined(separator: "\n"))) }
        flush()
        return out
    }

    // `code` | comment | [![alt](src)](link) | ![alt](src) | <tag ...>
    private static let marks = try! NSRegularExpression(
        pattern: "(`[^`\\n]+`)|(<!--[\\s\\S]*?(?:-->|$))|(?:\\[)?!\\[([^\\]\\n]*)\\]\\(([^)\\s]+)[^)\\n]*\\)(?:\\]\\([^)\\n]*\\))?|<(/?)([A-Za-z][A-Za-z0-9]*)((?:\"[^\"]*\"|'[^']*'|[^>\"'])*)>")

    private static func tokens(inText text: String) -> [Token] {
        let ns = text as NSString
        var out: [Token] = []
        var current = ""
        var links: [String?] = []
        var last = 0
        func add(_ s: String) {
            let parts = s.components(separatedBy: "\n")
            for (n, p) in parts.enumerated() {
                current += p
                if n < parts.count - 1 { out.append(.line(current)); current = "" }
            }
        }
        func put(_ token: Token) {
            if !current.isEmpty { out.append(.line(current)); current = "" }
            out.append(token)
        }
        for m in marks.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            add(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            last = m.range.location + m.range.length
            if let code = group(1) { add(code); continue }
            if group(2) != nil { continue }
            if let src = group(4) { put(.image(src, alt: group(3) ?? "")); continue }
            guard let name = group(6)?.lowercased() else { continue }
            let closing = group(5) == "/"
            let attributes = group(7) ?? ""
            switch name {
            case "details": put(closing ? .detailsEnd : .detailsStart(open: has("open", in: attributes)))
            case "summary": put(closing ? .summaryEnd : .summaryStart)
            case "img": if let src = attribute("src", in: attributes) { put(.image(src, alt: attribute("alt", in: attributes) ?? "")) }
            case "b", "strong": add("**")
            case "i", "em": add("*")
            case "s", "del": add("~~")
            case "code", "kbd", "tt": add("`")
            case "br": add("\u{2028}")
            case "a":
                if closing { if let link = links.popLast(), let href = link { add("](" + href + ")") } }
                else {
                    let href = attribute("href", in: attributes).flatMap { isWebLink(URL(string: $0)) ? $0 : nil }
                    links.append(href)
                    if href != nil { add("[") }
                }
            case "h1", "h2", "h3", "h4", "h5", "h6":
                add(closing ? "\n" : "\n" + String(repeating: "#", count: Int(name.dropFirst()) ?? 2) + " ")
            case "li": add(closing ? "\n" : "\n* ")
            case "hr": add("\n---\n")
            case "p", "div", "ul", "ol", "table", "tr", "blockquote", "pre", "center": add("\n")
            default: break   // an unknown tag is left out, the text inside it stays
            }
        }
        add(ns.substring(from: last))
        if !current.isEmpty { out.append(.line(current)) }
        return out
    }

    private static func has(_ name: String, in attributes: String) -> Bool {
        let bare = attributes.replacingOccurrences(of: "\"[^\"]*\"|'[^']*'", with: "", options: .regularExpression)
        return bare.range(of: "(^|\\s)" + name + "(\\s|=|/|$)", options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func attribute(_ name: String, in attributes: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "(?:^|\\s)" + name + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", options: .caseInsensitive),
              let m = re.firstMatch(in: attributes, range: NSRange(attributes.startIndex..., in: attributes)) else { return nil }
        for i in 1...3 { if let r = Range(m.range(at: i), in: attributes) { return String(attributes[r]).replacingOccurrences(of: "&amp;", with: "&") } }
        return nil
    }

    // MARK: Lines and marks -> blocks

    private static func parse(_ tokens: [Token], _ i: inout Int, depth: Int) -> [Block] {
        var out: [Block] = []
        while i < tokens.count {
            let token = tokens[i]
            i += 1
            switch token {
            case .line(let line): if let b = block(line) { out.append(b) }
            case .code(let c): out.append(.code(c))
            case .image(let src, let alt):
                if let url = URL(string: src), isAllowedImage(url) { out.append(.image(url, alt: alt)) }
                else if !alt.isEmpty { out.append(.paragraph(alt)) }
            case .detailsEnd: if depth > 0 { return out }
            case .summaryStart, .summaryEnd: break
            case .detailsStart(let open):
                if depth >= maxDepth { continue }
                let summary = takeSummary(tokens, &i)
                let inside = parse(tokens, &i, depth: depth + 1)
                out.append(.details(summary: summary.isEmpty ? "Details" : summary, open: open, inside))
            }
        }
        return out
    }

    private static func takeSummary(_ tokens: [Token], _ i: inout Int) -> String {
        var n = i
        while n < tokens.count, case .line(let l) = tokens[n], l.trimmingCharacters(in: .whitespaces).isEmpty { n += 1 }
        guard n < tokens.count, tokens[n] == .summaryStart, let end = tokens[n...].firstIndex(of: .summaryEnd) else { return "" }
        i = end + 1
        return tokens[n..<end].compactMap { if case .line(let l) = $0 { return l.trimmingCharacters(in: .whitespaces) } else { return nil } }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func block(_ raw: String) -> Block? {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty { return nil }
        if line.count >= 3, let c = line.first, "-*_".contains(c), line.allSatisfy({ $0 == c || $0 == " " }), line.filter({ $0 == c }).count >= 3 { return .rule }
        let hashes = line.prefix(while: { $0 == "#" }).count
        if (1...6).contains(hashes), line.dropFirst(hashes).first == " " {
            return .heading(hashes, line.dropFirst(hashes).trimmingCharacters(in: .whitespaces))
        }
        if line.hasPrefix(">") { return .quote(line.drop(while: { $0 == ">" || $0 == " " }).trimmingCharacters(in: .whitespaces)) }
        let indent = raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let depth = min(indent / 2, 4)
        if let c = line.first, "-*+".contains(c), line.dropFirst().first == " " {
            var text = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("[ ] ") { text = "☐ " + text.dropFirst(4) }
            else if text.lowercased().hasPrefix("[x] ") { text = "☑ " + text.dropFirst(4) }
            return .item(depth: depth, marker: "•", text: text)
        }
        let digits = line.prefix(while: { ("0"..."9").contains($0) })
        let rest = line.dropFirst(digits.count)
        if (1...4).contains(digits.count), let c = rest.first, ".)".contains(c), rest.dropFirst().first == " " {
            return .item(depth: depth, marker: digits + ".", text: rest.dropFirst(2).trimmingCharacters(in: .whitespaces))
        }
        return .paragraph(line)
    }
}
