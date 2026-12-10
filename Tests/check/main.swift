// Simulates speech against a script and checks the tracker follows it.
// Run: ./test.sh

import Foundation

func tokenize(_ text: String) -> [Token] {
    let s = text as NSString
    let regex = try! NSRegularExpression(pattern: "\\S+")
    return regex.matches(in: text, range: NSRange(location: 0, length: s.length)).compactMap { m in
        let n = normalize(s.substring(with: m.range))
        return n.isEmpty ? nil : Token(range: m.range, norm: n)
    }
}

/// Feeds the spoken words one at a time, the way partial results grow,
/// and returns how far into the script the tracker is after each one.
func follow(_ script: String, _ spoken: String) -> [Int] {
    let tokens = tokenize(script)
    var heard: [String] = []
    var target = 0
    var trail: [Int] = []
    for w in spoken.split(separator: " ") {
        heard.append(normalizeHeard(String(w)))
        if let g = alignSpeech(heard: heard, script: tokens, from: target) { target = g + 1 }
        trail.append(target)
    }
    return trail
}

/// Position just after the first script word equal to `word`.
func after(_ script: String, _ word: String) -> Int {
    tokenize(script).firstIndex { $0.norm == word }! + 1
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print((ok ? "ok    " : "FAIL  ") + name + (detail.isEmpty ? "" : "  — " + detail))
    if !ok { failures += 1 }
}

let script = """
We opened a small bakery on the corner.
Most mornings we would start at four,
mix the dough with the people on the early shift,
and figure out what was actually selling.
Then we'd try a new recipe
and put it in the window.
The oven was old,
but the bigger problem was the orders.
The suppliers sent exactly what the orders said,
and it still wasn't right for the people eating it.
"""
let total = tokenize(script).count

// 1. Reading it word for word reaches the end.
let exact = follow(script, script.replacingOccurrences(of: "\n", with: " "))
check("exact reading reaches the end", exact.last == total, "\(exact.last!)/\(total)")

// 2. Ad-libs and fillers don't stop it.
let adlib = follow(script, "so we opened like a really really small bakery on the corner and most mornings you know we would start at four and mix the dough with all the people on the early shift and figure out what was actually selling then we would try a new recipe and put it in the window")
check("ad-libbed reading keeps up", adlib.last! >= after(script, "window"), "reached \(adlib.last!), want \(after(script, "window"))")

// 3. It never moves backwards and never leaps ahead on one common word.
let steps = zip(adlib, adlib.dropFirst()).map { $1 - $0 }
check("never moves backwards", steps.allSatisfy { $0 >= 0 })
check("no big leaps", (steps.max() ?? 0) <= 5, "largest step \(steps.max() ?? 0)")

// 4. Someone else talking about unrelated things doesn't move it.
let other = follow(script, "great thanks for joining today can you tell me a bit about yourself and what you are looking for in your next role")
check("unrelated speech doesn't move it", other.last! <= 1, "moved to \(other.last!)")

// 5. A repeated phrase ("the orders") lands on its first copy, not the second.
let rep = follow(script, "we opened a small bakery on the corner most mornings we would start at four mix the dough with the people on the early shift and figure out what was actually selling then we'd try a new recipe and put it in the window the oven was old but the bigger problem was the orders")
check("repeated phrase lands on the first copy", rep.last == after(script, "orders"), "at \(rep.last!), want \(after(script, "orders"))")

// 6. Skipping a line: it catches up.
let skip = follow(script, "we opened a small bakery on the corner most mornings we would start at four and figure out what was actually selling then we'd try a new recipe")
check("catches up after a skipped line", skip.last == after(script, "recipe"), "at \(skip.last!), want \(after(script, "recipe"))")

print(failures == 0 ? "\nall checks passed" : "\n\(failures) check(s) failed")
exit(failures == 0 ? 0 : 1)
