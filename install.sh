cat << 'EOF' > install.sh
#!/bin/bash
# ============================================================================
#  EYAD TECH - VPN Manager (SSH / VLESS / VMess / Trojan)
#  Version: 2.1 (Unified UI + SSH Strings + Server Message)
# ============================================================================

# Colors
R='\033[1;31m'; G='\033[1;32m'; Y='\033[1;33m'; B='\033[1;34m'
M='\033[1;35m'; C='\033[1;36m'; W='\033[1;37m'; N='\033[0m'

APP_DIR="/etc/eyadtech"
DOMAIN_FILE="/etc/eyadtech_domain"
XRAY_CONF="/usr/local/etc/xray/config.json"
MSG_FILE="$APP_DIR/server_message.txt"
MSG_COLOR_FILE="$APP_DIR/server_message.color"
MSG_DISABLED="$APP_DIR/.msg_disabled"

# Helpers
pause() { echo; read -rp "$(echo -e "${Y}Press Enter to continue...${N}")" _; }
ok() { echo -e "${G}[OK]${N} $*"; }
err() { echo -e "${R}[X]${N} $*"; }
info() { echo -e "${C}[*]${N} $*"; }
warn() { echo -e "${Y}[!]${N} $*"; }

get_ip() { curl -s4 --max-time 6 ifconfig.me || echo "Unknown"; }
get_domain() { [[ -s "$DOMAIN_FILE" ]] && tr -d '[:space:]' < "$DOMAIN_FILE"; }
get_host() { local d; d="$(get_domain)"; [[ -n "$d" ]] && echo "$d" || get_ip; }

# UI
draw_header() {
    clear
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    echo -e "${G}            .:::::.  EYAD TECH  .:::::.${N}"
    echo -e "${Y}  ──────────────────────────────────────────────${N}"
    local dom; dom="$(get_domain)"; [[ -z "$dom" ]] && dom="Not Set"
    echo -e "  ${R}IP${N}: ${G}$(get_ip)${N}   ${R}DOMAIN${N}: ${G}${dom}${N}"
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

# Installation
install_deps() {
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y >/dev/null 2>&1
    apt-get install -y nginx curl jq socat certbot python3-certbot-nginx dnsutils ufw openssl >/dev/null 2>&1
    bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install >/dev/null 2>&1
    systemctl enable xray && systemctl start xray
    ufw allow 22/tcp >/dev/null 2>&1; ufw allow 80/tcp >/dev/null 2>&1; ufw allow 443/tcp >/dev/null 2>&1; ufw --force enable >/dev/null 2>&1
}

setup_ssh_ws() {
    cat > /usr/local/bin/eyad-ws-ssh.py <<'PYEOF'
import asyncio
LISTEN = ("127.0.0.1", 10005)
SSH = ("127.0.0.1", 22)
RESP = b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n"
async def pipe(r, w):
    try:
        while True:
            d = await r.read(65536)
            if not d: break
            w.write(d); await w.drain()
    except: pass
async def handle(cr, cw):
    try:
        buf = b""
        while b"\r\n\r\n" not in buf:
            d = await asyncio.wait_for(cr.read(65536), 30)
            if not d: cw.close(); return
            buf += d
        rest = buf.split(b"\r\n\r\n", 1)[1]
        sr, sw = await asyncio.open_connection(*SSH)
        cw.write(RESP); await cw.drain()
        if rest: sw.write(rest); await sw.drain()
        await asyncio.gather(pipe(cr, sw), pipe(sr, cw))
    except: pass
async def main():
    srv = await asyncio.start_server(handle, *LISTEN)
    async with srv: await srv.serve_forever()
asyncio.run(main())
PYEOF
    chmod +x /usr/local/bin/eyad-ws-ssh.py
    cat > /etc/systemd/system/eyad-ws-ssh.service <<EOF
[Unit]
Description=EYAD SSH WS Bridge
[Service]
ExecStart=/usr/bin/python3 /usr/local/bin/eyad-ws-ssh.py
Restart=always
[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable eyad-ws-ssh && systemctl restart eyad-ws-ssh
}

# Server Message System
msg_create() {
    draw_submenu_header "CREATE NEW MESSAGE"
    echo -e "  ${Y}Type the message. Finish with a line containing only: END${N}"
    local line
    MSG_TEMP=""
    while IFS= read -r line; do
        [[ "$line" == "END" ]] && break
        MSG_TEMP+="$line"$'\n'
    done
    msg_confirm
}

msg_confirm() {
    clear
    draw_submenu_header "MESSAGE CONFIRMATION"
    echo -e "  ${W}Preview:${N}"
    echo -e "${MSG_COLOR:-${N}}${MSG_TEMP:-$MSG_TEXT}${N}"
    echo
    echo -e "  ${G}1)${N} SAVE MESSAGE"
    echo -e "  ${G}2)${N} CHANGE COLORS"
    echo -e "  ${G}3)${N} EDIT MESSAGE"
    echo -e "  ${R}4)${N} CANCEL"
    echo
    read -rp "  Select: " c
    case "$c" in
        1) msg_save ;;
        2) msg_colors ;;
        3) msg_edit ;;
        4) return ;;
    esac
}

