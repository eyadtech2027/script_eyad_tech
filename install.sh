#!/bin/bash
# ============================================================================
#  EYAD TECH - VPN Manager (SSH / VLESS / VMess / Trojan / Shadowsocks)
#  Supported: Ubuntu 20.04 / 22.04 (Debian 10+ also works)
#  Usage    : bash <(curl -sL https://raw.githubusercontent.com/USER/REPO/main/install.sh)
#  After install, type:  menu
# ============================================================================

SCRIPT_URL="https://raw.githubusercontent.com/eyadtech2027/script_eyad_tech/main/install.sh"
SCRIPT_VERSION="v2.2"
SCRIPT_BUILD="v2.1-r2"   # bump to force the auto-update on existing servers
OWNER_NAME="EYAD TECH"      # يظهر فـ خانة OWNER (بدّلو بـ t.me/اسمك إلا بغيتي)

# ---------------------------- Colors ----------------------------------------
R='\033[1;31m'; G='\033[1;32m'; Y='\033[1;33m'; B='\033[1;34m'
M='\033[1;35m'; C='\033[1;36m'; W='\033[1;37m'; N='\033[0m'

# ---------------------------- Paths / Constants -----------------------------
APP_DIR="/etc/eyadtech"
DOMAIN_FILE="/etc/eyadtech_domain"
DB_FILE="$APP_DIR/xray_users.db"          # proto|name|expiry
FLAG_FILE="$APP_DIR/.installed"
XRAY_CONF="/usr/local/etc/xray/config.json"
NGINX_CONF="/etc/nginx/conf.d/eyadtech.conf"
LOG_FILE="/var/log/eyadtech_install.log"
INFO_FILE="$APP_DIR/server_info"          # cached: ip / isp / city

# proto -> local port / ws path (Nginx proxies these on 80/443)
PORT_VLESS=10001; PORT_VMESS=10002; PORT_TROJAN=10003; PORT_SS=10004
PORT_SSHWS=10005                           # local SSH-over-WebSocket bridge
NGINX_EXTRA_PORTS="8080 8880 2052 2082 2086 2095"   # extra no-TLS ports (Cloudflare HTTP ports)
TLS_EXTRA_PORTS="8443"                              # extra TLS port served by HAProxy

SS_METHOD="aes-256-gcm"

# ---------------------------- Small helpers ---------------------------------

check_root() {
    if [[ $EUID -ne 0 ]]; then
        err "This script must be run as root. Use: sudo -i"
        exit 1
    fi
}

check_os() {
    # shellcheck disable=SC1091
    . /etc/os-release 2>/dev/null
    case "${ID:-}" in
        ubuntu|debian) ;;
        *) err "Unsupported OS. Use Ubuntu 20.04/22.04 or Debian."; exit 1 ;;
    esac
}

run_step() {
    local msg="$1"; shift
    printf "${C}[*]${N} %-45s" "$msg ..."
    if "$@" >>"$LOG_FILE" 2>&1; then
        echo -e "${G}DONE${N}"
    else
        echo -e "${R}FAILED${N}  (see $LOG_FILE)"
        return 1
    fi
}

valid_name() { [[ "$1" =~ ^[A-Za-z0-9_-]{3,32}$ ]]; }

load_server_info() {
    [[ -n "$SERVER_IP" ]] && return
    if [[ -f "$INFO_FILE" && -n "$(find "$INFO_FILE" -mmin -1440 2>/dev/null)" ]]; then
        { IFS= read -r SERVER_IP; IFS= read -r SERVER_ISP; IFS= read -r SERVER_CITY; } < "$INFO_FILE"
    fi
    if [[ -z "$SERVER_IP" ]]; then
        SERVER_IP="$(curl -s4 --max-time 6 ifconfig.me 2>/dev/null)"
        [[ -z "$SERVER_IP" ]] && SERVER_IP="$(curl -s4 --max-time 6 api.ipify.org 2>/dev/null)"
        [[ "$SERVER_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || SERVER_IP=""
        if [[ -n "$SERVER_IP" ]]; then
            SERVER_ISP="$(curl -s --max-time 5 ipinfo.io/org 2>/dev/null | sed 's/^AS[0-9]* //')"
            SERVER_CITY="$(curl -s --max-time 5 ipinfo.io/city 2>/dev/null)"
            [[ "$SERVER_ISP"  == *[\{\<]* ]] && SERVER_ISP=""
            [[ "$SERVER_CITY" == *[\{\<]* ]] && SERVER_CITY=""
            mkdir -p "$APP_DIR"
            printf '%s\n%s\n%s\n' "$SERVER_IP" "$SERVER_ISP" "$SERVER_CITY" > "$INFO_FILE"
        fi
    fi
    [[ -z "$SERVER_IP"   ]] && SERVER_IP="Unknown"
    [[ -z "$SERVER_ISP"  ]] && SERVER_ISP="Unknown"
    [[ -z "$SERVER_CITY" ]] && SERVER_CITY="Unknown"
}

get_ip() { load_server_info; echo "$SERVER_IP"; }

valid_domain() { [[ "$1" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$ ]]; }

# returns 0 only if the domain's A record points to this server
check_domain_dns() {
    local d="$1" ip resolved
    valid_domain "$d" || { err "Invalid domain format."; return 1; }
    ip="$(get_ip)"
    resolved="$(dig +short A "$d" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$')"
    if grep -qx "$ip" <<< "$resolved"; then
        ok "DNS check passed ($d -> $ip)"; return 0
    fi
    err "Domain does NOT point to this server."
    echo -e "  ${Y}Server IP         :${N} $ip"
    echo -e "  ${Y}Domain resolves to:${N} ${resolved:-nothing (no A record)}"
    if [[ -n "$resolved" ]] && is_cf_ip "$(head -1 <<<"$resolved")"; then
        warn "This domain is proxied by Cloudflare (orange cloud). Set it to 'DNS only' until SSL is issued."
    fi
    warn "Set the A record to $ip (Cloudflare: 'DNS only'), wait a bit, then retry."
    return 1
}

get_domain() { [[ -s "$DOMAIN_FILE" ]] && tr -d '[:space:]' < "$DOMAIN_FILE"; }

has_tls() {
    local d; d="$(get_domain)"
    [[ -n "$d" && -f "/etc/letsencrypt/live/$d/fullchain.pem" ]]
}

get_host() {
    local d; d="$(get_domain)"
    [[ -n "$d" ]] && echo "$d" || get_ip
}

# ============================================================================
#  INSTALLATION
# ============================================================================
install_packages() {
    export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
    apt-get update -y &&
    apt-get upgrade -y -o Dpkg::Options::="--force-confold" &&
    apt-get install -y nginx curl jq socat certbot python3-certbot-nginx \
        dnsutils ufw openssl cron lsb-release haproxy
}

install_xray() {
    bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install \
        && [[ -x /usr/local/bin/xray ]]
}

configure_ssh() {
    local f
    for f in /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf; do
        [[ -f "$f" ]] || continue
        sed -i -E 's/^\s*#?\s*PasswordAuthentication\s+.*/PasswordAuthentication yes/' "$f"
    done
    grep -qE '^PasswordAuthentication yes' /etc/ssh/sshd_config || echo "PasswordAuthentication yes" >> /etc/ssh/sshd_config
    grep -qE '^\s*AllowTcpForwarding' /etc/ssh/sshd_config || echo "AllowTcpForwarding yes" >> /etc/ssh/sshd_config
    sshd -t && { systemctl restart ssh 2>/dev/null || systemctl restart sshd; }
}

write_xray_config() {
    mkdir -p "$(dirname "$XRAY_CONF")"
    if [[ -f "$XRAY_CONF" ]] && jq -e '.inbounds[] | select(.tag=="vless-ws")' "$XRAY_CONF" >/dev/null 2>&1; then
        # our config already exists: keep it (and its users)
        xray run -test -c "$XRAY_CONF" && systemctl enable xray && systemctl restart xray
        return
    fi
    cat > "$XRAY_CONF" <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "vless-ws", "listen": "127.0.0.1", "port": $PORT_VLESS, "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/vless" } }
    },
    {
      "tag": "vmess-ws", "listen": "127.0.0.1", "port": $PORT_VMESS, "protocol": "vmess",
      "settings": { "clients": [] },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/vmess" } }
    },
    {
      "tag": "trojan-ws", "listen": "127.0.0.1", "port": $PORT_TROJAN, "protocol": "trojan",
      "settings": { "clients": [] },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/trojan" } }
    },
    {
      "tag": "ss-ws", "listen": "127.0.0.1", "port": $PORT_SS, "protocol": "shadowsocks",
      "settings": { "clients": [], "network": "tcp,udp" },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/ss" } }
    }
  ],
  "outbounds": [
    { "protocol": "freedom", "tag": "direct" },
    { "protocol": "blackhole", "tag": "blocked" }
  ]
}
EOF
    chmod 644 "$XRAY_CONF"
    xray run -test -c "$XRAY_CONF" && systemctl enable xray && systemctl restart xray
}

# $1 = server_name (domain or "_")
write_nginx_conf() {
    local sn="${1:-_}" p x
    rm -f /etc/nginx/sites-enabled/default
    mkdir -p /var/www/eyad-acme
    {
        echo "server {"
        echo "    listen 80;"
        echo "    listen [::]:80;"
        for x in $NGINX_EXTRA_PORTS; do echo "    listen $x;"; echo "    listen [::]:$x;"; done
        echo "    listen 127.0.0.1:8081;"          # plain HTTP for HAProxy (TLS terminated there)
        if [[ -f "$APP_DIR/.tls_fallback" ]] && has_tls; then   # HAProxy failed: Nginx terminates TLS on 443
            echo "    listen 443 ssl;"; echo "    listen [::]:443 ssl;"
            echo "    ssl_certificate /etc/letsencrypt/live/$(get_domain)/fullchain.pem;"
            echo "    ssl_certificate_key /etc/letsencrypt/live/$(get_domain)/privkey.pem;"
            echo "    ssl_protocols TLSv1.2 TLSv1.3;"
        fi
        echo "    server_name $sn;"
        echo '    location ^~ /.well-known/acme-challenge/ { root /var/www/eyad-acme; default_type text/plain; }'
        # "/" : WebSocket upgrade -> SSH bridge (HTTP Injector / HTTP Custom payloads), else banner
        printf '    location / {\n        default_type text/plain;\n        if ($http_upgrade !~* "websocket") { return 200 "EYAD TECH\\n"; }\n        proxy_pass http://127.0.0.1:%s;\n        proxy_http_version 1.1;\n        proxy_set_header Upgrade $http_upgrade;\n        proxy_set_header Connection "upgrade";\n        proxy_set_header Host $host;\n        proxy_read_timeout 86400s;\n        proxy_send_timeout 86400s;\n        proxy_buffering off;\n    }\n' "$PORT_SSHWS"
        for p in "/vless:$PORT_VLESS" "/vmess:$PORT_VMESS" "/trojan:$PORT_TROJAN" "= /ssh-ws:$PORT_SSHWS" "= /ss:$PORT_SS"; do
            printf '    location %s {\n        proxy_pass http://127.0.0.1:%s;\n        proxy_http_version 1.1;\n        proxy_set_header Upgrade $http_upgrade;\n        proxy_set_header Connection "upgrade";\n        proxy_set_header Host $host;\n        proxy_set_header X-Real-IP $remote_addr;\n        proxy_read_timeout 86400s;\n        proxy_send_timeout 86400s;\n        proxy_buffering off;\n    }\n' "${p%%:*}" "${p##*:}"
        done
        echo "}"
    } > "$NGINX_CONF"
    nginx -t && systemctl enable nginx && systemctl restart nginx
}


# re-write Nginx (new routes) and re-attach the existing SSL certificate

upgrade_ssh_ws() {
    clear
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo -e "${G}        .:::::.  EYAD TECH UPDATE  .:::::.${N}"
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    : >> "$LOG_FILE"
    run_step "Installing SSH WebSocket bridge" setup_ssh_ws  || { sleep 3; return 1; }
    run_step "Opening ports (UFW)"             setup_firewall || true
    run_step "Updating Nginx (80/8080/443...)" refresh_nginx || { warn "Nginx update failed. Last log lines:"; tail -5 "$LOG_FILE"; sleep 4; return 1; }
    run_step "Installing V2 tools (limiter/stats/msg)" setup_v2_components || true
    echo "$SCRIPT_BUILD" > "$APP_DIR/.version"
    echo; ok "Update done: SSH + all protocols on 80 / 443 / 8080 ..."
    sleep 2
}

setup_firewall() {
    local sp p
    sp="$(awk '/^Port /{print $2; exit}' /etc/ssh/sshd_config)"; sp="${sp:-22}"
    ufw allow "${sp}/tcp"
    for p in 22 80 443 8080 10000 $NGINX_EXTRA_PORTS $TLS_EXTRA_PORTS; do ufw allow "${p}/tcp"; done
    ufw --force enable
}

