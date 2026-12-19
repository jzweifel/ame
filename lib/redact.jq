# Pass 1 secret redaction, in steps that ame-run-capture runs in turn. Each match becomes
# [REDACTED:<rule>]. Input is raw text, read with -Rs.
#
#   values   Splits one secret file (--arg rule) into the values to look for.
#   exact    Replaces every value (--slurpfile values), longest first, and counts them per rule.
#   gitleaks Replaces what a gitleaks report (--slurpfile report) found, and counts them per rule.
#
# exact and gitleaks print {text, counts}.

def clean: gsub("[^A-Za-z0-9._-]"; "");
def marker($rule): "[REDACTED:\($rule | clean)]";

# The whole file when it is one token, such as a token file, and every long piece of it,
# such as a key in a kubeconfig or a line of a PEM key. Short pieces are names and
# punctuation, and replacing them would garble the transcript.
def values:
  [
    (gsub("^\\s+|\\s+$"; "") | select(length >= 8 and (test("\\s") | not))),
    (splits("[\\s\"',;:=]+") | select(length >= 20))
  ]
  | unique
  | map({rule: $ARGS.named.rule, value: .});

def exact:
  reduce ($ARGS.named.values[0] | unique_by(.value) | sort_by(-(.value | length)) | .[]) as $v
    ({text: ., counts: {}};
      (.text | split($v.value)) as $parts
      | if ($parts | length) > 1 then
          .text = ($parts | join(marker($v.rule)))
          | .counts[$v.rule | clean] += ($parts | length) - 1
        else . end);

# gitleaks reports the secret it found. A secret that it found after decoding, such as
# base64, isn't on its lines as reported, so those whole lines go instead.
def gitleaks:
  . as $text
  | ($text | split("\n")) as $lines
  | ($ARGS.named.report[0] | map(
      .Secret as $s
      | ($lines[.StartLine - 1 : ([.EndLine, .StartLine] | max)] | join("\n")) as $where
      | . + {literal: (($s | length) > 0 and ($where | contains($s)))}
    )) as $found
  | reduce ($found[] | select(.literal | not)) as $f
      ({lines: ($text | split("\n")), counts: {}};
        reduce range($f.StartLine - 1; [$f.EndLine, $f.StartLine] | max) as $i (.; .lines[$i] = marker($f.RuleID))
        | .counts[$f.RuleID | clean] += 1)
  | {text: (.lines | join("\n")), counts}
  | reduce ($found[] | select(.literal) | {rule: .RuleID, value: .Secret}) as $v (.;
      (.text | split($v.value)) as $parts
      | if ($parts | length) > 1 then
          .text = ($parts | join(marker($v.rule)))
          | .counts[$v.rule | clean] += ($parts | length) - 1
        else . end);

if $ARGS.named.step == "values" then values
elif $ARGS.named.step == "exact" then exact
else gitleaks end