msg_colors() {
    draw_submenu_header "CHANGE COLORS"
    echo -e " 1) RED       2) GREEN     3) YELLOW    4) BLUE      5) MAGENTA"
    echo -e " 6) CYAN      7) WHITE     8) BRIGHT RED 9) BRIGHT GREEN 10) BRIGHT BLUE"
    echo -e "11) BRIGHT MAGENTA 12) BRIGHT CYAN 13) BRIGHT WHITE 14) DEFAULT"
    echo
    read -rp "  Select color: " c
    case "$c" in
        1) MSG_COLOR="${R}";; 2) MSG_COLOR="${G}";; 3) MSG_COLOR="${Y}";; 4) MSG_COLOR="${B}";; 5) MSG_COLOR="${M}";;
        6) MSG_COLOR="${C}";; 7) MSG_COLOR="${W}";; 8) MSG_COLOR="\033[1;91m";; 9) MSG_COLOR="\033[1;92m";;
        10) MSG_COLOR="\033[1;94m";; 11) MSG_COLOR="\033[1;95m";; 12) MSG_COLOR="\033[1;96m";; 13) MSG_COLOR="\033[1;97m";;
        14) MSG_COLOR="${N}";; *) warn "Invalid"; return ;;
    esac
    msg_confirm
}

msg_edit() {
    draw_submenu_header "EDIT MESSAGE"
    echo -e "  ${Y}Current:${N}"
    echo -e "${MSG_COLOR:-${N}}${MSG_TEMP:-$MSG_TEXT}${N}"
    echo
    echo -e "  ${Y}Type the new message. Finish with END${N}"
    local line
    MSG_TEMP=""
    while IFS= read -r line; do
        [[ "$line" == "END" ]] && break
        MSG_TEMP+="$line"$'\n'
    done
    msg_confirm
}

msg_preview() {
    draw_submenu_header "PREVIEW MESSAGE"
    if [[ -f "$MSG_FILE" ]]; then
        local col; col="$(cat "$MSG_COLOR_FILE" 2>/dev/null || echo "${N}")"
        echo -e "${col}$(cat "$MSG_FILE")${N}"
    else
        warn "No message saved yet."
    fi
    pause
}

msg_save() {
    local text="${MSG_TEMP:-$MSG_TEXT}"
    local col="${MSG_COLOR:-${N}}"
    if [[ -z "$text" ]]; then err "Message is empty."; pause; return; fi
    mkdir -p "$APP_DIR"
    echo "$text" > "$MSG_FILE"
    echo "$col" > "$MSG_COLOR_FILE"
    MSG_TEXT="$text"
    ok "Message Saved Successfully!"
    pause
}

msg_delete() {
    draw_submenu_header "DELETE MESSAGE"
    echo -n "  Are you sure? [y/N]: "; read -r ans
    [[ "${ans,,}" == "y" ]] || { pause; return; }
    rm -f "$MSG_FILE" "$MSG_COLOR_FILE"
    MSG_TEXT=""
    ok "Message Deleted."
    pause
}

msg_toggle() {
    draw_submenu_header "ENABLE / DISABLE MESSAGE"
    if [[ -f "$MSG_FILE" ]]; then
        if [[ -f "$MSG_DISABLED" ]]; then
            rm -f "$MSG_DISABLED"; ok "Message ENABLED."
        else
            touch "$MSG_DISABLED"; ok "Message DISABLED."
        fi
    else
        warn "No message to toggle."
    fi
    pause
}

