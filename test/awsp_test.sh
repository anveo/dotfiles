#
# Tests for awsp in shell/aws-sso.sh, the function that picks the AWS profile
# a shell uses.
#
#   bash test/awsp_test.sh
#   zsh  test/awsp_test.sh
#
# `make check` runs it under both, since .bashrc and .zshrc both source the
# file. `aws` is a shim on PATH and the config file is a temp file, so nothing
# talks to AWS and no real login is read or changed.

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMPROOT=$(mktemp -d)
trap 'rm -rf "$TMPROOT"' EXIT
PASS=0
FAIL=0

pass() { PASS=$((PASS+1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
is() { # name got want
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (got '$2', want '$3')"; fi
}

mkdir -p "$TMPROOT/shims"
cat >"$TMPROOT/shims/aws" <<'EOF'
#!/bin/sh
echo "$*" >>"$AWSP_TEST_LOG"
case "$1" in
  sts) exit "$AWSP_TEST_STS_RC" ;;
  sso) exit "$AWSP_TEST_LOGIN_RC" ;;
esac
EOF
chmod +x "$TMPROOT/shims/aws"

cat >"$TMPROOT/config" <<'EOF'
[profile dev-sso]
sso_start_url=https://example.awsapps.com/start

[profile prod-sso]
sso_start_url=https://example.awsapps.com/start

[default]
region = us-east-1
EOF

export AWS_CONFIG_FILE="$TMPROOT/config"
export AWSP_TEST_LOG="$TMPROOT/log"
export AWSP_TEST_STS_RC=0 AWSP_TEST_LOGIN_RC=0
PATH="$TMPROOT/shims:$PATH"
unset AWS_PROFILE AWS_VAULT

. "$ROOT/shell/aws-sso.sh"

echo "== awsp =="

: >"$AWSP_TEST_LOG"
awsp prod-sso
is "a good login: uses the profile" "${AWS_PROFILE:-}" prod-sso
is "a good login: does not log in again" "$(grep -c '^sso login' "$AWSP_TEST_LOG")" 0

is "no argument: lists profiles, marking the one in use" \
  "$(awsp)" "$(printf '  dev-sso\n* prod-sso')"

awsp off
is "off: stops using the profile" "${AWS_PROFILE-unset}" unset

: >"$AWSP_TEST_LOG"
AWSP_TEST_STS_RC=1
awsp dev-sso
is "a lapsed login: logs in" "$(grep -c '^sso login --profile dev-sso$' "$AWSP_TEST_LOG")" 1
is "a lapsed login: then uses the profile" "${AWS_PROFILE:-}" dev-sso

unset AWS_PROFILE
AWSP_TEST_LOGIN_RC=1
awsp dev-sso 2>/dev/null
rc=$?
is "a failed login: returns non-zero" "$rc" 1
is "a failed login: leaves the profile unset" "${AWS_PROFILE-unset}" unset
AWSP_TEST_STS_RC=0
AWSP_TEST_LOGIN_RC=0

: >"$AWSP_TEST_LOG"
awsp nope 2>/dev/null
rc=$?
is "an unknown profile: returns non-zero" "$rc" 1
is "an unknown profile: leaves the profile unset" "${AWS_PROFILE-unset}" unset
is "an unknown profile: never calls aws" "$(wc -l <"$AWSP_TEST_LOG" | tr -d ' ')" 0

AWS_VAULT=prod
awsp dev-sso 2>/dev/null
rc=$?
is "inside aws-vault: refuses" "$rc" 1
is "inside aws-vault: leaves the profile unset" "${AWS_PROFILE-unset}" unset
unset AWS_VAULT

echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
