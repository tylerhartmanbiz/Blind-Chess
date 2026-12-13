import Foundation

let verbose = CommandLine.arguments.contains("-v")
var byTag: [String: (pass: Int, total: Int)] = [:]
var failures: [String] = []
for c in allCases {
    var s = byTag[c.tag] ?? (0, 0)
    s.total += 1
    switch outcome(c) {
    case .pass: s.pass += 1
    case .fail(let why): failures.append("[\(c.tag)] \"\(c.text)\" expected \(c.expect): \(why)")
    }
    byTag[c.tag] = s
}
validatorChecks(&failures)
for f in failures.prefix(verbose ? 10_000 : 60) { print("FAIL " + f) }
var p = 0, t = 0
for (tag, s) in byTag.sorted(by: { $0.key < $1.key }) {
    print(String(format: "%-14@ %5d / %5d  (%.1f%%)", tag as NSString, s.pass, s.total, 100.0 * Double(s.pass) / Double(max(s.total, 1))))
    p += s.pass; t += s.total
}
print(String(format: "TOTAL          %5d / %5d  (%.1f%%)", p, t, 100.0 * Double(p) / Double(max(t, 1))))
exit(failures.isEmpty ? 0 : 1)