message_menu() {
    while true; do
        draw_submenu_header "SERVER MESSAGE"
        local status="DISABLED"
        [[ -f "$MSG_FILE" && ! -f "$MSG_DISABLED" ]] && status="ENABLED"
        echo -e "  ${Y}Status:${N} ${status}"
        echo
        echo -e "  ${G}1)${N} CREATE NEW MESSAGE"
        echo -e "  ${G}2)${N} EDIT MESSAGE"
        echo -e "  ${G}3)${N} CHANGE COLORS"
        echo -e "  ${G}4)${N} PREVIEW MESSAGE"
        echo -e "  ${G}5)${N} SAVE MESSAGE"
        echo -e "  ${G}6)${N} DELETE MESSAGE"
        echo -e "  ${G}7)${N} ENABLE / DISABLE"
        echo -e "  ${R}0)${N} BACK"
        echo
        read -rp "  Select: " c
        case "$c" in
            1) msg_create ;;
            2) msg_edit ;;
            3) msg_colors ;;
            4) msg_preview ;;
            5) msg_save ;;
            6) msg_delete ;;
            7) msg_toggle ;;
            0) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# SSH Manager
ssh_menu() {
    while true; do
        draw_submenu_header "SSH MANAGER"
        echo -e "  ${G}1)${N} Create SSH User"
        echo -e "  ${G}2)${N} List Users"
        echo -e "  ${G}3)${N} Delete User"
        echo -e "  ${R}0)${N} Back"
        echo
        read -rp "  Select: " c
        case "$c" in
            1) 
                draw_submenu_header "CREATE SSH USER"
                read -rp "  Username: " u
                read -rp "  Password (empty = random): " p
                [[ -z "$p" ]] && p="$(tr -d '-' < /proc/sys/kernel/random/uuid | cut -c1-10)"
                useradd -M -s /bin/false "$u"
                echo "$u:$p" | chpasswd
                chage -E "$(date -d "+30 days" +%F)" "$u"
                local dom; dom="$(get_host)"
                echo; ok "SSH User Created"
                echo -e "  ${Y}Username:${N} $u"
                echo -e "  ${Y}Password:${N} $p"
                echo -e "\n  ${W}Connection Settings:${N}"
                echo -e "  ${G}SSH WS :${N} ${dom}:80@${u}:${p}"
                echo -e "  ${G}SSL    :${N} ${dom}:443@${u}:${p}"
                echo -e "  ${G}UDP    :${N} ${dom}:1-65535@${u}:${p}"
                echo -e "\n  ${Y}Payload:${N} GET / HTTP/1.1[crlf]Host: ${dom}[crlf]Upgrade: websocket[crlf][crlf]"
                if [[ -f "$MSG_FILE" && ! -f "$MSG_DISABLED" ]]; then
                    local mcol; mcol="$(cat "$MSG_COLOR_FILE" 2>/dev/null || echo "${N}")"
                    echo -e "\n${mcol}--- SERVER MESSAGE ---${N}"
                    echo -e "${mcol}$(cat "$MSG_FILE")${N}"
                    echo -e "${mcol}----------------------${N}"
                fi
                pause ;;
            2) draw_submenu_header "SSH USERS"; awk -F: '$3>=1000 && $1!="nobody"{print "  "$1}' /etc/passwd; pause ;;
            3) read -rp "  Username to delete: " u; userdel -f "$u" 2>/dev/null; ok "Deleted."; pause ;;
            0) return ;;
        esac
    done
}

# Main Menu
main_menu() {
    while true; do
        draw_header
        echo -e "  ${Y}1)${N} SSH MANAGER"
        echo -e "  ${Y}2)${N} VLESS MANAGER"
        echo -e "  ${Y}3)${N} SERVER MESSAGE"
        echo -e "  ${Y}4)${N} DOMAIN SETUP"
        echo -e "  ${R}0)${N} EXIT"
        echo
        read -rp "  Select: " c
        case "$c" in
            1) ssh_menu ;;
            2) draw_submenu_header "VLESS MANAGER"; echo "VLESS coming soon"; pause ;;
            3) message_menu ;;
            4) draw_submenu_header "DOMAIN SETUP"; read -rp "  Domain: " d; echo "$d" > "$DOMAIN_FILE"; ok "Domain saved."; pause ;;
            0) exit 0 ;;
        esac
    done
}

# Start
if [[ $EUID -ne 0 ]]; then echo "Run as root!"; exit 1; fi
mkdir -p "$APP_DIR"
if [[ ! -f "$APP_DIR/.installed" ]]; then
    install_deps
    setup_ssh_ws
    touch "$APP_DIR/.installed"
fi
main_menu
EOF
