import AppKit
import PDFKit
import UniformTypeIdentifiers

enum FileContentSearchService {
    enum Reader { case text, pdf, word, indexed }

    static func reader(for item: FileItem, info: URLResourceValues) -> Reader? {
        let ext = item.url.pathExtension.lowercased()
        switch ext {
        case "docx" where info.isRegularFile == true && (item.size ?? Int.max) <= 8 * 1024 * 1024:
            return .word
        case "doc", "docx", "docm", "xls", "xlsx", "xlsm", "ppt", "pptx", "pptm",
             "key", "keynote", "pages", "numbers", "odt", "ods", "odp", "rtf", "rtfd", "epub":
            return .indexed
        default: break
        }
        guard info.isRegularFile == true else { return nil }
        if ext == "pdf" { return .pdf }
        if FileCategory.classify(item) == .code || info.contentType?.conforms(to: .text) == true ||
            ["txt", "md", "markdown", "log", "tex", "csv", "tsv", "ini", "cfg", "conf", "rst"].contains(ext) ||
            ["makefile", "dockerfile", "readme", "license"].contains(item.name.lowercased()) {
            return .text
        }
        return nil
    }

    // Keep only a small window around the first match, even for very long lines.
    private struct Matcher {
        var remaining: [String]
        var excerpt: String?
        var tail = ""
        let overlap: Int

        init(_ terms: SearchTerms) {
            remaining = terms.words
            overlap = max(64, remaining.map(\.count).max() ?? 0)
        }

        mutating func feed(_ part: String) -> String? {
            let text = tail + part
            for word in remaining {
                guard let range = text.range(of: word, options: .caseInsensitive) else { continue }
                if excerpt == nil {
                    let start = text.index(range.lowerBound, offsetBy: -24, limitedBy: text.startIndex) ?? text.startIndex
                    let end = text.index(range.upperBound, offsetBy: 64, limitedBy: text.endIndex) ?? text.endIndex
                    let body = text[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    excerpt = (start == text.startIndex ? "" : "…") + body + (end == text.endIndex ? "" : "…")
                }
                remaining.removeAll { $0 == word }
            }
            if remaining.isEmpty { return excerpt }
            tail = String(text.suffix(overlap))
            return nil
        }
    }

    static func snippet(at url: URL, reader: Reader, terms: SearchTerms) throws -> String? {
        var matcher = Matcher(terms)
        switch reader {
        case .indexed: return nil
        case .word:
            // Spotlight can miss a phrase spanning multiple Chinese word tokens.
            // Only import small DOCX files on an index miss, off the main actor.
            return try autoreleasepool {
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                let document = try NSAttributedString(data: data, options: [
                    .documentType: NSAttributedString.DocumentType.officeOpenXML
                ], documentAttributes: nil)
                return matcher.feed(document.string)
            }
        case .pdf:
            let header = try FileHandle(forReadingFrom: url)
            defer { try? header.close() }
            guard let bytes = try header.read(upToCount: 1024),
                  bytes.range(of: Data("%PDF-".utf8)) != nil else { throw CocoaError(.fileReadCorruptFile) }
            guard let pdf = PDFDocument(url: url), !pdf.isLocked else { throw CocoaError(.fileReadCorruptFile) }
            for page in 0..<pdf.pageCount {
                try Task.checkCancellation()
                let text = autoreleasepool { pdf.page(at: page)?.string ?? "" }
                if let found = matcher.feed(text + "\n") { return found }
            }
        case .text:
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var encoding: String.Encoding?
            var carry = Data()
            while true {
                try Task.checkCancellation()
                let bytes = try handle.read(upToCount: 65536) ?? Data()
                if bytes.isEmpty {
                    if !carry.isEmpty { throw CocoaError(.fileReadInapplicableStringEncoding) }
                    break
                }
                carry.append(bytes)
                if encoding == nil {
                    if carry.starts(with: [0xff, 0xfe]) { encoding = .utf16LittleEndian }
                    else if carry.starts(with: [0xfe, 0xff]) { encoding = .utf16BigEndian }
                    else { encoding = .utf8 }
                }
                // A read can split a multibyte character. Preserve its bytes for the next read.
                var decoded: String?
                for trim in 0...min(3, carry.count) {
                    if let text = String(data: carry.dropLast(trim), encoding: encoding ?? .utf8) {
                        decoded = text
                        carry = Data(carry.suffix(trim))
                        break
                    }
                }
                guard let text = decoded else { throw CocoaError(.fileReadInapplicableStringEncoding) }
                if let found = matcher.feed(text) { return found }
            }
        }
        return nil
    }
}