install_shortcut() {
    local tmp="/usr/local/bin/.menu.tmp"
    if [[ -f "$0" && "$0" != /dev/fd/* && "$0" != /proc/* ]]; then
        cp -f "$0" "$tmp" || return 1
    else
        curl -fsSL "$SCRIPT_URL" -o "$tmp" || { rm -f "$tmp"; return 1; }
    fi
    # never install a truncated/broken file
    if ! bash -n "$tmp" 2>/dev/null; then rm -f "$tmp"; return 1; fi
    chmod +x "$tmp"; mv -f "$tmp" /usr/local/bin/menu
    install_autostart
    echo '0 0 * * * root /usr/local/bin/menu --cleanup >/dev/null 2>&1' > /etc/cron.d/eyadtech
}

# shared: write Nginx (80) for <domain>, request cert (adds 443), save domain

pre_install_deps() {
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y && apt-get install -y curl dnsutils
}

ask_install_domain() {
    local d cur
    cur="$(get_domain)"
    while true; do
        echo
        echo -e "  ${W}A domain is required. Its A record must point to ${G}$(get_ip)${N}"
        if [[ -n "$cur" ]]; then
            ui_in "Domain [$cur]" d || { err "No input."; exit 1; }
            d="${d:-$cur}"
        else
            ui_in "Domain (e.g. vpn.example.com)" d || { err "No input."; exit 1; }
        fi
        d="${d,,}"; d="${d// /}"
        if check_domain_dns "$d"; then INSTALL_DOMAIN="$d"; break; fi
        echo; warn "Fix the DNS record then try again (Ctrl+C to cancel)."
    done
    ui_in "Email for SSL notices (optional)" INSTALL_EMAIL
    echo
}

full_install() {
    clear
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo -e "${G}        .:::::.  EYAD TECH INSTALLER  .:::::.${N}"
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    : > "$LOG_FILE"
    run_step "Preparing (curl, dig)" pre_install_deps || return 1
    ask_install_domain
    run_step "Updating system & installing packages" install_packages || return 1
    run_step "Installing Xray-core"                  install_xray     || return 1
    run_step "Configuring SSH (password login)"      configure_ssh    || return 1
    run_step "Installing SSH WebSocket bridge"       setup_ssh_ws     || return 1
    run_step "Writing Xray config"                   write_xray_config|| return 1
    run_step "Configuring firewall (UFW)"            setup_firewall   || return 1
    run_step "Installing V2 tools (limiter/stats/msg)" setup_v2_components || true
    if ! run_step "Nginx + SSL certificate" issue_ssl "$INSTALL_DOMAIN" "$INSTALL_EMAIL"; then
        warn "SSL step failed. Last log lines:"; tail -8 "$LOG_FILE"
        warn "Retry later: menu -> 6) Domain Setup (check ports 80/443 at your VPS provider)."
    fi
    if ! run_step "Installing 'menu' shortcut + cron" install_shortcut; then
        warn "Shortcut not installed (check SCRIPT_URL). You can still run this script directly."
    fi
    touch "$FLAG_FILE"; echo "$SCRIPT_BUILD" > "$APP_DIR/.version"
    echo
    ok "Installation finished. Type ${W}menu${N} any time to open the panel."
    sleep 2
}

# ============================================================================
#  UI
# ============================================================================
count_ssh() { awk -F: '$3>=1000 && $1!="nobody"{c++} END{print c+0}' /etc/passwd; }
count_xray() {
    [[ -f "$XRAY_CONF" ]] || { echo 0; return; }
    jq -r --arg t "$1" '[.inbounds[] | select(.tag==$t) | .settings.clients | length] | add // 0' "$XRAY_CONF" 2>/dev/null || echo 0
}

_row() { printf "  ${Y}│${N} ${R}%-11s${N}: ${G}%s${N}\n" "$1" "$2"; }

draw_header() {
    clear
    local os exp ram up dom
    load_server_info
    os="$(lsb_release -ds 2>/dev/null)"; [[ -z "$os" ]] && os="$(. /etc/os-release; echo "$PRETTY_NAME")"
    os="${os//\"/}"
    exp="$(chage -l root 2>/dev/null | awk -F': ' '/Account expires/{print $2}')"; [[ -z "$exp" ]] && exp="Unknown"
    ram="$(free -m | awk '/^Mem:/{printf "%s MB/%s MB", $3, $2}')"
    up="$(uptime -p | sed 's/^up //')"
    dom="$(get_domain)"; [[ -z "$dom" ]] && dom="Not Set"

    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo -e "${G}            .:::::.  EYAD TECH  .:::::.${N}"
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo
    echo -e "  ${Y}┌──────────────────────────────────────────${N}"
    _row "SYS OS"     "$os"
    _row "Expiration" "$exp"
    _row "RAM"        "$ram"
    _row "UP"         "$up"
    _row "ISP"        "$SERVER_ISP"
    _row "CITY"       "$SERVER_CITY"
    _row "IP"         "$SERVER_IP"
    _row "DOMAIN"     "$dom"
    _row "OWNER"      "$OWNER_NAME"
    echo -e "  ${Y}└──────────────────────────────────────────${N}"
    echo
    printf "        ${G}SSH: %s   VMESS: %s${N}\n" "$(count_ssh)" "$(count_xray vmess-ws)"
    printf "      ${G}VLESS: %s  TROJAN: %s  SHADWSK: %s${N}\n" "$(count_xray vless-ws)" "$(count_xray trojan-ws)" "$(count_xray ss-ws)"
    echo
}


# ============================================================================
#  LINKS
# ============================================================================
# make_link <proto> <secret> <name> <tls|none>
make_link() {
    local proto="$1" id="$2" name="$3" mode="$4" host port sec tlsq="" ui tlsflag=""
    host="$(get_host)"
    if [[ "$mode" == "tls" ]]; then port=443; sec=tls; tlsq="&sni=${host}"; tlsflag="tls"
    else port=80; sec=none; fi
    case "$proto" in
        vless)
            echo "vless://${id}@${host}:${port}?encryption=none&security=${sec}&type=ws&host=${host}&path=%2Fvless${tlsq}#${name}" ;;
        vmess)
            local json
            json="$(jq -nc --arg ps "$name" --arg add "$host" --arg port "$port" --arg id "$id" \
                    --arg host "$host" --arg tls "$tlsflag" --arg sni "${tlsflag:+$host}" \
                    '{v:"2",ps:$ps,add:$add,port:$port,id:$id,aid:"0",scy:"auto",net:"ws",type:"none",host:$host,path:"/vmess",tls:$tls,sni:$sni}')"
            echo "vmess://$(printf '%s' "$json" | base64 -w0)" ;;
        trojan)
            echo "trojan://${id}@${host}:${port}?security=${sec}&type=ws&host=${host}&path=%2Ftrojan${tlsq}#${name}" ;;
        ss)
            ui="$(printf '%s:%s' "$SS_METHOD" "$id" | base64 -w0 | tr -d '=')"
            echo "ss://${ui}@${host}:${port}?type=ws&security=${sec}&host=${host}&path=%2Fss${tlsq}#${name}" ;;
    esac
}

print_links() {
    local proto="$1" id="$2" name="$3"
    echo
    if tls_up; then
        echo -e "${Y}TLS  (443):${N}"
        echo -e "${G}$(make_link "$proto" "$id" "$name" tls)${N}"
        echo
    else
        warn "Port 443 is NOT available (no SSL certificate, or HAProxy is down)."
        info "Fix: menu → 6 → 6 (DOMAIN & SSL) → 1, then SERVER TOOLS → 10 (self-test)."
    fi
    if [[ "$proto" == "trojan" ]] && ! tls_up; then warn "Trojan needs TLS - the port-80 link below usually does NOT work in v2ray apps."; fi
    echo -e "${Y}Non-TLS (80):${N}"
    echo -e "${G}$(make_link "$proto" "$id" "$name" none)${N}"
}

# ============================================================================
#  XRAY USER MANAGEMENT (generic for vless / vmess / trojan / ss)
# ============================================================================
xray_edit() {   # xray_edit <jq args...> <filter>
    local tmp
    tmp="$(mktemp "$XRAY_CONF.XXXXXX")" || return 1
    if jq "$@" "$XRAY_CONF" > "$tmp" 2>/dev/null && [[ -s "$tmp" ]]; then
        chmod 644 "$tmp"
        cp -f "$XRAY_CONF" "$XRAY_CONF.bak"
        mv -f "$tmp" "$XRAY_CONF"
    else
        rm -f "$tmp"; return 1
    fi
}

restart_xray() {
    systemctl restart xray
    sleep 1
    if ! systemctl is-active --quiet xray; then
        err "Xray failed to start - restoring previous config."
        [[ -f "$XRAY_CONF.bak" ]] && cp -f "$XRAY_CONF.bak" "$XRAY_CONF" && systemctl restart xray
        return 1
    fi
}

xray_user_exists() {  # tag email
    jq -e --arg t "$1" --arg e "$2" '.inbounds[] | select(.tag==$t) | .settings.clients[] | select(.email==$e)' "$XRAY_CONF" >/dev/null 2>&1
}

xray_get_secret() {   # tag email
    jq -r --arg t "$1" --arg e "$2" '.inbounds[] | select(.tag==$t) | .settings.clients[] | select(.email==$e) | (.id // .password)' "$XRAY_CONF" 2>/dev/null
}

xray_remove_core() {  # proto name   (no restart)
    local proto="$1" name="$2" tag="${1}-ws"
    xray_edit --arg t "$tag" --arg e "${name}@${proto}" \
        '(.inbounds[] | select(.tag==$t) | .settings.clients) |= map(select(.email != $e))' || return 1
    sed -i "/^${proto}|${name}|/d" "$DB_FILE" "$SUSP_DB" 2>/dev/null
}

xray_create() {   # proto label
    local proto="$1" label="$2" tag="${1}-ws" name days exp id email client
    ui_page "Create $label user"
    ui_in "Username" name
    valid_name "$name" || { err "Invalid name (3-32 chars: letters, numbers, _ -)"; pause; return; }
    email="${name}@${proto}"
    xray_user_exists "$tag" "$email" && { err "User already exists."; pause; return; }
    ui_in "Days valid [30]" days; days="${days:-30}"
    [[ "$days" =~ ^[0-9]+$ ]] || { err "Days must be a number."; pause; return; }
    exp="$(date -d "+${days} days" +%F)"

    case "$proto" in
        vless)  id="$(cat /proc/sys/kernel/random/uuid)"
                client="$(jq -nc --arg id "$id" --arg e "$email" '{id:$id,email:$e}')" ;;
        vmess)  id="$(cat /proc/sys/kernel/random/uuid)"
                client="$(jq -nc --arg id "$id" --arg e "$email" '{id:$id,alterId:0,email:$e}')" ;;
        trojan) id="$(cat /proc/sys/kernel/random/uuid | tr -d '-')"
                client="$(jq -nc --arg id "$id" --arg e "$email" '{password:$id,email:$e}')" ;;
        ss)     id="$(cat /proc/sys/kernel/random/uuid | tr -d '-')"
                client="$(jq -nc --arg id "$id" --arg e "$email" --arg m "$SS_METHOD" '{method:$m,password:$id,email:$e}')" ;;
    esac

    xray_edit --arg t "$tag" --argjson c "$client" \
        '(.inbounds[] | select(.tag==$t) | .settings.clients) += [$c]' \
        || { err "Failed to edit Xray config."; pause; return; }
    restart_xray || { pause; return; }
    mkdir -p "$APP_DIR"; echo "${proto}|${name}|${exp}" >> "$DB_FILE"

    echo
    ok "$label user created"
    echo -e "  ${Y}Username :${N} $name"
    echo -e "  ${Y}Secret   :${N} $id"
    echo -e "  ${Y}Expires  :${N} $exp"
    print_links "$proto" "$id" "$name"
    pause
}

xray_delete() {   # proto label
    local proto="$1" label="$2" tag="${1}-ws" name
    ui_page "Delete $label user"
    xray_list_inline "$proto"
    ui_in "Username to delete" name
    valid_name "$name" || { err "Invalid name."; pause; return; }
    if ! xray_user_exists "$tag" "${name}@${proto}"; then
        if grep -q "^${proto}|${name}|" "$SUSP_DB" 2>/dev/null; then
            confirm "'$name' is suspended. Delete it?" || { pause; return; }
            sed -i "/^${proto}|${name}|/d" "$SUSP_DB" "$DB_FILE"; ok "User '$name' deleted."; pause; return
        fi
        err "User not found."; pause; return
    fi
    xray_remove_core "$proto" "$name" && restart_xray && ok "User '$name' deleted." || err "Delete failed."
    pause
}

xray_list_inline() {  # proto
    local proto="$1" tag="${1}-ws" email name exp n=0
    echo -e "  ${W}#   Username                 Expires${N}"
    while read -r email; do
        [[ -z "$email" ]] && continue
        name="${email%@*}"
        exp="$(grep -F "${proto}|${name}|" "$DB_FILE" 2>/dev/null | head -1 | cut -d'|' -f3)"
        n=$((n+1)); printf "  ${G}%-3s %-24s %s${N}\n" "$n" "$name" "${exp:--}"
    done < <(jq -r --arg t "$tag" '.inbounds[] | select(.tag==$t) | .settings.clients[].email' "$XRAY_CONF" 2>/dev/null)
    [[ $n -eq 0 ]] && echo -e "  ${Y}(no users)${N}"
    echo
}

xray_list() {
    ui_page "$2 users"
    xray_list_inline "$1"; pause
}

xray_show() {
    local proto="$1" tag="${1}-ws" name id
    ui_page "Show $2 link"
    xray_list_inline "$proto"
    ui_in "Username" name
    valid_name "$name" || { err "Invalid name."; pause; return; }
    id="$(xray_get_secret "$tag" "${name}@${proto}")"
    [[ -z "$id" ]] && { err "User not found."; pause; return; }
    echo -e "  ${Y}Secret :${N} $id"
    print_links "$proto" "$id" "$name"
    pause
}


cleanup_expired() {
    [[ -f "$DB_FILE" && -f "$XRAY_CONF" ]] || return 0
    local today p n e changed=0
    today="$(date +%F)"
    while IFS='|' read -r p n e; do
        [[ -z "$p" ]] && continue
        if [[ "$e" < "$today" ]]; then
            xray_remove_core "$p" "$n" && changed=1
        fi
    done < <(cat "$DB_FILE")
    [[ $changed -eq 1 ]] && restart_xray
    return 0
}

# ============================================================================
#  SSH MANAGER
# ============================================================================





# ============================================================================
#  DOMAIN + SSL
# ============================================================================
domain_setup() {
    local d email
    ui_page "DOMAIN & SSL  ›  SET MAIN DOMAIN"
    ui_in "Domain (e.g. vpn.example.com)" d
    d="${d,,}"; d="${d// /}"
    check_domain_dns "$d" || { pause; return; }
    ui_in "Email for SSL notices (optional)" email
    info "Updating Nginx and requesting certificate (may take a minute)..."
    if issue_ssl "$d" "$email" >>"$LOG_FILE" 2>&1; then
        echo; ok "SSL installed for $d  (auto-renew is handled by certbot)"
    else
        err "Certificate request failed. Last log lines:"; tail -8 "$LOG_FILE"
        warn "Make sure ports 80 and 443 are open in your VPS provider's firewall."
    fi
    pause
}

# ============================================================================
#  MAIN MENU
# ============================================================================
main_menu() {
    local c
    while true; do
        draw_header
        echo -e "  ${Y}┌──────────────────────────────────────────${N}"
        printf "  ${Y}│${N} ${B}%-20s${N} ${B}%s${N}
" "1.SSH MANAGER"   "4.TROJAN MANAGER"
        printf "  ${Y}│${N} ${B}%-20s${N} ${B}%s${N}
" "2.VMESS MANAGER" "5.SHDWSK MANAGER"
        printf "  ${Y}│${N} ${B}%-20s${N} ${B}%s${N}
" "3.VLESS MANAGER" "6.EYAD TECH"
        printf "  ${Y}│${N} ${R}%-20s${N}
" "0.EXIT"
        echo -e "  ${Y}└──────────────────────────────────────────${N}"
        echo -e "        ${W}SCRIPT VERSION${N} ${G}${SCRIPT_VERSION}${N}"
        echo -e "     ${M}━━━━${C}━━━━${W}━━━━${B}━━━━${R}━━━━${Y}━━━━${G}━━━${N}"
        echo
        read -rp "$(echo -e "  ${G}Select From Options [ 0 - 6 ] : ${N}")" c
        case "$c" in
            1) ssh_menu ;;
            2) xray_menu vmess  "VMess" ;;
            3) xray_menu vless  "VLESS" ;;
            4) xray_menu trojan "Trojan" ;;
            5) xray_menu ss     "Shadowsocks" ;;
            6) eyad_menu ;;
            0) clear; exit 0 ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

main() {
    check_root
    if [[ "$1" == "--cleanup" ]]; then cleanup_expired; exit 0; fi
    if [[ "$1" == "--backup"  ]]; then create_backup full && exit 0; exit 1; fi
    if [[ "$1" == "--branding" ]]; then
        if [[ "$2" == "off" ]]; then
            rm -f "$BRAND_REASON"; [[ -f "$BRAND_SET" ]] && kv_set "$BRAND_SET" enabled 0 >/dev/null
            echo "branding OFF - the SSH-WebSocket bridge replies with the standard 101 line"; exit 0
        fi
        echo "usage: menu --branding off"; exit 1
    fi
    if [[ "$1" == "--autostart" ]]; then
        case "$2" in
            off) touch "$APP_DIR/.no_autostart"; echo "auto-open OFF"; exit 0 ;;
            on)  rm -f "$APP_DIR/.no_autostart"; install_autostart; echo "auto-open ON"; exit 0 ;;
            *)   echo "usage: menu --autostart on|off"; exit 1 ;;
        esac
    fi
    if [[ "$1" == "--selftest" ]]; then selftest_run; exit $?; fi
    check_os
    mkdir -p "$APP_DIR"; touch "$DB_FILE"
    if [[ ! -f "$FLAG_FILE" ]]; then
        full_install || { err "Installation failed. Check $LOG_FILE"; exit 1; }
    else
        if [[ "$0" != /usr/local/bin/menu ]]; then
            install_shortcut >/dev/null 2>&1    # refresh 'menu' with this (latest) version
        fi
        [[ "$(cat "$APP_DIR/.version" 2>/dev/null)" == "$SCRIPT_BUILD" ]] || upgrade_ssh_ws
    fi
    main_menu
}

# ============================================================================
#  V2 MODULE A : helpers + SSH tools + Xray tools
# ============================================================================
EXPORT_DIR="/root/eyad-exports"
BACKUP_DIR="/root/eyad-backups"
MSG_DIR="$APP_DIR/messages"
LIMIT_DB="$APP_DIR/ssh_limits.db"          # user|max_connections
SUSP_DB="$APP_DIR/suspended.db"            # proto|name|client-json   (secrets: chmod 600)
XRAY_API="127.0.0.1:10085"
BANNER_CONF="/etc/ssh/sshd_config.d/99-eyadtech-banner.conf"


ensure_pkg() {   # ensure_pkg <package> [command]
    local pkg="$1" cmd="${2:-$1}"
    command -v "$cmd" >/dev/null 2>&1 && return 0
    info "Installing $pkg ..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y "$pkg" >>"$LOG_FILE" 2>&1 \
        && command -v "$cmd" >/dev/null 2>&1
}

ask_num() {      # ask_num "prompt" default min max  ->  NUM
    local v
    ui_in "$1 [$2]" v; v="${v:-$2}"
    if [[ "$v" =~ ^[0-9]+$ ]] && (( v >= $3 && v <= $4 )); then NUM="$v"; return 0; fi
    err "Enter a number between $3 and $4."; return 1
}

rand_pass() { tr -d '-' < /proc/sys/kernel/random/uuid | cut -c1-10; }
mb() { awk -v b="${1:-0}" 'BEGIN{printf "%.1f MB", b/1048576}'; }

save_export() {  # save_export <file> <text>   (root-only file, never logged)
    mkdir -p "$EXPORT_DIR"; chmod 700 "$EXPORT_DIR"
    ( umask 077; printf '%s\n' "$2" > "$1" ); chmod 600 "$1"
}


# ---------------------------------------------------------------------------
#  SSH helpers
# ---------------------------------------------------------------------------
ssh_users() { awk -F: '$3>=1000 && $1!="nobody"{print $1}' /etc/passwd; }

ssh_is_managed() {   # tunnel-only account (never an admin / login user)
    local u="$1" uid sh
    uid="$(id -u "$u" 2>/dev/null)" || return 1
    [[ "$uid" -ge 1000 && "$u" != "nobody" ]] || return 1
    sh="$(getent passwd "$u" | cut -d: -f7)"
    [[ "$sh" == "/bin/false" || "$sh" == "/usr/sbin/nologin" ]] || return 1
    id -nG "$u" | tr ' ' '\n' | grep -qxE 'sudo|admin|root' && return 1
    return 0
}

ssh_exp_days() { getent shadow "$1" 2>/dev/null | cut -d: -f8; }
ssh_exp_text() {
    local d; d="$(ssh_exp_days "$1")"
    if [[ -z "$d" || "$d" == "-1" ]]; then echo "never"; else date -u -d "@$((d*86400))" +%F; fi
}
ssh_is_expired() {
    local d t; d="$(ssh_exp_days "$1")"
    [[ -z "$d" || "$d" == "-1" ]] && return 1
    t=$(( $(date +%s) / 86400 ))
    (( d < t ))
}
ssh_online() { local c; c="$(pgrep -fc "^sshd: ${1}(@.*)?\$" 2>/dev/null)"; echo "${c:-0}"; }

ssh_limit_get() { awk -F'|' -v u="$1" '$1==u{print $2; exit}' "$LIMIT_DB" 2>/dev/null; }
ssh_limit_set() {    # user n   (0 = no limit)
    mkdir -p "$APP_DIR"; touch "$LIMIT_DB"
    sed -i "/^${1}|/d" "$LIMIT_DB"
    [[ "$2" -gt 0 ]] && echo "${1}|${2}" >> "$LIMIT_DB"
    return 0
}

ssh_table() {        # ssh_table <all|active|expired|online> [search]
    local mode="$1" q="${2,,}" u n=0 st on lim mark
    printf "  ${W}%-3s %-16s %-11s %-8s %-3s %s${N}\n" "#" "Username" "Expires" "Status" "On" "Lim"
    while read -r u; do
        [[ -z "$u" ]] && continue
        [[ -n "$q" && "${u,,}" != *"$q"* ]] && continue
        if ssh_is_expired "$u"; then st="expired"; else st="active"; fi
        on="$(ssh_online "$u")"
        case "$mode" in
            active)  [[ "$st" == "active"  ]] || continue ;;
            expired) [[ "$st" == "expired" ]] || continue ;;
            online)  [[ "$on" -gt 0 ]] || continue ;;
        esac
        lim="$(ssh_limit_get "$u")"; mark=""; ssh_is_managed "$u" || mark="*"
        n=$((n+1))
        printf "  ${G}%-3s %-16s %-11s %-8s %-3s %s${N}\n" "$n" "${u}${mark}" "$(ssh_exp_text "$u")" "$st" "$on" "${lim:--}"
    done < <(ssh_users)
    [[ $n -eq 0 ]] && echo -e "  ${Y}(none)${N}"
    echo -e "  ${Y}* = protected account (not managed by this script)${N}"
}
ssh_list_inline() { ssh_table all; echo; }



ssh_bulk() {
    local prefix cnt days lim i u p out="" f
    ui_page "Bulk create SSH users"
    ui_in "Username prefix (e.g. eyad)" prefix
    valid_name "${prefix}01" || { err "Invalid prefix."; pause; return; }
    ask_num "How many accounts" 5 1 100 || { pause; return; }; cnt="$NUM"
    ask_num "Days valid" 30 1 3650 || { pause; return; }; days="$NUM"
    ask_num "Connection limit (0 = unlimited)" 0 0 100 || { pause; return; }; lim="$NUM"
    confirm "Create $cnt accounts (${prefix}01 ...)?" || { warn "Cancelled."; pause; return; }
    for ((i=1; i<=cnt; i++)); do
        u="$(printf '%s%02d' "$prefix" "$i")"
        if id "$u" &>/dev/null; then warn "skip $u (exists)"; continue; fi
        p="$(rand_pass)"
        if ssh_add_user "$u" "$p" "$days" "$lim"; then
            out+="${u} | ${p} | $(ssh_exp_text "$u")"$'\n'
        else
            err "failed: $u"
        fi
    done
    echo; echo -e "  ${W}Username | Password | Expires${N}"; echo -e "${G}${out}${N}"
    if [[ -n "$out" ]] && confirm "Save to a file (root-only, chmod 600)?"; then
        f="$EXPORT_DIR/ssh-bulk-$(date +%F-%H%M).txt"
        save_export "$f" "Host: $(get_host)  Ports: 80 / 443 / 22"$'\n'"$out"
        ok "Saved: $f"
    fi
    pause
}

ssh_delete() {
    local u
    ui_page "Delete SSH user"
    ssh_list_inline
    ui_in "Username to delete" u
    valid_name "$u" || { err "Invalid name."; pause; return; }
    ssh_is_managed "$u" || { err "User not found or protected."; pause; return; }
    confirm "Delete '$u' permanently?" || { warn "Cancelled."; pause; return; }
    pkill -KILL -u "$u" 2>/dev/null
    if userdel -f "$u"; then
        ssh_limit_set "$u" 0
        ssh_acc_forget "$u"
        declare -F msg_user_remove >/dev/null && msg_user_remove "$u"
        ok "User '$u' deleted."
    else
        err "userdel failed."
    fi
    pause
}

ssh_edit() {
    local u c p
    ui_page "Edit SSH user"
    ssh_list_inline
    ui_in "Username" u
    if ! { valid_name "$u" && ssh_is_managed "$u"; }; then err "User not found or protected."; pause; return; fi
    echo -e "  ${G}1)${N} Change password       ${G}2)${N} Set expiry (days from today)"
    echo -e "  ${G}3)${N} Connection limit      ${G}4)${N} Lock / Unlock"
    ui_select c
    case "$c" in
        1) ui_in "New password (empty = random)" p; [[ -z "$p" ]] && p="$(rand_pass)"
           if echo "${u}:${p}" | chpasswd; then ssh_acc_save "$u" "$p"; ok "Password changed."; echo -e "  ${Y}New password:${N} $p"; else err "Failed."; fi ;;
        2) ask_num "Days from today" 30 1 3650 || { pause; return; }
           chage -E "$(date -d "+${NUM} days" +%F)" "$u" && ok "Expires: $(ssh_exp_text "$u")" ;;
        3) ask_num "Max connections (0 = unlimited)" 0 0 100 || { pause; return; }
           ssh_limit_set "$u" "$NUM" && ok "Limit saved (enforced every ~20s)." ;;
        4) if passwd -S "$u" 2>/dev/null | awk '{print $2}' | grep -q '^L'; then
               usermod -U "$u" && ok "Account unlocked."
           else
               usermod -L "$u" && pkill -KILL -u "$u" 2>/dev/null; ok "Account locked."
           fi ;;
        *) warn "Invalid option" ;;
    esac
    pause
}

ssh_renew() {
    local u d t base
    ui_page "Renew SSH user"
    ssh_list_inline
    ui_in "Username" u
    if ! { valid_name "$u" && ssh_is_managed "$u"; }; then err "User not found or protected."; pause; return; fi
    ask_num "Add days" 30 1 3650 || { pause; return; }
    d="$(ssh_exp_days "$u")"; t=$(( $(date +%s) / 86400 ))
    if [[ -z "$d" || "$d" == "-1" || "$d" -lt "$t" ]]; then base="$t"; else base="$d"; fi
    chage -E "$(date -u -d "@$(( (base + NUM) * 86400 ))" +%F)" "$u" && ok "New expiry: $(ssh_exp_text "$u")"
    pause
}

ssh_search() {
    local q
    ui_page "Search SSH user"
    ui_in "Username (or part of it)" q
    echo; ssh_table all "$q"; pause
}


# connection limiter: kills the oldest extra SSH connections (checks every 20s)
setup_ssh_limiter() {
    cat > /usr/local/bin/eyad-limiter.sh <<'LIMEOF'
#!/bin/bash
# EYAD TECH - enforce max simultaneous SSH connections per user
DB=/etc/eyadtech/ssh_limits.db
while true; do
    if [[ -s "$DB" ]]; then
        while IFS='|' read -r u n; do
            [[ -n "$u" && "$n" =~ ^[0-9]+$ && "$n" -gt 0 ]] || continue
            # unprivileged sshd processes of this user, newest first
            ps -eo pid=,etimes=,args= \
              | awk -v u="$u" '$3=="sshd:" && $5!="[priv]" && ($4==u || index($4,u"@")==1) {print $2, $1}' \
              | sort -n | tail -n +$((n+1)) \
              | while read -r _ pid; do kill "$pid" 2>/dev/null; done
        done < "$DB"
    fi
    sleep 20
done
LIMEOF
    chmod +x /usr/local/bin/eyad-limiter.sh
    cat > /etc/systemd/system/eyad-limiter.service <<'EOF'
[Unit]
Description=EYAD TECH SSH connection limiter
After=network.target ssh.service

[Service]
ExecStart=/usr/local/bin/eyad-limiter.sh
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable eyad-limiter && systemctl restart eyad-limiter
}

# ---------------------------------------------------------------------------
#  Xray helpers (VMess / VLESS / Trojan / Shadowsocks)
# ---------------------------------------------------------------------------
xray_stats_enabled() { jq -e '.api' "$XRAY_CONF" >/dev/null 2>&1; }

xray_enable_stats() {    # idempotent: per-user traffic counters
    [[ -f "$XRAY_CONF" ]] || return 1
    xray_stats_enabled && return 0
    xray_edit '
      .stats = {} |
      .api = {"tag":"api","services":["StatsService"]} |
      .policy = ((.policy // {}) | .levels = ((.levels // {}) | .["0"] = (((.["0"]) // {}) + {"statsUserUplink":true,"statsUserDownlink":true}))) |
      .inbounds += [{"tag":"api","listen":"127.0.0.1","port":10085,"protocol":"dokodemo-door","settings":{"address":"127.0.0.1"}}] |
      .routing = ((.routing // {}) | .rules = ((.rules // []) + [{"type":"field","inboundTag":["api"],"outboundTag":"api"}]))
    ' || return 1
    restart_xray
}

xray_status_list() {   # proto label mode(all|active|expired|suspended)
    local proto="$1" mode="$3" today n=0 p name exp st
    today="$(date +%F)"
    printf "  ${W}%-3s %-18s %-11s %s${N}\n" "#" "Username" "Expires" "State"
    while IFS='|' read -r p name exp; do
        [[ "$p" == "$proto" ]] || continue
        if grep -q "^${proto}|${name}|" "$SUSP_DB" 2>/dev/null; then st="suspended"
        elif [[ "$exp" < "$today" ]]; then st="expired"
        else st="active"; fi
        [[ "$mode" == "all" || "$st" == "$mode" ]] || continue
        n=$((n+1)); printf "  ${G}%-3s %-18s %-11s %s${N}\n" "$n" "$name" "$exp" "$st"
    done < "$DB_FILE"
    [[ $n -eq 0 ]] && echo -e "  ${Y}(none)${N}"
    echo
}

xray_account_text() {  # proto secret name
    local proto="$1" id="$2" name="$3"
    echo "EYAD TECH - ${proto^^} account"
    echo "Username : $name"
    echo "Secret   : $id"
    echo "Host     : $(get_host)"
    if tls_up; then echo; echo "TLS (443):"; make_link "$proto" "$id" "$name" tls; fi
    echo; echo "Non-TLS (80):"; make_link "$proto" "$id" "$name" none
    if [[ -s "$MSG_DIR/proto_${proto}.txt" ]]; then echo; cat "$MSG_DIR/proto_${proto}.txt"; fi
}

xray_conn_info() {   # proto label
    local proto="$1" path host
    case "$proto" in vless) path=/vless ;; vmess) path=/vmess ;; trojan) path=/trojan ;; ss) path=/ss ;; esac
    host="$(get_host)"
    ui_page "$2 connection settings"
    echo -e "  ${Y}Address   :${N} $host"
    echo -e "  ${Y}Port TLS  :${N} 443 $(tls_up || echo '(NOT available: needs SSL)')"
    echo -e "  ${Y}Port plain:${N} 80, 8080, 8880, 2052, 2082, 2086, 2095"
    echo -e "  ${Y}Network   :${N} ws"
    echo -e "  ${Y}Path      :${N} $path"
    echo -e "  ${Y}Host/SNI  :${N} $host"
    [[ "$proto" == "ss" ]] && echo -e "  ${Y}Method    :${N} $SS_METHOD"
    [[ "$proto" == "vmess" ]] && echo -e "  ${Y}AlterId   :${N} 0   ${Y}Security:${N} auto"
    [[ "$proto" == "vless" ]] && echo -e "  ${Y}Encryption:${N} none"
    pause
}

xray_edit_user() {   # proto label
    local proto="$1" label="$2" tag="${1}-ws" name email c today cur base exp id
    ui_page "Edit $label user"
    xray_list_inline "$proto"
    ui_in "Username" name
    valid_name "$name" || { err "Invalid name."; pause; return; }
    email="${name}@${proto}"
    xray_user_exists "$tag" "$email" || { err "User not found (resume it first if suspended)."; pause; return; }
    echo -e "  ${G}1)${N} Extend validity (add days)   ${G}2)${N} Regenerate secret"
    ui_select c
    case "$c" in
        1) ask_num "Add days" 30 1 3650 || { pause; return; }
           today="$(date +%F)"
           cur="$(grep "^${proto}|${name}|" "$DB_FILE" 2>/dev/null | head -1 | cut -d'|' -f3)"
           if [[ -z "$cur" || "$cur" < "$today" ]]; then base="$today"; else base="$cur"; fi
           exp="$(date -d "$base +${NUM} days" +%F)"
           sed -i "/^${proto}|${name}|/d" "$DB_FILE"; echo "${proto}|${name}|${exp}" >> "$DB_FILE"
           ok "New expiry: $exp" ;;
        2) case "$proto" in
               vless|vmess) id="$(cat /proc/sys/kernel/random/uuid)" ;;
               *)           id="$(tr -d '-' < /proc/sys/kernel/random/uuid)" ;;
           esac
           if xray_edit --arg t "$tag" --arg e "$email" --arg id "$id" \
                '(.inbounds[] | select(.tag==$t) | .settings.clients[] | select(.email==$e)) |= (if has("id") then .id=$id else .password=$id end)' \
              && restart_xray; then
               ok "Secret regenerated (old links stop working)."; print_links "$proto" "$id" "$name"
           else err "Failed."; fi ;;
        *) warn "Invalid option" ;;
    esac
    pause
}

xray_suspend() {     # proto label  (toggle suspend / resume)
    local proto="$1" label="$2" tag="${1}-ws" name email client
    ui_page "Suspend / Resume $label user"
    xray_status_list "$proto" "$label" all
    ui_in "Username" name
    valid_name "$name" || { err "Invalid name."; pause; return; }
    email="${name}@${proto}"
    touch "$SUSP_DB"; chmod 600 "$SUSP_DB"
    if xray_user_exists "$tag" "$email"; then
        client="$(jq -c --arg t "$tag" --arg e "$email" '.inbounds[] | select(.tag==$t) | .settings.clients[] | select(.email==$e)' "$XRAY_CONF")"
        echo "${proto}|${name}|${client}" >> "$SUSP_DB"
        if xray_edit --arg t "$tag" --arg e "$email" '(.inbounds[] | select(.tag==$t) | .settings.clients) |= map(select(.email != $e))' && restart_xray; then
            ok "User suspended (connections stop; data kept)."
        else
            sed -i "/^${proto}|${name}|/d" "$SUSP_DB"; err "Failed."
        fi
    elif grep -q "^${proto}|${name}|" "$SUSP_DB" 2>/dev/null; then
        client="$(grep "^${proto}|${name}|" "$SUSP_DB" | head -1 | cut -d'|' -f3-)"
        if xray_edit --arg t "$tag" --argjson c "$client" '(.inbounds[] | select(.tag==$t) | .settings.clients) += [$c]' && restart_xray; then
            sed -i "/^${proto}|${name}|/d" "$SUSP_DB"; ok "User resumed."
        else err "Failed."; fi
    else
        err "User not found."
    fi
    pause
}

xray_traffic() {     # proto label
    local proto="$1" tag="${1}-ws" raw email up dn tu=0 td=0
    ui_page "$2 traffic usage"
    if ! xray_stats_enabled; then
        warn "Traffic stats are not enabled yet."
        confirm "Enable now (restarts Xray)?" && xray_enable_stats || { pause; return; }
    fi
    raw="$(/usr/local/bin/xray api statsquery -s "$XRAY_API" -pattern "user>>>" 2>/dev/null)"
    if [[ -z "$raw" ]]; then err "Could not read stats from Xray (is it running?)."; pause; return; fi
    printf "  ${W}%-18s %12s %12s${N}\n" "User" "Upload" "Download"
    while read -r email; do
        [[ -z "$email" ]] && continue
        up="$(jq -r --arg n "user>>>${email}>>>traffic>>>uplink"   '[.stat[]? | select(.name==$n) | (.value // 0 | tonumber)] | add // 0' <<<"$raw")"
        dn="$(jq -r --arg n "user>>>${email}>>>traffic>>>downlink" '[.stat[]? | select(.name==$n) | (.value // 0 | tonumber)] | add // 0' <<<"$raw")"
        tu=$((tu+up)); td=$((td+dn))
        printf "  ${G}%-18s %12s %12s${N}\n" "${email%@*}" "$(mb "$up")" "$(mb "$dn")"
    done < <(jq -r --arg t "$tag" '.inbounds[] | select(.tag==$t) | .settings.clients[].email' "$XRAY_CONF")
    printf "  ${W}%-18s %12s %12s${N}\n" "TOTAL" "$(mb "$tu")" "$(mb "$td")"
    echo
    confirm "Reset all counters?" && /usr/local/bin/xray api statsquery -s "$XRAY_API" -pattern "user>>>" -reset >/dev/null 2>&1 && ok "Counters reset."
    pause
}

xray_export_account() {   # proto label
    local proto="$1" tag="${1}-ws" name id txt f link
    ui_page "Export $2 account"
    xray_list_inline "$proto"
    ui_in "Username" name
    valid_name "$name" || { err "Invalid name."; pause; return; }
    id="$(xray_get_secret "$tag" "${name}@${proto}")"
    [[ -z "$id" ]] && { err "User not found."; pause; return; }
    txt="$(xray_account_text "$proto" "$id" "$name")"
    f="$EXPORT_DIR/${proto}-${name}-$(date +%F).txt"
    save_export "$f" "$txt"
    echo; echo -e "${G}${txt}${N}"; echo; ok "Saved: $f  (root-only)"
    if confirm "Show QR code?"; then
        if tls_up; then link="$(make_link "$proto" "$id" "$name" tls)"; else link="$(make_link "$proto" "$id" "$name" none)"; fi
        if ensure_pkg qrencode; then qrencode -t ansiutf8 "$link"; else warn "qrencode not available."; fi
    fi
    pause
}

xray_export_all() {   # proto label
    local proto="$1" tag="${1}-ws" email name id out="" f n=0
    ui_page "Export all $2 accounts"
    while read -r email; do
        [[ -z "$email" ]] && continue
        name="${email%@*}"; id="$(xray_get_secret "$tag" "$email")"
        out+="$(xray_account_text "$proto" "$id" "$name")"$'\n'"----------------------------------------"$'\n'
        n=$((n+1))
    done < <(jq -r --arg t "$tag" '.inbounds[] | select(.tag==$t) | .settings.clients[].email' "$XRAY_CONF")
    [[ $n -eq 0 ]] && { warn "No accounts."; pause; return; }
    f="$EXPORT_DIR/${proto}-all-$(date +%F-%H%M).txt"
    save_export "$f" "$out"
    ok "$n accounts exported: $f  (root-only; contains secrets)"
    pause
}


# ============================================================================
#  V2 MODULE B : DOMAIN & SSL  /  SYSTEM MONITOR  /  SECURITY
# ============================================================================

# ---------------------------- DOMAIN & SSL ----------------------------------
is_cf_ip() {   # 0 if the IP is (very likely) a Cloudflare proxy address
    case "$1" in
        104.1[6-9].*|104.2[0-9].*|104.3[01].*|172.6[4-9].*|172.7[01].*|162.15[89].*|141.101.*|108.162.*|\
        188.114.*|190.93.*|103.21.244.*|103.22.20[0-3].*|103.31.[4-7].*|173.245.*|198.41.*|131.0.7[2-5].*|197.234.24[0-3].*)
            return 0 ;;
    esac
    return 1
}

domains_all() {
    local p; p="$(get_domain)"
    [[ -n "$p" ]] && echo "$p"
    [[ -s "$APP_DIR/domains" ]] && cat "$APP_DIR/domains"
    return 0
}


dm_list() {
    ui_page "Domains"
    echo -e "  ${Y}Main :${N} ${G}$(get_domain || true)${N}"
    if [[ -s "$APP_DIR/domains" ]]; then
        while read -r d; do echo -e "  ${Y}Extra:${N} ${G}$d${N}"; done < "$APP_DIR/domains"
    else
        echo -e "  ${Y}Extra:${N} (none)"
    fi
    pause
}

dm_add() {
    local d
    ui_page "Add extra domain"
    [[ -z "$(get_domain)" ]] && { err "Set the main domain first (option 1)."; pause; return; }
    ui_in "Extra domain" d; d="${d,,}"; d="${d// /}"
    domains_all | grep -qx "$d" && { err "Domain already added."; pause; return; }
    check_domain_dns "$d" || { pause; return; }
    echo "$d" >> "$APP_DIR/domains"
    info "Requesting certificate for all domains..."
    if reissue_all; then ok "Domain added and SSL updated."
    else
        sed -i "/^${d//./\\.}\$/d" "$APP_DIR/domains"
        err "Failed. Last log lines:"; tail -6 "$LOG_FILE"
    fi
    pause
}

dm_remove() {
    local d
    ui_page "Remove extra domain"
    [[ -s "$APP_DIR/domains" ]] || { warn "No extra domains."; pause; return; }
    cat "$APP_DIR/domains" | sed 's/^/  /'; echo
    ui_in "Domain to remove" d; d="${d,,}"
    grep -qx "$d" "$APP_DIR/domains" || { err "Not in the list."; pause; return; }
    confirm "Remove $d from Nginx?" || { pause; return; }
    sed -i "/^${d//./\\.}\$/d" "$APP_DIR/domains"
    write_nginx_conf "$(domains_all | tr '\n' ' ')" >>"$LOG_FILE" 2>&1
    haproxy_apply >>"$LOG_FILE" 2>&1
    ok "Removed. (The certificate keeps the old name until the next re-issue.)"
    pause
}

dm_dns() {
    local d t a ip
    ui_page "DNS records"
    ui_in "Domain [$(get_domain)]" d; d="${d:-$(get_domain)}"; d="${d,,}"
    valid_domain "$d" || { err "Invalid domain."; pause; return; }
    ip="$(get_ip)"; echo -e "  ${Y}Server IP:${N} $ip"
    for t in A AAAA CNAME NS; do
        echo -e "  ${Y}${t}:${N} $(dig +short "$t" "$d" 2>/dev/null | tr '\n' ' ')"
    done
    a="$(dig +short A "$d" 2>/dev/null | grep -E '^[0-9.]+$' | head -1)"
    if [[ -z "$a" ]]; then warn "No A record found."
    elif [[ "$a" == "$ip" ]]; then ok "A record points to this server (DNS only)."
    elif is_cf_ip "$a"; then warn "Resolves to Cloudflare (orange cloud = proxied)."
    else warn "A record points to another IP."; fi
    pause
}

dm_verify() {
    local d
    ui_page "Verify domain -> server"
    ui_in "Domain [$(get_domain)]" d; d="${d:-$(get_domain)}"; d="${d,,}"
    check_domain_dns "$d"
    pause
}

dm_install() {
    ui_page "Install / re-issue SSL"
    [[ -z "$(get_domain)" ]] && { err "Set the main domain first (option 1)."; pause; return; }
    check_domain_dns "$(get_domain)" || { pause; return; }
    info "Requesting certificate (may take a minute)..."
    if reissue_all; then ok "SSL installed."; else err "Failed. Last log lines:"; tail -6 "$LOG_FILE"; fi
    pause
}

dm_renew() {
    ui_page "Renew SSL now"
    if certbot renew --no-random-sleep-on-renew 2>&1 | tail -12; then systemctl reload nginx 2>/dev/null; fi
    pause
}

dm_auto() {
    ui_page "Auto-renew"
    mkdir -p /etc/letsencrypt/renewal-hooks/deploy
    printf '#!/bin/sh\nsystemctl reload nginx\n' > /etc/letsencrypt/renewal-hooks/deploy/eyad-reload.sh
    chmod +x /etc/letsencrypt/renewal-hooks/deploy/eyad-reload.sh
    systemctl enable --now certbot.timer >/dev/null 2>&1
    echo -e "  ${Y}certbot.timer:${N} $(systemctl is-active certbot.timer 2>/dev/null) / $(systemctl is-enabled certbot.timer 2>/dev/null)"
    systemctl list-timers certbot.timer --no-pager 2>/dev/null | head -3
    confirm "Run a renewal dry-run test?" && certbot renew --dry-run 2>&1 | tail -8
    pause
}

dm_expiry() {
    local c d end left
    ui_page "Certificates"
    for c in /etc/letsencrypt/live/*/cert.pem; do
        [[ -f "$c" ]] || continue
        d="$(basename "$(dirname "$c")")"
        end="$(openssl x509 -enddate -noout -in "$c" | cut -d= -f2)"
        left=$(( ( $(date -d "$end" +%s) - $(date +%s) ) / 86400 ))
        if (( left < 15 )); then echo -e "  ${R}$d${N}  expires $(date -d "$end" +%F)  (${left} days left!)"
        else echo -e "  ${G}$d${N}  expires $(date -d "$end" +%F)  (${left} days left)"; fi
        echo -e "    ${Y}names:${N} $(openssl x509 -noout -ext subjectAltName -in "$c" 2>/dev/null | tail -1 | sed 's/DNS://g; s/^ *//')"
    done
    [[ -f /etc/letsencrypt/live/$(get_domain)/cert.pem ]] || warn "No certificate found for the main domain."
    pause
}

dm_https() {
    local d r
    ui_page "Check HTTPS"
    ui_in "Domain [$(get_domain)]" d; d="${d:-$(get_domain)}"
    valid_domain "${d,,}" || { err "Invalid domain."; pause; return; }
    r="$(curl -s -o /dev/null --max-time 10 -w '%{http_code} %{ssl_verify_result} %{time_total}s' "https://${d}/" 2>/dev/null)"
    if [[ -z "$r" || "$r" == 000* ]]; then err "HTTPS connection failed."; else
        echo -e "  ${Y}HTTP code / TLS verify / time:${N} $r"
        [[ "$r" == *" 0 "* ]] && ok "HTTPS OK, certificate is valid." || warn "Certificate not verified (code != 0)."
    fi
    pause
}


# ---------------------------- SYSTEM MONITOR --------------------------------
cpu_usage() {
    local u1 n1 s1 i1 w1 x1 y1 z1 u2 n2 s2 i2 w2 x2 y2 z2 t1 t2
    read -r _ u1 n1 s1 i1 w1 x1 y1 z1 _ < /proc/stat; sleep 1
    read -r _ u2 n2 s2 i2 w2 x2 y2 z2 _ < /proc/stat
    t1=$((u1+n1+s1+i1+w1+x1+y1+z1)); t2=$((u2+n2+s2+i2+w2+x2+y2+z2))
    awk -v dt=$((t2-t1)) -v di=$(( (i2+w2) - (i1+w1) )) 'BEGIN{ if (dt<=0) print "0.0"; else printf "%.1f", (dt-di)*100/dt }'
}

main_iface() { ip route show default 2>/dev/null | awk '{print $5; exit}'; }

net_bytes() {   # iface -> "rx tx"
    awk -v i="$1:" '$1==i {print $2, $10}' /proc/net/dev
}

net_rate() {    # iface -> prints "down/s up/s" (1s sample)
    local a b rx1 tx1 rx2 tx2
    read -r rx1 tx1 <<<"$(net_bytes "$1")"; sleep 1; read -r rx2 tx2 <<<"$(net_bytes "$1")"
    awk -v d=$((rx2-rx1)) -v u=$((tx2-tx1)) 'BEGIN{printf "down %.1f KB/s  up %.1f KB/s", d/1024, u/1024}'
}

mon_overview() {
    local cpu
    ui_page "System overview"
    cpu="$(cpu_usage)"
    echo -e "  ${Y}CPU usage  :${N} ${cpu}%   ($(nproc) cores)"
    echo -e "  ${Y}Load avg   :${N} $(cut -d' ' -f1-3 /proc/loadavg)"
    echo -e "  ${Y}RAM        :${N} $(free -m | awk '/^Mem:/{printf "%s / %s MB (%.0f%%)", $3, $2, $3*100/$2}')"
    echo -e "  ${Y}Swap       :${N} $(free -m | awk '/^Swap:/{ if ($2>0) printf "%s / %s MB", $3, $2; else print "none"}')"
    echo -e "  ${Y}Disk /     :${N} $(df -h / | awk 'NR==2{printf "%s used of %s (%s)", $3, $2, $5}')"
    echo -e "  ${Y}Uptime     :${N} $(uptime -p | sed 's/^up //')"
    echo -e "  ${Y}Public IP  :${N} $(get_ip)"
    echo -e "  ${Y}Ubuntu     :${N} $(lsb_release -ds 2>/dev/null | tr -d '"')   kernel $(uname -r)"
    pause
}

mon_network() {
    local i; i="$(main_iface)"
    ui_page "Network traffic"
    [[ -z "$i" ]] && { err "No default interface."; pause; return; }
    read -r rx tx <<<"$(net_bytes "$i")"
    echo -e "  ${Y}Interface   :${N} $i"
    echo -e "  ${Y}Total since boot:${N} down $(mb "$rx")   up $(mb "$tx")"
    echo -e "  ${Y}Now (1s)    :${N} $(net_rate "$i")"
    pause
}

mon_services() {
    local s st
    ui_page "Running services"
    for s in xray nginx haproxy ssh eyad-ws-ssh eyad-limiter fail2ban ufw cron certbot.timer; do
        st="$(systemctl is-active "$s" 2>/dev/null)"
        if [[ "$st" == "active" ]]; then printf "  ${G}%-16s %s${N}\n" "$s" "active"
        else printf "  ${Y}%-16s %s${N}\n" "$s" "${st:-not installed}"; fi
    done
    pause
}

mon_connections() {
    local p
    ui_page "Active connections"
    echo -e "  ${Y}Total established:${N} $(ss -Htn state established 2>/dev/null | wc -l)"
    for p in 22 80 443 8080; do
        echo -e "  ${Y}Port $p:${N} $(ss -Htn state established "( sport = :$p )" 2>/dev/null | wc -l)"
    done
    echo -e "\n  ${W}Top client IPs (ports 80/443):${N}"
    ss -Htn state established '( sport = :80 or sport = :443 )' 2>/dev/null | awk '{print $4}' \
        | sed -E 's/:[0-9]+$//; s/^\[::ffff:(.*)\]$/\1/; s/[][]//g' | sort | uniq -c | sort -rn | head -8 \
        | awk '{printf "    %-5s %s\n", $1, $2}'
    pause
}

mon_speed() {
    local d u
    ui_page "Network speed test"
    echo -e "  ${Y}Latency (1.1.1.1):${N} $(ping -c3 -q 1.1.1.1 2>/dev/null | awk -F'/' '/rtt|round-trip/{print $5" ms"}')"
    info "Download test (10s max)..."
    d="$(curl -s -o /dev/null --max-time 10 -w '%{speed_download}' 'https://speed.cloudflare.com/__down?bytes=100000000' 2>/dev/null)"
    echo -e "  ${Y}Download:${N} $(awk -v s="${d:-0}" 'BEGIN{printf "%.1f Mbit/s", s*8/1000000}')"
    info "Upload test (15s max)..."
    u="$(head -c 25000000 /dev/zero | curl -s -o /dev/null --max-time 15 -X POST --data-binary @- -w '%{speed_upload}' 'https://speed.cloudflare.com/__up' 2>/dev/null)"
    echo -e "  ${Y}Upload  :${N} $(awk -v s="${u:-0}" 'BEGIN{printf "%.1f Mbit/s", s*8/1000000}')"
    pause
}

mon_live() {
    local k i cpu
    i="$(main_iface)"
    while true; do
        clear
        cpu="$(cpu_usage)"
        echo -e "${Y}  EYAD TECH - live monitor  (press any key to exit)${N}\n"
        echo -e "  ${Y}CPU     :${N} ${cpu}%    ${Y}Load:${N} $(cut -d' ' -f1-3 /proc/loadavg)"
        echo -e "  ${Y}RAM     :${N} $(free -m | awk '/^Mem:/{printf "%s / %s MB (%.0f%%)", $3, $2, $3*100/$2}')"
        echo -e "  ${Y}Disk /  :${N} $(df -h / | awk 'NR==2{print $5" used"}')"
        echo -e "  ${Y}Network :${N} $(net_rate "$i")"
        echo -e "  ${Y}Conns   :${N} $(ss -Htn state established 2>/dev/null | wc -l) established"
        echo -e "\n  ${W}Top processes${N}"
        ps -eo comm,%cpu,%mem --sort=-%cpu 2>/dev/null | head -6 | awk '{printf "    %-18s %5s%% CPU %5s%% MEM\n", $1, $2, $3}'
        read -rsn1 -t 2 k && break
    done
}


# ------------------------------- SECURITY -----------------------------------
auth_lines() {   # recent sshd auth lines (journal or auth.log)
    if [[ -f /var/log/auth.log ]]; then tail -n 30000 /var/log/auth.log
    else journalctl -u ssh -u sshd --no-pager -o cat -n 30000 2>/dev/null; fi
}

fail_ips() {     # prints "count ip"
    auth_lines | grep -E 'Failed password|Invalid user|authentication failure|Connection closed by invalid user' \
        | grep -oE 'from ([0-9]{1,3}\.){3}[0-9]{1,3}' | awk '{print $2}' | sort | uniq -c | sort -rn
}

sec_status() {
    local pa pr
    ui_page "Protection status"
    pa="$(sshd -T 2>/dev/null | awk '/^passwordauthentication /{print $2}')"
    pr="$(sshd -T 2>/dev/null | awk '/^permitrootlogin /{print $2}')"
    echo -e "  ${Y}UFW firewall      :${N} $(ufw status 2>/dev/null | head -1 | sed 's/Status: //')"
    echo -e "  ${Y}Fail2Ban          :${N} $(systemctl is-active fail2ban 2>/dev/null)"
    echo -e "  ${Y}SSH password auth :${N} ${pa:-?}   ${Y}Root login:${N} ${pr:-?}"
    echo -e "  ${Y}Auto security upd.:${N} $(systemctl is-enabled unattended-upgrades 2>/dev/null || echo not-installed)"
    echo -e "  ${Y}Failed logins     :${N} $(fail_ips | awk '{s+=$1} END{print s+0}') recent attempts from $(fail_ips | wc -l) IPs"
    echo -e "  ${Y}Listening ports   :${N} $(ss -Htln | awk '{print $4}' | sed 's/.*://' | sort -un | tr '\n' ' ')"
    echo -e "\n  ${C}Note:${N} SSH users connecting through port 80/443 appear as 127.0.0.1 in SSH logs."
    pause
}

sec_failed() {
    ui_page "Failed login attempts (top IPs)"
    printf "  ${W}%-8s %s${N}\n" "Count" "IP"
    fail_ips | head -15 | awk '{printf "  %-8s %s\n", $1, $2}'
    [[ -z "$(fail_ips | head -1)" ]] && echo -e "  ${G}No failed attempts found.${N}"
    pause
}

sec_history() {
    ui_page "SSH login history"
    last -n 20 -a 2>/dev/null | head -22
    echo; echo -e "  ${W}Failed (btmp):${N}"; lastb -n 10 2>/dev/null | head -12
    pause
}

sec_suspicious() {
    local th ip
    ui_page "Suspicious login attempts"
    ask_num "Flag IPs with at least N failures" 10 1 1000 || { pause; return; }; th="$NUM"
    fail_ips | awk -v t="$th" '$1>=t {printf "  %-8s %s\n", $1, $2}'
    echo; echo -e "  ${Y}Invalid users tried:${N}"
    auth_lines | grep -oE 'Invalid user [^ ]+' | awk '{print $3}' | sort | uniq -c | sort -rn | head -8 | awk '{printf "    %-6s %s\n", $1, $2}'
    echo
    ui_in "IP to block with UFW (empty = skip)" ip
    if [[ -n "$ip" ]]; then
        if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] && confirm "Block $ip?"; then ufw deny from "$ip" >>"$LOG_FILE" 2>&1 && ok "Blocked $ip."; else warn "Skipped."; fi
    fi
    pause
}

f2b_install() {   # [maxretry] [bantime]
    local ign="127.0.0.1/8 ::1" sp
    ensure_pkg fail2ban fail2ban-client || { err "Could not install fail2ban."; return 1; }
    [[ -n "$SSH_CLIENT" ]] && ign+=" ${SSH_CLIENT%% *}"
    sp="$(awk '/^Port /{print $2; exit}' /etc/ssh/sshd_config)"; sp="${sp:-22}"
    cat > /etc/fail2ban/jail.d/eyadtech.local <<EOF
[DEFAULT]
ignoreip = $ign

[sshd]
enabled = true
port = $sp
backend = systemd
maxretry = ${1:-5}
findtime = 10m
bantime = ${2:-1h}
EOF
    systemctl enable fail2ban >/dev/null 2>&1; systemctl restart fail2ban
}


sec_updates() {
    local n
    ui_page "Security updates"
    info "Checking (apt update)..."
    apt-get update -y >>"$LOG_FILE" 2>&1
    n="$(apt-get -s dist-upgrade 2>/dev/null | grep '^Inst' | grep -ci security)"
    echo -e "  ${Y}Pending security updates:${N} ${n:-0}"
    apt-get -s dist-upgrade 2>/dev/null | grep '^Inst' | grep -i security | awk '{print "    "$2}' | head -15
    echo
    if [[ "${n:-0}" -gt 0 ]] && confirm "Install security updates now?"; then
        ensure_pkg unattended-upgrades unattended-upgrade && unattended-upgrade -v 2>&1 | tail -5
        ok "Done. Reboot may be required (check /var/run/reboot-required)."
    fi
    if confirm "Enable automatic daily security updates?"; then
        ensure_pkg unattended-upgrades unattended-upgrade
        printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
        ok "Enabled."
    fi
    [[ -f /var/run/reboot-required ]] && warn "Reboot required."
    pause
}

sec_ports() {
    ui_page "Open (listening) ports"
    ss -tulpn 2>/dev/null | awk 'NR==1{printf "  %-5s %-24s %s\n", "Proto","Local address","Process"} NR>1{printf "  %-5s %-24s %s\n", $1, $5, $7}' | head -30
    pause
}

sec_users() {
    local c u
    while true; do
        ui_page "Users & permissions"
        printf "  ${W}%-14s %-6s %-9s %s${N}\n" "User" "UID" "State" "Groups"
        awk -F: '$3==0 || ($3>=1000 && $1!="nobody"){print $1, $3}' /etc/passwd | while read -r u id; do
            printf "  ${G}%-14s %-6s %-9s %s${N}\n" "$u" "$id" "$(passwd -S "$u" 2>/dev/null | awk '{print ($2=="L")?"locked":"open"}')" "$(id -nG "$u" | tr ' ' ',')"
        done
        echo; echo -e "  ${G}1)${N} Lock user  ${G}2)${N} Unlock user  ${G}3)${N} Add to sudo  ${G}4)${N} Remove from sudo  ${R}0)${N} Back"
        ui_select c
        case "$c" in
            1|2|3|4)
                ui_in "Username" u
                if [[ "$u" == "root" ]] || ! valid_name "$u" || ! id "$u" &>/dev/null; then err "Invalid or protected user."; pause; continue; fi
                case "$c" in
                    1) confirm "Lock $u?" && usermod -L "$u" && pkill -KILL -u "$u" 2>/dev/null && ok "Locked." ;;
                    2) usermod -U "$u" && ok "Unlocked." ;;
                    3) confirm "Give $u full sudo (admin) rights?" && usermod -aG sudo "$u" && ok "Added to sudo." ;;
                    4) if [[ "$(getent group sudo | cut -d: -f4 | tr ',' '\n' | grep -vc "^$u\$")" -lt 1 ]]; then err "Refused: $u is the only sudo user."
                       else confirm "Remove $u from sudo?" && gpasswd -d "$u" sudo >/dev/null && ok "Removed."; fi ;;
                esac; pause ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}


