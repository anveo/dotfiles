#!/usr/bin/env zsh
#
# Tests for the aws_sso prompt section
# (zsh/spaceship-prompt/sections/aws_sso.zsh).
#
#   zsh test/aws_sso_section_test.sh
#
# `make check` runs it. The AWS config file and the login-token directory are
# temp files, and spaceship's drawing function is a stub that prints what it
# was asked to draw, so no real login is read and spaceship is not needed.

ROOT=${0:A:h:h}
TMPROOT=$(mktemp -d)
trap 'rm -rf "$TMPROOT"' EXIT
PASS=0
FAIL=0

pass() { PASS=$((PASS+1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
is() { # name got want
  if [[ $2 == "$3" ]]; then pass "$1"; else fail "$1 (got '$2', want '$3')"; fi
}

cat >"$TMPROOT/config" <<'EOF'
[profile good]
sso_start_url=https://good.awsapps.com/start
sso_role_name=dev # a comment

[profile prod-good]
sso_start_url = https://good.awsapps.com/start

[profile lapsed]
sso_start_url=https://lapsed.awsapps.com/start

[profile never]
sso_start_url=https://never.awsapps.com/start

[profile renews]
sso_session = corp

[sso-session corp]
sso_start_url = https://renews.awsapps.com/start

[profile keys]
region = us-east-1

[default]
region = us-east-1
EOF

mkdir "$TMPROOT/cache"
# The good login has an old file too: the newest one is the one that counts.
print -r -- '{"startUrl": "https://good.awsapps.com/start", "expiresAt": "2000-01-01T00:00:00Z", "accessToken": "x"}' >"$TMPROOT/cache/good-old.json"
print -r -- '{"startUrl": "https://good.awsapps.com/start", "expiresAt": "2099-01-01T00:00:00Z", "accessToken": "x"}' >"$TMPROOT/cache/good.json"
print -r -- '{"startUrl": "https://lapsed.awsapps.com/start", "expiresAt": "2000-01-01T00:00:00Z", "accessToken": "x"}' >"$TMPROOT/cache/lapsed.json"
print -r -- '{"startUrl": "https://renews.awsapps.com/start", "expiresAt": "2000-01-01T00:00:00Z", "refreshToken": "x"}' >"$TMPROOT/cache/renews.json"
# The CLI also keeps a file here that belongs to no login.
print -r -- '{"clientId": "x", "expiresAt": "2000-01-01T00:00:00Z"}' >"$TMPROOT/cache/client.json"

export AWS_CONFIG_FILE="$TMPROOT/config"
SPACESHIP_AWS_SSO_CACHE_DIR="$TMPROOT/cache"
SPACESHIP_AWS_SSO_COLOR=orange
unset AWS_PROFILE AWS_VAULT

# Prints "<color>|<text>" for what the section asked spaceship to draw.
spaceship::section::v4() { print -r -- "$2|${@[-1]}" }

source "$ROOT/zsh/spaceship-prompt/sections/aws_sso.zsh"

# What the section draws with AWS_PROFILE set to $1.
draw() { AWS_PROFILE=$1 spaceship_aws_sso }

echo "== aws_sso section =="

is "no profile: draws nothing"            "$(spaceship_aws_sso)" ""
is "a good login: the profile name"       "$(draw good)"      "orange|good"
is "a prod profile: red"                  "$(draw prod-good)" "red|prod-good"
is "a login that ran out: says expired"   "$(draw lapsed)"    "orange|lapsed (expired)"
is "never logged in: says logged out"     "$(draw never)"     "orange|never (logged out)"
is "a login the CLI renews: no warning"   "$(draw renews)"    "orange|renews"
is "a profile without SSO: just the name" "$(draw keys)"      "orange|keys"
is "inside aws-vault: draws nothing"      "$(AWS_VAULT=prod draw good)" ""
is "switched off: draws nothing"          "$(SPACESHIP_AWS_SSO_SHOW=false draw good)" ""

unset TZ
draw good >/dev/null
is "leaves the shell's time zone alone"   "${TZ-unset}" unset

echo "passed $PASS, failed $FAIL"
[[ $FAIL -eq 0 ]]
