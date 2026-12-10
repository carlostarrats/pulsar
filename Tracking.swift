// Word matching and speech-to-script alignment. No UI here, so it can be tested on its own.

import Foundation

// MARK: - Words

struct Token { let range: NSRange; let norm: String }

func normalize(_ s: String) -> String {
    String(String.UnicodeScalarView(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
}

let numberWords: [String: String] = [
    "0": "zero", "1": "one", "2": "two", "3": "three", "4": "four", "5": "five",
    "6": "six", "7": "seven", "8": "eight", "9": "nine", "10": "ten", "11": "eleven",
    "12": "twelve", "20": "twenty", "100": "hundred", "1000": "thousand",
]

func normalizeHeard(_ s: String) -> String {
    let n = normalize(s)
    return numberWords[n] ?? n
}

func levenshtein(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var prev = Array(0...b.count)
    for i in 1...a.count {
        var cur = [i] + Array(repeating: 0, count: b.count)
        for j in 1...b.count {
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
        }
        prev = cur
    }
    return prev[b.count]
}

func wordsMatch(_ script: String, _ heard: String) -> Bool {
    if script == heard { return true }
    if script.count >= 4 && heard.count >= 4 && (script.hasPrefix(heard) || heard.hasPrefix(script)) { return true }
    // One-letter slips on longer words ("contractor"/"contractors"), but not
    // different words that happen to rhyme ("doing"/"going").
    if script.count >= 6 && script.first == heard.first && abs(script.count - heard.count) <= 1
        && levenshtein(script, heard) <= 1 { return true }
    return false
}

/// Finds where in the script the most recent speech lands.
///
/// Rather than matching one word at a time, this aligns the last several
/// heard words against a window of the script (local alignment, like a
/// fuzzy diff). Extra words you throw in and words you skip only cost a
/// little, so ad-libs don't derail it. Moving further ahead needs more
/// evidence, which keeps the highlight from leaping on a common word.
/// Returns the index of the script word the speech has reached, or nil.
func alignSpeech(heard: [String], script: [Token], from cursor: Int) -> Int? {
    let tail = Array(heard.suffix(10))
    guard !tail.isEmpty, cursor < script.count else { return nil }
    let ws = max(0, cursor - 8), we = min(script.count, cursor + 30)
    let s = Array(script[ws..<we]).map(\.norm)
    let m = tail.count, n = s.count
    var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
    var best: (g: Int, rank: Double)? = nil
    for i in 1...m {
        for j in 1...n {
            let hit = wordsMatch(s[j - 1], tail[i - 1])
            let gain = hit ? (s[j - 1].count >= 4 ? 3 : 2) : -2
            // An extra spoken word (ad-lib) costs 1; a skipped script word costs 2.
            dp[i][j] = max(0, dp[i - 1][j - 1] + gain, dp[i - 1][j] - 1, dp[i][j - 1] - 2)
            // Only alignments that end on a matched word among the two newest heard words.
            guard hit, i >= m - 1 else { continue }
            let g = ws + j - 1
            let d = g - cursor
            guard d >= 0 else { continue }
            let score = dp[i][j]
            let needed: Int
            switch d {
            case 0: needed = 2
            case 1: needed = 3
            case 2...4: needed = 5
            case 5...12: needed = 8
            default: needed = 11
            }
            guard score >= needed else { continue }
            let rank = Double(score) - 0.3 * Double(d)
            if best == nil || rank > best!.rank { best = (g, rank) }
        }
    }
    return best?.g
}
