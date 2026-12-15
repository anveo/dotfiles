# AWS SSO
#
# Shows $AWS_PROFILE when the shell has picked an AWS profile without aws-vault
# (see awsp in shell/aws-sso.sh), and says so when the SSO login behind that
# profile has run out. Inside an aws-vault session this stays quiet and the
# awsvault section shows instead.

# ------------------------------------------------------------------------------
# Configuration
# ------------------------------------------------------------------------------

SPACESHIP_AWS_SSO_SHOW="${SPACESHIP_AWS_SSO_SHOW=true}"
SPACESHIP_AWS_SSO_PREFIX="${SPACESHIP_AWS_SSO_PREFIX=""}"
SPACESHIP_AWS_SSO_SUFFIX="${SPACESHIP_AWS_SSO_SUFFIX="$SPACESHIP_PROMPT_DEFAULT_SUFFIX "}"
# Same icon as the awsvault section (aws_vault.zsh is sourced first).
SPACESHIP_AWS_SSO_SYMBOL="${SPACESHIP_AWS_SSO_SYMBOL="${SPACESHIP_AWSVAULT_SYMBOL-}"}"
SPACESHIP_AWS_SSO_COLOR="${SPACESHIP_AWS_SSO_COLOR="208"}"
# Used instead when the profile name contains "prod".
SPACESHIP_AWS_SSO_PROD_COLOR="${SPACESHIP_AWS_SSO_PROD_COLOR="red"}"
# Where the AWS CLI keeps its SSO login tokens.
SPACESHIP_AWS_SSO_CACHE_DIR="${SPACESHIP_AWS_SSO_CACHE_DIR="$HOME/.aws/sso/cache"}"

# ------------------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------------------

# Sets REPLY to the value of key $2 in section [$1] of the AWS config file.
# Returns non-zero, with REPLY empty, when the key is not there.
spaceship_aws_sso::config_get() {
  emulate -L zsh
  setopt extendedglob
  local section=$1 key=$2 file=${AWS_CONFIG_FILE:-$HOME/.aws/config} line current
  REPLY=
  [[ -r $file ]] || return 1
  while IFS= read -r line || [[ -n $line ]]; do
    line=${${line##[[:space:]]#}%%[[:space:]]#}
    if [[ $line == \[*\] ]]; then
      current=${line[2,-2]}
    elif [[ $current == "$section" && $line == ${key}[[:space:]]#=* ]]; then
      REPLY=${${line#*=}##[[:space:]]#}
      return 0
    fi
  done <$file
  return 1
}

# Sets REPLY to the login state of profile $1: " (expired)", " (logged out)",
# or empty when the login is good or cannot be judged from here. Reads only
# local files, so it is cheap enough to run on every prompt.
spaceship_aws_sso::login_state() {
  emulate -L zsh
  setopt extendedglob
  local section="profile $1" url file content latest now
  local match mbegin mend MATCH MBEGIN MEND
  [[ $1 == default ]] && section=default

  # The login URL sits on the profile itself, or on the [sso-session] it names.
  if spaceship_aws_sso::config_get "$section" sso_session; then
    spaceship_aws_sso::config_get "sso-session $REPLY" sso_start_url
  else
    spaceship_aws_sso::config_get "$section" sso_start_url
  fi
  url=$REPLY
  REPLY=
  # Not an SSO profile (static keys, say): nothing to report.
  [[ -n $url ]] || return 0

  for file in $SPACESHIP_AWS_SSO_CACHE_DIR/*.json(N); do
    content=$(<$file)
    [[ $content == *\"startUrl\":[[:space:]]#\"$url\"* ]] || continue
    # With a refresh token the CLI renews the login by itself, so a past
    # expiry time here does not mean the next command will fail.
    [[ $content == *\"refreshToken\"* ]] && return 0
    [[ $content =~ '"expiresAt":[[:space:]]*"([^"]+)"' ]] || continue
    [[ ${match[1]} > $latest ]] && latest=${match[1]}
  done

  if [[ -z $latest ]]; then
    REPLY=" (logged out)"
    return 0
  fi

  # The CLI writes UTC times like 2026-12-16T04:19:32Z, which sort as text.
  zmodload zsh/datetime
  local -x TZ=UTC
  strftime -s now '%Y-%m-%dT%H:%M:%S' $EPOCHSECONDS
  [[ $now > ${latest[1,19]} ]] && REPLY=" (expired)"
  return 0
}

# ------------------------------------------------------------------------------
# Section
# ------------------------------------------------------------------------------

# Shows the AWS profile selected with $AWS_PROFILE.
spaceship_aws_sso() {
  [[ $SPACESHIP_AWS_SSO_SHOW == false ]] && return

  # aws-vault's credentials win over AWS_PROFILE; the awsvault section has it
  [[ -n $AWS_VAULT ]] && return

  [[ -z $AWS_PROFILE ]] && return

  local color=$SPACESHIP_AWS_SSO_COLOR REPLY
  [[ $AWS_PROFILE == *prod* ]] && color=$SPACESHIP_AWS_SSO_PROD_COLOR

  spaceship_aws_sso::login_state "$AWS_PROFILE"

  # Show prompt section
  spaceship::section::v4 \
    --color "$color" \
    --prefix "$SPACESHIP_AWS_SSO_PREFIX" \
    --suffix "$SPACESHIP_AWS_SSO_SUFFIX" \
    --symbol "$SPACESHIP_AWS_SSO_SYMBOL" \
    "$AWS_PROFILE$REPLY"
}
