# Agents reach GitHub with short-lived installation tokens of a GitHub App, never with a person's login.
# A minter outside the box namespaces holds the App's private key. For each box it mints a token for
# that identity's repos only, and writes it to the box namespace's github-token Secret. The box reads
# the token file on every call, because a Secret volume shows a new token only about two minutes later.
{ pkgs }:
let
  tokenFile = "/run/ame/github/token";
in
{
  inherit tokenFile;

  # Stands in for gh in the box. gh reads GH_TOKEN once at start, so each call reads the current file.
  gh = pkgs.writeShellScriptBin "gh" ''
    if [[ -s ${tokenFile} ]]; then
      GH_TOKEN=$(< ${tokenFile})
      export GH_TOKEN
    fi
    exec ${pkgs.lib.getExe pkgs.gh} "$@"
  '';

  # A git credential helper for https://github.com that answers with the current token.
  credentialHelper = pkgs.writeShellApplication {
    name = "ame-git-credential";
    text = ''
      if [[ ''${1:-} == get && -s ${tokenFile} ]]; then
        echo "username=x-access-token"
        echo "password=$(< ${tokenFile})"
      fi
    '';
  };

  minter = pkgs.writeShellApplication {
    name = "ame-github-token-minter";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
      kubectl
      openssl
    ];
    text = ''
      app=''${AME_GITHUB_APP_ID:?}
      key=''${AME_GITHUB_APP_KEY_FILE:?}
      api=''${AME_GITHUB_API_URL:-https://api.github.com}
      # One entry per box: {"namespace", "installation", "repositories"}.
      boxes=''${AME_GITHUB_BOXES:?}
      # Tokens live an hour. A new one 30 minutes in leaves the old one valid while the volume catches up.
      # The old token is never revoked, because the box may still read it.
      interval=''${AME_GITHUB_REFRESH_SECONDS:-1800}

      b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
      jwt() {
        local now header payload signature
        now=$(date +%s)
        header=$(printf '{"alg":"RS256","typ":"JWT"}' | b64)
        # GitHub allows 10 minutes. The issued time is a minute back, for clock drift.
        payload=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' $((now - 60)) $((now + 540)) "$app" | b64)
        signature=$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "$key" | b64)
        printf '%s.%s.%s' "$header" "$payload" "$signature"
      }

      mint_all() {
        local token box ns installation body new
        token=$(jwt)
        while read -r box; do
          ns=$(jq -r .namespace <<< "$box")
          installation=$(jq -r .installation <<< "$box")
          # Only this identity's repos, and no administration or workflow rights.
          body=$(jq -c '{repositories, permissions: {contents: "write", pull_requests: "write", issues: "write", metadata: "read"}}' <<< "$box")
          # Errexit is off inside a function called from a condition, so each step returns on failure.
          # A failed mint must never overwrite the box's last good token.
          new=$(curl -fsS -X POST \
            -H "Authorization: Bearer $token" \
            -H "Accept: application/vnd.github+json" \
            --data "$body" \
            "$api/app/installations/$installation/access_tokens" | jq -er .token) || return 1
          printf '%s' "$new" |
            kubectl create secret generic github-token --namespace "$ns" --from-file=token=/dev/stdin \
              --dry-run=client -o json |
            kubectl apply -f - > /dev/null || return 1
          echo "ame: wrote a new GitHub token for $ns"
        done < <(jq -c '.[]' <<< "$boxes")
      }

      while true; do
        if [[ -s $key ]] && mint_all; then
          sleep "$interval"
        else
          echo "ame: minting failed, retrying in 60 seconds" >&2
          sleep 60
        fi
      done
    '';
  };
}