# ============================================================================
#  V2 MODULE C : BACKUP & RESTORE  /  FIREWALL  /  LOGS  /  SERVER TOOLS
# ============================================================================

# ---------------------------- BACKUP & RESTORE ------------------------------
backup_keep() {
    local k; k="$(awk -F= '/^KEEP=/{print $2}' "$APP_DIR/backup.conf" 2>/dev/null)"
    [[ "$k" =~ ^[0-9]+$ ]] && echo "$k" || echo 7
}

backup_prune() {
    local keep; keep="$(backup_keep)"
    ls -1t "$BACKUP_DIR"/eyad-* 2>/dev/null | tail -n +$((keep+1)) | xargs -r rm -f
}

backup_staging() {   # <dir> <full|db>
    local st="$1" mode="$2" u
    mkdir -p "$st"/{eyadtech,xray,nginx,ssh,misc}
    cp -a "$APP_DIR/." "$st/eyadtech/" 2>/dev/null
    rm -f "$st/eyadtech/server_info"
    [[ -f "$XRAY_CONF" ]] && cp -a "$XRAY_CONF" "$st/xray/config.json"
    [[ "$mode" == "full" ]] || return 0
    [[ -f "$NGINX_CONF"  ]] && cp -a "$NGINX_CONF"  "$st/nginx/eyadtech.conf"
    [[ -f "$DOMAIN_FILE" ]] && cp -a "$DOMAIN_FILE" "$st/misc/eyadtech_domain"
    [[ -f "$BANNER_CONF" ]] && cp -a "$BANNER_CONF" "$st/ssh/"
    [[ -d /etc/letsencrypt ]] && cp -a /etc/letsencrypt "$st/letsencrypt"
    : > "$st/ssh/accounts.passwd"; : > "$st/ssh/accounts.shadow"
    while read -r u; do
        ssh_is_managed "$u" || continue
        getent passwd "$u" >> "$st/ssh/accounts.passwd"
        getent shadow "$u" >> "$st/ssh/accounts.shadow"
    done < <(ssh_users)
    chmod 600 "$st/ssh/accounts.shadow"
}

