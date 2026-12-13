import std/[json, os, parsecsv, strutils, tempfiles, unittest]
import takajo
import takajopkg/takajoCore

test "separate PowerShell channels and computers in extracted records":
  let workDir = createTempDir("takajo-channels-", "")
  defer: removeDir(workDir)
  let timeline = workDir / "timeline.jsonl"
  let scriptId = "aa000000-0000-0000-0000-000000000001"
  let timestamp = "2026-01-08 10:00:00"
  proc record(channel, computer, text: string, part, total: int): string =
    $(%*{"Timestamp": timestamp, "RuleTitle": "Sample observation", "RuleID": "sample",
        "Level": "info", "Computer": computer, "Channel": channel, "EventID": 4104,
        "Details": {"ScriptBlock": text}, "ExtraFieldInfo": {"ScriptBlockId": scriptId,
        "MessageNumber": part, "MessageTotal": total}})

  writeFile(timeline, [
    record("PwSh", "host-a", "first ", 1, 2),
    record("PwShCore", "host-a", "core ", 1, 2),
    record("Microsoft-Windows-PowerShell/Operational", "host-a", "observation", 2, 2),
    record("PowerShellCore/Operational", "host-a", "entry", 2, 2),
    record("PwSh", "host-b", "another computer", 1, 1),
    record("Application", "host-a", "unrelated entry", 1, 1)
  ].join("\n"))
  let cmd = ExtractScriptBlocksCmd(timeline: timeline, output: workDir,
      level: "informational", skipProgressBar: true, displayTable: false)
  cmd.analyzeJSONLFile()

  let suffix = "-2026-01-08_10_00_00-" & scriptId & ".txt"
  check readFile(workDir / "WinPwSh" / ("host-a" & suffix)) == "first observation"
  check readFile(workDir / "PwShCore" / ("host-a" & suffix)) == "core entry"
  check readFile(workDir / "WinPwSh" / ("host-b" & suffix)) == "another computer"

  var summary: CsvParser
  summary.open(workDir / "Summary.csv")
  defer: summary.close()
  summary.readHeaderRow()
  var rows: seq[string]
  while summary.readRow():
    rows.add(summary.rowEntry("Computer Name") & "/" & summary.rowEntry("Channel") &
        "/" & summary.rowEntry("Records"))
  check rows == @["host-a/WinPwSh/2/2", "host-a/PwShCore/2/2", "host-b/WinPwSh/1/1"]
