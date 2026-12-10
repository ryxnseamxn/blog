#!/usr/bin/env zsh
# Walks you through deploying everything to Railway: Postgres, the API, and the web app.
# Safe to re-run: each step checks whether it's already done and skips ahead.
#
#   ./deploy.zsh
#
# Lives at the repo root, next to app/ (the Expo app), api/ (the .NET API), and .railway/ (the IaC config).

setopt err_exit pipe_fail no_unset
autoload -U is-at-least

REPO_DIR=${0:A:h}
APP_DIR=$REPO_DIR/app
API_DIR=$REPO_DIR/api
IAC_DIR=$REPO_DIR/.railway
ADMIN_KEY_FILE=$HOME/.config/friendsgiving/admin-key
MIN_RAILWAY_CLI=5.42.1

source $REPO_DIR/prompts.zsh

# ─── Steps ───────────────────────────────────────────────────────────────────

check_tools() {
  step "1/6 · Checking your tools"
  require git     "xcode-select --install"
  require brew    'echo "Install Homebrew from https://brew.sh" && false'
  require node    "brew install node"
  require gh      "brew install gh"
  require railway "brew install railway"

  local railway_version=${${(z)$(railway --version)}[2]}
  if ! is-at-least $MIN_RAILWAY_CLI $railway_version; then
    warn "Railway CLI $railway_version is too old for infrastructure as code (needs $MIN_RAILWAY_CLI+)."
    confirm "Upgrade it with brew?" || fail "Upgrade the Railway CLI, then re-run me."
    brew upgrade railway
  fi
  ok "All tools present."
}

log_in_everywhere() {
  step "2/6 · Logging in"
  gh auth status >/dev/null 2>&1 || { info "GitHub first. A browser window will open."; gh auth login; }
  ok "GitHub: $(gh api user -q .login)"
  railway whoami >/dev/null 2>&1 || { info "Now Railway."; railway login; }
  ok "Railway: $(railway whoami)"
}

push_to_github() {
  step "3/6 · Getting the code onto GitHub"
  info "Railway deploys straight from GitHub, so the code has to live there."
  cd $REPO_DIR
  if [[ -n $(git status --porcelain) ]]; then
    info "You have uncommitted changes:"
    git status --short | head -20
    confirm "Commit all of them?" || fail "Commit or stash them yourself, then re-run me."
    local message
    ask message "Commit message" "Prepare for deploy"
    git add -A
    git commit -qm "$message"
    ok "Committed."
  fi
  git push -qu origin HEAD
  ok "Pushed to $(gh repo view --json url -q .url)"
}

point_railway_at_repo() {
  cd $REPO_DIR
  local slug=$(gh repo view --json nameWithOwner -q .nameWithOwner)
  grep -q "REPO = '$slug'" $IAC_DIR/railway.ts && return 0

  sed -i '' "s|^const REPO = '.*';|const REPO = '$slug';|" $IAC_DIR/railway.ts
  git commit -qm "Point Railway at $slug" $IAC_DIR/railway.ts
  git push -q
  ok "Railway will build from github.com/$slug."
}

apply_config() {
  step "4/6 · Setting up Railway"
  [[ -d $IAC_DIR/node_modules ]] || (cd $IAC_DIR && npm install --silent)
  point_railway_at_repo

  cd $REPO_DIR
  if ! railway status >/dev/null 2>&1; then
    if confirm "Create a new Railway project called \"friendsgiving\"? (No = pick an existing one)"; then
      railway init --name friendsgiving
    else
      railway link
    fi
  fi

  info "Here's what Railway will create or change:"
  railway config plan
  if confirm "Apply it?"; then
    info "If Railway says it can't access the repo, open railway.com → Account → Integrations,"
    info "give its GitHub app access to the repo, then re-run me."
    railway config apply
  fi

  set_admin_key
  # The web build bakes in the API's address, so both domains must exist before it builds.
  API_URL=$(service_domain api)
  APP_URL=$(service_domain web)
}

set_admin_key() {
  local variables=$(railway variable list --service api --kv 2>/dev/null || true)
  if [[ $variables == *Admin__ApiKey=* ]]; then
    ok "Admin key already set (yours is in $ADMIN_KEY_FILE if this machine made it)."
    return 0
  fi

  local key=$(openssl rand -hex 32)
  print -rn -- $key | railway variable set Admin__ApiKey --service api --stdin
  mkdir -p ${ADMIN_KEY_FILE:h}
  print -r -- $key > $ADMIN_KEY_FILE
  chmod 600 $ADMIN_KEY_FILE
  ok "Generated an admin key and saved it to $ADMIN_KEY_FILE"
  info "You'll paste it into the app's Admin screen once. Keep it secret."
}