create_backup() {    # create_backup [full|db] [passphrase]  -> BACKUP_LAST
    local mode="${1:-full}" pw="$2" st name out
    mkdir -p "$BACKUP_DIR"; chmod 700 "$BACKUP_DIR"
    st="$(mktemp -d)" || return 1
    backup_staging "$st" "$mode"
    if [[ "$mode" == "db" ]]; then name="eyad-db-$(date +%Y%m%d-%H%M%S)"; else name="eyad-backup-$(date +%Y%m%d-%H%M%S)"; fi
    out="$BACKUP_DIR/$name.tar.gz"
    ( umask 077; tar -czf "$out" -C "$st" . ) || { rm -rf "$st"; return 1; }
    rm -rf "$st"
    if [[ -n "$pw" ]]; then
        printf '%s' "$pw" | openssl enc -aes-256-cbc -pbkdf2 -salt -in "$out" -out "$out.enc" -pass stdin \
            && rm -f "$out" && out="$out.enc"
    fi
    chmod 600 "$out"; BACKUP_LAST="$out"
    backup_prune
}

backup_list() {   # fills BK array and prints it
    mapfile -t BK < <(ls -1t "$BACKUP_DIR"/eyad-* 2>/dev/null)
    local i f
    if [[ ${#BK[@]} -eq 0 ]]; then echo -e "  ${Y}(no backups yet)${N}"; return 1; fi
    for i in "${!BK[@]}"; do
        f="${BK[$i]}"
        printf "  ${G}%2s) %-42s %8s  %s${N}\n" "$((i+1))" "$(basename "$f")" "$(du -h "$f" | cut -f1)" "$(date -r "$f" '+%F %H:%M')"
    done
}

backup_pick() {   # -> PICKED file
    backup_list || return 1
    echo; ui_in "Backup number" n
    [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#BK[@]} )) || { err "Invalid number."; return 1; }
    PICKED="${BK[$((n-1))]}"
}

backup_create_ui() {
    local mode="$1" pw="" pw2
    ui_page "Create backup ($mode)"
    echo -e "  ${Y}Contains secrets (UUIDs, password hashes, SSL keys).${N}"
    if confirm "Encrypt with a passphrase (recommended)?"; then
        read -rsp "  Passphrase : " pw; echo; read -rsp "  Repeat     : " pw2; echo
        [[ "$pw" == "$pw2" && -n "$pw" ]] || { err "Passphrases differ / empty."; pause; return; }
    fi
    if create_backup "$mode" "$pw"; then ok "Backup created: $BACKUP_LAST"; else err "Backup failed."; fi
    pause
}

backup_restore() {
    local f plain st u line h exp ex scope n
    ui_page "Restore backup"
    backup_pick || { pause; return; }
    f="$PICKED"; plain="$f"
    st="$(mktemp -d)"
    if [[ "$f" == *.enc ]]; then
        read -rsp "  Passphrase : " pw; echo
        plain="$st/dec.tar.gz"
        printf '%s' "$pw" | openssl enc -d -aes-256-cbc -pbkdf2 -in "$f" -out "$plain" -pass stdin 2>/dev/null \
            || { err "Wrong passphrase / corrupt file."; rm -rf "$st"; pause; return; }
    fi
    mkdir -p "$st/x"
    tar -xzf "$plain" -C "$st/x" 2>/dev/null || { err "Cannot read archive."; rm -rf "$st"; pause; return; }
    echo -e "  ${Y}Archive contains:${N} $(ls "$st/x" | tr '\n' ' ')"
    echo -e "  ${G}1)${N} Everything   ${G}2)${N} Xray + database only   ${G}3)${N} SSH accounts only"
    read -rp "  Restore what? " scope
    [[ "$scope" =~ ^[123]$ ]] || { warn "Cancelled."; rm -rf "$st"; pause; return; }
    warn "This overwrites current settings. A safety backup of the current state is made first."
    confirm "Continue with restore?" || { warn "Cancelled."; rm -rf "$st"; pause; return; }
    create_backup full >/dev/null 2>&1 && info "Safety backup: $BACKUP_LAST"

    if [[ "$scope" == 1 || "$scope" == 2 ]]; then
        [[ -d "$st/x/eyadtech" ]] && cp -a "$st/x/eyadtech/." "$APP_DIR/" && ok "Database files restored."
        if [[ -f "$st/x/xray/config.json" ]]; then
            cp -a "$XRAY_CONF" "$XRAY_CONF.pre-restore" 2>/dev/null
            cp "$st/x/xray/config.json" "$XRAY_CONF"; chmod 644 "$XRAY_CONF"
            if xray run -test -c "$XRAY_CONF" >/dev/null 2>&1 && systemctl restart xray && sleep 1 && systemctl is-active --quiet xray; then ok "Xray config restored."
            else err "Restored Xray config invalid - rolled back."; cp -a "$XRAY_CONF.pre-restore" "$XRAY_CONF"; systemctl restart xray; fi
        fi
    fi
    if [[ "$scope" == 1 ]]; then
        [[ -d "$st/x/letsencrypt" ]] && { mkdir -p /etc/letsencrypt; cp -a "$st/x/letsencrypt/." /etc/letsencrypt/; ok "SSL certificates restored."; }
        [[ -f "$st/x/misc/eyadtech_domain" ]] && cp -a "$st/x/misc/eyadtech_domain" "$DOMAIN_FILE"
        if [[ -f "$st/x/nginx/eyadtech.conf" ]]; then
            cp -a "$NGINX_CONF" "$NGINX_CONF.pre-restore" 2>/dev/null
            cp "$st/x/nginx/eyadtech.conf" "$NGINX_CONF"
            if nginx -t >/dev/null 2>&1; then systemctl reload nginx; ok "Nginx config restored."
            else err "Restored Nginx config invalid - rolled back."; cp -a "$NGINX_CONF.pre-restore" "$NGINX_CONF"; fi
        fi
        if [[ -f "$st/x/ssh/$(basename "$BANNER_CONF")" ]]; then
            cp -a "$st/x/ssh/$(basename "$BANNER_CONF")" "$BANNER_CONF"
            sshd -t 2>/dev/null && { systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null; } || rm -f "$BANNER_CONF"
        fi
    fi
    if [[ "$scope" == 1 || "$scope" == 3 ]] && [[ -s "$st/x/ssh/accounts.passwd" ]]; then
        n=0
        while IFS=: read -r u _; do
            [[ -n "$u" ]] || continue
            id "$u" &>/dev/null && continue
            line="$(grep "^${u}:" "$st/x/ssh/accounts.shadow")"
            h="$(cut -d: -f2 <<<"$line")"; ex="$(cut -d: -f8 <<<"$line")"
            if [[ -n "$ex" && "$ex" != "-1" ]]; then exp="$(date -u -d "@$((ex*86400))" +%F)"; useradd -M -s /bin/false -p "$h" -e "$exp" "$u" 2>/dev/null && n=$((n+1))
            else useradd -M -s /bin/false -p "$h" "$u" 2>/dev/null && n=$((n+1)); fi
        done < "$st/x/ssh/accounts.passwd"
        ok "$n SSH accounts restored (existing ones were kept)."
    fi
    [[ "$scope" == 1 ]] && haproxy_apply >>"$LOG_FILE" 2>&1
    rm -rf "$st"
    ok "Restore finished."
    pause
}

serve_once() {   # serve_once <file> <port> <token> <seconds>
    python3 - "$@" <<'PYEOF'
import sys, os, threading, http.server
f, port, token, tmo = sys.argv[1], int(sys.argv[2]), sys.argv[3], int(sys.argv[4])
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/" + token:
            self.send_response(404); self.end_headers(); return
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(os.path.getsize(f)))
        self.send_header("Content-Disposition", 'attachment; filename="%s"' % os.path.basename(f))
        self.end_headers()
        with open(f, "rb") as fh:
            self.wfile.write(fh.read())
        threading.Thread(target=self.server.shutdown, daemon=True).start()
    def log_message(self, *a):
        pass
srv = http.server.HTTPServer(("0.0.0.0", port), H)
t = threading.Timer(tmo, srv.shutdown); t.daemon = True; t.start()
srv.serve_forever()
PYEOF
}

backup_download() {
    local port tok
    ui_page "Download a backup"
    backup_pick || { pause; return; }
    echo; echo -e "  ${Y}Safest (from your PC/Termux):${N}"
    echo -e "  ${G}scp root@$(get_ip):$PICKED .${N}\n"
    if confirm "Create a one-time download link (5 min, plain HTTP)?"; then
        [[ "$PICKED" == *.enc ]] || warn "This backup is NOT encrypted and HTTP is not encrypted either!"
        confirm "Open a temporary port for the download?" || { pause; return; }
        port=$((RANDOM % 40000 + 20000)); tok="$(tr -d '-' < /proc/sys/kernel/random/uuid)"
        ufw allow "${port}/tcp" >/dev/null 2>&1
        echo -e "\n  ${G}http://$(get_ip):${port}/${tok}${N}"
        echo -e "  ${Y}Open it now. The link dies after one download or 5 minutes.${N}"
        serve_once "$PICKED" "$port" "$tok" 300
        ufw --force delete allow "${port}/tcp" >/dev/null 2>&1
        ok "Link closed."
    fi
    pause
}

backup_schedule() {
    local c k
    ui_page "Schedule backups"
    echo -e "  ${Y}Current:${N} $(cat /etc/cron.d/eyadtech-backup 2>/dev/null | awk '!/^#/ && NF{print $1,$2,$3,$4,$5}' || true)   ${Y}Keep:${N} $(backup_keep)"
    echo -e "  ${G}1)${N} Daily 03:00  ${G}2)${N} Weekly (Sunday 03:00)  ${G}3)${N} Off  ${G}4)${N} Set copies to keep"
    ui_select c
    case "$c" in
        1) echo '0 3 * * * root /usr/local/bin/menu --backup >/dev/null 2>&1' > /etc/cron.d/eyadtech-backup; ok "Daily backup enabled (unencrypted, root-only folder)." ;;
        2) echo '0 3 * * 0 root /usr/local/bin/menu --backup >/dev/null 2>&1' > /etc/cron.d/eyadtech-backup; ok "Weekly backup enabled." ;;
        3) rm -f /etc/cron.d/eyadtech-backup; ok "Scheduled backups off." ;;
        4) ask_num "Copies to keep" 7 1 100 || { pause; return; }; k="$NUM"
           mkdir -p "$APP_DIR"; echo "KEEP=$k" > "$APP_DIR/backup.conf"; backup_prune; ok "Keeping the newest $k backups." ;;
        *) warn "Invalid option" ;;
    esac
    pause
}

backup_manage() {
    local c
    ui_page "Manage old backups"
    backup_list || { pause; return; }
    echo; echo -e "  ${G}1)${N} Delete one   ${G}2)${N} Delete all older than the newest $(backup_keep)   ${R}0)${N} Back"
    ui_select c
    case "$c" in
        1) backup_pick && confirm "Delete $(basename "$PICKED")?" && rm -f "$PICKED" && ok "Deleted." ;;
        2) confirm "Prune to the newest $(backup_keep)?" && backup_prune && ok "Done." ;;
    esac
    pause
}


# ------------------------------- FIREWALL -----------------------------------
valid_port() { [[ "$1" =~ ^[0-9]+$ ]] && (( $1 >= 1 && $1 <= 65535 )); }
valid_ip()   { [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$ ]]; }
protected_port() { [[ "$1" == 22 || "$1" == 80 || "$1" == 443 || "$1" == "$(awk '/^Port /{print $2; exit}' /etc/ssh/sshd_config)" ]]; }

fw_open() {
    local p pr
    ui_page "Open a port"
    ui_in "Port (1-65535)" p; valid_port "$p" || { err "Invalid port."; pause; return; }
    ui_in "Protocol tcp/udp/both [tcp]" pr; pr="${pr:-tcp}"
    case "$pr" in tcp|udp) ufw allow "$p/$pr" ;; both) ufw allow "$p" ;; *) err "Invalid protocol."; pause; return ;; esac | sed 's/^/  /'
    pause
}

fw_close() {
    local p pr conf
    ui_page "Close a port"
    ui_in "Port" p; valid_port "$p" || { err "Invalid port."; pause; return; }
    if protected_port "$p"; then
        warn "Port $p is used by SSH / web / VPN. Closing it can lock you out or break users."
        ui_in "Type the port number again to confirm" conf; [[ "$conf" == "$p" ]] || { warn "Cancelled."; pause; return; }
    fi
    confirm "Remove allow rules for port $p?" || { pause; return; }
    ufw --force delete allow "$p/tcp" 2>&1 | sed 's/^/  /'; ufw --force delete allow "$p/udp" 2>&1 | sed 's/^/  /'; ufw --force delete allow "$p" 2>&1 | sed 's/^/  /'
    pause
}

fw_ip() {   # allow|deny
    local ip p
    ui_page "${1^} an IP"
    ui_in "IP or CIDR" ip; valid_ip "$ip" || { err "Invalid IP."; pause; return; }
    ui_in "Port (empty = all ports)" p
    [[ -z "$p" ]] || valid_port "$p" || { err "Invalid port."; pause; return; }
    if [[ "$1" == "deny" && "$ip" == "${SSH_CLIENT%% *}" ]]; then err "That is your own current IP - refused."; pause; return; fi
    if [[ -n "$p" ]]; then ufw "$1" from "$ip" to any port "$p"; else ufw "$1" from "$ip"; fi | sed 's/^/  /'
    pause
}

fw_delete() {
    local n
    ui_page "Delete a rule"
    ufw status numbered | sed 's/^/  /'; echo
    ui_in "Rule number" n; [[ "$n" =~ ^[0-9]+$ ]] || { err "Invalid number."; pause; return; }
    ufw status numbered | grep -E "^\[ *$n\]" | sed 's/^/  Rule: /'
    confirm "Delete rule $n?" && ufw --force delete "$n" | sed 's/^/  /'
    pause
}

fw_toggle() {
    local sp
    ui_page "Enable / Disable firewall"
    echo -e "  ${Y}Status:${N} $(ufw status | head -1)"
    if ufw status | grep -q inactive; then
        sp="$(awk '/^Port /{print $2; exit}' /etc/ssh/sshd_config)"; sp="${sp:-22}"
        confirm "Enable UFW (SSH port $sp, 80, 443 stay open)?" && { ufw allow "${sp}/tcp" >/dev/null; ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null; ufw --force enable | sed 's/^/  /'; }
    else
        confirm "DISABLE the firewall (all ports become reachable)?" && ufw disable | sed 's/^/  /'
    fi
    pause
}


# --------------------------------- LOGS -------------------------------------
log_lines() { ask_num "Lines to show" 40 5 500 || return 1; LINES_N="$NUM"; }

logs_search() {
    local q src
    ui_page "Search logs"
    ui_in "Text to search" q; [[ -n "$q" ]] || { pause; return; }
    echo -e "  ${G}1)${N} System  ${G}2)${N} SSH  ${G}3)${N} Xray  ${G}4)${N} Nginx error log"
    read -rp "  In which log? " src
    echo
    case "$src" in
        1) journalctl --no-pager -n 5000 -o short 2>/dev/null | grep -iF -- "$q" | tail -40 ;;
        2) journalctl -u ssh -u sshd --no-pager -n 5000 -o short 2>/dev/null | grep -iF -- "$q" | tail -40 ;;
        3) journalctl -u xray --no-pager -n 5000 -o short 2>/dev/null | grep -iF -- "$q" | tail -40 ;;
        4) grep -iF -- "$q" /var/log/nginx/error.log 2>/dev/null | tail -40 ;;
        *) warn "Invalid option" ;;
    esac | cut -c1-160 | sed 's/^/  /'
    pause
}

logs_live() {
    local src
    ui_page "Live logs  (Ctrl+C to stop)"
    echo -e "  ${G}1)${N} System  ${G}2)${N} SSH  ${G}3)${N} Xray  ${G}4)${N} Nginx"
    read -rp "  Which log? " src
    trap '' INT
    case "$src" in
        1) ( trap - INT; exec journalctl -f -n 20 --no-pager ) ;;
        2) ( trap - INT; exec journalctl -f -n 20 --no-pager -u ssh -u sshd ) ;;
        3) ( trap - INT; exec journalctl -f -n 20 --no-pager -u xray ) ;;
        4) ( trap - INT; exec tail -n 20 -F /var/log/nginx/error.log /var/log/nginx/access.log ) ;;
        *) warn "Invalid option" ;;
    esac
    trap - INT
    pause
}


# ------------------------------ SERVER TOOLS --------------------------------
SVC_LIST="xray nginx haproxy ssh eyad-ws-ssh eyad-limiter fail2ban"

tools_restart() {
    local c s
    ui_page "Restart services"
    echo -e "  ${G}1)${N} Xray  ${G}2)${N} Nginx  ${G}3)${N} SSH  ${G}4)${N} SSH-WS bridge  ${G}5)${N} All EYAD services"
    ui_select c
    case "$c" in
        1) s="xray" ;; 2) s="nginx" ;; 3) s="ssh" ;; 4) s="eyad-ws-ssh" ;;
        5) s="xray nginx haproxy eyad-ws-ssh eyad-limiter" ;;
        *) warn "Invalid option"; pause; return ;;
    esac
    if [[ "$s" == "nginx" ]] && ! nginx -t >/dev/null 2>&1; then err "nginx config test failed - not restarting."; pause; return; fi
    if [[ "$s" == "ssh" ]] && ! sshd -t >/dev/null 2>&1; then err "sshd config test failed - not restarting."; pause; return; fi
    for c in $s; do
        if systemctl restart "$c" 2>/dev/null; then ok "$c restarted"; else err "$c failed to restart"; fi
    done
    pause
}

tools_update() {
    ui_page "Update Ubuntu packages"
    info "apt update..."; apt-get update -y >>"$LOG_FILE" 2>&1
    echo -e "  ${Y}Upgradable:${N} $(apt list --upgradable 2>/dev/null | grep -vc '^Listing')"
    confirm "Run apt upgrade now?" || { pause; return; }
    DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get upgrade -y -o Dpkg::Options::="--force-confold" 2>&1 | tail -5 | sed 's/^/  /'
    [[ -f /var/run/reboot-required ]] && warn "Reboot recommended."
    pause
}

tools_health() {
    local s v bad=0 d m
    ui_page "Server health check"
    for s in $SVC_LIST; do
        if systemctl is-active --quiet "$s" 2>/dev/null; then echo -e "  ${G}[OK]${N}   service $s"
        else echo -e "  ${R}[FAIL]${N} service $s"; bad=$((bad+1)); fi
    done
    xray run -test -c "$XRAY_CONF" >/dev/null 2>&1 && echo -e "  ${G}[OK]${N}   xray config valid" || { echo -e "  ${R}[FAIL]${N} xray config invalid"; bad=$((bad+1)); }
    nginx -t >/dev/null 2>&1 && echo -e "  ${G}[OK]${N}   nginx config valid" || { echo -e "  ${R}[FAIL]${N} nginx config invalid"; bad=$((bad+1)); }
    for s in 22 80 443; do
        if ss -Htln "( sport = :$s )" | grep -q .; then echo -e "  ${G}[OK]${N}   port $s listening"; else echo -e "  ${R}[FAIL]${N} port $s not listening"; bad=$((bad+1)); fi
    done
    d="$(df / | awk 'NR==2{gsub("%","",$5); print $5}')"; m="$(free | awk '/^Mem:/{printf "%.0f", $3*100/$2}')"
    (( d > 90 )) && { echo -e "  ${R}[WARN]${N} disk ${d}% full"; bad=$((bad+1)); } || echo -e "  ${G}[OK]${N}   disk ${d}%"
    (( m > 90 )) && { echo -e "  ${R}[WARN]${N} RAM ${m}%"; bad=$((bad+1)); } || echo -e "  ${G}[OK]${N}   RAM ${m}%"
    has_tls && echo -e "  ${G}[OK]${N}   SSL certificate present" || echo -e "  ${Y}[--]${N}   no SSL certificate"
    echo; [[ $bad -eq 0 ]] && ok "All checks passed." || warn "$bad problem(s) found."
    pause
}

