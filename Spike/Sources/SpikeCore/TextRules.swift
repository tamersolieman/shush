import Foundation

public enum TextRules {
    /// Arabic text is left alone in this version: true when most letters are Arabic.
    public static func isMostlyArabic(_ text: String) -> Bool {
        var arabic = 0
        var letters = 0
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            letters += 1
            switch scalar.value {
            case 0x0600...0x06FF, 0x0750...0x077F, 0x08A0...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF:
                arabic += 1
            default:
                break
            }
        }
        return letters > 0 && arabic * 2 > letters
    }

    public static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    /// Blank lines separate paragraphs.
    public static func paragraphs(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Converts an LSP position (line, UTF-16 column) into a UTF-16 offset in `text`,
    /// which is what macOS text ranges count in.
    public static func utf16Offset(line: Int, character: Int, in text: String) -> Int {
        let units = Array(text.utf16)
        var offset = 0
        var remaining = line
        while remaining > 0 && offset < units.count {
            if units[offset] == 10 { remaining -= 1 }
            offset += 1
        }
        return min(offset + character, units.count)
    }
}
