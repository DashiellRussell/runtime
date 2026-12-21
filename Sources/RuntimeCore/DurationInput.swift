import Foundation

enum DurationInput {
    // Bare numbers are minutes. Colon notation starts with hours.
    static func seconds(_ input: String) -> Int? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty, text.count <= 64 else { return nil }
        func number(_ s: Substring) -> Int? {
            guard !s.isEmpty, s.count <= 7, s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(s)
        }
        let total: Int
        if let minutes = number(text[...]) {
            total = minutes * 60
        } else if text.contains(":") {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false)
            guard (2...3).contains(parts.count), let hours = number(parts[0]),
                  parts[1].count == 2, let minutes = number(parts[1]), minutes < 60 else { return nil }
            var seconds = 0
            if parts.count == 3 {
                guard parts[2].count == 2, let s = number(parts[2]), s < 60 else { return nil }
                seconds = s
            }
            total = hours * 3600 + minutes * 60 + seconds
        } else {
            var remainder = text[...]
            var sum = 0
            var previous = Int.max
            while !remainder.isEmpty {
                let part = remainder.prefix(while: { $0.isNumber })
                guard let n = number(part) else { return nil }
                remainder = remainder.dropFirst(part.count).drop(while: { $0.isWhitespace })
                let multiplier: Int
                switch remainder.first {
                case "h": multiplier = 3600
                case "m": multiplier = 60
                case "s": multiplier = 1
                default: return nil
                }
                guard multiplier < previous else { return nil }
                sum += n * multiplier
                previous = multiplier
                remainder = remainder.dropFirst().drop(while: { $0.isWhitespace })
            }
            total = sum
        }
        return (1...359_999).contains(total) ? total : nil
    }
}