tools_ports() {
    local p
    ui_page "Check a port"
    ui_in "Port" p; valid_port "$p" || { err "Invalid port."; pause; return; }
    echo -e "  ${Y}Listening:${N}"; ss -tulpn 2>/dev/null | grep -E ":$p\b" | awk '{print "    "$1, $5, $7}'
    [[ -z "$(ss -tulpn 2>/dev/null | grep -E ":$p\b")" ]] && echo "    nothing listens on $p"
    echo -e "  ${Y}Firewall :${N} $(ufw status 2>/dev/null | grep -E "^$p(/| )" | head -2 | tr '\n' ' ')"
    timeout 3 bash -c "</dev/tcp/127.0.0.1/$p" 2>/dev/null && ok "Local connection OK." || warn "Local connection failed."
    pause
}

tools_dns() {
    local d
    ui_page "Check DNS"
    ui_in "Domain [$(get_domain)]" d; d="${d:-$(get_domain)}"; d="${d,,}"
    check_domain_dns "$d"
    pause
}

tools_ssl() {
    local d
    ui_page "Check SSL"
    d="$(get_domain)"; [[ -z "$d" ]] && { err "No main domain set."; pause; return; }
    echo | timeout 8 openssl s_client -servername "$d" -connect "${d}:443" 2>/dev/null | openssl x509 -noout -subject -issuer -dates 2>/dev/null | sed 's/^/  /' \
        || err "TLS handshake failed."
    pause
}

tools_clean() {
    ui_page "Clean temporary files"
    echo -e "  Will: apt clean, remove unused packages, vacuum journal to 7 days,"
    echo -e "        delete /tmp files older than 7 days, remove old rotated logs."
    echo -e "  ${Y}Disk before:${N} $(df -h / | awk 'NR==2{print $3" used"}')"
    confirm "Proceed?" || { pause; return; }
    apt-get clean >/dev/null 2>&1; apt-get autoremove -y >/dev/null 2>&1
    journalctl --vacuum-time=7d >/dev/null 2>&1
    find /tmp -xdev -type f -mtime +7 -delete 2>/dev/null
    find /var/log -type f \( -name '*.gz' -o -name '*.[0-9]' \) -mtime +14 -delete 2>/dev/null
    echo -e "  ${Y}Disk after :${N} $(df -h / | awk 'NR==2{print $3" used"}')"; ok "Cleaned."
    pause
}

tools_services() {
    local s a
    ui_page "Manage system services"
    for s in $SVC_LIST ufw cron certbot.timer; do printf "  %-16s %s\n" "$s" "$(systemctl is-active "$s" 2>/dev/null)"; done
    echo; ui_in "Service name (empty = back)" s; [[ -z "$s" ]] && return
    [[ "$s" =~ ^[A-Za-z0-9@._-]+$ ]] || { err "Invalid name."; pause; return; }
    systemctl cat "$s" >/dev/null 2>&1 || { err "Unknown service."; pause; return; }
    echo -e "  ${G}1)${N} start  ${G}2)${N} stop  ${G}3)${N} restart  ${G}4)${N} enable  ${G}5)${N} disable  ${G}6)${N} status"
    ui_in "Action" a
    case "$a" in
        1) systemctl start "$s" && ok "started" ;;
        2) confirm "Stop $s?" && systemctl stop "$s" && ok "stopped" ;;
        3) systemctl restart "$s" && ok "restarted" ;;
        4) systemctl enable "$s" >/dev/null 2>&1 && ok "enabled" ;;
        5) confirm "Disable $s?" && systemctl disable "$s" >/dev/null 2>&1 && ok "disabled" ;;
        6) systemctl status "$s" --no-pager -n 8 2>&1 | cut -c1-150 | sed 's/^/  /' ;;
        *) warn "Invalid option" ;;
    esac
    pause
}

