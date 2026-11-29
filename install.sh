#!/bin/bash
# ============================================================================
#  EYAD TECH - Premium VPN Manager (v2.1)
# ============================================================================

R='\033[1;31m'; G='\033[1;32m'; Y='\033[1;33m'; B='\033[1;34m'
M='\033[1;35m'; C='\033[1;36m'; W='\033[1;37m'; N='\033[0m'

APP_DIR="/etc/eyadtech"
DOMAIN_FILE="/etc/eyadtech_domain"
XRAY_CONF="/usr/local/etc/xray/config.json"
MSG_FILE="$APP_DIR/server_message.txt"
MSG_COLOR_FILE="$APP_DIR/server_message.color"
MSG_DISABLED="$APP_DIR/.msg_disabled"

# --- Helpers ---
pause() { echo; read -rp "$(echo -e "${Y}Press Enter to continue...${N}")" _; }
ok() { echo -e "${G}[OK]${N} $*"; }
err() { echo -e "${R}[X]${N} $*"; }
info() { echo -e "${C}[*]${N} $*"; }
warn() { echo -e "${Y}[!]${N} $*"; }
get_ip() { curl -s4 --max-time 6 ifconfig.me || echo "Unknown"; }
get_domain() { [[ -s "$DOMAIN_FILE" ]] && tr -d '[:space:]' < "$DOMAIN_FILE"; }
get_host() { local d; d="$(get_domain)"; [[ -n "$d" ]] && echo "$d" || get_ip; }

# --- UI ---
draw_header() {
    clear
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo -e "${G}            .:::::.  EYAD TECH  .:::::.${N}"
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    local dom; dom="$(get_domain)"; [[ -z "$dom" ]] && dom="Not Set"
    echo -e "  ${R}IP${N}: ${G}$(get_ip)${N}   ${R}DOMAIN${N}: ${G}${dom}${N}"
    echo -e "  ${R}RAM${N}: ${G}$(free -m | awk '/^Mem:/{print $3" MB / "$2" MB"}')${N}"
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
}

draw_submenu_header() {
    local title="$1"
    clear
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo -e "${G}            .:::::.  EYAD TECH  .:::::.${N}"
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo -e "  ${W}>> ${M}${title}${N}"
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo
}

# --- Core Installer ---
install_core() {
    draw_submenu_header "INSTALLATION"
    info "Updating system & installing packages..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y >/dev/null 2>&1
    apt-get install -y nginx curl jq socat certbot python3-certbot-nginx dnsutils ufw python3 >/dev/null 2>&1
    
    info "Installing Xray..."
    bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install >/dev/null 2>&1
    
    read -rp "  Enter your domain (e.g. vpn.eyadtech.com): " DOMAIN
    echo "$DOMAIN" > "$DOMAIN_FILE"
    
    info "Requesting SSL Certificate..."
    systemctl stop nginx
    certbot certonly --standalone -d "$DOMAIN" --non-interactive --agree-tos --register-unsafely-without-email >/dev/null 2>&1
    
    info "Configuring Nginx & Xray..."
    cat > /etc/nginx/sites-available/eyadtech <<NGINX
server {
    listen 80;
    server_name $DOMAIN;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $DOMAIN;
    ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;
    location /vless { proxy_pass http://127.0.0.1:10001; proxy_http_version 1.1; proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_set_header Host \$host; }
    location /vmess { proxy_pass http://127.0.0.1:10002; proxy_http_version 1.1; proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_set_header Host \$host; }
    location / { return 200 "EYAD TECH"; }
}
NGINX
    ln -sf /etc/nginx/sites-available/eyadtech /etc/nginx/sites-enabled/
    rm -f /etc/nginx/sites-enabled/default
    systemctl restart nginx
    
    mkdir -p "$(dirname "$XRAY_CONF")"
    cat > "$XRAY_CONF" <<XRAY
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    { "port": 10001, "protocol": "vless", "settings": { "clients": [], "decryption": "none" }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/vless" } } },
    { "port": 10002, "protocol": "vmess", "settings": { "clients": [] }, "streamSettings": { "network": "ws", "wsSettings": { "path": "/vmess" } } }
  ],
  "outbounds": [{ "protocol": "freedom" }]
}
XRAY
    systemctl restart xray
    ufw allow 22/tcp >/dev/null 2>&1; ufw allow 80/tcp >/dev/null 2>&1; ufw allow 443/tcp >/dev/null 2>&1; ufw --force enable >/dev/null 2>&1
    touch "$APP_DIR/.installed"
    ok "Installation Complete!"
    pause
}

# --- Server Message System ---
msg_create() {
    draw_submenu_header "CREATE NEW MESSAGE"
    echo -e "  ${Y}Type the message. Finish with a line containing only: END${N}"
    local line; MSG_TEMP=""
    while IFS= read -r line; do [[ "$line" == "END" ]] && break; MSG_TEMP+="$line"$'\n'; done
    msg_confirm
}

msg_confirm() {
    draw_submenu_header "MESSAGE CONFIRMATION"
    echo -e "  ${W}Preview:${N}"
    echo -e "${MSG_COLOR:-${N}}${MSG_TEMP:-$MSG_TEXT}${N}\n"
    echo -e "  ${G}1)${N} SAVE MESSAGE"
    echo -e "  ${G}2)${N} CHANGE COLORS"
    echo -e "  ${R}4)${N} CANCEL"
    read -rp "  Select: " c
    case "$c" in 1) msg_save ;; 2) msg_colors ;; 4) return ;; esac
}

