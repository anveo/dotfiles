# awsp: pick the AWS profile this shell uses, through AWS SSO instead of
# aws-vault.
#
#   awsp prod-sso   use that profile, logging in first if the login has run out
#   awsp            list the profiles, with a * on the one in use
#   awsp off        stop using a profile
#
# `aws sso login --profile X` only saves a login; it does not make X the
# profile later commands use. awsp does both, by exporting AWS_PROFILE. Unlike
# `aws-vault exec` it changes the current shell and starts no subshell, so
# leave with `awsp off`, not `exit`. The zsh prompt shows the profile (see
# zsh/spaceship-prompt/sections/aws_sso.zsh).

# Profile names from the AWS config file, one per line.
__awsp_profiles() {
  sed -n 's/^\[profile  *\(.*\)\]$/\1/p' "${AWS_CONFIG_FILE:-$HOME/.aws/config}" 2>/dev/null
}

awsp() {
  local profile="${1:-}" name

  if [ -z "$profile" ]; then
    __awsp_profiles | while IFS= read -r name; do
      if [ "$name" = "${AWS_PROFILE:-}" ]; then
        echo "* $name"
      else
        echo "  $name"
      fi
    done
    return 0
  fi

  if [ "$profile" = off ]; then
    unset AWS_PROFILE
    return 0
  fi

  # aws-vault puts access keys in the environment, and the AWS CLI prefers
  # those over AWS_PROFILE, so the switch would silently do nothing.
  if [ -n "${AWS_VAULT:-}" ]; then
    echo "awsp: this shell is an aws-vault session ($AWS_VAULT); exit it first" >&2
    return 1
  fi

  if ! __awsp_profiles | grep -qxF -- "$profile"; then
    echo "awsp: no profile '$profile' in ${AWS_CONFIG_FILE:-$HOME/.aws/config}" >&2
    return 1
  fi

  if ! command -v aws >/dev/null 2>&1; then
    echo "awsp: the aws command is not installed" >&2
    return 1
  fi

  # Ask AWS who we are; if that fails, the login is missing or has run out.
  if ! aws sts get-caller-identity --profile "$profile" >/dev/null 2>&1; then
    aws sso login --profile "$profile" || return
  fi

  export AWS_PROFILE="$profile"
}

# zsh: complete profile names.
if [ -n "${ZSH_VERSION:-}" ] && command -v compdef >/dev/null 2>&1; then
  _awsp() { compadd off $(__awsp_profiles); }
  compdef _awsp awsp
fi
