type processObject = ref object
    timeStamp: string
    procName: string
    processID: string
    processGUID: string
    parentProcessGUID: string
    cmdline: string
    parentCmdline: string
    children: seq[processObject]

proc `==`*(a, b: processObject): bool =
    return a.processGUID == b.processGUID

proc cmpTimeStamp(a, b: processObject): int =
    cmp(a.timeStamp, b.timeStamp)

proc printIndentedProcessTree(p: processObject, indent: string = "",
        stairNum: int = 0, need_sameStair: seq[bool], parentsStair: bool): seq[string] =
    ## プロセスオブジェクトからプロセスツリーを画面上に表示するためのプロシージャ

    var ret: seq[string] = @[]
    ret = @[indent & p.procName & " (" & p.timeStamp & " / " &
            p.processID &
            " / " & p.processGUID &
            " / " & p.parentProcessGUID &
            ")"]

    var childStairNum = stairNum + 1
    var childPreStairStr = ""
    var cnt = 1

    # プロセスの階層数に応じて、親階層がつながっていることを表現するための`  |`を付与する
    while childStairNum > cnt:
        if need_sameStair[cnt-1] and not parentsStair:
            childPreStairStr &= "  │"
        else:
            childPreStairStr &= "    "
        inc cnt
    for childNum, children in enumerate(p.children):
        # Display chile process
        var childIndentStr = childPreStairStr
        if len(p.children) == childNum + 1:
            childIndentStr &= "  └ "
        else:
            childIndentStr &= "  ├ "
        var next_need_sameStair = need_sameStair
        next_need_sameStair.add(len(children.children) > 1)
        ret = concat(ret, printIndentedProcessTree(children, childIndentStr,
                childStairNum, next_need_sameStair, childNum + 1 == len(p.children)))
    return ret

proc moveProcessObjectToChild(mvSource: processObject,
        target: var processObject, output: var processObject) =
    ## Procedure for moving a process object to a child process
    for i, childProc in target.children:
        if childProc.processGUID == mvSource.parentProcessGUID and
                output.children.len - 1 >= i:
            # Added to a separate table because assertion errors occur when the number of elements changes during iteration
            output.children[i].children.add(mvSource)
            output.children[i].children = sorted(deduplicate(output.children[
                    i].children), cmpTimeStamp)
            return
        else:
            if output.children.len - 1 < i:
                continue
            var c = childProc
            moveProcessObjectToChild(mvSource, c, output.children[i])

proc createProcessObj(jsonLine: JsonNode, isParent: bool): processObject =
    var foundProcTbl = initTable[string, string]()
    if isParent:
        try:
            foundProcTbl["ParentImage"] = jsonLine["ExtraFieldInfo"][
                    "ParentImage"].getStr("N/A")
        except KeyError:
            foundProcTbl["ParentImage"] = "N/A"
        return processObject(
                           timeStamp: "N/A",
                           procName: foundProcTbl["ParentImage"],
                           processID: $jsonLine["Details"]["ParentPID"].getInt(),
                           processGUID: normalizeGuid(jsonLine["Details"][
                                   "ParentPGUID"].getStr("N/A")),
                           parentProcessGUID: "N/A",
                           cmdline: "",
                           parentCmdline: "")
    try:
        let eventProcessID = jsonLine["Details"]["PID"].getInt()
        foundProcTbl["PID"] = $eventProcessID
    except KeyError:
        foundProcTbl["PID"] = "No PID Found"
    return processObject(
            timeStamp: jsonLine["Timestamp"].getStr("N/A"),
            procName: jsonLine["Details"]["Proc"].getStr("N/A"),
            processID: foundProcTbl["PID"],
            processGUID: normalizeGuid(jsonLine["Details"]["PGUID"].getStr("N/A")),
            parentProcessGUID: normalizeGuid(jsonLine["Details"]["ParentPGUID"].getStr("N/A")),
            cmdline: jsonLine["Details"]["Cmdline"].getStr("N/A"),
            parentCmdline: jsonLine["Details"]["ParentCmdline"].getStr("N/A"))

