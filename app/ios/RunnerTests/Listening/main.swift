import AVFoundation

// Finding the place by listening (locate-by-listening 3.2 and 3.3) without a device: `run.sh` next
// to this file. The cut is checked with files whose content tells the time; the choice of an engine,
// the language data and the order of requests with stand-ins for the system. No recognition runs
// here, so nothing depends on what this Mac has installed. Exit status 0 when every check passes.

var failures: [String] = []
var checks = 0

func expect<T: Equatable>(_ got: T, _ want: T, _ what: String) {
  checks += 1
  if got != want { failures.append("\(what): wanted \(want), got \(got)") }
}

let work = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()

await checkCut()
await checkOddFiles()
await checkJoinedFiles()
checkClock()
await checkLanguages()
await checkEngines()
await checkMissingModel()
await checkFallback()
await checkRequests()
checkCauses()
await checkLegacy()

if failures.isEmpty {
  print("listening: \(checks) checks passed")
} else {
  failures.forEach { print("FAILED \($0)") }
  exit(1)
}