# service_domain SERVICE — prints the service's https://*.up.railway.app URL, generating one if needed.
service_domain() {
  local find_domain="railway domain list --service $1 --json 2>/dev/null | grep -oE '[a-z0-9.-]+\.up\.railway\.app' | head -1 || true"
  local domain=$(eval $find_domain)
  if [[ -z $domain ]]; then
    railway domain --service $1 --port 8080 >&2
    domain=$(eval $find_domain)
  fi
  [[ -n $domain ]] || fail "Couldn't find the $1 service's Railway domain. Check its Networking tab."
  print -r -- "https://$domain"
}

deployments_json() {
  railway deployment list --service $1 --json 2>/dev/null || true
}

head_commit() {
  git -C $REPO_DIR rev-parse HEAD
}

# Pushes only rebuild a service when its folder changed (watch patterns), so a service that has
# never been deployed gets its first build uploaded from this machine instead.
ensure_deployed() {
  local service=$1 dir=$2
  if [[ $(deployments_json $service) == *'"id"'* ]]; then
    ok "$service has deployments; pushes to GitHub keep it up to date."
    return 0
  fi
  info "$service has never been deployed, so I'll upload its first build from here."
  (cd $REPO_DIR && railway up $dir --path-as-root --service $service --detach)
  [[ $service == api ]] && EXPECTED_VERSION=unknown
  return 0
}

deploy_services() {
  step "5/6 · Deploying the API and web app"
  cd $REPO_DIR
  ensure_deployed api api
  ensure_deployed web app
  wait_for_api
  wait_for_web
}

# Railway keeps the old build serving until the new one is healthy, so /health alone would pass
# straight away. Wait until the API reports the commit we just pushed. Local `railway up` builds
# have no commit hash, so for those /version reports "unknown".
wait_for_api() {
  local commit=${EXPECTED_VERSION:-$(head_commit)}
  local reported=$(curl -fsS --max-time 5 $API_URL/version 2>/dev/null || true)
  # Pushes that didn't touch api/ don't rebuild it, so any healthy version is fine then.
  if [[ -n $reported && -z ${EXPECTED_VERSION:-} ]] && git -C $REPO_DIR diff --quiet $reported HEAD -- api 2>/dev/null; then
    ok "API is up at $API_URL (no API changes since ${reported:0:7})."
    return 0
  fi

  info "Waiting for $API_URL to run ${commit:0:7}. Builds take a few minutes ☕"
  local attempt
  for attempt in {1..60}; do
    [[ $(curl -fsS --max-time 5 $API_URL/version 2>/dev/null) == $commit ]] && { print; ok "API is up at $API_URL"; return 0; }
    print -n "."
    sleep 10
  done
  print
  warn "The API still isn't running ${commit:0:7} after 10 minutes."
  info "Look at the build logs with: (cd $REPO_DIR && railway logs --service api)"
  confirm "Carry on anyway?" || exit 1
}

wait_for_web() {
  info "Waiting for the web app at $APP_URL…"
  local attempt
  for attempt in {1..60}; do
    if [[ $(curl -s -o /dev/null -w '%{http_code}' --max-time 5 $APP_URL/friendsgiving/deep-link-check) == 200 ]]; then
      print
      ok "Web app is up, and guest invite links load directly."
      return 0
    fi
    print -n "."
    sleep 10
  done
  print
  warn "The web app isn't answering at $APP_URL after 10 minutes."
  info "Look at the build logs with: (cd $REPO_DIR && railway logs --service web)"
}

finish() {
  step "6/6 · Wrapping up"
  print -P "\n%F{208}%B🦃 You're live!%b%f"
  print -P "  Web app:    %F{cyan}$APP_URL%f"
  print -P "  Admin:      %F{cyan}$APP_URL/admin%f   (key in $ADMIN_KEY_FILE)"
  print -P "  API:        %F{cyan}$API_URL%f"
  print -P "\n  From now on, pushing to GitHub redeploys whichever of app/ or api/ changed."
  print -P "  Re-run me any time to fix things up."
}

check_tools
log_in_everywhere
push_to_github
apply_config
deploy_services
finish
