# Checks the parts of the smoke test that need no cluster: its arguments, its result line,
# and the managed settings it expects for each staging identity.
{
  pkgs,
  mkAme,
  mkDeploy,
  mkSmoke,
}:
let
  ame = mkAme (
    import ../examples/staging
    // {
      inherit pkgs;
      profile = "staging";
    }
  );
  smoke = mkSmoke {
    inherit pkgs ame;
    deploy = mkDeploy {
      inherit pkgs ame;
      defaultFlags = [
        "--load"
        "none"
      ];
    };
    defaultIdentity = "stg-a";
  };
in
pkgs.runCommand "ame-smoke-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
  smoke=${pkgs.lib.getExe smoke}
  # Runs the smoke test, which must stop before it reaches a cluster, and checks its status and one stdout line.
  expect() {
    local want=$1 filter=$2
    shift 2
    local status=0
    "$smoke" "$@" > out 2> /dev/null || status=$?
    if [[ $status != "$want" ]]; then
      echo "ame-smoke $*: exit $status, want $want" >&2
      exit 1
    fi
    if [[ $(wc -l < out) != 1 ]] || ! jq -e "$filter" out > /dev/null; then
      echo "ame-smoke $*: bad result line:" >&2
      cat out >&2
      exit 1
    fi
  }

  # No --context: never fall back to the current context, which could be a real cluster.
  expect 64 '.result == "usage" and .identity == "stg-a" and .claude_code.want == "${ame.claudeCodeVersion}"'
  expect 64 '.result == "usage" and (.detail | test("no identity nope"))' --context ame-stg --identity nope
  expect 64 '.result == "usage" and (.detail | test("--bogus"))' --context ame-stg --bogus
  expect 64 '.result == "usage" and .context == "" and .exit == 64' --context
  "$smoke" --help 2> /dev/null

  # Each identity's expected settings are its own stack's, and they carry the managed hooks.
  for login in stg-a stg-b; do
    case $login in
      stg-a) stack=${ame.stacks.stg-a} ;;
      stg-b) stack=${ame.stacks.stg-b} ;;
    esac
    # Staging boxes ship every skill in skills/, with the text of this checkout.
    # hello is the example layer's own skill.
    diff -r --exclude hello ${../skills} "$stack/managed/.claude/skills"
    grep -qF "$login) expected=$stack/managed/managed-settings.json" "$smoke"
    jq -e '.hooks.PreToolUse[0].matcher == "Bash" and (.hooks.SessionStart | length) == 1' \
      "$stack/managed/managed-settings.json" > /dev/null
  done
  # stg-a is in the ame team and stg-b is not, so their expected settings differ.
  # A bare "! cmp" would not stop the build, because set -e ignores negated commands.
  if cmp -s ${ame.stacks.stg-a}/managed/managed-settings.json ${ame.stacks.stg-b}/managed/managed-settings.json; then
    echo "stg-a and stg-b expect the same managed settings" >&2
    exit 1
  fi

  touch $out
''