msg_colors() {
    draw_submenu_header "CHANGE COLORS"
    echo -e " 1) RED  2) GREEN  3) YELLOW  4) BLUE  5) MAGENTA  6) CYAN  7) WHITE  8) DEFAULT"
    read -rp "  Select: " c
    case "$c" in 1) MSG_COLOR="${R}";; 2) MSG_COLOR="${G}";; 3) MSG_COLOR="${Y}";; 4) MSG_COLOR="${B}";; 5) MSG_COLOR="${M}";; 6) MSG_COLOR="${C}";; 7) MSG_COLOR="${W}";; 8) MSG_COLOR="${N}";; esac
    msg_confirm
}

msg_save() {
    local text="${MSG_TEMP:-$MSG_TEXT}"; local col="${MSG_COLOR:-${N}}"
    mkdir -p "$APP_DIR"; echo "$text" > "$MSG_FILE"; echo "$col" > "$MSG_COLOR_FILE"
    ok "Message Saved."; pause
}

msg_toggle() {
    if [[ -f "$MSG_DISABLED" ]]; then rm -f "$MSG_DISABLED"; ok "Enabled."; else touch "$MSG_DISABLED"; ok "Disabled."; fi
    pause
}

message_menu() {
    while true; do
        draw_submenu_header "SERVER MESSAGE"
        [[ -f "$MSG_DISABLED" ]] && echo -e "  ${R}Status: DISABLED${N}\n" || echo -e "  ${G}Status: ENABLED${N}\n"
        echo -e "  ${G}1)${N} CREATE / EDIT MESSAGE"
        echo -e "  ${G}2)${N} ENABLE / DISABLE"
        echo -e "  ${R}0)${N} BACK"
        read -rp "  Select: " c
        case "$c" in 1) msg_create ;; 2) msg_toggle ;; 0) return ;; esac
    done
}

# --- SSH Manager ---
ssh_menu() {
    while true; do
        draw_submenu_header "SSH MANAGER"
        echo -e "  ${G}1)${N} Create SSH User"
        echo -e "  ${R}0)${N} Back"
        read -rp "  Select: " c
        case "$c" in
            1) 
                read -rp "  Username: " u
                read -rp "  Password: " p
                useradd -M -s /bin/false "$u"
                echo "$u:$p" | chpasswd
                chage -E "$(date -d "+30 days" +%F)" "$u"
                local dom; dom="$(get_host)"
                echo; ok "SSH User Created"
                echo -e "  ${G}SSH WS :${N} ${dom}:80@${u}:${p}"
                echo -e "  ${G}SSL    :${N} ${dom}:443@${u}:${p}"
                echo -e "  ${G}UDP    :${N} ${dom}:1-65535@${u}:${p}"
                if [[ -f "$MSG_FILE" && ! -f "$MSG_DISABLED" ]]; then
                    local mcol; mcol="$(cat "$MSG_COLOR_FILE" 2>/dev/null || echo "${N}")"
                    echo -e "\n${mcol}--- SERVER MESSAGE ---${N}"
                    echo -e "${mcol}$(cat "$MSG_FILE")${N}"
                fi
                pause ;;
            0) return ;;
        esac
    done
}

# --- VLESS Manager ---
vless_menu() {
    while true; do
        draw_submenu_header "VLESS MANAGER"
        echo -e "  ${G}1)${N} Create VLESS User"
        echo -e "  ${R}0)${N} Back"
        read -rp "  Select: " c
        case "$c" in
            1) 
                read -rp "  Username: " u
                UUID=$(cat /proc/sys/kernel/random/uuid)
                jq --arg uuid "$UUID" --arg email "$u" '.inbounds[0].settings.clients += [{"id": $uuid, "email": $email}]' "$XRAY_CONF" > /tmp/xray.json && mv /tmp/xray.json "$XRAY_CONF"
                systemctl restart xray
                local dom; dom="$(get_host)"
                ok "VLESS User Created"
                echo -e "  ${G}Link:${N} vless://$UUID@$dom:443?encryption=none&security=tls&sni=$dom&type=ws&host=$dom&path=%2Fvless#$u"
                pause ;;
            0) return ;;
        esac
    done
}

# --- Main Menu ---
main_menu() {
    if [[ ! -f "$APP_DIR/.installed" ]]; then install_core; fi
    while true; do
        draw_header
        echo -e "  ${Y}1)${N} SSH MANAGER"
        echo -e "  ${Y}2)${N} VLESS MANAGER"
        echo -e "  ${Y}3)${N} SERVER MESSAGE"
        echo -e "  ${Y}4)${N} REINSTALL / CONFIG"
        echo -e "  ${R}0)${N} EXIT"
        read -rp "  Select: " c
        case "$c" in
            1) ssh_menu ;;
            2) vless_menu ;;
            3) message_menu ;;
            4) install_core ;;
            0) exit 0 ;;
        esac
    done
}

# Start
if [[ $EUID -ne 0 ]]; then echo "Run as root!"; exit 1; fi
mkdir -p "$APP_DIR"
main_menu
