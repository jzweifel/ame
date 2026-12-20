# Reads a Claude Code transcript, as an array of its JSON lines, and prints either the
# Markdown body of a run record (--arg part body) or the facts that the record's
# frontmatter takes from the transcript (--arg part meta).
#
# Every meta value passes a strict pattern, so the frontmatter can carry no secret even
# when redaction of the body fails.

def text_of($c):
  if ($c | type) == "string" then $c
  elif ($c | type) == "array" then
    [$c[] | if .type == "text" then .text elif .type == "image" then "[image]" else empty end]
    | join("\n")
  else "" end;

# A fence longer than any run of backticks in the text, so the text can't close it.
def fence($s):
  ([$s | scan("`{3,}") | length] | max // 0) as $n
  | ("`" * ([$n + 1, 3] | max)) as $f
  | "\($f)\n\($s)\n\($f)";

def block:
  if .type == "text" then (.text | select(test("\\S")))
  elif .type == "tool_use" then
    "**Tool: \(.name)**\n\n"
    + fence(
      if (.input.command | type) == "string" then .input.command else (.input | tojson) end
    )
  elif .type == "tool_result" then
    "**Result\(if .is_error == true then " (error)" else "" end)**\n\n" + fence(text_of(.content))
  else empty end;

def messages:
  .[] | select((.type == "user" or .type == "assistant") and (.isMeta != true) and (.message | type) == "object");

def body:
  [
    messages
    | .message.content as $c
    | (if ($c | type) == "string" then [$c | select(test("\\S"))] else [$c[] | block] end) as $parts
    | select($parts | length > 0)
    | (if .type == "assistant" then "Assistant"
       elif ([$c | arrays | .[] | .type] | unique) == ["tool_result"] then "Tool results"
       else "User" end) as $who
    | "## \($who) · \(.timestamp // "")\n\n" + ($parts | join("\n\n"))
  ]
  | join("\n\n") + "\n";

def safe($re): if type == "string" and test($re) then . else null end;
def int: if type == "number" and . == floor then . else null end;

def meta:
  . as $all
  | [$all[] | select(.type == "assistant") | .message.content | arrays | .[] | select(.type == "tool_use" and .name == "Bash")] as $bash
  | (reduce ($all[] | select(.type == "user") | .message.content | arrays | .[] | select(.type == "tool_result")) as $r
      ({}; .[$r.tool_use_id] = text_of($r.content))) as $out
  | [$all[] | .timestamp | safe("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z$") // empty] as $times
  | {
      models: [$all[] | select(.type == "assistant") | .message.model | safe("^[A-Za-z0-9._:@/-]+$") // empty | select(. != "<synthetic>")] | unique,
      started: ($times | first),
      last: ($times | last),
      branch: ([$all[] | .gitBranch | safe("^[A-Za-z0-9._/-]+$") // empty] | last),
      # Charter ids that the session named to the charter tools, oldest first: the KM
      # helpers it ran, and /resume or /handoff, typed or called as a skill. The last one
      # is the charter the session worked on when it stopped.
      charters: [
        $all[]
        | if .type == "assistant" then
            .message.content | arrays | .[] | select(.type == "tool_use")
            | if .name == "Bash" then
                .input.command | strings
                | scan("\\b(?:ame-handoff\\s+(?:note|context|verdict)|ame-km\\s+charter-append)\\s+([0-9]+-[a-z0-9][a-z0-9-]*)(?![A-Za-z0-9_/.-])")[0]
              elif .name == "Skill" and (.input.skill | strings | test("^(resume|handoff)$")) then
                .input.args | strings | capture("^\\s*(?<id>[0-9]+-[a-z0-9][a-z0-9-]*)(\\s|$)").id
              else empty end
          elif .type == "user" then
            .message.content | strings
            | capture("<command-name>/?(resume|handoff)</command-name>[\\s\\S]*<command-args>\\s*(?<id>[0-9]+-[a-z0-9][a-z0-9-]*)\\s*</command-args>").id
          else empty end
      ],
      # PRs that the session opened or changed, from the gh commands and what they printed.
      prs: [
        $bash[]
        | select(.input.command | type == "string" and test("\\bgh\\s+pr\\s+(create|edit|ready|comment|reopen)\\b"))
        | (.input.command + "\n" + ($out[.id] // ""))
        | scan("https://github\\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/pull/[0-9]+")
      ] | unique,
      # The last JSON line that a smoke test printed.
      smoke: (
        [
          $bash[]
          | select(.input.command | type == "string" and test("#smoke\\b"))
          | ($out[.id] // "") | split("\n")[] | (fromjson? // empty) | objects
          | select(.result != null and .exit != null)
        ]
        | last
        | if . == null then null
          else {
            result: (.result | safe("^[a-z_]+$")),
            exit: (.exit | int),
            identity: (.identity | safe("^[a-z0-9-]+$")),
            image: (.image | safe("^[A-Za-z0-9._:/@-]+$")),
            seconds: (.seconds | int)
          }
          end
      )
    };

if $ARGS.named.part == "body" then body else meta end
