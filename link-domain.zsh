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
  local zone_id=$(cf -q zones list --name $ZONE 2>/dev/null | json_field 'data[0]?.id')
  if [[ -n $zone_id ]]; then
    ok "$ZONE is already on Cloudflare."
    return 0
  fi

  confirm "$ZONE isn't on your Cloudflare account yet. Add it?" || fail "Add it in the Cloudflare dashboard, then re-run me."
  local account_id=${CLOUDFLARE_ACCOUNT_ID:-$(cf -q accounts list | json_field 'data[0]?.id')}
  local zone=$(cf -q zones create --body "{\"name\":\"$ZONE\",\"type\":\"full\",\"account\":{\"id\":\"$account_id\"}}")
  ok "Added $ZONE."
  warn "Now go to wherever you bought $ZONE and set its nameservers to:"
  print -r -- $zone | json_field 'data.name_servers.join("\n")' | sed 's/^/    /'
  info "Cloudflare only answers for the domain once that's done (minutes to a few hours)."
  confirm "Done? (I'll keep going either way; records are ready when the nameservers switch)" || true
}

# upsert_record TYPE NAME CONTENT — creates the DNS-only record unless it already exists with that content.
upsert_record() {
  local existing=$(cf -q dns records list --zone $ZONE --type $1 --name $2 | json_field 'data.map(r => r.content).join(" ")')
  if [[ " $existing " == *" $3 "* || " $existing " == *" \"$3\" "* ]]; then
    ok "$1 $2 already set."
    return 0
  fi
  [[ -z $existing ]] || warn "$1 $2 already points at $existing; adding $3 alongside it. Delete the old one in Cloudflare if it's stale."
  local content=$3
  [[ $1 == TXT && $content != \"* ]] && content="\"$content\""
  cf -q dns records create --zone $ZONE --body "$(node -p 'JSON.stringify({type:process.argv[1],name:process.argv[2],content:process.argv[3],proxied:false,ttl:1})' $1 $2 $content)" >/dev/null
  ok "Added $1 $2 → $3"
}

# railway_domain_id SERVICE DOMAIN — prints the id of DOMAIN on SERVICE, or nothing.
railway_domain_id() {
  railway domain list --service $1 --json | json_field "data.domains.find(d => d.domain === '$2')?.id"
}

# wire_domain SERVICE DOMAIN — adds DOMAIN to the Railway service (unless it's there already)
# and creates the DNS records Railway asks for in Cloudflare.
wire_domain() {
  cd $REPO_DIR
  local id=$(railway_domain_id $1 $2)
  if [[ -n $id ]]; then
    ok "$2 is already on the $1 service."
  else
    railway domain $2 --service $1 --port 8080 >/dev/null
    id=$(railway_domain_id $1 $2)
    [[ -n $id ]] || fail "Railway didn't create $2. Try: railway domain $2 --service $1 --port 8080"
    ok "Added $2 to the $1 service."
  fi

  # Railway names record types like DNS_RECORD_TYPE_CNAME; Cloudflare wants CNAME.
  local records=$(railway domain status $id --service $1 --json | json_field '[
    ...data.domain.dnsRecords.map(r => [r.recordType.replace("DNS_RECORD_TYPE_", ""), r.fqdn, r.requiredValue]),
    ...(data.domain.verification?.verified ? [] : [["TXT", data.domain.verification.dnsHost + ".'$ZONE'", data.domain.verification.token]]),
  ].map(r => r.join(" ")).join("\n")')
  local type name value
  while read -r type name value; do
    [[ -n $value ]] && upsert_record $type $name $value
  done <<< $records
  info "Railway verifies the records and issues a certificate, usually within a few minutes."
}

link_web() {
  step "3/5 · Connecting $DOMAIN to the web app"
  wire_domain web $DOMAIN
}


# EXPO_PUBLIC_APP_URL is baked in at build time, so it lives in the IaC config and needs a fresh build.
use_domain_for_invites() {
  step "4/5 · Invite links"
  cd $REPO_DIR
  if grep -q "EXPO_PUBLIC_APP_URL: 'https://$DOMAIN'" .railway/railway.ts; then
    ok "Invite links already use https://$DOMAIN."
    return 0
  fi
  confirm "Make invite links use https://$DOMAIN? (Rebuilds the web app)" || return 0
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
  local api_domain=api.$ZONE
  confirm "Use $api_domain?" || ask api_domain "API domain"
  [[ $api_domain == *.* ]] || fail "\"$api_domain\" isn't a domain."
  wire_domain api $api_domain
  info "Once it's active, set EXPO_PUBLIC_API_BASE_URL in .railway/railway.ts to https://$api_domain,"
  info "then apply and rebuild the web app the same way step 4 does."
}

log_in_to_cloudflare
ask DOMAIN "Which domain should the site live at? (e.g. example.com)"
[[ -n $DOMAIN ]] || fail "Need a domain."
ensure_zone
link_web
use_domain_for_invites
link_api
print -P "\n%F{208}%B🦃 https://$DOMAIN is wired up.%b%f"
