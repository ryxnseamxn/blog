#!/usr/bin/env zsh
# Points your own domain at the web app on Railway, with DNS on Cloudflare.
# Optionally gives the API its own domain too (not required: the app can keep using the Railway URL).
#
#   ./link-domain.zsh
#
# Needs ./deploy.zsh to have run first, so the web service exists.

setopt err_exit pipe_fail no_unset

REPO_DIR=${0:A:h}

source ${0:A:h}/prompts.zsh

# json_field EXPRESSION — evaluates a JS expression against JSON on stdin (bound to `data`).
json_field() { node -e "let s='';process.stdin.on('data',c=>s+=c).on('end',()=>{const raw=JSON.parse(s);const data=raw?.result ?? raw;console.log($1 ?? '')})" }

log_in_to_cloudflare() {
  step "1/5 · Cloudflare"
  require cf "npm install --global cf"
  cf auth whoami >/dev/null 2>&1 || { info "A browser window will open to log in to Cloudflare."; cf auth login; }
  ok "Logged in to Cloudflare."
}

# Adds the domain to Cloudflare if it isn't there yet. Sets ZONE.
ensure_zone() {
  step "2/5 · Your domain on Cloudflare"
  ZONE=${(j:.:)${(s:.:)DOMAIN}[-2,-1]}
  local zone_id=$(cf zones list --name $ZONE 2>/dev/null | json_field 'data[0]?.id')
  if [[ -n $zone_id ]]; then
    ok "$ZONE is already on Cloudflare."
    return 0
  fi

  confirm "$ZONE isn't on your Cloudflare account yet. Add it?" || fail "Add it in the Cloudflare dashboard, then re-run me."
  local account_id=${CLOUDFLARE_ACCOUNT_ID:-$(cf accounts list | json_field 'data[0]?.id')}
  local zone=$(cf zones create --body "{\"name\":\"$ZONE\",\"type\":\"full\",\"account\":{\"id\":\"$account_id\"}}")
  ok "Added $ZONE."
  warn "Now go to wherever you bought $ZONE and set its nameservers to:"
  print -r -- $zone | json_field 'data.name_servers.join("\n")' | sed 's/^/    /'
  info "Cloudflare only answers for the domain once that's done (minutes to a few hours)."
  confirm "Done? (I'll keep going either way; records are ready when the nameservers switch)" || true
}

# upsert_record TYPE NAME CONTENT — creates the DNS-only record unless it already exists with that content.
upsert_record() {
  local existing=$(cf dns records list --zone $ZONE --type $1 --name $2 | json_field 'data.map(r => r.content).join(" ")')
  if [[ " $existing " == *" $3 "* || " $existing " == *" \"$3\" "* ]]; then
    ok "$1 $2 already set."
    return 0
  fi
  [[ -z $existing ]] || warn "$1 $2 already points at $existing; adding $3 alongside it. Delete the old one in Cloudflare if it's stale."
  local content=$3
  [[ $1 == TXT && $content != \"* ]] && content="\"$content\""
  cf dns records create --zone $ZONE --body "$(node -p 'JSON.stringify({type:process.argv[1],name:process.argv[2],content:process.argv[3],proxied:false,ttl:1})' $1 $2 $content)" >/dev/null
  ok "Added $1 $2 → $3"
}

# Dashboards show records as TYPE NAME VALUE rows; this lets you paste them one by one.
paste_records() {
  info "Paste each record as: TYPE NAME VALUE (e.g. TXT _cf-custom-hostname.$DOMAIN abc123). Empty line when done."
  local line type name value
  while true; do
    read -r "line?$(print -P '%F{cyan}record>%f ')"
    [[ -z $line ]] && return 0
    read -r type name value <<< $line
    [[ -n $value ]] || { warn "Need three parts: TYPE NAME VALUE"; continue; }
    upsert_record ${(U)type} ${name%.} ${value%.}
  done
}

link_web() {
  step "3/5 · Connecting $DOMAIN to the web app"
  cd $REPO_DIR
  railway domain $DOMAIN --service web --port 8080
  info "Railway just listed the records it needs."
  paste_records
  info "Railway verifies the records and issues a certificate, usually within a few minutes."
  confirm "Does the domain show as active in the web service's Networking tab?" || warn "Check the records in Cloudflare; re-running me is safe."
}

# EXPO_PUBLIC_APP_URL is baked in at build time, so it lives in the IaC config and needs a fresh build.
use_domain_for_invites() {
  step "4/5 · Invite links"
  confirm "Make invite links use https://$DOMAIN? (Rebuilds the web app)" || return 0
  cd $REPO_DIR
  sed -i '' "s|EXPO_PUBLIC_APP_URL: '.*'|EXPO_PUBLIC_APP_URL: 'https://$DOMAIN'|" .railway/railway.ts
  git commit -qm "Use $DOMAIN for invite links" .railway/railway.ts
  git push -q
  railway config apply
  railway up app --path-as-root --service web --detach
  ok "Invite links will use https://$DOMAIN once the build finishes."
}

link_api() {
  step "5/5 · API domain (optional)"
  info "The app already reaches the API at its Railway URL, so this is just cosmetic."
  confirm "Give the API its own domain too?" || return 0
  local api_domain
  ask api_domain "API domain" api.$ZONE
  cd $REPO_DIR
  railway domain $api_domain --service api --port 8080
  info "Railway just listed the records it needs."
  paste_records
  info "Once Railway shows the domain as active, set EXPO_PUBLIC_API_BASE_URL in .railway/railway.ts"
  info "to https://$api_domain, then apply and rebuild the web app the same way step 4 does."
}

log_in_to_cloudflare
ask DOMAIN "Which domain should the site live at? (e.g. example.com)"
[[ -n $DOMAIN ]] || fail "Need a domain."
ensure_zone
link_web
use_domain_for_invites
link_api
print -P "\n%F{208}%B🦃 https://$DOMAIN is wired up.%b%f"
