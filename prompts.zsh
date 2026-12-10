# Shared prompt helpers for deploy.zsh and link-domain.zsh.

step() { print -P "\n%F{208}%B━━ $1 ━━%b%f" }
info() { print -P "%F{180}›%f $1" }
ok()   { print -P "%F{green}✔%f $1" }
warn() { print -P "%F{yellow}!%f $1" }
fail() { print -P "%F{red}✘ $1%f"; exit 1 }

# Without a terminal every prompt reads an empty answer, which confirm takes as yes.
[[ -t 0 ]] || { print -P "%F{red}✘ Run me in a terminal; I ask questions along the way.%f"; exit 1 }

# confirm "Question?" — Enter means yes.
confirm() {
  local reply
  read -r "reply?$(print -P "%F{cyan}?%f $1 [Y/n] ")"
  [[ -z $reply || $reply == [Yy]* ]]
}

# ask VAR "Question" [default]
ask() {
  local reply
  read -r "reply?$(print -P "%F{cyan}?%f $2${3:+ [$3]}: ")"
  typeset -g "$1=${reply:-${3:-}}"
}

# require COMMAND "how to install it"
require() {
  (( $+commands[$1] )) && return 0
  warn "$1 isn't installed."
  confirm "Install it now with \`$2\`?" || fail "Install $1 yourself, then re-run me."
  eval "$2"
  rehash
}