proc sysmonProcessTree(output: string = "", processGuid: string,
        quiet: bool = false, timeline: string) =
    let startTime = epochTime()
    checkArgs(quiet, timeline, "informational")

    if not isGuid(processGuid):
        echo "The format of the Process GUID specified with the -p option is invalid. Please specify a valid Process GUID."
        quit(1)
    # Timelines may have GUIDs with or without braces, so compare them in one form.
    let processGuid = normalizeGuid(processGuid)

    echo ""
    echo "Running the Process Tree module"
    echo ""

    var stockedProcObjTbl = newTable[string, processObject]()
    var parentsProcStocks = newSeq[string]()
    var parentPGUIDTbl = newTable[string, string]()
    var procFoundCount = 0
    var oldestProc: processObject
    var passGuid = initHashSet[string]()
    passGuid.incl(processGuid)
    var filePaths = getTargetExtFileLists(timeline, ".jsonl", true)
    for timelinePath in filePaths:
        for line in lines(timelinePath):
            let
                jsonLine = parseJson(line)
                channel = jsonLine["Channel"].getStr("N/A")
                eventId = jsonLine["EventID"].getInt(0)
                ruleTitle = jsonLine["RuleTitle"].getStr("N/A")

            # Found a Sysmon 1 process creation event.
            # This assumes info level events are enabled and there won't be more than one Sysmon 1 event for a process.
            if channel == "Sysmon" and eventId == 1 and (ruleTitle ==
                    "Proc Exec" or ruleTitle == "Proc Exec (Sysmon Alert)"):
                if normalizeGuid(jsonLine["Details"]["PGUID"].getStr("N/A")) in passGuid or
                        normalizeGuid(jsonLine["Details"]["ParentPGUID"].getStr("N/A")) in passGuid:
                    let obj = createProcessObj(jsonLine, false)
                    if procFoundCount == 0:
                        let parentObj = createProcessObj(jsonLine, true)
                        stockedProcObjTbl[parentObj.processGUID] = parentObj
                        stockedProcObjTbl[parentObj.processGUID].children.add(obj)
                        parentPGUIDTbl[parentObj.processGUID] = obj.processGUID
                        oldestProc = parentObj
                    passGuid.incl(obj.processGUID)
                    passGuid.incl(obj.parentProcessGUID)
                    # Link child processes to their parents
                    stockedProcObjTbl[obj.processGUID] = obj
                    if obj.parentProcessGUID == processGUID:
                        stockedProcObjTbl[processGUID].children.add(obj)
                    elif obj.parentProcessGUID in stockedProcObjTbl:
                        stockedProcObjTbl[obj.parentProcessGUID].children.add(obj)
                    parentPGUIDTbl[obj.parentProcessGUID] = obj.processGUID
                    inc procFoundCount
                elif procFoundCount == 0:
                    parentsProcStocks.add(line)

    if procFoundCount == 0:
        echo "The process was not found."
        echo ""
        return

    # search ancestor process
    var parentsKey = ""
    for i in countdown(len(parentsProcStocks) - 1, 0):
        let jsonLine = parseJson(parentsProcStocks[i])
        if normalizeGuid(jsonLine["Details"]["PGUID"].getStr("N/A")) in passGuid:
            let obj = createProcessObj(jsonLine, false)
            let child = stockedProcObjTbl[parentPGUIDTbl[obj.processGUID]]
            passGuid.incl(obj.processGUID)
            passGuid.incl(obj.parentProcessGUID)
            stockedProcObjTbl[obj.processGUID] = obj
            stockedProcObjTbl[obj.processGUID].children.add(child)
            parentPGUIDTbl[obj.parentProcessGUID] = obj.processGUID
            parentsKey = obj.processGUID
            oldestProc = obj
            if normalizeGuid(jsonLine["Details"]["ParentPGUID"].getStr("N/A")) in passGuid:
                let parentObj = createProcessObj(jsonLine, true)
                stockedProcObjTbl[parentObj.processGUID] = parentObj
                stockedProcObjTbl[parentObj.processGUID].children.add(obj)
                oldestProc = parentObj
    if processGuid notin stockedProcObjTbl:
        echo "The process was not found."
        echo ""
        return

    # Sort process tree
    var target = processGuid
    if parentsKey != "":
        target = parentsKey
    if oldestProc == stockedProcObjTbl[target]:
        oldestProc = stockedProcObjTbl[target]
    else:
        oldestProc.children.add(stockedProcObjTbl[target])
        oldestProc.children = sorted(deduplicate(oldestProc.children), cmpTimeStamp)

    var outProc = oldestProc
    for mvSrcProc in stockedProcObjTbl.values:
        moveProcessObjectToChild(mvSrcProc, oldestProc, outProc)

    # Display process tree for the specified process root
    var outStrSeq: seq[string] = @[]
    let root_multi_child = outProc.children.len() > 1
    outStrSeq = concat(outStrSeq, printIndentedProcessTree(outProc,
            need_sameStair = @[root_multi_child], parentsStair = false))

    if output != "":
        let f = open(output, fmWrite)
        defer: f.close()
        for line in outStrSeq:
            f.writeLine(line)
        echo fmt"Saved File {output}"
        echo ""
    else:
        for line in outStrSeq:
            if line.contains(fmt" / {processGuid} / "):
                styledEcho(fgGreen, line)
            else:
                echo line
        echo ""

    # Collect and display command line info sorted by timestamp
    type cmdlineEntry = tuple[timeStamp: string, parentCmdline: string, cmdline: string]
    var cmdlineEntries: seq[cmdlineEntry] = @[]
    for _, procObj in stockedProcObjTbl:
        if procObj.timeStamp != "N/A" and procObj.cmdline != "" and procObj.cmdline != "N/A":
            cmdlineEntries.add((procObj.timeStamp, procObj.parentCmdline, procObj.cmdline))
    cmdlineEntries.sort(proc(a, b: cmdlineEntry): int = cmp(a.timeStamp, b.timeStamp))

    if cmdlineEntries.len() > 0:
        var cmdlineOutSeq: seq[string] = @[]
        cmdlineOutSeq.add("Command line timeline:")
        cmdlineOutSeq.add("")
        for entry in cmdlineEntries:
            cmdlineOutSeq.add(entry.timeStamp & " " & entry.parentCmdline & " -> " & entry.cmdline)
        cmdlineOutSeq.add("")

        if output != "":
            let f = open(output, fmAppend)
            defer: f.close()
            for line in cmdlineOutSeq:
                f.writeLine(line)
        else:
            for line in cmdlineOutSeq:
                echo line

    outputElapsedTime(startTime)
