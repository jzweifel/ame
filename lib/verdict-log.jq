# The handoff verdict log. Input: one object per handoff note, slurped, as ame-handoff log
# gathers them: {charter, seq, from_run, reason, created, orphan, verdicts: [{file, run, data}]}.
# A verdict's data is its YAML as JSON, or null when it doesn't parse.
#
# Prints one entry per handoff, then a summary, as JSON lines (--arg format json) or text.

# What is wrong with one verdict. Its run is the resume run named in its file name.
def problems($run):
  if type != "object" then ["the file is not a YAML map"]
  else [
    (if .verdict == "approve" or .verdict == "reject" then empty else "verdict is not approve or reject" end),
    (if (.gaps | type) == "array" and all(.gaps[]; type == "string" and test("\\S")) then empty
     else "gaps is not a list of text" end),
    (if .verdict == "reject" and ((.gaps | arrays | length) // 0) == 0 then "a reject names no gap" else empty end),
    (if .to_run == $run then empty else "to_run is not the run in the file name" end),
    (if .recorded_by == $run then empty else "recorded_by is not the run in the file name" end),
    (if .decided_by == "owner" then empty else "decided_by is not owner" end),
    (if (.at | type) == "string" and (.at | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+(Z|[+-][0-9:]+)$")) then empty
     else "at is not a timestamp" end)
  ] end;

def entry:
  .verdicts |= map(
    .data as $d
    | .run as $r
    | (if ($d | type) == "object" then $d else {} end) as $o
    | {file, run, verdict: $o.verdict, gaps: ($o.gaps // []), at: $o.at, problems: ($d | problems($r))}
  )
  # The latest valid verdict decides. A later verdict on the same note is a second resume.
  | ([.verdicts[] | select(.problems == [])] | sort_by(.at) | last) as $last
  | .status = (
      if .orphan then "orphan"
      elif (.verdicts | length) == 0 then "missing"
      elif $last == null then "invalid"
      elif $last.verdict == "approve" then "approved"
      else "rejected" end
    )
  | del(.orphan);

def summary($entries):
  ($entries | map(select(.status != "orphan"))) as $notes
  | {
      handoffs: ($notes | length),
      logged: ($notes | map(select(.status == "approved" or .status == "rejected")) | length),
      approved: ($notes | map(select(.status == "approved")) | length),
      rejected: ($notes | map(select(.status == "rejected")) | length),
      missing: ($notes | map(select(.status == "missing")) | length),
      invalid_verdicts: ([$entries[].verdicts[] | select(.problems != [])] | length),
      orphan_verdicts: ([$entries[] | select(.status == "orphan") | .verdicts[]] | length)
    };

def text_line:
  "\(.charter) \(.seq) \(.from_run) \(.status)"
  + (if .reason then " reason=\(.reason)" else "" end)
  + ([.verdicts[] | select(.problems == [] and .verdict == "reject") | .gaps | length] | add // 0
     | if . > 0 then " gaps=\(.)" else "" end)
  + ([.verdicts[] | select(.problems != []) | "\n  \(.file): \(.problems | join("; "))"] | join(""));

($ARGS.named.since // "") as $since
| [.[] | select($since == "" or .orphan or ((.created // "") >= $since)) | entry] as $entries
| summary($entries) as $s
| if $ARGS.named.format == "json" then
    ($entries[] | tojson), ({summary: $s} | tojson)
  else
    ($entries[] | text_line),
    "",
    "handoffs: \($s.handoffs)",
    "with a valid verdict: \($s.logged) (approved \($s.approved), rejected \($s.rejected))",
    "without a verdict: \($s.missing)",
    "invalid verdicts: \($s.invalid_verdicts)",
    "verdicts without a note: \($s.orphan_verdicts)"
  end