tools_report() {
    local f s
    ui_page "Server report"
    mkdir -p /root/eyad-reports; f="/root/eyad-reports/report-$(date +%F-%H%M).txt"
    {
        echo "EYAD TECH ${SCRIPT_VERSION} - server report - $(date)"
        echo "OS       : $(lsb_release -ds 2>/dev/null) / kernel $(uname -r)"
        echo "IP       : $(get_ip)   ISP: $SERVER_ISP   City: $SERVER_CITY"
        echo "Domain   : $(get_domain)   (extra: $(tr '\n' ' ' < "$APP_DIR/domains" 2>/dev/null))"
        echo "Uptime   : $(uptime -p)   Load: $(cut -d' ' -f1-3 /proc/loadavg)"
        echo "RAM      : $(free -m | awk '/^Mem:/{print $3"/"$2" MB"}')   Disk: $(df -h / | awk 'NR==2{print $3"/"$2" ("$5")"}')"
        echo; echo "Accounts : SSH=$(count_ssh) VMESS=$(count_xray vmess-ws) VLESS=$(count_xray vless-ws) TROJAN=$(count_xray trojan-ws) SS=$(count_xray ss-ws)"
        echo; echo "Services :"; for s in $SVC_LIST ufw certbot.timer; do printf "  %-16s %s\n" "$s" "$(systemctl is-active "$s" 2>/dev/null)"; done
        echo; echo "Listening ports:"; ss -tulpn 2>/dev/null | awk 'NR>1{print "  "$1, $5}'
        echo; echo "Firewall:"; ufw status 2>/dev/null | sed 's/^/  /'
        echo; echo "Certificates:"; for s in /etc/letsencrypt/live/*/cert.pem; do [[ -f "$s" ]] && echo "  $(basename "$(dirname "$s")"): $(openssl x509 -enddate -noout -in "$s")"; done
        echo; echo "Failed login attempts (top 5 IPs):"; fail_ips | head -5 | awk '{print "  "$1" "$2}'
    } > "$f"
    chmod 600 "$f"
    ok "Report saved: $f"
    confirm "Show it now?" && sed 's/^/  /' "$f"
    pause
}


# ============================================================================
#  V2 MODULE D : SERVER MESSAGE  /  EYAD TECH MENU  /  V2 SETUP
# ============================================================================
#  How the message reaches the client: it is the SSH login banner. HTTP Custom /
#  HTTP Injector show the SSH banner as "Server Message" as soon as the SSH
#  handshake with the server succeeds (the banner is sent by sshd itself).
#  VMess / VLESS / Trojan / Shadowsocks have no such channel in their protocols.

msg_apply_banner() {
    local tmp="$BANNER_CONF.new" u st
    mkdir -p "$MSG_DIR"
    {
        echo "# generated by EYAD TECH - do not edit by hand"
        if [[ -f "$MSG_DIR/global_on" && -s "$MSG_DIR/ssh_default.txt" ]]; then
            echo "Banner $MSG_DIR/ssh_default.txt"
        fi
        if [[ -s "$MSG_DIR/users.db" ]]; then
            while IFS='|' read -r u st; do
                [[ -n "$u" ]] || continue
                echo "Match User $u"
                if [[ "$st" == "on" && -s "$MSG_DIR/user_${u}.txt" ]]; then
                    echo "    Banner $MSG_DIR/user_${u}.txt"
                else
                    echo "    Banner none"
                fi
            done < "$MSG_DIR/users.db"
        fi
    } > "$tmp"
    if [[ "$(grep -cv '^#' "$tmp")" -eq 0 ]]; then
        rm -f "$tmp" "$BANNER_CONF"
    else
        mv -f "$tmp" "$BANNER_CONF"
    fi
    if ! sshd -t 2>>"$LOG_FILE"; then
        rm -f "$BANNER_CONF"; err "sshd rejected the banner config - removed it."; return 1
    fi
    systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null
    return 0
}

msg_user_remove() {   # called when an SSH user is deleted
    local u="$1"
    rm -f "$MSG_DIR/user_${u}.txt"
    [[ -f "$MSG_DIR/users.db" ]] && sed -i "/^${u}|/d" "$MSG_DIR/users.db"
    msg_apply_banner >/dev/null 2>&1
}

msg_frame() {   # preview of a message file
    echo -e "  ${Y}┌──────────── Server Message ────────────${N}"
    sed 's/^/  │ /' "$1"
    echo -e "  ${Y}└────────────────────────────────────────${N}"
}


msg_set_user() {
    local u
    ui_page "Per-account SSH message"
    ssh_list_inline
    ui_in "Username" u
    if ! { valid_name "$u" && ssh_is_managed "$u"; }; then err "User not found or protected."; pause; return; fi
    echo -e "  ${G}1)${N} Set / edit message  ${G}2)${N} Remove message  ${G}3)${N} Turn on  ${G}4)${N} Turn off (no message for this user)"
    ui_select c
    touch "$MSG_DIR/users.db"
    case "$c" in
        1) read_multiline
           [[ -z "${REPLY_TEXT//[[:space:]]/}" ]] && { warn "Empty message - nothing changed."; pause; return; }
           printf '%s' "$REPLY_TEXT" > "$MSG_DIR/user_${u}.txt"; chmod 644 "$MSG_DIR/user_${u}.txt"
           sed -i "/^${u}|/d" "$MSG_DIR/users.db"; echo "${u}|on" >> "$MSG_DIR/users.db"
           msg_apply_banner && ok "Message set for $u." ;;
        2) msg_user_remove "$u"; ok "Message removed for $u." ;;
        3) [[ -s "$MSG_DIR/user_${u}.txt" ]] || { err "$u has no custom message."; pause; return; }
           sed -i "/^${u}|/d" "$MSG_DIR/users.db"; echo "${u}|on" >> "$MSG_DIR/users.db"; msg_apply_banner && ok "On." ;;
        4) sed -i "/^${u}|/d" "$MSG_DIR/users.db"; echo "${u}|off" >> "$MSG_DIR/users.db"; msg_apply_banner && ok "$u will see no message." ;;
        *) warn "Invalid option" ;;
    esac
    pause
}




msg_test() {
    local sp out u="eyad-msg-test"
    ui_page "Test: what an SSH client receives"
    command -v ssh >/dev/null 2>&1 || { err "ssh client not installed."; pause; return; }
    sp="$(awk '/^Port /{print $2; exit}' /etc/ssh/sshd_config)"; sp="${sp:-22}"
    echo -e "  ${Y}Connecting to 127.0.0.1:$sp as '$u' (auth will fail on purpose)...${N}\n"
    out="$(ssh -o PreferredAuthentications=none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
               -o ConnectTimeout=6 -p "$sp" "${u}@127.0.0.1" true 2>&1 | grep -v -E '^Warning: Permanently|Permission denied|^$' )"
    if [[ -n "$out" ]]; then
        echo -e "  ${Y}┌──────────── received banner ───────────${N}"; sed 's/^/  │ /' <<<"$out"
        echo -e "  ${Y}└────────────────────────────────────────${N}"; ok "The server sends this message."
    else
        warn "No banner received. Is the global message enabled?"
    fi
    echo; echo -e "  ${C}Real test:${N} connect with HTTP Custom - the text appears in its log/Server Message."
    pause
}

msg_proto_note() {
    local p
    ui_page "Notes for VMess / VLESS / Trojan / Shadowsocks"
    echo -e "  ${Y}These protocols cannot push a message to the app.${N}"
    echo -e "  The note is added to every exported account file / QR page instead.\n"
    echo -e "  ${G}1)${N} VMess  ${G}2)${N} VLESS  ${G}3)${N} Trojan  ${G}4)${N} Shadowsocks"
    ui_in "Protocol" p
    case "$p" in 1) p=vmess ;; 2) p=vless ;; 3) p=trojan ;; 4) p=ss ;; *) warn "Invalid option"; pause; return ;; esac
    echo -e "  ${G}1)${N} Set / edit   ${G}2)${N} Delete"
    ui_select c
    case "$c" in
        1) read_multiline
           [[ -z "${REPLY_TEXT//[[:space:]]/}" ]] && { warn "Empty."; pause; return; }
           printf '%s' "$REPLY_TEXT" > "$MSG_DIR/proto_${p}.txt"; chmod 644 "$MSG_DIR/proto_${p}.txt"; ok "Saved." ;;
        2) rm -f "$MSG_DIR/proto_${p}.txt"; ok "Deleted." ;;
    esac
    pause
}


# ------------------------------ EYAD TECH MENU ------------------------------

# V2 background pieces (used by the installer and the updater)
setup_v2_components() {
    mkdir -p "$MSG_DIR" "$EXPORT_DIR" "$BACKUP_DIR"
    chmod 700 "$EXPORT_DIR" "$BACKUP_DIR"
    touch "$DB_FILE" "$LIMIT_DB"; touch "$SUSP_DB"; chmod 600 "$SUSP_DB"
    xray_enable_stats || true
    setup_ssh_limiter || true
    msg_apply_banner || true
    return 0
}


# ============================================================================
#  V2 MODULE E : END-TO-END SELF-TEST  (menu --selftest  or  SERVER TOOLS -> 10)
# ============================================================================




# ============================================================================
#  V2.1 UI COMPONENTS  -  one visual system for every page
#    ui_page "TITLE"            banner + status line + framed title
#    ui_opts "1:Label" ... "0:Back"   framed option list (2 columns / 1 on narrow terminals)
#    ui_select VAR / ui_in "Label" VAR   styled prompts
#    ui_top / ui_sep / ui_bot / ui_row   frame pieces
#    ok / err / warn / info              SUCCESS green, ERROR red, WARNING yellow, INFO blue
#    confirm "Question?" / pause
# ============================================================================
ok()   { echo -e "  ${G}✔ SUCCESS${N}  $*"; }
err()  { echo -e "  ${R}✖ ERROR${N}    $*"; }
warn() { echo -e "  ${Y}⚠ WARNING${N}  $*"; }
info() { echo -e "  ${B}ℹ INFO${N}     $*"; }

ui_cols() {
    local c; c="$(tput cols 2>/dev/null)"
    [[ "$c" =~ ^[0-9]+$ ]] || c=60
    (( c > 78 )) && c=78
    (( c < 36 )) && c=36
    echo "$c"
}
ui_hr()   { printf '─%.0s' $(seq 1 $(( $(ui_cols) - 5 ))); }
ui_rule() { printf "${Y}  %s${N}\n" "$(ui_hr)"; }
ui_top()  { printf "  ${Y}┌%s${N}\n" "$(ui_hr)"; }
ui_sep()  { printf "  ${Y}├%s${N}\n" "$(ui_hr)"; }
ui_bot()  { printf "  ${Y}└%s${N}\n" "$(ui_hr)"; }
ui_row()  { printf "  ${Y}│${N} %b\n" "$*"; }

ui_banner() {
    local t=".:::::.  EYAD TECH  .:::::." pad
    pad=$(( ( $(ui_cols) - ${#t} ) / 2 )); (( pad < 0 )) && pad=0
    ui_rule
    printf "${G}%*s%s${N}\n" "$pad" "" "$t"
    ui_rule
}

ui_page() {   # ui_page "SECTION TITLE"
    local dom; dom="$(get_domain)"; [[ -z "$dom" ]] && dom="Not Set"
    clear
    ui_banner
    printf "  ${R}IP${N}: ${G}%s${N}   ${R}DOMAIN${N}: ${G}%s${N}\n\n" "$(get_ip)" "$dom"
    ui_top
    printf "  ${Y}│${N} ${M}◆${N} ${W}%s${N}\n" "$1"
    ui_bot
    echo
}
draw_header_mini() { ui_page "EYAD TECH"; }   # kept for old call sites

ui_opts() {   # ui_opts "1:Create user" "2:Delete user" ... "0:Back"
    local cols colw lw item k l cell left="" i=0 zero=""
    cols="$(ui_cols)"; colw=$(( (cols - 8) / 2 )); lw=$(( colw - 6 ))
    ui_top
    for item in "$@"; do
        k="${item%%:*}"; l="${item#*:}"
        if [[ "$k" == "0" ]]; then zero="$l"; continue; fi
        if (( cols < 58 )); then
            printf "  ${Y}│${N} ${G}%3s${N}${Y} ›${N} %s\n" "$k" "$l"
            continue
        fi
        cell="$(printf "%b%3s%b%b ›%b %-*s" "$G" "$k" "$N" "$Y" "$N" "$lw" "${l:0:$lw}")"
        if (( i % 2 == 0 )); then
            left="$cell"
        else
            printf "  ${Y}│${N} %s ${Y}│${N} %s\n" "$left" "$cell"; left=""
        fi
        i=$((i+1))
    done
    [[ -n "$left" ]] && printf "  ${Y}│${N} %s\n" "$left"
    [[ -n "$zero" ]] && printf "  ${Y}│${N} ${R}%3s${N}${Y} ›${N} ${R}%s${N}\n" "0" "$zero"
    ui_bot
}

ui_select() { read -rp "$(printf '%b' "  ${G}▸${N} ${W}Select${N} ${Y}›${N} ")" "$1"; }
ui_in()     { read -rp "$(printf '%b' "  ${C}›${N} $1 ${Y}:${N} ")" "$2"; }

confirm() {
    local a
    read -rp "$(printf '%b' "  ${Y}?${N} $1 ${Y}[y/N]${N} ")" a
    [[ "${a,,}" == "y" || "${a,,}" == "yes" ]]
}
pause() { echo; read -rp "$(printf '%b' "  ${Y}↵${N} Press ENTER to continue ")" _; }

ui_rowr() { printf "  ${Y}│${N} %s\n" "$*"; }                       # user text, printed literally
ui_kv()   { printf "  ${Y}│${N} ${Y}%-9s${N} : ${W}%s${N}\n" "$1" "$2"; }
ui_val()  { printf "  ${Y}│${N} %b%s%b\n" "$1" "$2" "$N"; }          # colored literal value

# ============================================================================
#  V2.1 MODULE H : HAProxy front on 443 / 8443
#     TLS + WebSocket (VLESS / VMess / Trojan / SS / SSH-WS)  and  SSH over SSL
#     certbot only issues the certificate (webroot) - it never edits Nginx.
# ============================================================================
HAP_PEM="/etc/haproxy/certs/eyad.pem"
HAP_CFG="/etc/haproxy/haproxy.cfg"


build_haproxy_pem() {
    local d live; d="$(get_domain)"; live="/etc/letsencrypt/live/$d"
    [[ -f "$live/fullchain.pem" && -f "$live/privkey.pem" ]] || return 1
    mkdir -p /etc/haproxy/certs
    ( umask 027; cat "$live/fullchain.pem" "$live/privkey.pem" > "$HAP_PEM.new" ) || return 1
    mv -f "$HAP_PEM.new" "$HAP_PEM"
    if getent group haproxy >/dev/null 2>&1; then chgrp haproxy "$HAP_PEM" /etc/haproxy/certs; fi
    chmod 640 "$HAP_PEM"; chmod 750 /etc/haproxy/certs
}

install_cert_hook() {
    mkdir -p /etc/letsencrypt/renewal-hooks/deploy
    cat > /etc/letsencrypt/renewal-hooks/deploy/eyad-haproxy.sh <<'HOOKEOF'
#!/bin/sh
# EYAD TECH: rebuild the HAProxy certificate after every renewal
D="$(tr -d '[:space:]' < /etc/eyadtech_domain 2>/dev/null)"
L="/etc/letsencrypt/live/$D"
[ -n "$D" ] && [ -f "$L/fullchain.pem" ] || exit 0
( umask 027; cat "$L/fullchain.pem" "$L/privkey.pem" > /etc/haproxy/certs/eyad.pem.new ) \
  && mv -f /etc/haproxy/certs/eyad.pem.new /etc/haproxy/certs/eyad.pem
getent group haproxy >/dev/null 2>&1 && chgrp haproxy /etc/haproxy/certs/eyad.pem
chmod 640 /etc/haproxy/certs/eyad.pem
systemctl reload haproxy 2>/dev/null
exit 0
HOOKEOF
    chmod +x /etc/letsencrypt/renewal-hooks/deploy/eyad-haproxy.sh
}

write_haproxy_cfg() {   # -> $HAP_CFG.new
    local sp v6=0 p
    sp="$(awk '/^Port /{print $2; exit}' /etc/ssh/sshd_config)"; sp="${sp:-22}"
    [[ -e /proc/net/if_inet6 ]] && v6=1
    if [[ -f "$HAP_CFG" && ! -f "$HAP_CFG.orig" ]]; then cp -a "$HAP_CFG" "$HAP_CFG.orig"; fi
    {
        echo "# generated by EYAD TECH - do not edit by hand"
        echo "global"
        echo "    maxconn 20000"
        echo "    user haproxy"
        echo "    group haproxy"
        echo "defaults"
        echo "    mode tcp"
        echo "    timeout connect 10s"
        echo "    timeout client 24h"
        echo "    timeout server 24h"
        echo "    timeout tunnel 24h"
        echo "    timeout client-fin 30s"
        echo "    timeout server-fin 30s"
        echo "frontend ft_tls"
        for p in 443 $TLS_EXTRA_PORTS; do
            echo "    bind 0.0.0.0:$p ssl crt $HAP_PEM"
            [[ $v6 -eq 1 ]] && echo "    bind :::$p v6only ssl crt $HAP_PEM"
        done
        echo "    mode tcp"
        echo "    tcp-request inspect-delay 2s"
        echo "    tcp-request content accept if { req.payload(0,4) -m str SSH- }"
        echo "    tcp-request content accept if HTTP"
        echo "    use_backend bk_ssh if { req.payload(0,4) -m str SSH- }"
        echo "    use_backend bk_http if HTTP"
        echo "    default_backend bk_ssh"
        echo "backend bk_http"
        echo "    mode tcp"
        echo "    server nginx 127.0.0.1:8081"
        echo "backend bk_ssh"
        echo "    mode tcp"
        echo "    server ssh 127.0.0.1:$sp"
    } > "$HAP_CFG.new"
}


refresh_nginx() {
    local names; names="$(domains_all | tr '\n' ' ')"
    write_nginx_conf "${names:-_}" || return 1
    haproxy_apply
}

issue_ssl() {   # issue_ssl <domain> [email]
    local d="$1" email="$2" prev
    local -a mail_opt=(--register-unsafely-without-email)
    [[ -n "$email" ]] && mail_opt=(-m "$email")
    prev="$(get_domain)"
    mkdir -p /var/www/eyad-acme
    if write_nginx_conf "$d" &&
       certbot certonly --webroot -w /var/www/eyad-acme --cert-name "$d" -d "$d" \
           --non-interactive --agree-tos "${mail_opt[@]}"; then
        echo "$d" > "$DOMAIN_FILE"
        certbot reconfigure --cert-name "$d" --authenticator webroot --installer none \
            --webroot-path /var/www/eyad-acme --non-interactive >/dev/null 2>&1 || true
        haproxy_apply
        return $?
    fi
    if [[ -n "$prev" && -f "/etc/letsencrypt/live/$prev/fullchain.pem" ]]; then
        write_nginx_conf "$prev"; haproxy_apply
    fi
    return 1
}

reissue_all() {   # Nginx server_name + one certificate for main + extra domains
    local p names="" d
    local -a dargs=() mail_opt=(--register-unsafely-without-email)
    p="$(get_domain)"; [[ -z "$p" ]] && { err "Set the main domain first."; return 1; }
    for d in $(domains_all); do names+="$d "; dargs+=(-d "$d"); done
    mkdir -p /var/www/eyad-acme
    write_nginx_conf "${names% }" >>"$LOG_FILE" 2>&1 || return 1
    certbot certonly --webroot -w /var/www/eyad-acme --cert-name "$p" "${dargs[@]}" --expand \
        --non-interactive --agree-tos "${mail_opt[@]}" >>"$LOG_FILE" 2>&1 || return 1
    haproxy_apply >>"$LOG_FILE" 2>&1
}

# ------------------------------ SELF-TEST -----------------------------------
ws_probe() {   # ws_probe <host> <port> <tls|plain> <sni/host> <path>
    python3 - "$@" <<'PYEOF'
import sys, socket, ssl
host, port, mode, sni, path = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]
try:
    s = socket.create_connection((host, port), timeout=6)
    if mode == "tls":
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        s = ctx.wrap_socket(s, server_hostname=sni)
    s.settimeout(6)
    req = "GET %s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n" % (path, sni)
    s.sendall(req.encode())
    data = b""
    while b"\r\n\r\n" not in data:
        d = s.recv(4096)
        if not d:
            break
        data += d
    head = data.split(b"\r\n")[0].decode(errors="replace")
    rest = data.split(b"\r\n\r\n", 1)[1] if b"\r\n\r\n" in data else b""
    if not head.startswith("HTTP/1.1 101"):
        print("FAIL (%s)" % head)
        sys.exit(1)
    if not rest.startswith(b"SSH-"):
        rest += s.recv(256)
    if rest.startswith(b"SSH-"):
        print("OK  (101 + %s)" % rest.split(b"\r\n")[0].decode(errors="replace"))
        sys.exit(0)
    print("FAIL (101 but no SSH banner)")
    sys.exit(1)
except Exception as e:
    print("FAIL (%s)" % e)
    sys.exit(1)
PYEOF
}

ssl_ssh_probe() {   # ssl_ssh_probe <host> <port> <sni> <send|wait>   (SSH directly inside TLS)
    python3 - "$@" <<'PYEOF'
import sys, socket, ssl
host, port, sni, how = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
try:
    s = socket.create_connection((host, port), timeout=6)
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    s = ctx.wrap_socket(s, server_hostname=sni)
    s.settimeout(8)
    if how == "send":
        s.sendall(b"SSH-2.0-EyadSelfTest\r\n")
    data = s.recv(256)
    if data.startswith(b"SSH-"):
        print("OK  (%s)" % data.split(b"\r\n")[0].decode(errors="replace"))
        sys.exit(0)
    print("FAIL (got %r)" % data[:40])
    sys.exit(1)
except Exception as e:
    print("FAIL (%s)" % e)
    sys.exit(1)
PYEOF
}

selftest_run() {
    local bad=0 host spec port mode path r d ip a
    host="$(get_host)"; ip="$(get_ip)"
    echo -e "${W}EYAD TECH self-test  ${SCRIPT_BUILD}   host: ${host}  ip: ${ip}${N}\n"
    for spec in xray nginx ssh eyad-ws-ssh eyad-limiter; do
        if systemctl is-active --quiet "$spec" 2>/dev/null; then echo -e "  ${G}[OK]${N}   service $spec"
        else echo -e "  ${R}[FAIL]${N} service $spec"; bad=$((bad+1)); fi
    done
    if has_tls; then
        echo -e "  ${G}[OK]${N}   certificate: $(openssl x509 -enddate -noout -in "/etc/letsencrypt/live/$(get_domain)/cert.pem" 2>/dev/null | sed 's/notAfter=/expires /')"
        if systemctl is-active --quiet haproxy 2>/dev/null; then echo -e "  ${G}[OK]${N}   service haproxy"
        else
            echo -e "  ${R}[FAIL]${N} service haproxy"; bad=$((bad+1))
            journalctl -u haproxy --no-pager -n 6 -o cat 2>/dev/null | cut -c1-110 | sed 's/^/           /'
        fi
        if haproxy -c -q -f "$HAP_CFG" >/dev/null 2>&1; then echo -e "  ${G}[OK]${N}   haproxy config valid"
        else
            echo -e "  ${R}[FAIL]${N} haproxy config"; bad=$((bad+1))
            haproxy -c -f "$HAP_CFG" 2>&1 | head -4 | cut -c1-110 | sed 's/^/           /'
        fi
        [[ -f "$APP_DIR/.tls_fallback" ]] && echo -e "  ${Y}[WARN]${N} HAProxy failed - Nginx fallback active: TLS + WebSocket work, SSH-over-SSL does not"
    else
        echo -e "  ${Y}[--]${N}   no SSL certificate yet (443 is closed)  -> menu > 6 > 6 > 1"
    fi
    xray run -test -c "$XRAY_CONF" >/dev/null 2>&1 && echo -e "  ${G}[OK]${N}   xray config valid" || { echo -e "  ${R}[FAIL]${N} xray config"; bad=$((bad+1)); }
    nginx -t >/dev/null 2>&1 && echo -e "  ${G}[OK]${N}   nginx config valid" || { echo -e "  ${R}[FAIL]${N} nginx config"; bad=$((bad+1)); }
    echo -e "\n  ${W}Listening ports:${N} $(ss -Htln | awk '{print $4}' | sed 's/.*://' | sort -un | tr '\n' ' ')"
    echo -e "\n  ${W}SSH over WebSocket (Nginx -> bridge -> sshd):${N}"
    r="$(ws_probe 127.0.0.1 "$PORT_SSHWS" plain "$host" /)"; echo -e "  bridge direct      : $r"; [[ "$r" == OK* ]] || bad=$((bad+1))
    for spec in "80:plain:/" "80:plain:/ssh-ws" "8080:plain:/"; do
        IFS=: read -r port mode path <<<"$spec"
        r="$(ws_probe 127.0.0.1 "$port" "$mode" "$host" "$path")"
        printf "  port %-4s %-8s: %s\n" "$port" "$path" "$r"; [[ "$r" == OK* ]] || bad=$((bad+1))
    done
    selftest_brand
    echo -e "\n  ${W}TLS (HAProxy -> Nginx -> bridge):${N}"
    if has_tls; then
        for spec in "443:tls:/" "443:tls:/ssh-ws" "8443:tls:/"; do
            IFS=: read -r port mode path <<<"$spec"
            r="$(ws_probe 127.0.0.1 "$port" "$mode" "$host" "$path")"
            printf "  port %-4s %-8s: %s\n" "$port" "$path" "$r"; [[ "$r" == OK* ]] || bad=$((bad+1))
        done
        echo -e "\n  ${W}SSH over SSL (direct, no payload):${N}"
        r="$(ssl_ssh_probe 127.0.0.1 443 "$host" send)"; echo -e "  443 client-first   : $r"; [[ "$r" == OK* ]] || bad=$((bad+1))
        r="$(ssl_ssh_probe 127.0.0.1 443 "$host" wait)"; echo -e "  443 server-first   : $r"; [[ "$r" == OK* ]] || bad=$((bad+1))
        r="$(ssl_ssh_probe 127.0.0.1 8443 "$host" send)"; echo -e "  8443 client-first  : $r"; [[ "$r" == OK* ]] || bad=$((bad+1))
    else
        echo -e "  ${Y}skipped (no SSL certificate)${N}"
    fi
    echo -e "\n  ${W}Domain / Cloudflare:${N}"
    d="$(get_domain)"
    if [[ -z "$d" ]]; then echo -e "  ${Y}no domain set${N}"
    else
        a="$(dig +short A "$d" 2>/dev/null | grep -E '^[0-9.]+$' | head -1)"
        if [[ "$a" == "$ip" ]]; then echo -e "  ${G}[OK]${N}   $d -> this server (DNS only)"
        elif [[ -n "$a" ]] && is_cf_ip "$a"; then echo -e "  ${Y}[CF]${N}   $d is proxied by Cloudflare ($a)"
        else echo -e "  ${R}[FAIL]${N} $d resolves to ${a:-nothing}"; fi
    fi
    echo; if [[ $bad -eq 0 ]]; then echo -e "${G}ALL CHECKS PASSED${N}"; else echo -e "${R}${bad} CHECK(S) FAILED${N}  - send this screen to Claude"; fi
    return $bad
}

tools_selftest() {
    ui_page "SERVER TOOLS  ›  SELF-TEST"
    selftest_run
    pause
}

# ============================================================================
#  V2.1 MODULE F : SSH accounts - verified connection formats, copy, UDP
# ============================================================================
SSH_ACC_DB="$APP_DIR/ssh_accounts.db"      # user|created|password   (root-only, chmod 600)

ssh_acc_save() {   # user pass
    mkdir -p "$APP_DIR"; touch "$SSH_ACC_DB"; chmod 600 "$SSH_ACC_DB"
    sed -i "/^${1}|/d" "$SSH_ACC_DB"
    echo "${1}|$(date +%F)|${2}" >> "$SSH_ACC_DB"
}
ssh_acc_pass()    { grep "^${1}|" "$SSH_ACC_DB" 2>/dev/null | head -1 | cut -d'|' -f3-; }
ssh_acc_created() { grep "^${1}|" "$SSH_ACC_DB" 2>/dev/null | head -1 | cut -d'|' -f2; }
ssh_acc_forget()  { [[ -f "$SSH_ACC_DB" ]] && sed -i "/^${1}|/d" "$SSH_ACC_DB"; return 0; }

ssh_add_user() {     # user pass days limit
    local u="$1" p="$2" days="$3" lim="$4" exp
    exp="$(date -d "+${days} days" +%F)"
    useradd -M -s /bin/false "$u" || return 1
    echo "${u}:${p}" | chpasswd || { userdel "$u" 2>/dev/null; return 1; }
    chage -E "$exp" "$u"
    ssh_limit_set "$u" "$lim"
    ssh_acc_save "$u" "$p"
}

udp_available() {   # 0 only if a UDP-Custom compatible service is really running
    local s
    for s in udp-custom udp_custom udpcustom; do
        if systemctl is-active --quiet "$s" 2>/dev/null; then UDP_SVC="$s"; return 0; fi
    done
    return 1
}

ssh_formats() {     # ssh_formats <user> <pass>  -> prints 3 verified blocks, sets FMT_WS/FMT_SSL/FMT_UDP
    local u="$1" p="$2" dom host r1 r2
    dom="$(get_domain)"; host="${dom:-$(get_ip)}"
    FMT_WS="${host}:80@${u}:${p}"; FMT_SSL="${host}:443@${u}:${p}"; FMT_UDP=""
    [[ -z "$dom" ]] && warn "No domain configured - the server IP is used (SSL needs a domain)."
    info "Verifying the connection paths on this server..."
    r1="$(ws_probe 127.0.0.1 80 plain "$host" /)"
    r2="$(ssl_ssh_probe 127.0.0.1 443 "$host" send)"
    echo
    ui_top
    if [[ "$r1" == OK* ]]; then ui_row "${W}SSH WS${N}   ${G}✔ VERIFIED${N}  (port 80, WebSocket → SSH)"
    else ui_row "${W}SSH WS${N}   ${R}✖ NOT WORKING${N}  ${r1}"; fi
    ui_val "$G" "$FMT_WS"
    ui_sep
    if [[ "$r2" == OK* ]]; then ui_row "${W}SSL${N}      ${G}✔ VERIFIED${N}  (port 443, SSH inside TLS)"
    else ui_row "${W}SSL${N}      ${R}✖ NOT WORKING${N}  ${r2}"; ui_row "${Y}fix: menu → 6 → 6 (DOMAIN & SSL), then SERVER TOOLS → self-test${N}"; fi
    ui_val "$G" "$FMT_SSL"
    ui_sep
    if udp_available; then
        FMT_UDP="${host}:1-65535@${u}:${p}"
        ui_row "${W}UDP${N}      ${G}✔ SERVICE ACTIVE${N}  (${UDP_SVC})"
        ui_val "$G" "$FMT_UDP"
        ui_row "${Y}1-65535 is a port RANGE for the client, not a list of open ports.${N}"
    else
        ui_row "${W}UDP${N}      ${Y}✖ NOT AVAILABLE${N}  no UDP Custom service is installed here"
        ui_row "${Y}No UDP line is shown because it would not work. (SSH → 13)${N}"
    fi
    ui_bot
}

ui_copy() {         # ui_copy "label" "text"  (OSC52 clipboard + a clean line to long-press)
    printf '\033]52;c;%s\a' "$(printf '%s' "$2" | base64 -w0)"
    echo; ui_top; ui_row "${W}$1${N}"; ui_val "$G" "$2"; ui_bot
    info "Copied to your terminal clipboard if it supports it - otherwise long-press the green line."
}

ssh_copy_menu() {   # uses FMT_*
    local c all
    while true; do
        echo
        if [[ -n "$FMT_UDP" ]]; then ui_opts "1:Copy SSH WS" "2:Copy SSL" "3:Copy UDP" "4:Copy ALL" "0:Continue"
        else ui_opts "1:Copy SSH WS" "2:Copy SSL" "4:Copy ALL" "0:Continue"; fi
        ui_select c
        case "$c" in
            1) ui_copy "SSH WS" "$FMT_WS" ;;
            2) ui_copy "SSL" "$FMT_SSL" ;;
            3) [[ -n "$FMT_UDP" ]] && ui_copy "UDP" "$FMT_UDP" || warn "UDP is not available." ;;
            4) all="SSH WS:"$'\n'"$FMT_WS"$'\n\n'"SSL:"$'\n'"$FMT_SSL"
               [[ -n "$FMT_UDP" ]] && all+=$'\n\n'"UDP:"$'\n'"$FMT_UDP"
               printf '\033]52;c;%s\a' "$(printf '%s' "$all" | base64 -w0)"
               echo; ui_top; while IFS= read -r l; do ui_val "$G" "$l"; done <<<"$all"; ui_bot
               info "Copied to your terminal clipboard if supported - otherwise long-press to select." ;;
            0) return ;;
            *) warn "Invalid option" ;;
        esac
    done
}

ssh_create() {
    local u p days lim
    ui_page "SSH  ›  CREATE USER"
    ui_in "Username" u
    valid_name "$u" || { err "Invalid name (3-32 chars: letters, numbers, _ -)"; pause; return; }
    id "$u" &>/dev/null && { err "User already exists on the system."; pause; return; }
    read -rp "$(printf '%b' "  ${C}›${N} Password ${Y}(empty = random)${N} ${Y}:${N} ")" p
    [[ -z "$p" ]] && p="$(rand_pass)"
    ask_num "Days valid" 30 1 3650 || { pause; return; }; days="$NUM"
    ask_num "Max simultaneous connections (0 = unlimited)" 0 0 100 || { pause; return; }; lim="$NUM"
    ssh_add_user "$u" "$p" "$days" "$lim" || { err "Failed to create the account."; pause; return; }
    echo; ok "SSH account created"
    ui_top
    ui_kv "Username" "$u"
    ui_kv "Password" "$p"
    ui_kv "Expires" "$(ssh_exp_text "$u")"
    ui_kv "Max conn" "$([[ $lim -gt 0 ]] && echo "$lim" || echo unlimited)"
    ui_bot
    echo
    ssh_formats "$u" "$p"
    ssh_copy_menu
}

ssh_account_details() {
    local u p lim
    ui_page "SSH  ›  ACCOUNT DETAILS"
    ssh_list_inline
    ui_in "Username" u
    if ! { valid_name "$u" && id "$u" &>/dev/null; }; then err "User not found."; pause; return; fi
    p="$(ssh_acc_pass "$u")"; lim="$(ssh_limit_get "$u")"
    ui_top
    ui_row "${Y}Username${N} : ${W}$u${N}"
    ui_row "${Y}Created ${N} : ${W}$(ssh_acc_created "$u")${N}"
    ui_row "${Y}Expires ${N} : ${W}$(ssh_exp_text "$u")${N}  ($(ssh_is_expired "$u" && echo expired || echo active))"
    ui_row "${Y}Limit   ${N} : ${W}${lim:-unlimited}${N}    ${Y}Online${N}: ${W}$(ssh_online "$u")${N}"
    ui_bot
    if [[ -z "$p" ]]; then
        echo; warn "The password of this account is not stored (created before V2.1 or restored)."
        info "Set a new one with: SSH → 4 (Edit user) → 1, and the formats will be available."
        pause; return
    fi
    echo; ssh_formats "$u" "$p"; ssh_copy_menu
}

ssh_conn_info() {
    local port host
    host="$(get_host)"
    port="$(awk '/^Port /{print $2; exit}' /etc/ssh/sshd_config)"; port="${port:-22}"
    ui_top
    ui_row "${Y}Host${N}  : ${W}${host}${N}"
    ui_row "${Y}Ports${N} : ${port} direct | 80 WS | 443 SSL/TLS | 8080 WS | 8443 SSL"
    ui_sep
    ui_row "${W}WebSocket payload (HTTP Injector / HTTP Custom):${N}"
    ui_row "${G}GET / HTTP/1.1[crlf]Host: ${host}[crlf]Upgrade: websocket[crlf][crlf]${N}"
    ui_row "${G}GET /ssh-ws HTTP/1.1[crlf]Host: ${host}[crlf]Upgrade: websocket[crlf]Connection: Upgrade[crlf][crlf]${N}"
    ui_sep
    if tls_up; then
        ui_row "${G}✔${N} Port 443: SSL/TLS (SNI = ${host})  → SSH directly, no payload needed"
        ui_row "${G}✔${N} Port 443: SSL/TLS + payload above also works"
    else
        ui_row "${Y}⚠ Port 443 is closed: no SSL certificate yet (menu → 6 → 6 → 1)${N}"
    fi
    ui_bot
}

udpgw_setup() {
    ensure_pkg badvpn badvpn-udpgw || { err "The 'badvpn' package is not available on this system."; return 1; }
    cat > /etc/systemd/system/eyad-udpgw.service <<'EOF'
[Unit]
Description=EYAD TECH UDPGW (badvpn)
After=network.target

[Service]
ExecStart=/usr/bin/badvpn-udpgw --listen-addr 127.0.0.1:7300 --max-clients 500 --max-connections-for-client 20
Restart=always

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable --now eyad-udpgw && sleep 1 && systemctl is-active --quiet eyad-udpgw
}

udp_menu() {
    local c
    while true; do
        ui_page "SSH  ›  UDP"
        ui_top
        if udp_available; then ui_row "${G}✔${N} UDP Custom service: ${W}${UDP_SVC}${N} (active)"
        else ui_row "${Y}✖${N} UDP Custom (DOMAIN:1-65535@user:pass): ${Y}not installed${N}"
             ui_row "  This script cannot fake it - it needs a UDP Custom server binary."; fi
        if systemctl is-active --quiet eyad-udpgw 2>/dev/null; then ui_row "${G}✔${N} UDPGW (UDP over SSH): ${W}127.0.0.1:7300${N} (active)"
        else ui_row "${Y}✖${N} UDPGW (UDP over SSH): not running"; fi
        ui_bot; echo
        info "UDPGW lets SSH accounts carry UDP (calls / games) when the app's UDPGW is 127.0.0.1:7300."
        echo
        ui_opts "1:Install / start UDPGW" "2:Stop & remove UDPGW" "0:Back"
        ui_select c
        case "$c" in
            1) if udpgw_setup; then ok "UDPGW running on 127.0.0.1:7300."; else err "UDPGW setup failed."; fi; pause ;;
            2) confirm "Stop and remove UDPGW?" && { systemctl disable --now eyad-udpgw >/dev/null 2>&1; rm -f /etc/systemd/system/eyad-udpgw.service; systemctl daemon-reload; ok "Removed."; }; pause ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ============================================================================
#  V2.1 MODULE G : SERVER MESSAGE  (draft -> review -> SAVE, colors, preview)
#  Files in $MSG_DIR:  ssh_raw.txt (saved text)  color (saved color name)  global_on (enabled)
#                      draft.txt / draft_color (unsaved work)   ssh_default.txt (what sshd sends)
# ============================================================================
MSG_COLOR_NAMES=("RED" "GREEN" "YELLOW" "BLUE" "MAGENTA" "CYAN" "WHITE" "BRIGHT RED" "BRIGHT GREEN" "BRIGHT YELLOW" "BRIGHT BLUE" "BRIGHT MAGENTA" "BRIGHT CYAN" "BRIGHT WHITE" "DEFAULT")
MSG_COLOR_ANSI=(31 32 33 34 35 36 37 91 92 93 94 95 96 97 0)
MSG_COLOR_HTML=("#FF3030" "#22B422" "#D2A000" "#3C64FF" "#C814C8" "#00B4B4" "#C8C8C8" "#FF6060" "#60FF60" "#FFFF60" "#7894FF" "#FF70FF" "#60FFFF" "#FFFFFF" "")

msg_color_idx() { local i; for i in "${!MSG_COLOR_NAMES[@]}"; do [[ "${MSG_COLOR_NAMES[$i]}" == "$1" ]] && { echo "$i"; return; }; done; echo 14; }
msg_saved_color() { local c; c="$(cat "$MSG_DIR/color" 2>/dev/null)"; echo "${c:-DEFAULT}"; }
msg_draft_color() { local c; c="$(cat "$MSG_DIR/draft_color" 2>/dev/null)"; echo "${c:-DEFAULT}"; }







msg_edit_text() {   # line editor for the draft
    local c n old new
    msg_draft_init
    while true; do
        ui_page "SERVER MESSAGE  ›  EDIT"
        ui_top
        if [[ -s "$MSG_DIR/draft.txt" ]]; then nl -ba -w3 -s'  ' "$MSG_DIR/draft.txt" | while IFS= read -r l; do ui_rowr "$l"; done
        else ui_row "${Y}(empty)${N}"; fi
        ui_bot; echo
        ui_opts "1:Replace the whole message" "2:Edit one line" "3:Add a line" "4:Delete a line" "0:Done"
        ui_select c
        case "$c" in
            1) read_multiline
               [[ -z "${REPLY_TEXT//[[:space:]]/}" ]] && { warn "Empty input - message unchanged."; sleep 1; continue; }
               printf '%s' "$REPLY_TEXT" > "$MSG_DIR/draft.txt" ;;
            2) ui_in "Line number" n
               old="$(sed -n "${n}p" "$MSG_DIR/draft.txt" 2>/dev/null)"
               if [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= $(wc -l < "$MSG_DIR/draft.txt") )); then
                   read -e -i "$old" -rp "  › " new
                   NEWL="$new" awk -v n="$n" 'NR==n{print ENVIRON["NEWL"]; next}1' "$MSG_DIR/draft.txt" > "$MSG_DIR/draft.tmp" && mv "$MSG_DIR/draft.tmp" "$MSG_DIR/draft.txt"
               else warn "No such line."; sleep 1; fi ;;
            3) read -rp "  › " new; printf '%s\n' "$new" >> "$MSG_DIR/draft.txt" ;;
            4) ui_in "Line number to delete" n
               if [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= $(wc -l < "$MSG_DIR/draft.txt") )); then sed -i "${n}d" "$MSG_DIR/draft.txt"; else warn "No such line."; sleep 1; fi ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

msg_review() {   # SAVE / CHANGE COLORS / EDIT / CANCEL
    local c
    while true; do
        ui_page "SERVER MESSAGE  ›  REVIEW"
        msg_draft_preview; echo
        warn "NOT SAVED yet - choose 1 (SAVE MESSAGE) to keep it."
        ui_opts "1:SAVE MESSAGE" "2:CHANGE COLORS" "3:EDIT MESSAGE" "4:CANCEL"
        ui_select c
        case "$c" in
            1) msg_save; pause; return ;;
            2) msg_colors_pick; sleep 1 ;;
            3) msg_edit_text ;;
            4) if confirm "Discard the unsaved message?"; then rm -f "$MSG_DIR/draft.txt" "$MSG_DIR/draft_color"; info "Cancelled."; pause; return; fi ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}


msg_edit_entry() {
    local c
    ui_page "SERVER MESSAGE  ›  EDIT MESSAGE"
    ui_opts "1:Global message (all SSH accounts)" "2:A single account" "3:Notes for VMess / VLESS / Trojan / SS" "0:Back"
    ui_select c
    case "$c" in
        1) msg_edit_text; msg_review ;;
        2) msg_set_user ;;
        3) msg_proto_note ;;
        *) return ;;
    esac
}

msg_colors_entry() { msg_draft_init; msg_colors_pick; sleep 1; msg_review; }


msg_toggle() {
    ui_page "SERVER MESSAGE  ›  ENABLE / DISABLE"
    [[ -s "$MSG_DIR/ssh_raw.txt" ]] || { warn "No saved message yet."; pause; return; }
    if [[ -f "$MSG_DIR/global_on" ]]; then rm -f "$MSG_DIR/global_on"; msg_apply_banner && ok "Message DISABLED (kept on disk)."
    else touch "$MSG_DIR/global_on" "$MSG_DIR/state_init"; msg_apply_banner && ok "Message ENABLED."; fi
    pause
}




# ============================================================================
#  V2.1 MENUS  -  every menu uses ui_page + ui_opts + ui_select
# ============================================================================
ssh_menu() {
    local c
    while true; do
        ui_page "SSH"
        ui_opts "1:Create user" "2:Bulk create" "3:Delete user" "4:Edit user" "5:Renew user" "6:List all" "7:Active" "8:Expired" "9:Online now" "10:Search" "11:Connection info" "12:Account details" "13:UDP / UDPGW" "0:Back"
        ui_select c
        case "$c" in
            1) ssh_create ;;
            2) ssh_bulk ;;
            3) ssh_delete ;;
            4) ssh_edit ;;
            5) ssh_renew ;;
            6) ui_page "SSH  ›  ALL USERS"; ssh_table all; pause ;;
            7) ui_page "SSH  ›  ACTIVE"; ssh_table active; pause ;;
            8) ui_page "SSH  ›  EXPIRED"; ssh_table expired; pause ;;
            9) ui_page "SSH  ›  ONLINE NOW"; ssh_table online; pause ;;
            10) ssh_search ;;
            11) ui_page "SSH  ›  CONNECTION INFO"; ssh_conn_info; pause ;;
            12) ssh_account_details ;;
            13) udp_menu ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

xray_menu() {   # proto label
    local proto="$1" label="$2" c T
    T="${label^^}"
    while true; do
        ui_page "$T"
        ui_opts "1:Create user" "2:Delete user" "3:List users" "4:Active / Expired" "5:Edit (renew / secret)" "6:Suspend / Resume" "7:Show link" "8:Export account" "9:Export all" "10:Connection settings" "11:Traffic usage" "0:Back"
        ui_select c
        case "$c" in
            1) xray_create "$proto" "$label" ;;
            2) xray_delete "$proto" "$label" ;;
            3) ui_page "$T  ›  USERS"; xray_status_list "$proto" "$label" all; pause ;;
            4) ui_page "$T  ›  ACTIVE"; xray_status_list "$proto" "$label" active
               ui_page "$T  ›  EXPIRED"; xray_status_list "$proto" "$label" expired; pause ;;
            5) xray_edit_user "$proto" "$label" ;;
            6) xray_suspend "$proto" "$label" ;;
            7) xray_show "$proto" "$label" ;;
            8) xray_export_account "$proto" "$label" ;;
            9) xray_export_all "$proto" "$label" ;;
            10) xray_conn_info "$proto" "$label" ;;
            11) xray_traffic "$proto" "$label" ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

domain_menu() {
    local c
    while true; do
        ui_page "DOMAIN & SSL"
        ui_opts "1:Set main domain + SSL" "2:Add extra domain" "3:Remove extra domain" "4:List domains" "5:Check DNS records" "6:Verify domain → server" "7:Install / re-issue SSL" "8:Renew SSL now" "9:Auto-renew" "10:Certificate expiry" "11:Check HTTPS" "0:Back"
        ui_select c
        case "$c" in
            1) domain_setup ;; 2) dm_add ;; 3) dm_remove ;; 4) dm_list ;;
            5) dm_dns ;; 6) dm_verify ;; 7) dm_install ;; 8) dm_renew ;;
            9) dm_auto ;; 10) dm_expiry ;; 11) dm_https ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

monitor_menu() {
    local c
    while true; do
        ui_page "SYSTEM MONITOR"
        ui_opts "1:Overview" "2:Network traffic" "3:Running services" "4:Active connections" "5:Speed test" "6:Live monitor" "0:Back"
        ui_select c
        case "$c" in
            1) mon_overview ;; 2) mon_network ;; 3) mon_services ;;
            4) mon_connections ;; 5) mon_speed ;; 6) mon_live ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

security_menu() {
    local c
    while true; do
        ui_page "SECURITY"
        ui_opts "1:Protection status" "2:Failed login attempts" "3:SSH login history" "4:Suspicious attempts" "5:Fail2Ban" "6:Security updates" "7:Open ports" "8:Users & permissions" "0:Back"
        ui_select c
        case "$c" in
            1) sec_status ;; 2) sec_failed ;; 3) sec_history ;; 4) sec_suspicious ;;
            5) sec_f2b ;; 6) sec_updates ;; 7) sec_ports ;; 8) sec_users ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

sec_f2b() {
    local c ip mr bt
    while true; do
        ui_page "SECURITY  ›  FAIL2BAN"
        ui_top; ui_row "${Y}Status${N} : ${W}$(systemctl is-active fail2ban 2>/dev/null || echo 'not installed')${N}"; ui_bot; echo
        ui_opts "1:Install / enable (SSH jail)" "2:Status + banned IPs" "3:Unban IP" "4:Ban IP" "5:Change maxretry / bantime" "6:Disable" "0:Back"
        ui_select c
        case "$c" in
            1) if f2b_install; then ok "Fail2Ban active (maxretry 5, ban 1h, your IP whitelisted)."; else err "Could not enable Fail2Ban."; fi; pause ;;
            2) fail2ban-client status sshd 2>&1 | sed 's/^/  /'; pause ;;
            3) ui_in "IP to unban" ip; fail2ban-client set sshd unbanip "$ip" 2>&1 | sed 's/^/  /'; pause ;;
            4) ui_in "IP to ban" ip
               if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then fail2ban-client set sshd banip "$ip" 2>&1 | sed 's/^/  /'; else err "Invalid IP"; fi; pause ;;
            5) ask_num "maxretry" 5 1 50 || { pause; continue; }; mr="$NUM"
               ui_in "bantime (e.g. 30m, 1h, 1d) [1h]" bt; bt="${bt:-1h}"
               [[ "$bt" =~ ^[0-9]+[smhd]$ ]] || { err "Invalid bantime"; pause; continue; }
               f2b_install "$mr" "$bt" && ok "Updated."; pause ;;
            6) confirm "Stop and disable Fail2Ban?" && { systemctl disable --now fail2ban >/dev/null 2>&1; ok "Disabled."; }; pause ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

backup_menu() {
    local c
    while true; do
        ui_page "BACKUP & RESTORE"
        ui_opts "1:Backup everything" "2:Backup database only" "3:Restore" "4:List backups" "5:Download" "6:Schedule / retention" "7:Manage old backups" "0:Back"
        ui_select c
        case "$c" in
            1) backup_create_ui full ;; 2) backup_create_ui db ;; 3) backup_restore ;;
            4) ui_page "BACKUP & RESTORE  ›  LIST"; backup_list; pause ;;
            5) backup_download ;; 6) backup_schedule ;; 7) backup_manage ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

firewall_menu() {
    local c
    while true; do
        ui_page "FIREWALL"
        ui_opts "1:Status" "2:Rules (numbered)" "3:Open port" "4:Close port" "5:Allow IP" "6:Block IP" "7:Delete rule" "8:Enable / Disable" "9:Listening ports" "0:Back"
        ui_select c
        case "$c" in
            1) ui_page "FIREWALL  ›  STATUS"; ufw status verbose | sed 's/^/  /'; pause ;;
            2) ui_page "FIREWALL  ›  RULES"; ufw status numbered | sed 's/^/  /'; pause ;;
            3) fw_open ;; 4) fw_close ;; 5) fw_ip allow ;; 6) fw_ip deny ;;
            7) fw_delete ;; 8) fw_toggle ;; 9) sec_ports ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

logs_menu() {
    local c
    while true; do
        ui_page "LOGS"
        ui_opts "1:System logs" "2:SSH logs" "3:Authentication logs" "4:Service errors" "5:Search in logs" "6:Recent events" "7:Live logs" "8:Xray logs" "9:Nginx error log" "10:Installer log" "0:Back"
        ui_select c
        case "$c" in
            1) log_lines && { echo; journalctl --no-pager -n "$LINES_N" -o short 2>/dev/null | cut -c1-150 | sed 's/^/  /'; }; pause ;;
            2) log_lines && { echo; journalctl -u ssh -u sshd --no-pager -n "$LINES_N" -o short 2>/dev/null | cut -c1-150 | sed 's/^/  /'; }; pause ;;
            3) log_lines && { echo; auth_lines | tail -n "$LINES_N" | cut -c1-150 | sed 's/^/  /'; }; pause ;;
            4) ui_page "LOGS  ›  SERVICE ERRORS"; systemctl --failed --no-pager 2>/dev/null | sed 's/^/  /'
               echo; journalctl -p err --no-pager -n 25 -o short 2>/dev/null | cut -c1-150 | sed 's/^/  /'; pause ;;
            5) logs_search ;;
            6) log_lines && { echo; journalctl --no-pager -n "$LINES_N" -o short-precise 2>/dev/null | cut -c1-150 | sed 's/^/  /'; }; pause ;;
            7) logs_live ;;
            8) log_lines && { echo; journalctl -u xray --no-pager -n "$LINES_N" -o short 2>/dev/null | cut -c1-150 | sed 's/^/  /'; }; pause ;;
            9) log_lines && { echo; tail -n "$LINES_N" /var/log/nginx/error.log 2>/dev/null | cut -c1-150 | sed 's/^/  /'; }; pause ;;
            10) log_lines && { echo; tail -n "$LINES_N" "$LOG_FILE" 2>/dev/null | cut -c1-150 | sed 's/^/  /'; }; pause ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

tools_menu() {
    local c
    while true; do
        ui_page "SERVER TOOLS"
        ui_opts "1:Restart services" "2:Update Ubuntu packages" "3:Check server health" "4:Check ports" "5:Check DNS" "6:Check SSL" "7:Clean temp files" "8:Manage system services" "9:Generate server report" "10:End-to-end self-test" "11:Auto-open on login" "0:Back"
        ui_select c
        case "$c" in
            1) tools_restart ;; 2) tools_update ;; 3) tools_health ;; 4) tools_ports ;;
            5) tools_dns ;; 6) tools_ssl ;; 7) tools_clean ;; 8) tools_services ;; 9) tools_report ;; 10) tools_selftest ;; 11) tools_autostart ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}




install_autostart() {
    mkdir -p "$APP_DIR"
    cat > /etc/profile.d/eyadtech.sh <<'PEOF'
# EYAD TECH - open the panel automatically after every interactive root login
# turn off:  menu --autostart off      turn on:  menu --autostart on
if [ -n "$PS1" ] && [ "$(id -u)" = "0" ] && [ -t 0 ] && [ -t 1 ] \
   && [ -x /usr/local/bin/menu ] && [ ! -f /etc/eyadtech/.no_autostart ] && [ -z "$EYAD_MENU_RUNNING" ]; then
    export EYAD_MENU_RUNNING=1
    /usr/local/bin/menu
fi
PEOF
    chmod 644 /etc/profile.d/eyadtech.sh
}

tools_autostart() {
    ui_page "SERVER TOOLS  ›  AUTO-OPEN ON LOGIN"
    if [[ -f "$APP_DIR/.no_autostart" ]]; then
        info "Auto-open is OFF (type 'menu' to open the panel)."
        if confirm "Turn it ON?"; then rm -f "$APP_DIR/.no_autostart"; install_autostart; ok "ON - the panel opens after every login."; fi
    else
        info "Auto-open is ON: the panel opens after every login (0 leaves to the shell)."
        if confirm "Turn it OFF?"; then touch "$APP_DIR/.no_autostart"; ok "OFF - type 'menu' to open the panel."; fi
    fi
    pause
}

read_multiline() {   # -> REPLY_TEXT   (ENTER on an empty line, or END, finishes)
    local line n=0
    REPLY_TEXT=""
    while true; do
        read -rp "$(printf '%b' "  ${C}✎${N} ")" line || break
        if [[ -z "$line" || "$line" == "END" ]]; then
            if (( n == 0 )); then warn "Write your message first, then press ENTER on an EMPTY line."; continue; fi
            break
        fi
        REPLY_TEXT+="$line"$'\n'; n=$((n+1))
        (( n == 1 )) && info "Add more lines, or press ENTER on an EMPTY line to finish."
    done
}



tls_up() {   # certificate present AND HAProxy (or the Nginx fallback) really listening on 443
    has_tls && ss -Htlnp "( sport = :443 )" 2>/dev/null | grep -qE 'haproxy|nginx'
}

_haproxy_try() {
    command -v haproxy >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y haproxy || return 1
    build_haproxy_pem || return 1
    install_cert_hook
    write_haproxy_cfg || return 1
    if ! haproxy -c -q -f "$HAP_CFG.new"; then rm -f "$HAP_CFG.new"; return 1; fi
    mv -f "$HAP_CFG.new" "$HAP_CFG"
    systemctl enable haproxy >/dev/null 2>&1
    systemctl restart haproxy || return 1
    sleep 1
    systemctl is-active --quiet haproxy && ss -Htln "( sport = :443 )" 2>/dev/null | grep -q .
}

haproxy_apply() {   # (re)build the TLS front end; never leaves 443 closed when a certificate exists
    local names; names="$(domains_all | tr '\n' ' ')"
    if ! has_tls; then rm -f "$APP_DIR/.tls_fallback"; systemctl disable --now haproxy >/dev/null 2>&1; return 0; fi
    if [[ -f "$APP_DIR/.tls_fallback" ]]; then       # free port 443 before HAProxy tries to bind it
        rm -f "$APP_DIR/.tls_fallback"; write_nginx_conf "${names:-_}" >/dev/null 2>&1
    fi
    _haproxy_try && return 0
    systemctl stop haproxy >/dev/null 2>&1           # HAProxy unusable: keep TLS + WebSocket alive via Nginx
    touch "$APP_DIR/.tls_fallback"
    write_nginx_conf "${names:-_}" >/dev/null 2>&1
    return 1
}

# ============================================================================
#  V2.2 : CHANNEL BRANDING  +  SERVER MESSAGE (two independent features)
#
#  How each one reaches HTTP Custom (seen in its LOG):
#    SERVER MESSAGE   = the SSH login banner (sent by sshd itself)  -> "Server Message:" in the log
#    CHANNEL BRANDING = the reason phrase of the "HTTP/1.1 101 ..." status line sent by the
#                       SSH-WebSocket bridge (RFC 9112 allows any text there). Nothing is added to
#                       headers, to the WebSocket handshake or to the SSH stream.
#  Safety: the bridge falls back to the standard "Switching Protocols" on ANY problem; saving
#  verifies the reply through Nginx and turns the feature OFF automatically if it does not pass.
# ============================================================================
CHANNEL_CONF="$APP_DIR/channel.conf"
BRAND_DIR="$APP_DIR/branding"
BRAND_SET="$BRAND_DIR/settings.conf"
BRAND_DRAFT="$BRAND_DIR/draft.conf"
BRAND_REASON="$BRAND_DIR/reason.txt"
BRAND_BRIDGE="/usr/local/bin/eyad-ws-ssh.py"
DEF_CH_NAME="ALVIN TECH VPS"
DEF_CH_LINK="https://t.me/alvintechvps"

# ---------------------------------------------------------------- tiny key=value store (atomic + verified)
kv_get() {   # kv_get <file> <key> [default]
    local v
    v="$(grep -m1 "^${2}=" "$1" 2>/dev/null | cut -d= -f2-)"
    if [[ -n "$v" ]]; then printf '%s\n' "$v"; else printf '%s\n' "${3:-}"; fi
}
kv_set() {   # kv_set <file> <key> <value>  -> 0 only if the value was written AND read back
    local f="$1" k="$2" v="$3" tmp
    mkdir -p "$(dirname "$f")"; touch "$f"
    tmp="$(mktemp "$f.XXXXXX")" || return 1
    { grep -v "^${k}=" "$f" 2>/dev/null; printf '%s=%s\n' "$k" "$v"; } > "$tmp" || { rm -f "$tmp"; return 1; }
    chmod 644 "$tmp"; mv -f "$tmp" "$f"
    [[ "$(grep -m1 "^${k}=" "$f" | cut -d= -f2-)" == "$v" ]]
}
channel_name() { kv_get "$CHANNEL_CONF" name "$DEF_CH_NAME"; }
channel_link() { kv_get "$CHANNEL_CONF" link "$DEF_CH_LINK"; }

html_esc()   { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }   # sed: bash 5.2 expands & in ${x//a/b}
clean_line() { printf '%s' "$1" | tr -d '\000-\037\177'; }          # no control characters / CR / LF
color_html() { printf '%s' "${MSG_COLOR_HTML[$(msg_color_idx "$1")]}"; }
color_ansi() { printf '%s' "${MSG_COLOR_ANSI[$(msg_color_idx "$1")]}"; }

color_list_pick() {   # shows the 15 colors, sets PICKED_COLOR (empty + return 1 if invalid)
    local i n
    ui_top
    for i in "${!MSG_COLOR_NAMES[@]}"; do
        printf "  ${Y}│${N} ${G}%3s${N}${Y} ›${N} \033[%sm%s\033[0m\n" "$((i+1))" "${MSG_COLOR_ANSI[$i]}" "${MSG_COLOR_NAMES[$i]}"
    done
    ui_bot; echo
    ui_select n
    PICKED_COLOR=""
    if [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= 15 )); then PICKED_COLOR="${MSG_COLOR_NAMES[$((n-1))]}"; fi
    [[ -n "$PICKED_COLOR" ]]
}

# ---------------------------------------------------------------- SSH-WebSocket bridge (safe install / swap)
setup_ssh_ws() {
    local sp new="$BRAND_BRIDGE.new" bak="$BRAND_BRIDGE.bak"
    sp="$(awk '/^Port /{print $2; exit}' /etc/ssh/sshd_config)"; sp="${sp:-22}"
    mkdir -p "$BRAND_DIR"
    cat > "$new" <<'PYEOF'
#!/usr/bin/env python3
# eyad-branding-v1 - EYAD TECH SSH over WebSocket bridge
# answers "HTTP/1.1 101 <reason>" then tunnels raw bytes to sshd
import asyncio
LISTEN = ("127.0.0.1", __LPORT__)
SSH = ("127.0.0.1", __SSHPORT__)
BRAND = "__BRAND__"

def response():
    reason = "Switching Protocols"
    try:
        with open(BRAND, "rb") as fh:
            raw = fh.read(2048).strip()
        if raw and len(raw) <= 700 and not any(c in raw for c in (b"\r", b"\n", b"\x00")):
            reason = raw.decode("utf-8")
    except Exception:
        pass
    return ("HTTP/1.1 101 %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n" % reason).encode("utf-8")

async def pipe(r, w):
    try:
        while True:
            d = await r.read(65536)
            if not d:
                break
            w.write(d)
            await w.drain()
    except Exception:
        pass
    finally:
        try:
            w.close()
        except Exception:
            pass

async def handle(cr, cw):
    try:
        buf = b""
        while b"\r\n\r\n" not in buf:
            d = await asyncio.wait_for(cr.read(65536), 30)
            if not d or len(buf) > 65536:
                cw.close()
                return
            buf += d
        rest = buf.split(b"\r\n\r\n", 1)[1]
        sr, sw = await asyncio.open_connection(*SSH)
        cw.write(response())
        await cw.drain()
        if rest:
            sw.write(rest)
            await sw.drain()
        await asyncio.gather(pipe(cr, sw), pipe(sr, cw))
    except Exception:
        try:
            cw.close()
        except Exception:
            pass

async def main():
    srv = await asyncio.start_server(handle, *LISTEN)
    async with srv:
        await srv.serve_forever()

asyncio.run(main())
PYEOF
    sed -i "s/__LPORT__/$PORT_SSHWS/; s/__SSHPORT__/$sp/; s#__BRAND__#$BRAND_REASON#" "$new"
    python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$new" || { rm -f "$new"; return 1; }
    [[ -f "$BRAND_BRIDGE" ]] && cp -a "$BRAND_BRIDGE" "$bak"
    mv -f "$new" "$BRAND_BRIDGE"; chmod +x "$BRAND_BRIDGE"
    cat > /etc/systemd/system/eyad-ws-ssh.service <<EOF
[Unit]
Description=EYAD TECH SSH WebSocket bridge
After=network.target

[Service]
ExecStart=/usr/bin/python3 /usr/local/bin/eyad-ws-ssh.py
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable eyad-ws-ssh >/dev/null 2>&1 && systemctl restart eyad-ws-ssh
    sleep 1
    if ! systemctl is-active --quiet eyad-ws-ssh || [[ "$(ws_probe 127.0.0.1 "$PORT_SSHWS" plain x /)" != OK* ]]; then
        if [[ -f "$bak" ]]; then            # an older bridge existed: put it back, SSH-WS keeps working
            mv -f "$bak" "$BRAND_BRIDGE"; systemctl restart eyad-ws-ssh
            return 1
        fi
    fi
    rm -f "$bak"; mkdir -p "$APP_DIR"; touch "$APP_DIR/.ssh_ws"
    return 0
}

brand_ensure_bridge() {   # upgrade only the bridge (one tiny service) the first time branding is used
    grep -q "eyad-branding-v1" "$BRAND_BRIDGE" 2>/dev/null && return 0
    setup_ssh_ws >>"$LOG_FILE" 2>&1
    grep -q "eyad-branding-v1" "$BRAND_BRIDGE" 2>/dev/null
}

ws_reason_probe() {   # ws_reason_probe <host> <port> <tls|plain> <host-header>  -> line1: reason, line2: SSH-OK|SSH-NO
    python3 - "$@" <<'PYEOF'
import sys, socket, ssl
host, port, mode, sni = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
try:
    s = socket.create_connection((host, port), timeout=6)
    if mode == "tls":
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        s = ctx.wrap_socket(s, server_hostname=sni)
    s.settimeout(6)
    s.sendall(("GET / HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n" % sni).encode())
    data = b""
    while b"\r\n\r\n" not in data:
        d = s.recv(4096)
        if not d:
            break
        data += d
    head, _, rest = data.partition(b"\r\n\r\n")
    status = head.split(b"\r\n")[0].decode("utf-8", "replace")
    if not status.startswith("HTTP/1.1 101 "):
        print("BADSTATUS " + status)
        print("SSH-NO")
        sys.exit(1)
    print(status[len("HTTP/1.1 101 "):])
    if not rest.startswith(b"SSH-"):
        try:
            rest += s.recv(256)
        except Exception:
            pass
    print("SSH-OK" if rest.startswith(b"SSH-") else "SSH-NO")
except Exception as e:
    print("ERR " + str(e))
    print("SSH-NO")
    sys.exit(1)
PYEOF
}

brand_verify() {   # brand_verify <expected reason> : the reply seen through Nginx (80) must match and SSH must answer
    local out reason ssh host; host="$(get_host)"
    out="$(ws_reason_probe 127.0.0.1 80 plain "$host")"
    reason="$(sed -n 1p <<<"$out")"; ssh="$(sed -n 2p <<<"$out")"
    BRAND_V80="$reason"
    [[ "$reason" == "$1" && "$ssh" == "SSH-OK" ]]
}

# ---------------------------------------------------------------- CHANNEL BRANDING
brand_defaults_into() {   # <file>
    kv_set "$1" title "POWERED BY CHANNEL :" && kv_set "$1" link "$(channel_link)" \
        && kv_set "$1" title_color "RED" && kv_set "$1" link_color "GREEN" && kv_set "$1" enabled "0"
}
brand_draft_init() {
    mkdir -p "$BRAND_DIR"
    [[ -f "$BRAND_DRAFT" ]] && return 0
    if [[ -s "$BRAND_SET" ]]; then cp "$BRAND_SET" "$BRAND_DRAFT"; else brand_defaults_into "$BRAND_DRAFT"; fi
}
brand_valid_link() { [[ "$1" =~ ^(https?://[^[:space:]]+|t\.me/[^[:space:]]+)$ ]]; }

brand_reason_from() {   # <settings file> -> the reason phrase (HTML, one line, escaped)
    local t l th lh
    t="$(html_esc "$(clean_line "$(kv_get "$1" title)")")"
    l="$(html_esc "$(clean_line "$(kv_get "$1" link)")")"
    th="$(color_html "$(kv_get "$1" title_color DEFAULT)")"; lh="$(color_html "$(kv_get "$1" link_color DEFAULT)")"
    if [[ -n "$th" ]]; then t="<b><font color=\"$th\">${t}</font></b>"; else t="<b>${t}</b>"; fi
    [[ -n "$lh" ]] && l="<font color=\"$lh\">${l}</font>"
    printf 'Switching Protocols<br><br>%s<br>%s' "$t" "$l"
}

brand_preview_frame() {   # <settings file>
    local f="$1"
    ui_top
    ui_row "${W}PREVIEW${N}   title: ${W}$(kv_get "$f" title_color DEFAULT)${N}   link: ${W}$(kv_get "$f" link_color DEFAULT)${N}"
    ui_sep
    printf "  ${Y}│${N} \033[1;%sm%s\033[0m\n" "$(color_ansi "$(kv_get "$f" title_color DEFAULT)")" "$(kv_get "$f" title)"
    printf "  ${Y}│${N} \033[%sm%s\033[0m\n" "$(color_ansi "$(kv_get "$f" link_color DEFAULT)")" "$(kv_get "$f" link)"
    ui_bot
}

brand_apply() {   # make the SAVED settings live (or remove them if disabled). 0 ok | 1 error | 2 server check failed (auto-OFF)
    local r
    mkdir -p "$BRAND_DIR"
    if [[ ! -s "$BRAND_SET" || "$(kv_get "$BRAND_SET" enabled 0)" != "1" ]]; then rm -f "$BRAND_REASON"; return 0; fi
    r="$(brand_reason_from "$BRAND_SET")"
    if [[ "$(printf '%s' "$r" | wc -c)" -gt 700 ]]; then err "The message is too long (max 700 bytes after formatting)."; return 1; fi
    brand_ensure_bridge || { err "The SSH-WebSocket bridge could not be updated safely (the old one is untouched)."; return 1; }
    printf '%s' "$r" > "$BRAND_REASON.new" && mv -f "$BRAND_REASON.new" "$BRAND_REASON" && chmod 644 "$BRAND_REASON"
    if ! brand_verify "$r"; then
        rm -f "$BRAND_REASON"; kv_set "$BRAND_SET" enabled 0 >/dev/null
        return 2
    fi
    BRAND_V443=""
    if tls_up; then
        local out; out="$(ws_reason_probe 127.0.0.1 443 tls "$(get_host)")"
        if [[ "$(sed -n 1p <<<"$out")" == "$r" && "$(sed -n 2p <<<"$out")" == "SSH-OK" ]]; then BRAND_V443="ok"; else BRAND_V443="fail"; fi
    fi
    return 0
}

brand_edit_field() {   # <key> <label>   (readline, prefilled with the current value)
    local cur new
    cur="$(kv_get "$BRAND_DRAFT" "$1")"
    read -e -i "$cur" -rp "  › $2 : " new
    new="$(clean_line "$new")"
    if [[ -z "${new// /}" ]]; then warn "$2 cannot be empty - unchanged."; return 1; fi
    if (( ${#new} > 150 )); then err "Too long (max 150 characters)."; return 1; fi
    if [[ "$1" == "link" ]] && ! brand_valid_link "$new"; then err "The link must start with https:// , http:// or t.me/"; return 1; fi
    if kv_set "$BRAND_DRAFT" "$1" "$new"; then ok "$2 updated (not saved yet)."; else err "Could not update the draft."; return 1; fi
}

brand_edit() {
    brand_draft_init
    ui_page "CHANNEL BRANDING  ›  EDIT CHANNEL MESSAGE"
    brand_edit_field title "Title"
    brand_edit_field link "Link"
}

brand_colors() {
    local c
    brand_draft_init
    ui_page "CHANNEL BRANDING  ›  CHANGE COLORS"
    ui_opts "1:Title color" "2:Link color" "0:Back"
    ui_select c
    case "$c" in
        1|2) ui_page "CHANNEL BRANDING  ›  PICK A COLOR"
             if color_list_pick; then
                 if [[ "$c" == 1 ]]; then kv_set "$BRAND_DRAFT" title_color "$PICKED_COLOR"; else kv_set "$BRAND_DRAFT" link_color "$PICKED_COLOR"; fi
                 ok "Color set to $PICKED_COLOR (not saved yet)."; echo; brand_preview_frame "$BRAND_DRAFT"
             else warn "Invalid number - color unchanged."; fi
             pause ;;
    esac
}

brand_change_title() {
    brand_draft_init
    ui_page "CHANNEL BRANDING  ›  CHANGE TITLE"
    brand_edit_field title "Title"
    echo; brand_preview_frame "$BRAND_DRAFT"; pause
}

brand_change_link() {
    local nm
    brand_draft_init
    ui_page "CHANNEL BRANDING  ›  CHANGE LINK"
    if brand_edit_field link "Link"; then
        if confirm "Also make this the official channel default (used by new messages)?"; then
            read -e -i "$(channel_name)" -rp "  › Channel name : " nm; nm="$(clean_line "$nm")"
            [[ -n "${nm// /}" ]] || nm="$(channel_name)"
            if kv_set "$CHANNEL_CONF" name "$nm" && kv_set "$CHANNEL_CONF" link "$(kv_get "$BRAND_DRAFT" link)"; then ok "Official channel default saved."; else err "Could not save the default."; fi
        fi
    fi
    echo; brand_preview_frame "$BRAND_DRAFT"; pause
}

brand_save() {
    local t l k rc
    if [[ ! -f "$BRAND_DRAFT" ]]; then info "No unsaved changes. Use CREATE / EDIT / CHANGE first."; return 1; fi
    t="$(kv_get "$BRAND_DRAFT" title)"; l="$(kv_get "$BRAND_DRAFT" link)"
    [[ -n "$t" ]] || { err "The title is empty."; return 1; }
    brand_valid_link "$l" || { err "Invalid link."; return 1; }
    [[ -f "$BRAND_SET" ]] && cp -f "$BRAND_SET" "$BRAND_SET.prev"
    for k in title link title_color link_color enabled; do
        local dflt; case "$k" in title_color) dflt="RED" ;; link_color) dflt="GREEN" ;; enabled) dflt="0" ;; *) dflt="" ;; esac
        if ! kv_set "$BRAND_SET" "$k" "$(kv_get "$BRAND_DRAFT" "$k" "$(kv_get "$BRAND_SET" "$k" "$dflt")")"; then
            err "Could not write the settings file."
            [[ -f "$BRAND_SET.prev" ]] && cp -f "$BRAND_SET.prev" "$BRAND_SET"
            return 1
        fi
    done
    if [[ "$(kv_get "$BRAND_SET" title)" != "$t" || "$(kv_get "$BRAND_SET" link)" != "$l" ]]; then
        err "Verification of the saved settings failed."; return 1
    fi
    rm -f "$BRAND_DRAFT"
    brand_apply; rc=$?
    case "$rc" in
        0) if [[ "$(kv_get "$BRAND_SET" enabled 0)" == "1" ]]; then
               ok "Settings saved and ENABLED - verified on the server (port 80: 101 reply + SSH banner)."
               [[ "$BRAND_V443" == "fail" ]] && warn "Port 443 did not return the same reply (HAProxy path) - check SERVER TOOLS → self-test."
           else
               ok "Settings saved. Branding is OFF - use ENABLE / DISABLE to turn it on."
           fi ;;
        2) warn "Saved, but the server check FAILED, so branding was turned OFF automatically."
           info "Your SSH / SSL / V2ray connections were NOT touched. Server replied: ${BRAND_V80:-nothing}" ;;
        *) err "Saved, but it could not be applied. Branding stays OFF." ;;
    esac
    return 0
}

brand_review() {
    local c
    while true; do
        ui_page "CHANNEL BRANDING  ›  REVIEW"
        brand_preview_frame "$BRAND_DRAFT"; echo
        warn "NOT SAVED yet - choose 1 (SAVE SETTINGS) to keep it."
        ui_opts "1:SAVE SETTINGS" "2:EDIT MESSAGE" "3:CHANGE COLORS" "4:CANCEL"
        ui_select c
        case "$c" in
            1) brand_save; pause; return ;;
            2) brand_edit ;;
            3) brand_colors ;;
            4) if confirm "Discard the unsaved changes?"; then rm -f "$BRAND_DRAFT"; info "Cancelled."; pause; return; fi ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

brand_create() {
    mkdir -p "$BRAND_DIR"
    ui_page "CHANNEL BRANDING  ›  CREATE CHANNEL MESSAGE"
    info "Default message from the official channel settings:"
    rm -f "$BRAND_DRAFT"
    brand_defaults_into "$BRAND_DRAFT" || { err "Could not create the draft."; pause; return; }
    [[ -s "$BRAND_SET" ]] && kv_set "$BRAND_DRAFT" enabled "$(kv_get "$BRAND_SET" enabled 0)" >/dev/null
    echo; brand_preview_frame "$BRAND_DRAFT"; pause
    brand_review
}

brand_toggle() {
    ui_page "CHANNEL BRANDING  ›  ENABLE / DISABLE"
    [[ -s "$BRAND_SET" ]] || { warn "Nothing saved yet - create the message and SAVE it first."; pause; return; }
    if [[ "$(kv_get "$BRAND_SET" enabled 0)" == "1" ]]; then
        kv_set "$BRAND_SET" enabled 0 >/dev/null; brand_apply; ok "Branding DISABLED (settings kept; the bridge replies with the standard 101 line)."
    else
        info "Enabling changes only the TEXT of the '101' line of the SSH-WebSocket reply."
        info "It is verified through Nginx and switched OFF automatically if the check fails."
        if confirm "Enable CHANNEL BRANDING now?"; then
            kv_set "$BRAND_SET" enabled 1 >/dev/null
            brand_apply; local rc=$?
            case "$rc" in
                0) ok "Branding ENABLED and verified on the server (port 80)." ;;
                2) warn "The server check FAILED - branding was turned OFF again. Protocols are untouched (reply: ${BRAND_V80:-nothing})." ;;
                *) err "Could not enable branding (it stays OFF)." ;;
            esac
        fi
    fi
    pause
}

brand_delete() {
    ui_page "CHANNEL BRANDING  ›  DELETE MESSAGE"
    if [[ ! -e "$BRAND_SET" && ! -e "$BRAND_DRAFT" ]]; then warn "Nothing to delete."; pause; return; fi
    confirm "Delete the saved channel message and any draft?" || { info "Cancelled."; pause; return; }
    rm -f "$BRAND_SET" "$BRAND_SET.prev" "$BRAND_DRAFT" "$BRAND_REASON"
    ok "Channel message deleted (the bridge replies with the standard 101 line)."
    pause
}

brand_preview() {
    ui_page "CHANNEL BRANDING  ›  PREVIEW"
    if [[ -s "$BRAND_SET" ]]; then
        info "SAVED settings (state: $([[ "$(kv_get "$BRAND_SET" enabled 0)" == 1 ]] && echo ENABLED || echo DISABLED))"
        brand_preview_frame "$BRAND_SET"
    else warn "Nothing saved yet."; fi
    if [[ -f "$BRAND_DRAFT" ]]; then echo; info "UNSAVED draft:"; brand_preview_frame "$BRAND_DRAFT"; fi
    if [[ -s "$BRAND_SET" ]]; then
        echo; info "Exact status line the server sends:"
        ui_top; ui_rowr "HTTP/1.1 101 $(brand_reason_from "$BRAND_SET")"; ui_bot
    fi
    echo
    if [[ -f "$BRAND_REASON" ]]; then
        if brand_verify "$(cat "$BRAND_REASON")"; then ok "Server check: delivered on port 80 and SSH still answers."
        else err "Server check FAILED - run:  menu --branding off"; fi
    fi
    warn "Display inside the HTTP Custom LOG is confirmed only when YOU connect and see it there."
    pause
}

brand_menu() {
    local c
    mkdir -p "$BRAND_DIR"
    while true; do
        ui_page "CHANNEL BRANDING"
        ui_top
        ui_row "${Y}Saved  ${N}: $([[ -s "$BRAND_SET" ]] && echo "${G}yes${N}" || echo "${Y}no${N}")"
        ui_row "${Y}State  ${N}: $([[ "$(kv_get "$BRAND_SET" enabled 0)" == 1 && -f "$BRAND_REASON" ]] && echo "${G}ENABLED${N}" || echo "${Y}disabled${N}")"
        ui_row "${Y}Draft  ${N}: $([[ -f "$BRAND_DRAFT" ]] && echo "${Y}unsaved changes${N}" || echo none)"
        ui_bot; echo
        ui_opts "1:CREATE CHANNEL MESSAGE" "2:EDIT CHANNEL MESSAGE" "3:CHANGE TITLE" "4:CHANGE LINK" "5:CHANGE COLORS" "6:PREVIEW MESSAGE" "7:SAVE SETTINGS" "8:ENABLE / DISABLE" "9:DELETE MESSAGE" "10:BACK"
        ui_select c
        case "$c" in
            1) brand_create ;;
            2) brand_edit && brand_review ;;
            3) brand_change_title ;;
            4) brand_change_link ;;
            5) brand_colors ;;
            6) brand_preview ;;
            7) ui_page "CHANNEL BRANDING  ›  SAVE SETTINGS"; brand_save; pause ;;
            8) brand_toggle ;;
            9) brand_delete ;;
            10|0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

selftest_brand() {
    [[ -f "$BRAND_REASON" ]] || return 0
    if brand_verify "$(cat "$BRAND_REASON")"; then echo -e "  ${G}[OK]${N}   channel branding delivered on port 80 (101 reply + SSH banner)"
    else echo -e "  ${R}[FAIL]${N} channel branding NOT delivered - run:  menu --branding off"; bad=$((bad+1)); fi
}

# ---------------------------------------------------------------- SERVER MESSAGE : independent text / link colors
msg_saved_link_color() { local c; c="$(cat "$MSG_DIR/link_color" 2>/dev/null)"; echo "${c:-DEFAULT}"; }
msg_draft_link_color() { local c; c="$(cat "$MSG_DIR/draft_link_color" 2>/dev/null)"; echo "${c:-DEFAULT}"; }
msg_is_link()          { [[ "$1" == *"://"* || "$1" == t.me/* || "$1" == *" t.me/"* ]]; }
msg_default_text()     { printf 'WELCOME TO %s\n\nTelegram:\n%s\n\nEnjoy Your Connection!\n' "$(channel_name)" "$(channel_link)"; }

msg_paint() {   # msg_paint <text-color> <link-color> <file>
    local line code
    while IFS= read -r line || [[ -n "$line" ]]; do
        if msg_is_link "$line"; then code="$(color_ansi "$2")"; else code="$(color_ansi "$1")"; fi
        printf "  ${Y}│${N} \033[%sm%s\033[0m\n" "$code" "$line"
    done < "$3"
}

msg_render() {  # saved raw text + colors -> the file sshd sends (HTML <font> only for colored lines)
    local th lh h line out="" raw="$MSG_DIR/ssh_raw.txt"
    th="$(color_html "$(msg_saved_color)")"; lh="$(color_html "$(msg_saved_link_color)")"
    if [[ -z "$th" && -z "$lh" ]]; then cp "$raw" "$MSG_DIR/ssh_default.txt"
    else
        while IFS= read -r line || [[ -n "$line" ]]; do
            if msg_is_link "$line"; then h="$lh"; else h="$th"; fi
            if [[ -n "$h" ]]; then out+="<font color=\"${h}\">${line}</font><br>"$'\n'; else out+="${line}<br>"$'\n'; fi
        done < "$raw"
        printf '%s' "$out" > "$MSG_DIR/ssh_default.txt"
    fi
    chmod 644 "$MSG_DIR/ssh_default.txt"
}

msg_draft_init() {
    mkdir -p "$MSG_DIR"
    [[ -f "$MSG_DIR/draft.txt" ]] && return 0
    if [[ -s "$MSG_DIR/ssh_raw.txt" ]]; then
        cp "$MSG_DIR/ssh_raw.txt" "$MSG_DIR/draft.txt"; msg_saved_color > "$MSG_DIR/draft_color"; msg_saved_link_color > "$MSG_DIR/draft_link_color"
    else
        : > "$MSG_DIR/draft.txt"; echo DEFAULT > "$MSG_DIR/draft_color"; echo GREEN > "$MSG_DIR/draft_link_color"
    fi
}

msg_draft_preview() {
    local tc lc; tc="$(msg_draft_color)"; lc="$(msg_draft_link_color)"
    ui_top; ui_row "${W}PREVIEW${N}   text: ${W}${tc}${N}   link: ${W}${lc}${N}"; ui_sep
    if [[ -s "$MSG_DIR/draft.txt" ]]; then msg_paint "$tc" "$lc" "$MSG_DIR/draft.txt"; else ui_row "${Y}(empty)${N}"; fi
    ui_bot
}

msg_save() {
    if [[ ! -s "$MSG_DIR/draft.txt" ]]; then
        if [[ -f "$MSG_DIR/draft.txt" ]]; then err "The message is empty - nothing to save."; else info "No unsaved changes. Use CREATE NEW MESSAGE first."; fi
        return 1
    fi
    cp "$MSG_DIR/draft.txt" "$MSG_DIR/ssh_raw.txt" && cmp -s "$MSG_DIR/draft.txt" "$MSG_DIR/ssh_raw.txt" || { err "Could not write the message to disk."; return 1; }
    msg_draft_color > "$MSG_DIR/color"; msg_draft_link_color > "$MSG_DIR/link_color"
    msg_render
    [[ -s "$MSG_DIR/ssh_default.txt" ]] || { err "Could not build the message file."; return 1; }
    if [[ ! -f "$MSG_DIR/state_init" ]]; then
        touch "$MSG_DIR/state_init"
        if confirm "Enable it now? (adds a 'Banner' line to the SSH config, checked with sshd -t)"; then touch "$MSG_DIR/global_on"; fi
    fi
    rm -f "$MSG_DIR/draft.txt" "$MSG_DIR/draft_color" "$MSG_DIR/draft_link_color"
    if msg_apply_banner; then
        ok "Message saved  (text: $(msg_saved_color), link: $(msg_saved_link_color), state: $([[ -f "$MSG_DIR/global_on" ]] && echo ENABLED || echo DISABLED))"
    else
        err "Saved to disk but the SSH server rejected the configuration (it was removed - SSH is unchanged)."; return 1
    fi
}

msg_colors_pick() {
    local c
    ui_page "SERVER MESSAGE  ›  CHANGE COLORS"
    ui_opts "1:Text / title color" "2:Link color" "0:Back"
    ui_select c
    case "$c" in
        1|2) ui_page "SERVER MESSAGE  ›  PICK A COLOR"
             if color_list_pick; then
                 msg_draft_init
                 if [[ "$c" == 1 ]]; then echo "$PICKED_COLOR" > "$MSG_DIR/draft_color"; else echo "$PICKED_COLOR" > "$MSG_DIR/draft_link_color"; fi
                 ok "Color set to $PICKED_COLOR (not saved yet)."
             else warn "Invalid number - color unchanged."; fi ;;
        *) return ;;
    esac
}

msg_create_new() {
    local c
    mkdir -p "$MSG_DIR"
    ui_page "SERVER MESSAGE  ›  CREATE NEW MESSAGE"
    ui_opts "1:Write / paste my own message" "2:Use the default message" "0:Back"
    ui_select c
    case "$c" in
        1) info "Type or paste your message (Arabic, English, links, symbols, emoji)."
           read_multiline ;;
        2) REPLY_TEXT="$(msg_default_text)"$'\n' ;;
        *) return ;;
    esac
    if [[ -z "${REPLY_TEXT//[[:space:]]/}" ]]; then warn "Empty message - nothing created."; pause; return; fi
    printf '%s' "$REPLY_TEXT" > "$MSG_DIR/draft.txt"
    msg_saved_color > "$MSG_DIR/draft_color"
    if [[ -s "$MSG_DIR/ssh_raw.txt" ]]; then msg_saved_link_color > "$MSG_DIR/draft_link_color"; else echo GREEN > "$MSG_DIR/draft_link_color"; fi
    msg_review
}

msg_preview() {
    ui_page "SERVER MESSAGE  ›  PREVIEW"
    info "SAVED message (state: $([[ -f "$MSG_DIR/global_on" ]] && echo ENABLED || echo DISABLED))"
    if [[ -s "$MSG_DIR/ssh_raw.txt" ]]; then
        ui_top; ui_row "${W}text: $(msg_saved_color)   link: $(msg_saved_link_color)${N}"; ui_sep
        msg_paint "$(msg_saved_color)" "$(msg_saved_link_color)" "$MSG_DIR/ssh_raw.txt"; ui_bot
    else warn "No saved message yet."; fi
    if [[ -s "$MSG_DIR/draft.txt" ]]; then echo; info "UNSAVED draft:"; msg_draft_preview; fi
    if [[ -s "$MSG_DIR/ssh_default.txt" ]]; then
        echo; info "Exact text sent by sshd (HTML tags are rendered by HTTP Custom):"
        ui_top; sed 's/^/  │ /' "$MSG_DIR/ssh_default.txt"; ui_bot
    fi
    echo
    if [[ -s "$MSG_DIR/ssh_raw.txt" ]] && confirm "Test now against the local SSH server?"; then msg_test; return; fi
    pause
}

msg_delete() {
    ui_page "SERVER MESSAGE  ›  DELETE MESSAGE"
    if [[ ! -s "$MSG_DIR/ssh_raw.txt" && ! -s "$MSG_DIR/draft.txt" ]]; then warn "Nothing to delete."; pause; return; fi
    confirm "Delete the saved message and any draft?" || { info "Cancelled."; pause; return; }
    rm -f "$MSG_DIR/ssh_raw.txt" "$MSG_DIR/color" "$MSG_DIR/link_color" "$MSG_DIR/ssh_default.txt" "$MSG_DIR/global_on" \
          "$MSG_DIR/draft.txt" "$MSG_DIR/draft_color" "$MSG_DIR/draft_link_color"
    msg_apply_banner && ok "Message deleted."
    pause
}

msg_menu() {
    local c
    mkdir -p "$MSG_DIR"
    while true; do
        ui_page "SERVER MESSAGE"
        ui_top
        ui_row "${Y}Saved  ${N}: $([[ -s "$MSG_DIR/ssh_raw.txt" ]] && echo "${G}yes${N} (text $(msg_saved_color), link $(msg_saved_link_color))" || echo "${Y}no${N}")"
        ui_row "${Y}State  ${N}: $([[ -f "$MSG_DIR/global_on" && -s "$MSG_DIR/ssh_raw.txt" ]] && echo "${G}ENABLED${N}" || echo "${Y}disabled${N}")"
        ui_row "${Y}Draft  ${N}: $([[ -s "$MSG_DIR/draft.txt" ]] && echo "${Y}unsaved changes${N}" || echo "none")"
        ui_bot; echo
        ui_opts "1:CREATE NEW MESSAGE" "2:EDIT MESSAGE" "3:CHANGE COLORS" "4:PREVIEW MESSAGE" "5:SAVE MESSAGE" "6:DELETE MESSAGE" "7:ENABLE / DISABLE" "8:BACK"
        ui_select c
        case "$c" in
            1) msg_create_new ;;
            2) msg_edit_entry ;;
            3) msg_colors_entry ;;
            4) msg_preview ;;
            5) msg_save; pause ;;
            6) msg_delete ;;
            7) msg_toggle ;;
            8|0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ---------------------------------------------------------------- EYAD TECH menu (CHANNEL BRANDING lives here, option 6 only)
eyad_menu() {
    local c
    while true; do
        ui_page "EYAD TECH  ${SCRIPT_VERSION}"
        ui_opts "1:SSH" "2:VMESS" "3:VLESS" "4:TROJAN" "5:SHADOWSOCKS" "6:DOMAIN & SSL" "7:SYSTEM MONITOR" "8:SECURITY" "9:BACKUP & RESTORE" "10:FIREWALL" "11:LOGS" "12:SERVER TOOLS" "13:SERVER MESSAGE" "14:CHANNEL BRANDING" "15:BACK TO MAIN MENU"
        info "0 also returns to the main menu."
        ui_select c
        case "$c" in
            1) ssh_menu ;;
            2) xray_menu vmess  "VMess" ;;
            3) xray_menu vless  "VLESS" ;;
            4) xray_menu trojan "Trojan" ;;
            5) xray_menu ss     "Shadowsocks" ;;
            6) domain_menu ;;
            7) monitor_menu ;;
            8) security_menu ;;
            9) backup_menu ;;
            10) firewall_menu ;;
            11) logs_menu ;;
            12) tools_menu ;;
            13) msg_menu ;;
            14) brand_menu ;;
            15|0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

main "$@"
