# Turns rclone's --use-json-log lines into readable log lines and collects
# the final stats of the call.
#
# Variables (set with -v):
#   logfile    file to append formatted lines to (besides stdout)
#   statsfile  file that receives "transfers bytes deleted_lines" and the last error
#   prefix     text put in front of every line, e.g. "[rclone]"

# Read the JSON string value of `key` from line `s` (handles \" and \\).
function jstr(s, key,    p, i, c, n, out) {
    p = index(s, "\"" key "\":\"")
    if (p == 0) return ""
    i = p + length(key) + 4
    n = length(s)
    out = ""
    while (i <= n) {
        c = substr(s, i, 1)
        if (c == "\\") {
            c = substr(s, i + 1, 1)
            if (c == "n" || c == "t" || c == "r") c = " "
            out = out c
            i += 2
            continue
        }
        if (c == "\"") break
        out = out c
        i++
    }
    return out
}

# Read the JSON integer value of `key` from line `s` (0 if absent).
function jnum(s, key,    p, r) {
    p = index(s, "\"" key "\":")
    if (p == 0) return 0
    r = substr(s, p + length(key) + 3)
    if (match(r, /^[0-9]+/)) return substr(r, 1, RLENGTH) + 0
    return 0
}

BEGIN { transfers = 0; bytes = 0; deleted = 0; lasterr = "" }

{
    if (substr($0, 1, 1) != "{") {
        # Not JSON (e.g. a panic or plain output): pass it through.
        t = ""
        line = $0
    } else {
        t = jstr($0, "time")
        t = substr(t, 1, 10) " " substr(t, 12, 8)
        lvl = toupper(jstr($0, "level"))
        obj = jstr($0, "object")
        msg = jstr($0, "msg")
        sub(/[ ]+$/, "", msg)
        sub(/^[ ]+/, "", msg)
        if (index($0, "\"stats\":{") > 0) {
            transfers = jnum($0, "transfers")
            bytes = jnum($0, "bytes")
            lvl = "STATS"
        }
        if (msg == "Deleted") deleted++
        line = sprintf("%-6s %s%s", lvl, (obj != "" ? obj ": " : ""), msg)
        if (lvl == "ERROR" || lvl == "CRITICAL") lasterr = (obj != "" ? obj ": " : "") msg
    }
    if (t == "" || t == " ") out = prefix " " line
    else out = t " " prefix " " line
    print out
    fflush()
    if (logfile != "") { print out >> logfile; fflush(logfile) }
}

END {
    if (statsfile != "") {
        print transfers " " bytes " " deleted > statsfile
        print substr(lasterr, 1, 300) >> statsfile
        close(statsfile)
    }
}
