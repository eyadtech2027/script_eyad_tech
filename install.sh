#!/bin/bash
# ============================================================================
#  EYAD TECH - VPN Manager (SSH / VLESS / VMess / Trojan / Shadowsocks / UDP Custom / SlowDNS / OpenVPN XOR)
#  Supported: Ubuntu 24.04 / 26.04 LTS, Debian 12 / 13 (older 20.04+ / Debian 10+ kept)
#  Usage    : bash <(curl -sL https://raw.githubusercontent.com/eyadtech2027/script_eyad_tech/main/install.sh)
#  After install, type:  menu
# ============================================================================

SCRIPT_URL="https://raw.githubusercontent.com/eyadtech2027/script_eyad_tech/main/install.sh"
SCRIPT_VERSION="v4.2"
SCRIPT_BUILD="vFinal-Pro-CF-xray4"
BUILD_STAMP="${SCRIPT_BUILD}-hardened-v45"   # forces the upgrade and engine rewrite
# box padding counts characters, so a UTF-8 locale is required
[[ "$(locale charmap 2>/dev/null)" == "UTF-8" ]] || export LC_ALL=C.UTF-8   # bump to force the auto-update on existing servers

OWNER_NAME="EYAD TECH"      # يظهر فـ خانة OWNER (بدّلو بـ t.me/اسمك إلا بغيتي)

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"   # cron has a short PATH

# ---------------------------- Colors ----------------------------------------
# One palette for every screen. To re-theme, change the C_* values only.
C_FRAME='\033[0;38;5;180m'                    # warm tan: every border and divider
C_BRAND='\033[1;38;5;231m'                    # bold white: titles
C_ACCENT='\033[1;38;5;161m'                   # crimson: arrows and marks
C_NUM='\033[1;38;5;81m'                       # light blue: menu and list numbers
C_PROMPT='\033[1;38;5;161m'                   # crimson: the prompt
C_LABEL='\033[0;38;5;250m'                    # light gray: labels and notes
C_VAL='\033[0;38;5;231m'                      # white: values
C_ITEM='\033[1;38;5;231m'                     # bold white: menu item names
C_OK='\033[1;38;5;39m'                        # blue: active / OK dots
C_EMPTY='\033[0;38;5;61m'                     # purple: empty part of the meters
C_METER='\033[1;38;5;39m'                     # blue: used part of the meters
C_PCT='\033[1;38;5;220m'                      # gold: percentages
C_ENGINE='\033[0;38;5;35m'                    # green: names of running engines
C_ERR='\033[1;38;5;197m'
TAB_BLUE='\033[48;5;26m\033[1;38;5;231m'      # section badges
TAB_RED='\033[48;5;161m\033[1;38;5;231m'
TAB_GOLD='\033[48;5;220m\033[1;38;5;16m'
N='\033[0m'; D="$C_LABEL"
M=" "                                         # left margin of every UI line
R="$C_ERR"
W="$C_BRAND"; BD="$C_FRAME"; G="$C_OK"; ACCENT="$C_PROMPT"
C="$C_ACCENT"; B="$C_METER"; Y="$C_PCT"; ACC="$ACCENT"; MUTED_R="$ACCENT"; HC=0
BGC="$TAB_RED"; BG_BLUE="$TAB_BLUE"; BG_GOLD="$TAB_GOLD"; BG_WARN="$TAB_GOLD"; BG_AMBER="$TAB_GOLD"
BG_OK="$TAB_BLUE"; BG_BAD="$TAB_RED"; BG_OFF="$D"
UI_OPEN=0; UI_HOLD=0; UI_MENU=0
UI_W=""; UI_TN=0; UI_FOOT=""; CARD_HOST=""
_UI_RE=$'\033\\[[0-9;]*m'                 # matches one colour sequence

# ---------------------------- Paths / Constants -----------------------------
APP_DIR="/etc/eyadtech"
DOMAIN_FILE="/etc/eyadtech_domain"
DB_FILE="$APP_DIR/xray_users.db"          # proto|name|expiry|status  (status: active|expired|suspended; 3-field rows read as active)
FLAG_FILE="$APP_DIR/.installed"
XRAY_CONF="/usr/local/etc/xray/config.json"
NGINX_CONF="/etc/nginx/conf.d/eyadtech.conf"
LOG_FILE="/var/log/eyadtech_install.log"
INFO_FILE="$APP_DIR/server_info"          # cached: ip / isp / city
BRAND_FILE="$APP_DIR/.brand"              # optional one-line "powered by" text shown during the WS handshake
QUOTA_DB="$APP_DIR/user_quotas.db"        # proto|name|max_gb|used_bytes  (0 = unlimited)

# proto -> local port / ws path (Nginx proxies these on 80/443)
PORT_VLESS=10001; PORT_VMESS=10002; PORT_TROJAN=10003; PORT_SS=10004
PORT_SSHWS=10005                           # local SSH-over-WebSocket bridge
PORT_REALITY=10006; PORT_XHTTP=10007       # VLESS Reality / XHTTP
HAP_INNER_PORT=8444                        # local TLS terminator behind the SNI router
XRAY_VERSION="v26.12.22"                   # requested core ("" = latest)
XRAY_FALLBACK="v26.11.9"                   # used if the requested release cannot be downloaded or rejects the config
XRAY_SAFE="v25.12.8"                       # last resort: same core as the Android client
REALITY_ENV="$APP_DIR/reality.env"
REALITY_DEFAULT_SNI="www.microsoft.com"
HY_DIR="$APP_DIR/hysteria"
HY_BIN="$HY_DIR/hysteria"
HY_CONF="$HY_DIR/config.json"
HY_UNIT="/etc/systemd/system/eyad-hysteria.service"
HY_URL="https://github.com/apernet/hysteria/releases/download/v1.3.5/hysteria-linux-amd64"
HY_DEFAULT_PORT=5667
NGINX_EXTRA_PORTS="8080 8880 2052 2082 2086 2095"   # extra no-TLS ports (Cloudflare HTTP ports)
TLS_EXTRA_PORTS="8443 2053 2083 2087 2096"          # extra TLS ports served by HAProxy (Cloudflare HTTPS ports)

SS_METHOD="aes-256-gcm"

# ---------------------------- Legacy cleanup --------------------------------
# Runs first on every fresh install. Removes leftovers of older scripts (other
# badvpn/udpgw services, LACASITAMX / VPS-MX banners and their helper files)
# so they cannot clash with eyad-udpgw or with the new login screen.
cleanup_legacy_scripts() {
    local unit name pid bfile tmp bak_dir

    # 1. legacy badvpn / udpgw services (eyad-udpgw.service is kept)
    for unit in /etc/systemd/system/*badvpn*.service /etc/systemd/system/*udpgw*.service; do
        [[ -e "$unit" || -L "$unit" ]] || continue
        name="$(basename "$unit")"
        [[ "$name" == "eyad-udpgw.service" ]] && continue
        systemctl disable --now "$name" >/dev/null 2>&1 || true
        rm -f "$unit"
    done
    # running badvpn-udpgw processes, except the one eyad-udpgw runs
    for pid in $(pgrep -x badvpn-udpgw 2>/dev/null); do
        grep -q 'eyad-udpgw' "/proc/$pid/cgroup" 2>/dev/null && continue
        kill -9 "$pid" 2>/dev/null || true
    done
    systemctl daemon-reload 2>/dev/null || true

    # 2. login banners: drop the fecha= ... PARA PODER ENTRAR block and any
    #    VPS-MX / LACASITA / last12 lines; export PATH and .acme.sh are never touched
    for bfile in /root/.bashrc /etc/profile /etc/bash.bashrc; do
        [[ -f "$bfile" ]] || continue
        grep -qE '^fecha=|VPS-MX|LACASITA|last12' "$bfile" || continue
        bak_dir="/root/eyad-backups/legacy-cleanup-$(date +%Y%m%d-%H%M%S)"
        mkdir -p "$bak_dir" && cp -a "$bfile" "$bak_dir/$(basename "$bfile")" || continue
        tmp="$(mktemp)" || continue
        awk '
            function keep(s)   { return index(s, "export PATH") > 0 || index(s, ".acme.sh") > 0 }
            function legacy(s) { return s ~ /VPS-MX|LACASITA|last12/ }
            function flush(confirmed,   i) {
                for (i = 1; i <= n; i++)
                    if (keep(buf[i]) || (!confirmed && !legacy(buf[i]))) print buf[i]
                n = 0; inblk = 0
            }
            /^fecha=/ && !inblk { inblk = 1; n = 0 }
            inblk {
                buf[++n] = $0
                if ($0 ~ /PARA PODER ENTRAR/) flush(1)
                next
            }
            !(legacy($0) && !keep($0)) { print }
            END { if (inblk) flush(0) }
        ' "$bfile" > "$tmp" || { rm -f "$tmp"; continue; }
        if cmp -s "$bfile" "$tmp"; then rm -f "$tmp"; continue; fi
        cat "$tmp" > "$bfile" && echo "legacy banner removed from $bfile"
        rm -f "$tmp"
    done

    # 3. helper files and the old MOTD
    rm -rf /etc/VPS-MX
    rm -f /bin/last12 /etc/versin_script_new
    if [[ -f /etc/motd ]]; then : > /etc/motd; fi
    return 0
}

# ---------------------------- Small helpers ---------------------------------

# ---------------------------- Security helpers ------------------------------
# Pinned SHA256 values. Take them from a source you trust, NOT from the download location.
# They can also be added at run time:  menu --pin <component> <sha256>
SHA_GO_AMD64="904b924d435eaea086515bc63235b192ea441bd8c9b198c507e85009e6e4c7f0"   # go1.22.5, go.dev/dl
SHA_GO_ARM64="8d21325bfcf431be3660527c1a39d3d9ad71535fabdf5041c826e44e31642b5a"   # go1.22.5, go.dev/dl
SHA_HYSTERIA=""     # hysteria-linux-amd64 v1.3.5
SHA_UDPC=""         # udp-custom
SHA_SDNS=""         # prebuilt dnstt-server (only used with a custom bin_url)

pinned_sha() {   # <component> : the owner's pin file wins over the built-in value
    local v=""
    v="$(awk -v c="$1" '$2==c{h=$1} END{print h}' "$APP_DIR/checksums" 2>/dev/null)"
    if [[ -z "$v" ]]; then
        case "$1" in
            go-amd64) v="$SHA_GO_AMD64" ;; go-arm64) v="$SHA_GO_ARM64" ;;
            hysteria) v="$SHA_HYSTERIA" ;; udp-custom) v="$SHA_UDPC" ;; sdns) v="$SHA_SDNS" ;;
        esac
    fi
    echo "${v,,}"
}

strict_pins() { [[ "${EYAD_STRICT_PINS:-0}" == 1 || -e "$APP_DIR/.strict_pins" ]]; }   # EYAD_STRICT_PINS=1 or touch /etc/eyadtech/.strict_pins

verify_pin() {   # <file> <component> : a pin always fails closed; without a pin: a warning, or refusal in strict mode
    local want got
    [[ -s "$1" ]] || { echo "$2: downloaded file is empty, not installed"; return 1; }
    want="$(pinned_sha "$2")"
    if [[ ! "$want" =~ ^[0-9a-f]{64}$ ]]; then
        if strict_pins; then echo "$2: no SHA256 pinned and strict pin mode is on, not installed"; return 1; fi
        case "$2" in   # no pin yet: these still install, as before, with a warning
            hysteria|udp-custom|sdns) echo "${M}WARNING: $2 is not SHA256-verified (menu --pin $2 <sha256>)"; return 0 ;;
        esac
        echo "$2: no trusted SHA256 pinned, not installed"; return 1
    fi
    got="$(sha256sum "$1" 2>/dev/null | awk '{print $1}')"
    [[ "$got" == "$want" ]] || { echo "${M}$2: SHA256 mismatch, file rejected"; return 1; }
}

pin_set() {   # <component> <sha256>
    [[ "$1" =~ ^(go-amd64|go-arm64|hysteria|udp-custom|sdns|tlsp)$ && "$2" =~ ^[0-9a-fA-F]{64}$ ]] \
        || { echo "${M}usage: menu --pin <go-amd64|go-arm64|hysteria|udp-custom|sdns|tlsp> <sha256>"; return 1; }
    mkdir -p "$APP_DIR" && ( umask 077; printf '%s %s\n' "${2,,}" "$1" >> "$APP_DIR/checksums" ) && echo "${M}Pinned $1."
}

ssh_ports() {   # every port SSH really uses: effective config, this session, live listeners
    local p
    p="$( { sshd -T 2>/dev/null | awk '$1=="port"{print $2}'
            [[ -n "${SSH_CONNECTION:-}" ]] && awk '{print $4}' <<<"$SSH_CONNECTION"
            ss -Htlnp 2>/dev/null | awk '/"sshd"/{n=split($4,a,":"); print a[n]}'
          } | grep -E '^[0-9]+$' | sort -un )"
    echo "${p:-22}"
}

ufw_allow_ssh() {   # fails if any SSH rule cannot be added: never enable UFW after that
    local p
    for p in $(ssh_ports); do ufw allow "${p}/tcp" >/dev/null || return 1; done
}

archive_safe() {   # <tar.gz> : no absolute / ".." paths, no escaping links, no device files
    python3 - "$1" <<'PYEOF'
import posixpath, sys, tarfile

def outside(p):
    return p.startswith("/") or p == ".." or p.startswith("../")

try:
    links = set()
    with tarfile.open(sys.argv[1]) as t:
        for m in t:
            n = posixpath.normpath(m.name)
            if outside(n) or not (m.isfile() or m.isdir() or m.issym() or m.islnk()):
                sys.exit(1)
            parts = n.split("/")
            if any("/".join(parts[:i]) in links for i in range(1, len(parts))):
                sys.exit(1)                       # a member written through a link
            if m.issym():
                if m.linkname.startswith("/") or outside(posixpath.normpath(posixpath.join(posixpath.dirname(n), m.linkname))):
                    sys.exit(1)
                links.add(n)
            elif m.islnk() and outside(posixpath.normpath(m.linkname)):
                sys.exit(1)
except (OSError, tarfile.TarError, EOFError):
    sys.exit(1)
PYEOF
}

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
        *) err "Unsupported OS. Use Ubuntu 24.04/26.04 or Debian 12/13."; exit 1 ;;
    esac
}

STEP_N=0; STEP_T=0
run_step() {
    local msg="$1"; shift
    local -a fr=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
    local i=0 pid rc tag="" cols room short live=0
    if (( STEP_T > 0 )); then STEP_N=$(( STEP_N + 1 )); tag="$(printf '[%02d/%02d] ' "$STEP_N" "$STEP_T")"; fi
    cols="$(ui_cols)"; room=$(( cols - ${#tag} - 12 )); short="$msg"
    (( ${#short} > room )) && short="${short:0:room-1}…"
    "$@" >>"$LOG_FILE" 2>&1 </dev/null &
    pid=$!
    trap 'kill "$pid" 2>/dev/null; printf "\n\n"; exit 130' INT
    if [[ -t 1 ]]; then
        live=1
        while kill -0 "$pid" 2>/dev/null; do
            printf '\r\033[K%s%b%s%b %b%s%b%s' "$M" "$C" "${fr[i % 10]}" "$N" "$D" "$tag" "$N" "$short"
            if (( STEP_T > 0 )); then
                printf '\n\033[K%s%s\r\033[1A' "$M" "$(ui_progress $(( STEP_N - 1 )) "$STEP_T")"
            fi
            i=$(( i + 1 )); sleep 0.1
        done
    fi
    wait "$pid"; rc=$?
    trap - INT
    (( live )) && printf '\r\033[J'
    if (( rc == 0 )); then
        printf '%s%b✔%b %b%s%b%s %b%s%b\n' "$M" "$G" "$N" "$D" "$tag" "$N" "$(_ui_pad "$short" "$room")" "$G" "DONE" "$N"
    else
        printf '%s%b✖%b %b%s%b%s %b%s%b\n' "$M" "$R" "$N" "$D" "$tag" "$N" "$(_ui_pad "$short" "$room")" "$R" "FAIL" "$N"
        ui_note "see $LOG_FILE"
        return 1
    fi
}

valid_name() { [[ "$1" =~ ^[A-Za-z0-9_-]{3,32}$ ]]; }

HOST_CACHE="/var/lib/eyadtech/host_cache.env"   # static IP / ISP / CITY (parsed, never sourced)

host_cache_write() {   # <local ip> : uses SERVER_IP / SERVER_ISP / SERVER_CITY
    mkdir -p "${HOST_CACHE%/*}" "$APP_DIR" 2>/dev/null
    printf 'IP=%s\nISP=%s\nCITY=%s\nLOCAL_IP=%s\nTS=%s\n' "$SERVER_IP" "$SERVER_ISP" "$SERVER_CITY" "$1" "${EPOCHSECONDS:-0}" \
        > "$HOST_CACHE.$BASHPID" 2>/dev/null && mv -f "$HOST_CACHE.$BASHPID" "$HOST_CACHE"
    # lines 1-3 are read by the bot + shutdown hook; the DOMAIN_SSH= / DOMAIN_V2RAY= lines must survive
    local tmp; tmp="$(mktemp "$APP_DIR/.server_info.XXXXXX" 2>/dev/null)" || return 1
    {
        printf '%s\n%s\n%s\n' "$SERVER_IP" "$SERVER_ISP" "$SERVER_CITY" &&
        { [[ ! -f "$INFO_FILE" ]] || awk '/^DOMAIN_(SSH|V2RAY)=/' "$INFO_FILE"; }
    } > "$tmp" && chmod 644 "$tmp" && mv -f "$tmp" "$INFO_FILE" || { rm -f "$tmp"; return 1; }
}

host_cache_refresh() {   # <local ip> : online lookup; old values are kept if it fails
    local ip isp city
    ip="$(curl -s4 --max-time 4 ifconfig.me 2>/dev/null)"
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || ip="$(curl -s4 --max-time 4 api.ipify.org 2>/dev/null)"
    if [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        isp="$(curl -s --max-time 4 ipinfo.io/org 2>/dev/null | sed 's/^AS[0-9]* //')"
        city="$(curl -s --max-time 4 ipinfo.io/city 2>/dev/null)"
        [[ "$isp"  == *[\{\<]* ]] && isp=""
        [[ "$city" == *[\{\<]* ]] && city=""
        [[ -z "$isp"  && "$ip" == "$SERVER_IP" ]] && isp="$SERVER_ISP"
        [[ -z "$city" && "$ip" == "$SERVER_IP" ]] && city="$SERVER_CITY"
        SERVER_IP="$ip"; SERVER_ISP="$isp"; SERVER_CITY="$city"
    fi
    [[ -n "$SERVER_IP" ]] && host_cache_write "$1"
}

load_server_info() {
    [[ -n "$SERVER_IP" ]] && return
    local k v lip cached_lip="" ts=0
    lip="$(ip -4 -o route get 1.1.1.1 2>/dev/null)"; lip="${lip#* src }"; lip="${lip%% *}"
    if [[ -r "$HOST_CACHE" ]]; then
        while IFS='=' read -r k v; do
            case "$k" in IP) SERVER_IP="$v" ;; ISP) SERVER_ISP="$v" ;; CITY) SERVER_CITY="$v" ;;
                         LOCAL_IP) cached_lip="$v" ;; TS) ts="$v" ;; esac
        done < "$HOST_CACHE"
    fi
    [[ "$ts" =~ ^[0-9]+$ ]] || ts=0
    if [[ -z "$SERVER_IP" || "$lip" != "$cached_lip" ]]; then
        host_cache_refresh "$lip"                              # missing, or the server's address changed
    elif (( ${EPOCHSECONDS:-0} - ts > 86400 )); then           # daily re-check in the background (NAT clouds)
        host_cache_refresh "$lip" </dev/null >/dev/null 2>&1 6>&- 8>&- &
        disown 2>/dev/null
    fi
    [[ -z "$SERVER_IP"   ]] && SERVER_IP="Unknown"
    [[ -z "$SERVER_ISP"  ]] && SERVER_ISP="Unknown"
    [[ -z "$SERVER_CITY" ]] && SERVER_CITY="Unknown"
}

get_ip() { load_server_info; echo "$SERVER_IP"; }

clean_domain() {   # lower-case, strip spaces, http(s)://, paths, ports and trailing dots
    local d="${1,,}"
    d="${d//[[:space:]]/}"; d="${d#http://}"; d="${d#https://}"; d="${d%%/*}"; d="${d%%:*}"; d="${d%.}"
    printf '%s' "$d"
}
valid_domain() { [[ "$1" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$ ]]; }

# returns 0 only if the domain's A record points to this server
check_domain_dns() {
    local d="$1" ip resolved ns
    valid_domain "$d" || { err "Invalid domain format."; return 1; }
    ip="$(get_ip)"
    # ask the local resolver AND public ones (a fresh record may still be negatively cached locally)
    resolved="$(for ns in "" @1.1.1.1 @8.8.8.8; do dig +short +time=3 +tries=1 A "$d" $ns 2>/dev/null; done \
        | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | sort -u)"
    if grep -qx "$ip" <<< "$resolved"; then
        ok "DNS check passed ($d -> $ip)"; return 0
    fi
    err "Domain does NOT point to this server."
    ui_title "DNS"
    ui_kv "Server IP" "$ip"
    ui_kv "Resolves" "$(tr '\n' ' ' <<<"${resolved:-nothing}")"
    if [[ -n "$resolved" ]] && is_cf_ip "$(head -1 <<<"$resolved")"; then ui_kv "Cloudflare" "proxied: set DNS only"; fi
    ui_kv "Required" "A record -> $ip"
    ui_bot
    return 1
}

info_get() {   # KEY -> value ("" when unset)
    [[ -s "$SERVER_INFO" ]] || return 0
    awk -F= -v k="$1" '$1 == k { print substr($0, length(k) + 2); exit }' "$SERVER_INFO" | tr -d '[:space:]'
    return 0
}

info_set() {   # KEY VALUE : replaces that key only; the cached IP on line 1 is kept
    mkdir -p "$APP_DIR" || return 1
    local tmp; tmp="$(mktemp "$APP_DIR/.server_info.XXXXXX")" || return 1
    {
        if [[ -s "$SERVER_INFO" ]]; then awk -F= -v k="$1" '$1 != k' "$SERVER_INFO"
        else echo; fi                                   # empty IP line: the Python side looks the IP up
        printf '%s=%s\n' "$1" "$2"
    } > "$tmp" && chmod 644 "$tmp" && mv -f "$tmp" "$SERVER_INFO" || { rm -f "$tmp"; return 1; }
}

get_domain() {   # SSH / SSL domain (DOMAIN_SSH; DOMAIN_FILE is the fallback for older installs)
    local d; d="$(info_get DOMAIN_SSH)"
    [[ -n "$d" ]] || { [[ -s "$DOMAIN_FILE" ]] && d="$(tr -d '[:space:]' < "$DOMAIN_FILE")"; }
    printf '%s' "$d"
}

get_domain_v2() {   # V2Ray / Xray domain: the SSH domain in single mode
    local d; d="$(info_get DOMAIN_V2RAY)"
    if [[ -n "$d" ]]; then printf '%s' "$d"; else get_domain; fi
}

domain_is_dual() {   # true when the V2Ray domain differs from the SSH domain
    local a b; a="$(get_domain)"; b="$(info_get DOMAIN_V2RAY)"
    [[ -n "$a" && -n "$b" && "$a" != "$b" ]]
}

set_domain_ssh() {   # <domain> : the SSH / SSL domain; in single mode the V2Ray domain follows it
    local d="$1" single=1
    domain_is_dual && single=0
    mkdir -p "$APP_DIR" && echo "$d" > "$DOMAIN_FILE" || return 1
    info_set DOMAIN_SSH "$d" || return 1
    (( single )) && info_set DOMAIN_V2RAY "$d"
    return 0
}

set_domain_pair() {   # <ssh> [v2ray] : install-time choice; no second argument = single domain
    local s="$1" v="${2:-$1}"
    set_domain_ssh "$s" || return 1
    info_set DOMAIN_V2RAY "$v"
}

domain_info_migrate() {   # existing servers: copy the domain into server_info once; never overwrites
    local d; d="$(get_domain)"
    [[ -n "$d" ]] || return 0
    [[ -n "$(info_get DOMAIN_SSH)" ]] || info_set DOMAIN_SSH "$d"
    if [[ -z "$(info_get DOMAIN_V2RAY)" ]]; then
        local v=""                  # an older build may have wiped it: the V2Ray certificate remembers the name
        [[ -r "$V2_DIR/acme_domain" ]] && read -r v < "$V2_DIR/acme_domain"
        valid_domain "$v" || v="$d"
        info_set DOMAIN_V2RAY "$v"
    fi
    return 0
}

get_brand() { [[ -s "$BRAND_FILE" ]] && head -1 "$BRAND_FILE" | tr -d '\r\n'; }

SSL_DIR="/etc/eyadtech/ssl"                      # the one place every TLS service reads from
SSL_FULLCHAIN="$SSL_DIR/fullchain.pem"
SSL_KEY="$SSL_DIR/privkey.pem"
SERVER_INFO="$APP_DIR/server_info"           # line 1 = cached IP (Python keeps it); DOMAIN_SSH= / DOMAIN_V2RAY= lines follow
V2_DIR="$SSL_DIR/v2ray"                      # V2Ray / Xray certificate (dual mode), isolated from the SSH one
V2_FULLCHAIN="$V2_DIR/fullchain.pem"
V2_KEY="$V2_DIR/privkey.pem"
V2_HAP_PEM="$V2_DIR/haproxy.pem"
V2_DEPLOY="/usr/local/sbin/eyad-v2-ssl-deploy"
SSL_MODE_FILE="/var/lib/eyadtech/ssl_mode"       # letsencrypt | zerossl | origin | fallback
SSL_DEPLOY="/usr/local/sbin/eyad-ssl-deploy"
ACME_HOME="/root/.acme.sh"
ACME_VERSION="3.1.6"
ACME_WEBROOT="/var/www/html"

origin_active() { [[ -f "$APP_DIR/.origin_cert" ]]; }   # existing Cloudflare Origin certificate: no Certbot, no PEM rebuild

has_tls() { [[ -n "$(get_domain)" && -s "$HAP_PEM" && -s "$SSL_FULLCHAIN" && -s "$SSL_KEY" ]]; }

get_host_v2() {   # host for V2Ray / Xray links: the V2Ray domain, or the server IP
    [[ -n "$CARD_HOST" ]] && { echo "$CARD_HOST"; return; }
    local d; d="$(get_domain_v2)"
    if [[ -n "$d" ]]; then echo "$d"; else get_ip; fi
}

get_host() {
    [[ -n "$CARD_HOST" ]] && { echo "$CARD_HOST"; return; }   # host chosen for the current card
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
    apt-get install -y nginx curl jq socat \
        dnsutils ufw openssl cron lsb-release haproxy procps iproute2 logrotate
}

xray_config_ok() {   # true when there is no config yet, or the installed core accepts it
    [[ -s "$XRAY_CONF" ]] || return 0
    XRAY_LOCATION_ASSET=/usr/local/share/xray /usr/local/bin/xray run -test -c "$XRAY_CONF"
}

xray_core_current() {   # xray_core_current [upgrade] : true when the installed core needs no download
    local cur want="${XRAY_VERSION#v}"
    [[ -n "$want" && -x /usr/local/bin/xray ]] || return 1
    cur="$(/usr/local/bin/xray version 2>/dev/null | awk 'NR==1 && $1=="Xray"{print $2}')"
    cur="${cur#v}"
    [[ "$cur" =~ ^[0-9]+(\.[0-9]+)+$ ]] || return 1
    if [[ "$cur" != "$want" ]]; then      # a newer core is kept only during an upgrade
        [[ "$1" == upgrade && "$(printf '%s\n%s\n' "$want" "$cur" | sort -V | tail -n1)" == "$cur" ]] || return 1
    fi
    systemctl cat xray >/dev/null 2>&1 && xray_config_ok >/dev/null 2>&1 || return 1
    echo "Xray $cur already installed: download skipped"
}

install_xray() {   # official installer: Xray-linux-64.zip / Xray-linux-arm64-v8a.zip, checksum verified
    local tmp_sh v bin="/usr/local/bin/xray" old="" was_active=0
    xray_log_perms
    xray_core_current "$1" && return 0
    tmp_sh="$(mktemp)" || return 1
    trap 'rm -f "$tmp_sh"; trap - RETURN' RETURN    # one shot: must not fire again in a caller
    curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh -o "$tmp_sh" || return 1
    [[ -s "$tmp_sh" ]] || return 1
    bash -n "$tmp_sh" || { echo "Xray installer is not valid shell: not run"; return 1; }
    systemctl is-active --quiet xray 2>/dev/null && was_active=1
    if [[ -x "$bin" ]]; then old="$(mktemp)" && cp -p "$bin" "$old"; fi
    for v in "$XRAY_VERSION" "$XRAY_FALLBACK" ""; do   # "" = latest official release
        if bash "$tmp_sh" install ${v:+--version "$v"} --manually-restart-later && [[ -x "$bin" ]] && xray_log_perms && xray_config_ok; then
            (( was_active )) && { systemctl restart xray; sleep 1; }
            if (( ! was_active )) || systemctl is-active --quiet xray; then
                [[ -n "$old" ]] && rm -f "$old"
                return 0
            fi
        fi
        echo "Xray ${v:-latest} failed, trying the next version"
    done
    if [[ -n "$old" ]]; then                       # never leave a working server with a broken core
        install -m 755 "$old" "$bin"; rm -f "$old"
        (( was_active )) && systemctl restart xray
    fi
    return 1
}

xray_verify_config() {   # fresh install: fall back to the proven core if the new one rejects our config
    xray_log_perms
    xray_config_ok && systemctl restart xray && sleep 1 && systemctl is-active --quiet xray && return 0
    local XRAY_VERSION="$XRAY_SAFE" XRAY_FALLBACK="$XRAY_SAFE"
    install_xray && systemctl restart xray && sleep 1 && systemctl is-active --quiet xray
}

disable_bloat_services() {   # desktop daemons that only use RAM on a VPS
    local u
    for u in ModemManager.service fwupd-refresh.timer fwupd.service packagekit.service udisks2.service; do
        systemctl cat "$u" >/dev/null 2>&1 || continue
        systemctl stop "$u" 2>/dev/null || true
        systemctl mask "$u" 2>/dev/null || true
    done
    return 0
}

# ----------------------------------------------------------------------------
#  Stability tuning (r2): kernel network stack + sshd keep-alive
# ----------------------------------------------------------------------------
# ---------------------------- Anti-DDoS shield -------------------------------
SHIELD_OFF="/etc/eyadtech-shield.off"        # present = per-IP limits off (world readable: tlsp is DynamicUser)
CF_NET4="173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18 108.162.192.0/18 190.93.240.0/20 188.114.96.0/20 197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13 104.24.0.0/14 172.64.0.0/13 131.0.72.0/22"
CF_NET6="2400:cb00::/32 2606:4700::/32 2803:f800::/32 2405:b500::/32 2405:8100::/32 2a06:98c0::/29 2c0f:f248::/32"
DDOS_BIN="/usr/local/bin/eyad-ddos-shield"
DDOS_UNIT="/etc/systemd/system/eyad-ddos-shield.service"

shield_on() { [[ ! -f "$SHIELD_OFF" ]]; }

ufw_deny_amplification() {   # must sit above the 1:65535/udp allow
    local p
    for p in 19 111 123 161 1900 11211; do
        ufw --force delete deny "$p/udp" >/dev/null 2>&1
        ufw prepend deny "$p/udp" >/dev/null 2>&1 || ufw insert 1 deny "$p/udp" >/dev/null 2>&1 \
            || echo "could not deny $p/udp"
    done
    return 0
}

ddos_shield_write() {
    {
        echo '#!/bin/bash'
        echo "CF=\"$CF_NET4\""
        echo "CF6=\"$CF_NET6\""
        cat <<'SHIELD'
C=EYAD_DDOS
T() { iptables -w 5 "$@"; }
stop() {
    while T -D INPUT -j $C 2>/dev/null; do :; done
    T -F $C 2>/dev/null; T -X $C 2>/dev/null
    stop6 2>/dev/null; return 0
}
start() {
    stop
    [[ -f /etc/eyadtech-shield.off ]] && return 0
    T -N $C || return 1
    T -A $C -i lo -j RETURN &&
    T -A $C -s 127.0.0.0/8 -j RETURN &&
    T -A $C -p tcp -m conntrack --ctstate INVALID -j DROP &&
    T -A $C -p tcp --tcp-flags ALL NONE -j DROP &&
    T -A $C -p tcp --tcp-flags ALL ALL -j DROP &&
    T -A $C -p tcp --tcp-flags ALL FIN,PSH,URG -j DROP &&
    T -A $C -p tcp --tcp-flags SYN,FIN SYN,FIN -j DROP &&
    T -A $C -p tcp --tcp-flags SYN,RST SYN,RST -j DROP || { stop; return 1; }
    local n
    for n in $CF; do T -A $C -s "$n" -j RETURN || { stop; return 1; }; done
    # only NEW flows are counted: established downloads, calls and games are never throttled
    T -A $C -p tcp --syn -m conntrack --ctstate NEW -m hashlimit --hashlimit-name eyad_syn \
        --hashlimit-above 60/sec --hashlimit-burst 120 --hashlimit-mode srcip -j DROP &&
    T -A $C -p udp -m conntrack --ctstate NEW -m hashlimit --hashlimit-name eyad_udp \
        --hashlimit-above 400/sec --hashlimit-burst 800 --hashlimit-mode srcip -j DROP &&
    T -I INPUT 1 -j $C || { stop; return 1; }
    start6 || { stop6; echo "IPv6 shield not applied (IPv4 shield active)" >&2; }
    return 0
}
T6() { ip6tables -w 5 "$@"; }
stop6() {
    command -v ip6tables >/dev/null 2>&1 || return 0
    while T6 -D INPUT -j $C 2>/dev/null; do :; done
    T6 -F $C 2>/dev/null; T6 -X $C 2>/dev/null; return 0
}
start6() {
    command -v ip6tables >/dev/null 2>&1 || return 0
    [[ -r /proc/net/if_inet6 ]] || return 0
    [[ -f /etc/eyadtech-shield.off ]] && return 0
    local n
    T6 -N $C || return 1
    T6 -A $C -i lo -j RETURN &&
    T6 -A $C -s ::1/128 -j RETURN &&
    T6 -A $C -p tcp -m conntrack --ctstate INVALID -j DROP &&
    T6 -A $C -p tcp --tcp-flags ALL NONE -j DROP &&
    T6 -A $C -p tcp --tcp-flags ALL ALL -j DROP &&
    T6 -A $C -p tcp --tcp-flags ALL FIN,PSH,URG -j DROP &&
    T6 -A $C -p tcp --tcp-flags SYN,FIN SYN,FIN -j DROP &&
    T6 -A $C -p tcp --tcp-flags SYN,RST SYN,RST -j DROP || { stop6; return 1; }
    for n in $CF6; do T6 -A $C -s "$n" -j RETURN || { stop6; return 1; }; done
    T6 -A $C -p tcp --syn -m conntrack --ctstate NEW -m hashlimit --hashlimit-name eyad_syn6 \
        --hashlimit-above 60/sec --hashlimit-burst 120 --hashlimit-mode srcip -j DROP &&
    T6 -A $C -p udp -m conntrack --ctstate NEW -m hashlimit --hashlimit-name eyad_udp6 \
        --hashlimit-above 400/sec --hashlimit-burst 800 --hashlimit-mode srcip -j DROP &&
    T6 -I INPUT 1 -j $C || { stop6; return 1; }
}
case "$1" in start) start ;; stop) stop ;; *) echo "usage: $0 start|stop"; exit 1 ;; esac
SHIELD
    } > "$DDOS_BIN.new" && bash -n "$DDOS_BIN.new" && chmod 755 "$DDOS_BIN.new" && mv -f "$DDOS_BIN.new" "$DDOS_BIN" || return 1
    cat > "$DDOS_UNIT" <<UNIT
[Unit]
Description=EYAD TECH anti-flood iptables chain
After=network-pre.target ufw.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$DDOS_BIN start
ExecStop=$DDOS_BIN stop

[Install]
WantedBy=multi-user.target
UNIT
}

ddos_shield_apply() {
    ddos_shield_write && systemctl daemon-reload || return 1
    if shield_on; then
        systemctl enable eyad-ddos-shield >/dev/null 2>&1; systemctl restart eyad-ddos-shield
    else
        systemctl disable --now eyad-ddos-shield >/dev/null 2>&1; "$DDOS_BIN" stop
    fi
}

ddos_status() {
    local bans
    ui_page "SECURITY › DDOS SHIELD"
    ui_title "STATUS"
    ui_kv "Limits" "$(shield_on && echo on || echo off)"
    ui_kv "iptables" "$(iptables -C INPUT -j EYAD_DDOS 2>/dev/null && echo loaded || echo 'not loaded')"
    ui_kv "Nginx hits" "$(grep -c 'limiting ' /var/log/nginx/error.log 2>/dev/null || echo 0)"
    ui_bot
    iptables -nvL EYAD_DDOS 2>/dev/null | grep DROP | cut -c1-110 | ui_block "DROP COUNTERS (pkts, bytes)"
    bans="$(journalctl -u eyad-ws-ssh -u tlsp-server --since '5 min ago' -o cat 2>/dev/null | grep 'SHIELD BAN' | tail -n 15)"
    if [[ -n "$bans" ]]; then ui_block "BANS, LAST 5 MIN" <<<"$bans"; else ui_note "No bans in the last 5 minutes."; fi
}

ddos_menu() {
    local c
    while true; do
        ui_menu_page "SECURITY › DDOS SHIELD"
        ui_opts "1:Status, counters, bans" "2:Enable" "3:Disable"
        ui_select c
        case "$c" in
            1) ddos_status; pause ;;
            2) rm -f "$SHIELD_OFF"
               if ddos_shield_apply; then ok "iptables shield loaded."; else err "iptables rules not loaded on this kernel."; fi
               if refresh_nginx >>"$LOG_FILE" 2>&1; then ok "Proxy limits on."; else err "Proxy update failed (see $LOG_FILE)."; fi; pause ;;
            3) confirm "Disable all per-IP flood limits?" || continue
               touch "$SHIELD_OFF"; chmod 644 "$SHIELD_OFF"
               ddos_shield_apply; ok "iptables shield off, bans ignored."
               if refresh_nginx >>"$LOG_FILE" 2>&1; then ok "Proxy limits off."; else err "Proxy update failed (see $LOG_FILE)."; fi; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

conntrack_max_for_ram() {   # nf_conntrack_max by installed RAM: every tracked entry costs kernel memory
    local mb
    mb="$(awk '/^MemTotal:/{print int($2/1024); exit}' /proc/meminfo 2>/dev/null)"
    [[ "$mb" =~ ^[0-9]+$ ]] || mb=4096
    if (( mb <= 1024 )); then echo 65536; elif (( mb <= 2048 )); then echo 131072; else echo 262144; fi
}

setup_fd_limits() {   # open-file limit: login sessions (limits.d) and services (systemd default)
    local lim=/etc/security/limits.d/99-eyadtech.conf drop=/etc/systemd/system.conf.d/99-eyadtech-nofile.conf
    mkdir -p "${lim%/*}" "${drop%/*}" || return 1
    printf '# EYAD TECH - managed by the script\n' > "$lim" || return 1
    printf '%-6s %-4s nofile 65535\n' '*' soft '*' hard root soft root hard >> "$lim"
    printf '# EYAD TECH - managed by the script\n[Manager]\nDefaultLimitNOFILE=65535\n' > "$drop" || return 1
    chmod 644 "$lim" "$drop"
    systemctl daemon-reload >/dev/null 2>&1 || true
    return 0
}

setup_network_tuning() {
    local f="/etc/sysctl.d/99-eyadtech.conf" bbr=0 kv k
    modprobe tcp_bbr >/dev/null 2>&1 || true
    modprobe nf_conntrack >/dev/null 2>&1 || true
    grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null && bbr=1
    local -a keys=(
        net.core.somaxconn=65535 net.ipv4.tcp_max_syn_backlog=8192 net.ipv4.tcp_tw_reuse=1
        net.ipv4.tcp_keepalive_time=30 net.ipv4.tcp_keepalive_intvl=10 net.ipv4.tcp_keepalive_probes=6
        net.ipv4.tcp_fastopen=3 net.ipv4.tcp_mtu_probing=1 net.ipv4.tcp_slow_start_after_idle=0 "net.netfilter.nf_conntrack_max=$(conntrack_max_for_ram)"
        "net.ipv4.ip_local_port_range=10240 65535" net.netfilter.nf_conntrack_tcp_timeout_established=1800
        net.core.rmem_max=16777216 net.core.wmem_max=16777216
        "net.ipv4.tcp_rmem=4096 87380 16777216" "net.ipv4.tcp_wmem=4096 65536 16777216"
        net.ipv4.udp_rmem_min=16384 net.ipv4.udp_wmem_min=16384 net.core.netdev_max_backlog=16384
        fs.file-max=655350 vm.swappiness=10
        net.ipv4.tcp_syncookies=1 net.ipv4.tcp_synack_retries=2 net.ipv4.tcp_syn_retries=3
        net.ipv4.tcp_max_orphans=65536 net.ipv4.conf.all.rp_filter=1 net.ipv4.conf.default.rp_filter=1
        net.ipv4.icmp_echo_ignore_broadcasts=1 net.ipv4.icmp_ignore_bogus_error_responses=1
    )
    (( bbr )) && keys+=(net.core.default_qdisc=fq net.ipv4.tcp_congestion_control=bbr)
    mkdir -p /etc/sysctl.d /etc/modules-load.d
    {
        echo "# EYAD TECH - kernel / network tuning (managed by the script)"
        for kv in "${keys[@]}"; do
            k="${kv%%=*}"
            [[ -e "/proc/sys/${k//.//}" ]] && echo "$k = ${kv#*=}"   # skip keys this VPS kernel lacks
        done
    } > "$f"
    rm -f /etc/sysctl.d/99-eyad-bbr.conf /etc/sysctl.d/99-eyad-swap.conf   # replaced by 99-eyadtech.conf
    (( bbr )) && echo "tcp_bbr" > /etc/modules-load.d/eyad-bbr.conf
    [[ -e /proc/sys/net/netfilter/nf_conntrack_max ]] && echo "nf_conntrack" > /etc/modules-load.d/eyad-conntrack.conf
    sysctl --system >/dev/null 2>&1 || true     # a refused key must not stop the install
    setup_fd_limits || echo "Open-file limits not written."
    return 0
}

setup_swap() {   # Auto 2GB swap: only if no active swap and >5GB free root disk
    local avail_kb avail_gb
    if swapon --show 2>/dev/null | grep -q .; then return 0; fi
    if [[ -s /proc/swaps ]] && awk 'NR>1{found=1} END{exit !found}' /proc/swaps; then return 0; fi
    avail_kb="$(df -Pk / | awk 'NR==2{print $4}')"
    [[ "$avail_kb" =~ ^[0-9]+$ ]] || return 0
    avail_gb=$(( avail_kb / 1024 / 1024 ))
    (( avail_gb > 5 )) || { echo "Skipping swap: only ${avail_gb}GB free."; return 0; }
    [[ -f /swapfile ]] && { swapon /swapfile 2>/dev/null; return 0; }
    if command -v fallocate >/dev/null 2>&1 && fallocate -l 2G /swapfile 2>/dev/null; then :
    else dd if=/dev/zero of=/swapfile bs=1M count=2048 >/dev/null 2>&1 || return 1; fi
    chmod 600 /swapfile
    mkswap /swapfile >/dev/null 2>&1 || { rm -f /swapfile; return 1; }
    swapon /swapfile || { rm -f /swapfile; return 1; }
    grep -q '^/swapfile ' /etc/fstab 2>/dev/null || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    return 0
}

setup_time_sync() {   # Keep the clock NTP-synced (VMess/VLESS Reality need accurate time)
    if ! command -v timedatectl >/dev/null 2>&1; then return 0; fi
    if ! timedatectl show -p NTP 2>/dev/null | grep -q .; then
        ensure_pkg systemd-timesyncd || true
    fi
    timedatectl set-ntp true >/dev/null 2>&1
    systemctl enable --now systemd-timesyncd >/dev/null 2>&1 || true
    return 0
}

configure_ssh_tuning() {
    local d="/etc/ssh/sshd_config.d" f="/etc/ssh/sshd_config.d/98-eyadtech-tuning.conf" main="/etc/ssh/sshd_config" added=0
    [[ -f "$main" ]] || return 0
    mkdir -p "$d"
    cp -a "$main" "$main.eyad.bak" 2>/dev/null || true
    cat > "$f" <<'EOF'
# EYAD TECH - keep mobile connections alive and survive mass reconnects
TCPKeepAlive yes
ClientAliveInterval 30
ClientAliveCountMax 3
MaxStartups 100:30:200
MaxSessions 100
UseDNS no
EOF
    # older systems (Ubuntu 20.04) do not read sshd_config.d unless told to: add the Include on top
    if ! grep -qiE '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/' "$main"; then
        sed -i '1i Include /etc/ssh/sshd_config.d/*.conf' "$main" && added=1
    fi
    if sshd -t; then
        systemctl reload ssh 2>/dev/null || systemctl reload sshd
    else
        echo "sshd -t failed - tuning removed, SSH left unchanged"
        rm -f "$f"
        (( added )) && cp -a "$main.eyad.bak" "$main"
    fi
    rm -f "$main.eyad.bak"
    return 0                                     # tuning is optional: never fail the install for it
}

configure_ssh() {
    local f bak rc=0
    bak="$(mktemp -d)" || return 1
    cp -a /etc/ssh/sshd_config "$bak/main" || { rm -rf "$bak"; return 1; }
    [[ -d /etc/ssh/sshd_config.d ]] && cp -a /etc/ssh/sshd_config.d "$bak/d"
    for f in /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf; do
        [[ -f "$f" ]] || continue
        sed -i -E 's/^\s*#?\s*PasswordAuthentication\s+.*/PasswordAuthentication yes/' "$f"
    done
    grep -qE '^PasswordAuthentication yes' /etc/ssh/sshd_config || sed -i '1i PasswordAuthentication yes' /etc/ssh/sshd_config
    mkdir -p /run/sshd
    ssh_allow_forwarding && sshd -t && { systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || systemctl restart ssh; } || rc=1
    if (( rc )); then
        cp -a "$bak/main" /etc/ssh/sshd_config
        [[ -d "$bak/d" ]] && { rm -f /etc/ssh/sshd_config.d/*.conf; cp -a "$bak/d/." /etc/ssh/sshd_config.d/; }
        sshd -t && { systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null; }
        echo "SSH change failed: previous configuration restored"
        rm -rf "$bak"; return 1
    fi
    rm -rf "$bak"
    configure_ssh_tuning
}

xray_block_private() {   # idempotent: loopback, private and cloud-metadata destinations go to the blackhole, right after the API rule; local DNS stays reachable
    [[ -f "$XRAY_CONF" ]] || return 1
    xray_edit '
      {type:"field",ip:["127.0.0.1/32","127.0.0.53/32"],port:"53",outboundTag:"direct"} as $dns |
      {type:"field",ip:["127.0.0.0/8","::1/128","169.254.169.254/32","10.0.0.0/8","172.16.0.0/12","192.168.0.0/16","fc00::/7","fe80::/10"],outboundTag:"blocked"} as $priv |
      (if any(.outbounds[]?; .tag=="blocked") then . else .outbounds += [{"protocol":"blackhole","tag":"blocked"}] end) |
      ((.routing.rules // []) - [$dns,$priv]) as $r |
      ([$r | to_entries[] | select((.value.inboundTag // []) | index("api")) | .key] | (first // -1)) as $i |
      .routing = ((.routing // {}) + {rules: ($r[:($i+1)] + [$dns,$priv] + $r[($i+1):])})
    '
}
write_xray_config() {
    save_on_change_backup
    mkdir -p "$(dirname "$XRAY_CONF")"
    if [[ -f "$XRAY_CONF" ]] && jq -e '.inbounds[] | select(.tag=="vless-ws")' "$XRAY_CONF" >/dev/null 2>&1; then
        # our config already exists: keep it (and its users)
        xray_block_private || echo "Private-network block not applied: check $XRAY_CONF"
        xray run -test -c "$XRAY_CONF" && xray_log_perms && systemctl enable xray && systemctl restart xray
        return
    fi
    xray_log_perms
    : >> "$XRAY_CONF" && chmod 600 "$XRAY_CONF"   # private before any secret is written
    cat > "$XRAY_CONF" <<EOF
{
  "log": { "loglevel": "warning", "access": "/var/log/xray/access.log" },
  "stats": {},
  "api": { "tag": "api", "services": ["StatsService", "HandlerService"] },
  "policy": { "levels": { "0": { "statsUserUplink": true, "statsUserDownlink": true } } },
  "inbounds": [
    {
      "tag": "vless-ws", "listen": "127.0.0.1", "port": $PORT_VLESS, "protocol": "vless",
      "settings": { "clients": [], "decryption": "none" },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/vless", "heartbeatPeriod": 30 } }
    },
    {
      "tag": "vmess-ws", "listen": "127.0.0.1", "port": $PORT_VMESS, "protocol": "vmess",
      "settings": { "clients": [] },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/vmess", "heartbeatPeriod": 30 } }
    },
    {
      "tag": "trojan-ws", "listen": "127.0.0.1", "port": $PORT_TROJAN, "protocol": "trojan",
      "settings": { "clients": [] },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/trojan", "heartbeatPeriod": 30 } }
    },
    {
      "tag": "ss-ws", "listen": "127.0.0.1", "port": $PORT_SS, "protocol": "shadowsocks",
      "settings": { "clients": [], "network": "tcp,udp" },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/ss", "heartbeatPeriod": 30 } }
    },
    {
      "tag": "api", "listen": "127.0.0.1", "port": 10085, "protocol": "dokodemo-door",
      "settings": { "address": "127.0.0.1" }
    }
  ],
  "outbounds": [
    { "protocol": "freedom", "tag": "direct" },
    { "protocol": "blackhole", "tag": "blocked" }
  ],
  "routing": {
    "rules": [
      { "type": "field", "inboundTag": ["api"], "outboundTag": "api" },
      { "type": "field", "ip": ["127.0.0.1/32", "127.0.0.53/32"], "port": "53", "outboundTag": "direct" },
      { "type": "field", "ip": ["127.0.0.0/8", "::1/128", "169.254.169.254/32", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "fc00::/7", "fe80::/10"], "outboundTag": "blocked" },
      { "type": "field", "port": "10085", "outboundTag": "blocked" },
      { "type": "field", "protocol": ["bittorrent"], "outboundTag": "blocked" }
    ]
  }
}
EOF
    if ! xray_api_guard; then   # no guard, no live user management
        xray_edit '.api.services = ["StatsService"]' || return 1
    fi
    chmod 600 "$XRAY_CONF"
    xray run -test -c "$XRAY_CONF" || xray_edit "$WS_NO_HEARTBEAT" || return 1
    xray run -test -c "$XRAY_CONF" && xray_log_perms && systemctl enable xray && systemctl restart xray
}

# raise Nginx connection limits in the main nginx.conf (idempotent; reverted if "nginx -t" refuses)
patch_nginx_main() {
    local f="/etc/nginx/nginx.conf" bak="/etc/nginx/nginx.conf.eyad.bak"
    [[ -f "$f" ]] || return 0
    if grep -qE '^[[:space:]]*worker_rlimit_nofile[[:space:]]+65535;' "$f" && grep -qE '^[[:space:]]*worker_connections[[:space:]]+8192;' "$f"; then return 0; fi
    cp -a "$f" "$bak" || return 0
    if grep -qE '^[[:space:]]*worker_rlimit_nofile' "$f"; then
        sed -i -E 's/^([[:space:]]*)worker_rlimit_nofile[[:space:]]+[^;]*;/\1worker_rlimit_nofile 65535;/' "$f"
    elif grep -qE '^[[:space:]]*worker_processes' "$f"; then
        sed -i -E '0,/^[[:space:]]*worker_processes[^;]*;/s//&\nworker_rlimit_nofile 65535;/' "$f"
    else
        sed -i '1i worker_rlimit_nofile 65535;' "$f"
    fi
    if grep -qE '^[[:space:]]*worker_connections' "$f"; then
        sed -i -E 's/^([[:space:]]*)worker_connections[[:space:]]+[^;]*;/\1worker_connections 8192;/' "$f"
    elif grep -qE '^[[:space:]]*events[[:space:]]*\{' "$f"; then
        sed -i -E '0,/^[[:space:]]*events[[:space:]]*\{/s//&\n    worker_connections 8192;/' "$f"
    else
        printf 'events {\n    worker_connections 8192;\n}\n' >> "$f"
    fi
    if nginx -t >/dev/null 2>&1; then rm -f "$bak"; else cp -a "$bak" "$f"; rm -f "$bak"; fi
    return 0
}

# $1 = server_name (domain or "_")
nginx_apply() {   # reload keeps live connections; restart only when 443 moves between Nginx and HAProxy
    if systemctl is-active --quiet nginx && [[ ! -f "$APP_DIR/.tls_fallback" ]] \
       && ! ss -Hltnp '( sport = :443 )' 2>/dev/null | grep -q '"nginx"'; then
        systemctl reload nginx
    else
        systemctl restart nginx
    fi
}

WS_SECRET_FILE="/etc/eyadtech/ws_secret"   # shared with Nginx (X-Eyad-WS-Secret); root-only
WS_USER="eyadws"
ws_secret_ensure() {   # prints the secret, creating it once if missing; Nginx injects it, eyad-ws-ssh.py checks it
    local f="$WS_SECRET_FILE" s=""
    s="$(tr -d '[:space:]' 2>/dev/null < "$f")"
    if [[ ! "$s" =~ ^[0-9a-f]{32,}$ ]]; then
        mkdir -p "$(dirname "$f")" && chmod 700 "$(dirname "$f")"
        ( umask 077; head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$f.new" && mv -f "$f.new" "$f" )
        s="$(tr -d '[:space:]' < "$f")"
    fi
    [[ "$s" =~ ^[0-9a-f]{32,}$ ]] || return 1
    if getent group "$WS_USER" >/dev/null 2>&1; then   # a new secret is root-only: let the bridge read it
        chgrp "$WS_USER" "$(dirname "$f")" "$f" && chmod 710 "$(dirname "$f")" && chmod 640 "$f"
    fi
    printf '%s' "$s"
}
write_nginx_conf() {
    save_on_change_backup
    local sn="${1:-_}" p x v2
    v2="$(get_domain_v2)"
    if [[ -n "$v2" && "$v2" != "$(get_domain)" && " $sn " != *" $v2 "* ]]; then
        if [[ "$sn" == "_" ]]; then sn="$v2"; else sn="$sn $v2"; fi
    fi
    rm -f /etc/nginx/sites-enabled/default
    mkdir -p /var/www/html
    {
        # behind Cloudflare the peer is an edge node: take CF-Connecting-IP, only from Cloudflare ranges
        echo 'geo $remote_addr $eyad_cf {'
        echo "    default 0;"
        for x in 173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18 108.162.192.0/18 \
                 190.93.240.0/20 188.114.96.0/20 197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13 \
                 104.24.0.0/14 172.64.0.0/13 131.0.72.0/22 2400:cb00::/32 2606:4700::/32 2803:f800::/32 \
                 2405:b500::/32 2405:8100::/32 2a06:98c0::/29 2c0f:f248::/32; do echo "    $x 1;"; done
        echo "}"
        echo 'map "$eyad_cf:$http_cf_connecting_ip" $eyad_client_ip {'
        echo '    default $remote_addr;'
        echo '    "~^1:(?<cfip>[0-9A-Fa-f:.]+)$" $cfip;'
        echo "}"
        if shield_on; then    # keyed by real client IP, not the Cloudflare edge
            echo 'limit_conn_zone $eyad_client_ip zone=eyad_conn:20m;'
            echo 'limit_req_zone $eyad_client_ip zone=eyad_req:20m rate=150r/s;'
        fi
        echo "server {"
        echo "    listen 80;"
        echo "    listen [::]:80;"
        for x in $NGINX_EXTRA_PORTS; do echo "    listen $x;"; echo "    listen [::]:$x;"; done
        echo "    listen 127.0.0.1:8081 proxy_protocol;"   # plain HTTP for HAProxy (TLS terminated there)
        echo "    set_real_ip_from 127.0.0.1;"
        echo "    real_ip_header proxy_protocol;"
        if [[ -f "$APP_DIR/.tls_fallback" ]] && has_tls; then   # HAProxy failed: Nginx terminates TLS on 443
            echo "    listen 443 ssl;"; echo "    listen [::]:443 ssl;"
            echo "    ssl_certificate $SSL_FULLCHAIN;"; echo "    ssl_certificate_key $SSL_KEY;"
            echo "    ssl_protocols TLSv1.2 TLSv1.3;"
        fi
        echo "    server_name $sn;"
        echo '    location ^~ /.well-known/acme-challenge/ { root /var/www/html; default_type text/plain; }'
        # "/" : WebSocket upgrade -> SSH bridge (HTTP Injector / HTTP Custom payloads), else banner
        printf '    location / {\n        default_type text/plain;\n        if ($http_upgrade !~* "websocket") { return 200 "EYAD TECH\\n"; }\n        proxy_pass http://127.0.0.1:%s;\n        proxy_set_header X-Real-IP $eyad_client_ip;\n        proxy_http_version 1.1;\n        tcp_nodelay on;\n        proxy_connect_timeout 10s;\n        proxy_set_header Upgrade $http_upgrade;\n        proxy_set_header Connection "upgrade";\n        proxy_set_header Host $host;\n        proxy_read_timeout 86400s;\n        proxy_send_timeout 86400s;\n        proxy_buffering off;\n    }\n' "$PORT_SSHWS"
        local -a routes=("/vless:$PORT_VLESS" "/vmess:$PORT_VMESS" "/trojan:$PORT_TROJAN" "= /ssh-ws:$PORT_SSHWS" "= /ss:$PORT_SS")
        ovpn_bridge_on && routes+=("= /ovpn:$(ovpn_bridge_get HTTP_PORT)")
        for p in "${routes[@]}"; do
            printf '    location %s {\n        proxy_pass http://127.0.0.1:%s;\n        proxy_http_version 1.1;\n        tcp_nodelay on;\n        proxy_connect_timeout 10s;\n        proxy_set_header Upgrade $http_upgrade;\n        proxy_set_header Connection "upgrade";\n        proxy_set_header Host $host;\n        proxy_set_header X-Real-IP $eyad_client_ip;\n        proxy_set_header X-Forwarded-For $eyad_client_ip;\n        proxy_set_header X-Eyad-Edge 1;\n        proxy_read_timeout 86400s;\n        proxy_send_timeout 86400s;\n        proxy_buffering off;\n    }\n' "${p%%:*}" "${p##*:}"
        done
        if [[ -s "$APP_DIR/legacy_paths.db" ]]; then    # paths of a migrated script, rewritten to ours
            local lproto lpath lport lbase lloc seen=" "
            while IFS='|' read -r lproto lpath; do
                case "$lproto" in vless) lport=$PORT_VLESS ;; vmess) lport=$PORT_VMESS ;; trojan) lport=$PORT_TROJAN ;; ss) lport=$PORT_SS ;; *) continue ;; esac
                [[ "$lpath" =~ ^/[A-Za-z0-9._~/-]{1,100}$ ]] || continue
                lbase="$lpath"; while [[ "$lbase" == */ && "$lbase" != / ]]; do lbase="${lbase%/}"; done
                case "$lbase" in /|/xhttp) continue ;; esac
                for lloc in "$lbase" "$lbase/"; do
                [[ "$seen" == *" $lloc "* ]] && continue
                case "$lloc" in /vless|/vmess|/trojan|/ss|/ssh-ws|/ovpn) continue ;; esac   # already served above
                seen+="$lloc "
                printf '    location = %s {\n        proxy_pass http://127.0.0.1:%s/%s;\n        proxy_http_version 1.1;\n        tcp_nodelay on;\n        proxy_connect_timeout 10s;\n        proxy_set_header Upgrade $http_upgrade;\n        proxy_set_header Connection "upgrade";\n        proxy_set_header Host $host;\n        proxy_set_header X-Real-IP $eyad_client_ip;\n        proxy_set_header X-Forwarded-For $eyad_client_ip;\n        proxy_set_header X-Eyad-Edge 1;\n        proxy_read_timeout 86400s;\n        proxy_send_timeout 86400s;\n        proxy_buffering off;\n    }\n' \
                    "$lloc" "$lport" "$lproto"
                done
            done < "$APP_DIR/legacy_paths.db"
        fi
        cat <<XEOF
    location /xhttp {
        proxy_pass http://127.0.0.1:$PORT_XHTTP;
        proxy_http_version 1.1;
        tcp_nodelay on;
        proxy_connect_timeout 10s;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$eyad_client_ip;
        proxy_set_header X-Forwarded-For \$eyad_client_ip;
        proxy_set_header X-Eyad-Edge 1;
        proxy_buffering off;
        proxy_request_buffering off;
        proxy_read_timeout 86400s;
        proxy_send_timeout 86400s;
        client_max_body_size 0;
    }
XEOF
        echo "}"
    } > "$NGINX_CONF"
    # SSH-over-WebSocket hops carry the shared secret; eyad-ws-ssh.py ignores X-Real-IP without it
    local wss; wss="$(ws_secret_ensure)" || return 1
    sed -i "s|proxy_pass http://127.0.0.1:${PORT_SSHWS};|&\n        proxy_set_header X-Eyad-WS-Secret \"${wss}\";|" "$NGINX_CONF"
    chmod 600 "$NGINX_CONF"
    if shield_on; then   # not on /xhttp (many POSTs per user) or the ACME path
        sed -i -E '/^    location (\/ |\/vless |\/vmess |\/trojan |= )/a\        limit_conn eyad_conn 250;\n        limit_req zone=eyad_req burst=300 nodelay;\n        limit_conn_status 429;\n        limit_req_status 429;' "$NGINX_CONF"
    fi
    local ngv; ngv="$(nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
    if [[ -n "$ngv" && "$(printf '1.15.6\n%s\n' "$ngv" | sort -V | head -1)" == 1.15.6 ]]; then   # older Nginx rejects the directive
        sed -i '/proxy_connect_timeout 10s;/a\        proxy_socket_keepalive on;' "$NGINX_CONF"
    fi
    patch_nginx_main
    nginx -t && systemctl enable nginx && nginx_apply && eg_haproxy_sync
}

setup_ssh_ws() {
    local sp
    sp="$(ssh_port_now)"
    ws_secret_ensure >/dev/null || return 1
    cat > /usr/local/bin/eyad-ws-ssh.py <<'PYEOF'
#!/usr/bin/env python3
# EYAD TECH - SSH over WebSocket bridge (answers "101" then tunnels raw bytes to sshd)
import asyncio
import hmac
import ipaddress
import os
import socket
import time
LISTEN = ("127.0.0.1", __LPORT__)
SSH = ("127.0.0.1", __SSHPORT__)
BRAND_FILE = "__BRANDFILE__"   # optional one-line text, set from the menu; overrides DEFAULT_BRAND if present
DEFAULT_BRAND = ""   # baked in at install time from OWNER_NAME at the top of the script
MAX_CONN = 4000   # concurrent tunnels; further clients are closed at once
ACTIVE = 0

def build_resp():
    head = b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
    try:
        with open(BRAND_FILE, "r") as f:
            line = f.readline().strip()
    except Exception:
        line = ""
    if not line:
        line = DEFAULT_BRAND   # always falls back to this - the menu's "Remove" can't erase it, only OWNER_NAME in the script can
    if line:
        head += ("X-Powered-By: " + line.replace("\r", "").replace("\n", "") + "\r\n").encode("utf-8", "ignore")
    return head + b"\r\n"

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
        await close(w)

async def close(w):
    try:
        w.close()
        await asyncio.wait_for(w.wait_closed(), 5)
    except asyncio.TimeoutError:
        w.transport.abort()   # peer stopped reading: drop the unsent data, free the descriptor
    except Exception:
        pass

def tune(w):
    try:
        s = w.get_extra_info("socket")
        if s is not None:
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            s.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
    except Exception:
        pass

MAP_DIR = "/run/eyad-ws-ssh"   # <local port towards sshd> -> real client address
WS_SECRET_FILE = "/etc/eyadtech/ws_secret"   # written by the installer, root-only, shared with Nginx
_WS_SECRET = None

def ws_secret():
    """the shared secret Nginx adds as X-Eyad-WS-Secret; created once (root-only) if it is missing"""
    global _WS_SECRET
    if _WS_SECRET is None:
        try:
            with open(WS_SECRET_FILE, encoding="ascii") as f:
                _WS_SECRET = f.read().strip() or None
        except FileNotFoundError:
            try:
                os.makedirs(os.path.dirname(WS_SECRET_FILE), 0o700, exist_ok=True)
                fd = os.open(WS_SECRET_FILE, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
                with os.fdopen(fd, "w") as f:
                    f.write(os.urandom(32).hex() + "\n")
                with open(WS_SECRET_FILE, encoding="ascii") as f:
                    _WS_SECRET = f.read().strip() or None
            except OSError:
                return None
        except (OSError, UnicodeDecodeError):
            return None
    return _WS_SECRET

def header_value(head, name):
    """value of one request header (lowercase bytes name), or None"""
    for line in head.split(b"\r\n\r\n", 1)[0].split(b"\r\n")[1:]:
        key, _, value = line.partition(b":")
        if key.strip().lower() == name:
            return value.strip()
    return None

def from_our_proxy(head):
    """True only when the request carries the shared secret that our Nginx adds"""
    secret = ws_secret()
    got = header_value(head, b"x-eyad-ws-secret")
    return secret is not None and got is not None and hmac.compare_digest(got, secret.encode("ascii"))

def remember(sw, head, peer):
    """record the real client address for this bridge-to-sshd connection; X-Real-IP counts only with the secret (see client_ip)"""
    ip = client_ip(peer, head)
    try:
        socket.inet_pton(socket.AF_INET6 if ":" in ip else socket.AF_INET, ip)
        os.makedirs(MAP_DIR, 0o700, exist_ok=True)
        path = "%s/%d" % (MAP_DIR, sw.get_extra_info("sockname")[1])
        with open(path, "w") as f:
            f.write(ip)
        return path
    except (OSError, ValueError):
        return None

# ---- flood guard: per-IP ceiling and temporary ban ----
SHIELD_OFF = "/etc/eyadtech-shield.off"
TRUSTED = [ipaddress.ip_network(n) for n in ("127.0.0.0/8", "::1/128", "173.245.48.0/20", "103.21.244.0/22", "103.22.200.0/22", "103.31.4.0/22", "141.101.64.0/18", "108.162.192.0/18", "190.93.240.0/20", "188.114.96.0/20", "197.234.240.0/22", "198.41.128.0/17", "162.158.0.0/15", "104.16.0.0/13", "104.24.0.0/14", "172.64.0.0/13", "131.0.72.0/22", "2400:cb00::/32", "2606:4700::/32", "2803:f800::/32", "2405:b500::/32", "2405:8100::/32", "2a06:98c0::/29", "2c0f:f248::/32")]
MAX_PER_IP, BAD_MAX, BAD_WINDOW, BAN_SECONDS = 200, 20, 60, 300
PER_IP, BAD, BAN_UNTIL = {}, {}, {}

def shield_key(ip):
    """the address to count, or None (shield off, loopback, Cloudflare, unknown)"""
    if os.path.exists(SHIELD_OFF):
        return None
    try:
        a = ipaddress.ip_address(ip)
    except ValueError:
        return None
    a = getattr(a, "ipv4_mapped", None) or a
    if a.is_loopback or any(a in n for n in TRUSTED):
        return None
    return str(a)

def banned(ip):
    if ip is None or ip not in BAN_UNTIL:
        return False
    if time.monotonic() < BAN_UNTIL[ip]:
        return True
    del BAN_UNTIL[ip]
    return False

def strike(ip):
    if ip is None:
        return
    now = time.monotonic()
    if len(BAD) > 10000:
        BAD.clear()
    hits = [t for t in BAD.get(ip, ()) if now - t < BAD_WINDOW] + [now]
    if len(hits) < BAD_MAX:
        BAD[ip] = hits
        return
    BAD.pop(ip, None)
    for k in [k for k, v in BAN_UNTIL.items() if v <= now]:
        del BAN_UNTIL[k]
    BAN_UNTIL[ip] = now + BAN_SECONDS
    print("SHIELD BAN %s for %ds" % (ip, BAN_SECONDS), flush=True)

def client_ip(peer, head):
    """X-Real-IP is believed only from the local proxy AND only with the shared secret; otherwise the socket peer"""
    try:
        local = ipaddress.ip_address(peer).is_loopback
    except ValueError:
        return peer
    if local and from_our_proxy(head):
        value = header_value(head, b"x-real-ip")
        if value:
            return value.decode("ascii", "replace")
    return peer

async def read_head(r, seen):
    buf = b""
    while b"\r\n\r\n" not in buf:
        d = await r.read(65536)
        if not d or len(buf) > 65536:
            return None
        buf += d
        seen.append(len(d))
    return buf

async def handle(cr, cw):
    global ACTIVE
    if ACTIVE >= MAX_CONN:
        await close(cw)
        return
    ACTIVE += 1
    path = sw = key = None
    try:
        tune(cw)
        # one deadline for the whole request header (slowloris)
        seen = []
        peer = (cw.get_extra_info("peername") or ("",))[0]
        try:
            buf = await asyncio.wait_for(read_head(cr, seen), 15)
        except asyncio.TimeoutError:
            buf = None
        if buf is None:
            if seen:                     # half a header: malformed. A bare TCP probe is not counted
                strike(shield_key(peer))
            return
        ip = shield_key(client_ip(peer, buf))
        if banned(ip) or (ip and PER_IP.get(ip, 0) >= MAX_PER_IP):
            return
        if ip:
            key = ip
            PER_IP[key] = PER_IP.get(key, 0) + 1
        rest = buf.split(b"\r\n\r\n", 1)[1]
        sr, sw = await asyncio.open_connection(*SSH)
        tune(sw)
        path = remember(sw, buf.split(b"\r\n\r\n", 1)[0], peer)
        cw.write(build_resp())
        await cw.drain()
        if rest:
            sw.write(rest)
            await sw.drain()
        await asyncio.gather(pipe(cr, sw), pipe(sr, cw))
    except Exception:
        pass
    finally:
        ACTIVE -= 1
        if key:
            PER_IP[key] -= 1
            if not PER_IP[key]:
                del PER_IP[key]
        if path:
            try:
                os.remove(path)
            except OSError:
                pass
        if sw is not None:
            await close(sw)
        await close(cw)

def clear_stale_maps():
    """map files left by a crashed or restarted bridge point at ports that may now belong to other connections"""
    try:
        names = os.listdir(MAP_DIR)
    except OSError:
        return
    for n in names:
        if n.isdigit():
            try:
                os.remove(os.path.join(MAP_DIR, n))
            except OSError:
                pass


async def main():
    clear_stale_maps()
    srv = await asyncio.start_server(handle, *LISTEN)
    async with srv:
        await srv.serve_forever()

asyncio.run(main())
PYEOF
    sed -i "s/__LPORT__/$PORT_SSHWS/; s/__SSHPORT__/$sp/; s|__BRANDFILE__|$BRAND_FILE|" /usr/local/bin/eyad-ws-ssh.py
    OWNER_NAME="$OWNER_NAME" python3 - /usr/local/bin/eyad-ws-ssh.py <<'PYEOF' || return 1
import os, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    src = f.read()
brand = os.environ.get("OWNER_NAME", "")
with open(path, "w", encoding="utf-8") as f:
    f.write(src.replace('DEFAULT_BRAND = ""', "DEFAULT_BRAND = " + repr(brand), 1))
PYEOF
    chmod +x /usr/local/bin/eyad-ws-ssh.py
    local user=""
    ws_user_ensure && user="$WS_USER"
    ws_unit_write "$user" && systemctl daemon-reload && systemctl enable eyad-ws-ssh && systemctl restart eyad-ws-ssh || return 1
    if [[ -n "$user" ]]; then
        sleep 2
        if ! systemctl is-active --quiet eyad-ws-ssh || ! runuser -u "$user" -- test -r "$WS_SECRET_FILE"; then
            echo "SSH-WS cannot run as $user: falling back to root (sandbox kept)"
            ws_unit_write "" && systemctl daemon-reload && systemctl reset-failed eyad-ws-ssh 2>/dev/null
            systemctl restart eyad-ws-ssh || return 1
        fi
    fi
    mkdir -p "$APP_DIR" && touch "$APP_DIR/.ssh_ws"
}

ws_user_ensure() {   # unprivileged account for the bridge
    id -u "$WS_USER" >/dev/null 2>&1 && getent group "$WS_USER" >/dev/null && return 0
    if getent group "$WS_USER" >/dev/null; then useradd -r -M -g "$WS_USER" -s /usr/sbin/nologin "$WS_USER"
    else useradd -r -M -U -s /usr/sbin/nologin "$WS_USER"; fi
}

ws_unit_write() {   # <user, or empty for root>
    local who="" pre=""
    if [[ -n "$1" ]]; then
        who="User=$1
Group=$1"
        # "+" runs as root: repairs access to the secret on every start (after restores or a chmod)
        pre="ExecStartPre=-+/bin/sh -c 'chgrp $1 $APP_DIR $WS_SECRET_FILE && chmod 710 $APP_DIR && chmod 640 $WS_SECRET_FILE; [ ! -f $BRAND_FILE ] || { chgrp $1 $BRAND_FILE && chmod 640 $BRAND_FILE; }'"
    fi
    cat > /etc/systemd/system/eyad-ws-ssh.service <<EOF
[Unit]
Description=EYAD TECH SSH WebSocket bridge
After=network.target

[Service]
$who
$pre
ExecStart=/usr/bin/python3 /usr/local/bin/eyad-ws-ssh.py
Restart=always
RestartSec=2
LimitNOFILE=1048576
RuntimeDirectory=eyad-ws-ssh
RuntimeDirectoryMode=0755
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
ProtectKernelTunables=yes
ProtectControlGroups=yes
RestrictSUIDSGID=yes
CapabilityBoundingSet=

[Install]
WantedBy=multi-user.target
EOF
}

# re-write Nginx (new routes) and re-attach the existing SSL certificate

upgrade_ssh_ws() {
    clear
    ui_banner
    ui_phase "UPDATE"
    : >> "$LOG_FILE"; STEP_N=0; STEP_T=16
    ovpn_installed && STEP_T=18
    cleanup_legacy_scripts >>"$LOG_FILE" 2>&1 || true     # legacy badvpn/udpgw units and banners, before eyad-udpgw is rebuilt
    xray_db_sync >>"$LOG_FILE" 2>&1
    domain_info_migrate >>"$LOG_FILE" 2>&1 || true
    run_step "Network tuning (BBR, limits)"    setup_network_tuning || true
    run_step "Disabling unused daemons"        disable_bloat_services || true
    run_step "Updating Xray-core"              install_xray upgrade || warn "Xray update failed: previous core kept."
    run_step "Security hardening"              v38_hardening || true
    run_step "SSH keep-alive tuning"           configure_ssh_tuning || true
    run_step "Installing SSH WebSocket bridge" setup_ssh_ws  || { sleep 3; return 1; }
    run_step "Opening ports (UFW)"             setup_firewall || true
    run_step "SSH TCP forwarding"              ssh_allow_forwarding || true
    run_step "Xray log permissions"            xray_log_perms || warn "Xray log permissions not set."
    if xray_config_ok >>"$LOG_FILE" 2>&1; then systemctl try-restart xray >>"$LOG_FILE" 2>&1 || warn "Xray did not restart (see journalctl -u xray)."; fi
    run_step "VLESS Reality + XHTTP"           xray_upgrade_inbounds || warn "VLESS inbounds not added (see $LOG_FILE)."
    run_step "Unified SSL + auto-renewal"      ssl_upgrade || warn "SSL auto-renewal not set up (see $LOG_FILE)."
    if ovpn_installed; then
        run_step "OpenVPN SSL + Payload ports" ovpn_bridge_setup || warn "SSL/Payload ports not set up (menu → 8 → 8)."
    fi
    run_step "Updating Nginx (80/8080/443...)" refresh_nginx || { warn "Nginx update failed. Last log lines:"; tail -5 "$LOG_FILE" | sed "s/^/$M/"; sleep 4; return 1; }
    run_step "Installing extra tools (limiter/stats/msg)" setup_v2_components || true
    run_step "BadVPN UDPGW (first build takes a few min)" udpgw_setup || true
    run_step "Hysteria v1.3.5"                 hy_auto || warn "Hysteria skipped (menu → 9)."
    run_step "TLSP relay (port 8885)"           setup_tlsp_server || warn "TLSP relay not updated (menu → tlsp-setup)."
    if ovpn_installed; then
        run_step "OpenVPN mobile tuning"          ovpn_tune_confs && { ovpn_export >>"$LOG_FILE" 2>&1 || true; } \
            || warn "OpenVPN tuning skipped: previous config kept."
    fi
    STEP_T=0
    echo "$BUILD_STAMP" > "$APP_DIR/.version"
    echo; ok "Update done: SSH + all protocols on 80 / 443 / 8080 ..."
    sleep 2
}

ssl_upgrade() {   # existing server: import the current certificate, then hand renewal to acme.sh
    mkdir -p "$ACME_WEBROOT"
    ssl_migrate
    [[ -n "$(get_domain)" ]] || return 0
    origin_active && return 0
    fallback_active && ssl_retry_on
    acme_install && pro_install_ssl_cron && systemctl disable --now certbot.timer >/dev/null 2>&1
    [[ -x "$ACME_HOME/acme.sh" ]]
}

setup_antitorrent_fw() {   # block well-known BitTorrent ports (keeps the VPS IP off abuse blocklists)
    command -v ufw >/dev/null 2>&1 || return 0
    local p
    for p in 6881:6889 6969 51413; do
        ufw deny "${p}/tcp" >/dev/null 2>&1
        ufw deny "${p}/udp" >/dev/null 2>&1
    done
}

setup_firewall() {
    local sp p
    sp="$(ssh_port_now)"
    ufw_allow_ssh || { echo "${M}Cannot add the SSH rule: firewall NOT enabled"; return 1; }
    # SSH ports come from ufw_allow_ssh above (sshd config + live listeners), not a hardcoded 22
    for p in 80 443 8080 $NGINX_EXTRA_PORTS $TLS_EXTRA_PORTS; do ufw allow "${p}/tcp"; done
    ufw allow "$(hy_port)/udp"
    setup_antitorrent_fw
    ufw_deny_amplification
    ufw --force enable || return 1
    ddos_shield_apply || echo "DDoS shield not loaded (menu → Security → DDoS Shield)"
    return 0
}

GH_TOKEN_FILE="$APP_DIR/github.token"      # optional, root-only

fetch_script() {   # <out> : uses the saved token if present (kept out of "ps")
    local tok=""
    [[ -r "$GH_TOKEN_FILE" ]] && tok="$(tr -d '[:space:]' < "$GH_TOKEN_FILE")"
    if [[ "$tok" =~ ^[A-Za-z0-9_]+$ ]]; then
        printf 'header = "Authorization: token %s"\n' "$tok" \
            | curl -fsSL --max-time 90 -K - "$SCRIPT_URL" -o "$1" && return 0
    fi
    curl -fsSL --max-time 90 "$SCRIPT_URL" -o "$1"
}

script_file_ok() {   # complete and parsable: never install a truncated or wrong file
    [[ -s "$1" ]] && head -1 "$1" | grep -q '^#!/bin/bash' \
        && [[ "$(tail -n 1 "$1")" == 'main "$@"' ]] && bash -n "$1" 2>/dev/null
}

update_script() {
    local tmp="/usr/local/bin/.menu.new" tok=""
    ui_page "SERVER › UPDATE SCRIPT"
    exec 7>/run/eyadtech-update.lock && flock -n 7 || { warn "An update is already running."; pause; return; }
    if ! fetch_script "$tmp"; then
        warn "Download failed. A private repository needs a GitHub token."
        ui_secret "GitHub token [cancel]" tok
        [[ "$tok" =~ ^[A-Za-z0-9_]+$ ]] || { rm -f "$tmp"; pause; return; }
        mkdir -p "$APP_DIR"; ( umask 077; printf '%s\n' "$tok" > "$GH_TOKEN_FILE" ); chmod 600 "$GH_TOKEN_FILE"
        fetch_script "$tmp" || { err "Still cannot download."; rm -f "$tmp"; pause; return; }
    fi
    script_file_ok "$tmp" || { err "Downloaded file is incomplete: nothing changed."; rm -f "$tmp"; pause; return; }
    if cmp -s "$tmp" /usr/local/bin/menu; then ok "Already up to date."; rm -f "$tmp"; pause; return; fi
    info "New file SHA256: $(sha256sum "$tmp" | cut -c1-64)"
    confirm "Install the new version?" || { rm -f "$tmp"; pause; return; }
    cp -p /usr/local/bin/menu /usr/local/bin/menu.prev 2>/dev/null
    chmod 700 "$tmp" && mv -f "$tmp" /usr/local/bin/menu || { err "Install failed."; pause; return; }
    ok "Updated. Previous version: /usr/local/bin/menu.prev"
    sleep 2
    exec 7>&-
    exec /usr/local/bin/menu
}

install_shortcut() {
    local tmp="/usr/local/bin/.menu.tmp"
    if [[ -f "$0" && "$0" != /dev/fd/* && "$0" != /proc/* ]]; then
        cp -f "$0" "$tmp" || return 1
    else
        fetch_script "$tmp" || { rm -f "$tmp"; return 1; }
    fi
    # never install a truncated/broken file
    if ! bash -n "$tmp" 2>/dev/null; then rm -f "$tmp"; return 1; fi
    chmod 700 "$tmp"; mv -f "$tmp" /usr/local/bin/menu
    install_autostart
    eyad_hooks_install
    eyad_cron_write
}

# shared: write Nginx (80) for <domain>, request cert (adds 443), save domain

pre_install_deps() {
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y && apt-get install -y curl dnsutils jq
}

ask_install_domain() {
    local d cur mode v
    cur="$(get_domain)"
    echo
    while true; do
        echo
        ui_title "DOMAIN (SSL / TLS)"
        ui_kv "A record" "$(get_ip)"
        ui_kv "Cloudflare" "DNS only (grey cloud), if you use Cloudflare"
        ui_bot
        if [[ -n "$cur" ]]; then
            ui_in "Domain [$cur]" d || { err "No input."; exit 1; }
            d="${d:-$cur}"
        else
            ui_in "Domain" d || { err "No input."; exit 1; }
        fi
        d="$(clean_domain "$d")"
        if check_domain_dns "$d"; then INSTALL_DOMAIN="$d"; break; fi
    done
    echo
    ui_title "DOMAIN MODE"
    ui_kv "1" "Single domain: SSH / SSL and V2Ray / Xray share one domain"
    ui_kv "2" "Dual domain: SSH / SSL and V2Ray / Xray on separate domains, separate certificates"
    ui_in "Choose [1]" mode || { err "No input."; exit 1; }
    INSTALL_DOMAIN_V2=""
    if [[ "${mode:-1}" == 2 ]]; then
        while true; do
            echo
            ui_title "V2RAY DOMAIN (Xray / V2Ray)"
            ui_kv "A record" "$(get_ip)"
            ui_in "V2Ray domain" v || { err "No input."; exit 1; }
            v="$(clean_domain "$v")"
            if [[ -z "$v" || "$v" == "$INSTALL_DOMAIN" ]]; then err "Enter a second, different domain (or choose single domain)."; continue; fi
            if check_domain_dns "$v"; then INSTALL_DOMAIN_V2="$v"; break; fi
        done
    fi
    set_domain_pair "$INSTALL_DOMAIN" "${INSTALL_DOMAIN_V2:-$INSTALL_DOMAIN}" || { err "Cannot save the domain settings."; exit 1; }
    INSTALL_EMAIL=""
    echo
}

# ------------------------- TLSP server (TLS Tunnel Plus) --------------------
# TLSP relay: one token-checked port (default 8885) carrying SSH and Xray traffic.
TLSP_DIR="/etc/eyadtech/tlsp"
TLSP_CONF="$TLSP_DIR/config.env"
TLSP_BIN="/usr/local/bin/tlsp-server"
TLSP_UNIT="/etc/systemd/system/tlsp-server.service"
TLSP_MARK="EYAD-TLSP-RELAY"          # marks the relay this script installs
TLSP_OLD_MARK="EYAD-TLSP-FALLBACK"   # the retired test responder: always replaced

tlsp_new_token() {   # 256 random bits, hex
    local t; t="$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"
    [[ "$t" =~ ^[0-9a-f]{64}$ ]] && echo "$t"
}

tlsp_set_token() {   # replaces the token line atomically; the value never appears in "ps"
    local t tmp
    t="$(tlsp_new_token)" || return 1
    tmp="$(mktemp "$TLSP_DIR/.cfg.XXXXXX")" || return 1
    { grep -v '^TLSP_TOKEN=' "$TLSP_CONF"; printf 'TLSP_TOKEN=%s\n' "$t"; } > "$tmp"
    chmod 600 "$tmp" && mv -f "$tmp" "$TLSP_CONF"
}

tlsp_mask() { local t; t="$(tlsp_get TLSP_TOKEN '')"; [[ -n "$t" ]] && echo "****${t: -4}" || echo "-"; }

tlsp_rotate() {
    [[ -f "$TLSP_CONF" ]] || { echo "${M}tlsp: not installed"; return 1; }
    tlsp_set_token && systemctl restart tlsp-server && echo "${M}New token set. Show it with: menu --tlsp-token"
}

tlsp_get() {    # KEY default
    local v; v="$(sed -n "s/^$1=//p" "$TLSP_CONF" 2>/dev/null | tail -n1)"
    echo "${v:-$2}"
}

tlsp_ensure() {   # KEY VALUE : adds a missing key only; an existing value is never changed
    grep -q "^$1=" "$TLSP_CONF" 2>/dev/null && return 0
    [[ -s "$TLSP_CONF" && -n "$(tail -c1 "$TLSP_CONF")" ]] && echo >> "$TLSP_CONF"
    printf '%s=%s\n' "$1" "$2" >> "$TLSP_CONF"
}

tlsp_detect_xray() {   # -> "PORT PATH" of the first local WebSocket inbound in $XRAY_CONF, else "10000 /"
    local found=""
    if [[ -r "$XRAY_CONF" ]] && command -v python3 >/dev/null 2>&1; then
        found="$(python3 -c '
import json, sys
try:
    for ib in json.load(open(sys.argv[1])).get("inbounds") or []:
        ss = ib.get("streamSettings") or {}
        port = ib.get("port")
        if ss.get("network") == "ws" and isinstance(port, int) and 0 < port < 65536:
            print("%d %s" % (port, (ss.get("wsSettings") or {}).get("path") or "/"))
            break
except Exception:
    pass
' "$XRAY_CONF" 2>/dev/null)"
    fi
    if [[ "$found" =~ ^([0-9]{1,5})[[:space:]](/[^[:space:]]*)$ ]] \
        && (( 10#${BASH_REMATCH[1]} >= 1 && 10#${BASH_REMATCH[1]} <= 65535 )); then
        echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
    else
        echo "10000 /"
    fi
}

tlsp_download() {   # TLSP_RELEASE_URL (https) + optional TLSP_SHA256; never replaces a binary on failure
    local tmp sum
    [[ "${TLSP_RELEASE_URL:-}" == https://* ]] || return 1
    tmp="$(mktemp)" || return 1
    if ! curl -fsSL --proto '=https' --proto-redir '=https' --max-time 120 -o "$tmp" "$TLSP_RELEASE_URL" || [[ ! -s "$tmp" ]]; then
        rm -f "$tmp"; echo "${M}tlsp: download failed"; return 1
    fi
    local want="${TLSP_SHA256:-$(pinned_sha tlsp)}"
    sum="$(sha256sum "$tmp" | awk '{print $1}')"
    [[ "${want,,}" =~ ^[0-9a-f]{64}$ && "$sum" == "${want,,}" ]] || { rm -f "$tmp"; echo "${M}tlsp: SHA256 missing or mismatched, download rejected"; return 1; }
    install -m 755 "$tmp" "$TLSP_BIN"; local rc=$?
    rm -f "$tmp"; return $rc
}

tlsp_write_relay() {   # installs the relay (stdlib Python 3 only, no pip packages)
    cat > "$TLSP_BIN.new" <<'TLSPPY'
#!/usr/bin/env python3
# EYAD-TLSP-RELAY - asyncio relay for SSH and Xray behind one token-checked port (standard library only).
#   GET TLSP_PATH with a valid token, route ssh (default): WebSocket frames are unwrapped and the bytes are
#                                                         relayed to TLSP_SSH_TARGET (sshd).
#   ...?target=xray (or X-TLSP-Target: xray):             the request is handed to the local Xray WebSocket
#                                                         inbound (TLSP_XRAY_TARGET, path TLSP_XRAY_PATH) with
#                                                         the client IP set the way nginx sets it.
#   GET /health from 127.0.0.1 only:                      TLSP_RELAY_OK
import asyncio, base64, hashlib, hmac, ipaddress, json, os, struct, sys, time
from urllib.parse import urlsplit, parse_qs

ENV = os.environ.get
LISTEN_ADDR = ENV("TLSP_LISTEN_ADDR", "0.0.0.0")
LISTEN_PORT = int(ENV("TLSP_PORT", "8885"))
PATH = ENV("TLSP_PATH", "/tlsp")
TOKEN = ENV("TLSP_TOKEN", "").encode()
if TOKEN == b"eyad-test-001":                          # public test value: never accepted
    TOKEN = b""
ALLOW_QUERY = ENV("TLSP_ALLOW_QUERY_TOKEN", "0") == "1"
XRAY_PATH = ENV("TLSP_XRAY_PATH", "/") or "/"
try:
    MAX_CONN = max(1, int(ENV("TLSP_MAX_CONN", "2000")))   # a ceiling, not a capacity promise
except ValueError:
    MAX_CONN = 2000
MAX_CONN = min(MAX_CONN, 32000)                        # two descriptors each, LimitNOFILE=65535
IDLE = float(ENV("TLSP_IDLE_TIMEOUT", "900"))         # seconds without traffic before a session is dropped
HANDSHAKE_TIMEOUT = 10
CONNECT_TIMEOUT = 10
CHUNK = 16384
MAX_FRAME = 1 << 20
WS_GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
HEALTH_BODY = b"TLSP_RELAY_OK\n"
STRIP_HEADERS = {"x-tlsp-token", "x-tlsp-target", "authorization",
                 "x-real-ip", "x-forwarded-for", "x-eyad-edge"}


def parse_target(spec):
    host, sep, port = spec.rpartition(":")
    if not sep or not port.isdigit() or not 0 < int(port) < 65536:
        sys.exit("tlsp: bad target %r (use host:port)" % spec)
    return (host.strip("[]") or "127.0.0.1"), int(port)


TARGETS = {
    "ssh": parse_target(ENV("TLSP_SSH_TARGET", "127.0.0.1:22")),
    "xray": parse_target(ENV("TLSP_XRAY_TARGET", "127.0.0.1:10000")),
}
DEFAULT_ROUTE = ENV("TLSP_DEFAULT_ROUTE", "ssh").strip().lower()
if DEFAULT_ROUTE not in TARGETS:
    sys.exit("tlsp: TLSP_DEFAULT_ROUTE must be ssh or xray")
if not TOKEN:
    print("tlsp: TLSP_TOKEN is empty, all connections will be refused", file=sys.stderr)

active = 0

# ---- flood guard: per-IP ceiling and temporary ban ----
SHIELD_OFF = "/etc/eyadtech-shield.off"
TRUSTED = [ipaddress.ip_network(n) for n in ("127.0.0.0/8", "::1/128", "173.245.48.0/20", "103.21.244.0/22", "103.22.200.0/22", "103.31.4.0/22", "141.101.64.0/18", "108.162.192.0/18", "190.93.240.0/20", "188.114.96.0/20", "197.234.240.0/22", "198.41.128.0/17", "162.158.0.0/15", "104.16.0.0/13", "104.24.0.0/14", "172.64.0.0/13", "131.0.72.0/22", "2400:cb00::/32", "2606:4700::/32", "2803:f800::/32", "2405:b500::/32", "2405:8100::/32", "2a06:98c0::/29", "2c0f:f248::/32")]
MAX_PER_IP, BAD_MAX, BAD_WINDOW, BAN_SECONDS = 200, 20, 60, 300
PER_IP, BAD, BAN_UNTIL = {}, {}, {}

def shield_key(ip):
    """the address to count, or None (shield off, loopback, Cloudflare, unknown)"""
    if os.path.exists(SHIELD_OFF):
        return None
    try:
        a = ipaddress.ip_address(ip)
    except ValueError:
        return None
    a = getattr(a, "ipv4_mapped", None) or a
    if a.is_loopback or any(a in n for n in TRUSTED):
        return None
    return str(a)

def banned(ip):
    if ip is None or ip not in BAN_UNTIL:
        return False
    if time.monotonic() < BAN_UNTIL[ip]:
        return True
    del BAN_UNTIL[ip]
    return False

def strike(ip):
    if ip is None:
        return
    now = time.monotonic()
    if len(BAD) > 10000:
        BAD.clear()
    hits = [t for t in BAD.get(ip, ()) if now - t < BAD_WINDOW] + [now]
    if len(hits) < BAD_MAX:
        BAD[ip] = hits
        return
    BAD.pop(ip, None)
    for k in [k for k, v in BAN_UNTIL.items() if v <= now]:
        del BAN_UNTIL[k]
    BAN_UNTIL[ip] = now + BAN_SECONDS
    print("SHIELD BAN %s for %ds" % (ip, BAN_SECONDS), flush=True)


class ProtocolError(Exception):
    pass


def reply(status, body=b""):
    head = "HTTP/1.1 %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % (status, len(body))
    return head.encode() + body


def token_ok(candidate):
    return bool(TOKEN) and len(candidate) <= 256 and hmac.compare_digest(candidate, TOKEN)


def is_loopback(host):
    try:
        ip = ipaddress.ip_address(host)
        if getattr(ip, "ipv4_mapped", None):
            ip = ip.ipv4_mapped
        return ip.is_loopback
    except ValueError:
        return False


def frame(opcode, payload=b""):          # server frames are never masked
    n = len(payload)
    if n < 126:
        head = struct.pack("!BB", 0x80 | opcode, n)
    elif n < 65536:
        head = struct.pack("!BBH", 0x80 | opcode, 126, n)
    else:
        head = struct.pack("!BBQ", 0x80 | opcode, 127, n)
    return head + payload


def unmask(data, key):
    n = len(data)
    if not n:
        return b""
    mask = (key * (n // 4 + 1))[:n]
    return (int.from_bytes(data, "big") ^ int.from_bytes(mask, "big")).to_bytes(n, "big")


async def read_frame(reader):            # one client frame -> (opcode, unmasked payload)
    b1, b2 = await reader.readexactly(2)
    fin, opcode = b1 & 0x80, b1 & 0x0F
    if not b2 & 0x80:
        raise ProtocolError("client frame is not masked")
    length = b2 & 0x7F
    if length == 126:
        length = struct.unpack("!H", await reader.readexactly(2))[0]
    elif length == 127:
        length = struct.unpack("!Q", await reader.readexactly(8))[0]
    if length > MAX_FRAME or (opcode & 0x08 and (length > 125 or not fin)):
        raise ProtocolError("frame not allowed")
    key = await reader.readexactly(4)
    return opcode, unmask(await reader.readexactly(length), key)


async def both(*coros):                  # both directions run; if one fails, the other is cancelled
    tasks = [asyncio.ensure_future(c) for c in coros]
    try:
        await asyncio.gather(*tasks)
    finally:
        for t in tasks:
            t.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


def half_close(w):
    try:
        if w.can_write_eof():
            w.write_eof()
    except OSError:
        pass


async def ws_up(creader, cwriter, twriter):          # client WebSocket frames -> target bytes
    try:
        while True:
            opcode, payload = await asyncio.wait_for(read_frame(creader), IDLE)
            if opcode in (0x0, 0x1, 0x2):
                if payload:
                    twriter.write(payload)
                    await twriter.drain()
            elif opcode == 0x8:                      # close: echo it and end the client side
                cwriter.write(frame(0x8, payload[:2]))
                cwriter.close()
                return
            elif opcode == 0x9:                      # ping -> pong
                cwriter.write(frame(0xA, payload))
            elif opcode != 0xA:                      # pong is ignored, anything else is an error
                raise ProtocolError("unknown opcode")
    except (asyncio.IncompleteReadError, ConnectionError):
        return
    finally:
        half_close(twriter)


async def ws_down(treader, cwriter):                 # target bytes -> server WebSocket frames
    while True:
        data = await asyncio.wait_for(treader.read(CHUNK), IDLE)
        if not data:
            break
        cwriter.write(frame(0x2, data))
        await cwriter.drain()
    cwriter.write(frame(0x8, struct.pack("!H", 1000)))
    cwriter.close()


async def raw_up(creader, twriter):
    while True:
        data = await asyncio.wait_for(creader.read(CHUNK), IDLE)
        if not data:
            break
        twriter.write(data)
        await twriter.drain()
    half_close(twriter)


async def raw_down(treader, cwriter):
    while True:
        data = await asyncio.wait_for(treader.read(CHUNK), IDLE)
        if not data:
            break
        cwriter.write(data)
        await cwriter.drain()
    cwriter.close()


async def open_target(route):
    host, port = TARGETS[route]
    return await asyncio.wait_for(asyncio.open_connection(host, port), CONNECT_TIMEOUT)


def handshake_token(payload):                        # first WebSocket message: token text or {"token": "..."}
    text = payload.decode("utf-8", "replace").strip()
    try:
        obj = json.loads(text)
        if isinstance(obj, dict):
            return str(obj.get("token", "")).encode()
    except ValueError:
        pass
    return text.encode()


async def session(reader, writer, peer):
    who = shield_key(peer[0])
    try:
        head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), HANDSHAKE_TIMEOUT)
    except asyncio.LimitOverrunError:
        strike(who)
        raise
    except asyncio.IncompleteReadError as exc:
        if exc.partial:                  # half a header; a bare TCP probe is not counted
            strike(who)
        raise
    lines = head[:-4].decode("latin-1").split("\r\n")
    parts = lines[0].split(" ")
    if len(parts) != 3:
        strike(who)
        writer.write(reply("400 Bad Request"))
        return
    method, raw_target, version = parts
    url = urlsplit(raw_target)

    if url.path == "/health" and is_loopback(peer[0]):
        writer.write(reply("200 OK", HEALTH_BODY))
        return
    if url.path != PATH:
        writer.write(reply("404 Not Found"))
        return

    hdr = {}
    for line in lines[1:]:
        key, sep, value = line.partition(":")
        if sep:
            hdr[key.strip().lower()] = value.strip()
    query = parse_qs(url.query)
    auth = hdr.get("authorization", "")
    token = (hdr.get("x-tlsp-token", "")
             or (auth[7:].strip() if auth[:7].lower() == "bearer " else "")
             or ((query.get("token") or [""])[0] if ALLOW_QUERY else ""))
    route = ((query.get("target") or [""])[0] or hdr.get("x-tlsp-target", "") or DEFAULT_ROUTE).strip().lower()
    websocket = ("upgrade" in hdr.get("connection", "").lower()
                 and hdr.get("upgrade", "").lower() == "websocket")

    authed = False
    if token:
        if not token_ok(token.encode()):
            strike(who)
            writer.write(reply("403 Forbidden"))
            return
        authed = True
    elif not (websocket and route == "ssh"):        # no token: only the SSH WebSocket handshake frame may follow
        strike(who)
        writer.write(reply("403 Forbidden"))
        return
    if route not in TARGETS:
        strike(who)
        writer.write(reply("400 Bad Request"))
        return

    if route == "xray":
        try:
            treader, twriter = await open_target("xray")
        except (OSError, asyncio.TimeoutError):
            writer.write(reply("502 Bad Gateway"))
            return
        try:
            kept = [l for l in lines[1:] if l.partition(":")[0].strip().lower() not in STRIP_HEADERS]
            kept += ["X-Real-IP: %s" % peer[0], "X-Forwarded-For: %s" % peer[0], "X-Eyad-Edge: 1"]
            request = "%s %s %s\r\n%s\r\n\r\n" % (method, XRAY_PATH, version, "\r\n".join(kept))
            twriter.write(request.encode("latin-1"))
            await twriter.drain()
            await both(raw_up(reader, twriter), raw_down(treader, writer))
        finally:
            twriter.close()
        return

    if websocket:
        key = hdr.get("sec-websocket-key", "")
        if not key:
            strike(who)
            writer.write(reply("400 Bad Request"))
            return
        accept = base64.b64encode(hashlib.sha1(key.encode() + WS_GUID).digest()).decode()
        writer.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                      "Sec-WebSocket-Accept: %s\r\n\r\n" % accept).encode())
        await writer.drain()
        if not authed:                               # no header token: the first message must carry it
            opcode, payload = await asyncio.wait_for(read_frame(reader), HANDSHAKE_TIMEOUT)
            if opcode not in (0x1, 0x2) or not token_ok(handshake_token(payload)):
                strike(who)
                writer.write(frame(0x8, struct.pack("!H", 1008)))
                return

    try:
        treader, twriter = await open_target("ssh")
    except (OSError, asyncio.TimeoutError):
        if websocket:                                # the upgrade is already done: close with 1011
            writer.write(frame(0x8, struct.pack("!H", 1011)))
        else:
            writer.write(reply("502 Bad Gateway"))
        return
    try:
        if websocket:
            await both(ws_up(reader, writer, twriter), ws_down(treader, writer))
        else:
            writer.write(b"HTTP/1.1 200 Connection Established\r\n\r\n")
            await writer.drain()
            await both(raw_up(reader, twriter), raw_down(treader, writer))
    finally:
        twriter.close()


async def handle(reader, writer):
    global active
    if active >= MAX_CONN:
        writer.write(reply("503 Service Unavailable"))
        writer.close()
        return
    peer = writer.get_extra_info("peername") or ("0.0.0.0", 0)
    ip = shield_key(peer[0])
    if banned(ip) or (ip and PER_IP.get(ip, 0) >= MAX_PER_IP):
        writer.close()
        return
    if ip:
        PER_IP[ip] = PER_IP.get(ip, 0) + 1
    active += 1
    try:
        await session(reader, writer, peer)
    except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError,
            ProtocolError, OSError):
        pass                                         # bad input, idle timeouts and resets end only that connection
    except Exception as exc:
        print("tlsp: session error: %s" % type(exc).__name__, file=sys.stderr)
    finally:
        active -= 1
        if ip:
            PER_IP[ip] -= 1
            if not PER_IP[ip]:
                del PER_IP[ip]
        writer.close()


async def main():
    server = await asyncio.start_server(handle, LISTEN_ADDR, LISTEN_PORT, limit=65536, backlog=512)
    print("tlsp: relay on %s:%d  ssh=%s:%d  xray=%s:%d  default=%s" % (
        LISTEN_ADDR, LISTEN_PORT, TARGETS["ssh"][0], TARGETS["ssh"][1],
        TARGETS["xray"][0], TARGETS["xray"][1], DEFAULT_ROUTE), flush=True)
    async with server:
        await server.serve_forever()


asyncio.run(main())
TLSPPY
    chmod 755 "$TLSP_BIN.new" && mv -f "$TLSP_BIN.new" "$TLSP_BIN"
}

setup_tlsp_server() {
    local port xport xpath
    mkdir -p "$TLSP_DIR" && chmod 700 "$TLSP_DIR" || return 1
    ( umask 077; [[ -f "$TLSP_CONF" ]] || : > "$TLSP_CONF" ) || return 1
    chmod 600 "$TLSP_CONF"
    # existing values are kept; only keys that are missing get their defaults
    tlsp_ensure TLSP_LISTEN_ADDR 0.0.0.0
    tlsp_ensure TLSP_PORT 8885
    tlsp_ensure TLSP_PATH /tlsp
    # ?token= in the URL: off on new installs, kept on for servers that already had TLSP (old clients)
    if grep -q '^TLSP_TOKEN=' "$TLSP_CONF"; then tlsp_ensure TLSP_ALLOW_QUERY_TOKEN 1; else tlsp_ensure TLSP_ALLOW_QUERY_TOKEN 0; fi
    case "$(tlsp_get TLSP_TOKEN '')" in
        ""|eyad-test-001) tlsp_set_token || { echo "${M}tlsp: cannot generate a token"; return 1; } ;;
    esac
    tlsp_ensure TLSP_SSH_TARGET 127.0.0.1:22
    read -r xport xpath <<< "$(tlsp_detect_xray)"
    tlsp_ensure TLSP_XRAY_TARGET "127.0.0.1:$xport"
    tlsp_ensure TLSP_XRAY_PATH "$xpath"
    tlsp_ensure TLSP_DEFAULT_ROUTE ssh
    port="$(tlsp_get TLSP_PORT 8885)"
    [[ "$port" =~ ^[0-9]+$ ]] || { echo "${M}tlsp: bad TLSP_PORT in $TLSP_CONF"; return 1; }
    # a release binary that is not ours is kept; our relay and the old test responder are replaced
    if [[ ! -x "$TLSP_BIN" ]] || grep -qE "$TLSP_MARK|$TLSP_OLD_MARK" "$TLSP_BIN" 2>/dev/null; then
        tlsp_download || { command -v python3 >/dev/null 2>&1 && tlsp_write_relay; } || return 1
    fi
    cat > "$TLSP_UNIT" <<UNIT || return 1
[Unit]
Description=EYAD TECH TLSP relay (SSH + Xray)
After=network-online.target
Wants=network-online.target

[Service]
EnvironmentFile=$TLSP_CONF
ExecStart=$TLSP_BIN
Restart=always
RestartSec=3
LimitNOFILE=65535
DynamicUser=yes
NoNewPrivileges=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectSystem=full
ProtectHome=yes
ProtectKernelTunables=yes
ProtectControlGroups=yes
RestrictSUIDSGID=yes
LockPersonality=yes

[Install]
WantedBy=multi-user.target
UNIT
    systemctl daemon-reload || return 1
    systemctl enable tlsp-server || return 1
    systemctl restart tlsp-server || return 1
    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
        ufw allow "$port/tcp" || true
    fi
    sleep 1
    systemctl is-active --quiet tlsp-server && ss -Htln "sport = :$port" 2>/dev/null | grep -q .
}

tlsp_status() {
    local port state listen="no" kind="release binary"
    port="$(tlsp_get TLSP_PORT 8885)"
    state="$(systemctl is-active tlsp-server 2>/dev/null)"
    ss -Htln "sport = :$port" 2>/dev/null | grep -q . && listen="yes"
    if grep -q "$TLSP_MARK" "$TLSP_BIN" 2>/dev/null; then kind="relay (ssh+xray)"
    elif grep -q "$TLSP_OLD_MARK" "$TLSP_BIN" 2>/dev/null; then kind="old test responder (run tlsp-setup)"; fi
    echo
    ui_title "TLSP SERVER"
    ui_kv "State" "${state:-unknown}"
    ui_kv "Port $port" "listening: $listen"
    ui_kv "Path" "$(tlsp_get TLSP_PATH /tlsp)"
    ui_kv "Token" "$(tlsp_mask)"
    ui_kv "Server" "$kind"
    ui_bot
    return 0
}

full_install() {
    clear
    ui_banner
    echo
    : > "$LOG_FILE"; STEP_N=0; STEP_T=25
    ui_phase "PHASE 1 · SYSTEM & KERNEL TUNING"
    run_step "Removing legacy scripts and banners"  cleanup_legacy_scripts || true
    run_step "Swap (2GB, if needed)"                  setup_swap || true
    run_step "Time sync (NTP)"                         setup_time_sync || true
    run_step "Preparing (curl, dig)" pre_install_deps || return 1
    ask_install_domain
    run_step "Updating system & installing packages" install_packages || return 1
    systemctl disable --now apache2 >/dev/null 2>&1 || true     # apt auto-starts it and it holds 80/8080
    pkill -9 -x DIOS 2>/dev/null || true                        # leftover ws-lacasitamx binary on 8880
    for u in $(systemctl list-unit-files --no-legend 'ws-*' 'ohp*' 2>/dev/null | awk '{sub(/\.service$/, "", $1); print $1}'); do
        [[ "$u" == eyad* ]] && continue
        systemctl disable --now "$u" >/dev/null 2>&1 || true    # Restart=always would respawn it on the port
    done
    purge_conflicting_ports
    ui_phase "PHASE 2 · CORE & PROTOCOL ENGINES"
    run_step "Installing Xray-core"                  install_xray     || return 1
    run_step "Configuring SSH (password login)"      configure_ssh    || return 1
    run_step "Network tuning (BBR, limits)"          setup_network_tuning || true
    run_step "Disabling unused daemons"              disable_bloat_services || true
    run_step "Installing SSH WebSocket bridge"       setup_ssh_ws     || return 1
    run_step "Writing Xray config"                   write_xray_config|| return 1
    run_step "VLESS Reality + XHTTP"                 xray_upgrade_inbounds || warn "VLESS inbounds not added."
    run_step "Verifying Xray config"                 xray_verify_config || warn "Xray is not running (see $LOG_FILE)."
    run_step "Configuring firewall (UFW)"            setup_firewall   || return 1
    run_step "Fail2Ban (SSH protection)"              f2b_install || warn "Fail2Ban skipped - retry from menu → 11 → 2."
    run_step "BadVPN UDPGW (compiling)"              udpgw_setup || true
    run_step "Installing extra tools (limiter/stats/msg)" setup_v2_components || true
    ui_phase "PHASE 3 · SSL, SECURITY & AUTOMATION"
    if ! run_step "Nginx + SSL certificate" issue_ssl "$INSTALL_DOMAIN" "$INSTALL_EMAIL"; then
        if ! ssl_fail_hint; then warn "SSL step failed. Last log lines:"; tail -8 "$LOG_FILE" | sed "s/^/$M/"; fi
    fi
    if domain_is_dual; then
        run_step "V2Ray SSL certificate" issue_v2_ssl "$(get_domain_v2)" || warn "V2Ray certificate not issued: SSH works; retry from Domain & SSL > Domain mode."
    fi
    if fallback_active; then                       # emergency certificate: bring the front end up, retry once, re-sync
        haproxy_apply >>"$LOG_FILE" 2>&1
        ssl_ports_listening && ssl_retry_run >>"$LOG_FILE" 2>&1
        haproxy_apply >>"$LOG_FILE" 2>&1 || warn "HAProxy did not start (see $LOG_FILE)."
        systemctl is-active --quiet nginx || systemctl restart nginx >>"$LOG_FILE" 2>&1
        fallback_active && warn "No trusted certificate yet: the emergency certificate is active, retried hourly."
    fi
    if ! udp_available || ! udpc_installed; then
        run_step "UDP Custom (HTTP Custom)" udpc_auto_install || { warn "UDP Custom skipped - retry from menu → 6."; tail -n 5 "$LOG_FILE" | cut -c1-110 | sed "s/^/$M      /"; }
    fi
    if [[ -n "$INSTALL_DOMAIN" ]] && ! sdns_installed; then
        run_step "SlowDNS (dnstt, takes 1-3 min)" sdns_auto_install "$INSTALL_DOMAIN"
        sdns_installed || { warn "SlowDNS skipped - retry from menu → 7."; tail -n 6 "$LOG_FILE" | cut -c1-110 | sed "s/^/$M      /"; }
    fi
    if [[ -c /dev/net/tun ]] && ! ovpn_installed; then
        run_step "OpenVPN XOR 1194 (UDP+TCP, auto)" ovpn_auto_xor_setup \
            || warn "OpenVPN XOR skipped - retry from menu → 8 → 1 (see $LOG_FILE)."
    fi
    run_step "Hysteria v1.3.5" hy_auto || warn "Hysteria skipped - retry from menu → 9."
    run_step "TLSP server (port 8885)" setup_tlsp_server || warn "TLSP server setup skipped/failed (non-fatal)"
    if ! run_step "Installing 'menu' shortcut + cron" install_shortcut; then
        warn "Shortcut not installed (check SCRIPT_URL). You can still run this script directly."
    fi
    STEP_T=0
    run_step "Security hardening" v38_hardening || true
    touch "$FLAG_FILE"; echo "$BUILD_STAMP" > "$APP_DIR/.version"
    pro_watchdog_auto >>"$LOG_FILE" 2>&1 || warn "Watchdog not installed (PRO TOOLS → Watchdog)."
    echo; ui_progress 1 1 | sed 's/^/  /'; echo
    ok "Installation finished. Type ${W}menu${N} any time to open the panel."
    install_summary
    tlsp_status || true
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


sys_metrics() {   # -> CPU_PCT RAM_USED RAM_TOTAL LA1 LA2 LA3 UP_TEXT   (one awk pass over /proc)
    local a b c d e f g h secs w
    if [[ -z "$CPU_PREV_T" ]]; then
        read -r _ a b c d e f g h _ < /proc/stat; CPU_PREV_T=$((a+b+c+d+e+f+g+h)); CPU_PREV_I=$((d+e)); sleep 0.05
    fi
    read -r CPU_PCT CPU_PREV_T CPU_PREV_I RAM_USED RAM_TOTAL LA1 LA2 LA3 secs < <(
        awk -v pt="$CPU_PREV_T" -v pi="$CPU_PREV_I" '
            FILENAME=="/proc/stat"    { if ($1=="cpu") { t=$2+$3+$4+$5+$6+$7+$8+$9; i=$5+$6 } next }
            FILENAME=="/proc/meminfo" { if ($1=="MemTotal:") mt=$2; else if ($1=="MemAvailable:") ma=$2; next }
            FILENAME=="/proc/loadavg" { l1=$1; l2=$2; l3=$3; next }
            FILENAME=="/proc/uptime"  { up=int($1) }
            END { p=0; if (t>pt) p=int(100*((t-pt)-(i-pi))/(t-pt)); if (p<0) p=0
                  printf "%d %.0f %.0f %d %d %s %s %s %d\n", p, t, i, (mt-ma)/1024, mt/1024, l1, l2, l3, up }
        ' /proc/stat /proc/meminfo /proc/loadavg /proc/uptime)
    UP_TEXT=""; w=$(( secs / 604800 ))
    (( w )) && UP_TEXT+="${w}w "
    (( secs % 604800 / 86400 )) && UP_TEXT+="$(( secs % 604800 / 86400 ))d "
    (( secs % 86400 / 3600 )) && UP_TEXT+="$(( secs % 86400 / 3600 ))h "
    UP_TEXT+="$(( secs % 3600 / 60 ))m"
}

# ---------------------------- Main dashboard --------------------------------
# Rounded boxes with coloured tabs, up to 83 columns; shrinks on narrower screens.
DASH_MAX=56                                     # dashboard width; narrower terminals shrink it
_dash_w() { local w=${UI_W:-$DASH_MAX}; (( w > DASH_MAX )) && w=$DASH_MAX; echo "$w"; }
_dash_edge() {   # <left corner> <right corner> <width> [indent]
    printf '%s%*s%b%s%s%s%b\n' "$M" "${4:-0}" '' "$C_FRAME" "$1" "$(_ui_dash $(( $3 - 2 )))" "$2" "$N"
}
_dash_row() {   # <label> <value with colour codes> [indent] : open-right frame row
    printf '%s%*s%b│%b %b%-6s :%b %b%b\n' "$M" "${3:-0}" '' "$C_FRAME" "$N" "$C_ACCENT" "$1" "$N" "$2" "$N"
}
_dash_box() {   # <width> <plain length> <text with colour codes> : closed row, text centred
    local in=$(( $1 - 2 )) l r
    l=$(( (in - $2) / 2 )); (( l < 0 )) && l=0
    r=$(( in - $2 - l )); (( r < 0 )) && r=0
    printf '%s%b│%b%*s%b%*s%b│%b\n' "$M" "$C_FRAME" "$N" "$l" '' "$3$N" "$r" '' "$C_FRAME" "$N"
}
dash_center() {   # <plain text> <text with colour codes>
    local pad=$(( ($(_dash_w) - ${#1}) / 2 )); (( pad < 0 )) && pad=0
    printf '%s%*s%b%b\n' "$M" "$pad" '' "$2" "$N"
}
dash_header() {   # bracket box with open sides around the brand
    local w; w="$(_dash_w)"
    _dash_edge "┌" "┐" "$w"
    dash_center ".:::::. EYAD TECH .:::::." '\033[38;5;44m.:::::. \033[1;38;5;42mEYAD TECH\033[0m \033[38;5;44m.:::::.'
    _dash_edge "└" "┘" "$w"
}
dash_system() {   # open-right frame: host, meters, network
    local w avail ram mw load dom badge badge_col v2dom v2badge v2col
    local val='\033[0;38;5;44m'
    w="$(_dash_w)"; avail=$(( w - 12 ))
    ram=$(( RAM_TOTAL > 0 ? RAM_USED * 100 / RAM_TOTAL : 0 ))
    mw=$(( w - 32 )); (( mw > 18 )) && mw=18; (( mw < 6 )) && mw=6
    load="$LA1 $LA2 $LA3"; (( 18 + mw + ${#load} > w )) && load="$LA1"
    dom="$(get_domain)"; [[ -z "$dom" ]] && dom="not set"
    if tls_up; then badge="TLS OK"; badge_col="$C_OK"; else badge="NO TLS"; badge_col="$C_ERR"; fi
    _dash_edge "┌" "┐" "$w"
    _dash_row "SYS OS" "${val}${OS_NAME:0:avail}"
    _dash_row "RAM" "$(_ui_meter "$ram" "$mw") ${val}${ram}%  ${RAM_USED}/${RAM_TOTAL}M"
    _dash_row "CPU" "$(_ui_meter "$CPU_PCT" "$mw") ${val}${CPU_PCT}%  ${load}"
    _dash_row "UP" "${val}${UP_TEXT}"
    _dash_row "ISP" "${val}${SERVER_ISP:0:avail}"
    _dash_row "CITY" "${val}${SERVER_CITY:0:avail}"
    _dash_row "IP" "${val}${SERVER_IP:0:avail}"
    if (( ${#dom} + 2 + ${#badge} <= avail )); then
        _dash_row "DOMAIN" "${val}${dom}  ${badge_col}${badge}"
    else
        _dash_row "DOMAIN" "${val}${dom:0:avail}"
        printf '%s%b│%b%*s%b%s%b\n' "$M" "$C_FRAME" "$N" 10 '' "$badge_col" "$badge" "$N"
    fi
    if domain_is_dual; then                                   # dual mode: the V2Ray domain gets its own row
        v2dom="$(get_domain_v2)"; [[ -z "$v2dom" ]] && v2dom="not set"
        if tls_v2_up; then v2badge="TLS OK"; v2col="$C_OK"; else v2badge="NO TLS"; v2col="$C_ERR"; fi
        if (( ${#v2dom} + 2 + ${#v2badge} <= avail )); then
            _dash_row "V2RAY" "${val}${v2dom}  ${v2col}${v2badge}"
        else
            _dash_row "V2RAY" "${val}${v2dom:0:avail}"
            printf '%s%b│%b%*s%b%s%b\n' "$M" "$C_FRAME" "$N" 10 '' "$v2col" "$v2badge" "$N"
        fi
    fi
    _dash_edge "└" "┘" "$w"
}
dash_engines() {   # one batch systemctl call, closed bar: one row, or two per row on narrow screens
    local w i per=4 sep=" : " len=0 n=0 line="" state col
    local -a names=(SSH-WS XRAY NGINX HAPROXY) units=(eyad-ws-ssh xray nginx haproxy) st=() on=()
    w="$(_dash_w)"
    mapfile -t st < <(systemctl is-active "${units[@]}" 2>/dev/null)
    for i in "${!units[@]}"; do
        on[i]=OFF; [[ "${st[i]}" == active ]] && on[i]=ON
        len=$(( len + ${#names[i]} + ${#on[i]} + 3 ))
    done
    if (( len + 9 > w - 4 )); then
        if (( len + 1 <= w - 4 )); then sep=":"; else per=2; fi    # 4 names, ":" each, 3 dividers
    fi
    len=0
    _dash_edge "┌" "┐" "$w"
    for i in "${!names[@]}"; do
        state="${on[i]}"; col="$C_ERR"; [[ "$state" == ON ]] && col="$C_OK"
        (( n )) && { line+=" ${C_FRAME}│ "; len=$(( len + 3 )); }
        line+="${C_ENGINE}${names[i]}${sep}${col}${state}"
        len=$(( len + ${#names[i]} + ${#sep} + ${#state} ))
        if (( ++n == per )); then _dash_box "$w" "$len" "$line"; line=""; len=0; n=0; fi
    done
    if ovpn_installed; then    # own row: UDP and TCP must both be up
        state=OFF; col="$C_ERR"
        ovpn_running udp && ovpn_running tcp && { state=ON; col="$C_OK"; }
        _dash_box "$w" $(( 8 + ${#state} )) "${C_ENGINE}OPENVPN:${col}${state}"
    fi
    _dash_edge "└" "┘" "$w"
}
dash_owner() {   # small indented open-right frame
    local w bw tls="NO TLS" col="$C_ERR"
    w="$(_dash_w)"; bw=$(( w - 8 )); (( bw > 34 )) && bw=34
    tls_up && { tls="TLS OK"; col="$C_OK"; }
    _dash_edge "┌" "┐" "$bw" 3
    _dash_row "OWNER" "${C_NUM}${OWNER_NAME:0:bw-11}" 3
    _dash_row "SCRIPT" "${C_VAL}ACTIVE" 3
    _dash_row "TLS" "${col}${tls}" 3
    _dash_edge "└" "┘" "$bw" 3
}
dash_counts() {   # two centred lines, no box
    local n_vm n_vl n_tr n_ss online ssh
    read -r n_vm n_vl n_tr n_ss < <(jq -r '[("vmess-ws","vless-ws","trojan-ws","ss-ws") as $t
        | ([.inbounds[] | select(.tag==$t) | .settings.clients | length] | add // 0)] | join(" ")' "$XRAY_CONF" 2>/dev/null)
    online="$(count_online)"; ssh="$(count_ssh)"
    dash_center "ONLINE: $online   SSH: $ssh   VMESS: ${n_vm:-0}" \
        "${C_LABEL}ONLINE: ${C_OK}${online}${C_LABEL}   SSH: ${C_VAL}${ssh}${C_LABEL}   VMESS: ${C_VAL}${n_vm:-0}"
    dash_center "VLESS: ${n_vl:-0}   TROJAN: ${n_tr:-0}   SS: ${n_ss:-0}" \
        "${C_LABEL}VLESS: ${C_VAL}${n_vl:-0}${C_LABEL}   TROJAN: ${C_VAL}${n_tr:-0}${C_LABEL}   SS: ${C_VAL}${n_ss:-0}"
}
dash_menu() {   # closed two-column box (one column below 48 columns)
    local w in cw i rows cols=2 k l k2 l2
    local -a items=("0:Quick Create" "1:SSH Manager" "2:VMess Manager" "3:VLESS Manager" "4:Trojan Manager"
                    "5:Shadowsocks" "6:UDP Custom" "7:SlowDNS" "8:OpenVPN XOR" "9:Hysteria v1.3.5"
                    "10:Domain & SSL" "11:Server & Security" "12:PRO Tools" "x:Exit")
    w="$(_dash_w)"; in=$(( w - 2 )); cw=$(( in / 2 ))
    (( cw < 22 )) && { cols=1; cw=$in; }
    rows=$(( (${#items[@]} + cols - 1) / cols ))
    _dash_edge "┌" "┐" "$w"
    for (( i = 0; i < rows; i++ )); do
        k="${items[i]%%:*}"; l="${items[i]#*:}"
        printf '%s%b│%b %b%2s.%b %b%-*s%b' "$M" "$C_FRAME" "$N" "$C_NUM" "$k" "$N" "$C_VAL" $(( cw - 5 )) "$l" "$N"
        if (( cols == 2 )); then
            k2="${items[i+rows]%%:*}"; l2="${items[i+rows]#*:}"
            printf ' %b%2s.%b %b%-*s%b' "$C_NUM" "$k2" "$N" "$C_VAL" $(( in - cw - 5 )) "$l2" "$N"
        fi
        printf '%b│%b\n' "$C_FRAME" "$N"
    done
    _dash_edge "└" "┘" "$w"
}
dash_select() {   # VAR : prompt right under the menu; accepts both "3" and "03"
    local _v
    read -rp "$(printf '%b' "${M}\033[1;38;5;42mSelect From Options [ 0 - 12 ] : ${N}")" _v || { echo; exit 0; }
    _v="${_v//[[:space:]]/}"
    case "${_v,,}" in menu|exit|x) _v="${_v,,}" ;; esac
    [[ "$_v" =~ ^0[0-9]$ ]] && _v="${_v#0}"
    printf -v "$1" '%s' "$_v"
}

draw_header() {
    UI_OPEN=0; UI_HOLD=0; _ui_size; clear
    load_server_info
    [[ -n "$OS_NAME" ]] || OS_NAME="$(. /etc/os-release 2>/dev/null; echo "$PRETTY_NAME")"
    sys_metrics
    dash_header
    dash_system
    dash_engines
    dash_owner
    echo
    dash_counts
    echo
    dash_menu
}
_ui_meter() {   # <percent> <width>
    local i f=$(( $1 * $2 / 100 )) on="" off=""
    (( $1 > 0 && f == 0 )) && f=1
    for (( i = 0; i < $2; i++ )); do if (( i < f )); then on+="━"; else off+="─"; fi; done
    local col="$B"; (( $1 >= 70 )) && col="$Y"; (( $1 >= 90 )) && col="$R"
    printf '%b%s%b%s%b' "$col" "$on" "$C_EMPTY" "$off" "$N"
}


# ============================================================================
#  LINKS
# ============================================================================
# make_link <proto> <secret> <name> <tls|none>
make_link() {
    local proto="$1" id="$2" name="$3" mode="$4" host port sec tlsq="" ui tlsflag=""
    host="$(get_host_v2)"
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

print_links() {   # unbordered, copy-ready
    local proto="$1" id="$2" name="$3" l h=""
    if [[ "$proto" == vless ]]; then
        while IFS= read -r l; do
            if [[ "$l" == "── "* ]]; then h="${l#── }"; h="${h% ──}"
            elif [[ "$l" == vless://* ]]; then ui_copyline "VLESS ${h}" "$l"; fi
        done < <(vless_links_text "$id" "$name")
        return
    fi
    tls_up && ui_copyline "${proto^^} TLS · 443" "$(make_link "$proto" "$id" "$name" tls)"
    ui_copyline "${proto^^} · 80" "$(make_link "$proto" "$id" "$name" none)"
}

# ============================================================================
#  XRAY USER MANAGEMENT (generic for vless / vmess / trojan / ss)
# ============================================================================
xray_edit() { ( flock -w 60 8 && _xray_edit "$@" ) 8>"$EG_LOCK"; }
_xray_edit() {   # xray_edit <jq args...> <filter>
    local tmp
    tmp="$(mktemp "$XRAY_CONF.XXXXXX")" || return 1
    if jq "$@" "$XRAY_CONF" 2>/dev/null | jq "$VLESS_SYNC" > "$tmp" 2>/dev/null && [[ -s "$tmp" ]]; then
        chmod 600 "$tmp"
        cp -f "$XRAY_CONF" "$XRAY_CONF.bak"; chmod 600 "$XRAY_CONF.bak"
        mv -f "$tmp" "$XRAY_CONF"
    else
        rm -f "$tmp"; return 1
    fi
}

xray_home_mode() {   # "read-only" when the config uses files under /root or /home, so certificates stay readable
    local p
    while read -r p; do
        case "$p $(readlink -f "$p" 2>/dev/null)" in *" /root/"*|*" /home/"*|/root/*|/home/*) echo read-only; return ;; esac
    done < <(grep -oE '"/[^"]+"' "$XRAY_CONF" 2>/dev/null | tr -d '"')
    echo yes
}

xray_log_perms() {   # Xray runs as root: root-owned log + service drop-in, then daemon-reload
    local d=/etc/systemd/system/xray.service.d f
    mkdir -p /var/log/xray "$d"
    for f in /var/log/xray/access.log /var/log/xray/error.log; do
        [[ -L "$f" ]] && rm -f "$f"
        touch "$f"; chown root:root "$f"; chmod 640 "$f"
    done
    chown root:root /var/log/xray; chmod 755 /var/log/xray
    cat > "$d/eyad-log.conf" <<EOF
[Service]
User=root
Group=root
ReadWritePaths=/var/log/xray
NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=$(xray_home_mode)
EOF
    chmod 644 "$d/eyad-log.conf"
    systemctl daemon-reload
    systemctl reset-failed xray 2>/dev/null
    return 0
}

restart_xray() {   # test -> fix log ownership -> restart
    local out
    if ! out="$(xray_config_ok 2>&1)"; then
        err "Xray rejected the config - restoring previous config."
        tail -n 4 <<<"$out"
        [[ -f "$XRAY_CONF.bak" ]] && cp -f "$XRAY_CONF.bak" "$XRAY_CONF"
        return 1
    fi
    xray_log_perms
    systemctl restart xray
    sleep 1
    if ! systemctl is-active --quiet xray; then
        err "Xray failed to start - restoring previous config."
        journalctl -u xray -n 6 --no-pager -o cat 2>/dev/null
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

xray_get_any_secret() {   # proto name : the live client, else the parked (expired / suspended) one
    local s; s="$(xray_get_secret "${1}-ws" "${2}@${1}")"
    [[ -n "$s" ]] || s="$(jq -r --arg k "${1}:${2}" '.[$k] | .id // .password // empty' "$APP_DIR/suspended_xray.json" 2>/dev/null)"
    printf '%s' "$s"
}

xray_provision() {   # xray_provision <proto> <name> <days> <devices> <GB>  -> XRAY_NEW_ID XRAY_NEW_EXP XRAY_NEW_DEV XRAY_NEW_CAP
    save_on_change_backup
    local proto="$1" name="$2" days="$3" lim="$4" gb="$5" tag email id client exp
    tag="${proto}-ws"; email="${name}@${proto}"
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
        *)      err "Unknown protocol: $proto"; return 1 ;;
    esac

    xray_edit --arg t "$tag" --argjson c "$client" \
        '(.inbounds[] | select(.tag==$t) | .settings.clients) += [$c]' \
        || { err "Failed to edit Xray config."; return 1; }
    eg hot-add "$proto" "$name" >/dev/null 2>&1 || restart_xray || return 1
    mkdir -p "$APP_DIR"; echo "${proto}|${name}|${exp}|active" >> "$DB_FILE"

    XRAY_NEW_DEV="$lim"; (( lim == 0 )) && XRAY_NEW_DEV="unlimited"
    eg register "$proto" "$name" "$lim" >/dev/null 2>&1 || XRAY_NEW_DEV="NOT SAVED"
    XRAY_NEW_CAP="unlimited"; (( gb > 0 )) && XRAY_NEW_CAP="$gb GB"
    eg quota-set "$proto" "$name" "$gb" >/dev/null 2>&1 || XRAY_NEW_CAP="NOT SAVED"
    XRAY_NEW_ID="$id"; XRAY_NEW_EXP="$exp"
}

xray_create() {   # proto label
    save_on_change_backup
    local proto="$1" label="$2" tag="${1}-ws" name days lim
    ui_page "${label^^} › CREATE USER"
    ui_in "Username" name
    valid_name "$name" || { err "Invalid name (3-32: letters, numbers, _ -)"; pause; return; }
    xray_user_exists "$tag" "${name}@${proto}" && { err "User already exists."; pause; return; }
    grep -q "^${proto}|${name}|" "$DB_FILE" 2>/dev/null && { err "'$name' is expired or suspended: renew or delete it."; pause; return; }
    ask_num "Days" 30 0 3650 || { pause; return; }; days="$NUM"
    ask_num "Devices (0 = unlimited)" 1 0 100000 || { pause; return; }; lim="$NUM"
    ask_gb || { pause; return; }

    xray_provision "$proto" "$name" "$days" "$lim" "$GB" || { pause; return; }
    ui_page "${label^^} › ACCOUNT"
    pick_host
    print_account_card "$proto" "$name" "$XRAY_NEW_ID" "$XRAY_NEW_EXP" "$XRAY_NEW_DEV" "$XRAY_NEW_CAP"
    CARD_HOST=""
    pause
}

pick_host() {   # asks which host every link on the next card uses (sets CARD_HOST; empty = main domain)
    local c d main i pick
    local -a subs=() opts=()
    main="$(get_domain)"; [[ -z "$main" ]] && main="$(get_ip)"
    if [[ -s "$APP_DIR/domains" ]]; then
        while IFS= read -r d; do d="$(clean_domain "$d")"; [[ -n "$d" ]] && subs+=("$d"); done < "$APP_DIR/domains"
    fi
    CARD_HOST=""
    UI_FOOT="0:Use main domain" ui_opts "@HOST FOR THE LINKS" "1:Main · $main" "2:Saved subdomain" "3:Custom domain / bug SNI host"
    ui_select c
    case "$c" in
        2)
            if (( ${#subs[@]} == 0 )); then
                warn "No saved subdomains. Type one that already points to this server."
                ui_in "Subdomain" d
            else
                for i in "${!subs[@]}"; do opts+=("$(( i + 1 )):${subs[i]}"); done
                UI_FOOT="0:Use main domain" ui_opts "@SAVED SUBDOMAINS" "${opts[@]}"
                ui_select pick
                if [[ "$pick" =~ ^[0-9]+$ ]] && (( pick >= 1 && pick <= ${#subs[@]} )); then d="${subs[pick-1]}"; else d=""; fi
            fi
            d="$(clean_domain "$d")"
            if [[ -n "$d" ]] && valid_domain "$d"; then CARD_HOST="$d"
            elif [[ -n "$d" ]]; then warn "Not a valid domain: the main one is used."; fi
            ;;
        3)
            ui_in "Custom host / SNI" d
            d="$(clean_domain "$d")"
            [[ -n "$d" ]] && CARD_HOST="$d" || warn "Empty: the main domain is used."
            ;;
    esac
    return 0
}

print_account_card() {   # print_account_card <proto> <user> <secret> <expires> <devices|unlimited> <data cap>
    local proto="$1" u="$2" s="$3" exp="$4" dev="$5" cap="$6"
    local UI_KV_W=17
    local h ip ports title rgb devtxt slabel
    case "$proto" in vless|vmess|trojan|ss) h="$(get_host_v2)" ;; *) h="$(get_host)" ;; esac
    ip="$(get_ip)"
    case "$proto" in
        ssh)    title="SSH";         rgb="0;131;143";  slabel="PASS" ;;
        vless)  title="VLESS";       rgb="40;53;147";  slabel="UUID" ;;
        vmess)  title="VMESS";       rgb="0;105;92";   slabel="UUID" ;;
        trojan) title="TROJAN";      rgb="25;118;210"; slabel="PASS" ;;
        ss)     title="SHADOWSOCKS"; rgb="55;71;79";   slabel="PASS" ;;
        *)      title="${proto^^}";  rgb="21;101;192"; slabel="SECRET" ;;
    esac
    if [[ "$dev" == unlimited ]]; then devtxt="unlimited devices"; else devtxt="$dev devices"; fi
    ports="80"; tls_up && ports="80 · 443"
    ui_pill_top "$title" "$rgb"
    ui_kv "◈ DOMAIN" "$h"
    ui_kv "● HOST / IP" "$ip"
    ui_kv "● PORTS" "$ports"
    ui_kv "● USER" "$u"
    ui_kv "● $slabel" "$s"
    ui_kv "● EXPIRY & QUOTA" "$exp · $cap · $devtxt"
    ui_sep
    ui_row "${W}READY-TO-COPY LINKS${N}"
    COPY_L=(); COPY_V=()
    case "$proto" in
        ssh) ui_copyline "USERNAME" "$u"; ui_copyline "PASSWORD" "$s"; ssh_copy_lines "$u" "$s" ;;
        *)   ui_copyline "$slabel" "$s"; print_links "$proto" "$s" "$u"; print_eyad_uri "$proto" "$u" "$s" ;;
    esac
    echo
    ui_accent
    copy_menu
    echo
}

quick_create_server() {   # one step: a ready-to-sell account on one protocol, or on all four at once
    local c name pw days lim p dev cap
    local -a list=()
    save_on_change_backup
    ui_menu_page "QUICK SERVER CREATOR"
    UI_FOOT="0:Back" ui_opts "@CHOOSE PROTOCOL" "1:SSH" "2:VLESS" "3:VMess" "4:Trojan" "5:All protocols at once"
    ui_select c
    case "$c" in
        1) list=(ssh) ;;
        2) list=(vless) ;;
        3) list=(vmess) ;;
        4) list=(trojan) ;;
        5) list=(ssh vless vmess trojan) ;;
        menu) return ;;
        *) warn "Invalid option"; sleep 1; return ;;
    esac

    ui_page "QUICK SERVER CREATOR"
    ui_in "Username" name
    valid_name "$name" || { err "Invalid name (3-32: letters, numbers, _ -)"; pause; return; }
    for p in "${list[@]}"; do
        if [[ "$p" == ssh ]]; then
            id "$name" &>/dev/null && { err "SSH user '$name' already exists."; pause; return; }
        else
            xray_user_exists "${p}-ws" "${name}@${p}" && { err "$p user '$name' already exists."; pause; return; }
            grep -q "^${p}|${name}|" "$DB_FILE" 2>/dev/null && { err "'$name' ($p) is expired or suspended: renew or delete it."; pause; return; }
        fi
    done
    ask_num "Days" 30 1 3650 || { pause; return; }; days="$NUM"
    ask_num "Devices (0 = unlimited)" 1 0 100000 || { pause; return; }; lim="$NUM"
    ask_gb || { pause; return; }
    pw=""
    if [[ " ${list[*]} " == *" ssh "* ]]; then
        ui_in "SSH password [random]" pw
        [[ -z "$pw" ]] && pw="$(rand_pass)"
    fi

    pick_host
    info "Creating ${#list[@]} account(s) for '$name'…"
    for p in "${list[@]}"; do
        if [[ "$p" == ssh ]]; then
            if ssh_add_user "$name" "$pw" "$days" "$lim" >/dev/null; then
                dev="$lim"; (( lim == 0 )) && dev="unlimited"
                cap="unlimited"; (( GB > 0 )) && cap="$GB GB"
                eg quota-set ssh "$name" "$GB" >/dev/null 2>&1 || cap="NOT SAVED"
                print_account_card ssh "$name" "$pw" "$(ssh_exp_text "$name")" "$dev" "$cap"
            else
                err "SSH: failed to create the account."
            fi
        else
            if xray_provision "$p" "$name" "$days" "$lim" "$GB"; then
                print_account_card "$p" "$name" "$XRAY_NEW_ID" "$XRAY_NEW_EXP" "$XRAY_NEW_DEV" "$XRAY_NEW_CAP"
            else
                err "${p^^}: failed to create the account."
            fi
        fi
    done
    CARD_HOST=""
    pause
}

xray_delete() {   # proto label
    save_on_change_backup
    local proto="$1" label="$2" name
    ui_page "${label^^} MANAGER › DELETE USER"
    xray_status_list "$proto" "$label" all
    ui_in "Number or username" name; ui_pick_user name
    [[ -n "$name" ]] && info "Selected: $name"
    valid_name "$name" || { err "Invalid name."; pause; return; }
    grep -q "^${proto}|${name}|" "$DB_FILE" || xray_user_exists "${proto}-ws" "${name}@${proto}" || { err "User not found."; pause; return; }
    confirm "Delete '$name' permanently?" || return
    if eg delete "$proto" "$name"; then ok "User '$name' deleted."; else err "Delete failed."; fi
    pause
}

xray_list_inline() {  # proto
    local proto="$1" tag="${1}-ws" email name exp n=0
    ui_thead "#" "Username" ""
    while read -r email; do
        [[ -z "$email" ]] && continue
        name="${email%@*}"
        exp="$(grep -F "${proto}|${name}|" "$DB_FILE" 2>/dev/null | head -1 | cut -d'|' -f3)"
        n=$((n+1)); ui_trow "$n" "$name" "" "expires ${exp:--}"
    done < <(jq -r --arg t "$tag" '.inbounds[] | select(.tag==$t) | .settings.clients[].email' "$XRAY_CONF" 2>/dev/null)
    ui_tend
}


xray_show() {
    local proto="$1" name id exp dev
    ui_page "${2^^} › SHOW LINK"
    xray_status_list "$proto" "$2" all
    ui_in "Number or username" name; ui_pick_user name
    [[ -n "$name" ]] && info "Selected: $name"
    valid_name "$name" || { err "Invalid name."; pause; return; }
    id="$(xray_get_any_secret "$proto" "$name")"
    [[ -z "$id" ]] && { err "User not found."; pause; return; }
    xray_user_exists "${proto}-ws" "${name}@${proto}" || warn "Account is expired or suspended: these links connect only after it is restored."
    exp="$(awk -F'|' -v p="$proto" -v n="$name" '$1==p && $2==n{print $3; exit}' "$DB_FILE")"
    dev="$(eg limit-get "$proto" "$name" 2>/dev/null)"; [[ "$dev" =~ ^[1-9][0-9]*$ ]] || dev="unlimited"
    pick_host
    print_account_card "$proto" "$name" "$id" "${exp:-unknown}" "$dev" "see Traffic usage"
    CARD_HOST=""
    pause
}


cleanup_expired() {   # locks / parks expired accounts - it never deletes
    eg expire >/dev/null
}

# ============================================================================
#  SSH MANAGER
# ============================================================================





# ============================================================================
#  DOMAIN + SSL
# ============================================================================
# Domain mode: single (one domain for everything) or dual (SSH and V2Ray each have their own
# domain and certificate). The SSH and V2Ray domains are changed independently.
dm_ask() {   # dm_ask <label> <current> : sets DM_IN (cleaned, DNS-checked); returns 1 when unusable
    local dm_in
    ui_in "$1 [${2:-none}]" dm_in
    dm_in="$(clean_domain "${dm_in:-$2}")"
    [[ -n "$dm_in" ]] || return 1
    check_domain_dns "$dm_in" || return 1
    DM_IN="$dm_in"
}

domain_to_single() {   # one domain for SSH, SSL and V2Ray; the V2Ray certificate is removed once the new one works
    local cur old_v2 d
    save_on_change_backup
    ui_page "DOMAIN & SSL › SINGLE DOMAIN"
    cur="$(get_domain)"; old_v2="$(get_domain_v2)"
    ui_note "One domain for SSH, SSL and V2Ray / Xray. The separate V2Ray certificate is removed."
    dm_ask "Domain" "$cur" || { pause; return; }
    d="$DM_IN"
    info "Requesting the certificate..."
    if issue_ssl "$d" "" >>"$LOG_FILE" 2>&1; then
        info_set DOMAIN_V2RAY "$d"
        v2_forget
        haproxy_apply >>"$LOG_FILE" 2>&1
        nginx_apply >/dev/null 2>&1
        ok "Single domain: $d"
    else
        err "Certificate request failed: the current domain is still in place."
    fi
    pause
}

domain_to_dual() {   # separate SSH and V2Ray domains; each keeps its own certificate
    local cur_s cur_v new_s new_v
    save_on_change_backup
    ui_page "DOMAIN & SSL › DUAL DOMAIN"
    cur_s="$(get_domain)"; cur_v="$(get_domain_v2)"
    ui_note "SSH / SSL / WebSocket / Stunnel keep their domain. V2Ray / Xray get a second domain and certificate."
    dm_ask "SSH / SSL domain" "$cur_s" || { pause; return; }; new_s="$DM_IN"
    ui_in "V2Ray / Xray domain" new_v; new_v="$(clean_domain "$new_v")"
    if [[ -z "$new_v" || "$new_v" == "$new_s" ]]; then err "Enter a second, different domain."; pause; return; fi
    check_domain_dns "$new_v" || { pause; return; }
    if [[ "$new_s" != "$cur_s" ]]; then
        info "Requesting the SSH / SSL certificate..."
        issue_ssl "$new_s" "" >>"$LOG_FILE" 2>&1 || { err "SSH / SSL certificate failed: nothing was changed."; pause; return; }
    fi
    info "Requesting the V2Ray / Xray certificate..."
    info_set DOMAIN_V2RAY "$new_v"                         # stored first: its name must be served for the challenge
    if issue_v2_ssl "$new_v" >>"$LOG_FILE" 2>&1; then
        nginx_apply >/dev/null 2>&1
        ok "Dual domain: SSH / SSL $new_s, V2Ray / Xray $new_v"
    else
        info_set DOMAIN_V2RAY "$new_s"                     # back to single: V2Ray keeps working on the SSH certificate
        write_nginx_conf "$new_s" >/dev/null 2>&1; nginx_apply >/dev/null 2>&1; haproxy_apply >>"$LOG_FILE" 2>&1
        err "V2Ray / Xray certificate failed: staying in single-domain mode."
    fi
    pause
}

domain_update_ssh() {   # SSH / SSL domain only: SSH-side services are restarted, V2Ray / Xray are not
    local cur d
    save_on_change_backup
    ui_page "DOMAIN & SSL › SSH / SSL DOMAIN"
    cur="$(get_domain)"
    if domain_is_dual; then ui_note "Dual mode: the V2Ray / Xray domain and its certificate are not touched."
    else ui_note "Single mode: the V2Ray / Xray domain is the same domain and follows this change."; fi
    dm_ask "SSH / SSL domain" "$cur" || { pause; return; }; d="$DM_IN"
    if [[ "$d" == "$cur" ]]; then ok "No change."; pause; return; fi
    info "Requesting the SSH / SSL certificate..."
    if issue_ssl "$d" "" >>"$LOG_FILE" 2>&1; then
        nginx_apply >/dev/null 2>&1
        for s in eyad-ws-ssh stunnel4; do systemctl is-active --quiet "$s" && systemctl try-restart "$s"; done
        ok "SSH / SSL domain: $d"
    else
        err "Certificate request failed: the previous SSH / SSL domain is still in place."
    fi
    pause
}

domain_update_v2() {   # V2Ray / Xray domain only: HAProxy is reloaded gracefully, SSH / SSL sessions stay up
    local cur d
    save_on_change_backup
    ui_page "DOMAIN & SSL › V2RAY / XRAY DOMAIN"
    if ! domain_is_dual; then
        ui_note "Single mode: V2Ray / Xray use the SSH domain. Choose 'Dual domain' to give them their own."
        pause; return
    fi
    cur="$(get_domain_v2)"
    dm_ask "V2Ray / Xray domain" "$cur" || { pause; return; }; d="$DM_IN"
    if [[ "$d" == "$cur" ]]; then ok "No change."; pause; return; fi
    if [[ "$d" == "$(get_domain)" ]]; then err "That is the SSH domain: choose 'Single domain' instead."; pause; return; fi
    info "Requesting the V2Ray / Xray certificate..."
    info_set DOMAIN_V2RAY "$d" || { pause; return; }
    if issue_v2_ssl "$d" >>"$LOG_FILE" 2>&1; then
        nginx_apply >/dev/null 2>&1
        ok "V2Ray / Xray domain: $d"
    else
        info_set DOMAIN_V2RAY "$cur"
        write_nginx_conf "$(get_domain)" >/dev/null 2>&1; nginx_apply >/dev/null 2>&1; haproxy_apply >>"$LOG_FILE" 2>&1
        err "Certificate request failed: the previous V2Ray / Xray domain is still in place."
    fi
    pause
}

domain_mode_menu() {
    local c
    while true; do
        ui_menu_page "DOMAIN & SSL › DOMAIN MODE"
        if domain_is_dual; then ui_kv "Mode" "DUAL (separate domains)"; else ui_kv "Mode" "SINGLE (one domain)"; fi
        ui_kv "SSH / SSL" "$(get_domain)"
        ui_kv "V2Ray / Xray" "$(get_domain_v2)"
        ui_opts "1:Single domain (one domain for everything)" "2:Dual domain (separate domains)" \
                "3:Change SSH / SSL domain only" "4:Change V2Ray / Xray domain only"
        ui_select c
        case "$c" in
            1) domain_to_single ;;
            2) domain_to_dual ;;
            3) domain_update_ssh ;;
            4) domain_update_v2 ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ============================================================================
#  MAIN MENU
# ============================================================================
main_menu() {
    local c
    STEP_T=0
    while true; do
        draw_header
        dash_select c
        case "$c" in
            0) quick_create_server ;;
            1) ssh_menu ;;
            2) xray_menu vmess  "VMess" ;;
            3) xray_menu vless  "VLESS" ;;
            4) xray_menu trojan "Trojan" ;;
            5) xray_menu ss     "Shadowsocks" ;;
            6) udpc_menu ;;
            7) sdns_menu ;;
            8) ovpn_menu ;;
            9) hy_menu ;;
            10) domain_menu ;;
            11) server_menu ;;
            12) pro_menu ;;
            exit|x) clear; exit 0 ;;
            menu) ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ------------------------- migrate from another script ----------------------
LEGACY_IMPORT="/root/eyad-legacy-import.json"
LEGACY_PATHS="$APP_DIR/legacy_paths.db"     # proto|path   (old WebSocket paths kept alive)

legacy_backup() {   # everything the purge can touch, verified, before anything changes
    local p paths=()
    LEGACY_TAR="/root/legacy-script-backup-$(date +%Y%m%d-%H%M%S).tar.gz"
    for p in etc/x-ui etc/x-ui-english etc/3x-ui usr/local/x-ui/bin/config.json etc/v2ray-agent etc/xray usr/local/etc/xray etc/v2ray usr/local/etc/v2ray \
             etc/nginx/nginx.conf etc/nginx/conf.d etc/nginx/sites-enabled etc/nginx/sites-available etc/haproxy \
             etc/stunnel etc/dropbear etc/systemd/system etc/cron.d etc/crontab var/spool/cron/crontabs \
             usr/local/bin/menu usr/bin/menu bin/menu usr/sbin/menu etc/profile etc/bash.bashrc root/.bashrc root/.profile; do
        [[ -e "/$p" ]] && paths+=("$p")
    done
    for p in /etc/ADMcgh /etc/ADM-MANAGER /etc/newadm /etc/vpsmanager /etc/gerenciar /etc/chumo* \
             /etc/nginx/snippets /etc/apache2 /etc/caddy /etc/lighttpd; do
        [[ -e "$p" ]] && paths+=("${p#/}")
    done
    (( ${#paths[@]} )) || paths=(etc/hostname)
    ( umask 077; tar -czf "$LEGACY_TAR" -C / "${paths[@]}" 2>>"$LOG_FILE" )
    (( $? <= 1 )) && chmod 600 "$LEGACY_TAR" && tar -tzf "$LEGACY_TAR" >/dev/null 2>&1
}

legacy_extract() {  # <default device limit>: read every account into $LEGACY_IMPORT, change nothing else
    ( umask 077; python3 - "$LEGACY_IMPORT" "$1" <<'LEGACYPY'
import datetime, glob, json, os, re, sqlite3, sys

ROOT = os.environ.get("LEGACY_ROOT", "")
OUT, LIMIT = sys.argv[1], int(sys.argv[2])
TODAY = datetime.date.today()
PLUS30 = (TODAY + datetime.timedelta(days=30)).isoformat()
PROTOS = {"vless": "vless", "vmess": "vmess", "trojan": "trojan", "shadowsocks": "ss"}
AEAD = ("aes-128-gcm", "aes-256-gcm", "chacha20-poly1305", "chacha20-ietf-poly1305", "xchacha20-poly1305", "xchacha20-ietf-poly1305")
DEFAULT_PATHS = ("/", "/vless", "/vmess", "/trojan", "/ss", "/ssh-ws", "/xhttp")
users, paths, names, seen, warnings = [], {}, set(), set(), []


def obj(x):
    if isinstance(x, str):
        x = json.loads(x or "{}")
    return x if isinstance(x, dict) else {}


def clean_name(raw, proto):
    if not str(raw or "").split("@")[0].strip():      # no email: vless_1, vmess_1, ...
        n = 1
        while (proto, "%s_%d" % (proto, n)) in names:
            n += 1
        names.add((proto, "%s_%d" % (proto, n)))
        return "%s_%d" % (proto, n)
    base = re.sub(r"[^A-Za-z0-9_-]", "_", str(raw or "").split("@")[0]).strip("_")[:28]
    if len(base) < 3:
        base = ("u_" + base) if base else "imported"
    name, n = base, 1
    while (proto, name) in names:
        n += 1
        name = "%s-%d" % (base[:28], n)
    names.add((proto, name))
    return name


def add_path(proto, stream):
    net = stream.get("network", "tcp")
    if net != "ws":
        warnings.append("%s accounts on '%s' transport need a new link" % (proto, net))
        return
    path = "/" + str(obj(stream.get("wsSettings")).get("path", "/")).split("?")[0].lstrip("/")
    if path == "/":
        warnings.append("%s accounts on path / need the new path (/ now belongs to SSH)" % proto)
        return
    if not re.match(r"^/[A-Za-z0-9._~/-]{0,100}$", path) or path.startswith("/.well-known"):
        warnings.append("WebSocket path not kept: %r" % path[:60])
    elif path not in DEFAULT_PATHS:
        if paths.setdefault(path, proto) != proto:
            warnings.append("path %s was shared; it now serves %s only" % (path, paths[path]))


def add(proto, client, method="", expiry=None, quota=0, used=0, enabled=True, limit=0):
    secret = str(client.get("id" if proto in ("vless", "vmess") else "password") or "").strip()
    if not secret or (proto, secret) in seen:
        return
    if proto == "ss":
        method = client.get("method") or method
        if method not in AEAD:
            warnings.append("Shadowsocks cipher %r is not supported" % method)
            return
    seen.add((proto, secret))
    expiry = expiry or PLUS30
    reason = "expired" if expiry < TODAY.isoformat() else ""
    if quota and used >= quota:
        reason = "quota"
    if not enabled and not reason:
        reason = "expired"
    users.append({"proto": proto, "name": clean_name(client.get("email"), proto), "secret": secret, "method": method,
                  "expiry": expiry, "quota": int(quota), "used": int(used), "suspend": reason,
                  "limit": int(limit) if limit else LIMIT})


def when(ms):
    ms = int(ms or 0)
    if ms > 0:
        return datetime.date.fromtimestamp(ms / 1000).isoformat()
    if ms < 0:          # 3x-ui: validity that starts at first use
        return (TODAY + datetime.timedelta(milliseconds=-ms)).isoformat()
    return None


def panel(path):
    db = sqlite3.connect("file:%s?mode=ro" % path, uri=True)
    db.row_factory = sqlite3.Row
    traffic = {}
    if db.execute("select 1 from sqlite_master where name='client_traffics'").fetchone():   # older panels lack it
        for r in db.execute("select * from client_traffics"):
            traffic[r["email"]] = dict(r)
    for ib in db.execute("select * from inbounds"):
        proto = PROTOS.get(ib["protocol"])
        if not proto:
            warnings.append("panel inbound protocol %r is not migrated" % ib["protocol"])
            continue
        settings = obj(ib["settings"])
        add_path(proto, obj(ib["stream_settings"]))
        on = bool(ib["enable"]) if "enable" in ib.keys() else True
        for c in settings.get("clients") or []:
            t = traffic.get(c.get("email"), {})
            add(proto, c, settings.get("method", ""),
                expiry=when(t.get("expiry_time") or c.get("expiryTime")),
                quota=t.get("total") or c.get("totalGB") or 0,
                used=(t.get("up") or 0) + (t.get("down") or 0),
                enabled=on and c.get("enable", True) is not False and t.get("enable", 1) not in (0, False),
                limit=c.get("limitIp") or 0)


def config(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        text = f.read()
    # many install scripts record "### name 2027-01-31" above each client
    dates = dict(re.findall(r"(?m)^\s*(?:###|#&|#!|#\$|#=#|#@|#%)\s*([^\s#]+)\s+(\d{4}-\d\d-\d\d)", text))
    text = re.sub(r"(?m)^\s*(?:#|//).*$", "", text)
    text = re.sub(r",(\s*[}\]])", r"\1", text)
    cfg = json.loads(text)
    inbounds = cfg.get("inbounds") or cfg.get("inbound") or []
    for ib in inbounds if isinstance(inbounds, list) else [inbounds]:
        proto = PROTOS.get(ib.get("protocol"))
        if not proto:
            continue
        settings = obj(ib.get("settings"))
        clients = settings.get("clients") or ([settings] if settings.get("password") else [])
        if clients:
            add_path(proto, obj(ib.get("streamSettings")))
        for c in clients:
            add(proto, c, settings.get("method", ""), expiry=dates.get(c.get("email")))


failed = []
split = sorted(p[len(ROOT):] for p in glob.glob(ROOT + "/etc/v2ray-agent/xray/conf/*.json"))
for reader, files in ((panel, ("/etc/x-ui/x-ui.db", "/etc/x-ui-english/x-ui.db", "/etc/3x-ui/x-ui.db")),
                      (config, ("/etc/xray/config.json", "/usr/local/etc/xray/config.json",
                                "/etc/v2ray/config.json", "/usr/local/etc/v2ray/config.json",
                                "/usr/local/x-ui/bin/config.json", *split))):
    for name in files:
        if os.path.isfile(ROOT + name):
            try:
                reader(ROOT + name)
            except Exception as e:
                failed.append("%s: %s" % (name, e))
if failed:          # never purge what could not be read
    sys.exit("Could not read:\n  " + "\n  ".join(failed))

admins = set()
with open(ROOT + "/etc/group") as f:
    for line in f:
        p = line.strip().split(":")
        if len(p) == 4 and p[0] in ("sudo", "admin", "wheel", "root"):
            admins.update(p[3].split(","))
ssh, untouched = [], []
with open(ROOT + "/etc/passwd") as f:
    for line in f:
        p = line.strip().split(":")
        if len(p) == 7 and p[2].isdigit() and 1000 <= int(p[2]) < 65534 and p[0] != "nobody" and p[0] not in admins:
            ok = p[6] in ("/bin/false", "/usr/bin/false", "/sbin/nologin", "/usr/sbin/nologin") and re.match(r"^[A-Za-z0-9_-]{3,32}$", p[0])
            (ssh if ok else untouched).append(p[0])
data = {"users": users, "paths": paths, "ssh": ssh, "ssh_untouched": untouched,
        "ssh_limit": LIMIT, "warnings": sorted(set(warnings))}
with open(OUT + ".tmp", "w") as f:
    json.dump(data, f, indent=1)
os.replace(OUT + ".tmp", OUT)
for w in data["warnings"]:
    print("  ! " + w)
print("Found: %d Xray accounts, %d SSH accounts" % (len(users), len(ssh)))
LEGACYPY
    )
}

legacy_ssh_safe() {   # the purge stops dropbear / sslh / stunnel: the admin must not depend on them
    local port; port="$(awk '{print $4}' <<<"${SSH_CONNECTION:-}")"; port="${port:-22}"
    ss -Htlnp "sport = :$port" 2>/dev/null | grep -qE '"(sshd|systemd)"'
}

EYAD_PORTS="80 443 8080 8081 8443 2053 2083 2087 2096 8444 8880 8885 2052 2082 2086 2095 7100 7200 7300 10001 10002 10003 10004 10005 10006 10007 10085 5300 5667 36712 1194"

purge_conflicting_ports() {   # kill whatever still holds a port EYAD TECH needs; never sshd, systemd, eyad*, or the SSH port
    local port line pid name keep
    keep="$(ssh_ports)"
    for port in $EYAD_PORTS; do
        grep -qx "$port" <<<"$keep" && continue
        while IFS= read -r line; do
            pid="$(grep -oE 'pid=[0-9]+' <<<"$line" | head -1 | cut -d= -f2)"
            name="$(grep -oE '\(\("[^"]+"' <<<"$line" | head -1 | tr -d '("')"
            [[ -n "$pid" && "$pid" != "$$" ]] || continue
            case "$name" in sshd|sshd-*|systemd*|eyad*) continue ;; esac
            kill -9 "$pid" >>"$LOG_FILE" 2>&1
        done < <(ss -Htulpn "( sport = :$port )" 2>/dev/null)
    done
    sleep 1
}

legacy_purge() {
    local u f
    for u in x-ui 3x-ui v2ray v2ray@ dropbear stunnel4 sslh squid apache2 caddy lighttpd ws-epro ws-dropbear ws-openssh ws-stunnel trojan-go \
             badvpn-udpgw udp-mini xray xray@ udp-custom udp-request zivpn hysteria hysteria-server client-sldns server-sldns \
             $(systemctl list-unit-files --no-legend 'ws-*' 'ohp*' 2>/dev/null | awk '{sub(/\.service$/, "", $1); print $1}'); do
        [[ "$u" == eyad* ]] && continue
        systemctl disable --now "$u" >>"$LOG_FILE" 2>&1
        rm -rf "/etc/systemd/system/$u.service" "/etc/systemd/system/$u.service.d"
    done
    systemctl stop nginx haproxy >>"$LOG_FILE" 2>&1
    purge_conflicting_ports
    pkill -9 -x DIOS 2>/dev/null || true
    rm -rf /usr/local/x-ui /etc/x-ui /etc/v2ray /usr/local/etc/v2ray /etc/dropbear
    rm -rf /etc/ADMcgh /etc/ADM-MANAGER /etc/newadm /etc/vpsmanager /etc/gerenciar
    for d in /etc/chumo*; do [[ -e "$d" ]] && rm -rf "$d"; done
    rm -f /usr/local/bin/x-ui /usr/bin/x-ui /usr/local/bin/v2ray /usr/local/bin/xray /usr/local/etc/xray/config.json
    for f in /bin/menu /usr/bin/menu /usr/sbin/menu /usr/local/bin/menu; do [[ "$f" -ef "$0" ]] || rm -f "$f"; done
    for f in /root/.bashrc /root/.profile /etc/profile /etc/bash.bashrc; do   # legacy auto-launch lines (backed up above)
        [[ -f "$f" ]] || continue
        sed -i -E '/eyadtech|EYAD/! { /^[[:space:]]*((\/[^[:space:]]*\/)?(menu|chumo|adm))([[:space:]]|;|&|$)|ADMcgh|chumo/d }' "$f"
    done
    hash -r 2>/dev/null
    # only cron files that belong to a VPN script; system and eyadtech files are never touched
    for f in /etc/cron.d/*; do
        [[ -f "$f" ]] || continue
        case "${f##*/}" in eyad*|e2scrub_all|sysstat|php|popularity-contest|apt*|logrotate|certbot|mdadm|anacron) continue ;; esac
        grep -qiE 'xray|v2ray|x-ui|trojan|badvpn|stunnel|dropbear|sslh|squid|(^|[ /])ws-|/bin/menu|vpn|autokill|tendang|userexpired|(^|[ /])xp([ ;_-]|$)' "$f" \
            || [[ "${f##*/}" == xp* ]] || continue
        rm -f "$f"
    done
    rm -f /etc/nginx/conf.d/*.conf /etc/nginx/sites-enabled/* /etc/nginx/sites-available/default \
          /etc/nginx/snippets/tls-router-proxy.conf
    if command -v nginx >/dev/null 2>&1 && [[ -d /etc/nginx ]]; then   # clean main config: no legacy listen 443 or stream{}
        mkdir -p /etc/nginx/conf.d
        cat > /etc/nginx/nginx.conf <<'NGXEOF'
user www-data;
worker_processes auto;
pid /run/nginx.pid;
worker_rlimit_nofile 65535;

events {
    worker_connections 8192;
}

http {
    sendfile on;
    tcp_nopush on;
    types_hash_max_size 2048;
    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    access_log /var/log/nginx/access.log;
    error_log /var/log/nginx/error.log;
    include /etc/nginx/conf.d/*.conf;
}
NGXEOF
    fi
    systemctl daemon-reload
    systemctl is-active --quiet ssh sshd ssh.socket 2>/dev/null || systemctl start ssh >>"$LOG_FILE" 2>&1
}

legacy_start() {    # menu option 3, before full_install
    local yes
    ui_page "MIGRATE FROM ANOTHER SCRIPT"
    if [[ -f "$LEGACY_IMPORT" ]]; then
        warn "An unfinished migration was found: its saved accounts will be imported."
        return 0
    fi
    warn "This REMOVES the old VPN script or panel, its Nginx sites and its services."
    ui_note "Websites served by Nginx on this server stop working."
    ui_note "A full safety backup is saved first: /root/legacy-script-backup-<timestamp>.tar.gz"
    ui_note "Old links keep working only for WebSocket accounts, with the SAME domain."
    echo
    confirm "Start the migration?" || return 1
    command -v python3 >/dev/null 2>&1 || { err "python3 is required."; return 1; }
    legacy_ssh_safe || { err "Your SSH port is not served by sshd (dropbear/sslh?). Reconnect on the OpenSSH port first."; return 1; }
    ask_num "Device limit for imported accounts (0 = unlimited)" 1 0 100000 || return 1
    : >>"$LOG_FILE"
    legacy_backup || { err "Safety backup failed. Nothing was changed."; return 1; }
    ok "Backup: $LEGACY_TAR"
    legacy_extract "$NUM" || { rm -f "$LEGACY_IMPORT"; err "Could not read the old accounts. Nothing was changed."; return 1; }
    python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$LEGACY_IMPORT" || { err "Import file is invalid. Nothing was changed."; return 1; }
    confirm "Remove the old script now and install EYAD TECH?" || { rm -f "$LEGACY_IMPORT"; return 1; }
    legacy_purge
}

legacy_inject() {   # after full_install: put the saved accounts into EYAD TECH
    local out
    [[ -f "$LEGACY_IMPORT" && -f "$EG_CORE" ]] || return 0
    out="$(python3 - "$EG_CORE" "$LEGACY_IMPORT" <<'INJECTPY'
import importlib.util, json, sys

spec = importlib.util.spec_from_file_location("core", sys.argv[1])
core = importlib.util.module_from_spec(spec)
spec.loader.exec_module(core)
with open(sys.argv[2]) as f:
    data = json.load(f)
GB = 1024 ** 3
core.migrate()
with core.locked():
    cfg, susp = core.load_xray(), core.susp_load()
    rows = {tuple(x.split("|")[:2]): x for x in core.read_lines(core.XDB)}
    quotas, limits = core.quotas(), {}
    for u in data["users"]:
        p, n = u["proto"], u["name"]
        email = "%s@%s" % (n, p)
        client = {"email": email, "id" if p in ("vless", "vmess") else "password": u["secret"]}
        if p == "vmess":
            client["alterId"] = 0
        if p == "ss":
            client["method"] = u["method"]
        live = core.clients(cfg, p)
        live[:] = [c for c in live if c.get("email") != email]
        if u["suspend"]:
            susp["%s:%s" % (p, n)] = client
        else:
            live.append(client)
        state = {"": "active", "expired": "expired"}.get(u["suspend"], "suspended")
        rows[(p, n)] = "%s|%s|%s|%s" % (p, n, u["expiry"], state)
        limits[(p, n)] = (u["limit"], u["suspend"] or "active")
        cap = -(-u["quota"] // GB)          # whole GB; "used" keeps the exact remainder
        quotas[(p, n)] = [cap, max(0, cap * GB - (u["quota"] - u["used"])) if cap else 0]
    core.susp_save(susp)
    core.write_lines(core.XDB, list(rows.values()), 0o644)
    core.save_quotas(quotas)
    for (p, n), (dev, status) in limits.items():
        core.set_limit(p, n, maxdev=dev, status=status)
    for name in data["ssh"]:
        core.set_limit("ssh", name, maxdev=data["ssh_limit"], status="active")
    core.apply_xray(cfg)                    # one test + one restart, old config back on failure
count = lambda p: sum(u["proto"] == p for u in data["users"])
print("COUNTS %d %d %d %d %d" % (len(data["ssh"]), count("vless"), count("vmess"), count("trojan"), count("ss")))
print("OFF %d" % sum(bool(u["suspend"]) for u in data["users"]))
print("QUOTA %d" % sum(u["quota"] > 0 for u in data["users"]))
if data["ssh_untouched"]:
    print("UNTOUCHED " + " ".join(data["ssh_untouched"]))
for path, proto in data["paths"].items():
    print("PATH %s|%s" % (proto, path))
for w in data["warnings"]:
    print("WARN " + w)
INJECTPY
)" || { err "Import failed: accounts are kept in $LEGACY_IMPORT and retried on the next 'menu'."; return 1; }

    local c_ssh c_vl c_vm c_tr c_ss off quota
    read -r _ c_ssh c_vl c_vm c_tr c_ss < <(grep '^COUNTS ' <<<"$out")
    off="$(awk '$1=="OFF"{print $2}' <<<"$out")"; quota="$(awk '$1=="QUOTA"{print $2}' <<<"$out")"
    (( quota > 0 )) && touch "$APP_DIR/.keep_usage"   # imported quotas are totals, not daily allowances
    sed -n 's/^PATH //p' <<<"$out" > "$LEGACY_PATHS"
    if [[ -s "$LEGACY_PATHS" ]]; then
        cp -p "$NGINX_CONF" "$NGINX_CONF.pre-legacy" 2>/dev/null
        if ! write_nginx_conf "$(domains_all | tr '\n' ' ')" >>"$LOG_FILE" 2>&1; then
            rm -f "$LEGACY_PATHS"; mv -f "$NGINX_CONF.pre-legacy" "$NGINX_CONF"; nginx_apply >>"$LOG_FILE" 2>&1
            warn "Old WebSocket paths could not be added: those links need the new path."
        fi
        rm -f "$NGINX_CONF.pre-legacy"
    fi
    rm -f "$LEGACY_IMPORT"
    xray_db_sync >>"$LOG_FILE" 2>&1      # every client in config.json is listed in 'menu'

    echo
    ui_title "MIGRATION COMPLETE"
    ui_kv "SSH" "$c_ssh"; ui_kv "VLESS" "$c_vl"; ui_kv "VMess" "$c_vm"; ui_kv "Trojan" "$c_tr"; ui_kv "SS" "$c_ss"
    ui_kv "Disabled" "$off (expired / over quota)"
    ui_bot
    sed -n 's/^WARN /  ! /p' <<<"$out"
    grep -q '^UNTOUCHED ' <<<"$out" && warn "Login-shell users left as they are (not managed): $(sed -n 's/^UNTOUCHED //p' <<<"$out")"
    (( quota > 0 )) && warn "Nightly usage reset is OFF on this server, so imported quotas stay totals."
    grep -qiE 'xray|v2ray|x-ui|autokill|userdel|/menu|xp' /etc/crontab <(crontab -l 2>/dev/null) 2>/dev/null \
        && warn "Old entries may remain in /etc/crontab or root's crontab: check them."
    pause
}

main() {
    check_root
    if [[ "$1" == "--cleanup" ]]; then cleanup_expired; exit 0; fi
    if [[ "$1" == "--backup"  ]]; then create_backup full && exit 0; exit 1; fi
    case "$1" in
        --auto-backup|--tg-backup) pro_auto_backup; exit $? ;;
        --backup-now)      pro_manual_backup; exit $? ;;
        --bot)             shift; bot_cli "$@"; exit $? ;;
        --bot-update)      bot_update; exit $? ;;
        --watchdog)  pro_watchdog_run; exit 0 ;;
        --renew-ssl) pro_renew_ssl; exit $? ;;
        --daily-vip-maintenance) pro_daily_maintenance; exit $? ;;
        --post-boot) pro_post_boot; exit 0 ;;
        --debounce-backup) exit 0 ;;                 # retired: the instant watcher is gone
        --shutdown-backup) shutdown_backup; exit $? ;;
        --vps-check|--vps-short) exit 0 ;;             # retired: ignore a leftover cron job or old bot
        --ssl-retry)       ssl_retry_run; exit $? ;;
        --online-count)    count_online; exit 0 ;;
        tlsp-setup|--tlsp-setup)
            : >>"$LOG_FILE"
            setup_tlsp_server 2>&1 | tee -a "$LOG_FILE"
            (( PIPESTATUS[0] == 0 )) || warn "TLSP server setup skipped/failed (non-fatal)"
            tlsp_status; exit 0 ;;
        --tlsp-rotate)     tlsp_rotate; exit $? ;;
        --tlsp-token)      [[ -t 1 ]] || { echo "${M}Run this in a terminal." >&2; exit 1; }; printf '%s' "$M"; tlsp_get TLSP_TOKEN '-'; exit 0 ;;
        --pin)             pin_set "$2" "$3"; exit $? ;;
        --account-card)    valid_name "$3" && account_card "$2" "$3" "$4"; exit $? ;;
        --ovpn-export)     ovpn_installed && ovpn_export >&2 && { ovpn_client_file udp; ovpn_client_file tcp; }; exit $? ;;
        --msg-remove) valid_name "$2" && msg_user_remove "$2"; exit 0 ;;
    esac
    if [[ "$1" == "--autostart" ]]; then
        case "$2" in
            off) touch "$APP_DIR/.no_autostart"; echo "${M}auto-open OFF"; exit 0 ;;
            on)  rm -f "$APP_DIR/.no_autostart"; install_autostart; echo "${M}auto-open ON"; exit 0 ;;
            *)   echo "${M}usage: menu --autostart on|off"; exit 1 ;;
        esac
    fi
    if [[ "$1" == "--selftest" ]]; then selftest_run; exit $?; fi
    check_os
    mkdir -p "$APP_DIR"; touch "$DB_FILE"
    if [[ "$1" == "--restore" ]]; then pro_restore "$2" || exit 1; main_menu; return; fi
    # lost marker on a live server: treat as installed, never reinstall over accounts
    [[ ! -f "$FLAG_FILE" && -s "$DB_FILE" && -s "$XRAY_CONF" ]] && touch "$FLAG_FILE"
    if [[ ! -f "$FLAG_FILE" ]]; then
        local first=""
        while true; do
            ui_welcome
            ui_select first
            [[ "$first" == exit || "$first" == x ]] && exit 0
            if [[ "$first" == 3 ]]; then
                legacy_start && break
                pause; continue
            fi
            [[ "$first" == 2 ]] || break
            pro_migrate_menu && { main_menu; return; }
            confirm "Restore did not finish. Back to the first screen?" || exit 1
        done
        full_install || { err "Installation failed. Check $LOG_FILE"; exit 1; }
    else
        if [[ "$0" != /usr/local/bin/menu ]]; then
            install_shortcut >/dev/null 2>&1    # refresh 'menu' with this (latest) version
        fi
        if [[ "$(cat "$APP_DIR/.version" 2>/dev/null)" != "$BUILD_STAMP" ]]; then
            eyad_hooks_install >>"$LOG_FILE" 2>&1
            upgrade_ssh_ws
            if [[ -f "$TLSP_CONF" ]]; then      # replaces the old relay and the test token
                setup_tlsp_server >>"$LOG_FILE" 2>&1 || warn "TLSP update failed (see $LOG_FILE)."
            fi
            pro_watchdog_auto >>"$LOG_FILE" 2>&1
        fi
    fi
    [[ -f "$LEGACY_IMPORT" && -f "$FLAG_FILE" ]] && legacy_inject
    main_menu
}

# ============================================================================
#  helpers + SSH tools + Xray tools
# ============================================================================
EXPORT_DIR="/root/eyad-exports"
BACKUP_DIR="/root/eyad-backups"
MSG_DIR="$APP_DIR/messages"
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

tunnel_shell() { case "$1" in /bin/false|/usr/bin/false|/sbin/nologin|/usr/sbin/nologin) return 0 ;; *) return 1 ;; esac; }
ssh_is_managed() {   # tunnel-only account (never an admin / login user)
    local u="$1" uid sh
    uid="$(id -u "$u" 2>/dev/null)" || return 1
    [[ "$uid" -ge 1000 && "$u" != "nobody" ]] || return 1
    sh="$(getent passwd "$u" | cut -d: -f7)"
    tunnel_shell "$sh" || return 1
    id -nG "$u" | tr ' ' '\n' | grep -qxE 'sudo|admin|root' && return 1
    return 0
}

ssh_exp_days() {   # expiry day of an SSH account (empty = never); while our lock (day 0) is on, the day saved before it
    local d; d="$(getent shadow "$1" 2>/dev/null | cut -d: -f8)"
    if [[ "$d" == "0" ]]; then
        d="$(jq -r --arg u "$1" '.[$u] // empty' "$APP_DIR/ssh_saved_expiry.json" 2>/dev/null)"
        [[ -n "$d" ]] || d=0
    fi
    echo "$d"
}
ssh_exp_text() {
    local d; d="$(ssh_exp_days "$1")"
    if [[ -z "$d" || "$d" == "-1" ]]; then echo "never"; else date -u -d "@$((d*86400))" +%F; fi
}
ssh_is_expired() {
    local d t; d="$(ssh_exp_days "$1")"
    [[ -z "$d" || "$d" == "-1" ]] && return 1
    t=$(( $(date +%s) / 86400 ))
    (( d <= t ))       # same rule as the system: no login from the expiry date on
}
ssh_online() { local c; c="$(pgrep -fc "^sshd(-session)?: ${1}(@.*)?\$" 2>/dev/null)"; echo "${c:-0}"; }

ssh_limit_get() { local v; v="$(eg limit-get ssh "$1" 2>/dev/null)"; [[ "$v" =~ ^[1-9][0-9]*$ ]] && echo "$v"; }
ssh_limit_set() { eg limit-set ssh "$1" "$2"; }    # user n   (0 = no limit)

ssh_table() {        # ssh_table <all|active|expired|online> [search]
    local mode="$1" q="${2,,}" u n=0 st on lim mark
    local -A vpn=()
    if ovpn_installed; then
        while IFS='|' read -r u _; do [[ -n "$u" ]] && vpn[$u]=$(( ${vpn[$u]:-0} + 1 )); done < <(eg ovpn-sessions 2>/dev/null)
    fi
    ui_thead "#" "Username" "Status"
    while read -r u; do
        [[ -z "$u" ]] && continue
        [[ -n "$q" && "${u,,}" != *"$q"* ]] && continue
        if ssh_is_expired "$u"; then st="expired"; elif [[ "$(passwd -S "$u" 2>/dev/null | awk '{print $2}')" == L* ]]; then st="locked"; else st="active"; fi
        on=$(( $(ssh_online "$u") + ${vpn[$u]:-0} ))
        case "$mode" in
            active)  [[ "$st" == "active"  ]] || continue ;;
            expired) [[ "$st" == "expired" ]] || continue ;;
            online)  [[ "$on" -gt 0 ]] || continue ;;
        esac
        lim="$(ssh_limit_get "$u")"; mark=""; ssh_is_managed "$u" || mark=" · protected"
        n=$((n+1))
        ui_trow "$n" "$u" "$st" "expires $(ssh_exp_text "$u") · online $on · limit ${lim:--}${mark}"
    done < <(ssh_users)
    ui_tend
}
ssh_list_inline() { ssh_table all; echo; }



ssh_bulk() {
    save_on_change_backup
    local prefix cnt days lim i u p out="" f n=0
    ui_page "SSH › BULK CREATE"
    ui_in "Username prefix" prefix
    valid_name "${prefix}01" || { err "Invalid prefix."; pause; return; }
    ask_num "Accounts" 5 1 100 || { pause; return; }; cnt="$NUM"
    ask_num "Days" 30 1 3650 || { pause; return; }; days="$NUM"
    ask_num "Devices (0 = unlimited)" 1 0 100000 || { pause; return; }; lim="$NUM"
    confirm "Create $cnt accounts (${prefix}01 ...)?" || return
    for ((i=1; i<=cnt; i++)); do
        u="$(printf '%s%02d' "$prefix" "$i")"
        if id "$u" &>/dev/null; then warn "skip $u (exists)"; continue; fi
        p="$(rand_pass)"
        if ssh_add_user "$u" "$p" "$days" "$lim" >/dev/null; then
            out+="${u} | ${p} | $(ssh_exp_text "$u")"$'\n'; n=$((n+1))
        else
            err "failed: $u"
        fi
    done
    echo; ui_title "CREATED"; ui_kv "Accounts" "$n"; ui_kv "Columns" "user | password | expires"; ui_bot
    [[ -n "$out" ]] && { echo; ui_val "$C_VAL" "${out%$'\n'}"; }
    echo
    if [[ -n "$out" ]] && confirm "Save to a root-only file?"; then
        f="$EXPORT_DIR/ssh-bulk-$(date +%F-%H%M).txt"
        save_export "$f" "Host: $(get_host)  Ports: 80 / 443 / 22"$'\n'"$out"
        ok "Saved: $f"
    fi
    pause
}

ssh_delete() {
    save_on_change_backup
    local u
    ui_page "SSH MANAGER › DELETE USER"
    ssh_list_inline
    ui_in "Number or username" u; ui_pick_user u
    [[ -n "$u" ]] && info "Selected: $u"
    valid_name "$u" || { err "Invalid name."; pause; return; }
    ssh_is_managed "$u" || { err "User not found or protected."; pause; return; }
    confirm "Delete '$u' permanently?" || { warn "Cancelled."; pause; return; }
    if eg delete ssh "$u"; then ok "User '$u' deleted."; else err "Delete failed."; fi
    pause
}

confirm_delete_all() {   # <count> <label> : only the exact word DELETE goes on
    local ans
    warn "This permanently deletes ALL $1 $2 account(s), active ones included."
    ui_in "Type DELETE to confirm" ans
    [[ "$ans" == "DELETE" ]]
}

ssh_bulk_delete() {   # expired|all : managed tunnel accounts only
    local mode="$1" u title="DELETE ALL EXPIRED"
    local -a names=()
    [[ "$mode" == all ]] && title="DELETE ALL USERS"
    ui_page "SSH › $title"
    while read -r u; do
        [[ -n "$u" ]] && ssh_is_managed "$u" || continue
        [[ "$mode" == all ]] || ssh_is_expired "$u" || continue
        valid_name "$u" || { warn "Skipped (name not manageable here): $u"; continue; }
        names+=("$u")
    done < <(ssh_users)
    bulk_delete_run ssh SSH "$mode" "${names[@]}"
    pause
}

xray_accounts() {   # <proto> : every account name (database, live config, suspended), once each
    local proto="$1"
    xray_db_sync
    {
        awk -F'|' -v p="$proto" '$1==p{print $2}' "$DB_FILE" 2>/dev/null
        jq -r --arg t "${proto}-ws" --arg s "@${proto}" '.inbounds[] | select(.tag==$t) | .settings.clients[]?
            | .email // "" | select(endswith($s)) | rtrimstr($s)' "$XRAY_CONF" 2>/dev/null
        jq -r --arg p "${proto}:" 'keys[] | select(startswith($p)) | ltrimstr($p)' "$APP_DIR/suspended_xray.json" 2>/dev/null
    } | awk 'NF && !seen[$0]++'
}

xray_bulk_delete() {   # <proto> <label> expired|all : this protocol only
    local proto="$1" label="$2" mode="$3" name exp today title="DELETE ALL EXPIRED" left
    local -a names=()
    [[ "$mode" == all ]] && title="DELETE ALL USERS"
    ui_page "${label^^} › $title"
    today="$(date +%F)"
    while read -r name; do
        [[ -n "$name" ]] || continue
        if [[ "$mode" != all ]]; then   # expired = expiry date already passed (same rule as the engine)
            exp="$(awk -F'|' -v p="$proto" -v n="$name" '$1==p && $2==n{print $3; exit}' "$DB_FILE" 2>/dev/null)"
            [[ "$exp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ && "$exp" < "$today" ]] || continue
        fi
        valid_name "$name" || { warn "Skipped (name not manageable here): $name"; continue; }
        names+=("$name")
    done < <(xray_accounts "$proto")
    bulk_delete_run "$proto" "$label" "$mode" "${names[@]}"
    if [[ "$mode" == all ]]; then
        left="$(jq -r --arg t "${proto}-ws" '[.inbounds[] | select(.tag==$t) | .settings.clients[]?] | length' "$XRAY_CONF" 2>/dev/null)"
        [[ "$left" =~ ^[1-9][0-9]*$ ]] && warn "$left client(s) are still in the $label config."
    fi
    pause
}

bulk_delete_run() {   # <proto> <label> expired|all <name>... : list, count, confirm, one engine call
    local proto="$1" label="$2" mode="$3" n=0 u
    shift 3
    if (( $# == 0 )); then
        if [[ "$mode" == all ]]; then info "No $label accounts to delete."; else info "Expired $label accounts found: 0"; fi
        return 0
    fi
    ui_thead "#" "Username" ""
    for u in "$@"; do n=$((n+1)); ui_trow "$n" "$u" "" ""; done
    ui_tend
    if [[ "$mode" == all ]]; then
        confirm_delete_all "$#" "$label" || { warn "Cancelled - nothing deleted."; return 0; }
    else
        info "Expired $label accounts found: $#"
        confirm "Delete these $# expired account(s) permanently?" || { warn "Cancelled - nothing deleted."; return 0; }
    fi
    save_on_change_backup
    if eg delete "$proto" "$@"; then ok "Deleted $# $label account(s)."
    else err "Some or all accounts were not deleted: check the list."; fi
}

ssh_edit() {
    save_on_change_backup
    local u c p
    ui_page "SSH › EDIT USER"
    ssh_list_inline
    ui_in "Number or username" u; ui_pick_user u
    [[ -n "$u" ]] && info "Selected: $u"
    if ! { valid_name "$u" && ssh_is_managed "$u"; }; then err "User not found or protected."; pause; return; fi
    ui_opts "1:Change password" "2:Set expiry (days from today)" "3:Device limit" "4:Lock / Unlock"
    ui_select c
    case "$c" in
        1) ui_in "Password" p; [[ -z "$p" ]] && p="$(rand_pass)"
           if echo "${u}:${p}" | chpasswd; then ssh_acc_save "$u" "$p"; ok "Password changed."; ui_copyline "PASSWORD" "$p"; else err "Failed."; fi ;;
        2) ask_num "Days" 30 1 3650 || { pause; return; }
           if chage -E "$(date -d "+${NUM} days" +%F)" "$u" && eg restore ssh "$u"; then ok "Active. Expires: $(ssh_exp_text "$u")"; else err "Failed."; fi ;;
        3) ask_num "Devices (0 = unlimited)" 1 0 100000 || { pause; return; }
           ssh_limit_set "$u" "$NUM" && ok "Limit saved." ;;
        4) if passwd -S "$u" 2>/dev/null | awk '{print $2}' | grep -q '^L'; then
               if eg restore ssh "$u"; then ok "Account unlocked."; else err "Not unlocked."; fi
           else
               if eg suspend ssh "$u" suspended; then ok "Account locked."; else err "Failed."; fi
           fi ;;
        menu) return ;;
        *) warn "Invalid option" ;;
    esac
    pause
}

ui_pick_user() {   # VAR : a number from the list becomes that username; a typed name still works
    local _n="${!1}"
    [[ "$_n" =~ ^[0-9]{1,4}$ && -n "${UI_PICK[10#$_n]:-}" ]] && printf -v "$1" '%s' "${UI_PICK[10#$_n]}"
    return 0
}
ssh_renew() {
    save_on_change_backup
    local u d t base
    ui_page "SSH MANAGER › RENEW USER"
    ssh_list_inline
    ui_in "Number or username" u; ui_pick_user u
    [[ -n "$u" ]] && info "Selected: $u"
    if ! { valid_name "$u" && ssh_is_managed "$u"; }; then err "User not found or protected."; pause; return; fi
    ask_num "Add days" 30 1 3650 || { pause; return; }
    d="$(ssh_exp_days "$u")"; t=$(( $(date +%s) / 86400 ))
    if [[ -z "$d" || "$d" == "-1" || "$d" -lt "$t" ]]; then base="$t"; else base="$d"; fi
    if chage -E "$(date -u -d "@$(( (base + NUM) * 86400 ))" +%F)" "$u" && eg restore ssh "$u"; then
        ok "New expiry: $(ssh_exp_text "$u") - account active, same password."
    else err "Renewal failed."; quota_hint ssh "$u"; fi
    pause
}

expired_renew_menu() {   # <proto> <label> : retained (locked / parked) accounts, renew one by number
    local proto="$1" label="$2" v n r name exp msg
    local -a rows=()
    while true; do
        mapfile -t rows < <(eg expired-list "$proto" 2>/dev/null)
        ui_page "${label^^} › EXPIRED - READY TO RENEW"
        if (( ${#rows[@]} == 0 )); then info "No expired $label accounts."; pause; return; fi
        ui_thead "#" "Username" "Status"
        n=0
        for r in "${rows[@]}"; do
            IFS='|' read -r _ name exp <<< "$r"
            n=$((n+1)); ui_trow "$n" "$name" "expired" "expired on $exp"
        done
        ui_tend
        ui_in "Number to renew (0 = back)" v
        case "${v,,}" in ""|0|menu) return ;; esac
        [[ "$v" =~ ^[0-9]{1,4}$ ]] && (( 10#$v >= 1 && 10#$v <= n )) || { err "Invalid number."; sleep 1; continue; }
        IFS='|' read -r _ name exp <<< "${rows[$((10#$v - 1))]}"
        info "Selected: $name"
        ask_num "Add days" 30 1 3650 || { pause; continue; }
        save_on_change_backup
        if msg="$(eg renew "$proto" "$name" "$NUM" 2>&1)"; then
            ok "$name: ${msg##*$'\n'} - same credentials and config."
        else
            err "$name: ${msg##*$'\n'}"; quota_hint "$proto" "$name"
        fi
        pause
    done
}

ssh_search() {
    local q
    ui_page "SSH › SEARCH"
    ui_in "Username" q
    echo; ssh_table all "$q"; pause
}


# connection limiter: kills the oldest extra SSH connections (checks every 20s)
setup_ssh_limiter() { eg_setup; }    # replaced by the Python limiter + bot

# ---------------------------------------------------------------------------
#  Xray helpers (VMess / VLESS / Trojan / Shadowsocks)
# ---------------------------------------------------------------------------
xray_stats_enabled() { jq -e '.api' "$XRAY_CONF" >/dev/null 2>&1; }

XRAY_API_GUARD="/usr/local/sbin/eyad-api-guard"
WS_HEARTBEAT='.inbounds |= map(if .streamSettings.network=="ws" then .streamSettings.wsSettings.heartbeatPeriod=30 else . end)'
WS_NO_HEARTBEAT='.inbounds |= map(if .streamSettings.wsSettings then del(.streamSettings.wsSettings.heartbeatPeriod) else . end)'

xray_api_guard() {   # HandlerService can rewrite Xray: keep tunnel customers away from 127.0.0.1:10085
    command -v iptables >/dev/null 2>&1 || return 1
    cat > "$XRAY_API_GUARD" <<'GUARD'
#!/bin/bash
# EYAD TECH - only root may reach the Xray API; root-run tunnel daemons may not
rule=(OUTPUT -p tcp -d 127.0.0.1 --dport 10085)
add() { while iptables -D "${rule[@]}" "$@" -j REJECT 2>/dev/null; do :; done; iptables -I "${rule[@]}" "$@" -j REJECT; }
rc=0
add -m owner ! --uid-owner 0 || rc=1          # SSH port forwarding and every other non-root process
for u in udp-custom eyad-hysteria; do         # these run as root and proxy for their users
    [[ -d "/sys/fs/cgroup/system.slice/$u.service" ]] || { systemctl is-active --quiet "$u" && rc=1; continue; }
    add -m cgroup --path "system.slice/$u.service" || rc=1
done
exit $rc
GUARD
    chmod 700 "$XRAY_API_GUARD"
    cat > /etc/systemd/system/eyad-api-guard.service <<UEOF
[Unit]
Description=EYAD TECH Xray API guard
After=ufw.service
Before=xray.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$XRAY_API_GUARD

[Install]
WantedBy=multi-user.target
UEOF
    local u
    for u in udp-custom eyad-hysteria; do   # a restarted unit has a new cgroup: re-apply the rule
        mkdir -p "/etc/systemd/system/$u.service.d"
        printf '[Service]\nExecStartPost=-%s\n' "$XRAY_API_GUARD" > "/etc/systemd/system/$u.service.d/eyad-api-guard.conf"
    done
    systemctl daemon-reload
    systemctl enable eyad-api-guard >/dev/null 2>&1
    "$XRAY_API_GUARD"
}

xray_enable_stats() {    # idempotent: traffic counters + live user management
    [[ -f "$XRAY_CONF" ]] || return 1
    local svc='["StatsService"]' before
    if xray_api_guard; then svc='["StatsService","HandlerService"]'
    else echo "Xray API guard failed: live user management stays off (Xray restarts instead)."; fi
    before="$(jq -S . "$XRAY_CONF")"
    xray_edit --argjson svc "$svc" '
      {type:"field",inboundTag:["api"],outboundTag:"api"} as $apirule |
      {type:"field",port:"10085",outboundTag:"blocked"} as $block |
      .stats = (.stats // {}) |
      .api = ((.api // {}) + {"tag":"api","services":((((.api.services) // []) - ["StatsService","HandlerService"]) + $svc)}) |
      .policy = ((.policy // {}) | .levels = ((.levels // {}) | .["0"] = (((.["0"]) // {}) + {"statsUserUplink":true,"statsUserDownlink":true}))) |
      (if any(.inbounds[]; .tag=="api") then . else
        .inbounds += [{"tag":"api","listen":"127.0.0.1","port":10085,"protocol":"dokodemo-door","settings":{"address":"127.0.0.1"}}] end) |
      .routing = ((.routing // {}) | .rules = ([$apirule,$block] + ((.rules // []) - [$apirule,$block]))) |
      (if any(.outbounds[]?; .tag=="blocked") then . else .outbounds += [{"protocol":"blackhole","tag":"blocked"}] end)
    ' || return 1
    [[ "$before" == "$(jq -S . "$XRAY_CONF")" ]] && return 0
    restart_xray
}

xray_db_sync() {   # list every Xray client of config.json (and every parked one) in the database; existing rows are never changed; never fails
    local proto email name susp="$APP_DIR/suspended_xray.json" exp
    command -v jq >/dev/null 2>&1 || return 0
    exp="$(date -d '+30 days' +%F)" || return 0
    (
        flock -w 10 8 || exit 0     # same lock as the account engine
        add() {     # email-or-name status : adds one row unless proto|name is already listed
            name="${1%@"$proto"}"
            valid_name "$name" || return 0          # no email / name the menu cannot manage: not listed
            awk -F'|' -v p="$proto" -v n="$name" '$1==p && $2==n{f=1} END{exit !f}' "$DB_FILE" 2>/dev/null && return 0
            [[ -s "$DB_FILE" && -n "$(tail -c1 "$DB_FILE")" ]] && echo >> "$DB_FILE"
            printf '%s|%s|%s|%s\n' "$proto" "$name" "$exp" "$2" >> "$DB_FILE"
        }
        # every client of every VLESS / VMess / Trojan / Shadowsocks inbound, whatever its tag
        while IFS=$'\t' read -r proto email; do
            add "$email" active
        done < <(jq -r '.inbounds[]?
            | select(.protocol == "vless" or .protocol == "vmess" or .protocol == "trojan" or .protocol == "shadowsocks")
            | (if .protocol == "shadowsocks" then "ss" else .protocol end) as $p
            | .settings.clients[]? | "\($p)\t\(.email // "")"' "$XRAY_CONF" 2>/dev/null)
        # parked (suspended) clients are no longer in config.json
        for proto in vless vmess trojan ss; do
            while read -r email; do add "$email" suspended; done < <(jq -r --arg p "${proto}:" \
                'keys[] | select(startswith($p)) | ltrimstr($p)' "$susp" 2>/dev/null)
        done
    ) 8>"${EG_LOCK:-/run/eyadtech-core.lock}" 2>/dev/null
    return 0
}

xray_status_list() {   # proto label mode(all|active|expired|suspended)
    local proto="$1" mode="$3" n=0 p name exp st m dbst
    local -A state=()
    xray_db_sync
    while IFS='|' read -r p name m st; do [[ "$p" == "$proto" ]] && state[$name]="$st"; done < <(eg list)
    ui_thead "#" "Username" "State"
    while IFS='|' read -r p name exp dbst _ || [[ -n "$p$name" ]]; do    # proto|name|expiry|status
        [[ "$p" == "$proto" ]] || continue
        case "$dbst" in active|expired|suspended) ;; *) dbst=active ;; esac   # 3-field rows: active
        [[ "$dbst" == active && -n "$exp" && "$exp" < "$(date +%F)" ]] && dbst=expired   # past expiry, as the core does
        st="${state[$name]:-$dbst}"
        [[ "$mode" == "all" || "$st" == "$mode" || ( "$mode" == suspended && ( "$st" == limit || "$st" == quota ) ) ]] || continue
        n=$((n+1)); ui_trow "$n" "$name" "$(eg_state_label "$st")" "expires $exp"
    done < "$DB_FILE"
    ui_tend
}

xray_account_text() {  # proto secret name
    local proto="$1" id="$2" name="$3"
    echo "EYAD TECH - ${proto^^} account"
    echo "Username : $name"
    echo "Secret   : $id"
    echo "Host     : $(get_host_v2)"
    if [[ "$proto" == vless ]]; then echo; vless_links_text "$id" "$name"
    else
        if tls_up; then echo; echo "TLS (443):"; make_link "$proto" "$id" "$name" tls; fi
        echo; echo "Non-TLS (80):"; make_link "$proto" "$id" "$name" none
    fi
    if [[ -s "$MSG_DIR/proto_${proto}.txt" ]]; then echo; cat "$MSG_DIR/proto_${proto}.txt"; fi
}

xray_conn_info() {   # proto label
    local proto="$1" path host
    case "$proto" in vless) path=/vless ;; vmess) path=/vmess ;; trojan) path=/trojan ;; ss) path=/ss ;; esac
    host="$(get_host_v2)"
    ui_page "${2^^} › CONNECTION"
    ui_title "WEBSOCKET"
    ui_kv "Address" "$host"
    ui_kv "Port TLS" "443$(tls_up || echo ' (no SSL)')"
    ui_kv "Port plain" "80 8080 8880 2052 2082 2086 2095"
    ui_kv "Path" "$path"
    ui_kv "Host/SNI" "$host"
    [[ "$proto" == "ss" ]] && ui_kv "Method" "$SS_METHOD"
    [[ "$proto" == "vmess" ]] && ui_kv "AlterId" "0 · security auto"
    [[ "$proto" == "vless" ]] && ui_kv "Encryption" "none"
    if [[ "$proto" == vless ]]; then
        ui_sec "XHTTP"
        ui_kv "Path" "/xhttp"
        ui_kv "Ports" "443 · 80"
        ui_sec "REALITY"
        ui_kv "Address" "$(get_ip):443"
        ui_kv "SNI" "$(reality_get REALITY_SNI)"
        ui_kv "Flow" "xtls-rprx-vision"
        ui_kv "ShortId" "$(reality_get REALITY_SHORT_ID)"
    fi
    ui_bot
    [[ "$proto" == vless ]] && ui_copyline "REALITY PUBLIC KEY" "$(reality_get REALITY_PUBLIC_KEY)"
    pause
}

xray_edit_user() {   # proto label
    local proto="$1" label="$2" tag="${1}-ws" name email c today cur base exp id
    ui_page "${label^^} MANAGER › EDIT USER"
    xray_db_sync
    xray_status_list "$proto" "$label" all
    ui_in "Number or username" name; ui_pick_user name
    [[ -n "$name" ]] && info "Selected: $name"
    valid_name "$name" || { err "Invalid name."; pause; return; }
    email="${name}@${proto}"
    grep -q "^${proto}|${name}|" "$DB_FILE" || xray_user_exists "$tag" "$email" \
        || jq -e --arg k "${proto}:${name}" 'has($k)' "$APP_DIR/suspended_xray.json" >/dev/null 2>&1 \
        || { err "User not found."; pause; return; }
    ui_opts "1:Extend validity (add days)" "2:Regenerate secret"
    ui_select c
    case "$c" in
        1) ask_num "Add days" 30 1 3650 || { pause; return; }
           today="$(date +%F)"
           cur="$(grep "^${proto}|${name}|" "$DB_FILE" 2>/dev/null | head -1 | cut -d'|' -f3)"
           if [[ -z "$cur" || "$cur" < "$today" ]]; then base="$today"; else base="$cur"; fi
           exp="$(date -d "$base +${NUM} days" +%F)"
           sed -i "/^${proto}|${name}|/d" "$DB_FILE"; echo "${proto}|${name}|${exp}|expired" >> "$DB_FILE"
           backup_mark_dirty
           if eg restore "$proto" "$name"; then ok "New expiry: $exp - account active, same config."
           else err "Expiry saved ($exp) but the account could not be re-activated."; quota_hint "$proto" "$name"; fi ;;
        2) xray_user_exists "$tag" "$email" || { err "Renew / resume the account first."; pause; return; }
           case "$proto" in
               vless|vmess) id="$(cat /proc/sys/kernel/random/uuid)" ;;
               *)           id="$(tr -d '-' < /proc/sys/kernel/random/uuid)" ;;
           esac
           if xray_edit --arg t "$tag" --arg e "$email" --arg id "$id" \
                '(.inbounds[] | select(.tag==$t) | .settings.clients[] | select(.email==$e)) |= (if has("id") then .id=$id else .password=$id end)' \
              && restart_xray; then
               backup_mark_dirty
               ok "Secret regenerated (old links stop working)."; print_links "$proto" "$id" "$name"
           else err "Failed."; fi ;;
        menu) return ;;
        *) warn "Invalid option" ;;
    esac
    pause
}

xray_suspend() {     # proto label  (toggle suspend / resume)
    save_on_change_backup
    local proto="$1" label="$2" name
    ui_page "${label^^} MANAGER › SUSPEND"
    xray_status_list "$proto" "$label" all
    ui_in "Number or username" name; ui_pick_user name
    [[ -n "$name" ]] && info "Selected: $name"
    valid_name "$name" || { err "Invalid name."; pause; return; }
    if xray_user_exists "${proto}-ws" "${name}@${proto}"; then
        if eg suspend "$proto" "$name" suspended; then ok "User suspended."; else err "Failed."; fi
    elif grep -q "^${proto}|${name}|" "$DB_FILE" 2>/dev/null; then
        if eg restore "$proto" "$name"; then ok "User resumed."; else err "Not resumed."; fi
    else
        err "User not found."
    fi
    pause
}

xray_traffic() {     # proto label
    local proto="$1" tag="${1}-ws" raw email up dn tu=0 td=0 n=0
    ui_page "${2^^} › TRAFFIC"
    if ! xray_stats_enabled; then
        confirm "Enable traffic stats (restarts Xray)?" && xray_enable_stats || { pause; return; }
    fi
    raw="$(eg traffic-json 2>/dev/null)"
    if [[ -z "$raw" ]]; then err "Could not read stats from Xray."; pause; return; fi
    ui_thead "#" "User" ""
    while read -r email; do
        [[ -z "$email" ]] && continue
        up="$(jq -r --arg n "user>>>${email}>>>traffic>>>uplink"   '[.stat[]? | select(.name==$n) | (.value // 0 | tonumber)] | add // 0' <<<"$raw")"
        dn="$(jq -r --arg n "user>>>${email}>>>traffic>>>downlink" '[.stat[]? | select(.name==$n) | (.value // 0 | tonumber)] | add // 0' <<<"$raw")"
        tu=$((tu+up)); td=$((td+dn)); n=$((n+1))
        ui_trow "$n" "${email%@*}" "" "up $(mb "$up") · down $(mb "$dn")"
    done < <(jq -r --arg t "$tag" '.inbounds[] | select(.tag==$t) | .settings.clients[].email' "$XRAY_CONF")
    ui_sec "TOTAL"
    ui_kv "Upload" "$(mb "$tu")"; ui_kv "Download" "$(mb "$td")"
    ui_bot
    confirm "Reset all counters?" && eg traffic-reset && ok "Counters reset."
    pause
}

xray_export_account() {   # proto label
    local proto="$1" tag="${1}-ws" name id txt f link
    ui_page "${2^^} › EXPORT"
    xray_status_list "$proto" "$2" all
    ui_in "Number or username" name; ui_pick_user name
    [[ -n "$name" ]] && info "Selected: $name"
    valid_name "$name" || { err "Invalid name."; pause; return; }
    id="$(xray_get_any_secret "$proto" "$name")"
    [[ -z "$id" ]] && { err "User not found."; pause; return; }
    txt="$(xray_account_text "$proto" "$id" "$name")"
    if ! xray_user_exists "$tag" "${name}@${proto}"; then
        warn "Account is expired or suspended: these links connect only after it is restored."
        txt="NOTE: expired or suspended: these links connect only after it is restored."$'\n'"$txt"
    fi
    f="$EXPORT_DIR/${proto}-${name}-$(date +%F).txt"
    save_export "$f" "$txt"
    ui_copyline "SECRET" "$id"
    print_links "$proto" "$id" "$name"
    echo; ui_title "EXPORT"; ui_kv "File" "$f"; ui_bot
    if confirm "Show QR code?"; then
        if tls_up; then link="$(make_link "$proto" "$id" "$name" tls)"; else link="$(make_link "$proto" "$id" "$name" none)"; fi
        [[ "$proto" == vless ]] && reality_up && link="$(link_reality "$id" "$name")"
        if ensure_pkg qrencode; then qrencode -t ansiutf8 "$link" | sed "s/^/$M/"; else warn "qrencode not available."; fi
    fi
    pause
}

xray_export_all() {   # proto label
    local proto="$1" tag="${1}-ws" email name id out="" f n=0 parked=0
    ui_page "${2^^} › EXPORT ALL"
    while read -r email; do
        [[ -z "$email" ]] && continue
        name="${email%@*}"; id="$(xray_get_secret "$tag" "$email")"
        out+="$(xray_account_text "$proto" "$id" "$name")"$'\n'"----------------------------------------"$'\n'
        n=$((n+1))
    done < <(jq -r --arg t "$tag" '.inbounds[] | select(.tag==$t) | .settings.clients[].email' "$XRAY_CONF")
    # parked (expired / suspended) clients are no longer in config.json
    while read -r name; do
        [[ -z "$name" ]] && continue
        xray_user_exists "$tag" "${name}@${proto}" && continue
        id="$(xray_get_any_secret "$proto" "$name")"
        [[ -z "$id" ]] && continue
        out+="NOTE: expired or suspended: these links connect only after it is restored."$'\n'
        out+="$(xray_account_text "$proto" "$id" "$name")"$'\n'"----------------------------------------"$'\n'
        n=$((n+1)); parked=$((parked+1))
    done < <(jq -r --arg p "${proto}:" 'keys[] | select(startswith($p)) | ltrimstr($p)' "$APP_DIR/suspended_xray.json" 2>/dev/null)
    ui_title "EXPORT"
    ui_kv "Accounts" "$n"
    (( parked )) && ui_kv "Parked" "$parked (expired / suspended)"
    if (( n )); then
        f="$EXPORT_DIR/${proto}-all-$(date +%F-%H%M).txt"
        save_export "$f" "$out"
        ui_kv "File" "$f"
    fi
    ui_bot
    pause
}


# ============================================================================
#  DOMAIN & SSL  /  SYSTEM MONITOR  /  SECURITY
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
    local d
    ui_page "DOMAIN & SSL › DOMAINS"
    ui_title "DOMAINS"
    ui_kv "Main" "$(get_domain || true)"
    if [[ -s "$APP_DIR/domains" ]]; then
        while read -r d; do ui_kv "Extra" "$d"; done < "$APP_DIR/domains"
    else ui_kv "Extra" "none"; fi
    ui_bot
    pause
}

dm_add() {
    save_on_change_backup
    local d
    ui_page "DOMAIN & SSL › ADD DOMAIN"
    [[ -z "$(get_domain)" ]] && { err "Set the main domain first."; pause; return; }
    ui_in "Extra domain" d; d="$(clean_domain "$d")"
    domains_all | grep -qx "$d" && { err "Domain already added."; pause; return; }
    check_domain_dns "$d" || { pause; return; }
    echo "$d" >> "$APP_DIR/domains"
    info "Requesting certificate..."
    if reissue_all; then ok "Domain added and SSL updated."
    else
        sed -i "/^${d//./\\\\.}\$/d" "$APP_DIR/domains"
        err "Failed."; tail -6 "$LOG_FILE" | ui_block "LOG"
    fi
    pause
}

dm_remove() {
    save_on_change_backup
    local d
    ui_page "DOMAIN & SSL › REMOVE DOMAIN"
    [[ -s "$APP_DIR/domains" ]] || { warn "No extra domains."; pause; return; }
    ui_block "EXTRA DOMAINS" < "$APP_DIR/domains"
    ui_in "Domain" d; d="${d,,}"
    grep -qx "$d" "$APP_DIR/domains" || { err "Not in the list."; pause; return; }
    confirm "Remove $d? (certificate keeps the name until re-issue)" || { pause; return; }
    sed -i "/^${d//./\\\\.}\$/d" "$APP_DIR/domains"
    write_nginx_conf "$(domains_all | tr '\n' ' ')" >>"$LOG_FILE" 2>&1
    haproxy_apply >>"$LOG_FILE" 2>&1
    ok "Removed."
    pause
}

dm_dns() {
    local d t a ip st
    ui_page "DOMAIN & SSL › DNS RECORDS"
    ui_in "Domain [$(get_domain)]" d; d="${d:-$(get_domain)}"; d="${d,,}"
    valid_domain "$d" || { err "Invalid domain."; pause; return; }
    ip="$(get_ip)"
    ui_title "DNS · $d"
    ui_kv "Server IP" "$ip"
    for t in A AAAA CNAME NS; do ui_kv "$t" "$(dig +short "$t" "$d" 2>/dev/null | tr '\n' ' ' | grep . || echo -)"; done
    a="$(dig +short A "$d" 2>/dev/null | grep -E '^[0-9.]+$' | head -1)"
    if [[ -z "$a" ]]; then st="no A record"
    elif [[ "$a" == "$ip" ]]; then st="points here (DNS only)"
    elif is_cf_ip "$a"; then st="Cloudflare proxied"
    else st="points elsewhere"; fi
    ui_kv "Status" "$st"
    ui_bot
    pause
}

dm_verify() {
    local d
    ui_page "DOMAIN & SSL › VERIFY"
    ui_in "Domain [$(get_domain)]" d; d="${d:-$(get_domain)}"; d="${d,,}"
    check_domain_dns "$d"
    pause
}

dm_install() {
    ui_page "DOMAIN & SSL › INSTALL SSL"
    [[ -z "$(get_domain)" ]] && { err "Set the main domain first."; pause; return; }
    check_domain_dns "$(get_domain)" || { pause; return; }
    info "Requesting certificate..."
    if reissue_all; then ok "SSL installed."; else err "Failed."; tail -6 "$LOG_FILE" | ui_block "LOG"; fi
    pause
}

dm_renew() {
    ui_page "DOMAIN & SSL › RENEW"
    if origin_active; then
        check_domain_dns "$(get_domain)" || { pause; return; }
        confirm "Replace the Origin certificate with a public one?" || { pause; return; }
    fi
    info "Renewing..."
    if SSL_FORCE=1 reissue_all; then ok "Certificate renewed ($(ssl_mode))."
    else err "Renewal failed."; tail -8 "$LOG_FILE" | ui_block "LOG"; fi
    pause
}

dm_auto() {
    ui_page "DOMAIN & SSL › AUTO-RENEW"
    if origin_active; then ui_title "AUTO-RENEW"; ui_kv "Mode" "Origin CA"; ui_kv "Timer" "off"; ui_kv "Switch" "option 8"; ui_bot; pause; return; fi
    acme_install >>"$LOG_FILE" 2>&1 && pro_install_ssl_cron
    ui_title "AUTO-RENEW"
    ui_kv "acme.sh" "$([[ -x "$ACME_HOME/acme.sh" ]] && echo installed || echo missing)"
    ui_kv "Daily check" "$([[ -f "$SSL_CRON" ]] && echo "02:45" || echo off)"
    ui_bot
    confirm "Run a renewal pre-check?" && ssl_precheck
    pause
}

ssl_precheck() {   # DNS + HTTP-01 path, without spending a CA request
    local d t; d="$(get_domain)"
    [[ -n "$d" ]] || { err "Set the main domain first."; return 1; }
    check_domain_dns "$d" || return 1
    t="eyad-$RANDOM$RANDOM"
    mkdir -p "$ACME_WEBROOT/.well-known/acme-challenge" && echo "$t" > "$ACME_WEBROOT/.well-known/acme-challenge/$t"
    if [[ "$(curl -s --max-time 8 "http://$d/.well-known/acme-challenge/$t")" == "$t" ]]; then ok "HTTP-01 path is reachable."
    else err "HTTP-01 path is not reachable on port 80."; fi
    rm -f "$ACME_WEBROOT/.well-known/acme-challenge/$t"
}

dm_cert_row() {   # dm_cert_row <fullchain> <domain> <label prefix> : one certificate block; returns 1 when absent
    local c="$1" d="$2" pre="$3" end left
    [[ -f "$c" ]] || return 1
    end="$(openssl x509 -enddate -noout -in "$c" | cut -d= -f2)"
    left=$(( ( $(date -d "$end" +%s) - $(date +%s) ) / 86400 ))
    if (( left < 15 )); then ui_row "${Y}▲ ${pre}$d${N}"; else ui_row "${G}● ${pre}$d${N}"; fi
    ui_kv "Expires" "$(date -d "$end" +%F)"
    ui_kv "Days left" "$left"
    ui_kv "Names" "$(openssl x509 -noout -ext subjectAltName -in "$c" 2>/dev/null | tail -1 | sed 's/DNS://g; s/^ *//')"
    return 0
}

dm_expiry() {
    local n=0 ssh_pre="" v2_pre=""
    ui_page "DOMAIN & SSL › CERTIFICATES"
    ui_title "CERTIFICATES"
    if domain_is_dual || [[ -f "$V2_FULLCHAIN" ]]; then ssh_pre="SSH / SSL · "; v2_pre="V2Ray / Xray · "; fi
    if dm_cert_row "$SSL_FULLCHAIN" "$(get_domain)" "$ssh_pre"; then n=$((n+1)); fi
    if domain_is_dual || [[ -f "$V2_FULLCHAIN" ]]; then
        (( n )) && ui_blank
        if dm_cert_row "$V2_FULLCHAIN" "$(get_domain_v2)" "$v2_pre"; then
            n=$((n+1))
        else
            ui_row "${Y}▲ ${v2_pre}$(get_domain_v2)${N}"; ui_kv "Status" "not issued yet (use Domain mode to request it)"
            n=$((n+1))
        fi
    fi
    (( n )) || ui_row "${D}none${N}"
    ui_bot
    pause
}

dm_https() {
    local d r code ver t
    ui_page "DOMAIN & SSL › CHECK HTTPS"
    ui_in "Domain [$(get_domain)]" d; d="${d:-$(get_domain)}"
    valid_domain "${d,,}" || { err "Invalid domain."; pause; return; }
    r="$(curl -s -o /dev/null --max-time 10 -w '%{http_code} %{ssl_verify_result} %{time_total}s' "https://${d}/" 2>/dev/null)"
    if [[ -z "$r" || "$r" == 000* ]]; then err "HTTPS connection failed."; pause; return; fi
    read -r code ver t <<<"$r"
    ui_title "HTTPS · $d"
    ui_kv "HTTP code" "$code"; ui_kv "Time" "$t"
    if [[ "$ver" == 0 ]]; then ui_check ok "certificate valid"; else ui_check fail "certificate not verified"; fi
    ui_bot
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
    ui_page "MONITOR › OVERVIEW"
    cpu="$(cpu_usage)"
    ui_title "SYSTEM"
    ui_kv "CPU" "${cpu}% ($(nproc) cores)"
    ui_kv "Load" "$(cut -d' ' -f1-3 /proc/loadavg)"
    ui_kv "RAM" "$(free -m | awk '/^Mem:/{printf "%s / %s MB (%.0f%%)", $3, $2, $3*100/$2}')"
    ui_kv "Swap" "$(free -m | awk '/^Swap:/{ if ($2>0) printf "%s / %s MB", $3, $2; else print "none"}')"
    ui_kv "Disk /" "$(df -h / | awk 'NR==2{printf "%s / %s (%s)", $3, $2, $5}')"
    ui_kv "Uptime" "$(uptime -p | sed 's/^up //')"
    ui_kv "IP" "$(get_ip)"
    ui_kv "OS" "$(lsb_release -ds 2>/dev/null | tr -d '"')"
    ui_kv "Kernel" "$(uname -r)"
    ui_bot
    pause
}

mon_network() {
    local i rx tx; i="$(main_iface)"
    ui_page "MONITOR › NETWORK"
    [[ -z "$i" ]] && { err "No default interface."; pause; return; }
    read -r rx tx <<<"$(net_bytes "$i")"
    ui_title "TRAFFIC"
    ui_kv "Interface" "$i"
    ui_kv "Download" "$(mb "$rx")"
    ui_kv "Upload" "$(mb "$tx")"
    ui_kv "Now" "$(net_rate "$i")"
    ui_bot
    pause
}

mon_services() {
    local s st
    ui_page "MONITOR › SERVICES"
    ui_title "SERVICES"
    for s in xray nginx haproxy ssh eyad-ws-ssh eyad-udpgw eyad-hysteria eyadtech-limiter fail2ban ufw cron; do
        st="$(systemctl is-active "$s" 2>/dev/null)"
        if [[ "$st" == "active" ]]; then ui_check ok "$s"; else ui_check skip "$s · ${st:-not installed}"; fi
    done
    ui_bot
    pause
}

mon_connections() {
    local p
    ui_page "MONITOR › CONNECTIONS"
    ui_title "ESTABLISHED"
    ui_kv "Total" "$(ss -Htn state established 2>/dev/null | wc -l)"
    for p in 22 80 443 8080; do ui_kv "Port $p" "$(ss -Htn state established "( sport = :$p )" 2>/dev/null | wc -l)"; done
    ui_bot
    ss -Htn state established '( sport = :80 or sport = :443 )' 2>/dev/null | awk '{print $4}' \
        | sed -E 's/:[0-9]+$//; s/^\[::ffff:(.*)\]$/\1/; s/[][]//g' | sort | uniq -c | sort -rn | head -8 \
        | awk '{printf "%-5s %s\n", $1, $2}' | ui_block "TOP CLIENT IPs · 80/443"
    pause
}

mon_speed() {
    local d u lat
    ui_page "MONITOR › SPEED TEST"
    info "Testing..."
    lat="$(ping -c3 -q 1.1.1.1 2>/dev/null | awk -F'/' '/rtt|round-trip/{print $5" ms"}')"
    d="$(curl -s -o /dev/null --max-time 10 -w '%{speed_download}' 'https://speed.cloudflare.com/__down?bytes=100000000' 2>/dev/null)"
    u="$(head -c 25000000 /dev/zero | curl -s -o /dev/null --max-time 15 -X POST --data-binary @- -w '%{speed_upload}' 'https://speed.cloudflare.com/__up' 2>/dev/null)"
    ui_title "SPEED"
    ui_kv "Latency" "${lat:--}"
    ui_kv "Download" "$(awk -v s="${d:-0}" 'BEGIN{printf "%.1f Mbit/s", s*8/1000000}')"
    ui_kv "Upload" "$(awk -v s="${u:-0}" 'BEGIN{printf "%.1f Mbit/s", s*8/1000000}')"
    ui_bot
    pause
}

mon_live() {
    local k i cpu l
    i="$(main_iface)"
    while true; do
        cpu="$(cpu_usage)"
        ui_page "MONITOR › LIVE"
        ui_title "LIVE"
        ui_kv "CPU" "${cpu}%"
        ui_kv "Load" "$(cut -d' ' -f1-3 /proc/loadavg)"
        ui_kv "RAM" "$(free -m | awk '/^Mem:/{printf "%s / %s MB (%.0f%%)", $3, $2, $3*100/$2}')"
        ui_kv "Disk /" "$(df -h / | awk 'NR==2{print $5" used"}')"
        ui_kv "Network" "$(net_rate "$i")"
        ui_kv "Conns" "$(ss -Htn state established 2>/dev/null | wc -l)"
        ui_sec "TOP PROCESSES"
        while IFS= read -r l; do ui_raw "$l"; done < <(ps -eo comm,%cpu,%mem --sort=-%cpu 2>/dev/null | sed 1d | head -5 | awk '{printf "%-15s %5s%% %5s%%\n", $1, $2, $3}')
        ui_sep; ui_row "${D}any key ▸ Back${N}"
        ui_bot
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
    ui_page "SECURITY › PROTECTION STATUS"
    pa="$(sshd -T 2>/dev/null | awk '/^passwordauthentication /{print $2}')"
    pr="$(sshd -T 2>/dev/null | awk '/^permitrootlogin /{print $2}')"
    ui_title "PROTECTION"
    ui_kv "UFW" "$(ufw status 2>/dev/null | head -1 | sed 's/Status: //')"
    ui_kv "Fail2Ban" "$(systemctl is-active fail2ban 2>/dev/null)"
    ui_kv "SSH pass" "${pa:-?}"
    ui_kv "Root login" "${pr:-?}"
    ui_kv "Auto updates" "$(systemctl is-enabled unattended-upgrades 2>/dev/null || echo not-installed)"
    ui_kv "Failed" "$(fail_ips | awk '{s+=$1} END{print s+0}') from $(fail_ips | wc -l) IPs"
    ui_kv "Ports" "$(ss -Htln | awk '{print $4}' | sed 's/.*://' | sort -un | tr '\n' ' ')"
    ui_bot
    pause
}

sec_failed() {
    ui_page "SECURITY › FAILED LOGINS"
    fail_ips | head -15 | awk '{printf "%-8s %s\n", $1, $2}' | ui_block "COUNT · IP"
    pause
}

sec_history() {
    ui_page "SECURITY › LOGIN HISTORY"
    last -n 20 -a 2>/dev/null | head -20 | tr -s ' ' | ui_block "LOGINS"
    lastb -n 10 2>/dev/null | head -10 | tr -s ' ' | ui_block "FAILED"
    pause
}

sec_suspicious() {
    local th ip
    ui_page "SECURITY › SUSPICIOUS"
    ask_num "Minimum failures" 10 1 1000 || { pause; return; }; th="$NUM"
    fail_ips | awk -v t="$th" '$1>=t {printf "%-8s %s\n", $1, $2}' | ui_block "FLAGGED IPs"
    auth_lines | grep -oE 'Invalid user [^ ]+' | awk '{print $3}' | sort | uniq -c | sort -rn | head -8 | awk '{printf "%-6s %s\n", $1, $2}' | ui_block "INVALID USERS"
    ui_in "Block IP [skip]" ip
    if [[ -n "$ip" ]]; then
        if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] && confirm "Block $ip?"; then ufw deny from "$ip" >>"$LOG_FILE" 2>&1 && ok "Blocked $ip."; else warn "Skipped."; fi
    fi
    pause
}

f2b_install() {   # [maxretry] [bantime]
    local ign="127.0.0.1/8 ::1" sp
    ensure_pkg fail2ban fail2ban-client || { err "Could not install fail2ban."; return 1; }
    [[ -n "$SSH_CLIENT" ]] && ign+=" ${SSH_CLIENT%% *}"
    sp="$(ssh_ports | paste -sd,)"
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
    ui_page "SECURITY › UPDATES"
    info "Checking..."
    apt-get update -y >>"$LOG_FILE" 2>&1
    n="$(apt-get -s dist-upgrade 2>/dev/null | grep '^Inst' | grep -ci security)"
    apt-get -s dist-upgrade 2>/dev/null | grep '^Inst' | grep -i security | awk '{print $2}' | head -15 | ui_block "PENDING SECURITY UPDATES: ${n:-0}"
    if [[ "${n:-0}" -gt 0 ]] && confirm "Install security updates now?"; then
        ensure_pkg unattended-upgrades unattended-upgrade && unattended-upgrade -v 2>&1 | tail -5 | ui_block "UPGRADE"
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
    ui_page "OPEN PORTS"
    ss -tulpn 2>/dev/null | awk 'NR>1{p=$7; sub(/^users:\(\("/,"",p); sub(/".*/,"",p); n=split($5,a,":"); printf "%-4s %-6s %s\n", $1, a[n], p}' \
        | sort -u -k2,2n | head -30 | ui_block "PROTO · PORT · PROCESS"
    pause
}

sec_users() {
    local c u
    while true; do
        ui_page "SECURITY › USERS"
        ui_thead "UID" "User" "State"
        awk -F: '$3==0 || ($3>=1000 && $1!="nobody"){print $1, $3}' /etc/passwd | {
            while read -r u id; do
                ui_trow "$id" "$u" "$(passwd -S "$u" 2>/dev/null | awk '{print ($2=="L")?"locked":"open"}')" "$(id -nG "$u" | tr ' ' ',')"
            done
            ui_tend
        }
        ui_opts "1:Lock user" "2:Unlock user" "3:Add to sudo" "4:Remove from sudo"
        ui_select c
        case "$c" in
            1|2|3|4)
                ui_in "Username" u
                if [[ "$u" == "root" ]] || ! valid_name "$u" || ! id "$u" &>/dev/null; then err "Invalid or protected user."; pause; continue; fi
                case "$c" in
                    1) confirm "Lock $u?" && usermod -L "$u" && pkill -KILL -u "$u" 2>/dev/null && ok "Locked." ;;
                    2) usermod -U "$u" && ok "Unlocked." ;;
                    3) confirm "Give $u full sudo rights?" && usermod -aG sudo "$u" && ok "Added to sudo." ;;
                    4) if [[ "$(getent group sudo | cut -d: -f4 | tr ',' '\n' | grep -vc "^$u\$")" -lt 1 ]]; then err "Refused: $u is the only sudo user."
                       else confirm "Remove $u from sudo?" && gpasswd -d "$u" sudo >/dev/null && ok "Removed."; fi ;;
                esac; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}


# ============================================================================
#  BACKUP & RESTORE  /  FIREWALL  /  LOGS  /  SERVER TOOLS
# ============================================================================

# ---------------------------- BACKUP & RESTORE ------------------------------
eb_crypt() {   # <seal|open> <in> <out>, password on stdin ; rc 2 = corrupted or tampered (or, new format, wrong password)
    local pw=""
    IFS= read -r pw
    EB_PW="$pw" python3 - "$@" <<'PYEOF'
# file = "EYADBK2 100000\n" + hex HMAC-SHA256(header + ciphertext) + "\n" + openssl ciphertext
import hashlib, hmac, os, subprocess, sys
mode, src, dst = sys.argv[1:4]
pw = os.environb.get(b"EB_PW", b"")
if not pw:
    sys.exit(1)
HEAD = b"EYADBK2 100000\n"

def tag(body):
    key = hashlib.pbkdf2_hmac("sha256", pw, b"eyad-mac-v2" + body[8:16], 100000)
    return hmac.new(key, HEAD + body, hashlib.sha256).hexdigest().encode()

def openssl(data, *args):
    r = subprocess.run(["openssl", "enc", "-aes-256-cbc", "-pbkdf2", "-pass", "env:EB_PW", *args],
                       input=data, capture_output=True)
    if r.returncode != 0:
        sys.exit(1)
    return r.stdout

with open(src, "rb") as f:
    data = f.read()
if mode == "seal":
    body = openssl(data, "-salt", "-iter", "100000")
    out = HEAD + tag(body) + b"\n" + body
elif data.startswith(b"Salted__"):                # made before v42: no tag, openssl's default iterations
    out = openssl(data, "-d")
else:
    parts = data.split(b"\n", 2)
    if (len(parts) != 3 or parts[0] + b"\n" != HEAD or not parts[2].startswith(b"Salted__")
            or not hmac.compare_digest(parts[1], tag(parts[2]))):
        sys.exit(2)
    out = openssl(parts[2], "-d", "-iter", "100000")
with os.fdopen(os.open(dst, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
    f.write(out)
PYEOF
}
EB_BAD="Corrupted or tampered backup (or wrong password): nothing was restored."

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
    [[ -s "$SERVER_INFO" ]] && grep -E '^DOMAIN_(SSH|V2RAY)=' "$SERVER_INFO" > "$st/misc/domain_info" 2>/dev/null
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
        if printf '%s' "$pw" | eb_crypt seal "$out" "$out.enc"; then rm -f "$out"; out="$out.enc"
        else rm -f "$out" "$out.enc"; return 1; fi    # never leave an unencrypted copy behind
    fi
    chmod 600 "$out"; BACKUP_LAST="$out"
    backup_prune
}

backup_list() {   # fills BK array and prints it
    mapfile -t BK < <(ls -1t "$BACKUP_DIR"/eyad-* 2>/dev/null)
    local i f
    ui_thead "#" "Backup" ""
    for i in "${!BK[@]}"; do
        f="${BK[$i]}"
        ui_trow "$((i+1))" "$(basename "$f")" "" "$(du -h "$f" | cut -f1) · $(date -r "$f" '+%F %H:%M')"
    done
    ui_tend
    (( ${#BK[@]} ))
}

backup_pick() {   # -> PICKED file
    backup_list || return 1
    ui_in "Backup number" n
    [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#BK[@]} )) || { err "Invalid number."; return 1; }
    PICKED="${BK[$((n-1))]}"
}

backup_create_ui() {
    local mode="$1" pw="" pw2
    ui_page "BACKUP › CREATE (${mode})"
    ui_title "BACKUP"; ui_kv "Scope" "$mode"; ui_kv "Contains" "secrets and keys"; ui_bot
    if confirm "Encrypt with a passphrase?"; then
        ui_secret "Passphrase" pw; ui_secret "Repeat" pw2
        [[ "$pw" == "$pw2" && -n "$pw" ]] || { err "Passphrases differ / empty."; pause; return; }
    fi
    if create_backup "$mode" "$pw"; then ok "Backup created."; ui_copyline "FILE" "$BACKUP_LAST"; else err "Backup failed."; fi
    pause
}

backup_restore() {
    local f plain st u line h exp ex scope n
    RESTORE_DONE=0
    ui_page "Restore backup"
    if [[ -n "${EYAD_RESTORE_FILE:-}" ]]; then PICKED="$EYAD_RESTORE_FILE"; else backup_pick || { pause; return; }; fi
    f="$PICKED"; plain="$f"
    st="$(mktemp -d)"
    if [[ "$f" == *.enc ]]; then
        if [[ -n "${EYAD_RESTORE_PASS:-}" ]]; then pw="$EYAD_RESTORE_PASS"; else ui_secret "Passphrase" pw; fi
        plain="$st/dec.tar.gz"
        printf '%s' "$pw" | eb_crypt open "$f" "$plain" 2>/dev/null \
            || { case $? in 2) err "$EB_BAD" ;; *) err "Wrong passphrase / corrupt file." ;; esac; rm -rf "$st"; pause; return; }
    fi
    archive_safe "$plain" || { err "Unsafe or damaged archive: nothing restored."; rm -rf "$st"; pause; return; }
    mkdir -p "$st/x"
    tar -xzf "$plain" -C "$st/x" 2>/dev/null || { err "Cannot read archive."; rm -rf "$st"; pause; return; }
    ui_title "ARCHIVE"; ui_kv "Contains" "$(ls "$st/x" | tr '\n' ' ')"; ui_bot
    ui_opts "1:Everything" "2:Xray + database only" "3:SSH accounts only"
    if [[ -n "${EYAD_RESTORE_SCOPE:-}" ]]; then scope="$EYAD_RESTORE_SCOPE"; else ui_select scope; fi
    [[ "$scope" =~ ^[123]$ ]] || { warn "Cancelled."; rm -rf "$st"; pause; return; }
    [[ -n "${EYAD_RESTORE_YES:-}" ]] || confirm "Overwrite current settings with this backup?" || { warn "Cancelled."; rm -rf "$st"; pause; return; }
    create_backup full "${EYAD_RESTORE_PASS:-}" >/dev/null 2>&1 && info "Safety backup: $BACKUP_LAST"

    if [[ "$scope" == 1 || "$scope" == 2 ]]; then
        [[ -d "$st/x/eyadtech" ]] && cp -a "$st/x/eyadtech/." "$APP_DIR/" && ok "Database files restored."
        if [[ -f "$st/x/xray/config.json" ]]; then
            cp -a "$XRAY_CONF" "$XRAY_CONF.pre-restore" 2>/dev/null; chmod 600 "$XRAY_CONF.pre-restore" 2>/dev/null
            cp "$st/x/xray/config.json" "$XRAY_CONF"; chmod 600 "$XRAY_CONF"
            if xray run -test -c "$XRAY_CONF" >/dev/null 2>&1 && systemctl restart xray && sleep 1 && systemctl is-active --quiet xray; then ok "Xray config restored."
            else err "Restored Xray config invalid - rolled back."; cp -a "$XRAY_CONF.pre-restore" "$XRAY_CONF"; systemctl restart xray; fi
        fi
    fi
    if [[ "$scope" == 1 ]]; then
        [[ -d "$st/x/letsencrypt" ]] && { mkdir -p /etc/letsencrypt; cp -a "$st/x/letsencrypt/." /etc/letsencrypt/; ok "SSL certificates restored."; }
        [[ -f "$st/x/misc/eyadtech_domain" ]] && cp -a "$st/x/misc/eyadtech_domain" "$DOMAIN_FILE"
        if [[ -s "$DOMAIN_FILE" ]]; then                  # older backups: one domain for both, unless domain_info says otherwise
            rd="$(tr -d '[:space:]' < "$DOMAIN_FILE")"; info_set DOMAIN_SSH "$rd"; info_set DOMAIN_V2RAY "$rd"
        fi
        if [[ -s "$st/x/misc/domain_info" ]]; then
            while IFS='=' read -r k v; do
                case "$k" in DOMAIN_SSH|DOMAIN_V2RAY) info_set "$k" "$v" ;; esac
            done < "$st/x/misc/domain_info"
        fi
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
            [[ "$u" =~ ^[a-z_][A-Za-z0-9_.-]{0,31}$ ]] || continue
            id "$u" &>/dev/null && continue
            line="$(grep "^${u}:" "$st/x/ssh/accounts.shadow")"
            h="$(cut -d: -f2 <<<"$line")"; ex="$(cut -d: -f8 <<<"$line")"
            if [[ -n "$ex" && "$ex" != "-1" ]]; then exp="$(date -u -d "@$((ex*86400))" +%F)"; useradd -M -s /bin/false -p "$h" -e "$exp" "$u" 2>/dev/null && n=$((n+1))
            else useradd -M -s /bin/false -p "$h" "$u" 2>/dev/null && n=$((n+1)); fi
        done < "$st/x/ssh/accounts.passwd"
        ok "$n SSH accounts restored (existing ones were kept)."
    fi
    [[ "$scope" != 3 ]] && { xray_upgrade_inbounds >>"$LOG_FILE" 2>&1 || warn "VLESS Reality / XHTTP not added."; }
    [[ "$scope" == 1 ]] && haproxy_apply >>"$LOG_FILE" 2>&1
    [[ "$scope" == 1 ]] && ovpn_restore
    backup_mark_dirty
    rm -rf "$st"; pw=""
    ok "Restore finished."; RESTORE_DONE=1
    [[ -n "${EYAD_RESTORE_YES:-}" ]] || pause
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

_temp_link_cleanup() {   # <server pid> <port>: stops the one-time server and closes its firewall port; safe to run twice
    [[ -n "${1:-}" ]] && kill "$1" 2>/dev/null
    [[ -n "${2:-}" ]] && ufw --force delete allow "${2}/tcp" >/dev/null 2>&1
    return 0
}
serve_link_guarded() {   # serve_link_guarded <file> <seconds>: one-time HTTP link; port closed and server killed on every exit (done, Ctrl+C, TERM, SSH drop)
    local f="$1" tmo="$2" port tok pid=""
    port=$((RANDOM % 40000 + 20000)); tok="$(tr -d '-' < /proc/sys/kernel/random/uuid)"
    trap '_temp_link_cleanup "$pid" "$port"' RETURN INT TERM HUP
    ufw allow "${port}/tcp" >/dev/null 2>&1
    ui_copyline "ONE-TIME LINK" "http://$(get_ip):${port}/${tok}"
    serve_once "$f" "$port" "$tok" "$tmo" & pid=$!
    wait "$pid" 2>/dev/null
    _temp_link_cleanup "$pid" "$port"
    trap - RETURN INT TERM HUP
}

backup_download() {
    local port tok q
    ui_page "BACKUP › DOWNLOAD"
    backup_pick || { pause; return; }
    ui_copyline "SCP" "scp root@$(get_ip):$PICKED ."
    echo
    q="Open a one-time plain HTTP link (5 min)?"
    [[ "$PICKED" == *.enc ]] || { warn "Not encrypted: no web link. Use the SCP line above."; pause; return; }
    if confirm "$q"; then
        serve_link_guarded "$PICKED" 300
        ok "Link closed."
    fi
    pause
}

backup_schedule() {
    local c k
    ui_menu_page "BACKUP › SCHEDULE"
    ui_title "SCHEDULE"
    ui_kv "Cron" "$(awk '!/^#/ && NF{print $1,$2,$3,$4,$5}' /etc/cron.d/eyadtech-backup 2>/dev/null | grep . || echo off)"
    ui_kv "Keep" "$(backup_keep)"
    ui_bot
    ui_opts "1:Daily 02:30 (unencrypted)" "2:Weekly Sun 02:30 (unencrypted)" "3:Off" "4:Copies to keep"
    ui_select c
    case "$c" in
        1) echo '30 2 * * * root /usr/local/bin/menu --backup >/dev/null 2>&1' > /etc/cron.d/eyadtech-backup; ok "Daily backup enabled." ;;
        2) echo '30 2 * * 0 root /usr/local/bin/menu --backup >/dev/null 2>&1' > /etc/cron.d/eyadtech-backup; ok "Weekly backup enabled." ;;
        3) rm -f /etc/cron.d/eyadtech-backup; ok "Scheduled backups off." ;;
        4) ask_num "Copies" 7 1 100 || { pause; return; }; k="$NUM"
           mkdir -p "$APP_DIR"; echo "KEEP=$k" > "$APP_DIR/backup.conf"; backup_prune; ok "Keeping the newest $k backups." ;;
        menu) return ;;
        *) warn "Invalid option" ;;
    esac
    pause
}

backup_manage() {
    local c
    ui_page "BACKUP › MANAGE"
    backup_list || { pause; return; }
    ui_opts "1:Delete one" "2:Keep only the newest $(backup_keep)"
    ui_select c
    [[ "$c" == menu ]] && return
    case "$c" in
        1) backup_pick && confirm "Delete $(basename "$PICKED")?" && rm -f "$PICKED" && ok "Deleted." ;;
        2) confirm "Prune to the newest $(backup_keep)?" && backup_prune && ok "Done." ;;
    esac
    pause
}


# ------------------------------- FIREWALL -----------------------------------
valid_port() { [[ "$1" =~ ^[0-9]+$ ]] && (( $1 >= 1 && $1 <= 65535 )); }
valid_ip()   {   # IPv4 / IPv6, with or without CIDR
    [[ "$1" =~ ^[0-9A-Fa-f:.]+(/[0-9]{1,3})?$ ]] && python3 -c 'import ipaddress,sys; ipaddress.ip_network(sys.argv[1], strict=False)' "$1" 2>/dev/null
}
ip_covers() {   # <ip or cidr> <address>
    python3 -c 'import ipaddress as i,sys; sys.exit(0 if i.ip_address(sys.argv[2]) in i.ip_network(sys.argv[1],strict=False) else 1)' "$1" "$2" 2>/dev/null
}
protected_port() {
    hy_installed && [[ "$1" == "$(hy_port)" ]] && return 0
    ovpn_installed && [[ "$1" == "$(ovpn_port udp)" || "$1" == "$(ovpn_port tcp)" ]] && return 0
    ovpn_bridge_on && [[ "$1" == "$(ovpn_bridge_get TLS_PORT)" || "$1" == "$(ovpn_bridge_get HTTP_PORT)" ]] && return 0
    [[ "$1" == 22 || "$1" == 80 || "$1" == 443 ]] && return 0
    grep -qx -- "$1" <<<"$(ssh_ports)" && return 0
    return 1
}

fw_open() {
    local p pr
    ui_page "FIREWALL › OPEN PORT"
    ui_in "Port" p; valid_port "$p" || { err "Invalid port."; pause; return; }
    ui_in "Protocol tcp/udp/both [tcp]" pr; pr="${pr:-tcp}"
    case "$pr" in
        tcp|udp) ufw allow "$p/$pr" 2>&1 | ui_block "RESULT" ;;
        both) ufw allow "$p" 2>&1 | ui_block "RESULT" ;;
        *) err "Invalid protocol." ;;
    esac
    pause
}

fw_close() {
    local p conf
    ui_page "FIREWALL › CLOSE PORT"
    ui_in "Port" p; valid_port "$p" || { err "Invalid port."; pause; return; }
    if protected_port "$p"; then
        warn "Port $p is in use by SSH / web / VPN: closing it can lock you out."
        ui_in "Type $p to confirm" conf; [[ "$conf" == "$p" ]] || { warn "Cancelled."; pause; return; }
    fi
    confirm "Remove allow rules for port $p?" || { pause; return; }
    { ufw --force delete allow "$p/tcp"; ufw --force delete allow "$p/udp"; ufw --force delete allow "$p"; } 2>&1 | ui_block "RESULT"
    pause
}

fw_ip() {   # allow|deny
    local ip p
    ui_page "FIREWALL › ${1^^} IP"
    ui_in "IP or CIDR" ip; valid_ip "$ip" || { err "Invalid IP."; pause; return; }
    ui_in "Port [all]" p
    [[ -z "$p" ]] || valid_port "$p" || { err "Invalid port."; pause; return; }
    if [[ "$1" == "deny" && -n "${SSH_CLIENT:-}" ]] && ip_covers "$ip" "${SSH_CLIENT%% *}"; then err "That is your own current IP - refused."; pause; return; fi
    if [[ -n "$p" ]]; then ufw "$1" from "$ip" to any port "$p"; else ufw "$1" from "$ip"; fi 2>&1 | ui_block "RESULT"
    pause
}

fw_delete() {
    local n
    ui_page "FIREWALL › DELETE RULE"
    ufw status numbered 2>&1 | ui_block "RULES"
    ui_in "Rule number" n; [[ "$n" =~ ^[0-9]+$ ]] || { err "Invalid number."; pause; return; }
    ufw status numbered | grep -E "^\[ *$n\]" | ui_block "SELECTED"
    local rule sp
    rule="$(ufw status numbered | grep -E "^\[ *$n\]")"
    for sp in $(ssh_ports); do
        if grep -qE "\][[:space:]]+($sp(/tcp)?|OpenSSH)[[:space:]].*ALLOW" <<<"$rule"; then
            warn "This rule keeps SSH (port $sp) open: deleting it can lock you out."
        fi
    done
    confirm "Delete rule $n?" && ufw --force delete "$n" 2>&1 | ui_block "RESULT"
    pause
}

fw_toggle() {
    local sp
    ui_page "FIREWALL › ENABLE / DISABLE"
    ufw status 2>&1 | head -1 | ui_block "FIREWALL"
    if ufw status | grep -q inactive; then
        sp="$(ssh_port_now)"
        confirm "Enable UFW (ports $sp, 80, 443 stay open)?" && { ufw_allow_ssh && ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null; ufw --force enable 2>&1 | ui_block "RESULT"; }
    else
        confirm "DISABLE the firewall (all ports become reachable)?" && ufw disable 2>&1 | ui_block "RESULT"
    fi
    pause
}


# --------------------------------- LOGS -------------------------------------
log_lines() { ask_num "Lines to show" 40 5 500 || return 1; LINES_N="$NUM"; }

logs_search() {
    local q src
    ui_page "LOGS › SEARCH"
    ui_in "Text" q; [[ -n "$q" ]] || { pause; return; }
    ui_opts "1:System" "2:SSH" "3:Xray" "4:Nginx error log"
    ui_select src
    [[ "$src" == menu ]] && return
    case "$src" in
        1) journalctl --no-pager -n 5000 -o short 2>/dev/null ;;
        2) journalctl -u ssh -u sshd --no-pager -n 5000 -o short 2>/dev/null ;;
        3) journalctl -u xray --no-pager -n 5000 -o short 2>/dev/null ;;
        4) cat /var/log/nginx/error.log 2>/dev/null ;;
        *) warn "Invalid option"; pause; return ;;
    esac | grep -iF -- "$q" | tail -40 | cut -c1-160 | ui_block "MATCHES"
    pause
}

logs_live() {
    local src l
    ui_menu_page "LOGS › LIVE (Ctrl+C to stop)"
    ui_opts "1:System" "2:SSH" "3:Xray" "4:Nginx"
    ui_select src
    [[ "$src" == menu ]] && return
    local -a cmd
    case "$src" in
        1) cmd=(journalctl -f -n 20 --no-pager) ;;
        2) cmd=(journalctl -f -n 20 --no-pager -u ssh -u sshd) ;;
        3) cmd=(journalctl -f -n 20 --no-pager -u xray) ;;
        4) cmd=(tail -q -n 20 -F /var/log/nginx/error.log /var/log/nginx/access.log) ;;
        *) warn "Invalid option"; pause; return ;;
    esac
    ui_title "LIVE LOG"
    trap '' INT
    ( trap - INT; "${cmd[@]}" | while IFS= read -r l; do ui_raw "$l"; done )
    trap - INT
    echo; ui_bot
    pause
}


# ------------------------------ SERVER TOOLS --------------------------------
SVC_LIST="xray nginx haproxy ssh eyad-ws-ssh eyadtech-limiter fail2ban"

tools_restart() {
    local c s
    ui_menu_page "Restart services"
    ui_opts "1:Xray" "2:Nginx" "3:SSH" "4:SSH-WS bridge" "5:All EYAD services"
    ui_select c
    case "$c" in
        1) s="xray" ;; 2) s="nginx" ;; 3) s="ssh" ;; 4) s="eyad-ws-ssh" ;;
        5) s="xray nginx haproxy eyad-ws-ssh eyad-udpgw eyad-hysteria eyadtech-limiter eyad-tgbot" ;;
        menu) return ;;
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
    ui_page "SECURITY › UPDATE PACKAGES"
    info "apt update..."; apt-get update -y >>"$LOG_FILE" 2>&1
    ui_title "PACKAGES"; ui_kv "Upgradable" "$(apt list --upgradable 2>/dev/null | grep -vc '^Listing')"; ui_bot
    confirm "Run apt upgrade now?" || { pause; return; }
    DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get upgrade -y -o Dpkg::Options::="--force-confold" 2>&1 | tail -5 | ui_block "RESULT"
    [[ -f /var/run/reboot-required ]] && warn "Reboot recommended."
    pause
}

tools_health() {
    local s bad=0 d m
    ui_page "HEALTH › SERVER"
    ui_title "HEALTH CHECK"
    for s in $SVC_LIST; do
        if systemctl is-active --quiet "$s" 2>/dev/null; then ui_check ok "service $s"; else ui_check fail "service $s"; bad=$((bad+1)); fi
    done
    if xray run -test -c "$XRAY_CONF" >/dev/null 2>&1; then ui_check ok "xray config"; else ui_check fail "xray config"; bad=$((bad+1)); fi
    if nginx -t >/dev/null 2>&1; then ui_check ok "nginx config"; else ui_check fail "nginx config"; bad=$((bad+1)); fi
    for s in 22 80 443; do
        if ss -Htln "( sport = :$s )" | grep -q .; then ui_check ok "port $s"; else ui_check fail "port $s not listening"; bad=$((bad+1)); fi
    done
    d="$(df / | awk 'NR==2{gsub("%","",$5); print $5}')"; m="$(free | awk '/^Mem:/{printf "%.0f", $3*100/$2}')"
    if (( d > 90 )); then ui_check warn "disk ${d}%"; bad=$((bad+1)); else ui_check ok "disk ${d}%"; fi
    if (( m > 90 )); then ui_check warn "RAM ${m}%"; bad=$((bad+1)); else ui_check ok "RAM ${m}%"; fi
    if has_tls; then ui_check ok "SSL certificate"; else ui_check skip "no SSL certificate"; fi
    ui_sec "RESULT"
    if (( bad == 0 )); then ui_check ok "all checks passed"; else ui_check fail "$bad problem(s)"; fi
    ui_bot
    pause
}

tools_ports() {
    local p hit
    ui_page "HEALTH › CHECK PORT"
    ui_in "Port" p; valid_port "$p" || { err "Invalid port."; pause; return; }
    hit="$(ss -tulpn 2>/dev/null | grep -E ":$p\b" | awk '{print $1, $5, $7}')"
    ui_title "PORT $p"
    if [[ -n "$hit" ]]; then while IFS= read -r l; do ui_raw "$l"; done <<<"$hit"; else ui_row "${D}nothing listens${N}"; fi
    ui_kv "Firewall" "$(ufw status 2>/dev/null | grep -E "^$p(/| )" | head -2 | tr -s ' \n' ' ' | grep . || echo 'no rule')"
    if timeout 3 bash -c "</dev/tcp/127.0.0.1/$p" 2>/dev/null; then ui_check ok "local connect"; else ui_check fail "local connect"; fi
    ui_bot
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
    local d out
    ui_page "HEALTH › CHECK SSL"
    d="$(get_domain)"; [[ -z "$d" ]] && { err "No main domain set."; pause; return; }
    out="$(echo | timeout 8 openssl s_client -servername "$d" -connect "${d}:443" 2>/dev/null | openssl x509 -noout -subject -issuer -dates 2>/dev/null)"
    if [[ -n "$out" ]]; then ui_block "CERTIFICATE · $d" <<<"$out"; else err "TLS handshake failed."; fi
    pause
}

tools_clean() {
    local before
    ui_page "CLEAN TEMPORARY FILES"
    before="$(df -h / | awk 'NR==2{print $3}')"
    ui_title "SCOPE"; ui_kv "Packages" "apt cache, unused"; ui_kv "Journal" "older than 7 days"; ui_kv "/tmp" "older than 7 days"; ui_kv "Old logs" "older than 14 days"; ui_bot
    confirm "Proceed?" || { pause; return; }
    apt-get clean >/dev/null 2>&1; apt-get autoremove -y >/dev/null 2>&1
    journalctl --vacuum-time=7d >/dev/null 2>&1
    find /tmp -xdev -type f -mtime +7 -delete 2>/dev/null
    find /var/log -type f \( -name '*.gz' -o -name '*.[0-9]' \) -mtime +14 -delete 2>/dev/null
    ui_title "DISK"; ui_kv "Before" "$before"; ui_kv "After" "$(df -h / | awk 'NR==2{print $3}')"; ui_bot
    ok "Cleaned."
    pause
}

tools_services() {
    local s a
    ui_page "SYSTEM SERVICES"
    ui_title "SERVICES"
    for s in $SVC_LIST ufw cron; do ui_kv "$s" "$(systemctl is-active "$s" 2>/dev/null)"; done
    ui_bot
    ui_in "Service name [back]" s; [[ -z "$s" || "$s" == 0 || "$s" == menu ]] && return
    [[ "$s" =~ ^[A-Za-z0-9@._-]+$ ]] || { err "Invalid name."; pause; return; }
    systemctl cat "$s" >/dev/null 2>&1 || { err "Unknown service."; pause; return; }
    ui_opts "1:Start" "2:Stop" "3:Restart" "4:Enable" "5:Disable" "6:Status"
    ui_select a
    case "$a" in
        1) systemctl start "$s" && ok "started" ;;
        2) confirm "Stop $s?" && systemctl stop "$s" && ok "stopped" ;;
        3) systemctl restart "$s" && ok "restarted" ;;
        4) systemctl enable "$s" >/dev/null 2>&1 && ok "enabled" ;;
        5) confirm "Disable $s?" && systemctl disable "$s" >/dev/null 2>&1 && ok "disabled" ;;
        6) systemctl status "$s" --no-pager -n 8 2>&1 | cut -c1-150 | ui_block "$s" ;;
        menu) return ;;
        *) warn "Invalid option" ;;
    esac
    pause
}

tools_report() {
    local f s
    ui_page "SERVER REPORT"
    load_server_info
    mkdir -p /root/eyad-reports; f="/root/eyad-reports/report-$(date +%F-%H%M).txt"
    {
        echo "EYAD TECH - server report - $(date)"
        echo "OS       : $(lsb_release -ds 2>/dev/null) / kernel $(uname -r)"
        echo "IP       : $(get_ip)   ISP: $SERVER_ISP   City: $SERVER_CITY"
        echo "Domain   : $(get_domain)   (extra: $(tr '\n' ' ' < "$APP_DIR/domains" 2>/dev/null))"
        echo "Uptime   : $(uptime -p)   Load: $(cut -d' ' -f1-3 /proc/loadavg)"
        echo "RAM      : $(free -m | awk '/^Mem:/{print $3"/"$2" MB"}')   Disk: $(df -h / | awk 'NR==2{print $3"/"$2" ("$5")"}')"
        echo; echo "Accounts : SSH=$(count_ssh) VMESS=$(count_xray vmess-ws) VLESS=$(count_xray vless-ws) TROJAN=$(count_xray trojan-ws) SS=$(count_xray ss-ws)"
        echo; echo "Services :"; for s in $SVC_LIST ufw; do printf "  %-16s %s\n" "$s" "$(systemctl is-active "$s" 2>/dev/null)"; done
        echo; echo "Listening ports:"; ss -tulpn 2>/dev/null | awk 'NR>1{print "  "$1, $5}'
        echo; echo "Firewall:"; ufw status 2>/dev/null | sed 's/^/  /'
        echo; echo "Certificates:"; [[ -s "$SSL_FULLCHAIN" ]] && echo "  $(get_domain) [$(ssl_mode)]: $(openssl x509 -enddate -noout -in "$SSL_FULLCHAIN")"
        echo; echo "Failed login attempts (top 5 IPs):"; fail_ips | head -5 | awk '{print "  "$1" "$2}'
    } > "$f"
    chmod 600 "$f"
    ui_title "REPORT"; ui_kv "File" "$f"; ui_bot
    confirm "Show it now?" && ui_block "REPORT" < "$f"
    pause
}


# ============================================================================
#  SERVER MESSAGE  /  EYAD TECH MENU  /  COMPONENT SETUP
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



msg_set_user() {
    local u
    ui_page "Per-account SSH message"
    ssh_list_inline
    ui_in "Number or username" u; ui_pick_user u
    [[ -n "$u" ]] && info "Selected: $u"
    if ! { valid_name "$u" && ssh_is_managed "$u"; }; then err "User not found or protected."; pause; return; fi
    ui_opts "1:Set / edit message" "2:Remove message" "3:Turn on" "4:Turn off"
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
        menu) return ;;
            *) warn "Invalid option" ;;
    esac
    pause
}




msg_test() {
    local sp out u="eyad-msg-test"
    ui_page "SERVER MESSAGE › TEST"
    command -v ssh >/dev/null 2>&1 || { err "ssh client not installed."; pause; return; }
    sp="$(ssh_port_now)"
    out="$(ssh -o PreferredAuthentications=none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
               -o ConnectTimeout=6 -p "$sp" "${u}@127.0.0.1" true 2>&1 | grep -v -E '^Warning: Permanently|Permission denied|^$' )"
    if [[ -n "$out" ]]; then ui_block "RECEIVED BANNER" <<<"$out"; else warn "No banner received."; fi
    pause
}

msg_proto_note() {
    local p c
    ui_menu_page "SERVER MESSAGE › PROTOCOL NOTES"
    ui_opts "1:VMess" "2:VLESS" "3:Trojan" "4:Shadowsocks"
    ui_select p
    case "$p" in 1) p=vmess ;; 2) p=vless ;; 3) p=trojan ;; 4) p=ss ;; menu) return ;; *) warn "Invalid option"; pause; return ;; esac
    ui_opts "1:Set / edit" "2:Delete"
    ui_select c
    case "$c" in
        1) read_multiline
           [[ -z "${REPLY_TEXT//[[:space:]]/}" ]] && { warn "Empty."; pause; return; }
           printf '%s' "$REPLY_TEXT" > "$MSG_DIR/proto_${p}.txt"; chmod 644 "$MSG_DIR/proto_${p}.txt"; ok "Saved." ;;
        2) rm -f "$MSG_DIR/proto_${p}.txt"; ok "Deleted." ;;
        *) return ;;
    esac
    pause
}


# ------------------------------ EYAD TECH MENU ------------------------------

# background pieces (used by the installer and the updater)
setup_v2_components() {
    mkdir -p "$MSG_DIR" "$EXPORT_DIR" "$BACKUP_DIR"
    chmod 700 "$EXPORT_DIR" "$BACKUP_DIR"
    touch "$DB_FILE"
    xray_db_sync
    xray_enable_stats || true
    setup_ssh_limiter || true
    msg_apply_banner || true
    return 0
}


# ============================================================================
#  UI COMPONENTS  -  one visual system for every page
#    ui_page "TITLE"            banner + status line + framed title
#    ui_opts "1:Label" ...   framed option list (2 columns / 1 on narrow terminals)
#    ui_select VAR / ui_in "Label" VAR   styled prompts
#    ui_top / ui_sep / ui_bot / ui_row   frame pieces
#    ok / err / warn / info              SUCCESS green, ERROR red, WARNING bold white, INFO blue
#    confirm "Question?" / pause
# ============================================================================
_ui_size() { UI_W=""; UI_W="$(ui_cols)"; }
_ui_emit() {   # box row; the right border is placed by column and skipped if text would reach it
    local w=${UI_W:-$(ui_cols)}
    if (( ! UI_OPEN )); then printf '%s  %s\033[0m\n' "$M" "$1"; return; fi
    _ui_strip "$1"
    printf '%s%b│%b  %s\033[0m' "$M" "$BD" "$N" "$1"
    if (( ${#_UI_PLAIN} <= w - 4 )); then printf '\033[%dG%b│%b' $(( ${#M} + w )) "$BD" "$N"; fi
    printf '\n'
}
_ui_line_h() {   # <left> <right>
    local l="$1" r="$2"
    case "$l" in "┌") l="╭"; r="╮" ;; "└") l="╰"; r="╯" ;; esac
    printf '%s%b%s%s%s%b\n' "$M" "$BD" "$l" "$(_ui_dash $(( ${UI_W:-$(ui_cols)} - 2 )))" "$r" "$N"
}
_ui_box() {   # <title> [tab colour] : new box, or a divider while a menu page holds it open
    local w=${UI_W:-$(ui_cols)} t="$1" col="${2:-$TAB_BLUE}" l="╭" r="╮"
    t="${t:0:w-7}"
    if (( UI_OPEN && UI_HOLD )); then l="├"; r="┤"; else ui_bot; fi
    printf '%s%b%s─%b%b %s %b%b%s%s%b\n' "$M" "$BD" "$l" "$N" "$col" "$t" "$N" "$BD" "$(_ui_dash $(( w - 5 - ${#t} )))" "$r" "$N"
    UI_OPEN=1
}
ui_blank() { _ui_emit ""; }
ui_raw() {   # ui_raw <literal text> [colour]   command output: never interpreted, hard wrapped
    local t="$1" c room=$(( ${UI_W:-$(ui_cols)} - 6 ))
    _ui_strip "$t"; t="${_UI_PLAIN//$'\t'/ }"; t="${t//[[:cntrl:]]/}"
    printf -v c '%b' "${2:-$C_VAL}"
    while :; do
        _ui_emit "${c}${t:0:room}"; t="${t:room}"
        [[ -n "$t" ]] || break
    done
}
ui_block() {   # <command> | ui_block "TITLE"
    local l n=0
    ui_title "$1"
    while IFS= read -r l || [[ -n "$l" ]]; do ui_raw "$l"; n=$(( n + 1 )); done
    (( n )) || ui_row "${D}none${N}"
    ui_bot
}
COPY_L=(); COPY_V=()   # lines of the current card, for copy_menu
ui_copyline() { echo; ui_head "$1"; ui_val "${3:-$C_VAL}" "$2"; [[ -n "$2" ]] && { COPY_L+=("$1"); COPY_V+=("$2"); }; }   # unbordered, copy-ready
copy_clip() { printf '\033]52;c;%s\a' "$(printf '%s' "$1" | base64 | tr -d '\n')"; }   # OSC 52: the terminal app sets the clipboard
copy_menu() {   # type a number to copy that line; Enter leaves
    ui_bot >&2
    local n i all
    [[ -t 0 && -t 1 ]] && (( ${#COPY_V[@]} )) || return 0
    echo
    for i in "${!COPY_L[@]}"; do printf '%s%b%2d.%b %bCopy %s%b\n' "$M" "$C_NUM" "$(( i + 1 ))" "$N" "$C_ITEM" "${COPY_L[i]}" "$N"; done
    printf '%s%b a.%b %bCopy all%b\n' "$M" "$C_NUM" "$N" "$C_ITEM" "$N"
    while read -rp "$(printf '%b' "${M}${ACCENT}❯❯${N} ")" n; do
        case "$n" in
            "") break ;;
            a|A) all="$(for i in "${!COPY_L[@]}"; do printf '%s\n%s\n\n' "${COPY_L[i]}" "${COPY_V[i]}"; done)"
                 copy_clip "$all"; ok "Copied all." ;;
            *) if [[ "$n" =~ ^[1-9][0-9]?$ ]] && (( n <= ${#COPY_V[@]} )); then
                   copy_clip "${COPY_V[n-1]}"; ok "Copied: ${COPY_L[n-1]}"
               else warn "Invalid number."; fi ;;
        esac
    done
    return 0
}
ui_tend() { (( UI_TN )) || ui_row "${D}none${N}"; ui_bot; }
_ui_grid() {   # _ui_grid <columns> <cell>...   equal-width cells inside the box
    local ncol="$1" room=$(( ${UI_W:-$(ui_cols)} - 6 )) cw cell s line="" i=0 pad
    shift; cw=$(( room / ncol ))
    for cell in "$@"; do
        printf -v s '%b' "$cell"; _ui_strip "$s"; pad=$(( cw - ${#_UI_PLAIN} )); (( pad < 0 )) && pad=0
        line+="$s$(printf '%*s' "$pad" '')"; i=$(( i + 1 ))
        if (( i % ncol == 0 )); then _ui_emit "$line"; line=""; fi
    done
    [[ -n "$line" ]] && _ui_emit "$line"
    return 0
}
ui_domain() {   # DOMAIN row with its TLS badge, never wrapped mid-badge
    local dom="$1" lab="${2:-DOMAIN}" state col room=$(( ${UI_W:-$(ui_cols)} - 6 ))
    printf -v state '%b' "$(tls_badge)"; _ui_strip "$state"
    read -r state <<< "$_UI_PLAIN"
    col="$TAB_RED"; [[ "$state" == "TLS OK" || "$state" == "ORIGIN TLS" ]] && col="$TAB_BLUE"
    if (( 16 + ${#dom} + ${#state} <= room )); then
        _ui_line "${C_LABEL}$(_ui_pad "$lab" "${UI_KV_W:-10}")${N} ${C_EMPTY}›${N} ${W}${dom}${N} ${col} ${state} ${N}"
    else
        ui_kv "$lab" "$dom"; _ui_emit "$(printf '             %b %s %b' "$col" "$state" "$N")"
    fi
}
ui_check() {   # ui_check ok|fail|warn|skip "text"
    case "$1" in
        ok)   ui_row "${G}●${N} $2" ;;
        fail) ui_row "${R}✖ $2${N}" ;;
        warn) ui_row "${Y}▲${N} $2" ;;
        *)    ui_row "${D}○ $2${N}" ;;
    esac
}
ui_secret() {  # ui_secret "Label" VAR
    ui_bot >&2
    read -rsp "$(printf '%b' "${M}${C}›${N} $1 ${ACCENT}❯❯${N} ")" "$2"; echo
}
account_summary() {   # <user> <Password|Secret> <value> <expires> <devices> <data cap>
    ui_title "ACCOUNT SUMMARY"
    ui_kv "Username" "$1"
    ui_kv "$2" "$3"
    ui_kv "Expires" "$4"
    ui_kv "Devices" "$5"
    ui_kv "Data Cap" "$6"
    ui_bot
}
ssh_copy_lines() {   # <user> <password>
    local u="$1" p="$2" h; h="$(get_host)"
    ui_copyline "SSH WS · 80" "${h}:80@${u}:${p}"
    tls_up && ui_copyline "SSL · 443" "${h}:443@${u}:${p}"
    udp_available && ui_copyline "UDP" "${h}:1-65535@${u}:${p}"
    if sdns_available; then
        ui_copyline "SlowDNS NS" "$(sdns_ns)"
        ui_copyline "SlowDNS KEY" "$(sdns_pub)"
    fi
    hy_installed && ui_copyline "HYSTERIA (shared)" "$(hy_uri)"
    print_eyad_uri ssh "$u" "$p"
}
log_box() {   # log_box "TITLE" <command...>
    local title="$1"; shift
    log_lines || return 0
    "$@" 2>/dev/null | tail -n "$LINES_N" | cut -c1-150 | ui_block "$title"
}
ok()   { (( UI_OPEN )) && { ui_row "${G}✔ SUCCESS${N} $*"; return; }; _ui_wrap "${G}✔${N} " "  " $(( $(ui_cols) - 4 )) "${G}SUCCESS${N} $*"; }
err()  { (( UI_OPEN )) && { ui_row "${R}✖ ERROR${N} $*"; return; }; _ui_wrap "${R}✖${N} " "  " $(( $(ui_cols) - 4 )) "${R}ERROR${N} $*"; }
warn() { (( UI_OPEN )) && { ui_row "${Y}▲ WARNING${N} $*"; return; }; _ui_wrap "${Y}▲${N} " "  " $(( $(ui_cols) - 4 )) "${Y}WARNING${N} $*"; }
info() { (( UI_OPEN )) && { ui_row "${B}●${N} ${D}$*${N}"; return; }; _ui_wrap "${C}●${N} " "  " $(( $(ui_cols) - 4 )) "${D}$*${N}"; }

_ui_strip() {   # -> _UI_PLAIN  (text without colour sequences)
    local s="$1"
    while [[ $s =~ $_UI_RE ]]; do s="${s//"${BASH_REMATCH[0]}"/}"; done
    _UI_PLAIN="$s"
}
_ui_pad() { local n=$(( $2 - ${#1} )); (( n < 0 )) && n=0; printf '%s%*s' "$1" "$n" ''; }   # character-aware padding
_ui_wrap() {   # <first prefix> <next prefix> <width> <text>   word wrap; words are never cut
    local first="$1" next="$2" room="$3" s word rest line="" len=0 wl carry="" start=""
    printf -v s '%b' "$4"
    _ui_strip "$s"
    if (( ${#_UI_PLAIN} <= room )); then printf '%s%b%s\033[0m\n' "$M" "$first" "$s"; return; fi
    local -a words=()
    read -ra words <<< "$s"
    for word in "${words[@]}"; do
        _ui_strip "$word"; wl=${#_UI_PLAIN}
        if (( len > 0 && len + 1 + wl > room )); then
            printf '%s%b%s%s\033[0m\n' "$M" "$first" "$start" "$line"
            first="$next"; start="$carry"; line=""; len=0
        fi
        if (( len > 0 )); then line+=" $word"; len=$(( len + 1 + wl )); else line="$word"; len=$wl; fi
        rest="$word"
        while [[ $rest =~ $_UI_RE ]]; do
            if [[ "${BASH_REMATCH[0]}" == $'\033[0m' ]]; then carry=""; else carry+="${BASH_REMATCH[0]}"; fi
            rest="${rest#*"${BASH_REMATCH[0]}"}"
        done
    done
    printf '%s%b%s%s\033[0m\n' "$M" "$first" "$start" "$line"
}
ui_note()  { (( UI_OPEN )) && { ui_row "${D}$*${N}"; return; }; _ui_wrap "" "" $(( $(ui_cols) - 2 )) "${D}$*${N}"; }
ui_title() { (( UI_HOLD )) || echo; _ui_box "$*"; }
ui_sec()   { ui_sep; ui_row "${C}$*${N}"; }
ui_head()  { ui_bot; printf '%s%b▌%b %b%s%b\n' "$M" "$C" "$N" "$C_LABEL" "$1" "$N"; }
ui_pill() {   # ui_pill <state>
    local s="${1,,}" col="$BG_OFF"
    case "$s" in
        active|verified|running) col="$BG_OK" ;;
        expired|stopped)         col="$BG_BAD" ;;
        locked|suspended|over-limit|limit|quota) col="$BG_WARN" ;;
    esac
    if [[ "$col" == "$BG_OK" ]]; then printf '%b●%b %s' "$G" "$N" "${s^^}"
    else printf '%b %s %b' "$col" "${s^^}" "$N"; fi
}
ui_thead() {   # <#> <name heading> <right heading>   close with ui_tend
    UI_PICK=()   # list number -> username
    local room=$(( ${UI_W:-$(ui_cols)} - 6 )) left pad
    left="$(_ui_pad "$1" 4)$2"; pad=$(( room - ${#left} - ${#3} )); (( pad < 1 )) && pad=1
    ui_top; ui_row "${D}${left}$(printf '%*s' "$pad" '')$3${N}"; ui_sep
    UI_TN=0
}
ui_trow() {    # <number> <name> <state or empty> <detail>
    [[ "$1" =~ ^[0-9]+$ ]] && UI_PICK[$1]="$2"
    local room=$(( ${UI_W:-$(ui_cols)} - 6 )) left pad l
    (( UI_TN > 0 )) && ui_blank
    UI_TN=$(( UI_TN + 1 ))
    left="$(_ui_pad "$1" 4)$2"
    if [[ -z "$3" ]]; then ui_row "${C_NUM}$(_ui_pad "$1" 4)${N}${C_ITEM}${2//\\/\\\\}${N}"
    else
        pad=$(( room - ${#left} - ${#3} - 2 ))
        if (( pad >= 1 )); then
            _ui_line "${C_NUM}$(_ui_pad "$1" 4)${N}${C_ITEM}${2//\\/\\\\}${N}$(printf '%*s' "$pad" '')$(ui_pill "$3")"
        else
            ui_row "${C_NUM}$(_ui_pad "$1" 4)${N}${C_ITEM}${2//\\/\\\\}${N}"; ui_row "    $(ui_pill "$3")"
        fi
    fi
    [[ -n "$4" ]] || return 0
    while IFS= read -r l; do _ui_emit "    $l"; done < <(printf -v l '%b' "${D}${4//\\/\\\\}${N}"; _ui_fold $(( room - 4 )) "$l")
}
ui_progress() {   # <done> <total>
    local d="$1" t="$2" w pct f i on="" off=""
    (( t > 0 )) || t=1
    (( d > t )) && d=$t
    (( d < 0 )) && d=0
    w=$(( $(ui_cols) - 11 )); (( w > 50 )) && w=50
    pct=$(( d * 100 / t )); f=$(( d * w / t ))
    for (( i = 0; i < w; i++ )); do if (( i < f )); then on+="█"; else off+="░"; fi; done
    printf '%b[%b%s%b%s%b]%b %3d%%' "$BD" "$C" "$on" "$BD" "$off" "$BD" "$N" "$pct"
}
ui_phase() { ui_bot; echo; printf '%s%b %s %b\n' "$M" "$BGC" "$1" "$N"; }
tls_badge() {
    if [[ -z "$(get_domain)" ]] || ! has_tls; then printf '%b NO TLS %b' "$BG_BAD" "$N"
    elif fallback_active; then printf '%b TLS FALLBACK %b' "$BG_AMBER" "$N"
    elif ! tls_up; then printf '%b TLS DOWN %b' "$BG_BAD" "$N"
    elif ! openssl x509 -checkend 0 -noout -in "$SSL_FULLCHAIN" >/dev/null 2>&1; then printf '%b TLS EXPIRED %b' "$BG_BAD" "$N"
    elif origin_active; then printf '%b ORIGIN TLS %b' "$BG_OK" "$N"
    else printf '%b TLS OK %b' "$BG_OK" "$N"; fi
}

ui_welcome() {   # first-boot screen
    local os
    os="$(. /etc/os-release 2>/dev/null; echo "$PRETTY_NAME")"
    _ui_size; clear
    ui_banner
    ui_title "SETUP"
    ui_kv "OS" "${os:-unknown}"
    ui_kv "Kernel" "$(uname -r)"
    ui_kv "Arch" "$(uname -m)"
    ui_bot
    UI_FOOT="x:Exit" ui_opts "1:Fresh installation" "2:Migrate & restore backup" "3:Migrate from another VPN script & install EYAD TECH"
}
install_summary() {
    echo
    if udpc_installed; then ui_copyline "UDP CUSTOM" "${INSTALL_DOMAIN}:1-65535@user:pass"; fi
    if sdns_installed; then
        echo; sdns_records_box "$(sdns_ns)" "$(sdns_nshost)"
        ui_copyline "SLOWDNS PUBLIC KEY" "$(sdns_pub)"
    fi
    if hy_installed; then
        echo; ui_title "HYSTERIA v1"; ui_kv "UDP port" "$(hy_port)"; ui_kv "Obfs" "$(hy_obfs)"; ui_bot
    fi
    if reality_up; then
        echo; ui_title "VLESS REALITY"; ui_kv "SNI" "$(reality_get REALITY_SNI)"; ui_kv "ShortId" "$(reality_get REALITY_SHORT_ID)"; ui_bot
        ui_copyline "REALITY PUBLIC KEY" "$(reality_get REALITY_PUBLIC_KEY)"
    fi
    if ovpn_installed; then
        echo; ui_title "OPENVPN XOR"; ui_kv "Ports" "$(ovpn_port udp)/udp · $(ovpn_port tcp)/tcp"; ui_bot
        ui_copyline "UDP FILE" "$(ovpn_client_file udp)"
        ui_copyline "TCP FILE" "$(ovpn_client_file tcp)"
    fi
}
ui_cols() {
    if [[ -n "$UI_W" ]]; then echo "$UI_W"; return; fi
    local c=""
    { c="$(stty size </dev/tty)"; c="${c##* }"; } 2>/dev/null     # real terminal width, even inside $( )
    [[ "$c" =~ ^[0-9]+$ ]] && (( c > 0 )) || c="${COLUMNS:-}"
    [[ "$c" =~ ^[0-9]+$ ]] && (( c > 0 )) || c="$(tput cols 2>/dev/null)"
    [[ "$c" =~ ^[0-9]+$ ]] || c=60
    c=$(( c - ${#M} ))
    (( c > 82 )) && c=82
    (( c < 36 )) && c=36
    echo "$c"
}
_ui_dash() { local n="$1" s; (( n < 1 )) && return; printf -v s '%*s' "$n" ''; printf '%s' "${s// /─}"; }
ui_hr()   { _ui_dash $(( $(ui_cols) - 4 )); }
ui_rule() { printf "%s%b%s%b\n" "$M" "$BD" "$(ui_hr)" "$N"; }
ui_top()  { ui_bot; echo; _ui_line_h "┌" "┐"; UI_OPEN=1; }
ui_sep()  { if (( UI_OPEN )); then _ui_line_h "├" "┤"; fi; }
ui_bot()  { if (( UI_OPEN && ! UI_HOLD )); then _ui_line_h "└" "┘"; UI_OPEN=0; fi; }
visible_len() {   # visible_len <text with colour codes>  -> printed width with ANSI sequences removed
    _ui_strip "$1"; echo "${#_UI_PLAIN}"
}
ui_pill_rgb() {   # one brand colour for every section (r;g;b)
    echo "215;0;95"
}
ui_pill_top() { _ui_band "$1"; }
ui_accent() {   # short red bar that closes a card
    local s; printf -v s '%*s' 10 ''; printf '%s%b%s%b\n' "$M" "$C" "${s// /━}" "$N"
}
_ui_line() {   # _ui_line <text with colour escapes>   wraps when too long
    local s l room=$(( ${UI_W:-$(ui_cols)} - 6 ))
    printf -v s '%b' "$1"
    _ui_strip "$s"
    if (( ${#_UI_PLAIN} <= room )); then _ui_emit "$s"; return; fi
    while IFS= read -r l; do _ui_emit "$l"; done < <(_ui_fold "$room" "${s//\\/\\\\}")
}
_ui_fold() {   # <width> <text>   word wrap to lines of at most <width>; only over-long words are split
    local room="$1" s word line="" len=0 wl carry="" start="" rest head
    printf -v s '%b' "$2"
    _ui_strip "$s"
    if (( ${#_UI_PLAIN} <= room )); then printf '%s\n' "$s"; return; fi
    local -a words=()
    read -ra words <<< "$s"
    for word in "${words[@]}"; do
        _ui_strip "$word"; wl=${#_UI_PLAIN}
        if (( len > 0 && len + 1 + wl > room )); then
            printf '%s%s\033[0m\n' "$start" "$line"; start="$carry"; line=""; len=0
        fi
        if (( wl > room )); then    # a path or key longer than the box (colours dropped for this word)
            head="$_UI_PLAIN"
            while (( ${#head} > room )); do printf '%s%s\033[0m\n' "$start" "${head:0:room}"; head="${head:room}"; done
            word="$head"; wl=${#head}
        fi
        if (( len > 0 )); then line+=" $word"; len=$(( len + 1 + wl )); else line="$word"; len=$wl; fi
        rest="$word"
        while [[ $rest =~ $_UI_RE ]]; do
            if [[ "${BASH_REMATCH[0]}" == $'\033[0m' ]]; then carry=""; else carry+="${BASH_REMATCH[0]}"; fi
            rest="${rest#*"${BASH_REMATCH[0]}"}"
        done
    done
    printf '%s%s\033[0m\n' "$start" "$line"
}
ui_row() { _ui_line "$*"; }

ui_gradient() {   # ui_gradient "plain text"  -> solid brand white
    printf '%b%s%b' "$W" "$1" "$N"
}

ui_banner() {
    _ui_size
    UI_HOLD=0; ui_bot; echo
    dash_header
}

ui_page() {   # ui_page "SECTION › PAGE" : breadcrumb header inside the frame
    local dom title="$1" crumb
    UI_OPEN=0; UI_HOLD=0; _ui_size; clear
    dom="$(get_domain)"; [[ -z "$dom" ]] && dom="not set"
    echo
    crumb="EYAD TECH"
    title="${title//  ›  / › }"
    [[ "$title" != "EYAD TECH" ]] && crumb+=" › ${title^^}"
    _ui_box "$crumb"; UI_HOLD=1
    ui_kv "IP" "$(get_ip)"
    ui_domain "$dom"
    if (( ! UI_MENU )); then UI_HOLD=0; ui_bot; fi
    UI_MENU=0
}
ui_menu_page() { UI_MENU=1; ui_page "$1"; }   # leaves the frame open for status + options

_ui_band() { _ui_box "$1" "${2:-$TAB_RED}"; }
_ui_menu() {   # "key:Label"... : two columns; a label too long for half takes its own row
    (( $# )) || return 0
    local room=$(( ${UI_W:-$(ui_cols)} - 4 )) cw it k l cell line="" half=0
    cw=$(( ${UI_W:-$(ui_cols)} / 2 - 2 ))
    (( ${UI_W:-$(ui_cols)} < 44 )) && cw=$(( cw + 1 ))
    (( ${UI_W:-$(ui_cols)} < 40 )) && cw=0    # very narrow screens: one column
    for it in "$@"; do
        k="${it%%:*}"; l="${it#*:}"
        printf -v cell '%b%2s %b▸%b %b%s%b' "$C_NUM" "$k" "$C_ACCENT" "$N" "$C_ITEM" "${l:0:room-5}" "$N"
        if (( ${#l} + 5 <= cw )); then
            if (( half )); then _ui_emit "${line}${cell}"; line=""; half=0
            else line="$cell$(printf '%*s' $(( cw - 5 - ${#l} )) '')"; half=1; fi
        else
            (( half )) && { _ui_emit "$line"; line=""; half=0; }
            _ui_emit "$cell"
        fi
    done
    (( half )) && _ui_emit "$line"
    return 0
}
ui_opts() {   # ui_opts "@SECTION" "1:Label" ...
    local item foot="${UI_FOOT:-0:Back}" k
    local -a group=()
    [[ "$1" == @* ]] || { _ui_box "OPTIONS"; UI_HOLD=1; }
    for item in "$@"; do
        if [[ "$item" == @* ]]; then
            _ui_menu "${group[@]}"; group=()
            _ui_box "${item#@}" "$TAB_RED"; UI_HOLD=1
        else
            group+=("$item")
        fi
    done
    _ui_menu "${group[@]}"
    _ui_emit ""
    printf -v k '%2s' "${foot%%:*}"
    _ui_emit "$(printf '%b%s ▸ %b%s' "$C_ACCENT" "$k" "$C_LABEL" "${foot#*:}")"
    UI_HOLD=0; ui_bot
}

ui_select() {   # "menu"/"0" = back, "exit"/"x" = shell (main menu only)
    UI_HOLD=0; ui_bot >&2
    read -rp "$(printf '%b' "\n${M}${ACCENT}❯❯${N} ")" "$1" || { echo; exit 0; }   # input closed
    local _v="${!1}"
    _v="${_v//[[:space:]]/}"
    [[ "$_v" =~ ^0[0-9]$ ]] && _v="${_v#0}"
    case "${_v,,}" in 0) [[ "${UI_KEEP_ZERO:-0}" == 1 ]] || _v="menu" ;; menu|exit|x) _v="${_v,,}" ;; esac
    printf -v "$1" '%s' "$_v"
}
ui_in() {     # ui_in "Label" VAR     (locals are prefixed so they never shadow VAR)
    ui_bot >&2
    local __ui_p="${M}${C}›${N} $1 ${ACCENT}❯❯${N} "
    _ui_strip "$(printf '%b' "$__ui_p")"
    if (( ${#_UI_PLAIN} + 12 > $(ui_cols) )); then
        _ui_wrap "${C}›${N} " "  " $(( $(ui_cols) - 4 )) "$1" >&2
        __ui_p="${M}${ACCENT}❯❯${N} "
    fi
    read -rp "$(printf '%b' "$__ui_p")" "$2"
}

confirm() {
    ui_bot >&2
    local a
    _ui_wrap "${Y}?${N} " "  " $(( $(ui_cols) - 4 )) "$1" >&2
    read -rp "$(printf '%b' "${M}  ${D}[y/N]${N} ${ACCENT}❯❯${N} ")" a
    [[ "${a,,}" == "y" || "${a,,}" == "yes" ]]
}
pause() { ui_bot; echo; read -rp "$(printf '%b' "${M}${D}↵ Press ENTER to continue${N} ")" _; }

ui_rowr() { ui_raw "$*"; }
ui_kv() {      # ui_kv <label> <value>
    local room=$(( ${UI_W:-$(ui_cols)} - 6 )) lw="${UI_KV_W:-10}"
    (( ${#1} > lw )) && lw=${#1}
    if (( lw + 3 + ${#2} <= room )); then
        _ui_line "${C_LABEL}$(_ui_pad "$1" "$lw")${N} ${C_EMPTY}›${N} ${C_VAL}${2//\\/\\\\}${N}"
    else
        _ui_line "${C_LABEL}$1${N} ${C_EMPTY}›${N}"
        if [[ "$2" == *" "* ]]; then _ui_line "${C_VAL}${2//\\/\\\\}${N}"; else ui_raw "$2" "$C_VAL"; fi
    fi
}
ui_val()  {   # copy-ready: no border, margin only
    local l
    while IFS= read -r l || [[ -n "$l" ]]; do printf '%s%b%s%b\n' "$M" "$1" "$l" "$N"; done <<< "$2"
}

# ============================================================================
#  HAProxy front on 443 / 8443
#     TLS + WebSocket (VLESS / VMess / Trojan / SS / SSH-WS)  and  SSH over SSL
#     certificates come from $SSL_DIR (acme.sh issues them, it never edits Nginx).
# ============================================================================
HAP_PEM="/etc/eyadtech/ssl/haproxy.pem"
OLD_HAP_PEM="/etc/haproxy/certs/eyad.pem"   # pre-unified location, imported once
HAP_CFG="/etc/haproxy/haproxy.cfg"


build_haproxy_pem() {
    ssl_migrate
    if fallback_active && [[ ! -s "$HAP_PEM" ]]; then ssl_selfsigned_pem "$(get_domain)" || return 1; fi
    [[ -s "$HAP_PEM" ]] && pem_perms
}

install_cert_hook() {   # the deploy helper; old Certbot hooks would write to retired paths
    rm -f /etc/letsencrypt/renewal-hooks/deploy/eyad-haproxy.sh /etc/letsencrypt/renewal-hooks/deploy/eyad-reload.sh
    ssl_write_deploy
}

ssl_write_deploy() {   # one helper for every install / renewal: validate, swap files, reload services
    mkdir -p "${SSL_DEPLOY%/*}" "$SSL_DIR/incoming" "${SSL_MODE_FILE%/*}" || return 1
    chmod 700 "$SSL_DIR" "$SSL_DIR/incoming"
    {
        echo '#!/bin/bash'
        echo '# generated by EYAD TECH: eyad-ssl-deploy <mode> [fullchain key]'
        printf 'D=%q\nMODE_FILE=%q\nAPP=%q\nRETRY=%q\n' "$SSL_DIR" "$SSL_MODE_FILE" "$APP_DIR" "/etc/cron.d/eyadtech-ssl-retry"
        cat <<'DEPLOY'
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
mode="$1"; crt="${2:-$D/incoming/fullchain.pem}"; key="${3:-$D/incoming/privkey.pem}"
umask 077
exec 9>"$D/.lock"; flock -w 60 9 || exit 1
a="$(openssl x509 -in "$crt" -noout -pubkey 2>/dev/null)"
b="$(openssl pkey -in "$key" -pubout 2>/dev/null)"
[[ -n "$a" && "$a" == "$b" ]] || { echo "eyad-ssl-deploy: certificate and key do not match"; exit 1; }
cat "$crt" > "$D/.fullchain.new" && cat "$key" > "$D/.privkey.new" &&
    { cat "$crt"; echo; cat "$key"; } | sed '/^$/d' > "$D/.haproxy.new" || exit 1
mv -f "$D/.fullchain.new" "$D/fullchain.pem" && mv -f "$D/.privkey.new" "$D/privkey.pem" &&
    mv -f "$D/.haproxy.new" "$D/haproxy.pem" || exit 1
mkdir -p "${MODE_FILE%/*}"; echo "$mode" > "$MODE_FILE"
touch "${MODE_FILE%/*}/backup.dirty"
[[ "$mode" == fallback ]] || rm -f "$APP/.fallback_cert" "$RETRY"
nginx -t >/dev/null 2>&1 && systemctl try-reload-or-restart nginx
haproxy -c -q -f /etc/haproxy/haproxy.cfg >/dev/null 2>&1 && systemctl try-reload-or-restart haproxy
grep -q '"certificateFile"' /usr/local/etc/xray/config.json 2>/dev/null && systemctl try-restart xray 2>/dev/null
systemctl try-restart eyad-hysteria 2>/dev/null
systemctl is-active --quiet stunnel4 && systemctl try-reload-or-restart stunnel4
systemctl is-active --quiet eyad-ovpn-ssl && systemctl try-reload-or-restart eyad-ovpn-ssl
exit 0
DEPLOY
    } > "$SSL_DEPLOY.new" && chmod 700 "$SSL_DEPLOY.new" && mv -f "$SSL_DEPLOY.new" "$SSL_DEPLOY"
}

cert_mode_of() {   # <certificate> : mode guessed from the issuer
    case "$(openssl x509 -noout -issuer -in "$1" 2>/dev/null)" in
        *"Let's Encrypt"*) echo letsencrypt ;;
        *ZeroSSL*)         echo zerossl ;;
        *CloudFlare*|*Cloudflare*) echo origin ;;
        *)                 echo fallback ;;
    esac
}

ssl_mode() {
    local m=""
    [[ -r "$SSL_MODE_FILE" ]] && read -r m < "$SSL_MODE_FILE"
    if [[ -z "$m" && -s "$SSL_FULLCHAIN" ]]; then m="$(cert_mode_of "$SSL_FULLCHAIN")"; fi   # restored server
    echo "$m"
}

ssl_trusted_valid() {   # <domain> [seconds] : a real CA certificate for this name is active
    case "$(ssl_mode)" in letsencrypt|zerossl) ;; *) return 1 ;; esac
    openssl x509 -checkend "${2:-0}" -noout -in "$SSL_FULLCHAIN" >/dev/null 2>&1 &&
        openssl x509 -noout -checkhost "$1" -in "$SSL_FULLCHAIN" 2>/dev/null | grep -q 'does match'
}

ssl_migrate() {   # import a certificate from the old locations, so upgrades keep TLS up
    [[ -s "$SSL_FULLCHAIN" && -s "$SSL_KEY" && -s "$HAP_PEM" ]] && return 0
    local d live src="" tmp mode
    d="$(get_domain)"; [[ -n "$d" ]] || return 0
    ssl_write_deploy || return 1
    live="/etc/letsencrypt/live/$d"
    if ! origin_active && openssl x509 -checkend 0 -noout -in "$live/fullchain.pem" >/dev/null 2>&1; then
        "$SSL_DEPLOY" letsencrypt "$live/fullchain.pem" "$live/privkey.pem"; return
    fi
    if origin_active && [[ -s "$APP_DIR/origin.pem" ]]; then src="$APP_DIR/origin.pem"
    elif [[ -s "$OLD_HAP_PEM" ]]; then src="$OLD_HAP_PEM"; fi
    [[ -n "$src" ]] || return 0
    tmp="$(mktemp -d)" || return 1
    sed -n '/BEGIN CERTIFICATE/,/END CERTIFICATE/p' "$src" > "$tmp/crt"
    openssl pkey -in "$src" -out "$tmp/key" 2>/dev/null
    mode="$(cert_mode_of "$tmp/crt")"; origin_active && mode=origin
    "$SSL_DEPLOY" "$mode" "$tmp/crt" "$tmp/key"
    [[ "$mode" == fallback ]] && ssl_retry_on
    rm -rf "$tmp"
}

# ------------------------------ acme.sh --------------------------------------
acme() {   # cron-safe acme.sh call with a hard time limit
    env -u SUDO_COMMAND -u SUDO_USER -u SUDO_UID -u SUDO_GID HOME=/root \
        timeout 240 "$ACME_HOME/acme.sh" --home "$ACME_HOME" "$@"
}

acme_install() {
    [[ -x "$ACME_HOME/acme.sh" ]] && return 0
    ensure_pkg cron crontab; ensure_pkg socat socat; ensure_pkg openssl openssl
    local tmp; tmp="$(mktemp -d)" || return 1
    if curl -fsSL --max-time 90 "https://github.com/acmesh-official/acme.sh/archive/refs/tags/${ACME_VERSION}.tar.gz" \
            | tar -xz -C "$tmp"; then
        ( cd "$tmp/acme.sh-$ACME_VERSION" && env -u SUDO_COMMAND -u SUDO_USER -u SUDO_UID -u SUDO_GID HOME=/root \
              ./acme.sh --install --home "$ACME_HOME" )
    fi
    rm -rf "$tmp"
    [[ -x "$ACME_HOME/acme.sh" ]]
}

acme_issue() {   # <server> <domain>...  : webroot first, standalone (port 80 freed) second
    local server="$1" d rc u; shift
    local -a dargs=() force=() stopped=()
    for d in "$@"; do dargs+=(-d "$d"); done
    [[ -n "${SSL_FORCE:-}" ]] && force=(--force)
    mkdir -p "$ACME_WEBROOT/.well-known/acme-challenge"
    acme --issue "${dargs[@]}" --server "$server" --keylength ec-384 --webroot "$ACME_WEBROOT" "${force[@]}"
    rc=$?
    (( rc == 0 || rc == 2 )) && return 0          # 2 = still valid, nothing to renew
    echo "Webroot failed ($server): retrying standalone"
    for u in nginx apache2; do
        systemctl is-active --quiet "$u" 2>/dev/null && { systemctl stop "$u"; stopped+=("$u"); }
    done
    acme --issue "${dargs[@]}" --server "$server" --keylength ec-384 --standalone \
        --pre-hook "systemctl stop nginx || true" --post-hook "systemctl start nginx || true" "${force[@]}"
    rc=$?
    for u in "${stopped[@]}"; do systemctl start "$u"; done
    (( rc == 0 || rc == 2 ))
}

acme_deploy() {   # <domain> : install to the managed directory; --reloadcmd is reused by every auto-renewal
    local d="$1" mode=letsencrypt old=""
    grep -q '^Le_API=.*zerossl' "$ACME_HOME/${d}_ecc/$d.conf" 2>/dev/null && mode=zerossl
    acme --install-cert -d "$d" --ecc \
        --key-file "$SSL_DIR/incoming/privkey.pem" --fullchain-file "$SSL_DIR/incoming/fullchain.pem" \
        --reloadcmd "$SSL_DEPLOY $mode" || return 1
    [[ -r "$SSL_DIR/acme_domain" ]] && read -r old < "$SSL_DIR/acme_domain"
    [[ -n "$old" && "$old" != "$d" ]] && acme --remove -d "$old" --ecc   # an old domain must not overwrite the new one
    echo "$d" > "$SSL_DIR/acme_domain"
    ssl_trusted_valid "$d"
}

acme_forget() {   # stop acme.sh from renewing over an Origin certificate
    local old=""
    [[ -r "$SSL_DIR/acme_domain" ]] && read -r old < "$SSL_DIR/acme_domain"
    [[ -n "$old" && -x "$ACME_HOME/acme.sh" ]] && acme --remove -d "$old" --ecc >/dev/null 2>&1
    rm -f "$SSL_DIR/acme_domain"
}

ssl_retire_origin() {   # drop the leftovers of a 15-year Origin certificate
    rm -f "$APP_DIR/.origin_cert" "$APP_DIR/origin.pem"
    [[ -s "$OLD_HAP_PEM" && "$(cert_mode_of "$OLD_HAP_PEM")" == origin ]] && rm -f "$OLD_HAP_PEM"
    return 0
}

install_ssl_with_fallback() {   # <domain> [extra domains...]  : Let's Encrypt -> ZeroSSL -> local ECDSA
    local d="$1" server prev
    save_on_change_backup
    ssl_write_deploy || return 1
    if acme_install; then
        for server in letsencrypt zerossl; do
            [[ "$server" == zerossl ]] && acme --register-account -m "admin@${d}" --server zerossl
            echo "SSL: trying $server for $*"
            if acme_issue "$server" "$@" && acme_deploy "$d"; then
                ssl_retry_off
                ssl_retire_origin     # only now: the public certificate is already in place
                pro_install_ssl_cron >/dev/null 2>&1
                systemctl disable --now certbot.timer >/dev/null 2>&1   # retired: acme.sh renews now
                return 0
            fi
        done
    else
        echo "acme.sh could not be installed"
    fi
    # never replace a certificate that still works with a self-signed one
    prev="$(get_domain)"
    if origin_active || [[ "$(ssl_mode)" == origin ]]; then
        echo "Both CAs failed: the existing Origin certificate stays untouched"; return 1
    fi
    if ssl_trusted_valid "$d" || { [[ -n "$prev" ]] && ssl_trusted_valid "$prev"; }; then
        echo "Both CAs failed: the current trusted certificate stays in place"; return 1
    fi
    echo "Both CAs failed: installing the emergency local certificate (retried hourly)"
    ssl_fallback_cert "$d"
}

write_haproxy_cfg() {   # -> $HAP_CFG.new
    save_on_change_backup
    local sp v6=0 p rsni=""
    sp="$(ssh_port_now)"
    [[ -e /proc/net/if_inet6 ]] && v6=1
    jq -e '.inbounds[] | select(.tag=="vless-reality")' "$XRAY_CONF" >/dev/null 2>&1 && rsni="$(reality_get REALITY_SNI)"
    valid_domain "$rsni" || rsni=""
    if [[ -f "$HAP_CFG" && ! -f "$HAP_CFG.orig" ]]; then cp -a "$HAP_CFG" "$HAP_CFG.orig"; fi
    {
        echo "# generated by EYAD TECH - do not edit by hand"
        echo "global"
        echo "    maxconn 40000"
        echo "    ssl-default-bind-options no-sslv3 no-tlsv10 no-tlsv11"
        echo "    user haproxy"
        echo "    group haproxy"
        echo "defaults"
        echo "    mode tcp"
        echo "    option tcpka"
        echo "    timeout connect 10s"
        echo "    timeout client 24h"
        echo "    timeout server 24h"
        echo "    timeout tunnel 24h"
        echo "    timeout client-fin 30s"
        echo "    timeout server-fin 30s"
        # front router: reads the SNI only, never decrypts
        echo "frontend ft_sni"
        for p in 443 $TLS_EXTRA_PORTS; do
            # an extra port owned by another program is skipped: it must never take 443 down
            [[ $p != 443 ]] && ss -Htlnp "( sport = :$p )" 2>/dev/null | grep -v '"haproxy"' | grep -q . && continue
            echo "    bind 0.0.0.0:$p"
            [[ $v6 -eq 1 ]] && echo "    bind :::$p v6only"
        done
        if shield_on; then    # loopback and Cloudflare edges carry many users: never counted
            echo "    stick-table type ipv6 size 100k expire 30s store conn_cur,conn_rate(10s)"
            echo "    acl eyad_trusted src 127.0.0.0/8 ::1 $CF_NET4 $CF_NET6"
            echo "    tcp-request connection track-sc0 src if !eyad_trusted"
            echo "    tcp-request connection reject if !eyad_trusted { sc0_conn_cur gt 300 }"
            echo "    tcp-request connection reject if !eyad_trusted { sc0_conn_rate gt 400 }"
        fi
        echo "    tcp-request inspect-delay 3s"
        echo "    tcp-request content accept if { req.ssl_hello_type 1 }"
        [[ -n "$rsni" ]] && echo "    use_backend bk_reality if { req.ssl_sni -i $rsni }"
        echo "    default_backend bk_tls"
        if [[ -n "$rsni" ]]; then
            echo "backend bk_reality"
            echo "    server xray 127.0.0.1:$PORT_REALITY send-proxy"
        fi
        echo "backend bk_tls"
        echo "    server local 127.0.0.1:$HAP_INNER_PORT send-proxy-v2"
        echo "frontend ft_tls"
        v2crt=""; if domain_is_dual && [[ -s "$V2_HAP_PEM" ]]; then v2crt=" crt $V2_HAP_PEM"; fi
        echo "    bind 127.0.0.1:$HAP_INNER_PORT ssl crt $HAP_PEM$v2crt accept-proxy"
        echo "    tcp-request inspect-delay 2s"
        echo "    tcp-request content accept if { req.payload(0,4) -m str SSH- }"
        echo "    tcp-request content accept if HTTP"
        echo "    use_backend bk_ssh if { req.payload(0,4) -m str SSH- }"
        echo "    use_backend bk_http if HTTP"
        echo "    default_backend bk_ssh"
        echo "backend bk_http"
        echo "    server nginx 127.0.0.1:8081 send-proxy"
        echo "backend bk_ssh"
        echo "    server ssh 127.0.0.1:$sp"
    } > "$HAP_CFG.new"
}


refresh_nginx() {
    ssl_migrate
    local names; names="$(domains_all | tr '\n' ' ')"
    write_nginx_conf "${names:-_}" || return 1
    haproxy_apply
}

ssl_fail_hint() {   # Let's Encrypt rate limit
    local retry
    grep -q 'too many certificates' "$LOG_FILE" 2>/dev/null || return 1
    retry="$(grep -oE 'retry after [0-9-]+ [0-9:]+ UTC' "$LOG_FILE" | tail -1 | sed 's/retry after //')"
    err "Let's Encrypt limit reached."
    ui_title "RATE LIMIT"
    ui_kv "Limit" "5 certificates / week / name"
    ui_kv "Retry" "${retry:-in a few days}"
    ui_bot
    return 0
}

issue_ssl() {   # issue_ssl <domain> [email]
    save_on_change_backup
    local d="$1" email="$2" prev
    prev="$(get_domain)"
    mkdir -p "$ACME_WEBROOT"
    ssl_migrate
    write_nginx_conf "$d" || return 1
    if ! ssl_trusted_valid "$d" 604800 && ! install_ssl_with_fallback "$d"; then
        [[ -n "$prev" ]] && { write_nginx_conf "$prev"; haproxy_apply; }
        return 1                 # a working trusted certificate stays in place
    fi
    set_domain_ssh "$d"
    haproxy_apply
}

reissue_all() {   # Nginx server_name + one certificate for main + extra domains
    save_on_change_backup
    local p d
    local -a names=()
    p="$(get_domain)"; [[ -z "$p" ]] && { err "Set the main domain first."; return 1; }
    names=("$p")
    for d in $(domains_all); do [[ "$d" == "$p" ]] || names+=("$d"); done
    mkdir -p "$ACME_WEBROOT"
    write_nginx_conf "${names[*]}" >>"$LOG_FILE" 2>&1 || return 1
    install_ssl_with_fallback "${names[@]}" >>"$LOG_FILE" 2>&1 || return 1
    haproxy_apply >>"$LOG_FILE" 2>&1
    for d in "${names[@]}"; do ssl_trusted_valid "$d" || return 1; done
}

# ------------------------- V2Ray / Xray certificate ---------------------------
# Dual mode only. Lives in $V2_DIR and is renewed by acme.sh on its own schedule;
# its deploy script never touches the SSH certificate and reloads HAProxy gracefully.
write_v2_deploy() {
    mkdir -p "$V2_DIR/incoming" "${V2_DEPLOY%/*}" || return 1
    chmod 700 "$V2_DIR" "$V2_DIR/incoming"
    cat > "$V2_DEPLOY.new" <<'V2DEPLOY'
#!/bin/bash
# generated by EYAD TECH: eyad-v2-ssl-deploy [fullchain key]   (V2Ray / Xray certificate only)
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
D=/etc/eyadtech/ssl/v2ray
crt="${1:-$D/incoming/fullchain.pem}"; key="${2:-$D/incoming/privkey.pem}"
umask 077
exec 9>"$D/.lock"; flock -w 60 9 || exit 1
a="$(openssl x509 -in "$crt" -noout -pubkey 2>/dev/null)"
b="$(openssl pkey -in "$key" -pubout 2>/dev/null)"
[[ -n "$a" && "$a" == "$b" ]] || { echo "eyad-v2-ssl-deploy: certificate and key do not match"; exit 1; }
cat "$crt" > "$D/.fullchain.new" && cat "$key" > "$D/.privkey.new" &&
    { cat "$crt"; echo; cat "$key"; } | sed '/^$/d' > "$D/.haproxy.new" || exit 1
mv -f "$D/.fullchain.new" "$D/fullchain.pem" && mv -f "$D/.privkey.new" "$D/privkey.pem" &&
    mv -f "$D/.haproxy.new" "$D/haproxy.pem" || exit 1
chmod 600 "$D/privkey.pem" "$D/haproxy.pem"
# graceful reload: live SSH and V2Ray sessions survive; Xray and the SSH services are not touched
systemctl is-active --quiet haproxy && systemctl reload haproxy
exit 0
V2DEPLOY
    chmod 700 "$V2_DEPLOY.new" && mv -f "$V2_DEPLOY.new" "$V2_DEPLOY"
}

acme_deploy_v2() {   # <domain> : install the V2Ray certificate; automatic renewals reuse --reloadcmd
    local d="$1" old=""
    acme --install-cert -d "$d" --ecc \
        --key-file "$V2_DIR/incoming/privkey.pem" --fullchain-file "$V2_DIR/incoming/fullchain.pem" \
        --reloadcmd "$V2_DEPLOY" || return 1
    "$V2_DEPLOY" || return 1
    [[ -r "$V2_DIR/acme_domain" ]] && read -r old < "$V2_DIR/acme_domain"
    [[ -n "$old" && "$old" != "$d" ]] && acme --remove -d "$old" --ecc >/dev/null 2>&1
    echo "$d" > "$V2_DIR/acme_domain"
    openssl x509 -checkend 0 -noout -in "$V2_FULLCHAIN" >/dev/null 2>&1 &&
        openssl x509 -noout -checkhost "$d" -in "$V2_FULLCHAIN" 2>/dev/null | grep -q 'does match'
}

issue_v2_ssl() {   # issue_v2_ssl <domain> : the caller stores DOMAIN_V2RAY first; an old certificate stays if this fails
    local d="$1" server ok=0
    [[ -n "$d" ]] || return 1
    mkdir -p "$ACME_WEBROOT" || return 1
    write_v2_deploy || return 1
    write_nginx_conf "$(get_domain)" && nginx_apply >>"${LOG_FILE:-/dev/null}" 2>&1   # the name must be served before the challenge
    acme_install || return 1
    for server in letsencrypt zerossl; do
        [[ "$server" == zerossl ]] && acme --register-account -m "admin@${d}" --server zerossl
        if acme_issue "$server" "$d" && acme_deploy_v2 "$d"; then ok=1; break; fi
    done
    (( ok )) || return 1
    haproxy_apply
}

v2_forget() {   # stop renewing the V2Ray certificate and remove it (back to a single domain)
    local old=""
    [[ -r "$V2_DIR/acme_domain" ]] && read -r old < "$V2_DIR/acme_domain"
    [[ -n "$old" && -x "$ACME_HOME/acme.sh" ]] && acme --remove -d "$old" --ecc >/dev/null 2>&1
    rm -f "$V2_DIR/acme_domain" "$V2_FULLCHAIN" "$V2_KEY" "$V2_HAP_PEM" "$V2_DIR/incoming/"*.pem 2>/dev/null
    return 0
}

# ------------------------------ SELF-TEST -----------------------------------
ws_probe() {   # ws_probe <host> <port> <tls|plain> <sni/host> <path>
    ${PROBE_TIMEOUT:+timeout "$PROBE_TIMEOUT"} python3 - "$@" <<'PYEOF'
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
    ${PROBE_TIMEOUT:+timeout "$PROBE_TIMEOUT"} python3 - "$@" <<'PYEOF'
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
    _st() {   # _st <label> <probe result>
        if [[ "$2" == OK* ]]; then ui_check ok "$1"; else ui_check fail "$1 · $2"; bad=$((bad+1)); fi
    }
    ui_title "SELF-TEST"
    ui_kv "Host" "$host"; ui_kv "IP" "$ip"
    ui_sec "SERVICES"
    for spec in xray nginx ssh eyad-ws-ssh eyadtech-limiter eyad-udpgw; do
        if systemctl is-active --quiet "$spec" 2>/dev/null; then ui_check ok "$spec"; else ui_check fail "$spec"; bad=$((bad+1)); fi
    done
    ui_sec "CONFIG & TLS"
    if has_tls; then
        ui_kv "Cert" "$(openssl x509 -enddate -noout -in "$SSL_FULLCHAIN" 2>/dev/null | sed 's/notAfter=/expires /')"
        if systemctl is-active --quiet haproxy 2>/dev/null; then ui_check ok "haproxy"
        else
            ui_check fail "haproxy"; bad=$((bad+1))
            while IFS= read -r r; do ui_raw "  $r" "$D"; done < <(journalctl -u haproxy --no-pager -n 6 -o cat 2>/dev/null | cut -c1-110)
        fi
        if haproxy -c -q -f "$HAP_CFG" >/dev/null 2>&1; then ui_check ok "haproxy config"
        else
            ui_check fail "haproxy config"; bad=$((bad+1))
            while IFS= read -r r; do ui_raw "  $r" "$D"; done < <(haproxy -c -f "$HAP_CFG" 2>&1 | head -4 | cut -c1-110)
        fi
        [[ -f "$APP_DIR/.tls_fallback" ]] && ui_check warn "Nginx fallback active: SSH-over-SSL off"
    else
        ui_check skip "no SSL certificate (443 closed)"
    fi
    if xray run -test -c "$XRAY_CONF" >/dev/null 2>&1; then ui_check ok "xray config"; else ui_check fail "xray config"; bad=$((bad+1)); fi
    if nginx -t >/dev/null 2>&1; then ui_check ok "nginx config"; else ui_check fail "nginx config"; bad=$((bad+1)); fi
    ui_kv "Ports" "$(ss -Htln | awk '{print $4}' | sed 's/.*://' | sort -un | tr '\n' ' ')"
    ui_sec "SSH OVER WEBSOCKET"
    _st "bridge direct" "$(ws_probe 127.0.0.1 "$PORT_SSHWS" plain "$host" /)"
    for spec in "80:plain:/" "80:plain:/ssh-ws" "8080:plain:/"; do
        IFS=: read -r port mode path <<<"$spec"
        _st "port $port $path" "$(ws_probe 127.0.0.1 "$port" "$mode" "$host" "$path")"
    done
    ui_sec "TLS"
    if has_tls; then
        for spec in "443:tls:/" "443:tls:/ssh-ws" "8443:tls:/"; do
            IFS=: read -r port mode path <<<"$spec"
            _st "port $port $path" "$(ws_probe 127.0.0.1 "$port" "$mode" "$host" "$path")"
        done
        _st "443 SSL client-first" "$(ssl_ssh_probe 127.0.0.1 443 "$host" send)"
        _st "443 SSL server-first" "$(ssl_ssh_probe 127.0.0.1 443 "$host" wait)"
        _st "8443 SSL client-first" "$(ssl_ssh_probe 127.0.0.1 8443 "$host" send)"
    else
        ui_check skip "skipped (no certificate)"
    fi
    ui_sec "DOMAIN"
    d="$(get_domain)"
    if [[ -z "$d" ]]; then ui_check skip "no domain set"
    else
        a="$(dig +short A "$d" 2>/dev/null | grep -E '^[0-9.]+$' | head -1)"
        if [[ "$a" == "$ip" ]]; then ui_check ok "$d -> this server"
        elif [[ -n "$a" ]] && is_cf_ip "$a"; then ui_check warn "$d proxied by Cloudflare"
        else ui_check fail "$d -> ${a:-nothing}"; fi
    fi
    ui_sec "RESULT"
    if (( bad == 0 )); then ui_check ok "ALL CHECKS PASSED"; else ui_check fail "$bad CHECK(S) FAILED"; ui_kv "Log" "$LOG_FILE"; fi
    ui_bot
    unset -f _st
    return $bad
}

tools_selftest() {
    ui_page "HEALTH › SELF-TEST"
    selftest_run
    pause
}

# ============================================================================
#  SSH accounts - verified connection formats, copy, UDP
# ============================================================================
SSH_ACC_DB="$APP_DIR/ssh_accounts.db"      # user|created|password   (root-only, chmod 600)

ssh_acc_save() {   # user pass
    mkdir -p "$APP_DIR"; touch "$SSH_ACC_DB"; chmod 600 "$SSH_ACC_DB"
    sed -i "/^${1}|/d" "$SSH_ACC_DB"
    echo "${1}|$(date +%F)|${2}" >> "$SSH_ACC_DB"
    backup_mark_dirty
}
ssh_acc_pass()    { grep "^${1}|" "$SSH_ACC_DB" 2>/dev/null | head -1 | cut -d'|' -f3-; }
ssh_acc_created() { grep "^${1}|" "$SSH_ACC_DB" 2>/dev/null | head -1 | cut -d'|' -f2; }
ssh_acc_forget()  { [[ -f "$SSH_ACC_DB" ]] && sed -i "/^${1}|/d" "$SSH_ACC_DB"; return 0; }

ssh_add_user() {     # user pass days limit
    save_on_change_backup
    local u="$1" p="$2" days="$3" lim="$4" exp
    exp="$(date -d "+${days} days" +%F)"
    useradd -M -s /bin/false "$u" || return 1
    echo "${u}:${p}" | chpasswd || { userdel "$u" 2>/dev/null; return 1; }
    chage -E "$exp" "$u"
    eg register ssh "$u" "$lim"
    ssh_acc_save "$u" "$p"
}

udp_available() {   # 0 only if a UDP-Custom compatible service is really running
    local s
    for s in udp-custom udp_custom udpcustom; do
        if systemctl is-active --quiet "$s" 2>/dev/null; then UDP_SVC="$s"; return 0; fi
    done
    return 1
}




ssh_create() {
    local u p days lim dev cap
    ui_page "SSH › CREATE USER"
    ui_in "Username" u
    valid_name "$u" || { err "Invalid name (3-32: letters, numbers, _ -)"; pause; return; }
    id "$u" &>/dev/null && { err "User already exists."; pause; return; }
    ui_in "Password" p
    [[ -z "$p" ]] && p="$(rand_pass)"
    ask_num "Days" 30 1 3650 || { pause; return; }; days="$NUM"
    ask_num "Devices (0 = unlimited)" 1 0 100000 || { pause; return; }; lim="$NUM"
    ask_gb || { pause; return; }
    ssh_add_user "$u" "$p" "$days" "$lim" >/dev/null || { err "Failed to create the account."; pause; return; }
    dev="$lim"; (( lim == 0 )) && dev="unlimited"
    (( lim > 0 )) && [[ "$(ssh_limit_get "$u")" != "$lim" ]] && dev="NOT SAVED"
    cap="unlimited"; (( GB > 0 )) && cap="$GB GB"
    eg quota-set ssh "$u" "$GB" >/dev/null 2>&1 || cap="NOT SAVED"
    ui_page "SSH › ACCOUNT"
    pick_host
    print_account_card ssh "$u" "$p" "$(ssh_exp_text "$u")" "$dev" "$cap"
    CARD_HOST=""
    pause
}

ssh_account_details() {
    local u p lim host card st
    ui_page "SSH › ACCOUNT DETAILS"
    ssh_list_inline
    ui_in "Number or username" u; ui_pick_user u
    [[ -n "$u" ]] && info "Selected: $u"
    if ! { valid_name "$u" && id "$u" &>/dev/null; }; then err "User not found."; pause; return; fi
    p="$(ssh_acc_pass "$u")"; lim="$(ssh_limit_get "$u")"
    st="active"; ssh_is_expired "$u" && st="expired"
    ui_page "SSH › ACCOUNT DETAILS"
    ui_title "ACCOUNT"
    ui_kv "Username" "$u"
    ui_kv "Password" "${p:-not stored}"
    ui_kv "Created" "$(ssh_acc_created "$u")"
    ui_kv "Expires" "$(ssh_exp_text "$u")"
    ui_kv "Status" "$st"
    ui_kv "Devices" "${lim:-unlimited}"
    ui_kv "Online" "$(ssh_online "$u")"
    [[ -n "$p" ]] || { ui_bot; pause; return; }
    ui_bot
    pick_host
    card="$(client_card "$u" "$p")"
    printf '\033]52;c;%s\a' "$(printf '%s' "$card" | base64 -w0)"   # clipboard, where supported
    print_account_card ssh "$u" "$p" "$(ssh_exp_text "$u")" "${lim:-unlimited}" "see Traffic usage"
    CARD_HOST=""
    if ovpn_installed; then
        echo; ui_title "OPENVPN"
        ui_kv "Ports" "$(ovpn_port udp)/udp · $(ovpn_port tcp)/tcp"
        ui_kv "Scramble" "$(ovpn_scramble_line | sed 's/^scramble //' | grep . || echo off)"
        ui_bot
    fi
    # probes come last and are capped at 2 s each: copying an account never waits for them
    host="$(get_host)"
    ui_title "PATHS"
    if [[ "$(PROBE_TIMEOUT=2 ws_probe 127.0.0.1 80 plain "$host" /)" == OK* ]]; then ui_check ok "SSH WS · 80"; else ui_check fail "SSH WS · 80"; fi
    if [[ "$(PROBE_TIMEOUT=2 ssl_ssh_probe 127.0.0.1 443 "$host" send)" == OK* ]]; then ui_check ok "SSL · 443"; else ui_check fail "SSL · 443"; fi
    pem_cert_active && ui_kv "TLS cert" "not publicly trusted"
    ui_bot
    pause
}

ssh_conn_info() {
    local port host
    host="$(get_host)"
    port="$(ssh_port_now)"
    ui_title "SSH CONNECTION"
    ui_kv "Host" "$host"
    ui_kv "Direct" "$port"
    ui_kv "WebSocket" "80 · 8080"
    ui_kv "SSL/TLS" "443 · 8443"
    if tls_up; then ui_kv "SNI" "$host"; else ui_kv "Port 443" "closed (no certificate)"; fi
    ui_bot
    ui_copyline "PAYLOAD /" "GET / HTTP/1.1[crlf]Host: ${host}[crlf]Upgrade: websocket[crlf][crlf]"
    ui_copyline "PAYLOAD /ssh-ws" "GET /ssh-ws HTTP/1.1[crlf]Host: ${host}[crlf]Upgrade: websocket[crlf]Connection: Upgrade[crlf][crlf]"
}


udp_menu() {
    local c
    while true; do
        ui_menu_page "SSH › UDP"
        ui_title "STATUS"
        if udp_available; then ui_check ok "UDP Custom · ${UDP_SVC}"; else ui_check skip "UDP Custom · not installed"; fi
        if systemctl is-active --quiet eyad-udpgw 2>/dev/null; then ui_check ok "UDPGW · 7300 / 7200 / 7100"; else ui_check skip "UDPGW · stopped"; fi
        ui_bot
        ui_opts "1:Install / start UDPGW" "2:Stop & remove UDPGW"
        ui_select c
        case "$c" in
            1) if udpgw_setup; then ok "UDPGW running."; else err "UDPGW setup failed."; fi; pause ;;
            2) confirm "Stop and remove UDPGW?" && { systemctl disable --now eyad-udpgw >/dev/null 2>&1; rm -f /etc/systemd/system/eyad-udpgw.service; systemctl daemon-reload; ok "Removed."; }; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ============================================================================
#  SERVER MESSAGE  (draft -> review -> SAVE, colors, preview)
#  Files in $MSG_DIR:  ssh_raw.txt (saved text)  color (saved color name)  global_on (enabled)
#                      draft.txt / draft_color (unsaved work)   ssh_default.txt (what sshd sends)
# ============================================================================
MSG_COLOR_NAMES=("RED" "GREEN" "YELLOW" "BLUE" "MAGENTA" "CYAN" "WHITE" "BRIGHT RED" "BRIGHT GREEN" "BRIGHT YELLOW" "BRIGHT BLUE" "BRIGHT MAGENTA" "BRIGHT CYAN" "BRIGHT WHITE" "DEFAULT")
MSG_COLOR_ANSI=(31 32 33 34 35 36 37 91 92 93 94 95 96 97 0)
MSG_COLOR_HTML=("#FF3030" "#22B422" "#D2A000" "#3C64FF" "#C814C8" "#00B4B4" "#C8C8C8" "#FF6060" "#60FF60" "#FFFF60" "#7894FF" "#FF70FF" "#60FFFF" "#FFFFFF" "")

msg_color_idx() { local i; for i in "${!MSG_COLOR_NAMES[@]}"; do [[ "${MSG_COLOR_NAMES[$i]}" == "$1" ]] && { echo "$i"; return; }; done; echo 14; }
msg_saved_color() { local c; c="$(cat "$MSG_DIR/color" 2>/dev/null)"; echo "${c:-DEFAULT}"; }
msg_draft_color() { local c; c="$(cat "$MSG_DIR/draft_color" 2>/dev/null)"; echo "${c:-DEFAULT}"; }

msg_paint() {   # msg_paint <color-name> <file>   colored terminal preview
    local code line part esc
    code="${MSG_COLOR_ANSI[$(msg_color_idx "$1")]}"
    while IFS= read -r line || [[ -n "$line" ]]; do
        while IFS= read -r part; do
            esc="${part//\\/\\\\}"
            _ui_line "\033[${code}m${esc}\033[0m"
        done < <(printf '%s\n' "${line//$'\t'/    }" | fold -s -w $(( $(ui_cols) - 6 )))
    done < "$2"
}

msg_render() {  # saved raw text + color -> file served by sshd (HTML <font> tag when a color is set)
    local html line out="" raw="$MSG_DIR/ssh_raw.txt"
    html="${MSG_COLOR_HTML[$(msg_color_idx "$(msg_saved_color)")]}"
    if [[ -z "$html" ]]; then cp "$raw" "$MSG_DIR/ssh_default.txt"
    else
        while IFS= read -r line || [[ -n "$line" ]]; do out+="<font color=\"${html}\">${line}</font><br>"$'\n'; done < "$raw"
        printf '%s' "$out" > "$MSG_DIR/ssh_default.txt"
    fi
    chmod 644 "$MSG_DIR/ssh_default.txt"
}

msg_draft_init() {   # make sure a working draft exists (copy of the saved message)
    mkdir -p "$MSG_DIR"
    [[ -f "$MSG_DIR/draft.txt" ]] && return 0
    if [[ -s "$MSG_DIR/ssh_raw.txt" ]]; then cp "$MSG_DIR/ssh_raw.txt" "$MSG_DIR/draft.txt"; msg_saved_color > "$MSG_DIR/draft_color"
    else : > "$MSG_DIR/draft.txt"; echo DEFAULT > "$MSG_DIR/draft_color"; fi
}

msg_draft_preview() {
    local c; c="$(msg_draft_color)"
    ui_title "DRAFT · NOT SAVED"; ui_kv "Color" "$c"; ui_sep
    if [[ -s "$MSG_DIR/draft.txt" ]]; then msg_paint "$c" "$MSG_DIR/draft.txt"; else ui_row "${D}empty${N}"; fi
    ui_bot
}

msg_save() {
    if [[ ! -s "$MSG_DIR/draft.txt" ]]; then
        if [[ -f "$MSG_DIR/draft.txt" ]]; then err "The message is empty."; else info "No unsaved changes."; fi
        return 1
    fi
    cp "$MSG_DIR/draft.txt" "$MSG_DIR/ssh_raw.txt"
    cp "$MSG_DIR/draft_color" "$MSG_DIR/color" 2>/dev/null || echo DEFAULT > "$MSG_DIR/color"
    msg_render
    if [[ ! -f "$MSG_DIR/state_init" ]]; then touch "$MSG_DIR/global_on" "$MSG_DIR/state_init"; fi   # first save = enabled
    rm -f "$MSG_DIR/draft.txt" "$MSG_DIR/draft_color"
    if msg_apply_banner; then
        ok "Message saved  (color: $(msg_saved_color), state: $([[ -f "$MSG_DIR/global_on" ]] && echo ENABLED || echo DISABLED))"
    else
        err "Saved to disk but the SSH server rejected the configuration."; return 1
    fi
}

msg_colors_pick() {
    local i n
    ui_page "SERVER MESSAGE › COLORS"
    ui_title "COLORS"
    for i in "${!MSG_COLOR_NAMES[@]}"; do
        _ui_line "${C_NUM}$(printf '%3s' "$((i+1))")${N} ${BD}▸${N} \033[${MSG_COLOR_ANSI[$i]}m${MSG_COLOR_NAMES[$i]}\033[0m"
    done
    ui_sep; ui_row "${D}  0 ▸ Back${N}"; ui_bot
    ui_select n
    [[ "$n" == menu ]] && return
    if [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= 15 )); then
        msg_draft_init
        echo "${MSG_COLOR_NAMES[$((n-1))]}" > "$MSG_DIR/draft_color"
        ok "Color: ${MSG_COLOR_NAMES[$((n-1))]}"
    else
        warn "Invalid number."
    fi
}

msg_edit_text() {   # line editor for the draft
    local c n old new
    msg_draft_init
    while true; do
        ui_page "SERVER MESSAGE  ›  EDIT"
        ui_top
        if [[ -s "$MSG_DIR/draft.txt" ]]; then nl -ba -w3 -s'  ' "$MSG_DIR/draft.txt" | while IFS= read -r l; do ui_rowr "$l"; done
        else ui_row "${Y}(empty)${N}"; fi
        ui_bot; echo
        ui_opts "1:Replace the whole message" "2:Edit one line" "3:Add a line" "4:Delete a line"
        ui_select c
        case "$c" in
            1) read_multiline
               [[ -z "${REPLY_TEXT//[[:space:]]/}" ]] && { warn "Empty input - message unchanged."; sleep 1; continue; }
               printf '%s' "$REPLY_TEXT" > "$MSG_DIR/draft.txt" ;;
            2) ui_in "Line number" n
               old="$(sed -n "${n}p" "$MSG_DIR/draft.txt" 2>/dev/null)"
               if [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= $(wc -l < "$MSG_DIR/draft.txt") )); then
                   read -e -i "$old" -rp "${M}"$'\001'"$(printf '%b' "$C_PROMPT")"$'\002❯\001\e[0m\002 ' new
                   NEWL="$new" awk -v n="$n" 'NR==n{print ENVIRON["NEWL"]; next}1' "$MSG_DIR/draft.txt" > "$MSG_DIR/draft.tmp" && mv "$MSG_DIR/draft.tmp" "$MSG_DIR/draft.txt"
               else warn "No such line."; sleep 1; fi ;;
            3) read -rp "$(printf '%b' "${M}${ACCENT}❯❯${N} ")" new; printf '%s\n' "$new" >> "$MSG_DIR/draft.txt" ;;
            4) ui_in "Line number to delete" n
               if [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= $(wc -l < "$MSG_DIR/draft.txt") )); then sed -i "${n}d" "$MSG_DIR/draft.txt"; else warn "No such line."; sleep 1; fi ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

msg_review() {   # SAVE / CHANGE COLORS / EDIT / CANCEL
    local c
    while true; do
        ui_page "SERVER MESSAGE › REVIEW"
        msg_draft_preview
        ui_opts "1:Save message" "2:Change color" "3:Edit message" "4:Discard"
        ui_select c
        case "$c" in
            1) msg_save; pause; return ;;
            2) msg_colors_pick; sleep 1 ;;
            3) msg_edit_text ;;
            4) if confirm "Discard the unsaved message?"; then rm -f "$MSG_DIR/draft.txt" "$MSG_DIR/draft_color"; ok "Discarded."; pause; return; fi ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}


msg_edit_entry() {
    local c
    ui_menu_page "SERVER MESSAGE  ›  EDIT MESSAGE"
    ui_opts "1:Global message (all SSH accounts)" "2:A single account" "3:Notes for VMess / VLESS / Trojan / SS"
    ui_select c
    case "$c" in
        1) msg_edit_text; msg_review ;;
        2) msg_set_user ;;
        3) msg_proto_note ;;
        *) return ;;
    esac
}

msg_colors_entry() { msg_draft_init; msg_colors_pick; sleep 1; msg_review; }

msg_preview() {
    local l
    ui_page "SERVER MESSAGE › PREVIEW"
    ui_title "SAVED"
    ui_kv "State" "$([[ -f "$MSG_DIR/global_on" ]] && echo enabled || echo disabled)"
    if [[ -s "$MSG_DIR/ssh_raw.txt" ]]; then ui_kv "Color" "$(msg_saved_color)"; ui_sep; msg_paint "$(msg_saved_color)" "$MSG_DIR/ssh_raw.txt"
    else ui_row "${D}none${N}"; fi
    ui_bot
    [[ -s "$MSG_DIR/draft.txt" ]] && msg_draft_preview
    [[ -s "$MSG_DIR/ssh_default.txt" ]] && ui_block "SENT TEXT" < "$MSG_DIR/ssh_default.txt"
    if [[ -s "$MSG_DIR/ssh_raw.txt" ]] && confirm "Test against the local SSH server?"; then msg_test; return; fi
    pause
}

msg_toggle() {
    ui_page "SERVER MESSAGE  ›  ENABLE / DISABLE"
    [[ -s "$MSG_DIR/ssh_raw.txt" ]] || { warn "No saved message yet."; pause; return; }
    if [[ -f "$MSG_DIR/global_on" ]]; then rm -f "$MSG_DIR/global_on"; msg_apply_banner && ok "Message DISABLED (kept on disk)."
    else touch "$MSG_DIR/global_on" "$MSG_DIR/state_init"; msg_apply_banner && ok "Message ENABLED."; fi
    pause
}

msg_delete() {
    ui_page "SERVER MESSAGE  ›  DELETE MESSAGE"
    if [[ ! -s "$MSG_DIR/ssh_raw.txt" && ! -s "$MSG_DIR/draft.txt" ]]; then warn "Nothing to delete."; pause; return; fi
    confirm "Delete the saved message and any draft?" || { info "Cancelled."; pause; return; }
    rm -f "$MSG_DIR/ssh_raw.txt" "$MSG_DIR/color" "$MSG_DIR/ssh_default.txt" "$MSG_DIR/global_on" "$MSG_DIR/draft.txt" "$MSG_DIR/draft_color"
    msg_apply_banner && ok "Message deleted."
    pause
}

msg_menu() {
    local c
    mkdir -p "$MSG_DIR"
    while true; do
        ui_menu_page "SERVER MESSAGE"
        ui_title "STATUS"
        ui_kv "Saved" "$([[ -s "$MSG_DIR/ssh_raw.txt" ]] && echo "yes ($(msg_saved_color))" || echo no)"
        ui_kv "State" "$([[ -f "$MSG_DIR/global_on" && -s "$MSG_DIR/ssh_raw.txt" ]] && echo enabled || echo disabled)"
        ui_kv "Draft" "$([[ -s "$MSG_DIR/draft.txt" ]] && echo unsaved || echo none)"
        ui_bot
        ui_opts "1:New message" "2:Edit message" "3:Change color" "4:Preview" "5:Save" "6:Delete" "7:Enable / Disable"
        ui_select c
        case "$c" in
            1) msg_create_new ;;
            2) msg_edit_entry ;;
            3) msg_colors_entry ;;
            4) msg_preview ;;
            5) msg_save; pause ;;
            6) msg_delete ;;
            7) msg_toggle ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}


# ============================================================================
#  MENUS  -  every menu uses ui_page + ui_opts + ui_select
# ============================================================================
ssh_menu() {
    local c
    while true; do
        ui_menu_page "SSH"
        ui_opts "1:Create user" "2:Bulk create" "3:Delete user" "4:Edit user" "5:Renew user" "6:List all" "7:Active" "8:Expired" "9:Online now" "10:Search" "11:Connection info" "12:Account details" "13:UDP / UDPGW" "14:Delete all expired" "15:Delete ALL users (active + expired)" "16:Expired - Ready to Renew"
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
            14) ssh_bulk_delete expired ;;
            15) ssh_bulk_delete all ;;
            16) expired_renew_menu ssh SSH ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

xray_menu() {   # proto label
    local proto="$1" label="$2" c T
    T="${label^^}"
    while true; do
        ui_menu_page "$T MANAGER"
        local -a extra=()
        [[ "$proto" == vless ]] && extra=("12:Reality SNI / keys")
        ui_opts "1:Create user" "2:Delete user" "3:List users" "4:Active / Expired" "5:Edit (renew / secret)" "6:Suspend / Resume" "7:Show link" "8:Export account" "9:Export all" "10:Connection settings" "11:Traffic usage" "${extra[@]}" "13:Delete all expired" "14:Delete ALL users (active + expired)" "15:Expired - Ready to Renew"
        ui_select c
        case "$c" in
            1) xray_create "$proto" "$label" ;;
            2) xray_delete "$proto" "$label" ;;
            3) ui_page "$T MANAGER › USERS"; xray_status_list "$proto" "$label" all; pause ;;
            4) ui_page "$T MANAGER › ACTIVE / EXPIRED"; ui_head "ACTIVE"; xray_status_list "$proto" "$label" active
               ui_head "EXPIRED"; xray_status_list "$proto" "$label" expired; pause ;;
            5) xray_edit_user "$proto" "$label" ;;
            6) xray_suspend "$proto" "$label" ;;
            7) xray_show "$proto" "$label" ;;
            8) xray_export_account "$proto" "$label" ;;
            9) xray_export_all "$proto" "$label" ;;
            10) xray_conn_info "$proto" "$label" ;;
            11) xray_traffic "$proto" "$label" ;;
            12) if [[ "$proto" == vless ]]; then reality_menu; else warn "Invalid option"; sleep 1; fi ;;
            13) xray_bulk_delete "$proto" "$label" expired ;;
            14) xray_bulk_delete "$proto" "$label" all ;;
            15) expired_renew_menu "$proto" "$label" ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

domain_menu() {
    local c
    while true; do
        ui_menu_page "DOMAIN & SSL"
        ui_opts "1:Domain mode (single / dual) + SSL" "2:Add extra domain" "3:Remove extra domain" "4:List domains" "5:Check DNS records" "6:Verify domain → server" "7:Install / re-issue SSL" "8:Renew SSL now" "9:Auto-renew" "10:Certificate expiry" "11:Check HTTPS"
        ui_select c
        case "$c" in
            1) domain_mode_menu ;; 2) dm_add ;; 3) dm_remove ;; 4) dm_list ;;
            5) dm_dns ;; 6) dm_verify ;; 7) dm_install ;; 8) dm_renew ;;
            9) dm_auto ;; 10) dm_expiry ;; 11) dm_https ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

monitor_menu() {
    local c
    while true; do
        ui_menu_page "SYSTEM MONITOR"
        ui_opts "1:Overview" "2:Network traffic" "3:Running services" "4:Active connections" "5:Speed test" "6:Live monitor"
        ui_select c
        case "$c" in
            1) mon_overview ;; 2) mon_network ;; 3) mon_services ;;
            4) mon_connections ;; 5) mon_speed ;; 6) mon_live ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

security_menu() {
    local c
    while true; do
        ui_menu_page "SECURITY & FAIL2BAN"
        ui_opts "1:Protection status" "2:Failed login attempts" "3:SSH login history" "4:Suspicious attempts" "5:Fail2Ban" "6:Security updates" "7:Open ports" "8:Users & permissions" "9:Update Ubuntu packages" "10:DDoS Shield"
        ui_select c
        case "$c" in
            1) sec_status ;; 2) sec_failed ;; 3) sec_history ;; 4) sec_suspicious ;;
            5) sec_f2b ;; 6) sec_updates ;; 7) sec_ports ;; 8) sec_users ;; 9) tools_update ;;
            10) ddos_menu ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

sec_f2b() {
    local c ip mr bt
    while true; do
        ui_menu_page "SECURITY › FAIL2BAN"
        ui_title "STATUS"; ui_kv "Fail2Ban" "$(systemctl is-active fail2ban 2>/dev/null || echo 'not installed')"; ui_bot
        ui_opts "1:Install / enable" "2:Status + banned IPs" "3:Unban IP" "4:Ban IP" "5:Retry limit / ban time" "6:Disable"
        ui_select c
        case "$c" in
            1) if f2b_install; then ok "Fail2Ban active."; else err "Could not enable Fail2Ban."; fi; pause ;;
            2) fail2ban-client status sshd 2>&1 | ui_block "SSHD JAIL"; pause ;;
            3) ui_in "IP" ip; fail2ban-client set sshd unbanip "$ip" 2>&1 | ui_block "RESULT"; pause ;;
            4) ui_in "IP" ip
               if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then fail2ban-client set sshd banip "$ip" 2>&1 | ui_block "RESULT"; else err "Invalid IP"; fi; pause ;;
            5) ask_num "Max retry" 5 1 50 || { pause; continue; }; mr="$NUM"
               ui_in "Ban time [1h]" bt; bt="${bt:-1h}"
               [[ "$bt" =~ ^[0-9]+[smhd]$ ]] || { err "Invalid ban time"; pause; continue; }
               f2b_install "$mr" "$bt" && ok "Updated."; pause ;;
            6) confirm "Stop and disable Fail2Ban?" && { systemctl disable --now fail2ban >/dev/null 2>&1; ok "Disabled."; }; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

backup_menu() {
    local c
    while true; do
        ui_menu_page "BACKUP & RESTORE"
        ui_opts "1:Backup everything" "2:Backup database only" "3:Restore" "4:List backups" "5:Download" "6:Schedule / retention" "7:Manage old backups"
        ui_select c
        case "$c" in
            1) backup_create_ui full ;; 2) backup_create_ui db ;; 3) backup_restore ;;
            4) ui_page "BACKUP & RESTORE  ›  LIST"; backup_list; pause ;;
            5) backup_download ;; 6) backup_schedule ;; 7) backup_manage ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

firewall_menu() {
    local c
    while true; do
        ui_menu_page "FIREWALL"
        ui_opts "1:Status" "2:Rules (numbered)" "3:Open port" "4:Close port" "5:Allow IP" "6:Block IP" "7:Delete rule" "8:Enable / Disable" "9:Listening ports"
        ui_select c
        case "$c" in
            1) ui_page "FIREWALL › STATUS"; ufw status verbose 2>&1 | ui_block "STATUS"; pause ;;
            2) ui_page "FIREWALL › RULES"; ufw status numbered 2>&1 | ui_block "RULES"; pause ;;
            3) fw_open ;; 4) fw_close ;; 5) fw_ip allow ;; 6) fw_ip deny ;;
            7) fw_delete ;; 8) fw_toggle ;; 9) sec_ports ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

logs_menu() {
    local c
    while true; do
        ui_menu_page "LOGS"
        ui_opts "1:System logs" "2:SSH logs" "3:Authentication logs" "4:Service errors" "5:Search in logs" "6:Recent events" "7:Live logs" "8:Xray logs" "9:Nginx error log" "10:Installer log"
        ui_select c
        case "$c" in
            1) log_box "SYSTEM" journalctl --no-pager -n 500 -o short; pause ;;
            2) log_box "SSH" journalctl -u ssh -u sshd --no-pager -n 500 -o short; pause ;;
            3) log_box "AUTH" auth_lines; pause ;;
            4) ui_page "LOGS › SERVICE ERRORS"; systemctl --failed --no-pager 2>/dev/null | ui_block "FAILED UNITS"
               journalctl -p err --no-pager -n 25 -o short 2>/dev/null | cut -c1-150 | ui_block "ERRORS"; pause ;;
            5) logs_search ;;
            6) log_box "RECENT" journalctl --no-pager -n 500 -o short-precise; pause ;;
            7) logs_live ;;
            8) log_box "XRAY" journalctl -u xray --no-pager -n 500 -o short; pause ;;
            9) log_box "NGINX" cat /var/log/nginx/error.log; pause ;;
            10) log_box "INSTALLER" cat "$LOG_FILE"; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ----------------------------- LIVE ONLINE & KICK ---------------------------
live_ssh_list() {   # lines: pid|user|source
    local pid user ip
    ps -eo pid=,args= 2>/dev/null |
    sed -nE 's/^ *([0-9]+) +sshd(-session)?: ([A-Za-z0-9_-]+)(@[^ ]+)? *$/\1 \3/p' |
    while read -r pid user; do
        [[ "$user" == root ]] && continue
        ip="$(ss -Htnp state established 2>/dev/null | grep -E "pid=${pid}," | head -1 | awk '{print $4}')"
        ip="${ip%:*}"; ip="${ip#\[}"; ip="${ip%\]}"; ip="${ip#::ffff:}"
        case "$ip" in
            "") ip="unknown" ;;
            127.*|::1) ip="local (WS / SSL tunnel)" ;;
        esac
        echo "${pid}|${user}|${ip}"
    done
}

live_xray_list() {  # lines: name@proto|ip,ip   (accepted connections of the last 2 minutes)
    local log=/var/log/xray/access.log cut
    [[ -r "$log" ]] || return 0
    cut="$(date -d '-2 min' '+%Y/%m/%d %H:%M:%S')"
    tail -n 4000 "$log" | awk -v c="$cut" '
        ($1" "$2)>=c && / accepted .*email: / {
            u=$NF; ip=""
            for (i=3; i<NF; i++) if ($i=="from") { ip=$(i+1); break }
            sub(/^(tcp|udp):/, "", ip); sub(/:[0-9]+$/, "", ip)
            if (!((u,ip) in seen)) { seen[u,ip]=1; ips[u]=ips[u] (ips[u]=="" ? "" : ",") ip }
        }
        END { for (u in ips) print u "|" ips[u] }' | sort
}

live_kick_xray() {  # live_kick_xray <name@proto>
    local name="${1%@*}" proto="${1##*@}" c
    echo
    ui_opts "1:Disconnect now (restarts Xray, all users reconnect)" "2:Block account (until resumed)"
    ui_select c
    case "$c" in
        1) if xray -test -config "$XRAY_CONF" >>"$LOG_FILE" 2>&1 || /usr/local/bin/xray -test -config "$XRAY_CONF" >>"$LOG_FILE" 2>&1; then
               if systemctl restart xray; then ok "Xray restarted: $1 disconnected (it can reconnect)."; else err "Restart failed."; fi
           else err "Xray config test failed - not restarting."; fi ;;
        2) if eg suspend "$proto" "$name" suspended; then ok "$1 blocked. Resume: ${proto^^} manager → 6."; else err "Failed."; fi ;;
        *) return 1 ;;
    esac
    return 0
}

live_online_menu() {
    local v n i pid user ip email
    local -a ssh_rows=() x_rows=() v_rows=()
    local hy vu vip vrx vtx vp
    while true; do
        v_rows=()
        ovpn_installed && mapfile -t v_rows < <(eg ovpn-sessions 2>/dev/null)
        hy="$(eg hy-status 2>/dev/null)"
        mapfile -t ssh_rows < <(live_ssh_list)
        mapfile -t x_rows < <(live_xray_list)
        ui_page "SERVER & SECURITY  ›  LIVE ONLINE"
        n=0
        ui_title "SSH SESSIONS (${#ssh_rows[@]})"
        for i in "${!ssh_rows[@]}"; do
            IFS='|' read -r pid user ip <<< "${ssh_rows[$i]}"
            n=$(( n + 1 ))
            ui_row "${C_NUM}${n}.${N} ${BD}▸${N} ${C_ITEM}${user}${N}  ${D}pid ${pid} · ${ip}${N}"
        done
        (( ${#ssh_rows[@]} )) || ui_row "${D}none${N}"
        ui_sec "XRAY USERS, last 2 min (${#x_rows[@]})"
        for i in "${!x_rows[@]}"; do
            IFS='|' read -r email ip <<< "${x_rows[$i]}"
            n=$(( n + 1 ))
            ui_row "${C_NUM}${n}.${N} ${BD}▸${N} ${C_ITEM}${email}${N}  ${D}${ip}${N}"
        done
        (( ${#x_rows[@]} )) || ui_row "${D}none${N}"
        if ovpn_installed; then
            ui_sec "OPENVPN SESSIONS (${#v_rows[@]})"
            for i in "${!v_rows[@]}"; do
                IFS='|' read -r vu vip vrx vtx vp <<< "${v_rows[$i]}"
                ui_row "${BD}▸${N} ${C_ITEM}${vu}${N}  ${D}${vp} · ${vip:-unknown} · up $(mb "$vrx") · down $(mb "$vtx")${N}"
            done
            (( ${#v_rows[@]} )) || ui_row "${D}none${N}"
        fi
        if [[ -n "$hy" ]]; then ui_sec "HYSTERIA"; ui_row "${D}${hy}${N}"; fi
        ui_sep; ui_row "${D}  0 ▸ Back${N}"; ui_bot
        ui_in "Kick # [refresh]" v
        [[ "${v,,}" == menu || "$v" == 0 ]] && return
        [[ -z "$v" ]] && continue
        [[ "$v" =~ ^[0-9]{1,4}$ ]] && (( 10#$v >= 1 && 10#$v <= n )) || { err "Invalid number."; sleep 1; continue; }
        v=$(( 10#$v ))
        if (( v <= ${#ssh_rows[@]} )); then
            IFS='|' read -r pid user ip <<< "${ssh_rows[$((v-1))]}"
            confirm "Kick SSH session of $user (pid $pid)?" || continue
            # the PID must still be that user's sshd (it may have been reused)
            if ps -o args= -p "$pid" 2>/dev/null | grep -qE "^sshd(-session)?: ${user}(@| |$)"; then
                if kill -KILL "$pid" 2>/dev/null; then ok "Disconnected $user."; else err "Could not kill pid $pid."; fi
            else warn "That session already ended."; fi
        else
            IFS='|' read -r email ip <<< "${x_rows[$((v - 1 - ${#ssh_rows[@]}))]}"
            live_kick_xray "$email" || continue
        fi
        pause
    done
}

server_restart_menu() {
    local c
    ui_menu_page "SERVER & SECURITY  ›  RESTART SERVICES"
    ui_opts "1:Restart panel services" "2:Manage system services"
    ui_select c
    case "$c" in 1) tools_restart ;; 2) tools_services ;; esac
}

server_health_menu() {
    local c
    while true; do
        ui_menu_page "SERVER & SECURITY  ›  HEALTH & SELF-TEST"
        ui_opts "1:Server health" "2:End-to-end self-test" "3:Check ports" "4:Check DNS" "5:Check SSL"
        ui_select c
        case "$c" in
            1) tools_health ;; 2) tools_selftest ;; 3) tools_ports ;; 4) tools_dns ;; 5) tools_ssl ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

server_report_menu() {
    local c
    ui_menu_page "SERVER & SECURITY  ›  REPORT & CLEAN"
    ui_opts "1:Generate server report" "2:Clean temp files"
    ui_select c
    case "$c" in 1) tools_report ;; 2) tools_clean ;; esac
}

server_menu() {
    local c
    while true; do
        ui_menu_page "SERVER & SECURITY"
        ui_opts "1:System Monitor" "2:Security & Fail2Ban" "3:Firewall (UFW)" "4:Logs" "5:Server Message" "6:Powered-By Banner" \
            "7:Live Online & Kick" "8:Restart Services" "9:Health & Self-Test" "10:Server Report & Clean" "11:Auto-Open on Login" "12:Update Script"
        ui_select c
        case "$c" in
            1) monitor_menu ;;
            2) security_menu ;;
            3) firewall_menu ;;
            4) logs_menu ;;
            5) msg_menu ;;
            6) brand_menu ;;
            7) live_online_menu ;;
            8) server_restart_menu ;;
            9) server_health_menu ;;
            10) server_report_menu ;;
            11) tools_autostart ;;
            12) update_script ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

brand_menu() {
    local c cur txt
    ui_menu_page "SERVER › POWERED-BY BANNER"
    cur="$(get_brand)"
    ui_title "BANNER"
    ui_kv "Source" "$([[ -n "$cur" ]] && echo custom || echo default)"
    ui_kv "Text" "${cur:-$OWNER_NAME}"
    ui_bot
    ui_opts "1:Set / change" "2:Reset to default"
    ui_select c
    case "$c" in
        1) ui_in "Text" txt
           [[ -z "${txt//[[:space:]]/}" ]] && { warn "Nothing changed."; pause; return; }
           mkdir -p "$APP_DIR"; printf '%s' "$txt" > "$BRAND_FILE"
           ok "Saved." ;;
        2) rm -f "$BRAND_FILE"; ok "Reset." ;;
        menu) return ;;
        *) warn "Invalid option" ;;
    esac
    pause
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
    local state=ON
    ui_page "SERVER › AUTO-OPEN ON LOGIN"
    [[ -f "$APP_DIR/.no_autostart" ]] && state=OFF
    ui_title "AUTO-OPEN"; ui_kv "State" "$state"; ui_bot
    if [[ "$state" == OFF ]]; then
        if confirm "Turn it ON?"; then rm -f "$APP_DIR/.no_autostart"; install_autostart; ok "ON"; fi
    else
        if confirm "Turn it OFF?"; then touch "$APP_DIR/.no_autostart"; ok "OFF"; fi
    fi
    pause
}

read_multiline() {   # -> REPLY_TEXT   (ENTER on an empty line, or END, finishes)
    local line n=0
    REPLY_TEXT=""
    ui_title "MESSAGE"; ui_kv "Finish" "empty line"; ui_bot
    while true; do
        read -rp "$(printf '%b' "${M}${ACCENT}❯❯${N} ")" line || break
        if [[ -z "$line" || "$line" == "END" ]]; then
            (( n == 0 )) && continue
            break
        fi
        REPLY_TEXT+="$line"$'\n'; n=$((n+1))
    done
}

msg_create_new() {
    mkdir -p "$MSG_DIR"
    ui_page "SERVER MESSAGE › NEW"
    read_multiline
    if [[ -z "${REPLY_TEXT//[[:space:]]/}" ]]; then warn "Empty message."; pause; return; fi
    printf '%s' "$REPLY_TEXT" > "$MSG_DIR/draft.txt"
    msg_saved_color > "$MSG_DIR/draft_color"
    msg_review
}


tls_up() {   # certificate present AND HAProxy (or the Nginx fallback) really listening on 443
    has_tls && ss -Htlnp "( sport = :443 )" 2>/dev/null | grep -qE 'haproxy|nginx'
}

tls_v2_up() {   # V2Ray domain: certificate files present and not expired, HAProxy listening on 443 with its PEM in the active config
    [[ -s "$V2_FULLCHAIN" && -s "$V2_KEY" && -s "$V2_HAP_PEM" ]] || return 1
    openssl x509 -checkend 0 -noout -in "$V2_FULLCHAIN" >/dev/null 2>&1 || return 1
    grep -qF "crt $V2_HAP_PEM" "$HAP_CFG" 2>/dev/null || return 1
    ss -Htlnp "( sport = :443 )" 2>/dev/null | grep -q 'haproxy'
}

_haproxy_try() {
    rm -f "$APP_DIR/.direct_failed"; EYAD_DIRECT_INCLUDED=0; EYAD_DIRECT_SKIP=""
    _haproxy_try_once && return 0
    if [[ "$EYAD_DIRECT_INCLUDED" == 1 ]]; then      # the Direct SSL port must never take 443 / 8443 down with it
        echo "HAProxy refused the Direct SSL frontend: retrying without it" >>"${LOG_FILE:-/dev/null}"
        EYAD_DIRECT_SKIP=1 _haproxy_try_once && { touch "$APP_DIR/.direct_failed"; return 0; }
    fi
    return 1
}

_haproxy_try_once() {
    command -v haproxy >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y haproxy || return 1
    build_haproxy_pem || return 1
    install_cert_hook
    write_haproxy_cfg || return 1
    if ! haproxy -c -q -f "$HAP_CFG.new"; then rm -f "$HAP_CFG.new"; return 1; fi
    mv -f "$HAP_CFG.new" "$HAP_CFG"
    systemctl enable haproxy >/dev/null 2>&1
    if systemctl is-active --quiet haproxy; then
        systemctl reload haproxy || systemctl restart haproxy || return 1   # graceful: live connections stay up
    else
        systemctl restart haproxy || return 1
    fi
    sleep 1
    systemctl is-active --quiet haproxy && ss -Htln "( sport = :443 )" 2>/dev/null | grep -q .
}

haproxy_apply() {   # (re)build the TLS front end; never leaves 443 closed when a certificate exists
    save_on_change_backup
    ssl_migrate
    local names; names="$(domains_all | tr '\n' ' ')"
    hy_sync_cert >/dev/null 2>&1
    if ! has_tls; then rm -f "$APP_DIR/.tls_fallback"; systemctl disable --now haproxy >/dev/null 2>&1; return 0; fi
    if [[ -f "$APP_DIR/.tls_fallback" ]]; then       # free port 443 before HAProxy tries to bind it
        rm -f "$APP_DIR/.tls_fallback"; write_nginx_conf "${names:-_}" >/dev/null 2>&1
    fi
    if _haproxy_try; then
        rm -f "$APP_DIR/.tls_fallback"                 # HAProxy owns 443 now
        if grep -qE 'listen (\[::\]:)?443' "$NGINX_CONF" 2>/dev/null; then
            write_nginx_conf "${names:-_}" >/dev/null 2>&1
            nginx_apply >/dev/null 2>&1
        fi
        return 0
    fi
    systemctl stop haproxy >/dev/null 2>&1           # HAProxy unusable: keep TLS + WebSocket alive via Nginx
    touch "$APP_DIR/.tls_fallback"
    write_nginx_conf "${names:-_}" >/dev/null 2>&1
    return 1
}

# ============================================================================
#  r2: FALLBACK CERTIFICATE
#     Servers that still hold an older Origin certificate keep it until you
#     re-issue from menu -> 10 (option 7 or 8).
# ============================================================================
SSL_RETRY_CRON="/etc/cron.d/eyadtech-ssl-retry"

fallback_active() { [[ "$(ssl_mode)" == fallback ]]; }
ssl_ports_listening() {   # up to 30 s for 80 and 443
    local i
    for i in $(seq 1 15); do
        ss -Htln '( sport = :80 )' 2>/dev/null | grep -q . && ss -Htln '( sport = :443 )' 2>/dev/null | grep -q . && return 0
        sleep 2
    done
    return 1
}
pem_cert_active() { { origin_active || fallback_active; } && [[ -s "$HAP_PEM" ]]; }

pem_perms() { chmod 600 "$HAP_PEM" "$SSL_KEY" 2>/dev/null; return 0; }

pem_install() {   # pem_install <cert> <key> <mode>
    ssl_write_deploy && "$SSL_DEPLOY" "${3:-origin}" "$1" "$2"
}

pem_apply() {   # <domain> : point Nginx + HAProxy at the new certificate (only once the server is installed)
    command -v nginx >/dev/null 2>&1 && [[ -f "$FLAG_FILE" ]] || return 0   # full_install does it later
    write_nginx_conf "$({ echo "$1"; cat "$APP_DIR/domains" 2>/dev/null; } | tr '\n' ' ')" >>"$LOG_FILE" 2>&1
    haproxy_apply >>"$LOG_FILE" 2>&1 || warn "HAProxy did not start (see $LOG_FILE)."
}

ssl_retry_off() { rm -f "$APP_DIR/.fallback_cert" "$SSL_RETRY_CRON"; }

ssl_selfsigned_pem() {   # <domain> : emergency ECDSA P-256 certificate
    local d="$1" tmp rc
    tmp="$(mktemp -d)" || return 1
    ( umask 077
      openssl ecparam -genkey -name prime256v1 -noout -out "$tmp/key" &&
      openssl req -x509 -new -sha256 -key "$tmp/key" -days 3650 -subj "/CN=${d:0:64}" \
          -addext "subjectAltName=DNS:$d" -out "$tmp/crt" ) >/dev/null 2>&1 \
        && pem_install "$tmp/crt" "$tmp/key" fallback
    rc=$?
    rm -rf "$tmp"; return $rc
}

ssl_retry_on() {   # hourly: stays below the CA's failed-validation limit
    printf 'PATH=%s\n17 * * * * root /usr/local/bin/menu --ssl-retry >/dev/null 2>&1\n' "$PATH" > "$SSL_RETRY_CRON"
    chmod 644 "$SSL_RETRY_CRON"
}

ssl_fallback_cert() {   # <domain> : keep 443 open and keep trying for a trusted certificate
    local d="$1"
    ssl_selfsigned_pem "$d" || return 1
    set_domain_ssh "$d" || return 1
    ssl_retry_on
}

ssl_retry_run() {   # CLI: menu --ssl-retry
    local d
    exec 8>/run/eyadtech-ssl-retry.lock; flock -n 8 || return 0
    fallback_active || { rm -f "$SSL_RETRY_CRON"; return 0; }
    d="$(get_domain)"; [[ -n "$d" ]] || return 1
    check_domain_dns "$d" >/dev/null 2>&1 || return 1     # do not burn CA attempts before DNS is ready
    issue_ssl "$d" "" >>"$LOG_FILE" 2>&1
    fallback_active && return 1
    pro_tg_ready && pro_tg_message "✅ <b>SSL ready</b>: a trusted certificate replaced the emergency one for <code>$(pro_html "$d")</code>"
    return 0
}

# ============================================================================
#  UDP CUSTOM  -  client format  DOMAIN:1-65535@user:pass
#  Third-party closed-source binary (the same one every UDP-Custom script uses).
#  Users are the normal SSH accounts of this panel (the tunnel carries SSH).
#  The service is named "udp-custom" so udp_available() / ssh_formats() see it.
# ============================================================================
UDPC_DIR="$APP_DIR/udp-custom"
UDPC_BIN="$UDPC_DIR/udp-custom"
UDPC_CONF="$UDPC_DIR/config.json"
UDPC_UNIT="/etc/systemd/system/udp-custom.service"
UDPC_EXCL_FILE="$APP_DIR/udpc_exclude"      # extra excluded UDP ports (comma list)
UDPC_URL_FILE="$APP_DIR/udpc_url"           # optional custom download URL
UDPC_DEFAULT_PORT=36712
UDPC_URLS=(
    "https://github.com/noobconner21/UDP-Custom-Script/raw/main/udp-custom-linux-amd64"
    "https://github.com/Rerechan02/UDP/raw/main/bin/udp-custom-linux-amd64"
)

elf_ok() { [[ "$(head -c4 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')" == "7f454c46" ]]; }

udpc_installed() { [[ -x "$UDPC_BIN" && -f "$UDPC_UNIT" ]]; }
udpc_running()   { systemctl is-active --quiet udp-custom 2>/dev/null; }
udpc_port()      { grep -oE '"listen"[[:space:]]*:[[:space:]]*"[^"]*"' "$UDPC_CONF" 2>/dev/null | grep -oE '[0-9]+' | tail -1; }
udpc_write_conf() {   # udpc_write_conf <port>
    cat > "$UDPC_CONF" <<UEOF
{
  "listen": ":$1",
  "stream_buffer": 33554432,
  "receive_buffer": 83886080,
  "auth": {
    "mode": "passwords"
  }
}
UEOF
    chmod 644 "$UDPC_CONF"
}

udpc_exclude_list() {   # 53, 5300 (SlowDNS) and 1194 (OpenVPN) are always excluded + the extra ports
    { echo 53; echo 5300; echo 1194; echo "$HY_DEFAULT_PORT"; hy_port; ovpn_port udp; ovpn_port xor-udp; cat "$UDPC_EXCL_FILE" 2>/dev/null | tr ',' '\n' | tr -d ' '; } \
        | awk '/^[0-9]+$/ && $1>=1 && $1<=65535 && !s[$1]++' | sort -n | paste -sd, -
}

udpc_write_unit() {
    local ex; ex="$(udpc_exclude_list)"
    cat > "$UDPC_UNIT" <<UEOF
[Unit]
Description=EYAD TECH UDP Custom
After=network.target

[Service]
User=root
Type=simple
ExecStart=$UDPC_BIN server -exclude $ex
WorkingDirectory=$UDPC_DIR/
Restart=always
RestartSec=2s
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
UEOF
    systemctl daemon-reload
}

udpc_firewall() {   # udpc_firewall open|close   (the client hops over the whole UDP range)
    command -v ufw >/dev/null 2>&1 || return 0
    ufw status 2>/dev/null | grep -q '^Status: active' || return 0
    if [[ "$1" == open ]]; then ufw_deny_amplification; ufw allow 1:65535/udp >/dev/null 2>&1
    else ufw --force delete allow 1:65535/udp >/dev/null 2>&1; fi
    return 0
}

udpc_download() {   # tries: custom URL -> $UDPC_URL -> built-in mirrors; keeps only a real ELF binary
    local tmp="$UDPC_DIR/.dl.tmp" u size; local -a list=()
    mkdir -p "$UDPC_DIR"
    # without a pin, a working binary already on this server is kept as it is
    [[ -z "$(pinned_sha udp-custom)" && -x "$UDPC_BIN" ]] && elf_ok "$UDPC_BIN" && return 0
    [[ -s "$UDPC_URL_FILE" ]] && list+=("$(head -1 "$UDPC_URL_FILE")")
    [[ -n "${UDPC_URL:-}" ]] && list+=("$UDPC_URL")
    list+=("${UDPC_URLS[@]}")
    for u in "${list[@]}"; do
        rm -f "$tmp"
        curl --proto '=https' --proto-redir '=https' -fsSL --max-time 120 -o "$tmp" "$u" || continue
        size="$(stat -c %s "$tmp" 2>/dev/null || echo 0)"
        if (( size > 200000 )) && verify_pin "$tmp" udp-custom && elf_ok "$tmp"; then
            chmod +x "$tmp"; mv -f "$tmp" "$UDPC_BIN"; echo "$u" > "$UDPC_DIR/.source"; return 0
        fi
    done
    rm -f "$tmp"; return 1
}

udpc_configure() {   # udpc_configure <port>
    mkdir -p "$UDPC_DIR"
    udpc_write_conf "$1" || return 1
    udpc_write_unit || return 1
    udpc_firewall open
}

udpc_start() {
    systemctl enable udp-custom >/dev/null 2>&1
    systemctl restart udp-custom || return 1
    sleep 3
    ovpn_nat_refresh
    [[ "$(systemctl show -p SubState --value udp-custom 2>/dev/null)" == "running" ]]
}

udpc_install() {   # udpc_install <port>
    local port="${1:-$UDPC_DEFAULT_PORT}"
    [[ "$port" == 1194 ]] && { err "UDP 1194 is reserved for OpenVPN."; return 1; }
    case "$(uname -m)" in x86_64|amd64) ;; *) err "The UDP Custom binary exists only for x86_64 (this server: $(uname -m))."; return 1 ;; esac
    mkdir -p "$UDPC_DIR"; : >> "$LOG_FILE"
    run_step "Downloading UDP Custom binary"   udpc_download   || { err "Download failed. Set a working URL with option 6, then retry."; return 1; }
    run_step "Writing config, service, firewall" udpc_configure "$port" || return 1
    run_step "Starting service"                 udpc_start      || { err "Service did not stay running:"; journalctl -u udp-custom --no-pager -n 8 2>/dev/null | sed 's/^/    /'; return 1; }
    return 0
}

udpc_auto_install() {   # used by the main installer: default port, no questions
    case "$(uname -m)" in x86_64|amd64) ;; *) echo "UDP Custom binary exists only for x86_64"; return 1 ;; esac
    ss -Hulnp "( sport = :${UDPC_DEFAULT_PORT} )" 2>/dev/null | grep -q . && { echo "UDP port ${UDPC_DEFAULT_PORT} is busy"; return 1; }
    udpc_download && udpc_configure "$UDPC_DEFAULT_PORT" && udpc_start
}

udpc_uninstall() {
    systemctl disable --now udp-custom >/dev/null 2>&1
    rm -f "$UDPC_UNIT"; rm -rf "$UDPC_DIR" "$EG_STATE/files$UDPC_DIR"; rm -f "$UDPC_EXCL_FILE" "$UDPC_URL_FILE"
    systemctl daemon-reload
    udpc_firewall close
}

udpc_do_install() {
    local port
    ui_page "UDP CUSTOM › INSTALL"
    case "$(uname -m)" in x86_64|amd64) ;; *) err "UDP Custom is x86_64 only (this server: $(uname -m))."; pause; return ;; esac
    if udp_available && ! udpc_installed; then
        confirm "Replace the unmanaged $UDP_SVC service?" || { pause; return; }
        [[ "$UDP_SVC" == "udp-custom" ]] || systemctl disable --now "$UDP_SVC" >/dev/null 2>&1
    fi
    udpc_installed && systemctl stop udp-custom >/dev/null 2>&1
    ui_in "UDP port [${UDPC_DEFAULT_PORT}]" port
    if [[ ! "$port" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then
        [[ -n "$port" ]] && warn "Invalid port: using ${UDPC_DEFAULT_PORT}."
        port="${UDPC_DEFAULT_PORT}"
    fi
    [[ "$port" == 1194 ]] && { err "UDP 1194 is reserved for OpenVPN."; pause; return; }
    if ss -Hulnp "( sport = :$port )" 2>/dev/null | grep -q .; then
        err "UDP port $port is already in use."; pause; return
    fi
    if udpc_install "$port"; then
        ok "UDP Custom running on ${port}/udp."
        ui_copyline "CLIENT" "$(get_host):1-65535@user:pass"
    fi
    pause
}

udpc_do_port() {
    local port
    udpc_installed || { err "UDP Custom is not installed."; pause; return; }
    ask_num "New listen port (UDP)" "$(udpc_port)" 1 65535 || { pause; return; }; port="$NUM"
    [[ "$port" == 1194 ]] && { err "UDP 1194 is reserved for OpenVPN."; pause; return; }
    if [[ "$port" != "$(udpc_port)" ]] && ss -Hulnp "( sport = :$port )" 2>/dev/null | grep -q .; then
        err "UDP port $port is already in use."; pause; return
    fi
    udpc_write_conf "$port"
    if udpc_start; then ok "Port changed to $port."; else err "Service failed to restart."; fi
    pause
}

udpc_do_exclude() {
    local cur v p bad=0 clean=""
    udpc_installed || { err "UDP Custom is not installed."; pause; return; }
    cur="$(cat "$UDPC_EXCL_FILE" 2>/dev/null)"
    ui_title "EXCLUDED PORTS"; ui_kv "Fixed" "53, 5300, 1194"; ui_kv "Extra" "${cur:-none}"; ui_bot
    ui_in "Extra ports (comma) [none]" v
    for p in ${v//,/ }; do
        valid_port "$p" || { bad=1; break; }
        clean+="${clean:+,}$p"
    done
    (( bad )) && { err "Invalid port list."; pause; return; }
    printf '%s' "$clean" > "$UDPC_EXCL_FILE"
    udpc_write_unit
    if udpc_start; then ok "Excluded: $(udpc_exclude_list)"; else err "Service failed to restart."; fi
    pause
}

udpc_do_url() {
    local u tmp size
    ui_page "UDP CUSTOM › DOWNLOAD URL"
    ui_title "SOURCE"; ui_kv "URL" "$(head -1 "$UDPC_URL_FILE" 2>/dev/null || echo 'built-in mirrors')"; ui_bot
    ui_in "URL [built-in]" u
    if [[ -z "$u" ]]; then rm -f "$UDPC_URL_FILE"; ok "Using built-in mirrors."; pause; return; fi
    [[ "$u" =~ ^https://[^[:space:]]+$ ]] || { err "Invalid URL (https:// only)."; pause; return; }
    mkdir -p "$UDPC_DIR"; tmp="$UDPC_DIR/.test.tmp"
    if curl --proto '=https' --proto-redir '=https' -fsSL --max-time 120 -o "$tmp" "$u" && elf_ok "$tmp" && size="$(stat -c %s "$tmp")" && (( size > 200000 )); then
        printf '%s' "$u" > "$UDPC_URL_FILE"; ok "URL saved."
    else
        err "Not a valid Linux binary. Nothing changed."
    fi
    rm -f "$tmp"; pause
}

udpc_menu() {
    local c
    while true; do
        ui_menu_page "UDP CUSTOM"
        ui_title "STATUS"
        if udpc_installed; then
            if udpc_running; then ui_check ok "running · $(udpc_port)/udp"; else ui_check fail "stopped"; fi
            ui_kv "Excluded" "$(udpc_exclude_list)"
            ui_kv "Client" "$(get_host):1-65535@user:pass"
        elif udp_available; then
            ui_check warn "external service: ${UDP_SVC}"
        else
            ui_check skip "not installed"
        fi
        ui_bot
        ui_opts "1:Install / Reinstall" "2:Restart" "3:Stop" "4:Change port" "5:Excluded ports" "6:Download URL" "7:Logs" "8:Uninstall"
        ui_select c
        case "$c" in
            1) udpc_do_install ;;
            2) if udpc_installed; then if udpc_start; then ok "Restarted."; else err "Failed to start."; fi; else err "Not installed."; fi; pause ;;
            3) if udpc_installed; then systemctl stop udp-custom && ok "Stopped."; else err "Not installed."; fi; pause ;;
            4) udpc_do_port ;;
            5) udpc_do_exclude ;;
            6) udpc_do_url ;;
            7) ui_page "UDP CUSTOM › LOGS"; journalctl -u udp-custom --no-pager -n 40 -o short 2>/dev/null | cut -c1-150 | ui_block "LOG"; pause ;;
            8) if confirm "Remove UDP Custom completely?"; then udpc_uninstall; ok "Removed."; fi; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ============================================================================
#  SLOWDNS  (dnstt: DNS tunnel -> local SSH)   client needs: NS domain + public key
#  DNS:  A   <ns-host>  -> server IP      NS  <tunnel-domain> -> <ns-host>
#  UDP 53 is redirected to 127.0.0.1:5300 where dnstt-server listens as "nobody".
# ============================================================================
SDNS_DIR="/etc/eyadtech-slowdns"
SDNS_BIN="$SDNS_DIR/dnstt-server"
SDNS_KEY="$SDNS_DIR/server.key"
SDNS_PUB="$SDNS_DIR/server.pub"
SDNS_NS_FILE="$SDNS_DIR/ns_domain"
SDNS_HOST_FILE="$SDNS_DIR/ns_host"
SDNS_BINURL_FILE="$SDNS_DIR/bin_url"
SDNS_UNIT="/etc/systemd/system/eyad-slowdns.service"
SDNS_NAT_UNIT="/etc/systemd/system/eyad-slowdns-nat.service"
SDNS_NAT_SCRIPT="/usr/local/bin/eyad-slowdns-nat"
SDNS_PORT=5300
SDNS_GO_VERSION="1.22.5"
SDNS_REPOS=("https://www.bamsoftware.com/git/dnstt.git" "https://github.com/tladesignz/dnstt")

sdns_installed() { [[ -x "$SDNS_BIN" && -f "$SDNS_UNIT" && -s "$SDNS_PUB" ]]; }
sdns_running()   { systemctl is-active --quiet eyad-slowdns 2>/dev/null; }
sdns_available() { sdns_installed && sdns_running; }
sdns_ns()        { cat "$SDNS_NS_FILE" 2>/dev/null | tr -d '[:space:]'; }
sdns_nshost()    { cat "$SDNS_HOST_FILE" 2>/dev/null | tr -d '[:space:]'; }
sdns_pub()       { cat "$SDNS_PUB" 2>/dev/null | tr -d '[:space:]'; }
ssh_port_now()   { local p; p="$(sshd -T 2>/dev/null | awk '$1=="port"{print $2; exit}')"; echo "${p:-22}"; }

sdns_bin_works() {   # sdns_bin_works <binary> : makes a throw-away key and checks the server really starts and keeps running
    local b="$1" d rc
    [[ -x "$b" ]] || return 1
    d="$(mktemp -d)"
    "$b" -gen-key -privkey-file "$d/k" -pubkey-file "$d/p" >/dev/null 2>&1 \
        || "$b" -gen-keypair -privkey-file "$d/k" -pubkey-file "$d/p" >/dev/null 2>&1
    [[ -s "$d/k" ]] || { rm -rf "$d"; return 1; }
    timeout 2 "$b" -udp 127.0.0.1:55300 -privkey-file "$d/k" test.example.com 127.0.0.1:22 >/dev/null 2>&1; rc=$?
    rm -rf "$d"
    (( rc == 124 ))     # 124 = still running when the timeout killed it = good
}

sdns_get_binary() {
    local goarch gobin tmp repo built=1 url
    case "$(uname -m)" in x86_64|amd64) goarch=amd64 ;; aarch64|arm64) goarch=arm64 ;; *) echo "unsupported CPU: $(uname -m)"; return 1 ;; esac
    mkdir -p "$SDNS_DIR"
    if [[ -s "$SDNS_BINURL_FILE" ]]; then       # 1) a prebuilt binary supplied by the owner
        url="$(head -1 "$SDNS_BINURL_FILE")"
        if curl --proto '=https' --proto-redir '=https' -fsSL --max-time 180 -o "$SDNS_BIN.tmp" "$url" && verify_pin "$SDNS_BIN.tmp" sdns && elf_ok "$SDNS_BIN.tmp" && chmod +x "$SDNS_BIN.tmp" && sdns_bin_works "$SDNS_BIN.tmp"; then
            mv -f "$SDNS_BIN.tmp" "$SDNS_BIN"; return 0
        fi
        rm -f "$SDNS_BIN.tmp"
    fi
    export DEBIAN_FRONTEND=noninteractive       # 2) build the official dnstt-server with a private Go toolchain
    apt-get install -y git ca-certificates curl tar || return 1
    gobin=/usr/local/eyad-go/go/bin/go
    if [[ ! -x "$gobin" ]]; then
        mkdir -p /usr/local/eyad-go
        local gotgz; gotgz="$(mktemp)" || return 1
        curl -fsSL --proto '=https' --max-time 600 -o "$gotgz" "https://go.dev/dl/go${SDNS_GO_VERSION}.linux-${goarch}.tar.gz" \
            && verify_pin "$gotgz" "go-$goarch" && tar -xzf "$gotgz" -C /usr/local/eyad-go
        rm -f "$gotgz"
    fi
    if [[ ! -x "$gobin" ]]; then                # fallback: distro Go
        apt-get install -y golang-go || return 1
        gobin="$(command -v go)" || return 1
    fi
    tmp="$(mktemp -d)"
    for repo in "${SDNS_REPOS[@]}"; do
        rm -rf "$tmp/src"
        GIT_TERMINAL_PROMPT=0 timeout 240 git clone "$repo" "$tmp/src" || continue
        if ( cd "$tmp/src/dnstt-server" && HOME="${HOME:-/root}" GOPATH="$tmp/gopath" GOCACHE="$tmp/gocache" GOFLAGS=-mod=mod GOPROXY="https://proxy.golang.org,direct" "$gobin" build -o "$SDNS_BIN.tmp" . ) \
           && chmod +x "$SDNS_BIN.tmp" && sdns_bin_works "$SDNS_BIN.tmp"; then built=0; break; fi
        echo "built binary from $repo does not start correctly - trying the next source"
    done
    rm -rf "$tmp"
    (( built == 0 )) || return 1
    chmod +x "$SDNS_BIN.tmp"; mv -f "$SDNS_BIN.tmp" "$SDNS_BIN"
}

sdns_gen_keys() {
    local flag
    for flag in -gen-key -gen-keypair; do      # official dnstt uses -gen-key; some forks use -gen-keypair
        rm -f "$SDNS_KEY" "$SDNS_PUB"
        "$SDNS_BIN" "$flag" -privkey-file "$SDNS_KEY" -pubkey-file "$SDNS_PUB" && [[ -s "$SDNS_KEY" && -s "$SDNS_PUB" ]] && break
    done
    [[ -s "$SDNS_KEY" && -s "$SDNS_PUB" ]] || return 1
    chown nobody:nogroup "$SDNS_KEY" "$SDNS_PUB"; chmod 600 "$SDNS_KEY"; chmod 644 "$SDNS_PUB"
    backup_mark_dirty
}

sdns_write_units() {   # sdns_write_units <ns-domain>
    local ns="$1" sp; sp="$(ssh_port_now)"
    cat > "$SDNS_UNIT" <<UEOF
[Unit]
Description=EYAD TECH SlowDNS (dnstt)
After=network.target eyad-slowdns-nat.service

[Service]
User=nobody
Group=nogroup
ExecStart=$SDNS_BIN -udp :$SDNS_PORT -privkey-file $SDNS_KEY $ns 127.0.0.1:$sp
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UEOF
    cat > "$SDNS_NAT_SCRIPT" <<'UEOF'
#!/bin/bash
# EYAD TECH - redirect external UDP/53 to the SlowDNS server (port 5300)
for ipt in iptables ip6tables; do
    command -v "$ipt" >/dev/null 2>&1 || continue
    "$ipt" -t nat -C PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null \
        || "$ipt" -t nat -I PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null
    "$ipt" -C INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null \
        || "$ipt" -I INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null
done
exit 0
UEOF
    chmod +x "$SDNS_NAT_SCRIPT"
    cat > "$SDNS_NAT_UNIT" <<UEOF
[Unit]
Description=EYAD TECH SlowDNS NAT (53 -> $SDNS_PORT)
After=network-online.target
Wants=network-online.target
Before=eyad-slowdns.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$SDNS_NAT_SCRIPT

[Install]
WantedBy=multi-user.target
UEOF
    systemctl daemon-reload
}

sdns_firewall() {   # open|close
    command -v ufw >/dev/null 2>&1 || return 0
    ufw status 2>/dev/null | grep -q '^Status: active' || return 0
    if [[ "$1" == open ]]; then ufw allow 53/udp >/dev/null 2>&1; ufw allow "${SDNS_PORT}/udp" >/dev/null 2>&1
    else ufw --force delete allow 53/udp >/dev/null 2>&1; ufw --force delete allow "${SDNS_PORT}/udp" >/dev/null 2>&1; fi
    return 0
}

sdns_start() {
    systemctl enable eyad-slowdns-nat eyad-slowdns >/dev/null 2>&1
    systemctl restart eyad-slowdns-nat || return 1
    systemctl restart eyad-slowdns || return 1
    ovpn_nat_refresh
    sleep 2
    if [[ "$(systemctl show -p SubState --value eyad-slowdns 2>/dev/null)" == "running" ]]; then return 0; fi
    journalctl -u eyad-slowdns --no-pager -n 6 -o cat >>"$LOG_FILE" 2>&1
    return 1
}

sdns_dns_check() {   # sdns_dns_check <tunnel-domain> <ns-host>   (warnings only - DNS can take time)
    local t="$1" h="$2" ip a parent pns ref good=0
    ip="$(get_ip)"
    a="$(dig +short A "$h" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | head -1)"
    if [[ "$a" == "$ip" ]]; then ok "A    $h → $ip"; else warn "A record of $h is '${a:-missing}' (must be $ip)"; good=1; fi
    parent="${t#*.}"; pns=""     # nearest parent that really is a DNS zone (vpn2.example.com is only a host, example.com is the zone)
    while [[ "$parent" == *.* ]]; do
        pns="$(dig +short NS "$parent" 2>/dev/null | head -1)"
        [[ -n "$pns" ]] && break
        parent="${parent#*.}"
    done
    ref=""
    [[ -n "$pns" ]] && ref="$(dig +norecurse +noall +authority NS "$t" @"$pns" 2>/dev/null | awk '$4=="NS"{print $5}' | head -1 | sed 's/\.$//')"
    if [[ "${ref,,}" == "${h,,}" && -n "$ref" ]]; then ok "NS   $t → $h"; else warn "NS record of $t is '${ref:-missing}' (must point to $h)"; good=1; fi
    return $good
}

sdns_records_box() {   # sdns_records_box <tunnel-domain> <ns-host>
    ui_title "DNS RECORDS (DNS only)"
    ui_kv "A name" "$2"
    ui_kv "A value" "$(get_ip)"
    ui_blank
    ui_kv "NS name" "$1"
    ui_kv "NS value" "$2"
    ui_bot
}

sdns_show_info() {
    ui_title "SLOWDNS CLIENT"
    ui_kv "DNS" "8.8.8.8 / 1.1.1.1"
    ui_kv "Login" "SSH account"
    ui_bot
    ui_copyline "NS DOMAIN" "$(sdns_ns)"
    ui_copyline "PUBLIC KEY" "$(sdns_pub)"
}

sdns_auto_install() {   # sdns_auto_install <main-domain>  -> tunnel t.<domain>, name-server tns.<domain>
    local ns="t.$1" host="tns.$1"
    valid_domain "$ns" && valid_domain "$host" || return 1
    mkdir -p "$SDNS_DIR"; chmod 755 "$SDNS_DIR"
    sdns_bin_works "$SDNS_BIN" || { rm -f "$SDNS_BIN"; sdns_get_binary || return 1; }
    [[ -s "$SDNS_KEY" && -s "$SDNS_PUB" ]] || sdns_gen_keys || return 1
    printf '%s' "$ns" > "$SDNS_NS_FILE"; printf '%s' "$host" > "$SDNS_HOST_FILE"
    backup_mark_dirty
    sdns_write_units "$ns" || return 1
    sdns_firewall open
    sdns_start
}

sdns_do_install() {
    local ns host root def dd def_ns=""
    ui_page "SLOWDNS › SETUP"
    if sdns_installed; then
        confirm "Reinstall / change domain ($(sdns_ns))? Key is kept." || return
    fi
    dd="$(get_domain)"; [[ -n "$dd" ]] && def_ns="t.${dd}"
    ui_in "Tunnel domain${def_ns:+ [$def_ns]}" ns
    ns="$(clean_domain "${ns:-$def_ns}")"
    valid_domain "$ns" || { err "Invalid domain."; pause; return; }
    if [[ -n "$dd" && ( "$ns" == "$dd" || "$dd" == *".$ns" ) ]]; then
        err "Tunnel domain must be a new sub-domain, e.g. t.${dd}"
        pause; return
    fi
    root="${ns#*.}"; def="tns.${root}"
    ui_in "NS host [$def]" host
    host="${host:-$def}"; host="${host,,}"; host="${host// /}"
    valid_domain "$host" || { err "Invalid host name."; pause; return; }
    if [[ "$host" == *".$ns" || "$host" == "$ns" ]]; then
        err "NS host must not be inside the tunnel domain."; pause; return
    fi
    sdns_records_box "$ns" "$host"
    confirm "Continue with the installation?" || { pause; return; }
    if ss -Hulnp "( sport = :53 )" 2>/dev/null | grep -vE '127\.0\.0\.(53|54)' | grep -q .; then
        warn "Another program on public UDP 53 will lose external queries."
    fi
    : >> "$LOG_FILE"; mkdir -p "$SDNS_DIR"; chmod 755 "$SDNS_DIR"
    if ! sdns_bin_works "$SDNS_BIN"; then
        rm -f "$SDNS_BIN"
        run_step "Getting dnstt-server (1-3 min)" sdns_get_binary || { err "Could not get dnstt-server. See $LOG_FILE"; pause; return; }
    fi
    if [[ ! -s "$SDNS_KEY" || ! -s "$SDNS_PUB" ]]; then
        run_step "Generating key pair" sdns_gen_keys || { err "Key generation failed."; tail -n 5 "$LOG_FILE" | ui_block "LOG"; pause; return; }
    fi
    printf '%s' "$ns" > "$SDNS_NS_FILE"; printf '%s' "$host" > "$SDNS_HOST_FILE"
    backup_mark_dirty
    run_step "Writing services (dnstt + 53→${SDNS_PORT} NAT)" sdns_write_units "$ns" || { pause; return; }
    run_step "Opening firewall (UDP 53 / ${SDNS_PORT})" sdns_firewall open || true
    run_step "Starting SlowDNS" sdns_start || { err "Service failed."; journalctl -u eyad-slowdns --no-pager -n 8 2>/dev/null | ui_block "LOG"; pause; return; }
    ok "SlowDNS is running."
    sdns_show_info
    sdns_dns_check "$ns" "$host"
    pause
}

sdns_do_uninstall() {
    local ipt
    systemctl disable --now eyad-slowdns eyad-slowdns-nat >/dev/null 2>&1
    for ipt in iptables ip6tables; do
        command -v "$ipt" >/dev/null 2>&1 || continue
        while "$ipt" -t nat -D PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null; do :; done
        while "$ipt" -D INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null; do :; done
    done
    rm -f "$SDNS_UNIT" "$SDNS_NAT_UNIT" "$SDNS_NAT_SCRIPT"; rm -rf "$SDNS_DIR"
    systemctl daemon-reload; sdns_firewall close
    backup_mark_dirty
}

sdns_menu() {
    local c u
    while true; do
        ui_menu_page "SLOWDNS"
        ui_title "STATUS"
        if sdns_installed; then
            if sdns_running; then ui_check ok "running → SSH :$(ssh_port_now)"; else ui_check fail "stopped"; fi
            ui_kv "Tunnel" "$(sdns_ns)"
            ui_kv "NS host" "$(sdns_nshost)"
        else
            ui_check skip "not installed"
        fi
        ui_bot
        ui_opts "1:Install / Change domain" "2:Show client info" "3:Restart" "4:Stop" "5:Check DNS records" "6:Prebuilt binary URL" "7:Logs" "8:Uninstall"
        ui_select c
        case "$c" in
            1) sdns_do_install ;;
            2) if sdns_installed; then ui_page "SLOWDNS › CLIENT"; sdns_show_info; else err "Not installed."; fi; pause ;;
            3) if sdns_installed; then if sdns_start; then ok "Restarted."; else err "Failed to start."; fi; else err "Not installed."; fi; pause ;;
            4) if sdns_installed; then systemctl stop eyad-slowdns && ok "Stopped."; else err "Not installed."; fi; pause ;;
            5) if sdns_installed; then ui_page "SLOWDNS › DNS CHECK"; sdns_records_box "$(sdns_ns)" "$(sdns_nshost)"; sdns_dns_check "$(sdns_ns)" "$(sdns_nshost)"; else err "Not installed."; fi; pause ;;
            6) ui_page "SLOWDNS › PREBUILT BINARY"
               ui_in "URL [build from source]" u
               mkdir -p "$SDNS_DIR"
               if [[ -z "$u" ]]; then rm -f "$SDNS_BINURL_FILE"; ok "Will build from source."
               elif [[ "$u" =~ ^https://[^[:space:]]+$ ]]; then printf '%s' "$u" > "$SDNS_BINURL_FILE"; ok "Saved."
               else err "Invalid URL (https:// only)."; fi
               pause ;;
            7) ui_page "SLOWDNS › LOGS"; journalctl -u eyad-slowdns --no-pager -n 40 -o short 2>/dev/null | cut -c1-150 | ui_block "LOG"; pause ;;
            8) if confirm "Remove SlowDNS completely (keys included)?"; then sdns_do_uninstall; ok "Removed."; fi; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}


# ============================================================================
#  OPENVPN  (XOR-patched 2.6, UDP 1194 + TCP 1194) - login = SSH accounts (PAM)
#  Built from source with the Tunnelblick "scramble" patch and --disable-dco.
#  Keys and scramble settings live in $APP_DIR/openvpn so backups include them.
# ============================================================================
OVPN_PKI="$APP_DIR/openvpn"
OVPN_DIR="/etc/openvpn/server"
OVPN_PAM="/etc/pam.d/eyad-openvpn"
OVPN_NAT_SCRIPT="/usr/local/bin/eyad-openvpn-nat"
OVPN_NAT_UNIT="/etc/systemd/system/eyad-openvpn-nat.service"
OVPN_UNIT="/etc/systemd/system/eyad-openvpn@.service"
OVPN_SYSCTL="/etc/sysctl.d/99-eyad-openvpn.conf"
OVPN_NET_UDP="10.8.0.0"
OVPN_NET_TCP="10.9.0.0"
OVPN_PORT=1194
OVPN_VER="${OVPN_VER:-}"                     # empty = automatic (optional pin)
OVPN_PATCH_VERS="${OVPN_PATCH_VERS:-2.6.24 2.6.23 2.6.22 2.6.21 2.6.20 2.6.19 2.6.18 2.6.17 2.6.16 2.6.15 2.6.14 2.6.13 2.6.12}"   # newest first
OVPN_PATCH_VERS_25="${OVPN_PATCH_VERS_25:-2.5.11 2.5.10 2.5.9 2.5.8 2.5.7 2.5.6 2.5.5 2.5.4 2.5.3 2.5.2 2.5.1}"   # Ubuntu 22.04 line, newest first
OVPN_PATCH_VERS_24="${OVPN_PATCH_VERS_24:-2.4.12 2.4.11 2.4.10 2.4.9 2.4.8 2.4.7}"   # Ubuntu 20.04 line, newest first
OVPN_BIN="/usr/local/sbin/openvpn"            # outside apt: upgrades never overwrite it
OVPN_LIB="/usr/local/lib/eyad-openvpn"        # PAM plugin + build version
OVPN_MARK="$OVPN_PKI/.enabled"                # travels inside backups
OVPN_STOCK="$OVPN_LIB/stock"                  # set when Ubuntu's own openvpn is used (no scramble)
OVPN_PATCH_INDEX="https://api.github.com/repos/Tunnelblick/Tunnelblick/contents/third_party/sources/openvpn"
OVPN_MODE_FILE="$OVPN_PKI/scramble_mode"
OVPN_KEY_FILE="$OVPN_PKI/xor.pass"
# older releases of this panel used a second scramble build (cleaned up on upgrade)
OVPN_OLD_XOR_HOME="/usr/local/eyad-openvpn-xor"
OVPN_OLD_XOR_UNIT="/etc/systemd/system/eyad-ovpn-xor@.service"
# TLS + HTTP payload front for OpenVPN TCP (ports travel inside backups)
OVPN_BRIDGE_ENV="$OVPN_PKI/bridge.env"
OVPN_BRIDGE_OFF="$OVPN_PKI/.bridge_off"
OVPN_STUNNEL_CONF="$OVPN_PKI/stunnel.conf"
OVPN_PROXY_BIN="/usr/local/bin/eyad-ovpn-proxy.py"
OVPN_PROXY_UNIT="/etc/systemd/system/eyad-ovpn-proxy.service"
OVPN_SSL_UNIT="/etc/systemd/system/eyad-ovpn-ssl.service"

ovpn_installed() { [[ -f "$OVPN_DIR/eyad-udp.conf" && -f "$OVPN_DIR/eyad-tcp.conf" ]]; }
ovpn_modern()    { [[ -f "$OVPN_MARK" && -x "$OVPN_BIN" ]] && ovpn_installed; }
ovpn_port()      { awk '$1=="port"{print $2; exit}' "$OVPN_DIR/eyad-$1.conf" 2>/dev/null; }   # udp|tcp
ovpn_unit()      { if ovpn_modern; then echo "eyad-openvpn@$1"; else echo "openvpn-server@eyad-$1"; fi; }
ovpn_running()   { systemctl is-active --quiet "$(ovpn_unit "$1")" 2>/dev/null; }

# SlowDNS / UDP Custom add NAT rules of their own: keep the VPN exceptions on top
ovpn_nat_refresh() { ovpn_installed && systemctl restart eyad-openvpn-nat >/dev/null 2>&1; return 0; }

# ------------------------------ SCRAMBLE SETTINGS ---------------------------
ovpn_valid_mode() { case "$1" in obfuscate|xormask|xorptrpos|reverse|off) return 0 ;; *) return 1 ;; esac; }
ovpn_valid_key()  { [[ "$1" =~ ^[A-Za-z0-9._~!@%^+=:-]{8,64}$ ]]; }   # no spaces, quotes, # ; or backslash
ovpn_rand_key()   { openssl rand -hex 16; }
ovpn_mode() { local m; m="$(cat "$OVPN_MODE_FILE" 2>/dev/null)"; ovpn_valid_mode "$m" && echo "$m" || echo obfuscate; }
ovpn_key()  { cat "$OVPN_KEY_FILE" 2>/dev/null; }

ovpn_save_scramble() {   # ovpn_save_scramble <mode> <key>
    ovpn_valid_mode "$1" && ovpn_valid_key "$2" || return 1
    mkdir -p "$OVPN_PKI" && chmod 700 "$OVPN_PKI" || return 1
    ( umask 077; printf '%s\n' "$1" > "$OVPN_MODE_FILE" && printf '%s\n' "$2" > "$OVPN_KEY_FILE" ) || return 1
    backup_mark_dirty
}

ovpn_stock() { [[ -f "$OVPN_STOCK" ]]; }

ovpn_scramble_line() {   # identical on server and client; empty when mode is off
    ovpn_stock && return 0
    case "$(ovpn_mode)" in
        obfuscate) echo "scramble obfuscate $(ovpn_key)" ;;
        xormask)   echo "scramble xormask $(ovpn_key)" ;;
        xorptrpos) echo "scramble xorptrpos" ;;
        reverse)   echo "scramble reverse" ;;
    esac
}

# ---------------------------------- BUILD -----------------------------------
ovpn_ubuntu() { . /etc/os-release 2>/dev/null; echo "${VERSION_ID:-unknown}"; }

ovpn_series() {     # -> 2.4 | 2.5 | 2.6 : the OpenVPN line this server needs
    # 1) the OpenVPN binary already on the server  2) apt's candidate  3) the Ubuntu release
    local v
    v="$(openvpn --version 2>/dev/null | head -1)"
    [[ "$v" =~ ^OpenVPN\ (2\.[0-9]+)\. ]] && { echo "${BASH_REMATCH[1]}"; return; }
    v="$(apt-cache policy openvpn 2>/dev/null | awk '/Candidate:/{print $2; exit}')"
    [[ "$v" =~ ^(2\.[0-9]+)\. ]] && { echo "${BASH_REMATCH[1]}"; return; }
    case "$(ovpn_ubuntu)" in
        20.04) echo 2.4 ;;
        22.04) echo 2.5 ;;
        *)     echo 2.6 ;;
    esac
}

ovpn_candidates() { # ovpn_candidates <series> -> versions to try, newest first (a pinned OVPN_VER wins)
    [[ -n "$OVPN_VER" ]] && { echo "$OVPN_VER"; return; }
    local list published
    case "$1" in
        2.4) list="$OVPN_PATCH_VERS_24" ;;
        2.5) list="$OVPN_PATCH_VERS_25" ;;
        *)   list="$OVPN_PATCH_VERS" ;;
    esac
    # also try whatever Tunnelblick publishes today (best effort: the fixed list still works offline)
    published="$(curl -fsSL --connect-timeout 10 --max-time 20 "$OVPN_PATCH_INDEX" 2>/dev/null |
                 grep -oE "\"openvpn-${1//./\\.}\.[0-9]+\"" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
    # shellcheck disable=SC2086
    printf '%s\n' $list $published | grep . | sort -rVu | tr '\n' ' '
}

ovpn_binary_ok() {   # the binary must accept every scramble mode (parse test, opens nothing)
    local bin="$1" m
    for m in "obfuscate testkey123" "xormask testkey123" "xorptrpos" "reverse"; do
        # shellcheck disable=SC2086
        "$bin" --scramble $m --version 2>&1 | grep -q '^OpenVPN 2\.' || return 1
    done
}

ovpn_have_ver() {   # version of the working build already on this server (empty = none)
    [[ -x "$OVPN_BIN" && -f "$OVPN_LIB/auth-pam.so" ]] && ovpn_binary_ok "$OVPN_BIN" && cat "$OVPN_LIB/version" 2>/dev/null
}

ovpn_packages() {
    local -a pk=(build-essential pkg-config patch curl ca-certificates openssl iptables
                 libssl-dev libpam0g-dev liblz4-dev liblzo2-dev libcap-ng-dev)
    DEBIAN_FRONTEND=noninteractive apt-get install -y "${pk[@]}" \
        || { apt-get update -y && DEBIAN_FRONTEND=noninteractive apt-get install -y "${pk[@]}"; }
}

ovpn_fetch_source() {   # ovpn_fetch_source <version> <out.tar.gz>
    curl -fsSL --connect-timeout 15 --max-time 300 -o "$2" "https://swupdate.openvpn.org/community/releases/openvpn-$1.tar.gz" ||
    curl -fsSL --connect-timeout 15 --max-time 300 -o "$2" "https://github.com/OpenVPN/openvpn/releases/download/v$1/openvpn-$1.tar.gz"
}

ovpn_patch_source() {   # ovpn_patch_source <series> [installed-version]  (run inside <tmp>) -> OVPN_SEL
    # newest first: a version is chosen only if its tarball AND all 5 patch parts download and apply
    local v p base cand ref got have="${2:-}"
    OVPN_SEL=""
    cand="$(ovpn_candidates "$1")"
    for v in $cand; do
        if [[ "$v" == "$have" ]]; then OVPN_SEL="$v"; return 0; fi   # nothing newer works: keep it
        rm -rf "openvpn-$v" patches src.tar.gz; mkdir patches || return 1
        got=0
        for ref in main master; do      # "main" is current; "master" still holds older releases
            base="https://raw.githubusercontent.com/Tunnelblick/Tunnelblick/$ref/third_party/sources/openvpn/openvpn-$v/patches"
            got=1
            for p in 02:a 03:b 04:c 05:d 06:e; do
                curl -fsSL --connect-timeout 15 --max-time 60 -o "patches/${p%:*}.diff" \
                    "$base/${p%:*}-tunnelblick-openvpn_xorpatch-${p#*:}.diff" || { got=0; break; }
                [[ -s "patches/${p%:*}.diff" ]] && grep -q '^+++ ' "patches/${p%:*}.diff" && grep -q '^@@ ' "patches/${p%:*}.diff" \
                    || { got=0; break; }
            done
            (( got )) && break
        done
        (( got )) || { echo "OpenVPN $v: XOR patch set not available"; continue; }
        { ovpn_fetch_source "$v" src.tar.gz && [[ -s src.tar.gz ]]; } || { echo "OpenVPN $v: source not available"; continue; }
        tar -xzf src.tar.gz && [[ -d "openvpn-$v" ]] || { echo "OpenVPN $v: bad source archive"; continue; }
        for p in patches/*.diff; do
            patch -d "openvpn-$v" -p1 --forward --batch < "$p" || { echo "OpenVPN $v: patch does not apply"; continue 2; }
        done
        echo "Selected OpenVPN $v with its Tunnelblick XOR patch set"
        OVPN_SEL="$v"; return 0
    done
    echo "No OpenVPN $1.x version with a complete, applying XOR patch set was found"
    return 1
}

ovpn_use_stock() {   # fallback: Ubuntu's own openvpn (UDP + TCP work, scramble is off)
    local bin=/usr/sbin/openvpn plugin ver
    if [[ ! -x "$bin" ]] || ! dpkg -s openvpn >/dev/null 2>&1; then
        DEBIAN_FRONTEND=noninteractive apt-get install -y openvpn \
            || { apt-get update -y && DEBIAN_FRONTEND=noninteractive apt-get install -y openvpn; } || return 1
    fi
    plugin="$(dpkg -L openvpn 2>/dev/null | grep -m1 '/openvpn-plugin-auth-pam\.so$')"
    [[ -x "$bin" && -f "$plugin" ]] || { echo "Stock openvpn or its PAM plugin is missing"; return 1; }
    ver="$("$bin" --version 2>/dev/null | awk 'NR==1{print $2}')"
    mkdir -p "$OVPN_LIB" "$(dirname "$OVPN_BIN")" &&
    ln -sfn "$bin" "$OVPN_BIN" && ln -sfn "$plugin" "$OVPN_LIB/auth-pam.so" &&
    echo "$ver" > "$OVPN_LIB/version" && touch "$OVPN_STOCK" || return 1
    echo "Using Ubuntu's OpenVPN $ver WITHOUT scramble (XOR build unavailable)"
}

ovpn_build() {   # patched build first; a new install that cannot build falls back to stock OpenVPN
    ovpn_build_xor && return 0
    [[ -n "$OVPN_VER" ]] && return 1          # a pinned version was asked for: do not substitute
    ovpn_use_stock
}

ovpn_build_xor() {   # nothing on the system changes unless the whole build and its test pass
    local tmp ok=1 have first series cand
    series="$(ovpn_series)"; cand="$(ovpn_candidates "$series")"
    echo "Ubuntu $(ovpn_ubuntu) · OpenVPN $series line · Tunnelblick scramble patch"
    have="$(ovpn_have_ver)"
    read -r first _ <<< "$cand"
    [[ -n "$have" && "$have" == "$first" ]] && return 0
    ovpn_packages || return 1
    tmp="$(mktemp -d)" || return 1
    (
        cd "$tmp" || exit 1
        if ! ovpn_patch_source "$series" "$have"; then
            [[ -n "$have" && -z "$OVPN_VER" ]] && { echo "Keeping the installed OpenVPN $have"; exit 0; }
            exit 1
        fi
        [[ "$OVPN_SEL" == "$have" ]] && exit 0
        cd "openvpn-$OVPN_SEL" || exit 1
        local -a cfg=(--enable-lzo --enable-lz4 --sysconfdir=/etc/openvpn)
        [[ "$series" == 2.6 ]] && cfg=(--disable-dco "${cfg[@]}")     # DCO option exists from 2.6 on
        ./configure "${cfg[@]}" || exit 1
        make -j"$(nproc)" || make || exit 1
        ovpn_binary_ok "$PWD/src/openvpn/openvpn" || { echo "Built binary rejects 'scramble'"; exit 1; }
        mkdir -p "$OVPN_LIB" "$(dirname "$OVPN_BIN")" &&
        rm -f "$OVPN_LIB/auth-pam.so" &&      # may be a link to the stock plugin
        install -m 644 src/plugins/auth-pam/.libs/openvpn-plugin-auth-pam.so "$OVPN_LIB/auth-pam.so" &&
        install -m 755 src/openvpn/openvpn "$OVPN_BIN.new" &&
        mv -f "$OVPN_BIN.new" "$OVPN_BIN" &&
        echo "$OVPN_SEL" > "$OVPN_LIB/version" &&
        rm -f "$OVPN_STOCK"
    ) && ok=0
    rm -rf "$tmp"
    return "$ok"
}

# --------------------------------- CONFIG -----------------------------------
ovpn_make_keys() {   # idempotent: existing keys are kept, so old client files stay valid
    mkdir -p "$OVPN_PKI" && chmod 700 "$OVPN_PKI" || return 1
    [[ -s "$OVPN_PKI/ca.crt" && -s "$OVPN_PKI/server.crt" && -s "$OVPN_PKI/server.key" && -s "$OVPN_PKI/tc.key" ]] && return 0
    (
        umask 077
        cd "$OVPN_PKI" || exit 1
        openssl ecparam -genkey -name prime256v1 -noout -out ca.key &&
        openssl req -x509 -new -key ca.key -sha256 -days 3650 -subj "/CN=EYAD TECH CA" -out ca.crt &&
        openssl ecparam -genkey -name prime256v1 -noout -out server.key &&
        openssl req -new -key server.key -subj "/CN=eyad-server" -out server.csr &&
        printf 'basicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyAgreement\nextendedKeyUsage=serverAuth\n' > server.ext &&
        openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -sha256 -days 3650 -extfile server.ext -out server.crt &&
        rm -f server.csr server.ext &&
        { "$OVPN_BIN" --genkey secret tc.key || "$OVPN_BIN" --genkey --secret tc.key; }
    )
}

ovpn_write_pam() {   # only normal panel accounts (uid >= 1000); expiry and lock are enforced
    mkdir -p "$(dirname "$OVPN_PAM")"
    cat > "$OVPN_PAM" <<'EOF'
auth    requisite pam_succeed_if.so uid >= 1000 quiet
auth    required  pam_unix.so
account required  pam_unix.so
EOF
    chmod 644 "$OVPN_PAM"
}

ovpn_write_server() {   # ovpn_write_server <udp|tcp>
    local proto="$1" p net dev out="$OVPN_DIR/eyad-$1.conf"
    if [[ "$proto" == udp ]]; then p=udp; net="$OVPN_NET_UDP"; dev=eyadtun0
    else p=tcp-server; net="$OVPN_NET_TCP"; dev=eyadtun1; fi
    mkdir -p "$OVPN_DIR"
    cat > "$out" <<EOF
# generated by EYAD TECH
port $OVPN_PORT
proto $p
dev $dev
dev-type tun
ca $OVPN_PKI/ca.crt
cert $OVPN_PKI/server.crt
key $OVPN_PKI/server.key
tls-crypt $OVPN_PKI/tc.key
dh none
ecdh-curve prime256v1
tls-version-min 1.2
cipher AES-256-GCM
ignore-unknown-option data-ciphers
data-ciphers AES-256-GCM:AES-128-GCM
auth SHA256
plugin $OVPN_LIB/auth-pam.so eyad-openvpn
verify-client-cert none
username-as-common-name
topology subnet
server $net 255.255.255.0
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 1.1.1.1"
push "dhcp-option DNS 8.8.8.8"
keepalive 10 120
tun-mtu 1420
mssfix 1360
sndbuf 393216
rcvbuf 393216
push "sndbuf 393216"
push "rcvbuf 393216"
user nobody
group nogroup
persist-key
persist-tun
status /run/eyad-openvpn-$proto.status 10
status-version 2
verb 3
EOF
    [[ "$proto" == udp ]] && printf 'explicit-exit-notify 1\nfast-io\n' >> "$out"
    ovpn_scramble_line >> "$out"
    chmod 600 "$out"
}

ovpn_tune_confs() {   # upgrade: add the new options to existing configs; port, keys, scramble stay as they are
    ovpn_installed || return 0
    local p f line bak changed
    for p in udp tcp; do
        f="$OVPN_DIR/eyad-$p.conf"; changed=0
        bak="$(mktemp)" && cp -a "$f" "$bak" || return 1
        local -a want=('tun-mtu 1420' 'mssfix 1360' 'sndbuf 393216' 'rcvbuf 393216' 'push "sndbuf 393216"' 'push "rcvbuf 393216"')
        [[ "$p" == udp ]] && want+=('fast-io')
        want+=("status /run/eyad-openvpn-$p.status 10" 'status-version 2')   # live sessions, no management socket
        for line in "${want[@]}"; do
            grep -qxF -- "$line" "$f" && continue
            [[ -z "$(tail -c1 "$f")" ]] || echo >> "$f"
            echo "$line" >> "$f"; changed=1
        done
        if (( changed )); then
            if ! ovpn_config_ok "$p"; then cp -a "$bak" "$f"; rm -f "$bak"; return 1; fi
            if ovpn_running "$p"; then
                if ! { systemctl restart "$(ovpn_unit "$p")" && sleep 3 && ovpn_running "$p"; }; then
                    cp -a "$bak" "$f"; rm -f "$bak"; systemctl restart "$(ovpn_unit "$p")"; return 1
                fi
            fi
        fi
        rm -f "$bak"
    done
    return 0
}

ovpn_config_ok() {   # ovpn_config_ok <udp|tcp> : option parse test before any restart
    ovpn_modern || return 0
    "$OVPN_BIN" --config "$OVPN_DIR/eyad-$1.conf" --version 2>&1 | grep -q '^OpenVPN '
}

ovpn_write_unit() {
    mkdir -p "$(dirname "$OVPN_UNIT")"
    cat > "$OVPN_UNIT" <<EOF
[Unit]
Description=EYAD TECH OpenVPN XOR (%i $OVPN_PORT)
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=300
StartLimitBurst=5

[Service]
WorkingDirectory=$OVPN_DIR
ExecStart=$OVPN_BIN --suppress-timestamps --config $OVPN_DIR/eyad-%i.conf
Restart=always
RestartSec=3
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
}

ovpn_write_nat() {
    mkdir -p "$(dirname "$OVPN_SYSCTL")"
    echo 'net.ipv4.ip_forward=1' > "$OVPN_SYSCTL"
    sysctl -q -w net.ipv4.ip_forward=1 || return 1
    cat > "$OVPN_NAT_SCRIPT" <<EOF
#!/bin/bash
# EYAD TECH - routing rules for OpenVPN clients ("up" or "down")
dev="\$(ip route show default | awk '{print \$5; exit}')"
for net in $OVPN_NET_UDP/24 $OVPN_NET_TCP/24 10.10.0.0/24 10.11.0.0/24; do
    while iptables -t nat -D PREROUTING -s "\$net" -j ACCEPT 2>/dev/null; do :; done
    while iptables -t nat -D POSTROUTING -s "\$net" -j MASQUERADE -o "\$dev" 2>/dev/null; do :; done
    while iptables -D FORWARD -s "\$net" -j ACCEPT 2>/dev/null; do :; done
    while iptables -D FORWARD -d "\$net" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null; do :; done
    [[ "\$1" == down ]] && continue
    # first rule: VPN client DNS/UDP must not be caught by the SlowDNS / UDP Custom redirects
    iptables -t nat -I PREROUTING 1 -s "\$net" -j ACCEPT || exit 1
    iptables -t nat -A POSTROUTING -s "\$net" -j MASQUERADE -o "\$dev" || exit 1
    iptables -I FORWARD 1 -s "\$net" -j ACCEPT || exit 1
    iptables -I FORWARD 1 -d "\$net" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT || exit 1
done
# UDP $OVPN_PORT aimed at this server is OpenVPN's: no DNAT / REDIRECT may take it
while iptables -t nat -D PREROUTING -p udp --dport $OVPN_PORT -m addrtype --dst-type LOCAL -j ACCEPT 2>/dev/null; do :; done
if [[ "\$1" != down ]]; then
    iptables -t nat -I PREROUTING 1 -p udp --dport $OVPN_PORT -m addrtype --dst-type LOCAL -j ACCEPT || exit 1
fi
exit 0
EOF
    chmod +x "$OVPN_NAT_SCRIPT"
    cat > "$OVPN_NAT_UNIT" <<EOF
[Unit]
Description=EYAD TECH OpenVPN NAT
After=network-online.target ufw.service eyad-slowdns-nat.service udp-custom.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$OVPN_NAT_SCRIPT up
ExecStop=$OVPN_NAT_SCRIPT down

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable eyad-openvpn-nat && systemctl restart eyad-openvpn-nat
}

ovpn_firewall() {   # ovpn_firewall open|close <udp-port> <tcp-port>
    command -v ufw >/dev/null 2>&1 || return 0
    if [[ "$1" == open ]]; then ufw allow "$2/udp" && ufw allow "$3/tcp"
    else ufw --force delete allow "$2/udp"; ufw --force delete allow "$3/tcp"; fi
    return 0
}

ovpn_start() {   # (re)start BOTH instances and confirm they stay up
    local p
    for p in udp tcp; do
        ovpn_config_ok "$p" || { echo "eyad-$p.conf failed the option test"; return 1; }
        systemctl reset-failed "$(ovpn_unit "$p")" 2>/dev/null
        systemctl enable "$(ovpn_unit "$p")" && systemctl restart "$(ovpn_unit "$p")" || return 1
    done
    sleep 3
    ovpn_running udp && ovpn_running tcp
}

ovpn_client_text() {   # ovpn_client_text <udp|tcp>
    cat <<EOF
client
dev tun
proto $1
remote $(get_host) $OVPN_PORT
resolv-retry infinite
nobind
persist-key
persist-tun
tun-mtu 1420
mssfix 1360
sndbuf 393216
rcvbuf 393216
remote-cert-tls server
auth-user-pass
setenv CLIENT_CERT 0
cipher AES-256-GCM
ignore-unknown-option data-ciphers
data-ciphers AES-256-GCM:AES-128-GCM
auth SHA256
verb 3
$(ovpn_scramble_line)
<ca>
$(cat "$OVPN_PKI/ca.crt")
</ca>
<tls-crypt>
$(cat "$OVPN_PKI/tc.key")
</tls-crypt>
EOF
}

ovpn_client_file() { echo "$EXPORT_DIR/client-$1-$OVPN_PORT.ovpn"; }

ovpn_export() {
    local p
    for p in udp tcp; do save_export "$(ovpn_client_file "$p")" "$(ovpn_client_text "$p")" || return 1; done
    ovpn_bridge_on || return 0
    save_export "$(ovpn_ssl_client_file)" "$(ovpn_ssl_client_text)"
}

ovpn_udpc_refresh() {   # rewrite UDP Custom's exclude list, then put our rules back on top
    if udpc_installed; then udpc_write_unit; udpc_start >/dev/null 2>&1 || warn "UDP Custom did not restart (menu → 6)."; fi
    ovpn_nat_refresh
}

# ------------------------------ APPLY / ROLLBACK ----------------------------
ovpn_all_units() { echo eyad-openvpn@udp eyad-openvpn@tcp openvpn-server@eyad-udp openvpn-server@eyad-tcp eyad-ovpn-xor@udp eyad-ovpn-xor@tcp; }

ovpn_stop_all() { local u; for u in $(ovpn_all_units); do systemctl disable --now "$u" >/dev/null 2>&1; done; return 0; }

ovpn_snapshot() {   # ovpn_snapshot <dir> : configs, scramble settings and the running units
    local f u
    for f in "$OVPN_DIR"/eyad-*.conf "$OVPN_MODE_FILE" "$OVPN_KEY_FILE" "$OVPN_MARK"; do
        [[ -f "$f" ]] && cp -a --parents "$f" "$1/"
    done
    for u in $(ovpn_all_units); do systemctl is-active --quiet "$u" 2>/dev/null && echo "$u" >> "$1/active"; done
    return 0
}

ovpn_rollback() {   # ovpn_rollback <dir>
    local u
    ovpn_stop_all
    rm -f "$OVPN_DIR"/eyad-*.conf "$OVPN_MODE_FILE" "$OVPN_KEY_FILE" "$OVPN_MARK"
    for u in "$OVPN_DIR" "$OVPN_PKI"; do
        [[ -d "$1$u" ]] && { mkdir -p "$u"; cp -a "$1$u/." "$u/"; }
    done
    [[ -f "$1/active" ]] || return 0
    while read -r u; do systemctl enable "$u" >/dev/null 2>&1; systemctl restart "$u" >/dev/null 2>&1; done < "$1/active"
}

ovpn_cleanup_legacy() {   # remove the old second build and its client files after a good upgrade
    local p port
    for p in udp tcp; do
        systemctl disable --now "openvpn-server@eyad-$p" "eyad-ovpn-xor@$p" >/dev/null 2>&1
        port="$(ovpn_port "xor-$p")"
        if [[ -n "$port" && "$port" != "$OVPN_PORT" ]] && command -v ufw >/dev/null 2>&1; then
            ufw --force delete allow "$port/$p" >/dev/null 2>&1
        fi
        rm -f "$OVPN_DIR/eyad-xor-$p.conf" "$EXPORT_DIR/eyad-xor-$p.ovpn" "$EXPORT_DIR/eyad-$p.ovpn"
    done
    rm -f "$OVPN_OLD_XOR_UNIT"; rm -rf "$OVPN_OLD_XOR_HOME"
    systemctl daemon-reload
}

ovpn_auto_xor_setup() {   # called once from full_install: OpenVPN XOR 1194 out-of-the-box, no menu needed
    local saved_t=$STEP_T saved_n=$STEP_N rc
    STEP_T=0
    ovpn_apply obfuscate "$(ovpn_rand_key)"
    rc=$?
    STEP_T=$saved_t; STEP_N=$saved_n
    return $rc
}

ovpn_apply() {   # ovpn_apply <mode> <key> : build first, switch over, roll back on failure
    local mode="$1" key="$2" snap oldu oldt
    run_step "Installing OpenVPN (XOR build, auto version)" ovpn_build || return 1
    run_step "Keys and certificate"               ovpn_make_keys || return 1
    snap="$(mktemp -d)" || return 1
    ovpn_snapshot "$snap"
    oldu="$(ovpn_port udp)"; oldt="$(ovpn_port tcp)"
    ovpn_stop_all
    if ! { run_step "Saving scramble settings"       ovpn_save_scramble "$mode" "$key" &&
           run_step "Login rules (SSH accounts)"     ovpn_write_pam &&
           run_step "Service unit"                   ovpn_write_unit &&
           run_step "UDP $OVPN_PORT server config"   ovpn_write_server udp &&
           run_step "TCP $OVPN_PORT server config"   ovpn_write_server tcp &&
           touch "$OVPN_MARK" &&
           run_step "Routing (NAT)"                  ovpn_write_nat &&
           run_step "Opening firewall port"          ovpn_firewall open "$OVPN_PORT" "$OVPN_PORT" &&
           run_step "Starting UDP + TCP"             ovpn_start; }; then
        journalctl -u eyad-openvpn@udp -u eyad-openvpn@tcp --no-pager -n 12 -o cat 2>/dev/null | cut -c1-110 | sed "s/^/$M      /"
        ovpn_rollback "$snap"; rm -rf "$snap"
        if ! ovpn_installed; then   # first install failed: leave no rules behind
            systemctl disable --now eyad-openvpn-nat >/dev/null 2>&1
            ovpn_firewall close "$OVPN_PORT" "$OVPN_PORT" >/dev/null 2>&1
        fi
        ovpn_udpc_refresh
        return 1
    fi
    rm -rf "$snap"
    # close ports of an earlier custom setup
    if command -v ufw >/dev/null 2>&1; then
        [[ -n "$oldu" && "$oldu" != "$OVPN_PORT" ]] && ufw --force delete allow "$oldu/udp" >/dev/null 2>&1
        [[ -n "$oldt" && "$oldt" != "$OVPN_PORT" ]] && ufw --force delete allow "$oldt/tcp" >/dev/null 2>&1
    fi
    ovpn_cleanup_legacy
    ovpn_udpc_refresh
    ovpn_export || warn "Could not write the client files."
    ovpn_stock && warn "XOR build unavailable: OpenVPN runs WITHOUT scramble (retry: menu → 8 → 1)."
    run_step "OpenVPN SSL + Payload ports"     ovpn_bridge_apply || warn "SSL/Payload ports not set up (menu → 8 → 8)."
    return 0
}

ovpn_restore() {   # after a restore: rebuild and start OpenVPN if the backup had it
    [[ -f "$OVPN_MARK" ]] || return 0
    local key; key="$(ovpn_key)"
    ovpn_valid_key "$key" || key="$(ovpn_rand_key)"
    [[ -c /dev/net/tun ]] || { warn "OpenVPN not restored: TUN device is not available."; return 1; }
    info "Restoring OpenVPN (compiling takes several minutes)..."
    STEP_T=0
    if ovpn_apply "$(ovpn_mode)" "$key"; then ok "OpenVPN UDP + TCP $OVPN_PORT restored (same keys and scramble)."
    else warn "OpenVPN was not restored (menu → 8 → 1)."; return 1; fi
}

ovpn_remove_services() {
    local u t p
    u="$(ovpn_port udp)"; t="$(ovpn_port tcp)"
    ovpn_bridge_remove
    ovpn_stop_all
    systemctl disable --now eyad-openvpn-nat >/dev/null 2>&1
    [[ -n "$u" && -n "$t" ]] && ovpn_firewall close "$u" "$t" >/dev/null 2>&1
    ovpn_cleanup_legacy
    for p in udp tcp; do rm -f "$OVPN_DIR/eyad-$p.conf" "$(ovpn_client_file "$p")"; done
    rm -f "$OVPN_PAM" "$OVPN_UNIT" "$OVPN_NAT_UNIT" "$OVPN_NAT_SCRIPT" "$OVPN_SYSCTL" "$OVPN_MARK"
    [[ -f "$OVPN_LIB/version" ]] && { rm -f "$OVPN_BIN"; rm -rf "$OVPN_LIB"; }
    systemctl daemon-reload
    if udpc_installed; then udpc_write_unit; udpc_start >/dev/null 2>&1; fi
}

# ----------------------- TLS (stunnel) + HTTP PAYLOAD -----------------------
# SSL/SNI and SSL+Payload : client -> stunnel :$TLS -> proxy :$HTTP -> OpenVPN TCP
# HTTP Payload            : client -> proxy :$HTTP, or Nginx "/ovpn" on 80/443 -> proxy
# Ports are chosen once and saved; re-runs never move them.
ovpn_bridge_get() { awk -F= -v k="$1" '$1==k{print $2; exit}' "$OVPN_BRIDGE_ENV" 2>/dev/null; }
ovpn_bridge_on()  { [[ -f "$OVPN_BRIDGE_ENV" ]]; }

ovpn_bridge_pick() {   # <port>... -> first one nobody listens on
    local p
    for p in "$@"; do
        ss -Htln "sport = :$p" 2>/dev/null | grep -q . || { echo "$p"; return 0; }
    done
    return 1
}

ovpn_bridge_write_proxy() {
    cat > "$OVPN_PROXY_BIN" <<'OVPNPY'
#!/usr/bin/env python3
# EYAD TECH - OpenVPN TCP front: plain OpenVPN passes through, HTTP payloads are answered first.
# An OpenVPN TCP stream starts with a 2-byte length; the first packet is short, so byte 0 is 0x00
# (scramble does not mask the length). Anything else is treated as an HTTP payload.
import asyncio
import sys

LISTEN_PORT, TARGET_PORT = int(sys.argv[1]), int(sys.argv[2])
MAX_CONN, MAX_PER_IP, MAX_HEAD, TIMEOUT = 4000, 200, 16384, 15
ACTIVE, PER_IP = 0, {}


async def more(reader, buf):
    data = await reader.read(65536)
    if not data or len(buf) + len(data) > 65536:
        raise ConnectionError
    return buf + data


async def handshake(reader, writer):
    """consume HTTP payload blocks; return the first OpenVPN bytes"""
    buf, answered = await more(reader, b""), False
    while True:
        if answered:
            buf = buf.lstrip(b"\r\n")
        if buf[:1] == b"\x00":
            return buf
        while b"\r\n\r\n" not in buf:
            if len(buf) > MAX_HEAD:
                raise ConnectionError
            buf = await more(reader, buf)
        head, buf = buf.split(b"\r\n\r\n", 1)
        if not answered:              # split payloads get one answer only
            if head.lstrip().upper().startswith(b"CONNECT "):
                writer.write(b"HTTP/1.1 200 Connection Established\r\n\r\n")
            else:
                writer.write(b"HTTP/1.1 101 Switching Protocols\r\n"
                             b"Upgrade: websocket\r\nConnection: Upgrade\r\n\r\n")
            await writer.drain()
            answered = True
        if not buf:
            buf = await more(reader, buf)


async def pipe(reader, writer):
    try:
        while True:
            data = await reader.read(65536)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    except OSError:
        pass
    finally:
        writer.close()


async def handle(reader, writer):
    global ACTIVE
    ip = (writer.get_extra_info("peername") or ("",))[0]
    local = ip.startswith("127.")
    if ACTIVE >= MAX_CONN or (not local and PER_IP.get(ip, 0) >= MAX_PER_IP):
        writer.close()
        return
    ACTIVE += 1
    PER_IP[ip] = PER_IP.get(ip, 0) + 1
    upstream = None
    try:
        first = await asyncio.wait_for(handshake(reader, writer), TIMEOUT)
        server, upstream = await asyncio.open_connection("127.0.0.1", TARGET_PORT)
        upstream.write(first)
        await upstream.drain()
        await asyncio.gather(pipe(reader, upstream), pipe(server, writer))
    except (OSError, asyncio.TimeoutError):
        pass
    finally:
        ACTIVE -= 1
        PER_IP[ip] -= 1
        if not PER_IP[ip]:
            del PER_IP[ip]
        if upstream is not None:
            upstream.close()
        writer.close()


async def main():
    server = await asyncio.start_server(handle, "0.0.0.0", LISTEN_PORT, backlog=512)
    async with server:
        await server.serve_forever()


asyncio.run(main())
OVPNPY
    chmod 755 "$OVPN_PROXY_BIN"
}

ovpn_bridge_setup() {   # idempotent; also used by upgrades
    [[ -f "$OVPN_BRIDGE_OFF" ]] && return 0
    ovpn_installed || return 1
    local tls http target crt="$SSL_FULLCHAIN" key="$SSL_KEY" stun
    target="$(ovpn_port tcp)"; [[ -n "$target" ]] || return 1
    command -v stunnel4 >/dev/null 2>&1 || command -v stunnel >/dev/null 2>&1 \
        || DEBIAN_FRONTEND=noninteractive apt-get install -y stunnel4 \
        || { apt-get update -y && DEBIAN_FRONTEND=noninteractive apt-get install -y stunnel4; } || return 1
    stun="$(command -v stunnel4 || command -v stunnel)" || return 1
    tls="$(ovpn_bridge_get TLS_PORT)";  [[ -n "$tls" ]]  || tls="$(ovpn_bridge_pick 444 445 446 447 9443)"       || return 1
    http="$(ovpn_bridge_get HTTP_PORT)"; [[ -n "$http" ]] || http="$(ovpn_bridge_pick 8898 8899 8890 8891 8892)" || return 1
    # no trusted certificate yet: reuse the OpenVPN server certificate
    [[ -s "$crt" && -s "$key" ]] || { crt="$OVPN_PKI/server.crt"; key="$OVPN_PKI/server.key"; }

    ( umask 077; cat > "$OVPN_STUNNEL_CONF" <<EOF
; generated by EYAD TECH
foreground = yes
pid =
debug = 4
socket = l:TCP_NODELAY=1
socket = r:TCP_NODELAY=1

[openvpn-tls]
accept = $tls
connect = 127.0.0.1:$http
cert = $crt
key = $key
sslVersionMin = TLSv1.2
TIMEOUTidle = 86400
EOF
    ) || return 1
    ovpn_bridge_write_proxy || return 1

    cat > "$OVPN_PROXY_UNIT" <<EOF
[Unit]
Description=EYAD TECH OpenVPN HTTP payload proxy
After=network.target

[Service]
ExecStart=/usr/bin/python3 $OVPN_PROXY_BIN $http $target
Restart=always
RestartSec=3
LimitNOFILE=65536
DynamicUser=yes
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes

[Install]
WantedBy=multi-user.target
EOF
    cat > "$OVPN_SSL_UNIT" <<EOF
[Unit]
Description=EYAD TECH OpenVPN over TLS (stunnel)
After=network.target eyad-ovpn-proxy.service

[Service]
ExecStart=$stun $OVPN_STUNNEL_CONF
ExecReload=/bin/kill -HUP \$MAINPID
Restart=always
RestartSec=3
LimitNOFILE=65536
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=yes
PrivateTmp=yes

[Install]
WantedBy=multi-user.target
EOF
    printf 'TLS_PORT=%s\nHTTP_PORT=%s\n' "$tls" "$http" > "$OVPN_BRIDGE_ENV" || return 1
    systemctl daemon-reload &&
    systemctl enable eyad-ovpn-proxy eyad-ovpn-ssl &&
    systemctl restart eyad-ovpn-proxy eyad-ovpn-ssl || return 1
    command -v ufw >/dev/null 2>&1 && { ufw allow "$tls/tcp"; ufw allow "$http/tcp"; }
    ssl_write_deploy || true          # certificate renewals reload this stunnel too
    sleep 2
    systemctl is-active --quiet eyad-ovpn-proxy && systemctl is-active --quiet eyad-ovpn-ssl || return 1
    ovpn_export || true
}

ovpn_bridge_apply() {   # setup, then add the Nginx /ovpn route if it is missing
    ovpn_bridge_setup || return 1
    ovpn_bridge_on || return 0
    [[ -f "$NGINX_CONF" ]] || return 0
    grep -q 'location = /ovpn ' "$NGINX_CONF" || refresh_nginx
}

ovpn_bridge_remove() {
    local tls http had=0
    tls="$(ovpn_bridge_get TLS_PORT)"; http="$(ovpn_bridge_get HTTP_PORT)"
    ovpn_bridge_on && had=1
    systemctl disable --now eyad-ovpn-ssl eyad-ovpn-proxy >/dev/null 2>&1
    if command -v ufw >/dev/null 2>&1; then
        [[ -n "$tls" ]]  && ufw --force delete allow "$tls/tcp"  >/dev/null 2>&1
        [[ -n "$http" ]] && ufw --force delete allow "$http/tcp" >/dev/null 2>&1
        [[ -n "$tls" ]]  && rm -f "$EXPORT_DIR/client-ssl-$tls.ovpn"
    fi
    rm -f "$OVPN_SSL_UNIT" "$OVPN_PROXY_UNIT" "$OVPN_PROXY_BIN" "$OVPN_STUNNEL_CONF" "$OVPN_BRIDGE_ENV"
    systemctl daemon-reload
    (( had )) && [[ -f "$NGINX_CONF" ]] && refresh_nginx >>"$LOG_FILE" 2>&1
    return 0
}

ovpn_ssl_client_file() { echo "$EXPORT_DIR/client-ssl-$(ovpn_bridge_get TLS_PORT).ovpn"; }

ovpn_ssl_client_text() {   # TCP profile for the app's SSL / Payload transports
    local host tls http
    host="$(get_host)"; tls="$(ovpn_bridge_get TLS_PORT)"; http="$(ovpn_bridge_get HTTP_PORT)"
    cat <<EOF
# EYAD TECH - OpenVPN TCP for Hyper Tunnel (the app supplies the TLS / payload layer)
# SSL (SNI) and SSL + Payload : $host:$tls
# HTTP Payload (CONNECT etc.) : $host:$http
# WebSocket payload           : $host:80 or 443, path /ovpn, header "Upgrade: websocket"
EOF
    ovpn_client_text tcp | sed "s/^remote .*/remote $host $tls/"
}

ovpn_bridge_toggle() {
    ui_page "OPENVPN › TLS + PAYLOAD"
    ovpn_installed || { err "OpenVPN is not installed."; pause; return; }
    if ovpn_bridge_on; then
        confirm "Turn SSL and Payload modes off?" || return
        ovpn_bridge_remove; touch "$OVPN_BRIDGE_OFF"; ok "Off."
    else
        rm -f "$OVPN_BRIDGE_OFF"
        if ovpn_bridge_apply >>"$LOG_FILE" 2>&1; then
            ok "On: TLS $(ovpn_bridge_get TLS_PORT), payload $(ovpn_bridge_get HTTP_PORT)."
        else err "Failed. See $LOG_FILE"; fi
    fi
    pause
}

# ----------------------------------- MENU -----------------------------------
ovpn_ask_scramble_key() {   # ovpn_ask_scramble_key <default> -> OVPN_NEW_KEY
    local v
    ui_in "Scramble key [$1]" v
    v="${v:-$1}"
    ovpn_valid_key "$v" || { err "Invalid key (8-64: A-Z a-z 0-9 . _ ~ ! @ % ^ + = : -)."; return 1; }
    OVPN_NEW_KEY="$v"
}

ovpn_do_install() {
    local key p
    ui_page "OPENVPN › INSTALL"
    [[ -c /dev/net/tun ]] || { err "TUN device is not available."; pause; return; }
    if ovpn_installed; then
        confirm "Reinstall / upgrade OpenVPN? (keys are kept)" || return
    fi
    for p in u t; do
        if ss -H${p}lnp "( sport = :$OVPN_PORT )" 2>/dev/null | grep -v openvpn | grep -q .; then
            err "Port $OVPN_PORT is already in use."; pause; return
        fi
    done
    ui_title "BUILD"; ui_kv "Port" "$OVPN_PORT udp + tcp"; ui_kv "Clients" "XOR-patched apps only"; ui_bot
    key="$(ovpn_key)"; ovpn_valid_key "$key" || key="$(ovpn_rand_key)"
    ovpn_ask_scramble_key "$key" || { pause; return; }
    : >> "$LOG_FILE"; STEP_T=0
    exec 7>"$PRO_LOCK"; flock -w 120 7        # keep the watchdog out while switching
    if ovpn_apply "$(ovpn_mode)" "$OVPN_NEW_KEY"; then
        ok "OpenVPN $(cat "$OVPN_LIB/version" 2>/dev/null) is running."
        ovpn_stock && warn "Scramble OFF: XOR build failed, Ubuntu's OpenVPN in use. See $LOG_FILE"
        ui_title "RESULT"; ui_kv "Scramble" "$(ovpn_scramble_line | grep . || echo off)"; ui_bot
        ui_copyline "UDP FILE" "$(ovpn_client_file udp)"
        ui_copyline "TCP FILE" "$(ovpn_client_file tcp)"
    else
        err "Failed - previous state restored."; tail -n 6 "$LOG_FILE" | ui_block "LOG"
    fi
    exec 7>&-
    pause
}

ovpn_set_scramble() {   # ovpn_set_scramble <mode> <key> : both instances + client files, or nothing
    local snap
    snap="$(mktemp -d)" || return 1
    ovpn_snapshot "$snap"
    if ovpn_save_scramble "$1" "$2" && ovpn_write_server udp && ovpn_write_server tcp && ovpn_start >>"$LOG_FILE" 2>&1; then
        rm -rf "$snap"; ovpn_nat_refresh; ovpn_export || warn "Could not write the client files."; return 0
    fi
    ovpn_rollback "$snap"; rm -rf "$snap"; ovpn_nat_refresh
    return 1
}

ovpn_do_scramble() {
    local c mode key
    ui_page "OPENVPN › SCRAMBLE"
    ovpn_modern || { err "Run option 1 first."; pause; return; }
    ovpn_stock && { err "Stock OpenVPN has no scramble. Run option 1."; pause; return; }
    ui_title "CURRENT"; ui_kv "Scramble" "$(ovpn_scramble_line | grep . || echo off)"; ui_bot
    ui_opts "1:obfuscate" "2:xormask" "3:xorptrpos" "4:reverse" "5:off"
    ui_select c
    case "$c" in 1) mode=obfuscate ;; 2) mode=xormask ;; 3) mode=xorptrpos ;; 4) mode=reverse ;; 5) mode=off ;; *) return ;; esac
    key="$(ovpn_key)"; ovpn_valid_key "$key" || key="$(ovpn_rand_key)"
    if [[ "$mode" == obfuscate || "$mode" == xormask ]]; then
        confirm "Generate a new random key?" && key="$(ovpn_rand_key)"
        ovpn_ask_scramble_key "$key" || { pause; return; }
        key="$OVPN_NEW_KEY"
    fi
    confirm "Apply? All clients disconnect and need the new file." || return
    : >> "$LOG_FILE"
    exec 7>"$PRO_LOCK"; flock -w 120 7
    if ovpn_set_scramble "$mode" "$key"; then ok "Applied; client files regenerated."
    else err "Failed - previous settings restored. See $LOG_FILE"; fi
    exec 7>&-
    pause
}

ovpn_do_download() {
    local c f port tok
    ui_page "OPENVPN › CLIENT FILE"
    ovpn_installed || { err "OpenVPN is not installed."; pause; return; }
    ui_opts "1:UDP file" "2:TCP file" "3:SSL / Payload file"
    ui_select c
    case "$c" in 1) c=udp ;; 2) c=tcp ;; 3) c=ssl ;; *) return ;; esac
    [[ "$c" == ssl ]] && ! ovpn_bridge_on && { err "SSL + Payload is off (option 8)."; pause; return; }
    if ovpn_modern; then
        ovpn_export || { err "Could not write the client file."; pause; return; }
        if [[ "$c" == ssl ]]; then f="$(ovpn_ssl_client_file)"; else f="$(ovpn_client_file "$c")"; fi
    else
        f="$EXPORT_DIR/eyad-$c.ovpn"
        [[ -f "$f" ]] || { err "No client file. Run option 1."; pause; return; }
    fi
    ui_copyline "SCP" "scp root@$(get_ip):$f ."
    echo
    if pro_tg_ready && confirm "Send it to your Telegram bot chat instead (encrypted in transit; recommended)?"; then
        if pro_tg_document "$f" "OpenVPN client file (${c^^})"; then ok "Sent to Telegram."; else err "Telegram: $PRO_TG_ERR"; fi
        pause; return
    fi
    if confirm "Fallback: one-time PLAIN HTTP link (5 min). Not encrypted: anyone who gets the link can take the file. Continue?"; then
        serve_link_guarded "$f" 300
        ok "Link closed."
    fi
    pause
}

ovpn_menu() {
    local c p
    while true; do
        ui_menu_page "OPENVPN"
        ui_title "STATUS"
        if ovpn_installed; then
            for p in udp tcp; do
                if ovpn_running "$p"; then ui_check ok "running · $(ovpn_port "$p")/$p"; else ui_check fail "stopped · $(ovpn_port "$p")/$p"; fi
            done
            if ovpn_bridge_on; then
                if systemctl is-active --quiet eyad-ovpn-ssl; then ui_check ok "SSL · $(ovpn_bridge_get TLS_PORT)/tcp"; else ui_check fail "SSL · $(ovpn_bridge_get TLS_PORT)/tcp"; fi
                if systemctl is-active --quiet eyad-ovpn-proxy; then ui_check ok "Payload · $(ovpn_bridge_get HTTP_PORT)/tcp"; else ui_check fail "Payload · $(ovpn_bridge_get HTTP_PORT)/tcp"; fi
            fi
            [[ "$(ovpn_mode)" == obfuscate || "$(ovpn_mode)" == xormask ]] && ! ovpn_stock && ui_kv "Key" "$(ovpn_key)"
            if ovpn_stock; then ui_kv "Scramble" "off (stock build)"
            elif ovpn_modern; then ui_kv "Scramble" "$(ovpn_mode)"
            else ui_kv "Setup" "old: upgrade with 1"; fi
        else
            ui_check skip "not installed"
        fi
        ui_bot
        ui_opts "1:Install / Reinstall" "2:Client file" "3:Restart" "4:Stop" "5:Logs" "6:Uninstall" "7:Scramble mode / key" "8:SSL + Payload on / off"
        ui_select c
        case "$c" in
            1) ovpn_do_install ;;
            2) ovpn_do_download ;;
            3) if ovpn_installed; then if ovpn_start >>"$LOG_FILE" 2>&1 && systemctl restart eyad-openvpn-nat && { ! ovpn_bridge_on || systemctl restart eyad-ovpn-proxy eyad-ovpn-ssl; }; then ok "Restarted."; else err "Failed to start."; fi; else err "Not installed."; fi; pause ;;
            4) if ovpn_installed; then systemctl disable --now "$(ovpn_unit udp)" "$(ovpn_unit tcp)" >/dev/null 2>&1 && ok "Stopped."; else err "Not installed."; fi; pause ;;
            5) ui_page "OPENVPN › LOGS"; journalctl -u "$(ovpn_unit udp)" -u "$(ovpn_unit tcp)" --no-pager -n 40 -o short 2>/dev/null | cut -c1-150 | ui_block "LOG"; pause ;;
            6) if confirm "Remove OpenVPN?"; then
                   ovpn_remove_services
                   confirm "Delete the keys too? (old client files stop working)" && rm -rf "$OVPN_PKI" "$EG_STATE/files$OVPN_PKI"
                   backup_mark_dirty
                   ok "Removed."
               fi; pause ;;
            7) ovpn_do_scramble ;;
            8) ovpn_bridge_toggle ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}




# ============================================================================
#  PRO TOOLS  -  Telegram / Encrypted backup / Migration / SSL / Watchdog
# ============================================================================
PRO_ENV="$APP_DIR/pro.env"                    # BOT_TOKEN / CHAT_ID / BACKUP_PASS (chmod 600)
PRO_DIR="/root"                               # encrypted backups: /root/eyadtech-backup-*.enc
PRO_KEEP=7
WD_SCRIPT="$APP_DIR/watchdog.sh"
WD_LOG="/var/log/eyadtech_watchdog.log"
WD_PAUSE="$APP_DIR/.watchdog_paused"
WD_CRON="/etc/cron.d/eyadtech-watchdog"
AB_CRON="/etc/cron.d/eyad-backup"
SSL_CRON="/etc/cron.d/eyadtech-ssl"
PRO_LOCK="/run/eyadtech-pro.lock"             # shared: the watchdog stays out during a restore
STUNNEL_PEM="/etc/stunnel/stunnel.pem"

# ------------------------------- TELEGRAM -----------------------------------
pro_load_env() {    # parsed, never sourced
    BOT_TOKEN=""; CHAT_ID=""; BACKUP_PASS=""; CHANNEL_ID=""; LIMIT_GRACE=""
    [[ -f "$PRO_ENV" ]] || return 1
    local line
    while IFS= read -r line || [[ -n "$line" ]]; do
        case "$line" in
            BOT_TOKEN=*)   BOT_TOKEN="${line#*=}" ;;
            CHAT_ID=*)     CHAT_ID="${line#*=}" ;;
            BACKUP_PASS=*) BACKUP_PASS="${line#*=}" ;;
            CHANNEL_ID=*)  CHANNEL_ID="${line#*=}" ;;
            LIMIT_GRACE=*) LIMIT_GRACE="${line#*=}" ;;
        esac
    done < "$PRO_ENV"
}
pro_save_env() {
    mkdir -p "$APP_DIR"
    local xg; xg="$(sed -n 's/^XRAY_GRACE=//p' "$PRO_ENV" 2>/dev/null | head -1)"   # keep the optional Xray delay
    ( umask 077; printf 'BOT_TOKEN=%s\nCHAT_ID=%s\nBACKUP_PASS=%s\nCHANNEL_ID=%s\nLIMIT_GRACE=%s\nXRAY_GRACE=%s\n' \
        "$BOT_TOKEN" "$CHAT_ID" "$BACKUP_PASS" "$CHANNEL_ID" "${LIMIT_GRACE:-150}" "${xg:-0}" > "$PRO_ENV" )
    chmod 600 "$PRO_ENV"
}
pro_tg_ready() { pro_load_env; [[ -n "$BOT_TOKEN" && -n "$CHAT_ID" ]]; }

pro_tg_api() {      # pro_tg_api <method> <curl args...>   (token goes through stdin, not visible in "ps")
    local method="$1" out; shift
    out="$(printf 'url = "https://api.telegram.org/bot%s/%s"\n' "$BOT_TOKEN" "$method" \
            | curl -sS -K - --connect-timeout "${PRO_TG_CONNECT:-10}" --max-time "${PRO_TG_MAXTIME:-300}" "$@" 2>/dev/null)"
    PRO_TG_OUT="$out"
    [[ "$out" == *'"ok":true'* ]] && return 0
    PRO_TG_ERR="$(printf '%s' "$out" | jq -r '.description // empty' 2>/dev/null)"
    [[ -n "$PRO_TG_ERR" ]] || PRO_TG_ERR="no answer from api.telegram.org"
    return 1
}
pro_html() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
pro_tg_message() {  # <html text> [chat id]
    pro_tg_ready || { PRO_TG_ERR="Telegram is not configured"; return 1; }
    pro_tg_api sendMessage --data-urlencode "chat_id=${2:-$CHAT_ID}" --data-urlencode "parse_mode=HTML" --data-urlencode "text=$1"
}
pro_tg_document() { # <file> <html caption>
    pro_tg_ready || { PRO_TG_ERR="Telegram is not configured"; return 1; }
    pro_tg_api sendDocument --form-string "chat_id=$CHAT_ID" --form-string "parse_mode=HTML" \
        --form-string "caption=$2" -F "document=@$1"
}
pro_test_message() {
    if pro_tg_message "✅ <b>EYAD TECH</b> test message
Server: <code>$(get_ip)</code>
$(date '+%F %T %Z')"; then ok "Test message delivered."; else err "Telegram: $PRO_TG_ERR"; fi
}

pro_telegram_setup() {
    local v p1 p2
    ui_page "PRO TOOLS › TELEGRAM & ENCRYPTION"
    pro_load_env
    ui_title "CURRENT"
    ui_kv "Bot token" "${BOT_TOKEN:+saved}"
    ui_kv "Chat ID" "${CHAT_ID:-not set}"
    ui_kv "Restore key" "$([[ -n "$BACKUP_PASS" ]] && echo saved || echo "not set")"
    ui_kv "Channel" "${CHANNEL_ID:-none}"
    ui_bot
    ui_secret "Bot token${BOT_TOKEN:+ [saved]}" v; v="${v:-$BOT_TOKEN}"
    [[ "$v" =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || { err "Invalid bot token."; pause; return; }
    [[ "$v" == "$BOT_TOKEN" ]] || rm -f "$APP_DIR/tg_offset"
    BOT_TOKEN="$v"
    ui_in "Chat ID${CHAT_ID:+ [$CHAT_ID]}" v; v="${v:-$CHAT_ID}"
    [[ "$v" =~ ^(-?[0-9]+|@[A-Za-z0-9_]{4,})$ ]] || { err "Invalid chat ID."; pause; return; }
    CHAT_ID="$v"
    ui_secret "Backup password${BACKUP_PASS:+ [saved]}" p1
    if [[ -n "$p1" ]]; then
        (( ${#p1} >= 8 )) || { err "Use at least 8 characters."; pause; return; }
        ui_secret "Repeat password" p2
        [[ "$p1" == "$p2" ]] || { err "Passwords differ."; pause; return; }
        BACKUP_PASS="$p1"
    fi
    [[ -n "$BACKUP_PASS" ]] || { err "A backup password is required."; pause; return; }
    ui_in "Channel (@name/ID, - none)${CHANNEL_ID:+ [$CHANNEL_ID]}" v
    v="${v:-$CHANNEL_ID}"; [[ "$v" == "-" ]] && v=""
    [[ -z "$v" || "$v" =~ ^(-?[0-9]+|@[A-Za-z0-9_]{4,})$ ]] || { err "Invalid channel."; pause; return; }
    CHANNEL_ID="$v"
    ask_num "Limit grace seconds" "${LIMIT_GRACE:-150}" 0 3600 || { pause; return; }
    LIMIT_GRACE="$NUM"
    pro_save_env
    [[ "$CHAT_ID" =~ ^[1-9][0-9]{3,}$ ]] || warn "Control panel needs your numeric user ID (not a group or @name)."
    ok "Saved. Keep the backup password: a new VPS needs it."
    pro_schedule_write && ok "Automatic backup every 48 hours, sent only when something changed."
    confirm "Send a test message now?" && pro_test_message
    pause
}

# ----------------------------- ENCRYPTED BACKUP -----------------------------
pro_users() { awk -F: '$3>=1000 && $3<65534 && $1!="nobody"{print $1}' /etc/passwd; }

pro_copy() {        # pro_copy <staging> <absolute path>
    [[ -e "$2" ]] || return 0
    cp -a --parents "$2" "$1/rootfs/"
}

pro_stage() {       # pro_stage <dir>
    local st="$1" u p
    mkdir -p "$st/rootfs" "$st/accounts" || return 1
    : > "$st/accounts/passwd"; : > "$st/accounts/shadow"
    while read -r u; do
        getent passwd "$u" >> "$st/accounts/passwd"
        getent shadow "$u" >> "$st/accounts/shadow"
        LC_ALL=C chage -l "$u" 2>/dev/null | sed "s/^/$u: /" >> "$st/accounts/chage.txt"
    done < <(pro_users)
    for p in "$APP_DIR" "$XRAY_CONF" "$DOMAIN_FILE" "$NGINX_CONF" "$BANNER_CONF" \
             "$SDNS_DIR" /etc/slowdns /etc/dnstt /etc/letsencrypt /etc/stunnel "$ACME_HOME"; do
        pro_copy "$st" "$p" || return 1
    done
    # archive_safe rejects some links, so none are taken from the acme.sh folder
    [[ -d "$st/rootfs$ACME_HOME" ]] && find "$st/rootfs$ACME_HOME" -type l -delete
    grep -E '^DOMAIN_(SSH|V2RAY)=' "$st/rootfs$SERVER_INFO" > "$st/domain_info" 2>/dev/null || rm -f "$st/domain_info"
    rm -f "$st/rootfs$APP_DIR"/{server_info,.installed,.version,.tls_fallback,watchdog.sh,.watchdog_paused,bw_state,tg_offset,hysteria/hysteria}
}

pro_backup() {      # -> PRO_LAST
    pro_load_env
    [[ -n "$BACKUP_PASS" ]] || { err "No backup password: PRO TOOLS -> 1 first."; return 1; }
    local st out
    st="$(mktemp -d)" || return 1
    out="$PRO_DIR/eyadtech-backup-$(date +%Y%m%d-%H%M%S).enc"
    if pro_stage "$st/data" && ( umask 077; tar -czf "$st/backup.tar.gz" -C "$st/data" . ) \
       && printf '%s\n' "$BACKUP_PASS" | eb_crypt seal "$st/backup.tar.gz" "$out.part" \
       && mv -f "$out.part" "$out"; then
        chmod 600 "$out"; PRO_LAST="$out"; rm -rf "$st"
        ls -1t "$PRO_DIR"/eyadtech-backup-*.enc 2>/dev/null | tail -n +$((PRO_KEEP+1)) | xargs -r rm -f
        return 0
    fi
    rm -rf "$st" "$out.part"; return 1
}

pro_caption() {
    local x=0 t dom
    for t in vless-ws vmess-ws trojan-ws ss-ws; do x=$(( x + $(count_xray "$t") )); done
    dom="$(get_domain)"
    printf '🔐 <b>EYAD TECH backup</b>\n<b>Server IP:</b> <code>%s</code>\n<b>Domain:</b> %s\n<b>SSH users:</b> %s\n<b>Xray users:</b> %s\n<b>Date:</b> %s' \
        "$(get_ip)" "$(pro_html "${dom:-not set}")" "$(pro_users | wc -l)" "$x" "$(date '+%F %H:%M')"
}

pro_send_backup() {     # one sender at a time (instant, scheduled, final, shutdown)
    local rc
    exec 6>"$BK_LOCK"
    if ! flock -w "${PRO_LOCK_WAIT:-300}" 6 && [[ -z "${PRO_URGENT:-}" ]]; then
        PRO_TG_ERR="another backup is still running"; exec 6>&-; return 1
    fi
    _pro_send_backup; rc=$?
    (( rc == 0 )) && date +%s > "$BACKUP_STAMP" 2>/dev/null
    exec 6>&-
    return $rc
}

_pro_send_backup() {    # document first, then the copyable migration code
    local size fid
    PRO_TOKEN=""
    pro_backup || { PRO_TG_ERR="backup creation failed"; return 1; }
    size="$(stat -c %s "$PRO_LAST")"
    (( size < 50000000 )) || { PRO_TG_ERR="file is over Telegram's 50 MB bot limit: $PRO_LAST"; return 1; }
    pro_tg_document "$PRO_LAST" "$(pro_caption)" || return 1
    fid="$(jq -r '.result.document.file_id // empty' <<<"$PRO_TG_OUT" 2>/dev/null)"
    [[ "$fid" =~ ^[A-Za-z0-9_-]+$ ]] || { pro_wd_log "backup sent, but Telegram returned no file_id"; return 0; }
    if (( size > 20000000 )); then     # bots can only download files up to 20 MB
        pro_tg_message "⚠️ This backup is over 20 MB, so a migration token will not work. Download the file and restore it from disk." || true
    else
        PRO_TOKEN="$(mig_token "$fid")" || PRO_TOKEN=""
        [[ -n "$PRO_TOKEN" ]] && { pro_tg_message "📦 <b>Migration token</b> (tap to copy, keep it private):
<code>$PRO_TOKEN</code>" || pro_wd_log "migration token not sent: $PRO_TG_ERR"; }
    fi
    return 0
}

pro_send_and_clear() {  # sends a backup now; the dirty flag is removed only after Telegram answered ok:true
    local before after
    before="$(stat -c %Y "$DIRTY_FLAG" 2>/dev/null)"
    pro_send_backup || return 1
    after="$(stat -c %Y "$DIRTY_FLAG" 2>/dev/null)"
    [[ "$before" == "$after" ]] && rm -f "$DIRTY_FLAG"    # no change while uploading: everything is in the file
    return 0
}

pro_manual_backup() {   # CLI: menu --backup-now  (bot button): always sends now, changed or not
    if pro_send_and_clear; then echo "$(date '+%F %T') manual backup sent: $PRO_LAST" >> "$WD_LOG"; return 0; fi
    echo "$(date '+%F %T') MANUAL BACKUP FAILED: $PRO_TG_ERR" >> "$WD_LOG"
    pro_tg_message "❌ <b>Backup failed</b> on <code>$(get_ip)</code>: $(pro_html "$PRO_TG_ERR")" || true
    return 1
}

pro_auto_backup() {     # CLI: menu --auto-backup  (cron every 48 h): silent unless something changed
    [[ -f "$DIRTY_FLAG" ]] || return 0                       # nothing changed: exit at once, no .enc, no token
    pro_tg_ready && [[ -n "$BACKUP_PASS" ]] || return 0
    if pro_send_and_clear; then echo "$(date '+%F %T') backup sent: $PRO_LAST" >> "$WD_LOG"; return 0; fi
    echo "$(date '+%F %T') AUTO-BACKUP FAILED: $PRO_TG_ERR" >> "$WD_LOG"
    pro_tg_message "❌ <b>Auto-backup failed</b> on <code>$(get_ip)</code>: $(pro_html "$PRO_TG_ERR")" || true
    return 1
}

pro_schedule_write() {  # the 48-hour cron job: written when the bot settings are saved
    ensure_pkg cron crontab || return 1
    printf 'PATH=%s\n30 2 */2 * * root /usr/local/bin/menu --auto-backup >/dev/null 2>&1\n' "$PATH" > "$AB_CRON"
    chmod 644 "$AB_CRON"; echo 48 > "$APP_DIR/auto_backup_hours"
    systemctl enable --now cron >/dev/null 2>&1
    return 0
}

pro_backup_menu() {
    local c st
    while true; do
        ui_menu_page "PRO TOOLS › ENCRYPTED BACKUP"
        st="off"; [[ -f "$AB_CRON" ]] && st="every 48h · only when something changed"
        ui_title "SCHEDULE"; ui_kv "Auto-backup" "$st"; ui_bot
        ui_opts "1:Backup + send now" "2:Enable 48-hour schedule" "3:Turn schedule off"
        ui_select c
        case "$c" in
            1) if pro_send_and_clear; then ok "Sent to Telegram."; ui_copyline "FILE" "$PRO_LAST"; [[ -n "$PRO_TOKEN" ]] && ui_copyline "MIGRATION TOKEN (private)" "$PRO_TOKEN"; else err "$PRO_TG_ERR"; fi; pause ;;
            2) if ! pro_tg_ready || [[ -z "$BACKUP_PASS" ]]; then err "Configure Telegram first (PRO TOOLS → 1)."
               elif pro_schedule_write; then ok "Auto-backup every 48 hours, sent only when something changed."
               else err "Could not set the schedule."; fi; pause ;;
            3) rm -f "$AB_CRON" "$APP_DIR/auto_backup_hours"; ok "Auto-backup off."; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}



# ------------------------------- MIGRATION ----------------------------------
pro_decrypt() {     # pro_decrypt <file.enc> <out.tar.gz> <pass>
    printf '%s\n' "$3" | eb_crypt open "$1" "$2" 2>/dev/null || return
    tar -tzf "$2" >/dev/null 2>&1
}

pro_restore_accounts() {    # pro_restore_accounts <dir with passwd + shadow>
    local dir="$1" u x uid gid gecos home shell hash last min max warnd inact ex n=0 skipped=0 cur
    while IFS=: read -r u x uid gid gecos home shell <&3; do
        [[ "$u" =~ ^[a-z_][A-Za-z0-9_.-]*\$?$ ]] || continue
        [[ "$uid" =~ ^[0-9]+$ ]] && (( uid >= 1000 && uid < 65534 )) || continue
        IFS=: read -r x hash last min max warnd inact ex x < <(awk -F: -v u="$u" '$1==u' "$dir/shadow")
        if id "$u" >/dev/null 2>&1; then
            cur="$(getent passwd "$u" | cut -d: -f7)"
            # never overwrite a login account that already exists on this server
            if (( $(id -u "$u") < 1000 )) || ! tunnel_shell "$cur"; then
                warn "Kept existing login account: $u"; skipped=$((skipped+1)); continue
            fi
        else
            [[ -x "$shell" ]] || shell=/bin/false
            if tunnel_shell "$shell"; then
                useradd -M -s "$shell" -c "$gecos" "$u" || { err "Could not create $u"; continue; }
            else
                useradd -m -s "$shell" -c "$gecos" "$u" || { err "Could not create $u"; continue; }
                warn "$u is a login account: sudo rights are not restored automatically."
            fi
        fi
        usermod -p "$hash" "$u" || { err "Password restore failed: $u"; continue; }
        [[ -n "$last" ]] && chage -d "$last" "$u" 2>/dev/null
        chage -m "${min:-0}" -M "${max:-99999}" -W "${warnd:-7}" -I "${inact:--1}" "$u" 2>/dev/null
        if [[ -n "$ex" ]]; then chage -E "$(date -u -d "@$((ex*86400))" +%F)" "$u"; else chage -E -1 "$u"; fi
        n=$((n+1))
    done 3< "$dir/passwd"
    ok "$n SSH accounts restored with their passwords and expiry dates ($skipped kept as they were)."
}

pro_base_install() {    # fresh VPS: everything except the domain / certificate questions
    : >> "$LOG_FILE"; STEP_N=0; STEP_T=7
    run_step "Preparing (curl, dig)"            pre_install_deps     || return 1
    run_step "Updating system & packages"       install_packages     || return 1
    run_step "Installing Xray-core"             install_xray         || return 1
    run_step "Configuring SSH (password login)" configure_ssh        || return 1
    run_step "Network tuning (BBR, limits)"     setup_network_tuning || true
    run_step "Disabling unused daemons"         disable_bloat_services || true
    run_step "Installing SSH WebSocket bridge"  setup_ssh_ws         || return 1
    run_step "Configuring firewall (UFW)"       setup_firewall       || return 1
    STEP_T=0
}

pro_restore_domains() {   # <domain_info> <restored domain file> : SSH + V2Ray domains back into server_info
    local s="" v=""
    if [[ -s "$1" ]]; then
        s="$(sed -n 's/^DOMAIN_SSH=//p' "$1" | head -1 | tr -d '[:space:]')"
        v="$(sed -n 's/^DOMAIN_V2RAY=//p' "$1" | head -1 | tr -d '[:space:]')"
    fi
    # older backups have no domain_info: the restored domain file replaces whatever this server had
    [[ -n "$s" ]] || { [[ -s "$2" ]] && s="$(tr -d '[:space:]' < "$2")"; }
    valid_domain "$s" || return 0
    valid_domain "$v" || v="$s"
    info_set DOMAIN_SSH "$s" && info_set DOMAIN_V2RAY "$v"
}

pro_restore_files() {   # pro_restore_files <rootfs>
    local r="$1" p ts; ts="$(date +%s)"
    mkdir -p "$APP_DIR"
    [[ -d "$r$APP_DIR" ]] && { cp -a "$r$APP_DIR/." "$APP_DIR/" || return 1; }
    for p in /etc/letsencrypt /etc/stunnel "$SDNS_DIR" /etc/slowdns /etc/dnstt "$ACME_HOME"; do
        [[ -d "$r$p" ]] || continue
        [[ -d "$p" ]] && mv "$p" "$p.pre-restore.$ts"
        cp -a "$r$p" "$p" || return 1
    done
    for p in "$DOMAIN_FILE" "$NGINX_CONF" "$BANNER_CONF" "$XRAY_CONF"; do
        [[ -f "$r$p" ]] || continue
        mkdir -p "$(dirname "$p")"
        [[ -f "$p" ]] && cp -a "$p" "$p.pre-restore.$ts"
        cp -a "$r$p" "$p" || return 1
    done
    pro_restore_domains "${r%/rootfs}/domain_info" "$r$DOMAIN_FILE" || return 1
    xray_private_perms
    [[ -f "$PRO_ENV" ]] && chmod 600 "$PRO_ENV"
    return 0
}

pro_restore_services() {
    local ns s h
    setup_ssh_ws >>"$LOG_FILE" 2>&1 || warn "SSH-WS bridge failed."
    domain_info_migrate >>"$LOG_FILE" 2>&1 || true
    setup_v2_components >>"$LOG_FILE" 2>&1
    xray_db_sync >>"$LOG_FILE" 2>&1
    if domain_is_dual; then write_v2_deploy || warn "V2Ray SSL deploy helper not created."; fi
    if [[ -x "$ACME_HOME/acme.sh" ]]; then acme --install-cronjob >>"$LOG_FILE" 2>&1 || warn "SSL auto-renewal cron not installed."; fi
    if [[ -f "$XRAY_CONF" ]]; then
        if xray run -test -c "$XRAY_CONF" >>"$LOG_FILE" 2>&1; then ok "Xray config valid."; else err "Restored Xray config failed the test (see $LOG_FILE)."; fi
    fi
    ssh_allow_forwarding >>"$LOG_FILE" 2>&1 || warn "SSH forwarding not updated."
    v38_hardening >>"$LOG_FILE" 2>&1
    xray_upgrade_inbounds >>"$LOG_FILE" 2>&1 || warn "VLESS Reality / XHTTP not added."
    ssl_migrate; pro_install_ssl_cron >/dev/null || warn "SSL renewal cron not installed."
    build_haproxy_pem || true
    refresh_nginx >>"$LOG_FILE" 2>&1 || warn "Nginx / HAProxy need attention (see $LOG_FILE)."

    if [[ -x "$UDPC_BIN" && -f "$UDPC_CONF" ]]; then
        if [[ "$(uname -m)" =~ ^(x86_64|amd64)$ ]] && udpc_write_unit && udpc_firewall open && udpc_start; then ok "UDP Custom restored."
        else warn "UDP Custom did not start (menu → 6)."; fi
    fi
    ns="$(sdns_ns)"
    if [[ -n "$ns" && -s "$SDNS_KEY" ]]; then
        sdns_bin_works "$SDNS_BIN" || run_step "Building dnstt-server" sdns_get_binary
        chown nobody:nogroup "$SDNS_KEY" "$SDNS_PUB"
        if sdns_bin_works "$SDNS_BIN" && sdns_write_units "$ns" && sdns_firewall open && sdns_start; then ok "SlowDNS restored (same public key)."
        else warn "SlowDNS did not start (menu → 7)."; fi
    fi
    if compgen -G "/etc/stunnel/*.conf" >/dev/null; then
        ensure_pkg stunnel4 stunnel4 && { systemctl enable stunnel4 >/dev/null 2>&1; [[ -f /etc/default/stunnel4 ]] && sed -i 's/^ENABLED=0/ENABLED=1/' /etc/default/stunnel4; }
    fi
    install_shortcut >>"$LOG_FILE" 2>&1 || warn "'menu' shortcut not installed."
    touch "$FLAG_FILE"; echo "$BUILD_STAMP" > "$APP_DIR/.version"
    if [[ -f "$TLSP_CONF" ]]; then
        if setup_tlsp_server >>"$LOG_FILE" 2>&1; then ok "TLSP relay restored."; else warn "TLSP did not start (run: menu tlsp-setup)."; fi
    fi
    ovpn_restore
    udpgw_setup >>"$LOG_FILE" 2>&1 || true
    hy_auto >>"$LOG_FILE" 2>&1 || warn "Hysteria did not start (menu → 9)."
    for s in $(pro_services); do
        [[ -n "${EYAD_KEEP_BOT:-}" && "$s" == eyad-tgbot ]] && continue
        if systemctl restart "$s" 2>>"$LOG_FILE"; then ok "$s restarted"; else err "$s failed to restart"; fi
    done
    h="$(cat "$APP_DIR/auto_backup_hours" 2>/dev/null)"
    [[ -n "$h" ]] && pro_schedule_write "$h" && ok "Auto-backup schedule restored (every ${h}h)."
    [[ -f "$APP_DIR/.watchdog_on" ]] && pro_watchdog_install && ok "Watchdog restored."
    return 0
}

pro_restore() {     # pro_restore [file]
    local f="$1" i st pass n rc=1
    local -a list=()
    ui_page "PRO TOOLS  ›  MIGRATE / RESTORE"
    if [[ -z "$f" ]]; then
        mapfile -t list < <(ls -1t "$PRO_DIR"/*.enc 2>/dev/null)
        ui_thead "#" "Encrypted backup" ""
        for i in "${!list[@]}"; do ui_trow "$((i+1))" "${list[$i]}" "" "$(du -h "${list[$i]}" | cut -f1)"; done
        ui_tend
        ui_in "Number or path [cancel]" n
        [[ -z "$n" ]] && return 1
        if [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#list[@]} )); then f="${list[$((n-1))]}"; else f="$n"; fi
    fi
    [[ -f "$f" ]] || { err "File not found: $f"; pause; return 1; }
    command -v openssl >/dev/null || { err "openssl is missing: apt-get install -y openssl"; pause; return 1; }
    st="$(mktemp -d)" || return 1
    pro_load_env; pass="${PRO_RESTORE_PASS:-$BACKUP_PASS}"
    if [[ -z "$pass" ]] || ! pro_decrypt "$f" "$st/b.tar.gz" "$pass"; then
        ui_secret "Backup password" pass
        pro_decrypt "$f" "$st/b.tar.gz" "$pass" || { case $? in 2) err "$EB_BAD" ;; *) err "Wrong password or damaged file." ;; esac; rm -rf "$st"; pause; return 1; }
    fi
    if ! archive_safe "$st/b.tar.gz"; then err "Unsafe paths or links in archive."; rm -rf "$st"; pause; return 1; fi
    mkdir "$st/x" && tar -xzf "$st/b.tar.gz" -C "$st/x" || { err "Cannot unpack."; rm -rf "$st"; pause; return 1; }
    [[ -f "$st/x/accounts/passwd" && -d "$st/x/rootfs" ]] || { err "This is not a PRO TOOLS backup."; rm -rf "$st"; pause; return 1; }
    confirm "Restore YOUR backup $(basename "$f")? Overwrites configs as root." || { rm -rf "$st"; return 1; }

    exec 9>"$PRO_LOCK"; flock -w 120 9
    export EG_NO_BACKUP=1
    if [[ -f "$FLAG_FILE" ]]; then
        BACKUP_PASS="$pass"
        create_backup full "$pass" >/dev/null 2>&1 && info "Safety backup of this server: $BACKUP_LAST"
        rc=0
    else
        pro_base_install; rc=$?
    fi
    if (( rc == 0 )); then
        pro_restore_accounts "$st/x/accounts"
        if pro_restore_files "$st/x/rootfs"; then
            pro_load_env
            [[ -n "$BACKUP_PASS" ]] || { BACKUP_PASS="$pass"; pro_save_env; }
            pro_restore_services
        else err "Copying files failed."; rc=1; fi
    else
        err "Base installation failed. Check $LOG_FILE"
    fi
    exec 9>&-
    rm -rf "$st"
    unset EG_NO_BACKUP
    if (( rc == 0 )); then
        pro_dns_reminder
        backup_mark_dirty        # the new server sends its own backup + code
    fi
    pause
    return $rc
}

pro_dns_reminder() {
    local d; d="$(get_domain)"
    echo
    ui_title "RESTORE FINISHED"
    if domain_is_dual; then
        ui_kv "SSH A" "$d"
        ui_kv "V2Ray A" "$(get_domain_v2)"
    else
        ui_kv "A record" "${d:-your domain}"
    fi
    ui_kv "Value" "$(get_ip)"
    ui_kv "Proxy" "DNS only"
    [[ -n "$(sdns_nshost)" ]] && ui_kv "NS host" "$(sdns_nshost)"
    [[ -d "$APP_DIR/openvpn" ]] && ! ovpn_modern && ui_kv "OpenVPN" "reinstall: 8 → 1"
    ui_bot
    ui_copyline "RUN ON THE OLD VPS" "systemctl disable --now eyad-tgbot eyadtech-tgbot"
}

# ---------------------------------- SSL -------------------------------------
pro_install_ssl_cron() {   # daily safety net: acme.sh has its own renewal cron, this adds the ZeroSSL failover
    ensure_pkg cron crontab || return 1
    install_cert_hook
    printf 'PATH=%s\n45 2 * * * root /usr/local/bin/menu --renew-ssl >/dev/null 2>&1\n' "$PATH" > "$SSL_CRON"
    chmod 644 "$SSL_CRON"
    systemctl enable --now cron >/dev/null 2>&1
    return 0
}

pro_renew_ssl_main() {   # SSH / SSL certificate
    origin_active && return 0
    [[ -n "$(get_domain)" ]] || return 0
    ssl_migrate
    fallback_active && return 0                                  # the hourly retry handles it
    openssl x509 -checkend $((20 * 86400)) -noout -in "$SSL_FULLCHAIN" >/dev/null 2>&1 && return 0
    if ! SSL_FORCE=1 reissue_all >>"$LOG_FILE" 2>&1; then
        pro_tg_message "⚠️ <b>SSL renewal failed</b> on <code>$(get_ip)</code>. Check DNS (grey cloud) and port 80." || true
        return 1
    fi
}

pro_renew_ssl_v2() {     # V2Ray / Xray certificate (dual mode only), independent of the SSH one
    domain_is_dual || return 0
    openssl x509 -checkend $((20 * 86400)) -noout -in "$V2_FULLCHAIN" >/dev/null 2>&1 && return 0
    local d; d="$(get_domain_v2)"
    # SSL_FORCE: without it acme.sh may skip the order and redeploy the old certificate
    if ! SSL_FORCE=1 issue_v2_ssl "$d" >>"$LOG_FILE" 2>&1; then
        pro_tg_message "⚠️ <b>V2Ray SSL renewal failed</b> for <code>$d</code> on <code>$(get_ip)</code>. Check DNS (grey cloud) and port 80." || true
        return 1
    fi
}

pro_renew_ssl() {       # CLI: menu --renew-ssl
    local rc=0
    pro_renew_ssl_main || rc=1
    pro_renew_ssl_v2 || rc=1       # tried even when the SSH renewal failed
    return $rc
}

pro_selfsigned() {
    local cn tmp
    ensure_pkg openssl openssl || return 1
    cn="$(get_host)"; mkdir -p /etc/stunnel
    tmp="$(mktemp -d)" || return 1
    openssl req -x509 -nodes -newkey rsa:2048 -days 3650 -sha256 -subj "/CN=$cn" \
        -keyout "$tmp/key" -out "$tmp/crt" >/dev/null 2>&1 || { rm -rf "$tmp"; return 1; }
    [[ -f "$STUNNEL_PEM" ]] && cp -a "$STUNNEL_PEM" "$STUNNEL_PEM.old"
    ( umask 077; cat "$tmp/key" "$tmp/crt" > "$STUNNEL_PEM" ); chmod 600 "$STUNNEL_PEM"
    rm -rf "$tmp"
    systemctl is-active --quiet stunnel4 && systemctl restart stunnel4
    return 0
}

pro_ssl_menu() {
    local c
    while true; do
        ui_menu_page "PRO TOOLS › LONG-TERM SSL"
        ui_title "STATUS"
        ui_kv "Auto-renew" "$([[ -f "$SSL_CRON" ]] && echo "on (02:45)" || echo off)"
        ui_kv "Stunnel" "$([[ -f "$STUNNEL_PEM" ]] && openssl x509 -enddate -noout -in "$STUNNEL_PEM" 2>/dev/null | cut -d= -f2 || echo none)"
        origin_active && ui_kv "Mode" "Origin CA"
        ui_bot
        ui_opts "1:Enable daily auto-renew" "2:Renewal pre-check" "3:10-year self-signed cert"
        ui_select c
        case "$c" in
            1) if pro_install_ssl_cron; then ok "Daily renewal at 02:45."; else err "Could not install."; fi
               has_tls || warn "No certificate yet: menu → 10 → 1."; pause ;;
            2) ssl_precheck; pause ;;
            3) if [[ -f "$STUNNEL_PEM" ]] && ! confirm "Replace the current stunnel.pem?"; then continue; fi
               if pro_selfsigned; then ok "Created $STUNNEL_PEM (self-signed, 3650 days)."; else err "Failed."; fi; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# -------------------------------- WATCHDOG ----------------------------------
pro_has_unit() { systemctl cat "$1.service" >/dev/null 2>&1; }
pro_ssh_unit() { if systemctl cat ssh.service >/dev/null 2>&1; then echo ssh; else echo sshd; fi; }

pro_services() {    # installed AND wanted (enabled or running); a disabled service is left alone
    local s
    pro_ssh_unit
    for s in eyad-ws-ssh nginx haproxy xray udp-custom eyad-slowdns stunnel4 eyadtech-limiter eyad-tgbot \
             eyad-udpgw eyad-hysteria eyad-openvpn@udp eyad-openvpn@tcp openvpn-server@eyad-udp openvpn-server@eyad-tcp \
             eyad-ovpn-proxy eyad-ovpn-ssl tlsp-server; do
        pro_has_unit "$s" || continue
        [[ "$s" == stunnel4 ]] && ! compgen -G "/etc/stunnel/*.conf" >/dev/null && continue
        systemctl is-enabled --quiet "$s" 2>/dev/null || systemctl is-active --quiet "$s" || continue
        echo "$s"
    done
}

pro_ports() {       # pro_ports <service>  -> "tcp:22" / "udp:5300" lines
    local p f
    case "$1" in
        ssh|sshd)     echo "tcp:$(ssh_port_now)" ;;
        eyad-ws-ssh)  echo "tcp:$PORT_SSHWS" ;;
        nginx)        for p in 80 8081; do grep -qE "listen[[:space:]]+(127\.0\.0\.1:)?$p[ ;]" "$NGINX_CONF" 2>/dev/null && echo "tcp:$p"; done ;;
        haproxy)      for p in 443 $TLS_EXTRA_PORTS; do grep -qE "bind[[:space:]].*:$p([[:space:]]|$)" "$HAP_CFG" 2>/dev/null && echo "tcp:$p"; done ;;
        xray)         jq -r '.inbounds[]? | select(.port|type=="number") | "tcp:\(.port)"' "$XRAY_CONF" 2>/dev/null ;;
        udp-custom)   p="$(udpc_port)"; [[ -n "$p" ]] && echo "udp:$p" ;;
        eyad-slowdns) echo "udp:$SDNS_PORT" ;;
        eyad-udpgw)   echo "tcp:7300" ;;
        tlsp-server)  echo "tcp:$(tlsp_get TLSP_PORT 8885)" ;;
        eyad-ovpn-ssl)   p="$(ovpn_bridge_get TLS_PORT)";  [[ -n "$p" ]] && echo "tcp:$p" ;;
        eyad-ovpn-proxy) p="$(ovpn_bridge_get HTTP_PORT)"; [[ -n "$p" ]] && echo "tcp:$p" ;;
        eyad-hysteria) echo "udp:$(hy_port)" ;;
        eyad-openvpn@udp|openvpn-server@eyad-udp) p="$(ovpn_port udp)"; [[ -n "$p" ]] && echo "udp:$p" ;;
        eyad-openvpn@tcp|openvpn-server@eyad-tcp) p="$(ovpn_port tcp)"; [[ -n "$p" ]] && echo "tcp:$p" ;;
        stunnel4)     for f in /etc/stunnel/*.conf; do awk -F= '/^[[:space:]]*accept[[:space:]]*=/{gsub(/[[:space:]]/,"",$2); n=split($2,a,":"); print "tcp:" a[n]}' "$f"; done 2>/dev/null ;;
    esac
}

pro_listening() {   # <tcp|udp> <port>
    ss -tulpn 2>/dev/null | awk -v pr="$1" -v p="$2" '$1==pr { n=split($5,a,":"); if (a[n]==p) f=1 } END { exit !f }'
}

pro_probe() {       # is it answering, not only listening?
    case "$1" in
        ssh|sshd)    timeout 8 bash -c 'exec 3<>/dev/tcp/127.0.0.1/"$0" && head -c4 <&3 | grep -q SSH-' "$(ssh_port_now)" 2>/dev/null ;;
        nginx)       pro_listening tcp 8081 || return 0; curl -s -o /dev/null --max-time 8 --haproxy-protocol http://127.0.0.1:8081/ ;;
        eyad-ws-ssh) timeout 8 bash -c 'exec 3<>/dev/tcp/127.0.0.1/"$0" && printf "GET / HTTP/1.1\r\nUpgrade: websocket\r\n\r\n" >&3 && head -n1 <&3 | grep -q 101' "$PORT_SSHWS" 2>/dev/null ;;
        *)           return 0 ;;
    esac
}

pro_healthy() {     # <service>  -> WD_WHY on failure
    local s="$1" spec
    if ! systemctl is-active --quiet "$s"; then
        # newer Ubuntu starts sshd on demand through ssh.socket
        [[ "$s" == ssh ]] && systemctl is-active --quiet ssh.socket || { WD_WHY="not running"; return 1; }
    fi
    for spec in $(pro_ports "$s"); do
        pro_listening "${spec%%:*}" "${spec##*:}" || { WD_WHY="port ${spec/:/ } not listening"; return 1; }
    done
    pro_probe "$s" || { WD_WHY="not responding"; return 1; }
}

pro_config_ok() {   # never restart a service into a broken config
    case "$1" in
        ssh|sshd) mkdir -p /run/sshd; sshd -t ;;
        nginx)    nginx -t ;;
        haproxy)  haproxy -c -f "$HAP_CFG" ;;
        xray)     xray run -test -c "$XRAY_CONF" ;;
        eyad-openvpn@udp) ovpn_config_ok udp ;;
        eyad-openvpn@tcp) ovpn_config_ok tcp ;;
    esac >/dev/null 2>&1
}

pro_wd_log() { echo "$(date '+%F %T') $*" >> "$WD_LOG"; }
pro_wd_alert() {    # <key> <html>   at most one alert per key every 10 minutes
    local mark="/run/eyadtech-alert-$1"
    [[ -n "$(find "$mark" -mmin -10 2>/dev/null)" ]] && return 0
    touch "$mark"
    pro_tg_message "$2" || pro_wd_log "alert not sent: $PRO_TG_ERR"
}

pro_conf_file() {   # <service>  -> the config file that can be rolled back
    case "$1" in xray) echo "$XRAY_CONF" ;; nginx) echo "$NGINX_CONF" ;; haproxy) echo "$HAP_CFG" ;; *) return 1 ;; esac
}
pro_snapshot() {    # keep the last config that passed its test on a healthy service
    local f d="$EG_STATE/lastgood"
    f="$(pro_conf_file "$1")" && [[ -s "$f" ]] || return 0
    cmp -s "$f" "$d/$1" && return 0
    pro_config_ok "$1" || return 0
    mkdir -p "$d" && chmod 700 "$d" && cp -f "$f" "$d/$1"
}
pro_rollback() {    # put the last good config back; undo if it fails the test too
    local f d="$EG_STATE/lastgood"
    f="$(pro_conf_file "$1")" && [[ -s "$d/$1" && -f "$f" ]] || return 1
    cp -f "$f" "$d/$1.broken" || return 1
    cat "$d/$1" > "$f"      # keeps the owner and mode of the live file
    pro_config_ok "$1" && return 0
    cat "$d/$1.broken" > "$f"; return 1
}
pro_disk_guard() {  # a full disk stops services: free space at 90 %
    local use; use="$(df -P / | awk 'NR==2{gsub(/%/,"",$5); print $5}')"
    [[ "$use" =~ ^[0-9]+$ ]] && (( use >= 90 )) || return 0
    journalctl --vacuum-size=100M >/dev/null 2>&1
    find /var/log -xdev -type f -name '*.log' -size +50M -exec truncate -s 0 {} + 2>/dev/null
    apt-get clean >/dev/null 2>&1
    pro_wd_log "disk was ${use}% full: logs and package cache cleaned"
    pro_wd_alert disk "🧹 Disk on <code>$(get_ip)</code> was ${use}% full. Old logs cleaned."
}
pro_watchdog_auto() {   # on by default, unless the owner removed or paused it
    [[ -f "$APP_DIR/.watchdog_off" || -f "$WD_PAUSE" ]] && return 0
    pro_watchdog_install
}

pro_db_sane() {     # <file>: an empty file is valid (all users deleted); garbage is not
    [[ -f "$1" ]] || return 1
    [[ "$(tr -d '\0' < "$1" | wc -c)" -eq "$(wc -c < "$1")" ]] || return 1
    if [[ "$1" == *.json ]]; then
        ! command -v jq >/dev/null 2>&1 || jq empty "$1" >/dev/null 2>&1
    else
        ! grep -vqE '^[[:space:]]*(#.*)?$|\|' "$1"
    fi
}
pro_data_guard() {  # keep copies of the user databases; bring back a lost or corrupted one
    local n f d="$EG_STATE/userdata" day
    mkdir -p "$d/last" && chmod 700 "$d" "$d/last" || return 0
    day="$d/$(date +%F)"
    (
        flock -w 20 8 || exit 0     # same lock as the account engine
        for n in ssh_accounts.db xray_users.db user_limits.db user_quotas.db suspended_xray.json; do
            f="$APP_DIR/$n"
            if pro_db_sane "$f"; then
                cmp -s "$f" "$d/last/$n" || cp -p "$f" "$d/last/$n"
                [[ -f "$day/$n" ]] || { mkdir -p "$day" && chmod 700 "$day" && cp -p "$f" "$day/$n"; }
            elif [[ -f "$d/last/$n" ]]; then
                [[ -f "$f" ]] && cp -p "$f" "$d/$n.broken"
                cp -p "$d/last/$n" "$f" || continue
                pro_wd_log "user data: $n was lost or corrupted, restored"
                pro_wd_alert "data-$n" "🗂 <code>$n</code> on <code>$(get_ip)</code> was lost or corrupted. Restored the last good copy."
            fi
        done
    ) 8>"$EG_LOCK"
    # daily copies: keep the newest 7
    find "$d" -mindepth 1 -maxdepth 1 -type d -name '20*' | sort -r | tail -n +8 | xargs -r rm -rf
}
pro_ws_ok() {       # <url> [curl args]: does a WebSocket upgrade go all the way through?
    local url="$1" code; shift
    code="$(curl -sk -o /dev/null -w '%{http_code}' --http1.1 --max-time 5 -H 'Connection: Upgrade' \
        -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
        -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' "$@" "$url" 2>/dev/null)"
    [[ "$code" == 101 ]]
}
pro_path_one() {    # <key> <label> <units> <url> [curl args]
    local key="$1" label="$2" units="$3" mark="$EG_STATE/path_$1" u; shift 3
    if pro_ws_ok "$@"; then touch "$mark"; rm -f "$mark.tried"; return 0; fi
    [[ -f "$mark" ]] || return 0              # never worked here: not ours to fix
    sleep 3; pro_ws_ok "$@" && return 0
    pro_strike "path_$key" 15 || return 0       # three failed checks in a row before touching it
    # one repair attempt per 30 minutes: never a restart loop
    [[ -n "$(find "$mark.tried" -mmin -30 2>/dev/null)" ]] && return 0
    touch "$mark.tried"
    for u in $units; do
        systemctl is-enabled --quiet "$u" 2>/dev/null || continue
        pro_config_ok "$u" && systemctl restart "$u" 2>>"$WD_LOG"
    done
    sleep 3
    if pro_ws_ok "$@"; then
        pro_wd_log "path $label: was broken, repaired"
        pro_wd_alert "path-$key" "♻️ Connection path <b>$label</b> on <code>$(get_ip)</code> was broken. Repaired."
    else
        pro_wd_log "path $label: STILL BROKEN"
        pro_wd_alert "path-$key" "🚨 Connection path <b>$label</b> on <code>$(get_ip)</code> is broken and a restart did not fix it."
    fi
}
pro_path_check() {  # test what a client uses: port -> web server -> VPN service
    local d d2; d="$(get_domain)"; d2="$(get_domain_v2)"
    mkdir -p "$EG_STATE"
    pro_choked && return 0                      # busy server: slow answers prove nothing
    pro_path_one ws80 "VLESS · 80" "xray nginx" "http://127.0.0.1:80/vless" -H "Host: ${d:-localhost}"
    pro_path_one ssh80 "SSH WS · 80" "eyad-ws-ssh nginx" "http://127.0.0.1:80/" -H "Host: ${d:-localhost}"
    [[ -n "$d2" ]] && pro_path_one ws443 "VLESS · 443" "xray nginx haproxy" "https://$d2/vless" --resolve "$d2:443:127.0.0.1"
    return 0
}

pro_due() {         # <key> <minutes>: true at most once per period
    local mark="$EG_STATE/due_$1"
    mkdir -p "$EG_STATE"
    [[ -n "$(find "$mark" -mmin "-$2" 2>/dev/null)" ]] && return 1
    touch "$mark"
}
pro_keep() {        # <file>: keep a copy, or put the file back if it is gone or empty
    local f="$1" c="$EG_STATE/files$1"
    if [[ -s "$f" ]]; then
        [[ "$(stat -c '%s %Y' "$f")" == "$(stat -c '%s %Y' "$c" 2>/dev/null)" ]] && return 0
        mkdir -p "${c%/*}" && cp -p "$f" "$c.new" && mv -f "$c.new" "$c"
    elif [[ -s "$c" ]]; then
        mkdir -p "${f%/*}" && cp -p "$c" "$f.new" && mv -f "$f.new" "$f" || return 1
        PRO_RESTORED=1
        pro_wd_log "file: restored $f"
        pro_wd_alert "file-${f##*/}" "🧩 <code>$f</code> on <code>$(get_ip)</code> was missing. Restored."
    fi
}
pro_file_guard() {  # only for services that are still enabled: a removed feature stays removed
    local d="${SYSD:-/etc/systemd/system}" u name pattern bin
    [[ -f "$FLAG_FILE" ]] || return 0
    mkdir -p "$EG_STATE/files" && chmod 700 "$EG_STATE/files" || return 0
    PRO_RESTORED=0
    pro_keep /usr/local/bin/menu
    pro_keep "$EG_CORE"
    # unit files: present now, or saved earlier and still linked from a .wants folder
    for u in $( { ls "$d"/eyad*.service "$d"/udp-custom.service "$d"/xray.service 2>/dev/null
                  find "$EG_STATE/files$d" -maxdepth 1 -name '*.service' 2>/dev/null | sed "s|^$EG_STATE/files||"; } | sort -u ); do
        name="${u##*/}"; pattern="$name"
        [[ "$name" == *@.service ]] && pattern="${name%.service}*.service"
        compgen -G "$d/*.wants/$pattern" >/dev/null || continue
        pro_keep "$u"
        [[ -f "$u" ]] || continue
        bin="$(sed -n 's/^ExecStart=[-@+!]*\([^ ]*\).*/\1/p' "$u" | tail -n1)"
        case "$bin" in /usr/local/*|/etc/*|/opt/*) pro_keep "$bin" ;; esac
    done
    # keys and configs that no ExecStart names, for engines that are still enabled
    if compgen -G "$d/*.wants/eyad-openvpn@*.service" >/dev/null; then
        for u in ca.crt ca.key ca.srl server.crt server.key tc.key xor.pass scramble_mode; do pro_keep "$OVPN_PKI/$u"; done
        for u in udp tcp; do pro_keep "$OVPN_DIR/eyad-$u.conf"; done
    fi
    compgen -G "$d/*.wants/udp-custom.service" >/dev/null && pro_keep "$UDPC_DIR/config.json"
    (( PRO_RESTORED )) && systemctl daemon-reload
    return 0
}
pro_ssh_guard() {   # a broken sshd_config locks you out at the next restart: undo it now
    local f="${SSHD_CONF:-/etc/ssh/sshd_config}" d="$EG_STATE/lastgood"
    command -v sshd >/dev/null 2>&1 && [[ -f "$f" ]] || return 0
    mkdir -p /run/sshd "$d" && chmod 700 "$d"
    if sshd -t >/dev/null 2>&1; then
        cmp -s "$f" "$d/sshd_config" || cp -p "$f" "$d/sshd_config"
        return 0
    fi
    [[ -s "$d/sshd_config" ]] || return 0
    cp -p "$f" "$d/sshd_config.broken"
    cat "$d/sshd_config" > "$f"
    if sshd -t >/dev/null 2>&1; then
        pro_wd_log "ssh: broken sshd_config replaced with the last good one"
        pro_wd_alert sshd-conf "🔐 Broken SSH config on <code>$(get_ip)</code> was replaced with the last good one."
    else                # the fault is elsewhere: leave the owner's file as it was
        cat "$d/sshd_config.broken" > "$f"
        pro_wd_alert sshd-conf "🛑 SSH config test fails on <code>$(get_ip)</code>. Fix it before any restart."
    fi
}
pro_firewall_guard() {  # SSH, 80 and 443 must stay open; an explicit DENY is respected
    local p st
    command -v ufw >/dev/null 2>&1 || return 0
    st="$(ufw status 2>/dev/null)"
    grep -q '^Status: active' <<<"$st" || return 0
    for p in $(ssh_ports) 80 443; do
        [[ -n "$p" ]] || continue
        grep -qE "^$p(/tcp)?[[:space:]]" <<<"$st" && continue
        ufw allow "$p/tcp" >/dev/null 2>&1 || continue
        pro_wd_log "firewall: reopened $p/tcp"
        pro_wd_alert "fw-$p" "🧱 Port $p on <code>$(get_ip)</code> had no firewall rule. Opened again."
    done
}
pro_ssl_guard() {   # under 10 days left means the normal renewal failed: try again, once a day
    local main=0 v2=0 left=$((10 * 86400))
    [[ -s "${SSL_FULLCHAIN:-}" ]] && ! openssl x509 -checkend "$left" -noout -in "$SSL_FULLCHAIN" >/dev/null 2>&1 && main=1
    domain_is_dual && ! openssl x509 -checkend "$left" -noout -in "$V2_FULLCHAIN" >/dev/null 2>&1 && v2=1
    (( main || v2 )) || return 0
    pro_due ssl 1440 || return 0
    pro_wd_log "ssl: certificate missing or expiring within 10 days (ssh=$main v2ray=$v2), renewing"
    pro_renew_ssl 9>&- >/dev/null 2>&1
    if (( main )) && ! openssl x509 -checkend "$left" -noout -in "$SSL_FULLCHAIN" >/dev/null 2>&1; then
        pro_wd_alert ssl "🔒 Certificate on <code>$(get_ip)</code> expires within 10 days and was not renewed. Check DNS and port 80."
    fi
    if (( v2 )) && ! openssl x509 -checkend "$left" -noout -in "$V2_FULLCHAIN" >/dev/null 2>&1; then
        pro_wd_alert ssl-v2 "🔒 V2Ray certificate (<code>$(get_domain_v2)</code>) on <code>$(get_ip)</code> is missing or expires within 10 days and was not renewed. Check DNS and port 80."
    fi
    return 0
}
pro_ram_guard() {   # under 7 % free twice in a row: restart the heaviest VPN service
    local free mark="$EG_STATE/ram_low" u m top="" max=0
    free="$(awk '/^MemTotal/{t=$2} /^MemAvailable/{a=$2} END{if (t) printf "%d", a*100/t}' "${MEMINFO:-/proc/meminfo}")"
    [[ "$free" =~ ^[0-9]+$ ]] || return 0
    if (( free >= 7 )); then rm -f "$mark"; return 0; fi
    [[ -f "$mark" ]] || { mkdir -p "$EG_STATE"; touch "$mark"; return 0; }
    pro_due ram 30 || return 0
    for u in xray nginx haproxy eyad-ws-ssh udp-custom eyad-hysteria eyad-slowdns eyad-udpgw eyad-tgbot; do
        m="$(systemctl show -p MemoryCurrent --value "$u" 2>/dev/null)"
        [[ "$m" =~ ^[0-9]{1,15}$ ]] && (( m > max )) && { max=$m; top=$u; }
    done
    [[ -n "$top" ]] && pro_config_ok "$top" && systemctl restart "$top" 2>>"$WD_LOG"
    pro_wd_log "ram: ${free}% free, restarted ${top:-nothing}"
    pro_wd_alert ram "🧠 Memory low on <code>$(get_ip)</code> (${free}% free). Restarted: ${top:-nothing}."
}
pro_strike() {      # <key>: true on the third failed check in a row; <minutes> = longest gap between checks
    local f="$EG_STATE/strike_$1" n
    mkdir -p "$EG_STATE"
    [[ -n "$(find "$f" -mmin "-${2:-5}" 2>/dev/null)" ]] || rm -f "$f"
    n=$(( $(cat "$f" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$f"
    (( n >= 3 ))
}
pro_restart_allowed() {     # <service>: at most 3 restarts per hour, never a loop
    local f="$EG_STATE/restarts_$1" now recent n=0
    mkdir -p "$EG_STATE"; now="$(date +%s)"
    recent="$(awk -v t=$((now - 3600)) '$1 > t' "$f" 2>/dev/null)"
    [[ -n "$recent" ]] && n="$(wc -l <<<"$recent")"
    (( n < 3 )) || return 1
    printf '%s\n' ${recent} "$now" > "$f"
}
pro_night_report() {    # services, resources and what each account used today
    local s down="" state disk ram n usage
    for s in $(pro_services); do systemctl is-active --quiet "$s" || down+="$s "; done
    state="✅ all running"; [[ -n "$down" ]] && state="❌ down: $down"
    disk="$(df -P / | awk 'NR==2{print $5}')"
    ram="$(awk '/^MemTotal/{t=$2} /^MemAvailable/{a=$2} END{if (t) printf "%d%%", a*100/t}' "${MEMINFO:-/proc/meminfo}")"
    n="$(grep -c "^$(date -d yesterday +%F)\|^$(date +%F)" "$WD_LOG" 2>/dev/null)"
    usage="$(sort -t'|' -k4,4nr "$APP_DIR/user_quotas.db" 2>/dev/null \
        | awk -F'|' '$4 > 0 { t += $4; if (++c <= 15) printf "%s (%s): %.2f GB\n", $2, $1, $4/1073741824 }
                     END { printf "Total: %.2f GB, %d accounts", t/1073741824, c }')"
    local day_gb hours month_gb
    read -r day_gb hours month_gb < <(eg bw 2>/dev/null)
    pro_tg_message "📋 <b>Night report</b> <code>$(get_ip)</code>
Services: $state
Events since yesterday: ${n:-0}
Server traffic: ${day_gb:-?} GB (last ${hours:-?}h) · ${month_gb:-?} GB this month
Disk used: $disk · RAM free: $ram
$usage"
}
pro_usage_reset() {     # consumed GB back to 0; a copy of the old counters is kept 30 days
    local q="$APP_DIR/user_quotas.db" d="$EG_STATE/usage" proto name cap used
    [[ -f "$APP_DIR/.keep_usage" || ! -s "$q" ]] && return 0
    mkdir -p "$d" && chmod 700 "$d" && cp -p "$q" "$d/$(date +%F).db" || return 1   # no copy, no reset
    find "$d" -name '*.db' -mtime +30 -delete
    while IFS='|' read -r proto name cap used; do
        [[ "$cap" =~ ^[0-9]+$ && "$used" =~ ^[0-9]+$ ]] && (( used > 0 )) || continue
        eg quota-set "$proto" "$name" "$cap" --reset </dev/null >/dev/null 2>&1 \
            || pro_wd_log "usage: could not reset $proto $name"
    done < "$d/$(date +%F).db"
    pro_wd_log "usage: counters reset"
}
# ---------------------------- REBOOT BUDGET ----------------------------------
REBOOT_COUNT="/var/lib/eyadtech/reboot_count"   # "YYYY-MM-DD N" on disk, so the daily cap survives the reboots it counts
MAX_REBOOTS_PER_DAY=2

pro_reboot_today() {   # -> overload reboots already made today (0 on a new day or an unreadable file)
    local d="" c=0
    if [[ -r "$REBOOT_COUNT" ]]; then read -r d c < "$REBOOT_COUNT"; fi
    [[ "$d" == "$(date +%F)" && "$c" =~ ^[0-9]+$ ]] || c=0
    echo "$c"
}

pro_reboot_budget_ok() { (( $(pro_reboot_today) < MAX_REBOOTS_PER_DAY )); }

pro_reboot_count_bump() {   # written before the reboot (and synced by the caller), so the reboot is counted
    local c; c="$(pro_reboot_today)"
    mkdir -p /var/lib/eyadtech
    printf '%s %d\n' "$(date +%F)" $((c + 1)) > "$REBOOT_COUNT.tmp" && mv -f "$REBOOT_COUNT.tmp" "$REBOOT_COUNT"
}

pro_reboot_guard() {    # 0 = safe to reboot now. The watchdog already holds PRO_LOCK, so no restore can run.
    # Waits up to 60 s for a backup sender, and refuses while an SSL renewal or a backup is still running.
    exec 6>"$BK_LOCK" 8>/run/eyadtech-ssl-retry.lock || return 1
    if flock -w 60 6 && flock -n 8 \
       && ! pgrep -f 'menu --(renew-ssl|ssl-retry|auto-backup|tg-backup|backup)' >/dev/null 2>&1 \
       && ! pgrep -f 'acme\.sh' >/dev/null 2>&1; then
        return 0
    fi
    exec 6>&- 8>&-
    return 1
}

pro_night() {       # 03:00 Morocco time, once a day: report, reset usage, reboot
    local hour minute day mark="$EG_STATE/night_day" up s
    hour="$(TZ=Africa/Casablanca date +%H)"; minute="$(TZ=Africa/Casablanca date +%M)"; day="$(TZ=Africa/Casablanca date +%F)"
    [[ "$hour" == 03 ]] && (( 10#$minute <= 5 )) || return 0
    [[ "$(cat "$mark" 2>/dev/null)" == "$day" ]] && return 0
    mkdir -p "$EG_STATE"; echo "$day" > "$mark" || return 0     # written first: never twice a night
    pro_night_report || pro_wd_log "night: report not sent"
    pro_usage_reset
    [[ -f "$APP_DIR/.no_night_reboot" ]] && return 0
    read -r up _ < "${UPTIMEF:-/proc/uptime}"
    (( ${up%.*} >= 3600 )) || return 0
    pgrep -x 'apt-get|apt|dpkg' >/dev/null 2>&1 && { pro_wd_log "night: reboot skipped, package install running"; return 0; }
    # a broken config would not come back up after a reboot
    for s in $(pro_services) ssh; do
        if ! pro_config_ok "$s" || { [[ "$s" == ssh ]] && ! sshd -t >/dev/null 2>&1; }; then
            pro_wd_log "night: reboot skipped, $s config test failed"
            pro_wd_alert night "🛑 <code>$(get_ip)</code>: night reboot skipped, $s config is broken."
            return 0
        fi
    done
    pro_reboot_guard || { pro_wd_log "night: reboot skipped, a backup or SSL renewal is running"; return 0; }
    touch "$REBOOT_PENDING"; pro_wd_log "night: rebooting"
    eg bw >/dev/null 2>&1; sync
    reboot
}

pro_watchdog_run() {    # CLI: menu --watchdog
    local s why host
    [[ -f "$WD_PAUSE" ]] && return 0
    exec 9>"$PRO_LOCK"; flock -n 9 || return 0
    host="$(get_ip)"
    pro_disk_guard
    pro_data_guard
    pro_file_guard
    pro_ssh_guard
    pro_firewall_guard
    if shield_on && [[ -f "$DDOS_UNIT" ]] && ! iptables -C INPUT -j EYAD_DDOS 2>/dev/null; then
        systemctl restart eyad-ddos-shield && pro_wd_log "DDoS shield rules restored"
    fi
    pro_ssl_guard
    pro_ram_guard
    pro_choke_check
    for s in $(pro_services); do
        pro_healthy "$s" && { rm -f "$EG_STATE/strike_$s"; pro_snapshot "$s"; continue; }
        sleep 3; pro_healthy "$s" && continue          # confirm before touching anything
        why="$WD_WHY"; pro_wd_log "$s: $why"
        # running but slow: a busy server answers late, and a restart would cut everyone off
        if [[ "$why" != "not running" ]]; then
            pro_choked && continue
            pro_strike "$s" || continue
        fi
        [[ "$s" == xray ]] && xray_log_perms >/dev/null 2>&1
        if ! pro_config_ok "$s" && pro_rollback "$s"; then
            pro_wd_log "$s: broken config replaced with the last good one"
            pro_wd_alert "$s-rollback" "⏪ <b>$s</b> on <code>$host</code>: broken config replaced with the last good one. Check your recent changes."
        fi
        if ! pro_config_ok "$s"; then
            pro_wd_log "$s: config test failed, not restarted"
            pro_wd_alert "$s" "🛑 <b>$s</b> on <code>$host</code>: $why and its config test fails. Fix it by hand."
            continue
        fi
        if ! pro_restart_allowed "$s"; then
            pro_wd_alert "$s-loop" "🚨 <b>$s</b> on <code>$host</code> keeps failing ($why). Already restarted 3 times this hour."
            continue
        fi
        systemctl reset-failed "$s" 2>/dev/null
        systemctl restart "$s" 2>>"$WD_LOG"
        [[ "$s" == udp-custom || "$s" == *openvpn* ]] && ovpn_nat_refresh
        sleep 3
        if pro_healthy "$s"; then
            pro_wd_log "$s: restarted, OK"
            pro_wd_alert "$s" "♻️ <b>$s</b> on <code>$host</code> was $why. Restarted successfully."
        else
            pro_wd_log "$s: STILL FAILING ($WD_WHY)"
            pro_wd_alert "$s-down" "🚨 <b>$s</b> on <code>$host</code> is still down: $WD_WHY"
        fi
    done
    pro_due path_check 5 && pro_path_check
    # SlowDNS also needs its 53 -> 5300 redirect (a firewall reload can drop it)
    if systemctl is-enabled --quiet eyad-slowdns-nat 2>/dev/null \
       && ! iptables -t nat -C PREROUTING -p udp --dport 53 -j REDIRECT --to-ports "$SDNS_PORT" 2>/dev/null; then
        systemctl restart eyad-slowdns-nat && pro_wd_log "SlowDNS NAT rule restored"
    fi
    if ovpn_modern && systemctl is-enabled --quiet eyad-openvpn-nat 2>/dev/null \
       && ! iptables -t nat -C PREROUTING -p udp --dport "$OVPN_PORT" -m addrtype --dst-type LOCAL -j ACCEPT 2>/dev/null; then
        systemctl restart eyad-openvpn-nat && pro_wd_log "OpenVPN NAT rules restored"
    fi
    pro_night
    exec 9>&-
}

pro_dropins() {
    local s d
    for s in $(pro_services); do
        d="/etc/systemd/system/$s.service.d"; mkdir -p "$d" || return 1
        printf '# EYAD TECH auto-heal\n[Unit]\nStartLimitIntervalSec=300\nStartLimitBurst=5\n\n[Service]\nRestart=always\nRestartSec=3\n' > "$d/eyad-autoheal.conf"
    done
    systemctl daemon-reload
}

pro_watchdog_install() {
    ensure_pkg cron crontab || return 1
    command -v ss >/dev/null || ensure_pkg iproute2 ss || return 1
    mkdir -p "$APP_DIR"
    printf '#!/bin/sh\nm=/usr/local/bin/menu\n[ -s "$m" ] || cp -p %s/files"$m" "$m"\nexec "$m" --watchdog\n' "$EG_STATE" > "$WD_SCRIPT"; chmod 700 "$WD_SCRIPT"
    pro_dropins || return 1
    printf 'PATH=%s\n*/2 * * * * root %s >/dev/null 2>&1\n' "$PATH" "$WD_SCRIPT" > "$WD_CRON"; chmod 644 "$WD_CRON"
    printf '%s {\n    weekly\n    rotate 4\n    compress\n    missingok\n    notifempty\n}\n' "$WD_LOG" > /etc/logrotate.d/eyadtech-watchdog
    systemctl enable --now cron >/dev/null 2>&1
    rm -f "$WD_PAUSE" "$APP_DIR/.watchdog_off"; touch "$APP_DIR/.watchdog_on"
}

pro_watchdog_remove() {
    mkdir -p "$APP_DIR"; touch "$APP_DIR/.watchdog_off"
    rm -f "$WD_CRON" "$WD_SCRIPT" "$APP_DIR/.watchdog_on" "$WD_PAUSE" /etc/systemd/system/*.service.d/eyad-autoheal.conf
    systemctl daemon-reload
}

pro_watchdog_menu() {
    local c s
    while true; do
        ui_page "PRO TOOLS › 24/7 WATCHDOG"
        ui_title "STATUS"
        if [[ ! -f "$WD_CRON" ]]; then ui_check skip "not installed"
        elif [[ -f "$WD_PAUSE" ]]; then ui_check warn "paused"
        else ui_check ok "active · every 2 minutes"; fi
        ui_sec "SERVICES"
        for s in $(pro_services); do
            if pro_healthy "$s"; then ui_check ok "$s"; else ui_check fail "$s · $WD_WHY"; fi
        done
        ui_bot
        ui_opts "1:Install / update" "2:Run check now" "3:Pause / Resume" "4:Show log" "5:Remove"
        ui_select c
        case "$c" in
            1) if pro_watchdog_install; then ok "Watchdog installed."; pro_tg_ready || warn "No Telegram: events are only logged."
               else err "Install failed."; fi; pause ;;
            2) pro_watchdog_run; ok "Check finished."; pause ;;
            3) if [[ -f "$WD_PAUSE" ]]; then rm -f "$WD_PAUSE"; ok "Resumed."; else touch "$WD_PAUSE"; ok "Paused."; fi; pause ;;
            4) tail -n 25 "$WD_LOG" 2>/dev/null | cut -c1-150 | ui_block "WATCHDOG LOG"; pause ;;
            5) confirm "Remove watchdog and auto-heal?" && { pro_watchdog_remove; ok "Removed."; }; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ============================================================================
#  INSTANT BACKUP  -  TELEGRAM MIGRATION  -  SHUTDOWN HOOK
# ============================================================================
EG_STATE="/var/lib/eyadtech"                  # per-machine state, never backed up
DIRTY_FLAG="$EG_STATE/backup.dirty"           # "something changed" (watched by systemd)
BACKUP_STAMP="$EG_STATE/backup.pushed"           # epoch of the last backup sent (10 s floor)
BK_LOCK="/run/eyadtech-backup.lock"

save_on_change_backup() {   # every change hook calls this: it only records the change and never blocks
    [[ -n "${EG_NO_BACKUP:-}" ]] && return 0
    mkdir -p "$EG_STATE" 2>/dev/null && touch "$DIRTY_FLAG" 2>/dev/null
    return 0
}
backup_mark_dirty() { save_on_change_backup; }   # older name, same behaviour


shutdown_backup() {     # CLI: menu --shutdown-backup  (systemd ExecStop, 25 s budget): only when something changed
    [[ "$(systemctl is-system-running 2>/dev/null)" == stopping ]] || return 0   # not on a manual stop
    [[ -f "$DIRTY_FLAG" ]] || return 0                                          # nothing changed: no .enc at reboot
    pro_tg_ready && [[ -n "$BACKUP_PASS" ]] || return 0
    # never wait on an IP lookup while the network is going away
    [[ -f "$INFO_FILE" ]] && { IFS= read -r SERVER_IP; IFS= read -r SERVER_ISP; IFS= read -r SERVER_CITY; } < "$INFO_FILE"
    SERVER_IP="${SERVER_IP:-Unknown}"
    PRO_TG_MAXTIME=12; PRO_TG_CONNECT=4; PRO_LOCK_WAIT=2; PRO_URGENT=1
    if pro_send_and_clear; then pro_wd_log "shutdown backup sent: $PRO_LAST"
    else pro_wd_log "shutdown backup FAILED: $PRO_TG_ERR"; return 1; fi
}

eyad_hooks_install() {
    mkdir -p "$EG_STATE" "$APP_DIR"
    # remove what the retired VPS expiry feature left on the server
    rm -f /etc/cron.d/eyadtech-vps "$APP_DIR/vps_meta" "$EG_STATE/vps_reminded" /run/eyadtech-vps.lock
    # old 6/12/24 h Telegram schedule: if it was on, it becomes the 48 h schedule
    if [[ -f /etc/cron.d/eyadtech-autobackup ]]; then
        rm -f /etc/cron.d/eyadtech-autobackup
        pro_tg_ready && [[ -n "$BACKUP_PASS" ]] && pro_schedule_write >/dev/null 2>&1
    fi
    command -v systemctl >/dev/null 2>&1 || return 0
    # purge the old instant-backup watcher: it sent a .enc after every account change
    systemctl stop eyad-debounce-backup.path eyad-debounce-backup.service 2>/dev/null
    systemctl disable eyad-debounce-backup.path eyad-debounce-backup.service 2>/dev/null
    rm -f /etc/systemd/system/eyad-debounce-backup.path /etc/systemd/system/eyad-debounce-backup.service
    systemctl daemon-reload
    # the emergency push runs while the network is still up (stop order = reverse of start order)
    systemctl disable --now eyadtech-shutdown-backup.service >/dev/null 2>&1
    rm -f /etc/systemd/system/eyadtech-shutdown-backup.service
    cat > /etc/systemd/system/eyad-shutdown-backup.service <<'UNIT'
[Unit]
Description=EYAD TECH emergency encrypted backup before shutdown / reboot
DefaultDependencies=no
After=network-online.target network.target nss-lookup.target
Wants=network-online.target
Conflicts=shutdown.target reboot.target halt.target
Before=shutdown.target reboot.target halt.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/true
ExecStop=/usr/local/bin/menu --shutdown-backup
TimeoutStopSec=25

[Install]
WantedBy=multi-user.target
UNIT
    systemctl daemon-reload
    systemctl enable --now eyad-shutdown-backup.service >/dev/null 2>&1 \
        || echo "WARNING: backup hooks could not be enabled"
    return 0
}

# --------------------------- TELEGRAM MIGRATION -----------------------------
# ---- migration token: eyad-migrate://v2.<base64url of an encrypted payload>
# The payload (bot token, chat, backup file id) is encrypted with the backup
# password, so a copied token is useless without that password. The password is typed at restore.
mig_token() {           # mig_token <file_id>  -> prints the token, rc 1 on failure
    local fid="$1" pl enc out rc=1
    pro_load_env
    [[ -n "$BACKUP_PASS" && -n "$BOT_TOKEN" && "$fid" =~ ^[A-Za-z0-9_-]+$ ]] || return 1
    pl="$(mktemp)" && enc="$(mktemp)" || return 1
    chmod 600 "$pl" "$enc"
    {
        printf 'BOT_TOKEN=%s\n' "$BOT_TOKEN"
        printf 'CHAT_ID=%s\n' "$CHAT_ID"
        printf 'FILE_ID=%s\n' "$fid"
    } > "$pl"
    if printf '%s\n' "$BACKUP_PASS" | eb_crypt seal "$pl" "$enc" 2>/dev/null; then
        out="$(base64 -w0 "$enc" | tr '+/' '-_' | tr -d '=')"
        printf 'eyad-migrate://v3.%s\n' "$out"; rc=0
    fi
    rm -f "$pl" "$enc"
    return $rc
}

tg_deps() {
    command -v curl >/dev/null && command -v jq >/dev/null && command -v openssl >/dev/null && return 0
    info "Installing curl, jq, openssl ..."
    { apt-get update -y && DEBIAN_FRONTEND=noninteractive apt-get install -y curl jq openssl ca-certificates; } >>"$LOG_FILE" 2>&1
    command -v curl >/dev/null && command -v jq >/dev/null && command -v openssl >/dev/null
}

tg_ask_creds() {        # sets BOT_TOKEN and BACKUP_PASS
    local v
    pro_load_env
    ui_secret "Bot token${BOT_TOKEN:+ [saved]}" v
    v="${v//[[:space:]]/}"; BOT_TOKEN="${v:-$BOT_TOKEN}"
    [[ "$BOT_TOKEN" =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || { err "That does not look like a bot token."; return 1; }
    ui_secret "Backup password${BACKUP_PASS:+ [saved]}" v
    BACKUP_PASS="${v:-$BACKUP_PASS}"
    [[ -n "$BACKUP_PASS" ]] || { err "The backup password is required."; return 1; }
}

tg_download() {         # tg_download <file_id>  -> TG_FILE
    local path
    pro_tg_api getFile --data-urlencode "file_id=$1" || { err "Telegram: $PRO_TG_ERR"; return 1; }
    path="$(jq -r '.result.file_path // empty' <<<"$PRO_TG_OUT")"
    [[ "$path" =~ ^[A-Za-z0-9_./-]+$ && "$path" != *..* ]] || { err "Telegram returned no usable file path."; return 1; }
    TG_FILE="$PRO_DIR/eyadtech-backup-tg-$(date +%Y%m%d-%H%M%S).enc"
    ( umask 077
      printf 'url = "https://api.telegram.org/file/bot%s/%s"\n' "$BOT_TOKEN" "$path" \
        | curl -fsS -K - --connect-timeout 10 --max-time 300 -o "$TG_FILE" ) \
        && [[ -s "$TG_FILE" ]] || { rm -f "$TG_FILE"; err "Download failed."; return 1; }
    ok "Downloaded from Telegram: $TG_FILE"
}

tg_restore_legacy() {   # older codes: eyad-migrate://<FILE_ID>  (bot token and password are typed)
    local code="$1"
    [[ "$code" =~ ^[A-Za-z0-9_-]{20,}$ ]] || { err "That is not a migration code."; pause; return 1; }
    tg_ask_creds && tg_download "$code" || { pause; return 1; }
    PRO_RESTORE_PASS="$BACKUP_PASS" pro_restore "$TG_FILE"
}

tg_restore_token() {    # "Restore via eyad-migrate:// token" (also accepts the older codes)
    local code b64 enc pl pass line k v bot="" chat="" fid=""
    ui_in "Migration token" code
    code="${code//[[:space:]]/}"; code="${code#eyad-migrate://}"
    if [[ "$code" != v[23].* ]]; then tg_restore_legacy "$code"; return; fi
    b64="${code#v?.}"
    [[ "$b64" =~ ^[A-Za-z0-9_-]{20,}$ ]] || { err "That is not a migration token."; pause; return 1; }
    enc="$(mktemp)" && pl="$(mktemp)" || return 1
    chmod 600 "$enc" "$pl"
    b64="${b64//-/+}"; b64="${b64//_//}"
    while (( ${#b64} % 4 )); do b64+="="; done
    if ! printf '%s' "$b64" | base64 -d > "$enc" 2>/dev/null; then
        err "The token is damaged."; rm -f "$enc" "$pl"; pause; return 1
    fi
    ui_secret "Backup password" pass
    if [[ -z "$pass" ]]; then err "The backup password is required."; rm -f "$enc" "$pl"; pause; return 1; fi
    if ! printf '%s\n' "$pass" | eb_crypt open "$enc" "$pl" 2>/dev/null; then
        err "Wrong backup password, or the token is damaged."; rm -f "$enc" "$pl"; pause; return 1
    fi
    rm -f "$enc"
    while IFS= read -r line || [[ -n "$line" ]]; do
        k="${line%%=*}"; v="${line#*=}"
        case "$k" in
            BOT_TOKEN) bot="$v" ;;     CHAT_ID) chat="$v" ;;     FILE_ID) fid="$v" ;;
        esac
    done < "$pl"
    rm -f "$pl"
    if ! [[ "$bot" =~ ^[0-9]+:[A-Za-z0-9_-]+$ && "$chat" =~ ^(-?[0-9]+|@[A-Za-z0-9_]{4,})$ && "$fid" =~ ^[A-Za-z0-9_-]+$ ]]; then
        err "The token is incomplete."; pause; return 1
    fi
    BOT_TOKEN="$bot"; CHAT_ID="$chat"; BACKUP_PASS="$pass"
    ok "Token opened: backup file $fid"
    if tg_download "$fid" && PRO_RESTORE_PASS="$pass" pro_restore "$TG_FILE"; then
        return 0
    fi
    pause; return 1
}

tg_restore_code() { tg_restore_token; }   # "Paste migration code" menu item

tg_wait_forward() {     # -> TG_ID TG_NAME TG_FROM  (10 minutes, Ctrl+C cancels)
    local offset=0 end stop=0 warned=0 pick last
    local -a q=(--data-urlencode 'allowed_updates=["message"]')
    # first call: tells Telegram we want messages (the panel bot only asks for button presses)
    if ! pro_tg_api getUpdates "${q[@]}" --data-urlencode timeout=0; then
        [[ "$PRO_TG_ERR" == *Conflict* ]] || { err "Telegram: $PRO_TG_ERR"; return 1; }
    fi
    echo
    ui_title "FORWARD THE LATEST .enc TO THE BOT"
    ui_kv "Chat" "private"
    ui_kv "Timeout" "10 min (Ctrl+C)"
    ui_bot
    end=$(( $(date +%s) + 600 ))
    trap 'stop=1' INT
    while (( stop == 0 && $(date +%s) < end )); do
        if ! pro_tg_api getUpdates "${q[@]}" --data-urlencode "offset=$offset" --data-urlencode timeout=20; then
            (( stop )) && break
            if [[ "$PRO_TG_ERR" == *Conflict* ]] && (( ! warned )); then
                warn "Another server is using this bot. On the OLD VPS run: systemctl stop eyad-tgbot"
                warned=1
            elif [[ "$PRO_TG_ERR" == *Unauthorized* ]]; then
                err "Wrong bot token."; break
            fi
            sleep 3; continue
        fi
        pick="$(jq -r --arg chat "$CHAT_ID" '
            [ .result[] | .message // empty
              | select(.chat.type == "private")
              | select($chat == "" or ($chat | startswith("@")) or (.chat.id | tostring) == $chat)
              | select((.document.file_name // "") | test("^eyadtech-backup-.*\\.enc$")) ]
            | last // empty
            | [.document.file_id, .document.file_name, (.chat.username // (.chat.id | tostring))] | @tsv' <<<"$PRO_TG_OUT")"
        last="$(jq -r '.result | last | .update_id // empty' <<<"$PRO_TG_OUT")"
        [[ -n "$last" ]] && offset=$(( last + 1 ))
        if [[ -n "$pick" ]]; then
            IFS=$'\t' read -r TG_ID TG_NAME TG_FROM <<<"$pick"
            pro_tg_api getUpdates "${q[@]}" --data-urlencode "offset=$offset" --data-urlencode timeout=0 || true
            trap - INT
            return 0
        fi
    done
    trap - INT
    err "No backup file received."
    return 1
}

tg_restore_forward() {  # method B
    local bot_was=0 got=0
    tg_ask_creds || { pause; return 1; }
    if systemctl is-active --quiet eyad-tgbot 2>/dev/null; then bot_was=1; systemctl stop eyad-tgbot; fi
    tg_wait_forward && got=1
    (( bot_was )) && systemctl start eyad-tgbot
    (( got )) || { pause; return 1; }
    ok "Received $TG_NAME from $TG_FROM"
    tg_download "$TG_ID" || { pause; return 1; }
    PRO_RESTORE_PASS="$BACKUP_PASS" pro_restore "$TG_FILE"
}

tg_migrate_menu() {
    local c
    ui_page "MIGRATE DIRECTLY FROM TELEGRAM"
    tg_deps || { err "Could not install the required tools. See $LOG_FILE"; pause; return 1; }
    ui_opts "1:Paste migration code" "2:Forward .enc to the bot"
    ui_select c
    case "$c" in
        1) tg_restore_code ;;
        2) tg_restore_forward ;;
        *) return 1 ;;
    esac
}

# -------------------------------- PRO MENU ----------------------------------
pro_migrate_menu() {
    local c
    ui_menu_page "PRO TOOLS  ›  BACKUP & RESTORE"
    ui_opts "1:Local .enc file" "2:Migrate directly from Telegram" "3:Restore via eyad-migrate:// token"
    ui_select c
    case "$c" in
        1) pro_restore "" ;;
        2) tg_migrate_menu ;;
        3) tg_deps || { err "Could not install the required tools. See $LOG_FILE"; pause; return 1; }
           tg_restore_token ;;
        *) return 1 ;;
    esac
}

# ---------------------------- v38 hardening ----------------------------------
SSH_PO_CONF="/etc/ssh/sshd_config.d/99-eyadtech-permitopen.conf"

xray_private_perms() {   # client secrets and Reality keys: root only
    local f
    for f in "$XRAY_CONF" "$XRAY_CONF".bak "$XRAY_CONF".pre-restore* "$REALITY_ENV"; do
        [[ -f "$f" ]] && chmod 600 "$f"
    done
    return 0
}

quota_mode_default() {   # quotas are plan totals unless the admin chose the daily reset
    mkdir -p "$APP_DIR"
    [[ -f "$APP_DIR/.daily_reset" ]] || touch "$APP_DIR/.keep_usage"
}

eyad_cron_write() {      # 03:15: after the 03:00 watchdog night job
    printf 'PATH=%s\n0 0 * * * root /usr/local/bin/menu --cleanup >/dev/null 2>&1\n15 3 * * * root /usr/local/bin/menu --daily-vip-maintenance >/dev/null 2>&1\n' "$PATH" > /etc/cron.d/eyadtech
}

ssh_reload() { systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null; }

ssh_permitopen_apply() {   # opt-in: non-root SSH users may forward to UDPGW only
    if [[ ! -f "$APP_DIR/.ssh_udpgw_only" ]]; then
        [[ -f "$SSH_PO_CONF" ]] || return 0
        rm -f "$SSH_PO_CONF"; sshd -t && ssh_reload
        return
    fi
    grep -qiE '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config || return 1
    mkdir -p "${SSH_PO_CONF%/*}" /run/sshd
    printf 'Match User *,!root\n    PermitOpen 127.0.0.1:7100 127.0.0.1:7200 127.0.0.1:7300 [::1]:7100 [::1]:7200 [::1]:7300\n' > "$SSH_PO_CONF"
    chmod 644 "$SSH_PO_CONF"
    if ! sshd -t; then rm -f "$SSH_PO_CONF"; return 1; fi
    ssh_reload
}

log_hygiene_setup() {   # idempotent: logrotate for our own logs + journald disk cap
    command -v logrotate >/dev/null 2>&1 || apt-get install -y logrotate >/dev/null 2>&1 || echo "logrotate not installed"
    mkdir -p /etc/logrotate.d /etc/cron.d /var/lib/eyadtech /etc/systemd/journald.conf.d
    local opts='    weekly
    maxsize 10M
    rotate 4
    compress
    missingok
    notifempty
    copytruncate'
    printf '%s {\n%s\n}\n' "$LOG_FILE" "$opts" > /etc/logrotate.d/eyadtech-logs
    # not in logrotate.d: the system logrotate.service mounts /etc read-only, so our own cron rotates this one
    printf '%s/account-events.log {\n%s\n}\n' "$APP_DIR" "$opts" > /var/lib/eyadtech/audit.logrotate
    chmod 644 /etc/logrotate.d/eyadtech-logs /var/lib/eyadtech/audit.logrotate
    printf 'PATH=/usr/sbin:/usr/bin:/sbin:/bin\n*/10 * * * * root logrotate -s /var/lib/eyadtech/audit-logrotate.state /var/lib/eyadtech/audit.logrotate >/dev/null 2>&1\n' > /etc/cron.d/eyadtech-logs
    chmod 644 /etc/cron.d/eyadtech-logs
    local j=/etc/systemd/journald.conf.d/99-eyadtech.conf want=$'[Journal]\nSystemMaxUse=150M\nMaxRetentionSec=14day'
    if [[ "$(cat "$j" 2>/dev/null)" != "$want" ]]; then
        printf '%s\n' "$want" > "$j" && chmod 644 "$j"
        systemctl restart systemd-journald >/dev/null 2>&1 || echo "journald not restarted: the cap applies after a reboot"
    fi
    return 0
}

v38_hardening() {        # install, upgrade and restore
    log_hygiene_setup || echo "Log limits not fully applied"
    quota_mode_default
    if [[ -f "$XRAY_CONF" ]]; then xray_log_perms; xray_private_perms; fi   # root drop-in first
    [[ -f /etc/cron.d/eyadtech ]] && eyad_cron_write
    ssh_permitopen_apply || echo "SSH forwarding limit not applied: SSH left unrestricted"
    return 0
}

pro_night_menu() {
    local c
    while true; do
        ui_menu_page "PRO TOOLS › NIGHT & LIMITS"
        ui_title "STATUS"
        ui_kv "03:00 reboot" "$([[ -f "$APP_DIR/.no_night_reboot" ]] && echo off || echo on)"
        ui_kv "Data quota" "$([[ -f "$APP_DIR/.keep_usage" ]] && echo 'total plan' || echo 'daily reset')"
        ui_kv "SSH forwards" "$([[ -f "$APP_DIR/.ssh_udpgw_only" ]] && echo 'UDPGW only' || echo 'unrestricted')"
        ui_bot
        ui_opts "1:Night reboot on / off" "2:Quota: total / daily reset" "3:SSH: UDPGW only on / off"
        ui_select c
        case "$c" in
            1) mkdir -p "$APP_DIR"
               if [[ -f "$APP_DIR/.no_night_reboot" ]]; then rm -f "$APP_DIR/.no_night_reboot"; ok "Night reboot ON (needs the watchdog)."
               else touch "$APP_DIR/.no_night_reboot"; ok "Night reboot OFF."; fi; pause ;;
            2) mkdir -p "$APP_DIR"
               if [[ -f "$APP_DIR/.keep_usage" ]]; then
                   if confirm "Reset used data every night (quota becomes per day)?"; then
                       rm -f "$APP_DIR/.keep_usage"; touch "$APP_DIR/.daily_reset"; save_on_change_backup; ok "Daily Reset Quota."; fi
               else touch "$APP_DIR/.keep_usage"; rm -f "$APP_DIR/.daily_reset"; save_on_change_backup; ok "Total Plan Quota."; fi; pause ;;
            3) mkdir -p "$APP_DIR"
               if [[ -f "$APP_DIR/.ssh_udpgw_only" ]]; then
                   rm -f "$APP_DIR/.ssh_udpgw_only"
                   if ssh_permitopen_apply; then ok "Forwarding unrestricted."; else err "SSH not reloaded: check sshd -t."; fi
               else
                   warn "SSH tunnel users lose internet access: only UDPGW stays reachable."
                   if confirm "Enable anyway?"; then
                       touch "$APP_DIR/.ssh_udpgw_only"
                       if ssh_permitopen_apply; then ok "UDPGW only (new sessions)."
                       else rm -f "$APP_DIR/.ssh_udpgw_only"; err "Not applied: SSH unchanged."; fi
                   fi
               fi; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

pro_menu() {
    local c
    while true; do
        ui_menu_page "PRO TOOLS"
        ui_opts "1:Telegram Bot & Encryption" "2:Send test message" "3:Encrypted backup / schedule" "4:Backup & Restore (.enc / token)" "5:Long-term SSL" "6:24/7 Port Watchdog" "7:Device limits" "8:Local Backup & Restore" "9:Telegram Control Panel" "10:Night reboot, quota, SSH"
        ui_select c
        case "$c" in
            1) pro_telegram_setup ;;
            2) pro_test_message; pause ;;
            3) pro_backup_menu ;;
            4) pro_migrate_menu ;;
            5) pro_ssl_menu ;;
            6) pro_watchdog_menu ;;
            7) pro_limits_menu ;;
            8) backup_menu ;;
            9) tgbot_menu ;;
            10) pro_night_menu ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ============================================================================
#  ACCOUNT ENGINE  -  suspend (never delete), device limits, Telegram bot
# ============================================================================
EG_CORE="/usr/local/bin/eyadtech-core.py"
EG_LOCK="/run/eyadtech-core.lock"            # shared by the menu, cron jobs and daemons

# ============================================================================
#  r2: DATA QUOTA + eyad:// APP IMPORT + helpers used by the Telegram bot
# ============================================================================
ask_gb() {   # -> GB
    local v
    ui_in "Data GB [0]" v; v="${v:-0}"
    [[ "$v" =~ ^[0-9]{1,7}$ ]] || { err "Enter a whole number of GB."; return 1; }
    GB=$((10#$v))
}

quota_hint() {   # <proto> <name>
    eg quota-over "$1" "$2" >/dev/null 2>&1 && warn "Data quota used up (PRO TOOLS → 7)."
}

make_eyad_uri() {   # make_eyad_uri <proto> <user> <secret>  -> eyad://<base64 JSON>
    local proto="$1" json ws xh ehost
    case "$proto" in vless|vmess|trojan|ss) ehost="$(get_host_v2)" ;; *) ehost="$(get_host)" ;; esac
    command -v python3 >/dev/null 2>&1 || return 1
    json="$(E_PROTO="$proto" E_USER="$2" E_SECRET="$3" E_HOST="$ehost" E_IP="$(get_ip)" \
        E_UDPC="$(udpc_port)" E_HY="$(hy_port)" E_OVPN="$OVPN_PORT" \
        E_LISTEN="$(ss -Htuln 2>/dev/null | awk '{print $1":"$5}' | sed -E 's/^([a-z]+):.*:([0-9]+)$/\1:\2/' | tr '\n' ' ')" \
        E_PBK="$(reality_get REALITY_PUBLIC_KEY)" E_SNI="$(reality_get REALITY_SNI)" E_SID="$(reality_get REALITY_SHORT_ID)" \
        E_OBFS="$(hy_obfs)" E_SMODE="$(ovpn_stock && echo off || ovpn_mode)" E_SKEY="$(ovpn_stock || ovpn_key)" E_SSM="$SS_METHOD" \
        python3 -c 'import json, os
e = os.environ.get
listen = set(e("E_LISTEN", "").split())
wanted = [("tcp", "80"), ("tcp", "443"), ("tcp", e("E_OVPN")), ("udp", e("E_OVPN")),
          ("udp", e("E_UDPC") or "36712"), ("tcp", "7300"), ("udp", e("E_HY") or "5667")]
ports = []
for proto, port in wanted:
    if port and "%s:%s" % (proto, port) in listen and int(port) not in ports:
        ports.append(int(port))
print(json.dumps({
    "v": 1, "host": e("E_HOST"), "ip": e("E_IP"), "ports": ports,
    "proto": e("E_PROTO"), "user": e("E_USER"), "secret": e("E_SECRET"),
    "reality": {"pbk": e("E_PBK"), "sni": e("E_SNI"), "sid": e("E_SID")},
    "paths": {"vless": "/vless", "vmess": "/vmess", "trojan": "/trojan", "ss": "/ss",
              "ssh": "/ssh-ws", "xhttp": "/xhttp"},
    "ss_method": e("E_SSM"),
    "hysteria": {"obfs": e("E_OBFS")},
    "openvpn": {"scramble": e("E_SMODE"), "key": e("E_SKEY")},
}, separators=(",", ":")))')" || return 1
    printf 'eyad://%s\n' "$(printf '%s' "$json" | base64 | tr -d '\n')"
}

print_eyad_uri() {   # <proto> <user> <secret>
    ui_copyline "EYAD APP" "$(make_eyad_uri "$1" "$2" "$3")"
}

hy_uri() {   # server-wide Hysteria v1 URI (empty when Hysteria is not installed)
    local sni insecure=0
    hy_installed || return 0
    if [[ "$(jq -r .cert "$HY_CONF" 2>/dev/null)" == "$HY_DIR/self.crt" ]]; then sni="www.bing.com"; insecure=1; else sni="$(get_domain_v2)"; fi
    echo "hysteria://$(get_ip):$(hy_port)?protocol=udp&peer=${sni}&insecure=${insecure}&upmbps=20&downmbps=50&obfs=xplus&obfsParam=$(hy_obfs)#EYAD-Hysteria1"
}

client_card() {   # client_card <user> <password>   one plain-text card with every way in
    local u="$1" p="$2" h; h="$(get_host)"
    echo "EYAD TECH - ACCOUNT"
    echo "Host     : $h"
    echo "Username : $u"
    echo "Password : $p"
    id "$u" &>/dev/null && echo "Expires  : $(ssh_exp_text "$u")"
    echo; echo "SSH WS (80)"
    echo "${h}:80@${u}:${p}"
    echo; echo "SSH SSL (443)"
    echo "${h}:443@${u}:${p}"
    if udp_available; then echo; echo "UDP CUSTOM (1-65535)"; echo "${h}:1-65535@${u}:${p}"; fi
    if sdns_available; then echo; echo "SLOWDNS"; echo "NS : $(sdns_ns)"; echo "KEY: $(sdns_pub)"; fi
    if hy_installed; then echo; echo "HYSTERIA v1 (shared by all users)"; hy_uri; fi
    if ovpn_installed; then
        echo; echo "OPENVPN (user + password above)"
        echo "Ports    : $(ovpn_port udp)/udp · $(ovpn_port tcp)/tcp"
        echo "Scramble : $(ovpn_scramble_line | sed 's/^scramble //' | grep . || echo off)"
    fi
    pem_cert_active && { echo; echo "Note: the 443 certificate is not publicly trusted (allow insecure may be needed)."; }
    echo; echo "APP IMPORT"
    make_eyad_uri ssh "$u" "$p"
}

account_card() {   # CLI: menu --account-card <ssh|vless> <user> <secret>   (plain text)
    local proto="$1" u="$2" s="$3"
    if [[ "$proto" == ssh || "$proto" == openvpn ]]; then
        client_card "$u" "$s"
    else
        xray_account_text "$proto" "$s" "$u"
        pem_cert_active && echo "Note: the 443 certificate is not publicly trusted (allow insecure may be needed)."
        echo; make_eyad_uri "$proto" "$u" "$s"
    fi
}

eg_write_core() {
    cat > "$EG_CORE.tmp" <<'EGCORE_EOF'
#!/usr/bin/env python3
# EYAD TECH account engine: limits, expiry, suspension, limiter and Telegram bot (standard library only)
import contextlib, datetime, fcntl, html, ipaddress, json, os, pwd, grp, re, secrets, shutil, subprocess, sys, time, uuid
import urllib.parse, urllib.request

APP = os.environ.get("EG_APP", "/etc/eyadtech")
XRAY_CONF = os.environ.get("EG_XRAY", "/usr/local/etc/xray/config.json")
LOCK = os.environ.get("EG_LOCK", "/run/eyadtech-core.lock")
ACCESS = os.environ.get("EG_ACCESS", "/var/log/xray/access.log")
NET = os.environ.get("EG_NET", "/sys/class/net")
LIMITS = APP + "/user_limits.db"            # proto|name|max_devices|status
XDB = APP + "/xray_users.db"                # proto|name|expiry|status
SUSP = APP + "/suspended_xray.json"         # {"proto:name": client}
PROTOS = ("vless", "vmess", "trojan", "ss")
NAME_RE = re.compile(r"^[A-Za-z0-9_-]{3,32}$")
SSH_SAVED = APP + "/ssh_saved_expiry.json"      # {user: expiry day before our lock, -1 = never}; read back by restore()
AUDIT_LOG = APP + "/account-events.log"          # one line per lock / unlock, with the reason
LIMIT_RESET_DIR = "/run/eyadtech-limiter/reset"  # tmpfs: restore() drops a file here, the running limiter forgets that account
LOCK_REASON = {"limit": "multi-login", "quota": "quota", "expired": "expired"}


def audit(action, proto, name, reason, detail=""):
    """one line per account state change: kept in account-events.log and written to stderr (the eyadtech-limiter journal)"""
    line = "%s %s proto=%s user=%s reason=%s%s" % (time.strftime("%Y-%m-%d %H:%M:%S"), action, proto, name, reason,
                                                 (" " + detail) if detail else "")
    print(line, file=sys.stderr, flush=True)
    with contextlib.suppress(OSError):
        with open(AUDIT_LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
TUNNEL_SHELLS = ("/bin/false", "/usr/bin/false", "/sbin/nologin", "/usr/sbin/nologin")
DIRTY = os.environ.get("EG_DIRTY", "/var/lib/eyadtech/backup.dirty")
LABEL = {"ssh": "SSH", "vless": "VLESS", "vmess": "VMess", "trojan": "Trojan", "ss": "Shadowsocks"}


class Fail(Exception):
    pass


def run(*cmd, stdin=None):
    try:
        return subprocess.run(list(cmd), input=stdin, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as e:
        return subprocess.CompletedProcess(cmd, 127, "", str(e))


@contextlib.contextmanager
def locked():
    with open(LOCK, "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        replay_journal()            # finish an interrupted commit before anyone reads or writes
        yield


def journal_path():
    return os.environ.get("EG_STATE", "/var/lib/eyadtech") + "/quota_journal.json"


def replay_journal():
    """the journal holds the full new content of several files, so applying it twice is harmless"""
    try:
        with open(journal_path(), encoding="utf-8") as f:
            files = json.load(f)
    except FileNotFoundError:
        return
    except ValueError:              # written atomically, so only a damaged disk gets here
        os.remove(journal_path())
        return
    for path, text in files.items():
        write_file(path, text)
    os.remove(journal_path())


def commit_files(files):
    """all of these files change, or none does (call inside locked())"""
    write_file(journal_path(), json.dumps(files))
    replay_journal()


def read_lines(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return [x for x in f.read().split("\n") if x]
    except FileNotFoundError:
        return []


def write_file(path, text, mode=0o600):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def write_lines(path, lines, mode=0o600):
    write_file(path, "".join(x + "\n" for x in lines), mode)


def load_json(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return default


# ------------------------------- databases ----------------------------------
def limits():
    out = {}
    for line in read_lines(LIMITS):
        p = line.split("|")
        if len(p) >= 4 and p[2].isdigit():
            out[(p[0], p[1])] = [int(p[2]), p[3]]
    return out


def mark_dirty():
    """record a change only: the 48-hour job uploads a backup when this flag exists"""
    if os.environ.get("EG_NO_BACKUP"):
        return
    with contextlib.suppress(OSError):
        os.makedirs(os.path.dirname(DIRTY), exist_ok=True)
        with open(DIRTY, "a"):
            os.utime(DIRTY)


def save_limits(d):
    write_lines(LIMITS, ["%s|%s|%d|%s" % (k[0], k[1], v[0], v[1]) for k, v in sorted(d.items())])
    mark_dirty()


def set_limit(proto, name, maxdev=None, status=None):
    d = limits()
    rec = d.get((proto, name), [0, "active"])
    if maxdev is not None:
        rec[0] = maxdev
    if status is not None:
        rec[1] = status
    d[(proto, name)] = rec
    save_limits(d)


def status_of(proto, name):
    return limits().get((proto, name), [0, "active"])[1]


def xusers():
    out = {}
    for line in read_lines(XDB):
        p = line.split("|")
        if len(p) >= 3:
            out[(p[0], p[1])] = [p[2], p[3] if len(p) > 3 else "active"]
    return out


def xdb_status(proto, name, status):
    d = xusers()
    if (proto, name) in d:
        d[(proto, name)][1] = status
        write_lines(XDB, ["%s|%s|%s|%s" % (k[0], k[1], v[0], v[1]) for k, v in d.items()], 0o644)


def drop_row(path, proto, name):
    pre = "%s|%s|" % (proto, name)
    if os.path.exists(path):
        write_lines(path, [x for x in read_lines(path) if not x.startswith(pre)])


# ---------------------------------- SSH -------------------------------------
def ssh_managed(name):
    try:
        u = pwd.getpwnam(name)
    except KeyError:
        return False
    if not 1000 <= u.pw_uid < 65534 or u.pw_shell not in TUNNEL_SHELLS:
        return False
    groups = {g.gr_name for g in grp.getgrall() if name in g.gr_mem}
    return not groups & {"sudo", "admin", "root"}


def ssh_users():
    return [u.pw_name for u in pwd.getpwall() if ssh_managed(u.pw_name)]


def ssh_effective_day(name):
    """expiry day that counts (None = never): while our lock (day 0) is on, the day saved before it"""
    cur = shadow_day(name)
    if cur == 0:
        saved = load_json(SSH_SAVED, {}).get(name)
        if saved is not None:
            return None if saved < 0 else saved
    return cur


def ssh_expired(name):
    day = ssh_effective_day(name)
    return day is not None and day <= int(time.time() // 86400)


def ssh_kill(name):
    run("pkill", "-KILL", "-u", name)


def ssh_lock(name):
    """locked for good: expiry day 0 (blocks key logins too) plus the password lock; the real expiry is kept for restore"""
    cur = shadow_day(name)
    saved = load_json(SSH_SAVED, {})
    if name not in saved and cur != 0:
        saved[name] = -1 if cur is None else cur
        write_file(SSH_SAVED, json.dumps(saved))
    if run("chage", "-E", "0", name).returncode != 0:
        raise Fail("chage failed")
    if run("usermod", "-L", name).returncode != 0:
        raise Fail("usermod -L failed")


def ssh_unlock_expiry(name):
    """undo ssh_lock: put the saved expiry back, unless a newer date was set since (renew, edit), which then stands"""
    saved = load_json(SSH_SAVED, {})
    if name not in saved:
        return
    if shadow_day(name) == 0:
        day = saved[name]
        arg = "-1" if day < 0 else time.strftime("%Y-%m-%d", time.gmtime(day * 86400))
        if run("chage", "-E", arg, name).returncode != 0:
            raise Fail("chage failed")
    saved.pop(name, None)
    write_file(SSH_SAVED, json.dumps(saved))


# --------------------------------- Xray -------------------------------------
def load_xray():
    with open(XRAY_CONF, encoding="utf-8") as f:
        return json.load(f)


def clients(cfg, proto):
    for ib in cfg.get("inbounds", []):
        if ib.get("tag") == proto + "-ws":
            return ib.setdefault("settings", {}).setdefault("clients", [])
    raise Fail("no %s inbound in the Xray config" % proto)


def sync_vless(cfg):
    """vless-reality and vless-xhttp always mirror the vless-ws clients"""
    ibs = cfg.get("inbounds", [])
    src = next((i for i in ibs if i.get("tag") == "vless-ws"), None)
    if src is None:
        return
    base = [{"id": c["id"], "email": c["email"]} for c in src.get("settings", {}).get("clients", [])]
    for ib in ibs:
        if ib.get("tag") == "vless-reality":
            ib.setdefault("settings", {})["clients"] = [dict(c, flow="xtls-rprx-vision") for c in base]
        elif ib.get("tag") == "vless-xhttp":
            ib.setdefault("settings", {})["clients"] = [dict(c) for c in base]


HOT_REMOVE = APP + "/.hot_remove"    # opt-in: stock Xray keeps a removed user's open connections alive


def client_changes(old, new):
    """[(inbound, removed, added)] when only client lists differ, else None"""
    def rest(cfg):
        out = json.loads(json.dumps(cfg))
        for ib in out.get("inbounds", []):
            (ib.get("settings") or {}).pop("clients", None)
        return out

    if old is None or rest(old) != rest(new):
        return None
    out = []
    for a, b in zip(old.get("inbounds", []), new.get("inbounds", [])):
        x, y = (a.get("settings") or {}).get("clients", []), (b.get("settings") or {}).get("clients", [])
        gone, came = [c for c in x if c not in y], [c for c in y if c not in x]
        if gone or came:
            if (not b.get("tag") or b.get("protocol") not in ("vless", "vmess", "trojan", "shadowsocks")
                    or not all(c.get("email") for c in gone + came)):
                return None
            out.append((b, gone, came))
    return out


def api_count(word, want, *args):
    """the xray CLI can exit 0 on a failed user, so the reported total must match"""
    r = run("xray", "api", args[0], "--server=" + XRAY_API, *args[1:])
    m = re.search(r"%s (\d+) user" % word, r.stdout + r.stderr)
    return r.returncode == 0 and bool(m) and int(m.group(1)) == want


def hot_apply(changes):
    """apply client changes to the running Xray; False means: restart instead"""
    if not changes or run("systemctl", "is-active", "--quiet", "xray").returncode != 0:
        return False
    if any(gone for _, gone, _ in changes) and not os.path.exists(HOT_REMOVE):
        return False        # suspension, deletion, new secret: the restart cuts live connections
    tmp = XRAY_CONF[:-5] + ".adu.json"
    try:
        for ib, gone, _ in changes:
            if gone and not api_count("Removed", len(gone), "rmu", "-tag=" + ib["tag"], *[c["email"] for c in gone]):
                return False
        add = [{"tag": ib["tag"], "listen": ib.get("listen", "127.0.0.1"), "port": ib.get("port"),
                "protocol": ib["protocol"], "settings": dict(ib.get("settings") or {}, clients=came)}
               for ib, _, came in changes if came]
        if not add:
            return True
        write_file(tmp, json.dumps({"inbounds": add}), 0o600)
        return api_count("Added", sum(len(i["settings"]["clients"]) for i in add), "adu", tmp)
    except (OSError, KeyError):
        return False
    finally:
        with contextlib.suppress(OSError):
            os.unlink(tmp)


def hot_add(proto, name):
    """for the menu: the client is already saved in config.json"""
    valid(proto, name)
    email = "%s@%s" % (name, proto)
    with locked():
        if run("xray", "run", "-test", "-c", XRAY_CONF).returncode != 0:
            return False
        changes = []
        for ib in load_xray().get("inbounds", []):
            hit = [c for c in (ib.get("settings") or {}).get("clients", []) if c.get("email") == email]
            if hit:
                changes.append((ib, [], hit))
        return hot_apply(changes)


def apply_xray(cfg):
    """test -> replace -> live update or restart; the old config comes back if anything fails"""
    sync_vless(cfg)
    try:
        old = load_xray()
    except (OSError, ValueError):
        old = None
    tmp = XRAY_CONF[:-5] + ".new.json"
    write_file(tmp, json.dumps(cfg, indent=2), 0o600)
    t = run("xray", "run", "-test", "-c", tmp)
    if t.returncode != 0:
        os.unlink(tmp)
        raise Fail("Xray rejected the new config: %s" % (t.stdout + t.stderr).strip()[-600:])
    fix_log_perms()
    shutil.copy2(XRAY_CONF, XRAY_CONF + ".bak")
    os.replace(tmp, XRAY_CONF)
    if hot_apply(client_changes(old, cfg)):
        return
    run("systemctl", "restart", "xray")
    time.sleep(float(os.environ.get("EG_SETTLE", "1")))
    if run("systemctl", "is-active", "--quiet", "xray").returncode != 0:
        shutil.copy2(XRAY_CONF + ".bak", XRAY_CONF)
        run("systemctl", "restart", "xray")
        raise Fail("Xray did not start; previous config restored")


def susp_load():
    return load_json(SUSP, {})


def susp_save(d):
    write_file(SUSP, json.dumps(d, indent=2))


def xray_park(cfg, susp, proto, name):
    """move one client out of cfg into susp; True if cfg changed"""
    email = "%s@%s" % (name, proto)
    lst = clients(cfg, proto)
    hit = [c for c in lst if c.get("email") == email]
    if not hit:
        return False
    susp["%s:%s" % (proto, name)] = hit[0]
    lst[:] = [c for c in lst if c.get("email") != email]
    return True


def commit_park(cfg, susp):
    old = susp_load()
    susp_save(susp)                 # saved first, so a client is never only in memory
    try:
        apply_xray(cfg)
    except Exception:
        susp_save(old)
        raise


# ------------------------------- operations ---------------------------------
def valid(proto, name):
    if proto not in LABEL or not NAME_RE.match(name):
        raise Fail("invalid account")


def is_expired(proto, name):
    if proto == "ssh":
        return ssh_expired(name)
    rec = xusers().get((proto, name))
    return bool(rec) and rec[0] < time.strftime("%Y-%m-%d")


def limiter_reset(proto, name):
    """ask the running limiter to forget this account's timers, strikes and pending alerts"""
    with contextlib.suppress(OSError):
        os.makedirs(LIMIT_RESET_DIR, 0o700, exist_ok=True)
        open(os.path.join(LIMIT_RESET_DIR, "%s@%s" % (name, proto)), "w").close()


def suspend(proto, name, reason, detail=""):
    valid(proto, name)
    with locked():
        if proto == "ssh":
            if not ssh_managed(name):
                raise Fail("not a managed SSH account")
            ssh_lock(name)
            set_limit(proto, name, status=reason)
            ssh_kill(name)
        else:
            cfg, susp = load_xray(), susp_load()
            if xray_park(cfg, susp, proto, name):
                commit_park(cfg, susp)
            elif "%s:%s" % (proto, name) not in susp:
                raise Fail("account not found")
            set_limit(proto, name, status=reason)
            xdb_status(proto, name, "expired" if reason == "expired" else "suspended")
        audit("LOCK", proto, name, LOCK_REASON.get(reason, reason), detail)


def restore(proto, name):
    valid(proto, name)
    with locked():
        if is_expired(proto, name):
            raise Fail("account is expired: renew it first")
        if over_quota(proto, name):
            raise Fail("data quota used up: raise the cap or reset usage")
        if proto == "ssh":
            if not ssh_managed(name):
                raise Fail("account not found")
            ssh_unlock_expiry(name)
            if run("usermod", "-U", name).returncode != 0:
                raise Fail("usermod -U failed")
        else:
            cfg, susp = load_xray(), susp_load()
            key, email = "%s:%s" % (proto, name), "%s@%s" % (name, proto)
            lst = clients(cfg, proto)
            present = any(c.get("email") == email for c in lst)
            if not present:
                if key not in susp:
                    raise Fail("account not found")
                lst.append(susp[key])
                apply_xray(cfg)
            if susp.pop(key, None) is not None:
                susp_save(susp)
            xdb_status(proto, name, "active")
        set_limit(proto, name, status="active")
        limiter_reset(proto, name)
        audit("UNLOCK", proto, name, "restored")


def delete(proto, name, *more):
    """delete one or several accounts of one protocol; Xray is applied once for the whole batch"""
    names = (name,) + more
    for n in names:
        valid(proto, n)
    failed = []
    with locked():
        if proto == "ssh":
            gone = []
            for n in names:
                if ssh_exists(n):
                    if not ssh_managed(n):
                        failed.append("%s: protected account" % n)
                        continue
                    ssh_kill(n)
                    if run("userdel", "-f", n).returncode != 0:
                        failed.append("%s: userdel failed" % n)
                        continue
                gone.append(n)
            if not gone:
                raise Fail("; ".join(failed))
            acc = APP + "/ssh_accounts.db"
            if os.path.exists(acc):
                write_lines(acc, [x for x in read_lines(acc) if x.split("|")[0] not in gone])
        else:
            gone = list(names)
            cfg, susp = load_xray(), susp_load()
            emails = {"%s@%s" % (n, proto) for n in names}
            lst = clients(cfg, proto)
            if any(c.get("email") in emails for c in lst):
                lst[:] = [c for c in lst if c.get("email") not in emails]
                apply_xray(cfg)
            parked = [susp.pop("%s:%s" % (proto, n), None) for n in names]
            if any(p is not None for p in parked):
                susp_save(susp)
            for n in names:
                drop_row(XDB, proto, n)
        t = load_json(TRAFFIC, {})
        d = limits()
        hit = False
        for n in gone:
            drop_row(QDB, proto, n)
            hit = t.pop("%s@%s" % (n, proto), None) is not None or hit
            d.pop((proto, n), None)
        if hit:
            write_file(TRAFFIC, json.dumps(t))
        save_limits(d)
    if proto == "ssh" and os.path.exists("/usr/local/bin/menu"):
        for n in gone:
            run("/usr/local/bin/menu", "--msg-remove", n)
    if failed:
        raise Fail("; ".join(failed))


def ssh_exists(name):
    try:
        pwd.getpwnam(name)
        return True
    except KeyError:
        return False


def expire():
    """suspend every expired account (never delete); returns the newly expired ones"""
    new = []
    with locked():
        lim = limits()
        for name in ssh_users():
            if ssh_expired(name) and lim.get(("ssh", name), [0, ""])[1] != "expired":
                try:
                    ssh_lock(name)
                except Fail:
                    continue
                set_limit("ssh", name, status="expired")
                ssh_kill(name)
                new.append(("ssh", name))
                audit("LOCK", "ssh", name, "expired")
        if os.path.exists(XRAY_CONF):
            today = time.strftime("%Y-%m-%d")
            cfg, susp, changed, done = load_xray(), susp_load(), False, []
            for (proto, name), (exp, _) in xusers().items():
                if proto not in PROTOS or exp >= today:
                    continue
                moved = xray_park(cfg, susp, proto, name)
                changed = changed or moved
                if moved or ("%s:%s" % (proto, name) in susp and lim.get((proto, name), [0, ""])[1] != "expired"):
                    done.append((proto, name))
            if changed:
                commit_park(cfg, susp)
            for proto, name in done:
                set_limit(proto, name, status="expired")
                xdb_status(proto, name, "expired")
                audit("LOCK", proto, name, "expired")
            new += done
    return new


def all_accounts():
    lim, xu = limits(), xusers()
    keys = [("ssh", n) for n in ssh_users()] + list(xu)
    out = []
    for k in keys:
        m, s = lim.get(k, [0, "active"])
        xs = xu[k][1] if k in xu else "active"      # status column of xray_users.db
        if s == "active" and xs in ("expired", "suspended"):
            s = xs
        if s == "active" and is_expired(*k):
            s = "expired"
        out.append((k[0], k[1], m, s))
    return out


def migrate():
    """one-time import of the older ssh_limits.db and suspended.db"""
    old_l, old_s = APP + "/ssh_limits.db", APP + "/suspended.db"
    if not (os.path.exists(old_l) or os.path.exists(old_s)):
        return
    with locked():
        for line in read_lines(old_l):
            p = line.split("|")
            if len(p) >= 2 and p[1].isdigit():
                set_limit("ssh", p[0], maxdev=int(p[1]))
        susp = susp_load()
        for line in read_lines(old_s):
            p = line.split("|", 2)
            if len(p) == 3:
                try:
                    susp["%s:%s" % (p[0], p[1])] = json.loads(p[2])
                except ValueError:
                    continue
                set_limit(p[0], p[1], status="suspended")
                xdb_status(p[0], p[1], "suspended")
        susp_save(susp)
        for f in (old_l, old_s):
            if os.path.exists(f):
                os.replace(f, f + ".migrated")


DROPIN = os.environ.get("EG_DROPIN", "/etc/systemd/system/xray.service.d/eyad-log.conf")
DROPIN_TEXT = ('[Service]\nUser=root\nGroup=root\nReadWritePaths=/var/log/xray\n'
               'NoNewPrivileges=yes\nPrivateTmp=yes\nProtectHome=%s\n')


def xray_home_mode():
    """"read-only" when the config uses files under /root or /home, so certificates stay readable"""
    try:
        with open(XRAY_CONF, encoding="utf-8") as f:
            found = re.findall(r'"(/[^"]+)"', f.read())
    except (OSError, UnicodeDecodeError):
        return "yes"
    homes = ("/root/", "/home/")
    return "read-only" if any(p.startswith(homes) or os.path.realpath(p).startswith(homes) for p in found) else "yes"


def fix_log_perms():
    """Xray runs as root: root-owned log + service drop-in, then daemon-reload"""
    folder = os.path.dirname(ACCESS)
    os.makedirs(folder, exist_ok=True)
    for p in (ACCESS, os.path.join(folder, "error.log")):
        if os.path.islink(p):
            os.unlink(p)
        open(p, "a").close()
        with contextlib.suppress(Exception):
            shutil.chown(p, "root", "root")
        os.chmod(p, 0o640)
    with contextlib.suppress(Exception):
        shutil.chown(folder, "root", "root")
    os.chmod(folder, 0o755)
    write_file(DROPIN, DROPIN_TEXT % xray_home_mode(), 0o644)
    run("systemctl", "daemon-reload")
    run("systemctl", "reset-failed", "xray")


def ensure_log():
    """access log + trusted client IP header, needed to count Xray devices"""
    with locked():
        cfg = load_xray()
        before = json.dumps(cfg, sort_keys=True)
        cfg.setdefault("log", {})["access"] = ACCESS
        for ib in cfg.get("inbounds", []):
            ss = ib.get("streamSettings") or {}
            if ss.get("network") in ("ws", "xhttp"):
                ss.setdefault("sockopt", {})["trustedXForwardedFor"] = ["X-Eyad-Edge"]
        fix_log_perms()
        nameless = sum(1 for ib in cfg.get("inbounds", []) if ib.get("tag", "").endswith("-ws")
                       for c in ib.get("settings", {}).get("clients", []) if not c.get("email"))
        if nameless:
            print("WARNING: %d Xray client(s) without email cannot be monitored" % nameless, file=sys.stderr)
        if json.dumps(cfg, sort_keys=True) != before:
            try:
                apply_xray(cfg)
            except Fail as e:           # keep the server up: retry without the header field
                print("WARNING: %s; client IPs stay hidden" % e, file=sys.stderr)
                for ib in cfg.get("inbounds", []):
                    ((ib.get("streamSettings") or {}).get("sockopt") or {}).pop("trustedXForwardedFor", None)
                apply_xray(cfg)
        elif run("systemctl", "is-active", "--quiet", "xray").returncode != 0:
            if run("xray", "run", "-test", "-c", XRAY_CONF).returncode == 0:
                run("systemctl", "restart", "xray")


# ------------------------------- bandwidth ----------------------------------
def default_iface():
    m = re.search(r"\bdev\s+(\S+)", run("ip", "-4", "route", "show", "default").stdout)
    return m.group(1) if m else os.environ.get("EG_IFACE", "eth0")


def bw_tick(reset=False):
    """add the traffic since the last tick; returns bytes of the current period"""
    path = APP + "/bw_state"
    with locked():
        st = load_json(path, {})
        iface = default_iface()
        try:
            base = "%s/%s/statistics/" % (NET, iface)
            rx = int(open(base + "rx_bytes").read())
            tx = int(open(base + "tx_bytes").read())
        except (OSError, ValueError):
            return st.get("acc", 0), st.get("since", time.time())
        month = time.strftime("%Y-%m")
        try:
            boot = open("/proc/sys/kernel/random/boot_id").read().strip()
        except OSError:
            boot = ""
        acc, since = st.get("acc", 0), st.get("since", time.time())
        # old state files have neither field: the month starts from the current period
        monthly = st.get("monthly_acc", acc) if st.get("month_key", month) == month else 0
        if st.get("iface") == iface:
            same = st.get("boot") == boot
            for cur, last in ((rx, st.get("rx", 0)), (tx, st.get("tx", 0))):
                delta = cur - last if same and cur >= last else cur
                acc += delta
                monthly += delta
        total, start = acc, since
        if reset:
            acc, since = 0, time.time()
        write_file(path, json.dumps({"iface": iface, "rx": rx, "tx": tx, "boot": boot, "acc": acc, "since": since,
                                     "monthly_acc": monthly, "month_key": month}))
    return total, start


def bw_month():
    """bytes counted in the current calendar month (as of the last bw_tick)"""
    st = load_json(APP + "/bw_state", {})
    return st.get("monthly_acc", 0) if st.get("month_key") == time.strftime("%Y-%m") else 0


# -------------------------------- Telegram ----------------------------------
def env():
    d = {}
    for line in read_lines(APP + "/pro.env"):
        k, sep, v = line.partition("=")
        if sep:
            d[k] = v
    return d


def api(method, params, timeout=20):
    token = env().get("BOT_TOKEN", "")
    if not token:
        raise Fail("Telegram is not configured")
    data = urllib.parse.urlencode(params).encode()
    url = "https://api.telegram.org/bot%s/%s" % (token, method)
    with urllib.request.urlopen(url, data=data, timeout=timeout) as r:
        return json.load(r).get("result")


def server_ip():
    """cached IP; looked up and saved when the cache is missing, empty or unknown"""
    path = APP + "/server_info"
    lines = []
    with contextlib.suppress(OSError):
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = f.read().split("\n")        # keep empty ISP / city lines in place
    while lines and lines[-1] == "":
        lines.pop()
    if lines and lines[0].strip().lower() not in ("", "unknown"):
        return lines[0].strip()
    ip = ""
    for cmd in (("curl", "-s4", "--max-time", "3", "ifconfig.me"), ("ip", "-4", "route", "get", "1.1.1.1")):
        out = run(*cmd).stdout.strip()
        if cmd[0] == "ip":
            m = re.search(r"\bsrc\s+(\S+)", out)
            out = m.group(1) if m else ""
        if re.fullmatch(r"(\d{1,3}\.){3}\d{1,3}", out):
            ip = out
            break
    if not ip:
        return "غير متوفر"
    with contextlib.suppress(OSError):
        write_lines(path, [ip] + lines[1:], 0o644)
    return ip


def server_domain():
    lines = read_lines("/etc/eyadtech_domain")
    return lines[0].strip() if lines else ""


def remaining_time_text(proto, name):
    today = datetime.date.today()
    if proto == "ssh":
        day = shadow_day(name)
        if day is None:
            return "بدون تاريخ انتهاء"
        end = datetime.date(1970, 1, 1) + datetime.timedelta(days=day)
        left = day - int(time.time() // 86400)
        expired = left <= 0                 # SSH locks on the expiry day itself
    else:
        rec = xusers().get((proto, name))
        try:
            end = datetime.datetime.strptime(rec[0], "%Y-%m-%d").date()
        except (TypeError, ValueError):
            return "غير معروفة"
        left = (end - today).days
        expired = left < 0                  # Xray accounts stay valid on the expiry day
    return "منتهي (0 يوم)" if expired else "%s (باقي %d يوم)" % (end.isoformat(), left)


def alert_text(proto, name, maxdev, count, ips):
    domain = server_domain()
    host = "<code>%s</code>" % html.escape(server_ip())
    if domain:
        host += " (<code>%s</code>)" % html.escape(domain)
    return ("🚫 <b>Device limit exceeded: account suspended</b>\n"
            "<b>VPS IP:</b> %s\n<b>Username:</b> <code>%s</code>\n<b>Protocol:</b> %s\n"
            "<b>المدة المتبقية:</b> %s\n"
            "<b>Allowed:</b> %d   <b>Detected:</b> %d\n<b>Client IPs:</b> %s\n<b>Time:</b> %s") % (
        host, html.escape(name), LABEL[proto], remaining_time_text(proto, name), maxdev, count,
        html.escape(", ".join(ips)) or "not visible (tunnelled)", time.strftime("%F %T"))


def alert_params(proto, name, text):
    chat = env().get("CHAT_ID", "").strip()
    p = {"chat_id": chat, "parse_mode": "HTML", "text": text}
    if re.fullmatch(r"[1-9][0-9]{3,}", chat):     # the bot only answers its private admin chat
        p["reply_markup"] = markup([[("🔓 Restore Account", "reactivate:%s:%s" % (proto, name))],
                                    [("🔄 Restart Service / Status", "svc:%s:%s" % (proto, name))]])
    return p


# -------------------------------- limiter -----------------------------------
WS_MAP = "/run/eyad-ws-ssh"


def own_ips():
    """the server's own addresses: traffic coming back from itself is not a device"""
    return set(run("hostname", "-I").stdout.split()) | {server_ip()}


SSHD_CONF = "/etc/ssh/sshd_config"
_SSHD = {"key": None, "at": 0.0, "ports": []}


def sshd_ports():
    """ports from "sshd -T", re-run only every 300 s or when an sshd config file changes"""
    paths = [SSHD_CONF, SSHD_CONF + ".d"]
    with contextlib.suppress(OSError):
        paths += sorted(os.path.join(paths[1], n) for n in os.listdir(paths[1]) if n.endswith(".conf"))
    key = []
    for p in paths:
        with contextlib.suppress(OSError):
            key.append((p, os.stat(p).st_mtime_ns))
    now = time.monotonic()
    if not _SSHD["ports"] or key != _SSHD["key"] or now - _SSHD["at"] >= 300:
        ports = re.findall(r"(?m)^port (\d+)$", run("sshd", "-T").stdout)
        if ports:                      # a failed run keeps the last good answer
            _SSHD.update(key=key, at=now, ports=ports)
    return list(_SSHD["ports"])


SSH_IDLE = 20   # seconds without any new byte: a dead or idle session


def ssh_sessions(traffic=None, now=None):
    """{user: (device count, sorted client IPs)}
    traffic: {pid: (total bytes, last time they grew)}; when given, idle sessions are left out"""
    now = now or time.time()
    pids = {}
    for line in run("ps", "-eo", "pid=,args=").stdout.split("\n"):
        m = re.match(r"\s*(\d+)\s+sshd(?:-session)?: ([A-Za-z0-9_-]+)(?:@\S+)?\s*$", line)
        if m:
            pids[m.group(1)] = m.group(2)
    # only connections INTO sshd are clients; the tunnel's own outgoing ones are websites
    ports = set(sshd_ports()) or {"22"}
    peers, own = {}, own_ips()
    totals, owners = {}, []
    for line in run("ss", "-Htinp", "state", "established").stdout.split("\n"):
        if line[:1].isspace():      # tcp info of the socket on the line above
            # bytes_acked, not bytes_sent: retransmits to a dead phone keep raising bytes_sent
            c = dict(re.findall(r"\b(bytes_acked|bytes_sent|bytes_received):(\d+)", line))
            n = int(c.get("bytes_acked", c.get("bytes_sent", 0))) + int(c.get("bytes_received", 0))
            for pid in owners:
                totals[pid] = totals.get(pid, 0) + n
            owners = []
            continue
        owners = []
        f = line.split()
        if len(f) < 4 or "sshd" not in line or f[2].rsplit(":", 1)[-1] not in ports:
            continue
        ip, port = f[3].rsplit(":", 1)
        ip = ip.strip("[]").replace("::ffff:", "")
        if ip.startswith("127.") or ip == "::1":
            ip = ""                 # SSH over WebSocket: ask the bridge who is behind this port
            with contextlib.suppress(OSError, ValueError):
                with open("%s/%d" % (WS_MAP, int(port))) as fh:
                    ip = fh.read().strip()
            if not ip or ip.startswith("127."):
                continue
        owners = re.findall(r"pid=(\d+)", line)
        for pid in owners:
            peers[pid] = ip
    idle = set()
    if traffic is not None:
        for pid, total in totals.items():
            last, active = traffic.get(pid, (None, now))
            if last is None or total > last:
                active = now
            traffic[pid] = (total, active)
            if now - active >= SSH_IDLE:
                idle.add(pid)
        for pid in set(traffic) - set(totals):
            del traffic[pid]
    out = {}
    peers = {pid: ip for pid, ip in peers.items() if ip not in own}
    for pid, user in pids.items():
        if pid in idle:
            continue
        unknown, ips = out.get(user, (0, set()))
        if pid in peers:
            ips.add(peers[pid])
        else:
            unknown += 1        # e.g. SSH over WebSocket: the real address is not visible
        out[user] = (unknown, ips)
    # one address = one device. Connections with no visible address are never proof of a second one
    return {u: (len({device_key(ip) for ip in ips}) or min(unknown, 1), sorted(ips))
            for u, (unknown, ips) in out.items()}


OVPN_STATUS = os.environ.get("EG_OVPN_STATUS",
                             "/run/eyad-openvpn-udp.status:/run/eyad-openvpn-tcp.status").split(":")
OVPN_STALE = 35   # seconds: the files are rewritten every 10 s, an older one belongs to a stopped server
OVPN_IDLE = 35    # seconds without a byte FROM the client (it pings every 10 s): gone, not yet timed out


def ovpn_ip(addr):
    """client IP out of "1.2.3.4:5", "[v6]:5", "v6:5" or "udp4:1.2.3.4:5" """
    addr = re.sub(r"^(?:udp|tcp)[46]?(?:-server)?:", "", addr)
    if addr.startswith("["):
        addr = addr[1:].split("]")[0]
    elif ":" in addr:
        addr = addr.rsplit(":", 1)[0]
    return addr.replace("::ffff:", "")


def ovpn_parse(text):
    """clients in one status-version 2 file; None when it was caught half written"""
    lines = [x.strip() for x in text.split("\n")]
    if "END" not in lines:
        return None
    head, rows = {}, []
    for line in lines:
        f = line.split(",")
        if f[:2] == ["HEADER", "CLIENT_LIST"]:
            head = {n: i for i, n in enumerate(f[2:], 1)}
        elif f[0] == "CLIENT_LIST" and head:
            col = {n: f[i] if i < len(f) else "" for n, i in head.items()}
            user = col.get("Username", "")
            if user in ("", "UNDEF"):
                user = col.get("Common Name", "")
            if user == "UNDEF" or not NAME_RE.match(user):
                continue                        # still logging in
            rx, tx = col.get("Bytes Received", ""), col.get("Bytes Sent", "")
            rows.append({"user": user, "ip": ovpn_ip(col.get("Real Address", "")),
                         "real": col.get("Real Address", ""), "since": col.get("Connected Since (time_t)", ""),
                         "rx": int(rx) if rx.isdigit() else 0, "tx": int(tx) if tx.isdigit() else 0})
    return rows


def ovpn_sessions(traffic=None, now=None):
    """connected OpenVPN clients; [] when OpenVPN is absent or stopped
    traffic: {session: (bytes received, last time they grew)}; when given, silent sessions are left out"""
    now = now or time.time()
    out, seen = [], set()
    for path in OVPN_STATUS:
        rows = None
        for _ in range(2):
            try:
                if now - os.stat(path).st_mtime > OVPN_STALE:
                    break
                with open(path, encoding="utf-8", errors="replace") as f:
                    rows = ovpn_parse(f.read(4 * 1024 * 1024))
            except OSError:
                break
            if rows is not None:
                break
            time.sleep(0.2)
        for r in rows or []:
            r["via"] = "tcp" if "tcp" in os.path.basename(path) else "udp"
            if traffic is not None:
                key = (path, r["user"], r["real"], r["since"])
                seen.add(key)
                last, active = traffic.get(key, (None, now))
                if last is None or r["rx"] > last:
                    active = now
                traffic[key] = (r["rx"], active)
                if now - active >= OVPN_IDLE:
                    continue
            out.append(r)
    if traffic is not None:
        for key in set(traffic) - seen:
            del traffic[key]
    return out


def account_sessions(traffic=None, now=None, ovpn_traffic=None):
    """ssh_sessions plus OpenVPN (same accounts, through PAM): {user: (device count, sorted IPs)}
    one address = one device, whichever protocol it uses"""
    out = ssh_sessions(traffic, now)
    extra = {}
    for r in ovpn_sessions(ovpn_traffic, now):
        extra.setdefault(r["user"], set()).add(r["ip"])
    own = own_ips() if extra else set()
    for user, found in extra.items():
        count, ips = out.get(user, (0, []))
        known = set(ips) | {ip for ip in found
                            if ip and not ip.startswith("127.") and ip != "::1" and ip not in own}
        out[user] = (len({device_key(ip) for ip in known}) or max(count, 1), sorted(known))
    return out


def online_ovpn():
    """OpenVPN devices not already counted as an SSH connection of the same account from the same address"""
    found = {(r["user"], device_key(r["ip"])) for r in ovpn_sessions()}
    if not found:
        return 0
    ssh = ssh_sessions()
    return sum(1 for user, key in found if key not in {device_key(ip) for ip in ssh.get(user, (0, []))[1]})


# ------------------------------- Hysteria -----------------------------------
HY_DIR = APP + "/hysteria"


def udp_clients(port):
    """distinct client IPs with a UDP flow to <port>; None when this kernel gives no way to tell.
    Hysteria v1 serves everyone from one unconnected socket, so ss alone shows no peers: conntrack does"""
    found = set()
    for line in run("ss", "-Hun", "state", "connected", "( sport = :%d )" % port).stdout.split("\n"):
        f = line.split()
        if f:
            found.add(f[-1].rsplit(":", 1)[0].strip("[]").replace("::ffff:", ""))
    try:
        with open("/proc/net/nf_conntrack") as fh:
            table = fh.read()
    except OSError:
        r = run("conntrack", "-L", "-p", "udp")
        table = r.stdout if r.returncode == 0 else None
    if table is None:
        return len(found) or None
    flow = re.compile(r"\bsrc=(\S+) dst=\S+ sport=\d+ dport=(\d+)")
    for line in table.split("\n"):
        m = flow.search(line)                   # the first match is the client -> server direction
        if m and int(m.group(2)) == port and "[ASSURED]" in line and "udp" in line:
            found.add(m.group(1))
    return len(found)


def hy_status():
    """one line for the status screens; "" when Hysteria is not installed (read only, config untouched)"""
    if not all(os.path.exists(p) for p in (HY_DIR + "/hysteria", HY_DIR + "/config.json")):
        return ""
    try:
        port = int(str(load_json(HY_DIR + "/config.json", {}).get("listen", "")).rsplit(":", 1)[-1])
    except (OSError, ValueError, AttributeError):
        port = 5667
    if run("systemctl", "is-active", "--quiet", "eyad-hysteria").returncode != 0:
        return "stopped · UDP %d" % port
    n = udp_clients(port)
    return "running · UDP %d · client IPs: %s" % (port, "n/a" if n is None else n)


LOG_RE = re.compile(r"from (?:(?:tcp|udp):)?(\[[0-9A-Fa-f:.]+\]|[0-9A-Fa-f:.]+):\d+ accepted .*email: (\S+)")
TS_RE = re.compile(r"^(\d{4}/\d\d/\d\d \d\d:\d\d:\d\d)(\.\d+)?")
STRICT = ("vless", "vmess", "trojan")      # no limit row at all -> 1 device


def log_time(line, now):
    """timestamp of a log line; a time zone difference is corrected"""
    m = TS_RE.match(line)
    if not m:
        return now
    try:
        t = time.mktime(time.strptime(m.group(1), "%Y/%m/%d %H:%M:%S")) + float(m.group(2) or 0)
    except ValueError:
        return now
    if abs(now - t) > 600:
        t += round((now - t) / 900.0) * 900
    return t


def device_key(ip):
    """IPv6 privacy addresses of one device share a /64"""
    if ":" in ip:
        with contextlib.suppress(ValueError):
            return str(ipaddress.ip_network(ip + "/64", strict=False))
    return ip


def concurrent_ips(events):
    """IPs in use at the same time; a one-way network switch (A A then B B) counts as one"""
    span, hits = {}, {}
    for t, ip in sorted(events):
        k = device_key(ip)
        hits[k] = hits.get(k, 0) + 1
        first = span[k][0] if k in span else t
        span[k] = (first, t, ip)
    # one stray or closing connection from an old address is not a device
    live = {k: v for k, v in span.items() if hits[k] >= 2}
    best = []
    for p, _, _ in live.values():
        group = [ip for a, b, ip in live.values() if a <= p < b or a == p == b]
        if len(group) > len(best):
            best = group
    if not best and span:
        best = [max(span.values(), key=lambda v: v[1])[2]]
    # dual stack: one IPv4 plus one IPv6 /64 is one phone
    v6 = [ip for ip in best if ":" in ip]
    if len(v6) == 1 and len(best) == 2:
        best = [ip for ip in best if ":" not in ip]
    return sorted(best)


def online_xray(window=60):
    """number of Xray accounts with an accepted connection in the last <window> seconds"""
    now, users = time.time(), set()
    try:
        with open(ACCESS, "rb") as f:
            f.seek(0, 2)
            f.seek(max(0, f.tell() - 8 * 1024 * 1024))
            data = f.read()
    except OSError:
        return 0
    for line in reversed(data.decode("utf-8", "replace").split("\n")):
        m = LOG_RE.search(line)
        if not m:
            continue
        if now - log_time(line, now) > window:
            break
        users.add(m.group(2))
    return len(users)


class Limiter:
    WINDOW = 15          # seconds of access.log compared for each Xray account
    QUIET = 10           # bridges a brief poll gap, never carries an old IP switch
    MIN_CHECKS = 3       # a lock needs this many violating checks in a row, on top of the full grace

    def __init__(self):
        self.seen, self.over, self.pos, self.inode = {}, {}, 0, None
        self.mark = b""      # last bytes consumed: proves the file is still the one we were reading
        self.last = {}       # key -> last time it was over the limit
        self.pending, self.heavy = self.load_pending(), 0   # pending: [(key, alert params, queued at)]
        self.hits = {}       # key -> violating checks in a row (cleared with its timer)
        self.traffic = {}    # sshd pid -> (bytes so far, last time they grew)
        self.vpn = {}        # OpenVPN session -> (bytes received, last time they grew)

    PENDING_TTL = 86400

    def pending_path(self):
        return os.environ.get("EG_STATE", "/var/lib/eyadtech") + "/limiter_pending.json"

    def load_pending(self):
        """unsent alerts from before a restart; old ones and accounts no longer locked are dropped"""
        try:
            saved = load_json(self.pending_path(), [])
            table = limits() if saved else {}
            return [(tuple(k), p, at) for k, p, at in saved
                    if time.time() - at < self.PENDING_TTL
                    and table.get(tuple(k), [0, ""])[1] in ("limit", "quota")]
        except (OSError, ValueError, TypeError):
            return []

    def save_pending(self):
        try:
            write_file(self.pending_path(), json.dumps(self.pending))
        except OSError as e:
            print("pending alerts not saved: %s" % e, flush=True)

    def queue(self, key, params):
        self.pending.append((key, params, time.time()))
        self.save_pending()

    def read_log(self, now):
        try:
            f = open(ACCESS, "rb")
        except OSError:
            return
        with f:
            st = os.fstat(f.fileno())
            if self.inode is None:
                self.inode, self.pos = st.st_ino, st.st_size
                f.seek(max(0, self.pos - 64))
                self.mark = f.read(self.pos - f.tell())
            old = b""
            f.seek(max(0, self.pos - len(self.mark)))
            # rotated (new inode), truncated (smaller), or truncated and already regrown (other bytes)
            if st.st_ino != self.inode or st.st_size < self.pos or f.read(len(self.mark)) != self.mark:
                old = self.rotated_tail()
                self.inode, self.pos, self.mark = st.st_ino, 0, b""
            f.seek(self.pos)
            chunk = f.read(8 * 1024 * 1024)
        end = chunk.rfind(b"\n") + 1
        self.pos += end
        if end:
            self.mark = (self.mark + chunk[:end])[-64:]
        chunk, end = old + chunk[:end], len(old) + end
        own = own_ips() if end else set()
        for line in chunk[:end].decode("utf-8", "replace").split("\n"):
            m = LOG_RE.search(line)
            if not m:
                continue
            ip = m.group(1).strip("[]").replace("::ffff:", "")
            if ip.startswith("127.") or ip == "::1" or ip in own:
                continue
            self.seen.setdefault(m.group(2), []).append((log_time(line, now), ip))

    def rotated_tail(self):
        """lines written after our last read that copytruncate moved to access.log.1"""
        try:
            with open(ACCESS + ".1", "rb") as f:
                f.seek(max(0, self.pos - len(self.mark)))
                if f.read(len(self.mark)) != self.mark:
                    return b""
                tail = f.read(8 * 1024 * 1024)
        except OSError:
            return b""
        return tail[:tail.rfind(b"\n") + 1]

    def consume_resets(self):
        """the admin restored accounts: drop their timers, strikes and pending alerts before judging them again"""
        try:
            names = os.listdir(LIMIT_RESET_DIR)
        except OSError:
            return
        for fn in names:
            name, _, proto = fn.rpartition("@")
            key = (proto, name)
            self.over.pop(key, None)
            self.last.pop(key, None)
            self.hits.pop(key, None)
            self.seen.pop("%s@%s" % (name, proto), None)
            self.pending = [p for p in self.pending if p[0] != key]
            self.save_pending()
            with contextlib.suppress(OSError):
                os.remove(os.path.join(LIMIT_RESET_DIR, fn))
            audit("RESET", proto, name, "restored", "timers, strikes and pending alerts cleared")

    def step(self, now=None):
        now = now or time.time()
        self.consume_resets()
        self.read_log(now)
        for email in list(self.seen):
            self.seen[email] = [e for e in self.seen[email] if now - e[0] < self.WINDOW]
        heavy = now - self.heavy >= 10      # SSH, trials and quotas keep their 10 s pace
        if heavy:
            self.heavy = now
            trial_tick(now)
        for proto, name, max_gb, used in (quota_tick() if heavy else []):
            try:
                suspend(proto, name, "quota")
            except Exception as e:
                print("quota suspend %s %s failed: %s" % (proto, name, e), flush=True)
                continue
            self.queue((proto, name), quota_alert(proto, name, max_gb, used))
        conf = env()
        g, x = conf.get("LIMIT_GRACE", ""), conf.get("XRAY_GRACE", "")
        ssh_grace = int(g) if g.isdigit() else 150
        xray_grace = int(x) if x.isdigit() and int(x) > 0 else ssh_grace   # a moving phone is not two
        table = limits()
        for k, v in xusers().items():
            if k[0] in STRICT:
                table.setdefault(k, [1, v[1]])
        ssh, watched = None, set()
        for (proto, name), (maxdev, status) in table.items():
            if status != "active" or maxdev <= 0:
                self.seen.pop("%s@%s" % (name, proto), None)
                self.over.pop((proto, name), None)
                self.hits.pop((proto, name), None)
                continue
            key = (proto, name)
            if proto == "ssh":
                if not heavy:
                    if key in self.over:
                        watched.add(key)
                    continue
                ssh = account_sessions(self.traffic, now, self.vpn) if ssh is None else ssh
                count, ips = ssh.get(name, (0, []))
                grace = ssh_grace
            else:
                ips = concurrent_ips(self.seen.get("%s@%s" % (name, proto), []))
                count = len(ips)
                grace = xray_grace
            if count <= maxdev:
                # only a gap shorter than QUIET keeps the timer; anything longer starts again from 0
                if key in self.over and now - self.last.get(key, 0) < self.QUIET:
                    watched.add(key)
                continue
            watched.add(key)
            self.last[key] = now
            first = self.over.setdefault(key, now)
            self.hits[key] = self.hits.get(key, 0) + 1
            if now - first >= grace and self.hits[key] >= self.MIN_CHECKS:
                detail = "ips=%s count=%d max=%d grace=%ds" % (",".join(ips) or "-", count, maxdev, grace)
                try:
                    suspend(proto, name, "limit", detail)
                except Exception as e:
                    print("suspend %s %s failed: %s" % (proto, name, e), flush=True)
                    continue
                self.queue((proto, name), alert_params(proto, name, alert_text(proto, name, maxdev, count, ips)))
                self.seen.pop("%s@%s" % (name, proto), None)
                self.over.pop(key, None)
                self.hits.pop(key, None)
                watched.discard(key)
        self.over = {k: v for k, v in self.over.items() if k in watched}
        self.hits = {k: v for k, v in self.hits.items() if k in watched}

    def flush(self):
        while self.pending and env().get("BOT_TOKEN"):
            try:
                api("sendMessage", self.pending[0][1])
            except Exception as e:
                print("alert not sent yet: %s" % type(e).__name__, flush=True)
                # a rejected message (400) would block the queue for ever
                if getattr(e, "code", None) != 400 and time.time() - self.pending[0][2] < self.PENDING_TTL:
                    return
            self.pending.pop(0)
            self.save_pending()


def limiter_daemon():
    lim, last_bw = Limiter(), 0
    while True:
        try:
            lim.step()
            lim.flush()
            if time.time() - last_bw >= 60:
                bw_tick()
                last_bw = time.time()
        except Exception as e:
            print("limiter: %s" % e, flush=True)
        time.sleep(3)


# ---------------------------------- bot -------------------------------------
# ------------------------------ data quota ----------------------------------
QDB = APP + "/user_quotas.db"               # proto|name|max_gb|used_bytes   (0 = unlimited)
TRAFFIC = APP + "/xray_traffic.json"        # cumulative up/down, survives Xray restarts
TRIALS = APP + "/trials.json"               # {"proto:name": [end_epoch, expiry_marker]}
STATE = os.environ.get("EG_STATE", "/var/lib/eyadtech")
SSH_BYTES = STATE + "/ssh_bytes.json"
XRAY_API = "127.0.0.1:10085"
MENU = os.environ.get("EG_MENU", "/usr/local/bin/menu")
GIB = 1073741824


def quotas():
    out = {}
    for line in read_lines(QDB):
        p = line.split("|")
        if len(p) >= 4 and p[2].isdigit() and p[3].isdigit():
            out[(p[0], p[1])] = [int(p[2]), int(p[3])]
    return out


def quota_lines(d):
    return ["%s|%s|%d|%d" % (k[0], k[1], v[0], v[1]) for k, v in sorted(d.items())]


def save_quotas(d):
    write_lines(QDB, quota_lines(d))


def over_quota(proto, name):
    rec = quotas().get((proto, name))
    return bool(rec) and rec[0] > 0 and rec[1] >= rec[0] * GIB


def quota_set(proto, name, max_gb=None, reset=False):
    """change the cap and/or usage; reactivates a quota-suspended account that is now under"""
    valid(proto, name)
    with locked():
        d = quotas()
        rec = d.get((proto, name), [0, 0])
        if max_gb is not None:
            rec[0] = max(0, max_gb)
        if reset:
            rec[1] = 0
        d[(proto, name)] = rec
        save_quotas(d)
    mark_dirty()
    st = status_of(proto, name)
    if not over_quota(proto, name) and (st == "quota" or (st == "expired" and not is_expired(proto, name))):
        restore(proto, name)


XRAY_BYTES = STATE + "/xray_bytes.json"     # {"run": id of the Xray process, "stats": {counter: bytes}}


def xray_run_id():
    """changes whenever Xray restarts, which is when its counters start again from 0"""
    boot = "".join(read_lines("/proc/sys/kernel/random/boot_id"))
    return boot + ":" + run("systemctl", "show", "-p", "ActiveEnterTimestampMonotonic", "--value", "xray").stdout.strip()


def xray_poll():
    """({(proto, name): [up, down]} since the last commit, new snapshot or None)
    Xray's counters are never reset: the caller commits the snapshot together with the totals"""
    rid = xray_run_id()
    r = run("xray", "api", "statsquery", "-s", XRAY_API, "-pattern", "user>>>")
    if r.returncode != 0 or not r.stdout.strip():
        return {}, None
    try:
        stats = json.loads(r.stdout).get("stat") or []
    except ValueError:
        return {}, None
    try:
        last = load_json(XRAY_BYTES, {})
    except ValueError:
        last = {}
    prev = last.get("stats", {}) if last.get("run") == rid else {}
    seen, out = dict(prev), {}
    for s in stats:
        counter = str(s.get("name", ""))
        p = counter.split(">>>")
        if len(p) != 4 or p[0] != "user" or "@" not in p[1]:
            continue
        name, proto = p[1].rsplit("@", 1)
        if proto in PROTOS and NAME_RE.match(name):
            cur, old = int(s.get("value") or 0), prev.get(counter, 0)
            seen[counter] = cur
            out.setdefault((proto, name), [0, 0])[0 if p[3] == "uplink" else 1] += cur - old if cur >= old else cur
    return out, {"run": rid, "stats": seen}


def ssh_ports():
    """every port sshd listens on, drop-in files included (same source as ssh_sessions)"""
    return sshd_ports() or ["22"]


def ssh_port():
    return ssh_ports()[0]


def ssh_bytes():
    """({(proto, name): new bytes} from the kernel counters of each sshd client socket, new snapshot or None)"""
    pids = {}
    for line in run("ps", "-eo", "pid=,args=").stdout.split("\n"):
        m = re.match(r"\s*(\d+)\s+sshd(?:-session)?: ([A-Za-z0-9_-]+)(?:@\S+)?\s*$", line)
        if m and ssh_managed(m.group(2)):
            pids[m.group(1)] = m.group(2)
    r = run("ss", "-Htinp", "state", "established", "( %s )" % " or ".join("sport = :%s" % p for p in ssh_ports()))
    if r.returncode != 0:
        return {}, None
    socks, cur = {}, None
    for line in r.stdout.split("\n"):
        if line and not line[0].isspace():
            f = line.split()
            user = next((pids[p] for p in re.findall(r"pid=(\d+)", line) if p in pids), None)
            cur = (user, "%s|%s" % (f[2], f[3])) if user and len(f) >= 4 else None
        elif cur:
            vals = dict(re.findall(r"\b(bytes_sent|bytes_acked|bytes_received):(\d+)", line))
            total = int(vals.get("bytes_acked", vals.get("bytes_sent", 0))) + int(vals.get("bytes_received", 0))
            socks["%s|%s" % cur] = total
            cur = None
    first = not os.path.exists(SSH_BYTES)        # first run ever: only take a baseline
    prev = load_json(SSH_BYTES, {})
    out = {}
    for key, total in socks.items():
        old = prev.get(key, 0)
        delta = 0 if first else (total - old if total >= old else total)
        k = ("ssh", key.split("|", 1)[0])
        out[k] = out.get(k, 0) + delta
    return out, socks


def quota_tick():
    """add the new traffic to every account; returns [(proto, name, max_gb, used)] now over the cap"""
    with locked():
        (xr, xsnap), (sh, ssnap) = xray_poll(), ssh_bytes()
        files = {}
        if xr:
            t = load_json(TRAFFIC, {})
            for (proto, name), (up, down) in xr.items():
                if up or down:
                    e = t.setdefault("%s@%s" % (name, proto), [0, 0])
                    e[0] += up
                    e[1] += down
            files[TRAFFIC] = json.dumps(t)
        d, changed = quotas(), False
        for k, n in [(k, v[0] + v[1]) for k, v in xr.items()] + list(sh.items()):
            if n > 0:
                d.setdefault(k, [0, 0])[1] += n
                changed = True
        if changed:
            files[QDB] = "".join(x + "\n" for x in quota_lines(d))
        if xsnap is not None:
            files[XRAY_BYTES] = json.dumps(xsnap)
        if ssnap is not None:
            files[SSH_BYTES] = json.dumps(ssnap)
        if files:
            commit_files(files)
    lim = limits()
    return [(k[0], k[1], v[0], v[1]) for k, v in d.items()
            if v[0] > 0 and v[1] >= v[0] * GIB and lim.get(k, [0, "active"])[1] == "active"]


def quota_alert(proto, name, max_gb, used):
    text = ("📦 <b>Data quota reached: account suspended</b>\n<b>Server:</b> <code>%s</code>\n"
            "<b>Username:</b> <code>%s</code>\n<b>Protocol:</b> %s\n<b>Used:</b> %.2f / %d GB") % (
        server_ip(), html.escape(name), LABEL[proto], used / GIB, max_gb)
    kb = [[("🔄 تجديد + تصفير الكوطا", "resetquota:%s:%s" % (proto, name))],
          [("🗑️ حذف", "delete:%s:%s" % (proto, name))]]
    return {"chat_id": env().get("CHAT_ID", ""), "parse_mode": "HTML", "text": text, "reply_markup": markup(kb)}


# ------------------------------- admin bot ----------------------------------
def markup(rows):
    return json.dumps({"inline_keyboard": [[{"text": t, "callback_data": c} for t, c in r] for r in rows]},
                      ensure_ascii=False)


def send(text, rows=None, code=False):
    chunks = [text[i:i + 3000] for i in range(0, len(text), 3000)] or [""]
    for i, c in enumerate(chunks):
        p = {"chat_id": env().get("CHAT_ID", ""), "parse_mode": "HTML",
             "text": "<code>%s</code>" % html.escape(c) if code else c}
        if rows and i == len(chunks) - 1:
            p["reply_markup"] = markup(rows)
        api("sendMessage", p)


def send_document(path, caption=""):
    boundary = "eyad" + secrets.token_hex(12)
    body = b""
    for k, v in (("chat_id", env().get("CHAT_ID", "")), ("caption", caption)):
        body += ('--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n%s\r\n' % (boundary, k, v)).encode()
    with open(path, "rb") as f:
        body += ('--%s\r\nContent-Disposition: form-data; name="document"; filename="%s"\r\n'
                 'Content-Type: application/x-openvpn-profile\r\n\r\n' % (boundary, os.path.basename(path))).encode()
        body += f.read() + ("\r\n--%s--\r\n" % boundary).encode()
    req = urllib.request.Request("https://api.telegram.org/bot%s/sendDocument" % env().get("BOT_TOKEN", ""),
                                 data=body, headers={"Content-Type": "multipart/form-data; boundary=" + boundary})
    with urllib.request.urlopen(req, timeout=60) as r:
        r.read()


PLANS = {"1h": ("trial", 1), "7d": ("week", 7), "30d": ("month", 30)}


def day(offset_days):
    return (datetime.date.today() + datetime.timedelta(days=offset_days)).isoformat()


def shadow_day(name):
    f = run("getent", "shadow", name).stdout.strip().split(":")
    return int(f[7]) if len(f) > 7 and f[7].isdigit() else None


def marker(proto, name):
    if proto == "ssh":
        return str(shadow_day(name))
    return xusers().get((proto, name), [""])[0]


def create_account(kind, plan):
    """kind: ssh | vless | ovpn  -> (proto, name, secret)"""
    prefix, days = PLANS[plan]
    if plan == "1h":
        days = 1                       # the date is a safety net; the trial timer cuts after one hour
    name = "%s-%s" % (prefix, secrets.token_hex(3))
    proto = "vless" if kind == "vless" else "ssh"
    with locked():
        if proto == "ssh":
            secret = secrets.token_hex(5)
            if run("useradd", "-M", "-s", "/bin/false", name).returncode != 0:
                raise Fail("useradd failed")
            if (run("chpasswd", stdin="%s:%s\n" % (name, secret)).returncode != 0
                    or run("chage", "-E", day(days), name).returncode != 0):
                run("userdel", name)
                raise Fail("could not set the password / expiry")
            acc = APP + "/ssh_accounts.db"
            write_lines(acc, read_lines(acc) + ["%s|%s|%s" % (name, day(0), secret)])
        else:
            secret = str(uuid.uuid4())
            cfg = load_xray()
            clients(cfg, proto).append({"id": secret, "email": "%s@%s" % (name, proto)})
            apply_xray(cfg)
            write_lines(XDB, read_lines(XDB) + ["%s|%s|%s|active" % (proto, name, day(days))], 0o644)
        set_limit(proto, name, maxdev=1, status="active")
        if plan == "1h":
            t = load_json(TRIALS, {})
            t["%s:%s" % (proto, name)] = [time.time() + 3600, marker(proto, name)]
            write_file(TRIALS, json.dumps(t))
    mark_dirty()
    return proto, name, secret


def drop_trial(proto, name):
    with locked():
        t = load_json(TRIALS, {})
        if t.pop("%s:%s" % (proto, name), None) is not None:
            write_file(TRIALS, json.dumps(t))


def trial_tick(now=None):
    now = now or time.time()
    for key, (end, mark) in load_json(TRIALS, {}).items():
        if now < end:
            continue
        proto, name = key.split(":", 1)
        try:
            exists = ssh_managed(name) if proto == "ssh" else (proto, name) in xusers()
            if exists and marker(proto, name) == mark:       # not renewed from the menu meanwhile
                if proto == "ssh":
                    run("chage", "-E", day(-1), name)
                else:
                    set_xray_expiry(proto, name, day(-1))
                suspend(proto, name, "expired")
            drop_trial(proto, name)
        except Exception as e:
            print("trial %s: %s" % (key, e), flush=True)


def set_xray_expiry(proto, name, exp):
    with locked():
        d = xusers()
        if (proto, name) not in d:
            raise Fail("account not found")
        d[(proto, name)][0] = exp
        write_lines(XDB, ["%s|%s|%s|%s" % (k[0], k[1], v[0], v[1]) for k, v in d.items()], 0o644)


def renew(proto, name, days):
    valid(proto, name)
    if proto == "ssh":
        if not ssh_managed(name):
            raise Fail("account not found")
        today = int(time.time() // 86400)
        base = max(today, ssh_effective_day(name) or today)
        exp = time.strftime("%Y-%m-%d", time.gmtime((base + days) * 86400))
        if run("chage", "-E", exp, name).returncode != 0:
            raise Fail("chage failed")
    else:
        cur = xusers().get((proto, name))
        if not cur:
            raise Fail("account not found")
        base = max(day(0), cur[0])
        exp = (datetime.date.fromisoformat(base) + datetime.timedelta(days=days)).isoformat()
        set_xray_expiry(proto, name, exp)
    drop_trial(proto, name)
    mark_dirty()
    if over_quota(proto, name):
        return "Expiry %s, but the data quota is used up: reset it to reactivate." % exp
    restore(proto, name)
    return "Renewed until %s" % exp


def renew_list(page):
    rows = [r for r in all_accounts() if r[3] != "active"]
    if not rows:
        return send("✅ لا توجد حسابات منتهية أو موقوفة.")
    page = max(0, min(page, (len(rows) - 1) // 8))
    kb = []
    for proto, name, _, st in rows[page * 8:page * 8 + 8]:
        kb.append([("%s · %s (%s)" % (LABEL[proto], name, st), "info:%s:%s" % (proto, name))])
        kb.append([("+7d", "renew7:%s:%s" % (proto, name)), ("+30d", "renew30:%s:%s" % (proto, name)),
                   ("♻️ كوطا", "resetquota:%s:%s" % (proto, name))])
    nav = []
    if page:
        nav.append(("◀️", "renewlist:%d" % (page - 1)))
    if (page + 1) * 8 < len(rows):
        nav.append(("▶️", "renewlist:%d" % (page + 1)))
    send("🔄 <b>تجديد حساب</b> (%d)" % len(rows), kb + ([nav] if nav else []))


def expiry_date(proto, name):
    """the real expiry date, also while our lock has set the shadow field to 0"""
    if proto == "ssh":
        d = ssh_effective_day(name)
        return "never" if d is None else time.strftime("%Y-%m-%d", time.gmtime(d * 86400))
    return xusers().get((proto, name), ["-"])[0]


def is_retained_expired(proto, name, status):
    return status == "expired" or is_expired(proto, name)


def expired_accounts(proto=None):
    """[(proto, name, expiry date)] of the locked / parked expired accounts, most recently expired first"""
    rows = [(p, n, expiry_date(p, n)) for p, n, _, st in all_accounts()
            if proto in (None, p) and NAME_RE.match(n) and is_retained_expired(p, n, st)]
    rows.sort(key=lambda r: r[1].lower())
    rows.sort(key=lambda r: r[2], reverse=True)
    return rows


def cpu_percent():
    def sample():
        with open("/proc/stat") as f:
            v = [int(x) for x in f.readline().split()[1:9]]
        return sum(v), v[3] + v[4]
    t1, i1 = sample()
    time.sleep(0.5)
    t2, i2 = sample()
    return 100.0 * (1 - (i2 - i1) / max(1, t2 - t1))


def status_text():
    mem = {x.split(":")[0]: int(x.split()[1]) for x in read_lines("/proc/meminfo")}
    used = (mem["MemTotal"] - mem.get("MemAvailable", 0)) // 1024
    disk = shutil.disk_usage("/")
    up = int(float(read_lines("/proc/uptime")[0].split()[0]))
    online = run(MENU, "--online-count").stdout.strip() or "?"
    return ("📊 <b>حالة السيرفر</b>\n<b>CPU:</b> %.0f%%\n<b>RAM:</b> %d / %d MB\n<b>Disk:</b> %.1f / %.1f GB\n"
            "<b>Uptime:</b> %dd %dh %dm\n<b>Online:</b> %s") % (
        cpu_percent(), used, mem["MemTotal"] // 1024, disk.used / GIB, disk.total / GIB,
        up // 86400, up % 86400 // 3600, up % 3600 // 60, html.escape(online))


def make_and_send(kind, plan):
    if kind == "ovpn":
        r = run(MENU, "--ovpn-export")
        if r.returncode != 0:
            raise Fail("OpenVPN is not installed (menu -> 8)")
        files = r.stdout.split()
    proto, name, secret = create_account(kind, plan)
    card = run(MENU, "--account-card", "openvpn" if kind == "ovpn" else proto, name, secret).stdout.strip()
    send("✅ <b>%s</b> · %s" % (html.escape(name), plan))
    send(card or "Username : %s\nSecret   : %s" % (name, secret), code=True)
    if kind == "ovpn":
        for path in files:
            send_document(path, "%s / %s" % (name, secret))


def admin_action(action, proto, arg):
    """buttons added in r2; returns True when the data was one of them"""
    if action == "pick" and proto in PLANS:
        send("اختر البروتوكول (%s)" % proto,
             [[("SSH", "mk:ssh:%s" % proto), ("VLESS", "mk:vless:%s" % proto), ("OpenVPN", "mk:ovpn:%s" % proto)]])
    elif action == "mk" and proto in ("ssh", "vless", "ovpn") and arg in PLANS:
        make_and_send(proto, arg)
    elif action == "renewlist" and proto.isdigit():
        renew_list(int(proto))
    elif action == "status":
        send(status_text())
    elif action == "backup":
        subprocess.Popen([MENU, "--backup-now"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
        send("🔐 Backup started in the background.")
    elif action in ("renew7", "renew30") and proto in LABEL and NAME_RE.match(arg):
        send("%s: %s" % (html.escape(arg), renew(proto, arg, int(action[5:]))))
    elif action == "resetquota" and proto in LABEL and NAME_RE.match(arg):
        if is_expired(proto, arg):               # "renew + reset": an expired account also gets 30 days
            quota_set(proto, arg, reset=True)
            send("%s: %s, quota reset" % (html.escape(arg), renew(proto, arg, 30)))
        else:
            quota_set(proto, arg, reset=True)
            send("♻️ %s: quota reset" % html.escape(arg))
    elif action == "info" and proto in LABEL and NAME_RE.match(arg):
        q = quotas().get((proto, arg), [0, 0])
        send("%s · %s\nData: %.2f / %s GB" % (LABEL[proto], html.escape(arg), q[1] / GIB, q[0] or "∞"))
    else:
        return False
    return True


def authorised(cq):
    """admin callbacks only: a private chat, sent by the configured numeric Chat ID as that same user (no @name, no groups)"""
    msg = cq.get("message") or {}
    chat = msg.get("chat") or {}
    sender = cq.get("from") or {}
    want = env().get("CHAT_ID", "").strip()
    if not re.fullmatch(r"[1-9][0-9]{3,}", want):
        return False
    return chat.get("type") == "private" and str(sender.get("id")) == want and str(chat.get("id")) == want


def handle(cq):
    def answer(text):
        with contextlib.suppress(Exception):
            api("answerCallbackQuery", {"callback_query_id": cq["id"], "text": text[:190]})

    if not authorised(cq):
        return answer("Not allowed")
    parts = str(cq.get("data", "")).split(":")
    if parts[0] not in ("reactivate", "delete"):
        answer("…")
        try:
            if not admin_action(parts[0], parts[1] if len(parts) > 1 else "", parts[2] if len(parts) > 2 else ""):
                send("⌛ Old button. Send /menu")
        except Exception as e:
            send("❌ " + html.escape(str(e) if isinstance(e, Fail) else type(e).__name__))
        return
    if len(parts) != 3 or parts[0] not in ("reactivate", "delete") or parts[1] not in LABEL or not NAME_RE.match(parts[2]):
        return answer("Old button: send /menu")
    action, proto, name = parts
    rec = limits().get((proto, name))
    if not rec or rec[1] not in ("limit", "quota"):
        return answer("Already handled: nothing changed")
    try:
        if action == "reactivate":
            restore(proto, name)
            done = "✅ Reactivated by Admin"
        else:
            delete(proto, name)
            done = "🗑️ Deleted Permanently by Admin"
    except Exception as e:
        return answer("Failed: %s" % e)
    answer(done)
    msg = cq.get("message", {})
    api("editMessageText", {"chat_id": msg["chat"]["id"], "message_id": msg["message_id"],
                            "parse_mode": "HTML",
                            "text": html.escape(msg.get("text", "")) + "\n\n<b>%s</b>" % done})


def main(a):
    migrate()
    cmd = a[0] if a else ""
    if cmd == "limit-get":
        print(limits().get((a[1], a[2]), [0, ""])[0])
    elif cmd == "limit-set":
        valid(a[1], a[2])
        with locked():
            set_limit(a[1], a[2], maxdev=int(a[3]))
    elif cmd == "register":
        with locked():
            set_limit(a[1], a[2], maxdev=int(a[3]), status="active")
            q = quotas()
            q[(a[1], a[2])] = [0, 0]                 # a new account never inherits old usage
            save_quotas(q)
    elif cmd == "quota-set":
        quota_set(a[1], a[2], max_gb=int(a[3]), reset="--reset" in a)
    elif cmd == "quota-list":
        for (p, n), (m, used) in sorted(quotas().items()):
            print("%s|%s|%d|%d" % (p, n, m, used))
    elif cmd == "quota-over":
        sys.exit(0 if over_quota(a[1], a[2]) else 1)
    elif cmd == "traffic-json":
        print(json.dumps({"stat": [{"name": "user>>>%s>>>traffic>>>%s" % (email, way), "value": v[i]}
                                   for email, v in load_json(TRAFFIC, {}).items()
                                   for i, way in enumerate(("uplink", "downlink"))]}))
    elif cmd == "traffic-reset":
        with locked():
            write_file(TRAFFIC, "{}")
    elif cmd == "status":
        print(status_of(a[1], a[2]))
    elif cmd == "hot-add":
        sys.exit(0 if hot_add(a[1], a[2]) else 1)
    elif cmd == "suspend":
        suspend(a[1], a[2], a[3])
    elif cmd == "restore":
        restore(a[1], a[2])
    elif cmd == "delete":
        delete(a[1], a[2], *a[3:])
    elif cmd == "expire":
        for p, n in expire():
            print(p, n)
    elif cmd == "list":
        for row in all_accounts():
            print("%s|%s|%d|%s" % row)
    elif cmd == "ensure-log":
        ensure_log()
    elif cmd == "bw":
        total, since = bw_tick(reset="--reset" in a)
        print("%.2f %.1f %.2f" % (total / 1e9, (time.time() - since) / 3600, bw_month() / 1e9))
    elif cmd == "online-xray":
        print(online_xray())
    elif cmd == "online-ovpn":
        print(online_ovpn())
    elif cmd == "ovpn-sessions":
        for r in ovpn_sessions():
            print("%s|%s|%d|%d|%s" % (r["user"], r["ip"], r["rx"], r["tx"], r["via"]))
    elif cmd == "hy-status":
        line = hy_status()
        if not line:
            sys.exit(1)
        print(line)
    elif cmd == "expired-list":
        for row in expired_accounts(a[1] if len(a) > 1 else None):
            print("%s|%s|%s" % row)
    elif cmd == "renew":
        if not 1 <= int(a[3]) <= 3650:
            raise Fail("days must be 1-3650")
        msg = renew(a[1], a[2], int(a[3]))
        print(msg)
        if msg.startswith("Expiry "):       # saved, but the data quota still blocks the account
            sys.exit(2)
    elif cmd == "limiter":
        limiter_daemon()
    else:
        raise Fail("unknown command")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Fail as e:
        print(e, file=sys.stderr)
        sys.exit(3)
EGCORE_EOF
    echo "# build: $BUILD_STAMP" >> "$EG_CORE.tmp"
    chmod 700 "$EG_CORE.tmp"; mv -f "$EG_CORE.tmp" "$EG_CORE"
}
eg() {
    [[ -f "$EG_CORE" && "$(tail -n1 "$EG_CORE")" == "# build: $BUILD_STAMP" ]] || eg_write_core
    python3 "$EG_CORE" "$@"
}

eg_unit() {     # eg_unit <name> <description> <command> [extra unit line]
    cat > "/etc/systemd/system/$1.service" <<EOF
[Unit]
Description=$2
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=$3
${4:-Restart=always
RestartSec=3}
Environment=PYTHONUNBUFFERED=1

[Install]
WantedBy=multi-user.target
EOF
}

xray_logrotate_setup() {   # copytruncate: Xray keeps writing to the same file, no restart needed
    command -v logrotate >/dev/null 2>&1 || apt-get install -y logrotate >/dev/null 2>&1 || return 1
    mkdir -p /var/lib/eyadtech /etc/logrotate.d /etc/cron.d
    cat > /etc/logrotate.d/eyadtech-xray <<'EOF'
/var/log/xray/access.log /var/log/xray/error.log {
    size 20M
    rotate 2
    compress
    delaycompress
    missingok
    notifempty
    copytruncate
}
EOF
    chmod 644 /etc/logrotate.d/eyadtech-xray
    printf 'PATH=/usr/sbin:/usr/bin:/sbin:/bin\n*/10 * * * * root logrotate -s /var/lib/eyadtech/xray-logrotate.state /etc/logrotate.d/eyadtech-xray >/dev/null 2>&1\n' > /etc/cron.d/eyadtech-xraylog
    chmod 644 /etc/cron.d/eyadtech-xraylog
}

# ============================================================================
#  TELEGRAM ADMIN CONTROL PANEL  -  bridge to the menu's own functions
# ============================================================================
EG_TGBOT="/usr/local/bin/eyad-tgbot.py"
TGBOT_OFF="$APP_DIR/.tgbot_off"             # set by "Stop": upgrades and restores respect it

bot_create() {   # <proto> <name> <days> <devices> <GB>   (SSH password on stdin)
    local proto="$1" name="$2" days="$3" lim="$4" gb="$5" pw=""
    [[ "$proto" =~ ^(ssh|vless|vmess|trojan|ss)$ ]] || { echo "Unknown protocol."; return 1; }
    valid_name "$name" && [[ "$name" != -* ]] || { echo "Invalid username."; return 1; }
    [[ "$days" =~ ^[0-9]{1,4}$ && "$lim" =~ ^[0-9]{1,6}$ && "$gb" =~ ^[0-9]{1,7}$ ]] || { echo "Invalid number."; return 1; }
    if [[ "$proto" == ssh ]]; then
        IFS= read -r pw
        [[ -n "$pw" ]] || pw="$(rand_pass)"
        id "$name" &>/dev/null && { echo "User already exists."; return 1; }
        ssh_add_user "$name" "$pw" "$days" "$lim" >/dev/null || { echo "Failed to create the account."; return 1; }
        eg quota-set ssh "$name" "$gb" >/dev/null 2>&1 || echo "Warning: data cap not saved."
    else
        [[ -f "$XRAY_CONF" ]] || { echo "Xray is not installed."; return 1; }
        xray_user_exists "${proto}-ws" "${name}@${proto}" && { echo "User already exists."; return 1; }
        grep -q "^${proto}|${name}|" "$DB_FILE" 2>/dev/null && { echo "'$name' is expired or suspended: renew or delete it."; return 1; }
        xray_provision "$proto" "$name" "$days" "$lim" "$gb" || return 1
    fi
}

bot_card() {     # <proto> <name> : plain-text credentials, also for suspended / expired accounts
    local proto="$1" name="$2" secret
    valid_name "$name" || return 1
    if [[ "$proto" == ssh ]]; then
        ssh_is_managed "$name" || { echo "User not found."; return 1; }
        secret="$(ssh_acc_pass "$name")"
        [[ -n "$secret" ]] || secret="(not stored: change it from the menu)"
    else
        secret="$(xray_get_secret "${proto}-ws" "${name}@${proto}")"
        [[ -n "$secret" ]] || secret="$(jq -r --arg k "${proto}:${name}" '.[$k] | .id // .password // empty' "$APP_DIR/suspended_xray.json" 2>/dev/null)"
        [[ -n "$secret" ]] || { echo "User not found."; return 1; }
    fi
    account_card "$proto" "$name" "$secret"
}

bot_engine_units() {
    case "$1" in
        udpc) udpc_installed && echo "udp-custom" ;;
        sdns) sdns_installed && echo "eyad-slowdns-nat eyad-slowdns" ;;
        ovpn) ovpn_installed && echo "$(ovpn_unit udp) $(ovpn_unit tcp)" ;;
        hy)   hy_installed && echo "eyad-hysteria" ;;
    esac
}

bot_engines() {  # key|installed|running
    local k u units up
    for k in udpc sdns ovpn hy; do
        units="$(bot_engine_units "$k")"
        if [[ -z "$units" ]]; then echo "$k|0|0"; continue; fi
        up=1
        for u in $units; do systemctl is-active --quiet "$u" 2>/dev/null || up=0; done
        echo "$k|1|$up"
    done
}

bot_engine() {   # <key> <start|stop|restart>
    local units u
    units="$(bot_engine_units "$1")"
    [[ -n "$units" ]] || { echo "Not installed."; return 1; }
    case "$2" in
        stop)    # disabled as well, so the watchdog leaves it off
            for u in $units; do systemctl disable --now "$u" >/dev/null 2>&1 || return 1; done ;;
        start|restart)
            case "$1" in
                udpc) udpc_start ;;
                sdns) sdns_start ;;
                ovpn) ovpn_start ;;
                hy)   systemctl enable eyad-hysteria >/dev/null 2>&1; systemctl restart eyad-hysteria && sleep 2 && systemctl is-active --quiet eyad-hysteria ;;
            esac ;;
        *) return 1 ;;
    esac
}

bot_engine_info() {
    case "$1" in
        udpc) echo "Port     : $(udpc_port)"; echo "Login    : any SSH account" ;;
        sdns) echo "NS       : $(sdns_ns)"; echo "Key      : $(sdns_pub)" ;;
        ovpn) echo "UDP port : $(ovpn_port udp)"; echo "TCP port : $(ovpn_port tcp)"
              echo "Scramble : $(ovpn_scramble_line | sed 's/^scramble //' | grep . || echo off)" ;;
        hy)   hy_uri ;;
    esac
}

bot_restart() {  # <service> : never restarts into a config that fails its test
    local u="$1"
    case "$u" in
        xray)    xray_config_ok >/dev/null 2>&1 || { echo "Xray config test failed: not restarted."; return 1; } ;;
        nginx)   nginx -t >/dev/null 2>&1 || { echo "Nginx config test failed: not restarted."; return 1; } ;;
        haproxy) haproxy -c -q -f "$HAP_CFG" >/dev/null 2>&1 || { echo "HAProxy config test failed: not restarted."; return 1; } ;;
        ssh)     sshd -t >/dev/null 2>&1 || { echo "sshd config test failed: not restarted."; return 1; }; u="$(pro_ssh_unit)" ;;
        ovpn)    ovpn_installed || { echo "OpenVPN is not installed."; return 1; }
                 ovpn_start || { echo "OpenVPN did not start."; return 1; }; return 0 ;;
        eyad-ws-ssh|udp-custom|eyad-slowdns|eyad-hysteria|eyad-udpgw|eyadtech-limiter) ;;
        *) echo "Unknown service."; return 1 ;;
    esac
    pro_has_unit "$u" || { echo "$u is not installed."; return 1; }
    systemctl restart "$u" 2>/dev/null && sleep 1 && systemctl is-active --quiet "$u" || { echo "$u failed to restart."; return 1; }
}

bot_restore_xray_test() {   # <unpacked rootfs> <workdir> : test the backup's Xray config before anything changes
    [[ -f "$1$XRAY_CONF" ]] || return 0
    python3 - "$1" "$1$XRAY_CONF" "$2/xray-test.json" <<'PYEOF' || return 1
import json, os, sys
root, src, dst = sys.argv[1:4]
def walk(v):
    if isinstance(v, dict):
        return {k: (root + x if k in ("certificateFile", "keyFile") and isinstance(x, str)
                    and os.path.isfile(root + x) else walk(x)) for k, x in v.items()}
    return [walk(x) for x in v] if isinstance(v, list) else v
with open(src, encoding="utf-8") as f:
    cfg = walk(json.load(f))
with os.fdopen(os.open(dst, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
    json.dump(cfg, f)
PYEOF
    xray run -test -c "$2/xray-test.json" >>"$LOG_FILE" 2>&1
}

bot_restore() {   # <check|apply> <file.enc> : no prompts ; stdout is shown to the admin
    local st rc=0
    pro_load_env
    [[ -n "$BACKUP_PASS" ]] || { echo "No backup password is set (menu: PRO TOOLS -> 1)."; return 1; }
    st="$(mktemp -d)" || return 1
    _bot_restore "$1" "$2" "$st" || rc=1
    rm -rf "$st"
    return $rc
}

_bot_restore() {   # <check|apply> <file.enc> <workdir>
    local mode="$1" f="$2" st="$3" rc old=0 had_xray=0 failed="" note="" p n m state a=0 e=0 o=0
    [[ -f "$f" ]] || { echo "File not found."; return 1; }
    pro_decrypt "$f" "$st/b.tar.gz" "$BACKUP_PASS"; rc=$?
    if (( rc == 2 )); then echo "$EB_BAD"; return 1; fi
    (( rc == 0 )) || { echo "Cannot decrypt: wrong backup password or damaged file."; return 1; }
    archive_safe "$st/b.tar.gz" || { echo "Unsafe or damaged archive: nothing was restored."; return 1; }
    mkdir "$st/x" && tar -xzf "$st/b.tar.gz" -C "$st/x" || { echo "Cannot unpack."; return 1; }
    [[ -f "$st/x/accounts/passwd" && -d "$st/x/rootfs" ]] || { echo "Not a PRO TOOLS backup (local menu backups are restored from the server menu)."; return 1; }
    bot_restore_xray_test "$st/x/rootfs" "$st" || { echo "The backup's Xray config fails 'xray run -test': nothing was restored."; return 1; }
    [[ "$(head -c7 "$f")" == EYADBK2 ]] || old=1
    n="$(grep -c . "$st/x/accounts/passwd")"
    if [[ "$mode" == check ]]; then
        echo "Checks passed. SSH accounts in this backup: $n"
        (( old )) && echo "Old format: it has no integrity tag, so tampering cannot be detected."
        return 0
    fi

    exec 9>"$PRO_LOCK"; flock -w 120 9 || { echo "A backup or maintenance job is running. Try again."; return 1; }
    export EG_NO_BACKUP=1 EYAD_KEEP_BOT=1
    create_backup full "$BACKUP_PASS" >>"$LOG_FILE" 2>&1 || { echo "Safety backup failed: nothing was restored."; return 1; }
    [[ -f "$XRAY_CONF" ]] && cp -p "$XRAY_CONF" "$st/xray.prev" && had_xray=1
    cp -p "$PRO_ENV" "$st/pro.env"
    systemctl stop eyadtech-limiter >>"$LOG_FILE" 2>&1       # it must not write over the restored databases
    rm -f "$EG_STATE/quota_journal.json"
    if [[ -d "$st/x/rootfs$APP_DIR" ]]; then rm -f "$APP_DIR/suspended_xray.json" "$APP_DIR/ssh_saved_expiry.json"; fi
    pro_restore_accounts "$st/x/accounts" >>"$LOG_FILE" 2>&1
    if ! pro_restore_files "$st/x/rootfs" >>"$LOG_FILE" 2>&1; then
        (( had_xray )) && cp -p "$st/xray.prev" "$XRAY_CONF"
        cp -p "$st/pro.env" "$PRO_ENV"
        systemctl start eyadtech-limiter >>"$LOG_FILE" 2>&1
        echo "Copying files failed, the restore is incomplete. Safety backup: $BACKUP_LAST"; return 1
    fi
    cp -p "$st/pro.env" "$PRO_ENV"              # keep this server's bot, admin and backup password
    rm -f "$TGBOT_OFF"                          # the admin is restoring through the bot: keep it on
    pro_restore_services >>"$LOG_FILE" 2>&1
    if (( had_xray )) && ! { xray_config_ok >>"$LOG_FILE" 2>&1 && systemctl is-active --quiet xray; }; then
        cp -p "$st/xray.prev" "$XRAY_CONF"; systemctl restart xray >>"$LOG_FILE" 2>&1
        note="The restored Xray config did not run: the previous one is back. Xray accounts may not match the database."
    fi
    systemctl start eyadtech-limiter >>"$LOG_FILE" 2>&1
    while IFS='|' read -r p n m state; do
        case "$state" in active) a=$((a+1)) ;; expired) e=$((e+1)) ;; ?*) o=$((o+1)) ;; esac
    done < <(eg list 2>/dev/null)
    for p in $(pro_services); do systemctl is-active --quiet "$p" || failed+="$p "; done
    echo "Accounts: $a active, $e expired, $o suspended or locked."
    echo "Quotas and expiry dates restored."
    echo "Services: ${failed:+check $failed}${failed:-all running}"
    [[ -n "$note" ]] && echo "$note"
    echo "Safety backup of the previous state: $BACKUP_LAST"
    backup_mark_dirty
    [[ -z "$note" ]]
}

bot_cli() {      # CLI: menu --bot <command> ...   (used only by the Telegram panel)
    local cmd="$1"; shift
    case "$cmd" in
        create)      xray_db_sync >/dev/null 2>&1; bot_create "$@" ;;
        card)        bot_card "$@" ;;
        engines)     bot_engines ;;
        engine)      bot_engine "$@" ;;
        engine-info) bot_engine_info "$@" ;;
        restart)     bot_restart "$@" ;;
        restore-check) bot_restore check "$1" ;;
        restore-apply) bot_restore apply "$1" ;;
        *)           echo "Unknown command."; return 1 ;;
    esac
}

tgbot_setup() {   # install / refresh the service; replaces the older button-only bot
    command -v python3 >/dev/null 2>&1 || ensure_pkg python3 python3 || return 1
    tgbot_write || return 1
    systemctl disable --now eyadtech-tgbot >/dev/null 2>&1
    rm -rf /etc/systemd/system/eyadtech-tgbot.service /etc/systemd/system/eyadtech-tgbot.service.d
    eg_unit eyad-tgbot "EYAD TECH Telegram Admin Control Panel" "/usr/bin/python3 $EG_TGBOT" $'Restart=on-failure\nRestartSec=3'
    systemctl daemon-reload
    [[ -f "$TGBOT_OFF" || -n "${EYAD_KEEP_BOT:-}" ]] && return 0
    systemctl enable eyad-tgbot >/dev/null 2>&1
    systemctl restart eyad-tgbot
}

bot_update() {    # CLI: bash install.sh --bot-update : redeploy the menu, engine and bot, then verify
    [[ -f "$FLAG_FILE" ]] || { echo "EYAD TECH is not installed here: run the script without options."; return 1; }
    install_shortcut || { echo "Could not install 'menu'."; return 1; }
    eg_write_core && tgbot_write || { echo "Could not write the bot files."; return 1; }
    local cache rc=0; cache="$(mktemp -d)"
    PYTHONPYCACHEPREFIX="$cache" python3 -m py_compile "$EG_CORE" "$EG_TGBOT" || rc=1
    rm -rf "$cache"
    (( rc == 0 )) || { echo "Python syntax check FAILED."; return 1; }
    echo "Python syntax: OK"
    systemctl restart eyadtech-limiter || echo "WARNING: limiter did not restart."
    tgbot_setup || { echo "Bot service did not start."; rc=1; }
    if [[ -f "$TGBOT_OFF" ]]; then echo "The bot is set to Stopped: start it in menu > PRO TOOLS > 9."
    else
        sleep 5
        if systemctl is-active --quiet eyad-tgbot; then echo "eyad-tgbot: active"; else echo "eyad-tgbot: NOT running"; rc=1; fi
    fi
    journalctl -u eyad-tgbot -n 30 --no-pager
    return $rc
}

tgbot_edit() {    # token + Admin ID only; every other setting is kept
    local v
    pro_load_env
    ui_secret "Bot token${BOT_TOKEN:+ [saved]}" v; v="${v//[[:space:]]/}"; v="${v:-$BOT_TOKEN}"
    [[ "$v" =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || { err "Invalid bot token."; return 1; }
    local old="$BOT_TOKEN"; BOT_TOKEN="$v"
    pro_tg_api getMe || { err "Telegram: $PRO_TG_ERR"; return 1; }
    ui_in "Admin ID (your numeric user ID)${CHAT_ID:+ [$CHAT_ID]}" v; v="${v:-$CHAT_ID}"
    [[ "$v" =~ ^[1-9][0-9]{3,}$ ]] || { err "The Admin ID must be a positive number (not a group or @name)."; return 1; }
    CHAT_ID="$v"
    pro_save_env
    [[ "$old" == "$BOT_TOKEN" ]] || rm -f "$APP_DIR/tg_offset"
    ok "Saved."
    [[ -f "$TGBOT_OFF" ]] || systemctl restart eyad-tgbot
}

tgbot_menu() {
    local c st
    while true; do
        pro_load_env
        ui_menu_page "PRO TOOLS › TELEGRAM CONTROL PANEL"
        st="stopped"; systemctl is-active --quiet eyad-tgbot 2>/dev/null && st="running"
        ui_title "STATUS"
        ui_kv "Service" "$st"
        ui_kv "Bot token" "${BOT_TOKEN:+saved}"
        ui_kv "Admin ID" "${CHAT_ID:-not set}"
        [[ "$CHAT_ID" =~ ^[1-9][0-9]{3,}$ ]] || ui_row "Set a numeric Admin ID: the panel is locked until then."
        ui_bot
        ui_opts "1:Start" "2:Stop" "3:Restart" "4:Edit Token & Admin ID" "5:Show log"
        ui_select c
        case "$c" in
            1) rm -f "$TGBOT_OFF"; if tgbot_setup; then ok "Started. Send /menu to the bot."; else err "Could not start."; fi; pause ;;
            2) touch "$TGBOT_OFF"; systemctl disable --now eyad-tgbot >/dev/null 2>&1; ok "Stopped. Alerts are still sent; their buttons wait until you start it."; pause ;;
            3) rm -f "$TGBOT_OFF"; if tgbot_setup; then ok "Restarted."; else err "Restart failed."; fi; pause ;;
            4) tgbot_edit; pause ;;
            5) journalctl -u eyad-tgbot -n 20 --no-pager -o cat; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

tgbot_write() {
    cat > "$EG_TGBOT.tmp" <<'EYADBOT_EOF'
#!/usr/bin/env python3
# EYAD TECH Telegram Admin Control Panel (standard library only).
# Accounts, databases and alerts go through eyadtech-core.py and "menu --bot", the same code the Bash menu uses.
import contextlib, glob, html, importlib.machinery, importlib.util, json, os, re, secrets, shutil, socket, subprocess, sys, time
import threading
import urllib.request

sys.dont_write_bytecode = True
CORE_PATH = os.environ.get("EG_CORE", "/usr/local/bin/eyadtech-core.py")
_loader = importlib.machinery.SourceFileLoader("eyadcore", CORE_PATH)
core = importlib.util.module_from_spec(importlib.util.spec_from_loader("eyadcore", _loader))
_loader.exec_module(core)

PROTOS = ("ssh", "vmess", "vless", "trojan", "ss")
LABEL = core.LABEL
ENGINES = {"udpc": "UDP Custom", "sdns": "SlowDNS", "ovpn": "OpenVPN XOR", "hy": "Hysteria v1.3"}
SERVICES = {"xray": "Xray", "nginx": "Nginx", "haproxy": "HAProxy", "ssh": "SSH", "eyad-ws-ssh": "SSH-WS",
            "ovpn": "OpenVPN", "udp-custom": "UDP Custom", "eyad-slowdns": "SlowDNS",
            "eyad-hysteria": "Hysteria", "eyad-udpgw": "UDPGW", "eyadtech-limiter": "Limiter"}
# buttons on alerts and on the older panel: still handled by the core
LEGACY = ("pick", "mk", "renewlist", "status", "backup", "renew7", "renew30", "resetquota", "info",
          "reactivate", "delete")
PAGE = 8
CONFIRM_TTL = 60
STATE = {}          # the one admin's create / renew wizard
ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]|\x1b\][^\x07]*\x07")
HOME = [("🏠 Main Menu", "m")]


def esc(s):
    return html.escape(str(s), quote=False)


# ------------------------------- security -----------------------------------
def admin_id():
    """the configured Chat ID, only when it is a private-chat (positive numeric) ID"""
    v = core.env().get("CHAT_ID", "").strip()
    return v if re.fullmatch(r"[1-9][0-9]{3,}", v) else ""


def is_admin(user, chat):
    a = admin_id()
    return bool(a) and str(user.get("id")) == a and str(chat.get("id")) == a and chat.get("type") == "private"


# ------------------------------- telegram -----------------------------------
def keyboard(rows):
    return core.markup(rows)


def send(text, rows=None):
    p = {"chat_id": admin_id(), "parse_mode": "HTML", "text": text, "disable_web_page_preview": "true"}
    if rows:
        p["reply_markup"] = keyboard(rows)
    return core.api("sendMessage", p)


class Screen:
    """one menu message, edited in place"""

    def __init__(self, mid=None):
        self.mid = mid

    def show(self, text, rows):
        if len(text) > 4000:
            text = text[:text.rfind("\n", 0, 3900)] + "\n…"
        if self.mid:
            try:
                core.api("editMessageText", {"chat_id": admin_id(), "message_id": self.mid, "parse_mode": "HTML",
                                             "text": text, "reply_markup": keyboard(rows),
                                             "disable_web_page_preview": "true"})
                return
            except Exception as e:
                if "not modified" in api_error(e):
                    return
        self.mid = (send(text, rows) or {}).get("message_id")


def api_error(e):
    try:
        return str(json.loads(e.read().decode()).get("description", ""))
    except Exception:
        return ""


def delete_message(mid):
    try:
        core.api("deleteMessage", {"chat_id": admin_id(), "message_id": mid})
    except Exception:
        pass


# ------------------------------- backend ------------------------------------
def menu(*args, stdin=None, timeout=300):
    """run the Bash script's own functions; returns (ok, text)"""
    try:
        r = subprocess.run([core.MENU, "--bot", *args], input=stdin if stdin is not None else "",
                           capture_output=True, text=True, errors="replace", timeout=timeout,
                           env=dict(os.environ, HOME="/root", TERM="dumb", LC_ALL="C.UTF-8"))
    except (OSError, subprocess.TimeoutExpired) as e:
        return False, type(e).__name__
    out = ANSI.sub("", r.stdout).strip()
    if r.returncode != 0:
        out = (out + "\n" + ANSI.sub("", r.stderr)).strip()[-800:]
    return r.returncode == 0, out


def accounts(proto=None):
    """[(proto, name, devices, status)] ; status: active | expired | suspended | limit | quota"""
    return sorted((r for r in core.all_accounts() if proto in (None, r[0])), key=lambda r: r[1].lower())


def find(proto, name):
    return next((r for r in accounts(proto) if r[1] == name), None)


def expiry_text(proto, name):
    return core.expiry_date(proto, name)


def bucket(proto, name, status):
    if status == "expired" or core.is_expired(proto, name):
        return "e"
    return "a" if status == "active" else "s"


# ----------------------------- background tasks -----------------------------
BUSY = threading.Lock()         # one heavy task at a time
BUSY_TEXT = "⏳ Another task is already running, please wait."


def heavy(label, job):
    """run job(status_screen) in a daemon thread, so the bot keeps answering"""
    if not BUSY.acquire(blocking=False):
        send(BUSY_TEXT)
        return
    status = Screen()

    def work():
        try:
            job(status)
        except Exception as e:
            reason = str(e) if isinstance(e, core.Fail) else type(e).__name__
            print("task failed: %s" % reason, flush=True)
            with contextlib.suppress(Exception):
                status.show("❌ %s" % esc(reason), [HOME])
        finally:
            BUSY.release()

    try:
        status.show("⏳ Running: %s…" % label, [])
        threading.Thread(target=work, daemon=True).start()
    except Exception:
        BUSY.release()
        raise


# ------------------------------- account card -------------------------------
def card_chunks(text):
    """every link / value becomes its own tap-to-copy block"""
    chunks, cur = [], ""
    for line in text.split("\n"):
        kv = re.match(r"^([A-Za-z][A-Za-z ]{0,10}?)\s*:\s(.+)$", line)
        if "://" in line or "@" in line:
            out = "<code>%s</code>" % esc(line)
        elif kv:
            out = "%s: <code>%s</code>" % (esc(kv.group(1)), esc(kv.group(2)))
        else:
            out = esc(line)
        if cur and len(cur) + len(out) > 3500:
            chunks.append(cur)
            cur = ""
        cur += out + "\n"
    return chunks + [cur]


def send_card(proto, name, title):
    ok, text = menu("card", proto, name)
    nav = [[("👤 Account", "!u:%s:%s" % (proto, name)), ("🏠 Main Menu", "!m")]]
    if not ok:
        return send("❌ Could not build the card:\n<code>%s</code>" % esc(text), nav)
    chunks = card_chunks(text)
    chunks[0] = "%s\n\n%s" % (title, chunks[0])
    for i, c in enumerate(chunks):
        send(c, nav if i == len(chunks) - 1 else None)


# -------------------------------- screens -----------------------------------
def main_menu(scr):
    STATE.clear()
    scr.show("🛠 <b>EYAD TECH — Admin Control Panel</b>\n<code>%s</code>" % esc(core.server_ip()), [
        [("📊 Dashboard & Live Status", "d")],
        [("⚡ Quick Create", "cm")],
        [("🔑 SSH", "p:ssh"), ("🟣 VMess", "p:vmess"), ("🔵 VLESS", "p:vless")],
        [("🐎 Trojan", "p:trojan"), ("🕶 Shadowsocks", "p:ss")],
        [("♻️ Expired (Ready to Renew)", "x:all:0")],
        [("🌐 Tunnel & UDP Engines", "e")],
        [("🛠 Server & System", "s")]])


def active(unit):
    return core.run("systemctl", "is-active", "--quiet", unit).returncode == 0


def engine_status():
    ok, out = menu("engines")
    res = {}
    for line in out.split("\n") if ok else []:
        p = line.split("|")
        if len(p) == 3:
            res[p[0]] = (p[1] == "1", p[2] == "1")
    return res


def state_icon(installed, running):
    return "🟢 running" if running else ("🔴 stopped" if installed else "⚪ not installed")


def os_name():
    for line in core.read_lines("/etc/os-release"):
        if line.startswith("PRETTY_NAME="):
            return line.split("=", 1)[1].strip('"')
    return "Linux"


def cert_info():
    pem = "/etc/eyadtech/ssl/fullchain.pem"
    if not os.path.exists(pem):
        return "no certificate"
    r = core.run("openssl", "x509", "-noout", "-enddate", "-in", pem)
    mode = (core.read_lines("/var/lib/eyadtech/ssl_mode") or ["unknown"])[0]
    bad = core.run("openssl", "x509", "-checkend", "0", "-noout", "-in", pem).returncode != 0
    return "%s %s, expires %s" % ("❌ EXPIRED" if bad else ("⚠️" if mode == "fallback" else "✅"), mode,
                                  r.stdout.strip().replace("notAfter=", "") or "?")


def dashboard(scr):
    mem = {x.split(":")[0]: int(x.split()[1]) for x in core.read_lines("/proc/meminfo")}
    total, used = mem["MemTotal"] // 1024, (mem["MemTotal"] - mem.get("MemAvailable", 0)) // 1024
    up = int(float(core.read_lines("/proc/uptime")[0].split()[0]))
    disk = shutil.disk_usage("/")
    try:
        online = subprocess.run([core.MENU, "--online-count"], capture_output=True, text=True,
                                timeout=60).stdout.strip() or "?"
    except (OSError, subprocess.TimeoutExpired):
        online = "?"
    rows = accounts()
    counts = []
    for p in PROTOS:
        mine = [r for r in rows if r[0] == p]
        exp = sum(1 for r in mine if bucket(r[0], r[1], r[3]) == "e")
        counts.append("%s: <b>%d</b>%s" % (LABEL[p], len(mine), " (%d expired)" % exp if exp else ""))
    eng = engine_status()
    day_bytes = core.bw_tick()[0]
    live = [n for u, n in (("xray", "Xray"), ("nginx", "Nginx"), ("haproxy", "HAProxy"),
                           ("eyad-ws-ssh", "SSH-WS")) if active(u)]
    live += [ENGINES[k] for k in ENGINES if eng.get(k, (False, False))[1]]
    hy = core.hy_status()
    vpn = core.ovpn_sessions()
    extra = "\n<b>Hysteria:</b> %s" % esc(hy) if hy else ""
    if vpn:
        extra += "\n<b>OpenVPN sessions</b> (%d)" % len(vpn) + "".join(
            "\n• <code>%s</code> · %s · %s · %.1f MB" % (esc(r["user"]), r["via"], esc(r["ip"] or "?"),
                                                     (r["rx"] + r["tx"]) / 1e6) for r in vpn[:10])
    scr.show(
        "📊 <b>Dashboard</b>  <i>%s</i>\n\n<b>OS:</b> %s\n<b>Uptime:</b> %dd %dh %dm\n<b>CPU:</b> %.0f%%\n"
        "<b>RAM:</b> %d / %d MB\n<b>Disk:</b> %.1f / %.1f GB\n<b>Load:</b> %.2f %.2f %.2f\n"
        "<b>IP:</b> <code>%s</code>\n<b>Domain:</b> <code>%s</code>\n<b>TLS:</b> %s\n"
        "<b>Active engines:</b> %s\n<b>Online users:</b> %s%s\n<b>Traffic:</b> %.2f GB today, %.2f GB this month\n\n<b>Accounts</b>\n%s" % (
            time.strftime("%H:%M:%S"), esc(os_name()), up // 86400, up % 86400 // 3600, up % 3600 // 60,
            core.cpu_percent(), used, total, disk.used / core.GIB, disk.total / core.GIB, *os.getloadavg(),
            esc(core.server_ip()), esc(core.server_domain() or "none"), esc(cert_info()),
            esc(", ".join(live) or "none"), esc(online), extra,
            day_bytes / 1e9, core.bw_month() / 1e9, "\n".join(counts)),
        [[("🔄 Refresh", "d")], HOME])


def create_menu(scr):
    STATE.clear()
    scr.show("⚡ <b>Quick Create</b>", [
        [("SSH", "c:ssh"), ("VMess", "c:vmess"), ("VLESS", "c:vless")],
        [("Trojan", "c:trojan"), ("Shadowsocks", "c:ss")],
        [("🎲 Trial 1h", "pick:1h"), ("🎲 7 days", "pick:7d"), ("🎲 30 days", "pick:30d")],
        HOME])


def manager(scr, proto):
    STATE.clear()
    rows = accounts(proto)
    n = {"a": 0, "e": 0, "s": 0}
    for r in rows:
        n[bucket(r[0], r[1], r[3])] += 1
    scr.show("<b>%s Manager</b>\n🟢 Active: %d\n🔴 Expired: %d\n⏸ Paused: %d" % (LABEL[proto], n["a"], n["e"], n["s"]), [
                 [("➕ Create Account", "c:%s" % proto)],
                 [("📋 All Users", "l:%s:all:0" % proto)],
                 [("🟢 Active", "l:%s:a:0" % proto), ("🔴 Expired", "l:%s:e:0" % proto),
                  ("⏸ Paused", "l:%s:s:0" % proto)],
                 [("♻️ Expired (Ready to Renew)", "x:%s:0" % proto)],
                 HOME])


def user_list(scr, proto, flt, page):
    items = [(bucket(r[0], r[1], r[3]), r) for r in accounts(proto)]
    items = [x for x in items if flt == "all" or x[0] == flt]
    items.sort(key=lambda x: ("aes".index(x[0]), x[1][1].lower()))
    page = max(0, min(page, (len(items) - 1) // PAGE))
    part = items[page * PAGE:(page + 1) * PAGE]
    titles = {"a": "🟢 ACTIVE", "e": "🔴 EXPIRED", "s": "⏸ PAUSED"}
    text, last, kb = "<b>%s users</b> (%d) — page %d" % (LABEL[proto], len(items), page + 1), None, []
    for b, r in part:
        if b != last:
            text += "\n\n<b>%s</b>" % titles[b]
            last = b
        text += "\n• <code>%s</code> — %s" % (esc(r[1]), expiry_text(proto, r[1]))
        if core.NAME_RE.fullmatch(r[1]):
            kb.append([("%s %s" % (titles[b][0], r[1]), "u:%s:%s" % (proto, r[1]))])
        else:
            text += " (Bash menu only)"
    if not part:
        text += "\n\nNo accounts here."
    nav = ([("◀️", "l:%s:%s:%d" % (proto, flt, page - 1))] if page else []) + \
          ([("▶️", "l:%s:%s:%d" % (proto, flt, page + 1))] if (page + 1) * PAGE < len(items) else [])
    scr.show(text, kb + ([nav] if nav else []) + [[("⬅️ Back", "p:%s" % proto)] + HOME])


def user_screen(scr, proto, name, note=""):
    STATE.clear()
    r = find(proto, name)
    if not r:
        return scr.show("%sAccount <code>%s</code> not found." % (note, esc(name)),
                        [[("⬅️ Back", "p:%s" % proto)] + HOME])
    b = bucket(proto, name, r[3])
    q = core.quotas().get((proto, name), [0, 0])
    status = {"a": "🟢 active", "e": "🔴 expired", "s": "⏸ %s" % ("paused" if r[3] == "suspended" else r[3])}[b]
    key = "%s:%s" % (proto, name)
    kb = [[("♻️ Renew", "rn:" + key), ("🔗 Export", "sl:" + key)]]
    if b == "a":
        kb.append([("⏸ Pause", "sp:" + key), ("🗑 Delete", "dq:" + key)])
    elif b == "s":
        kb.append([("▶️ Resume", "rs:" + key), ("🗑 Delete", "dq:" + key)])
    else:
        kb.append([("🗑 Delete", "dq:" + key)])
    if q[1]:
        kb.append([("📦 Reset data usage", "qr:" + key)])
    kb.append([("⬅️ Back", "l:%s:all:0" % proto)] + HOME)
    scr.show("%s👤 <b>%s</b> · %s\n\n<b>Status:</b> %s\n<b>Expires:</b> %s\n<b>Devices:</b> %s\n"
             "<b>Data:</b> %.2f / %s GB" % (note, esc(name), LABEL[proto], status, expiry_text(proto, name),
                                            r[2] or "unlimited", q[1] / core.GIB, q[0] or "∞"), kb)


EXPIRED_PAGE = 5


def expired_screen(scr, flt, page, note=""):
    STATE.clear()
    rows = core.expired_accounts(None if flt == "all" else flt)
    page = max(0, min(page, (len(rows) - 1) // EXPIRED_PAGE))
    text = "%s♻️ <b>Expired — Ready to Renew</b> (%d)" % (note, len(rows))
    kb = []
    for proto, name, date in rows[page * EXPIRED_PAGE:(page + 1) * EXPIRED_PAGE]:
        key = "%s:%s" % (proto, name)
        text += "\n• <code>%s</code> · %s — expired %s" % (esc(name), LABEL[proto], date)
        kb.append([("👤 %s · %s" % (LABEL[proto], name), "u:" + key)])
        kb.append([("+%dd %s" % (d, name), "xr:%s:%d:%s:%d" % (key, d, flt, page)) for d in (7, 30)])
    if not rows:
        text += "\n\nNo expired accounts."
    nav = ([("◀️", "x:%s:%d" % (flt, page - 1))] if page else []) + \
          ([("▶️", "x:%s:%d" % (flt, page + 1))] if (page + 1) * EXPIRED_PAGE < len(rows) else [])
    back = [] if flt == "all" else [("⬅️ Back", "p:%s" % flt)]
    scr.show(text, kb + ([nav] if nav else []) + [back + HOME])


def expired_renew(scr, proto, name, days, flt, page):
    r = find(proto, name)
    if not r or not core.is_retained_expired(proto, name, r[3]):    # a second tap adds no more days
        return expired_screen(scr, flt, page, "ℹ️ %s is no longer expired: nothing changed.\n\n" % esc(name))
    msg = core.renew(proto, name, days)
    expired_screen(scr, flt, page, "✅ %s: %s\n\n" % (esc(name), esc(msg)))


# -------------------------------- wizard ------------------------------------
STEPS = {"name": "Username:", "password": "Password:", "days": "Days:", "devices": "Limit:"}
CHOICES = {"password": [("🎲 Random", "rnd")],
           "days": [("7", "7"), ("15", "15"), ("30", "30"), ("60", "60")],
           "devices": [("1", "1"), ("2", "2"), ("3", "3"), ("Unlimited", "0")]}
RANGE = {"days": (1, 3650), "devices": (0, 100000)}


def wizard(scr, error=""):
    s = STATE
    row = [(t, "w:%s:%s" % (s["step"], v)) for t, v in CHOICES.get(s["step"], [])]
    scr.show(("⚠️ %s\n" % esc(error) if error else "") + STEPS[s["step"]],
             ([row] if row else []) + [[("❌ Cancel", "p:%s" % s["proto"])]])
    s["mid"] = scr.mid                    # the edit may have fallen back to a new message


def start_wizard(scr, proto):
    STATE.clear()
    STATE.update(kind="create", proto=proto, step="name")
    wizard(scr)


def wizard_input(scr, value):
    s = STATE
    step, proto = s["step"], s["proto"]
    if step == "name":
        if not core.NAME_RE.fullmatch(value) or value.startswith("-"):
            return wizard(scr, "3-32 letters, numbers, _ -")
        if find(proto, value) is not None or (proto == "ssh" and core.ssh_exists(value)):
            return wizard(scr, "Username taken.")
        s["name"], s["step"] = value, "password" if proto == "ssh" else "days"
    elif step == "password":
        if value == "rnd":
            value = secrets.token_hex(5)
        if not re.fullmatch(r"[A-Za-z0-9._@!#%+=:-]{4,64}", value):
            return wizard(scr, "4-64 characters, no spaces.")
        s["password"], s["step"] = value, "days"
    else:
        if step == "devices" and value.lower() == "unlimited":
            value = "0"
        lo, hi = RANGE[step]
        if not value.isdecimal() or not lo <= int(value) <= hi:
            return wizard(scr, "Number from %d to %d." % (lo, hi))
        s[step] = int(value)
        if step == "devices":
            return create(scr)
        s["step"] = "devices"
    wizard(scr)


def create(scr):
    if BUSY.locked():
        return send(BUSY_TEXT)            # the wizard stays, so the admin can tap again
    s = dict(STATE)
    STATE.clear()                         # a second tap does nothing
    proto, name = s["proto"], s["name"]

    def job(status):
        ok, out = menu("create", proto, name, str(s["days"]), str(s["devices"]), "0",
                       stdin=s.get("password", "") + "\n")
        if not ok:
            return status.show("❌ <b>Not created</b>\n<code>%s</code>" % esc(out),
                               [[("⬅️ Back", "p:%s" % proto)] + HOME])
        delete_message(status.mid)
        send_card(proto, name, "✅ <b>%s account created</b>" % LABEL[proto])

    delete_message(scr.mid)
    heavy("creating <code>%s</code>" % esc(name), job)


def do_renew(scr, proto, name, days):
    scr.show("⏳ Renewing…", [HOME])
    msg = core.renew(proto, name, days)
    user_screen(scr, proto, name, "✅ %s\n\n" % esc(msg))


# ------------------------------- engines ------------------------------------
def engines(scr):
    st = engine_status()
    text = "🌐 <b>Tunnel & UDP Engines</b>\n\n" + "\n".join(
        "<b>%s:</b> %s" % (v, state_icon(*st.get(k, (False, False)))) for k, v in ENGINES.items())
    scr.show(text, [[("UDP Custom", "en:udpc"), ("SlowDNS", "en:sdns")],
                    [("OpenVPN XOR", "en:ovpn"), ("Hysteria", "en:hy")],
                    [("🔄 Refresh", "e")], HOME])


def engine(scr, key, note=""):
    installed, running = engine_status().get(key, (False, False))
    info = menu("engine-info", key)[1] if installed else "Install it from the Bash menu."
    text = "%s<b>%s:</b> %s\n\n%s" % (note, ENGINES[key], state_icon(installed, running),
                                     card_chunks(info[:2500])[0])
    kb = []
    if installed:
        kb.append([("▶️ Start", "ea:%s:start" % key), ("⏹ Stop", "eq:%s" % key),
                   ("🔁 Restart", "ea:%s:restart" % key)])
        if key == "ovpn":
            kb.append([("📄 Send client files", "ovf")])
    scr.show(text, kb + [[("⬅️ Back", "e")] + HOME])


def engine_action(scr, key, action):
    def job(status):
        ok, out = menu("engine", key, action)
        engine(status, key, "✅ Done\n\n" if ok else "❌ Failed\n<code>%s</code>\n\n" % esc(out))

    heavy("%s: %s" % (ENGINES[key], action), job)


def send_ovpn_files():
    def job(status):
        r = core.run(core.MENU, "--ovpn-export")
        if r.returncode != 0:
            raise core.Fail("OpenVPN export failed")
        for path in r.stdout.split():
            core.send_document(path, "OpenVPN XOR client (log in with an SSH account)")
        status.show("✅ Client files sent.", [HOME])

    heavy("OpenVPN client files", job)


def backup_now():
    def job(status):
        p = subprocess.Popen([core.MENU, "--backup-now"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
        ok = p.wait() == 0
        status.show("✅ Backup finished." if ok else "❌ Backup failed (see the watchdog log).", [HOME])

    heavy("backup", job)


# ------------------------------- restore ------------------------------------
RESTORES = {}                    # button token -> file waiting for the admin's confirmation
RESTORING = threading.Event()    # account changes are refused while a restore runs
UPLOAD_MAX = 20 * 1000 * 1000    # Telegram bots cannot download more


def restore_menu(scr):
    scr.show("♻️ <b>Restore Backup</b>\n\nUse the newest backup on this server, or send a <code>.enc</code> "
             "file to this chat (up to 20 MB).", [[("📦 Latest local backup", "bkl")], [("⬅️ Back", "s")] + HOME])


def restore_offer(path):
    """verify the file in the background, then ask for confirmation"""
    def job(status):
        ok, out = menu("restore-check", path, timeout=600)
        if not ok:
            return status.show("❌ %s" % esc(out), [HOME])
        st = os.stat(path)
        token = secrets.token_hex(4)
        RESTORES.clear()
        RESTORES[token] = path
        confirm(status, "<b>Restore this backup?</b>\n\n<code>%s</code>\n%.1f MB · %s\n%s\n\nConfigs are "
                "overwritten and users may disconnect. A safety backup is made first." % (
                    esc(os.path.basename(path)), st.st_size / 1e6,
                    time.strftime("%Y-%m-%d %H:%M", time.localtime(st.st_mtime)), esc(out)), "bky:" + token, "s")

    heavy("checking the backup", job)


def restore_latest():
    files = glob.glob("/root/eyadtech-backup-*.enc")
    if not files:
        return send("No local backup found in <code>/root</code>.")
    restore_offer(max(files, key=os.path.getmtime))


def restore_upload(doc):
    name = str(doc.get("file_name", ""))
    if not name.endswith(".enc"):
        return send("Send a <code>.enc</code> backup file.")
    if int(doc.get("file_size") or 0) > UPLOAD_MAX:
        return send("That file is over 20 MB. Copy it to the server and restore it from the menu.")
    if BUSY.locked():
        return send(BUSY_TEXT)
    info = core.api("getFile", {"file_id": doc["file_id"]})
    url = "https://api.telegram.org/file/bot%s/%s" % (core.env()["BOT_TOKEN"], info["file_path"])
    path = "/root/eyadtech-upload-%s.enc" % secrets.token_hex(4)
    with urllib.request.urlopen(url, timeout=120) as r:
        data = r.read(UPLOAD_MAX + 1)
    if len(data) > UPLOAD_MAX:
        return send("That file is over 20 MB.")
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
        f.write(data)
    restore_offer(path)


def restore_apply(scr, token):
    if BUSY.locked():
        return send(BUSY_TEXT)
    path = RESTORES.pop(token, None)
    if not path:
        return scr.show("⌛ That restore button is no longer active.", [HOME])

    def job(status):
        # its own systemd unit: a bot restart cannot kill a half-finished restore
        cmd = ["systemd-run", "--wait", "--pipe", "--collect", "--quiet", "--unit=eyad-tg-restore",
               "--setenv=HOME=/root", "--setenv=TERM=dumb", "--setenv=LC_ALL=C.UTF-8",
               core.MENU, "--bot", "restore-apply", path]
        try:
            r = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
            out = ANSI.sub("", r.stdout + ("" if r.returncode == 0 else r.stderr)).strip()[-1500:]
            status.show("%s\n\n%s" % ("✅ <b>Restore finished</b>" if r.returncode == 0 else
                                        "❌ <b>Restore needs attention</b>", esc(out)), [HOME])
        finally:
            RESTORING.clear()
            if os.path.basename(path).startswith("eyadtech-upload-"):
                with contextlib.suppress(OSError):
                    os.remove(path)

    delete_message(scr.mid)
    RESTORING.set()
    try:
        heavy("restoring the backup (several minutes)", job)
    except Exception:
        RESTORING.clear()
        raise


# -------------------------------- server ------------------------------------
def server(scr, note=""):
    scr.show(note + "🛠 <b>Server & System</b>", [
        [("🔁 Restart a service", "sr")],
        [("🔒 Domain & SSL", "ssl"), ("📈 Bandwidth", "bw")],
        [("🔐 Backup now", "bk"), ("♻️ Restore Backup", "bkr")],
        [("⚠️ Reboot VPS", "rb")],
        HOME])


def alert_status(scr, proto, name):
    """state of the account and of the services behind its protocol, with restart buttons"""
    keys = ["ssh", "eyad-ws-ssh"] if proto == "ssh" else ["xray", "nginx"]
    keys.append("eyadtech-limiter")
    lines = ["%s %s" % ("🟢" if core.run("systemctl", "is-active", "--quiet", k).returncode == 0 else "🔴",
                        SERVICES[k]) for k in keys]
    scr.show("👤 <code>%s</code> · %s: <b>%s</b>\n\n%s" % (
        esc(name), LABEL[proto], esc(core.status_of(proto, name)), "\n".join(lines)),
        [[("🔄 " + SERVICES[k], "sx:" + k) for k in keys], [("👤 Account", "u:%s:%s" % (proto, name))] + HOME])


def restart_list(scr, note=""):
    items = [("%s" % v, "sx:" + k) for k, v in SERVICES.items()]
    scr.show(note + "🔁 <b>Restart a service</b>",
             [items[i:i + 3] for i in range(0, len(items), 3)] + [[("⬅️ Back", "s")] + HOME])


def ssl_screen(scr):
    d, ip = core.server_domain(), core.server_ip()
    dns = "-"
    if d:
        try:
            got = socket.gethostbyname(d)
            dns = got + (" ✅ points here" if got == ip else " ⚠️ not this server (normal behind a CDN)")
        except OSError:
            dns = "❌ does not resolve"
    scr.show("🔒 <b>Domain & SSL</b>\n\n<b>Domain:</b> <code>%s</code>\n<b>DNS:</b> %s\n<b>Server IP:</b> "
             "<code>%s</code>\n<b>Certificate:</b> %s" % (esc(d or "none"), esc(dns), esc(ip), esc(cert_info())),
             [[("🔄 Refresh", "ssl")], [("⬅️ Back", "s")] + HOME])


def bandwidth(scr):
    total, since = core.bw_tick()
    top = sorted(core.quotas().items(), key=lambda kv: -kv[1][1])[:10]
    lines = "\n".join("• <code>%s</code> (%s): %.2f GB" % (esc(n), LABEL.get(p, p), v[1] / core.GIB)
                      for (p, n), v in top if v[1]) or "No per-user traffic recorded yet."
    scr.show("📈 <b>Bandwidth</b>\n\n<b>Server:</b> %.2f GB in the last %.1f h\n<b>This month:</b> %.2f GB"
             "\n\n<b>Top users</b>\n%s" % (total / 1e9, (time.time() - since) / 3600, core.bw_month() / 1e9, lines),
        [[("🔄 Refresh", "bw")], [("⬅️ Back", "s")] + HOME])


def confirm(scr, question, data, back):
    scr.show("⚠️ %s\n<i>This button works for %d seconds.</i>" % (question, CONFIRM_TTL),
             [[("✅ Yes, do it", "%s:%d" % (data, time.time()))], [("✖️ Cancel", back)] + HOME])


def fresh(ts):
    return ts.isdecimal() and 0 <= time.time() - int(ts) <= CONFIRM_TTL


def reboot(scr):
    scr.show("🔄 <b>Rebooting now.</b> You will get a message when the services are back.", [HOME])
    core.write_file("/var/lib/eyadtech/reboot.pending", "%d\n" % time.time())
    subprocess.Popen(["systemctl", "reboot"])


# ------------------------------- routing ------------------------------------
def route(scr, data):
    p = data.split(":")
    a, rest = p[0], p[1:]
    if a != "w" and a != "c":
        STATE.clear()
    if RESTORING.is_set() and a not in ("m", "d", "s", "e", "bw", "p", "l", "u", "x"):
        return send(BUSY_TEXT)
    if a == "m":
        return main_menu(scr)
    if a == "d":
        return dashboard(scr)
    if a == "cm":
        return create_menu(scr)
    if a == "e":
        return engines(scr)
    if a == "s":
        return server(scr)
    if a == "sr":
        return restart_list(scr)
    if a == "ssl":
        return ssl_screen(scr)
    if a == "svc" and len(rest) == 2 and rest[0] in PROTOS and core.NAME_RE.fullmatch(rest[1]):
        return alert_status(scr, rest[0], rest[1])
    if a == "bw":
        return bandwidth(scr)
    if a == "rb":
        return confirm(scr, "<b>Reboot the VPS?</b> All users disconnect.", "ry", "s")
    if a == "ry" and len(rest) == 1:
        if not fresh(rest[0]):
            return server(scr, "⌛ Confirmation expired.\n\n")
        return send(BUSY_TEXT) if BUSY.locked() else reboot(scr)
    if a == "bk":
        return backup_now()
    if a == "bkr":
        return restore_menu(scr)
    if a == "bkl":
        return restore_latest()
    if a == "bky" and len(rest) == 2:
        return restore_apply(scr, rest[0]) if fresh(rest[1]) else server(scr, "⌛ Confirmation expired.\n\n")
    if a == "ovf":
        return send_ovpn_files()
    if a == "sx" and len(rest) == 1 and rest[0] in SERVICES:
        unit = rest[0]

        def job(status):
            ok, out = menu("restart", unit)
            restart_list(status, ("✅ %s restarted\n\n" % SERVICES[unit]) if ok else "❌ %s\n\n" % esc(out))

        return heavy("restarting %s" % SERVICES[unit], job)
    if a in ("en", "eq") and len(rest) == 1 and rest[0] in ENGINES:
        if a == "en":
            return engine(scr, rest[0])
        return confirm(scr, "<b>Stop %s?</b> It stays off until you start it." % ENGINES[rest[0]],
                       "ex:" + rest[0], "en:" + rest[0])
    if a == "ex" and len(rest) == 2 and rest[0] in ENGINES:
        return engine_action(scr, rest[0], "stop") if fresh(rest[1]) else engine(scr, rest[0], "⌛ Expired.\n\n")
    if a == "ea" and len(rest) == 2 and rest[0] in ENGINES and rest[1] in ("start", "restart"):
        return engine_action(scr, rest[0], rest[1])
    if a == "w" and len(rest) == 2:
        if STATE.get("kind") != "create" or STATE.get("step") != rest[0] or STATE.get("mid") != scr.mid:
            return scr.show("This step is no longer active.", [HOME])
        return wizard_input(scr, rest[1])

    if a == "x" and len(rest) == 2 and rest[0] in ("all",) + PROTOS and rest[1].isdecimal():
        return expired_screen(scr, rest[0], int(rest[1]))
    if (a == "xr" and len(rest) == 5 and rest[0] in PROTOS and core.NAME_RE.fullmatch(rest[1])
            and rest[2] in ("7", "30") and rest[3] in ("all",) + PROTOS and rest[4].isdecimal()):
        return expired_renew(scr, rest[0], rest[1], int(rest[2]), rest[3], int(rest[4]))

    # everything below is about one protocol
    if not rest or rest[0] not in PROTOS:
        return main_menu(scr)
    proto = rest[0]
    if a == "p":
        return manager(scr, proto)
    if a == "c":
        return start_wizard(scr, proto)
    if a == "l" and len(rest) == 3 and rest[1] in ("all", "a", "e", "s") and rest[2].isdecimal():
        return user_list(scr, proto, rest[1], int(rest[2]))

    # ... or about one account
    if a not in ("u", "sl", "rn", "rd", "sp", "rs", "qr", "dq", "dx") or len(rest) < 2 or not core.NAME_RE.fullmatch(rest[1]):
        return main_menu(scr)
    name = rest[1]
    key = "%s:%s" % (proto, name)
    if a == "u" or not find(proto, name):
        return user_screen(scr, proto, name)
    if a == "sl":
        STATE.clear()
        delete_message(scr.mid)
        return send_card(proto, name, "🔗 <b>%s account</b>" % LABEL[proto])
    if a == "rn":
        STATE.update(kind="renew", proto=proto, name=name, mid=scr.mid)
        return scr.show("♻️ <b>%s</b>\nDays:" % esc(name),
                        [[(str(d), "rd:%s:%d" % (key, d)) for d in (7, 15, 30, 60)],
                         [("❌ Cancel", "u:" + key)]])
    if a == "rd" and len(rest) == 3 and rest[2].isdecimal() and 1 <= int(rest[2]) <= 3650:
        return do_renew(scr, proto, name, int(rest[2]))
    if a == "sp":
        core.suspend(proto, name, "suspended")
        return user_screen(scr, proto, name, "⏸ Paused.\n\n")
    if a == "rs":
        core.restore(proto, name)
        return user_screen(scr, proto, name, "▶️ Resumed.\n\n")
    if a == "qr":
        core.quota_set(proto, name, reset=True)
        return user_screen(scr, proto, name, "📦 Data usage reset.\n\n")
    if a == "dq":
        return confirm(scr, "<b>Delete %s</b> (%s) permanently?" % (esc(name), LABEL[proto]), "dx:" + key, "u:" + key)
    if a == "dx" and len(rest) == 3:
        if not fresh(rest[2]):
            return user_screen(scr, proto, name, "⌛ Confirmation expired.\n\n")
        core.delete(proto, name)
        return scr.show("🗑 <code>%s</code> deleted." % esc(name), [[("⬅️ Back", "p:%s" % proto)] + HOME])
    main_menu(scr)


def on_callback(cq):
    msg = cq.get("message") or {}
    if not is_admin(cq.get("from") or {}, msg.get("chat") or {}):
        return                                          # silent: no answer, no data
    data = str(cq.get("data", ""))
    if data.split(":")[0] in LEGACY:
        if RESTORING.is_set():
            return send(BUSY_TEXT)
        return core.handle(cq)
    try:
        core.api("answerCallbackQuery", {"callback_query_id": cq["id"]})
    except Exception:
        pass
    mid = msg.get("message_id")
    if data.startswith("!"):                            # from a saved card: keep it, open a new menu
        try:
            core.api("editMessageReplyMarkup", {"chat_id": admin_id(), "message_id": mid})
        except Exception:
            pass
        data, mid = data[1:], None
    if data.startswith("svc:"):                         # from an alert: reply below it, keep its buttons
        mid = None
    scr = Screen(mid)
    try:
        route(scr, data)
    except Exception as e:
        report(scr, e)


def on_message(msg):
    if not is_admin(msg.get("from") or {}, msg.get("chat") or {}):
        return
    if msg.get("document"):
        try:
            return restore_upload(msg["document"])
        except Exception as e:
            return report(Screen(), e)
    text = str(msg.get("text", "")).strip()
    if not text:
        return
    cmd = text.split()[0].split("@")[0].lower()
    if cmd in ("/start", "/menu", "/cancel"):
        return main_menu(Screen())
    if not STATE:
        return main_menu(Screen())
    if RESTORING.is_set():
        return send(BUSY_TEXT)
    delete_message(msg.get("message_id"))               # keeps the chat clean, passwords included
    scr = Screen(STATE.get("mid"))
    try:
        if STATE["kind"] == "create":
            wizard_input(scr, text)
        elif text.isdecimal() and 1 <= int(text) <= 3650:
            proto, name = STATE["proto"], STATE["name"]
            STATE.clear()
            do_renew(scr, proto, name, int(text))
        else:
            send("Type a number of days from 1 to 3650.")
    except Exception as e:
        report(scr, e)


def report(scr, e):
    STATE.clear()
    reason = str(e) if isinstance(e, core.Fail) else type(e).__name__
    print("error: %s" % reason, flush=True)
    scr.show("❌ %s" % esc(reason), [HOME])


def main():
    core.migrate()
    offfile = core.APP + "/tg_offset"
    token, warned = None, False
    while True:
        try:
            conf = core.env()
            if not conf.get("BOT_TOKEN") or not admin_id():
                if not warned:
                    print("waiting: set a bot token and a numeric private Admin ID (menu > PRO TOOLS > 9)", flush=True)
                    warned = True
                time.sleep(15)
                continue
            if token != conf["BOT_TOKEN"]:
                token, warned = conf["BOT_TOKEN"], False
                try:
                    core.api("setMyCommands", {"commands": json.dumps(
                        [{"command": "menu", "description": "Open the control panel"}]),
                        "scope": json.dumps({"type": "chat", "chat_id": int(admin_id())})})
                except Exception:
                    pass
            off = (core.read_lines(offfile) or ["0"])[0]
            updates = core.api("getUpdates", {"offset": off, "timeout": 50,
                                              "allowed_updates": json.dumps(["message", "callback_query"])},
                               timeout=70)
            for u in updates or []:
                core.write_lines(offfile, [str(u["update_id"] + 1)])   # first: a reboot is never replayed
                try:
                    if "message" in u:
                        on_message(u["message"])
                    elif "callback_query" in u:
                        on_callback(u["callback_query"])
                except Exception as e:
                    print("update failed: %s" % type(e).__name__, flush=True)
        except Exception as e:
            code = getattr(e, "code", "")
            print("bot: %s %s" % (type(e).__name__, code), flush=True)
            if code == 409:
                print("bot: another server or process (or a webhook) is using this bot token: stop it", flush=True)
            time.sleep(10)


if __name__ == "__main__":
    main()
EYADBOT_EOF
    [[ -s "$EG_TGBOT.tmp" ]] || return 1
    chmod 700 "$EG_TGBOT.tmp"; mv -f "$EG_TGBOT.tmp" "$EG_TGBOT"
}

eg_setup() {
    mkdir -p "$APP_DIR" /var/lib/eyadtech
    eg_write_core || return 1
    xray_log_perms
    if [[ -f "$XRAY_CONF" ]]; then eg ensure-log || echo "${M}Xray access log not enabled: Xray device limits will not work"; fi
    xray_logrotate_setup || echo "Xray log rotation not installed"
    # the old bash SSH limiter is replaced
    systemctl disable --now eyad-limiter >/dev/null 2>&1
    rm -f /etc/systemd/system/eyad-limiter.service /usr/local/bin/eyad-limiter.sh
    rm -rf /etc/systemd/system/eyad-limiter.service.d
    eg_unit eyadtech-limiter "EYAD TECH device limiter" "/usr/bin/python3 $EG_CORE limiter"
    eg_unit eyadtech-postboot "EYAD TECH post-reboot confirmation" "/usr/local/bin/menu --post-boot" "Restart=no"
    systemctl daemon-reload
    systemctl enable eyadtech-limiter eyadtech-postboot >/dev/null 2>&1
    systemctl restart eyadtech-limiter
    tgbot_setup || echo "Telegram control panel not started (PRO TOOLS -> 9)"
}

eg_haproxy_sync() {     # Nginx:8081 expects the PROXY header, so HAProxy must send it
    [[ -f "$HAP_CFG" ]] && grep -qE 'server nginx 127\.0\.0\.1:8081$' "$HAP_CFG" || return 0
    sed -i -E 's/(server nginx 127\.0\.0\.1:8081)$/\1 send-proxy/' "$HAP_CFG"
    haproxy -c -q -f "$HAP_CFG" && systemctl try-reload-or-restart haproxy
    return 0
}

eg_state_label() { case "$1" in limit) echo "over-limit" ;; *) echo "$1" ;; esac; }

# -------------------------- 03:00 VIP MAINTENANCE ---------------------------
pro_daily_maintenance() {   # CLI: menu --daily-vip-maintenance (housekeeping only: nothing is restarted, so no user is cut off)
    local gb hours newly s failed="" active=0 expired=0 susp=0 p n m st ram disk
    exec 9>"$PRO_LOCK"; flock -w 300 9 || return 1
    local month
    read -r gb hours month < <(eg bw --reset)
    newly="$(eg expire)" || pro_wd_log "maintenance: expiry check FAILED"
    [[ -n "$newly" ]] && save_on_change_backup
    for s in $(pro_services); do
        pro_healthy "$s" || failed+="$s "
    done
    exec 9>&-
    while IFS='|' read -r p n m st; do
        case "$st" in active) active=$((active+1)) ;; expired) expired=$((expired+1)) ;; limit|quota|suspended) susp=$((susp+1)) ;; esac
    done < <(eg list)
    ram="$(free -m | awk '/^Mem:/{printf "%d/%d MB (%d%%)", $3, $2, $3*100/$2}')"
    disk="$(df -h / | awk 'NR==2{print $3"/"$2" ("$5")"}')"
    newly="$(printf '%s' "$newly" | grep -c .)"
    pro_wd_log "maintenance: ${gb:-?} GB, newly expired $newly, unhealthy: ${failed:-none}"
    pro_tg_message "📊 <b>Daily Server Report</b>
<b>Server:</b> <code>$(get_ip)</code>
<b>Traffic (RX+TX, last ${hours:-?}h):</b> ${gb:-unknown} GB
<b>Traffic this month:</b> ${month:-unknown} GB
<b>Active users:</b> $active
<b>Expired:</b> $expired  (newly: $newly)
<b>Suspended:</b> $susp
<b>RAM:</b> $ram
<b>Disk:</b> $disk
<b>Services:</b> ${failed:+⚠️ check: $failed}${failed:-all running ✅}" || pro_wd_log "report not sent: $PRO_TG_ERR"
    [[ -z "$failed" ]]
}

# ------------------------------- ANTI-CHOKE ---------------------------------
CHOKE_MARK="/run/eyadtech-choke"
REBOOT_LOCK="/var/lib/eyadtech/reboot.lock"
REBOOT_PENDING="/var/lib/eyadtech/reboot.pending"

pro_choked() {      # -> CHOKE_WHY
    local ram load cpus
    ram="$(awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{if (t) printf "%d", (t-a)*100/t; else print 0}' "${MEMINFO:-/proc/meminfo}")"
    read -r _ load _ < "${LOADAVG:-/proc/loadavg}"     # 5-minute average: brief spikes are not overload
    cpus="$(nproc)"
    CHOKE_WHY="RAM ${ram}%, 5-min load ${load} on ${cpus} CPU"
    (( ram >= 92 )) || awk -v l="$load" -v c="$cpus" 'BEGIN{exit !(l >= 2*c)}'
}

pro_choke_check() {
    local s host up
    if ! pro_choked; then rm -f "$CHOKE_MARK"; return 0; fi
    read -r up _ < "${UPTIMEF:-/proc/uptime}"
    (( ${up%.*} >= 600 )) || return 0               # let a fresh boot settle
    host="$(get_ip)"
    if [[ ! -f "$APP_DIR/.auto_reboot" ]]; then    # default: warn only, never cut clients off
        pro_wd_log "CHOKED ($CHOKE_WHY): warning only"
        pro_wd_alert choke "⚠️ <code>$host</code> is under heavy load ($CHOKE_WHY). Nothing was restarted."
        return 0
    fi
    if [[ -z "$(find "$CHOKE_MARK" -mmin -5 2>/dev/null)" ]]; then
        # Stage 1: soft recovery
        touch "$CHOKE_MARK"; pro_wd_log "CHOKED ($CHOKE_WHY): soft recovery"
        sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
        for s in xray nginx haproxy eyad-ws-ssh; do
            systemctl is-enabled --quiet "$s" 2>/dev/null && pro_config_ok "$s" \
                && { systemctl reset-failed "$s" 2>/dev/null; systemctl restart "$s" 2>>"$WD_LOG"; }
        done
        pro_tg_message "⚠️ <b>VPS overloaded</b> <code>$host</code>: $CHOKE_WHY. Cache flushed and heavy services restarted." || true
        return 0
    fi
    # Stage 2: still choked on the next check
    if [[ -n "$(find "$REBOOT_LOCK" -mmin -30 2>/dev/null)" ]]; then
        pro_wd_alert choke "⚠️ <code>$host</code> still overloaded ($CHOKE_WHY). Rebooted under 30 min ago, not rebooting again."
        return 0
    fi
    if pgrep -x 'apt-get|apt|dpkg' >/dev/null 2>&1; then pro_wd_log "reboot postponed: package install running"; return 0; fi
    if ! pro_reboot_budget_ok; then
        pro_wd_log "CHOKED ($CHOKE_WHY): auto-reboot suppressed, $MAX_REBOOTS_PER_DAY per day already done today"
        pro_wd_alert choke-cap "⛔ <code>$host</code> is still overloaded ($CHOKE_WHY). Daily auto-reboot limit reached ($MAX_REBOOTS_PER_DAY per day): NOT rebooting. Please check the server."
        return 0
    fi
    pro_reboot_guard || { pro_wd_log "CHOKED ($CHOKE_WHY): reboot skipped, a backup or SSL renewal is running"; return 0; }
    pro_reboot_count_bump
    mkdir -p /var/lib/eyadtech; touch "$REBOOT_LOCK" "$REBOOT_PENDING"
    pro_wd_log "CHOKED ($CHOKE_WHY): rebooting ($(pro_reboot_today)/$MAX_REBOOTS_PER_DAY today)"
    pro_tg_message "🚨 <b>VPS Choked/Overloaded -&gt; Auto-Rebooting...</b>
<code>$host</code>: $CHOKE_WHY" || true
    eg bw >/dev/null 2>&1; sync
    reboot
}

pro_post_boot() {       # CLI: menu --post-boot (runs at every boot, speaks only after an auto-reboot)
    local i s bad
    [[ -f "$REBOOT_PENDING" ]] || return 0
    for (( i = 0; i < 18; i++ )); do
        bad=""
        for s in $(pro_services); do pro_healthy "$s" || bad+="$s "; done
        [[ -z "$bad" ]] && break
        sleep 10
    done
    for (( i = 0; i < 30; i++ )); do
        if [[ -z "$bad" ]]; then pro_tg_message "✅ <b>VPS Back Online &amp; All Services Running</b> <code>$(get_ip)</code>" && break
        else pro_tg_message "⚠️ <b>VPS back online</b> <code>$(get_ip)</code>, but still down: $bad" && break; fi
        sleep 10
    done
    rm -f "$REBOOT_PENDING"
}

# ----------------------------- DEVICE LIMITS --------------------------------
pro_limits_menu() {
    local i p n m st v gb used cur k
    local -A cap=()
    local -a rows=()
    while true; do
        ui_page "PRO TOOLS › DEVICE & DATA LIMITS"
        mapfile -t rows < <(eg list)
        cap=()
        while IFS='|' read -r p n gb used; do cap["$p:$n"]="$gb $used"; done < <(eg quota-list)
        ui_thead "#" "Username" "State"
        for i in "${!rows[@]}"; do
            IFS='|' read -r p n m st <<< "${rows[$i]}"
            (( m > 0 )) || m="no limit"
            read -r gb used <<< "${cap[$p:$n]:-0 0}"
            k="$(awk -v u="$used" 'BEGIN{printf "%.2f", u/1073741824}')/$([[ $gb -gt 0 ]] && echo "$gb" || echo -)"
            ui_trow "$((i+1))" "$n" "$(eg_state_label "$st")" "${p^^} · devices $m · data $k GB"
        done
        ui_tend
        ui_in "Number [back]" v
        [[ -z "$v" || "${v,,}" == menu || "$v" == 0 ]] && return
        [[ "$v" =~ ^[0-9]+$ ]] && (( v >= 1 && v <= ${#rows[@]} )) || { err "Invalid number."; sleep 1; continue; }
        IFS='|' read -r p n m st <<< "${rows[$((v-1))]}"
        ask_num "Devices (0 = unlimited)" "${m/no limit/0}" 0 100000 || { pause; continue; }
        if eg limit-set "$p" "$n" "$NUM"; then ok "Saved for $n."; else err "Could not save."; fi
        read -r cur _ <<< "${cap[$p:$n]:-0 0}"
        ask_num "Data GB" "$cur" 0 9999999 || { pause; continue; }
        local -a ropt=()
        confirm "Reset used data to 0?" && ropt=(--reset)
        if eg quota-set "$p" "$n" "$NUM" "${ropt[@]}"; then ok "Data cap saved."; else err "Data cap saved, account not reactivated."; fi
        sleep 1
    done
}

# ============================================================================
#  v4.0: UDPGW (source build) · VLESS Reality + XHTTP · Hysteria v1.3.5 · telemetry
# ============================================================================
UDPGW_BIN="/usr/local/bin/badvpn-udpgw"
UDPGW_UNIT="/etc/systemd/system/eyad-udpgw.service"
BADVPN_REPO="https://github.com/ambrop72/badvpn.git"

ssh_allow_forwarding() {   # UDPGW is reached through SSH local forwarding
    local f
    for f in /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf; do
        [[ -f "$f" ]] || continue
        sed -i -E 's/^([[:space:]]*)AllowTcpForwarding[[:space:]]+no\b.*/\1AllowTcpForwarding yes/I' "$f"
    done
    grep -qiE '^[[:space:]]*AllowTcpForwarding' /etc/ssh/sshd_config || sed -i '1i AllowTcpForwarding yes' /etc/ssh/sshd_config
    mkdir -p /run/sshd
    sshd -t || return 1
    systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true
}

udpgw_build() {   # skipped when the binary is already there
    [[ -x "$UDPGW_BIN" ]] && return 0
    local t rc
    DEBIAN_FRONTEND=noninteractive apt-get install -y git cmake build-essential || return 1
    t="$(mktemp -d)" || return 1
    (
        git clone --depth 1 "$BADVPN_REPO" "$t/badvpn" || exit 1
        mkdir -p "$t/badvpn/build" && cd "$t/badvpn/build" || exit 1
        # the policy flag lets CMake 4.x accept this old project; older CMake ignores it
        cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 -DCMAKE_POLICY_VERSION_MINIMUM=3.5 || exit 1
        make -j"$(nproc)" || exit 1
        install -m 755 udpgw/badvpn-udpgw "$UDPGW_BIN"
    ); rc=$?
    rm -rf "$t"
    return $rc
}

udpgw_free_ports() {   # legacy badvpn / udpgw still on 7100/7200/7300 would block eyad-udpgw
    local port pid
    for port in 7100 7200 7300; do
        for pid in $(ss -Htulpn "( sport = :$port )" 2>/dev/null | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u); do
            grep -q 'eyad-udpgw' "/proc/$pid/cgroup" 2>/dev/null && continue
            case "$(cat "/proc/$pid/comm" 2>/dev/null)" in *badvpn*|*udpgw*) kill -9 "$pid" >>"$LOG_FILE" 2>&1 ;; esac
        done
    done
    sleep 1
}

udpgw_setup() {
    udpgw_build || { err "BadVPN UDPGW build failed (see $LOG_FILE)."; return 1; }
    udpgw_free_ports
    cat > "$UDPGW_UNIT" <<UEOF
[Unit]
Description=EYAD TECH UDPGW (badvpn)
After=network.target

[Service]
User=nobody
ExecStart=$UDPGW_BIN --listen-addr 127.0.0.1:7300 --listen-addr 127.0.0.1:7200 --listen-addr 127.0.0.1:7100 --max-clients 1000 --max-connections-for-client 30
Restart=always
RestartSec=3
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
UEOF
    systemctl daemon-reload && systemctl enable eyad-udpgw && systemctl restart eyad-udpgw && sleep 1 && systemctl is-active --quiet eyad-udpgw
}

# ---------------------------- VLESS Reality + XHTTP -------------------------
# vless-ws is the single source of truth; the other two VLESS inbounds mirror it
VLESS_SYNC='if any(.inbounds[]?; .tag=="vless-ws") then
    ([.inbounds[] | select(.tag=="vless-ws") | .settings.clients[]? | {id,email}]) as $c
    | .inbounds |= map(
        if .tag=="vless-reality" then .settings.clients = ($c | map(. + {flow:"xtls-rprx-vision"}))
        elif .tag=="vless-xhttp" then .settings.clients = $c
        else . end)
  else . end'

reality_get() { sed -n "s/^$1=//p" "$REALITY_ENV" 2>/dev/null | head -1; }

reality_keys() {   # -> R_PRIV R_PUB (handles old and new "xray x25519" output)
    local out; out="$(xray x25519 2>/dev/null)" || return 1
    R_PRIV="$(awk '/^Private ?[Kk]ey/{print $NF; exit}' <<<"$out")"
    R_PUB="$(awk '/^(Public ?[Kk]ey|Password)/{print $NF; exit}' <<<"$out")"
    [[ -n "$R_PRIV" && -n "$R_PUB" ]]
}

reality_save() {   # sni private public shortid
    mkdir -p "$APP_DIR"
    ( umask 077; printf 'REALITY_SNI=%s\nREALITY_PRIVATE_KEY=%s\nREALITY_PUBLIC_KEY=%s\nREALITY_SHORT_ID=%s\n' "$1" "$2" "$3" "$4" > "$REALITY_ENV.tmp" ) \
        && mv -f "$REALITY_ENV.tmp" "$REALITY_ENV"
}

reality_ensure() {
    [[ -n "$(reality_get REALITY_PRIVATE_KEY)" && -n "$(reality_get REALITY_SHORT_ID)" ]] && return 0
    reality_keys || { echo "${M}xray x25519 failed"; return 1; }
    reality_save "$REALITY_DEFAULT_SNI" "$R_PRIV" "$R_PUB" "$(openssl rand -hex 8)"
}

xray_upgrade_inbounds() {   # idempotent: (re)creates vless-reality + vless-xhttp, keeps every user
    [[ -f "$XRAY_CONF" ]] && jq -e '.inbounds[] | select(.tag=="vless-ws")' "$XRAY_CONF" >/dev/null 2>&1 || return 0
    reality_ensure || return 1
    local before after
    before="$(jq -S . "$XRAY_CONF")"
    xray_edit --arg sni "$(reality_get REALITY_SNI)" --arg key "$(reality_get REALITY_PRIVATE_KEY)" \
        --arg sid "$(reality_get REALITY_SHORT_ID)" --argjson rp "$PORT_REALITY" --argjson xp "$PORT_XHTTP" '
        .inbounds = ([.inbounds[] | select(.tag!="vless-reality" and .tag!="vless-xhttp")] + [
          { tag:"vless-reality", listen:"127.0.0.1", port:$rp, protocol:"vless",
            settings:{clients:[], decryption:"none"},
            streamSettings:{network:"tcp", security:"reality",
              realitySettings:{dest:($sni+":443"), serverNames:[$sni], privateKey:$key, shortIds:[$sid]},
              sockopt:{acceptProxyProtocol:true}} },
          { tag:"vless-xhttp", listen:"127.0.0.1", port:$xp, protocol:"vless",
            settings:{clients:[], decryption:"none"},
            streamSettings:{network:"xhttp", xhttpSettings:{path:"/xhttp", mode:"auto"},
              sockopt:{trustedXForwardedFor:["X-Eyad-Edge"]}} }
        ])' || return 1
    xray_config_ok >/dev/null 2>&1 || xray_edit '.inbounds |= map(if .streamSettings.sockopt.trustedXForwardedFor
        then del(.streamSettings.sockopt.trustedXForwardedFor) else . end)' || return 1
    xray_edit '
        .routing.rules = ([(.routing.rules // [])[] | select(.protocol != ["bittorrent"])] +
          [{type:"field", protocol:["bittorrent"], outboundTag:"blocked"}])' || true
    xray_edit "$WS_HEARTBEAT" || return 1
    xray_config_ok >/dev/null 2>&1 || xray_edit "$WS_NO_HEARTBEAT" || return 1
    after="$(jq -S . "$XRAY_CONF")"
    [[ "$before" == "$after" ]] && return 0
    restart_xray
}

reality_up() {
    systemctl is-active --quiet haproxy 2>/dev/null && grep -q 'bk_reality' "$HAP_CFG" 2>/dev/null \
        && jq -e '.inbounds[] | select(.tag=="vless-reality")' "$XRAY_CONF" >/dev/null 2>&1
}

link_reality() {   # id name   (always the server IP: Reality cannot pass a CDN)
    echo "vless://$1@$(get_ip):443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=$(reality_get REALITY_SNI)&fp=chrome&pbk=$(reality_get REALITY_PUBLIC_KEY)&sid=$(reality_get REALITY_SHORT_ID)&type=tcp&headerType=none#$2-reality"
}
link_xhttp() {     # id name tls|none
    local h; h="$(get_host_v2)"
    if [[ "$3" == tls ]]; then
        echo "vless://$1@${h}:443?encryption=none&security=tls&sni=${h}&alpn=http%2F1.1&type=xhttp&host=${h}&path=%2Fxhttp&mode=auto#$2-xhttp"
    else
        echo "vless://$1@${h}:80?encryption=none&security=none&type=xhttp&host=${h}&path=%2Fxhttp&mode=auto#$2-xhttp80"
    fi
}

vless_links_text() {   # id name     (plain text: also used by exports and the Telegram bot)
    local tls=0; tls_up && tls=1
    if reality_up; then echo "── REALITY · 443 ──"; link_reality "$1" "$2"
    else echo "── REALITY · 443 ──"; echo "not available (needs HAProxy with SSL on 443)"; fi
    echo
    if (( tls )); then echo "── XHTTP · 443 ──"; link_xhttp "$1" "$2" tls; echo; fi
    echo "── XHTTP · 80 ──"; link_xhttp "$1" "$2" none
    echo
    if (( tls )); then echo "── WEBSOCKET · 443 ──"; make_link vless "$1" "$2" tls; echo; fi
    echo "── WEBSOCKET · 80 ──"; make_link vless "$1" "$2" none
}

reality_menu() {
    local sni cur d sid
    ui_page "VLESS › REALITY"
    reality_ensure || { err "Could not create Reality keys."; pause; return; }
    cur="$(reality_get REALITY_SNI)"
    ui_title "REALITY"; ui_kv "SNI" "$cur"; ui_kv "ShortId" "$(reality_get REALITY_SHORT_ID)"; ui_bot
    ui_copyline "PUBLIC KEY" "$(reality_get REALITY_PUBLIC_KEY)"
    echo
    ui_in "New SNI [$REALITY_DEFAULT_SNI] (0 = back)" sni
    [[ "${sni,,}" == menu || "$sni" == 0 ]] && return
    sni="$(clean_domain "${sni:-$REALITY_DEFAULT_SNI}")"
    valid_domain "$sni" || { err "Invalid domain."; pause; return; }
    for d in $(domains_all); do
        [[ "$d" == "$sni" ]] && { err "Your own domain cannot be the Reality SNI."; pause; return; }
    done
    if ! timeout 8 openssl s_client -connect "$sni:443" -servername "$sni" -tls1_3 </dev/null >/dev/null 2>&1; then
        err "$sni did not answer with TLS 1.3."; pause; return
    fi
    R_PRIV="$(reality_get REALITY_PRIVATE_KEY)"; R_PUB="$(reality_get REALITY_PUBLIC_KEY)"; sid="$(reality_get REALITY_SHORT_ID)"
    if confirm "Also generate NEW keys and shortId?"; then
        reality_keys || { err "Key generation failed."; pause; return; }
        sid="$(openssl rand -hex 8)"
    fi
    confirm "Apply? Existing Reality links stop working if SNI or keys changed." || return
    save_on_change_backup
    reality_save "$sni" "$R_PRIV" "$R_PUB" "$sid"
    if xray_upgrade_inbounds && haproxy_apply >>"$LOG_FILE" 2>&1; then ok "Reality updated: $sni"
    else err "Update failed (see $LOG_FILE)."; fi
    pause
}

# ---------------------------- Hysteria v1.3.5 -------------------------------
hy_installed() { [[ -x "$HY_BIN" && -f "$HY_CONF" && -f "$HY_UNIT" ]]; }
hy_port() { local p=""; [[ -f "$HY_CONF" ]] && p="$(jq -r '.listen // empty' "$HY_CONF" 2>/dev/null)"; p="${p##*:}"; echo "${p:-$HY_DEFAULT_PORT}"; }
hy_obfs() { jq -r '.obfs // empty' "$HY_CONF" 2>/dev/null; }

hy_cert() {   # -> HY_CERT HY_KEY
    local m; m="$(ssl_mode)"
    if domain_is_dual; then                              # V2Ray domain: its own certificate
        if [[ -s "$V2_FULLCHAIN" && -s "$V2_KEY" ]]; then HY_CERT="$V2_FULLCHAIN"; HY_KEY="$V2_KEY"; return 0; fi
        m=none                                           # not issued yet: self-signed below
    fi
    if [[ ( "$m" == letsencrypt || "$m" == zerossl ) && -s "$SSL_FULLCHAIN" && -s "$SSL_KEY" ]]; then
        HY_CERT="$SSL_FULLCHAIN"; HY_KEY="$SSL_KEY"; return 0
    fi
    HY_CERT="$HY_DIR/self.crt"; HY_KEY="$HY_DIR/self.key"
    [[ -s "$HY_CERT" && -s "$HY_KEY" ]] && return 0
    mkdir -p "$HY_DIR"
    ( umask 077; openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=www.bing.com" -keyout "$HY_KEY" -out "$HY_CERT" 2>/dev/null )
}

hy_write_conf() {   # port obfs
    hy_cert || return 1
    ( umask 077; jq -n --arg l "0.0.0.0:$1" --arg c "$HY_CERT" --arg k "$HY_KEY" --arg o "$2" \
        '{listen:$l, protocol:"udp", cert:$c, key:$k, obfs:$o}' > "$HY_CONF.tmp" ) && mv -f "$HY_CONF.tmp" "$HY_CONF"
}

hy_sync_cert() {   # after a domain / certificate change
    hy_installed || return 0
    hy_cert || return 0
    [[ "$(jq -r .cert "$HY_CONF")" == "$HY_CERT" ]] && return 0
    hy_write_conf "$(hy_port)" "$(hy_obfs)" && systemctl try-restart eyad-hysteria
}

hy_download() {
    [[ -x "$HY_BIN" ]] && elf_ok "$HY_BIN" && return 0
    case "$(uname -m)" in x86_64|amd64) ;; *) echo "Hysteria module: x86_64 only"; return 1 ;; esac
    mkdir -p "$HY_DIR"
    curl -fL --proto '=https' --retry 3 --max-time 180 "$HY_URL" -o "$HY_BIN.tmp" && verify_pin "$HY_BIN.tmp" hysteria && elf_ok "$HY_BIN.tmp" \
        && chmod 755 "$HY_BIN.tmp" && mv -f "$HY_BIN.tmp" "$HY_BIN" || { rm -f "$HY_BIN.tmp"; return 1; }
}

hy_port_ok() {   # port
    valid_port "$1" || return 1
    case "$1" in 53|1194|5300|"$UDPC_DEFAULT_PORT") return 1 ;; esac
    [[ "$1" == "$(udpc_port)" || "$1" == "$(ovpn_port udp)" ]] && return 1
    [[ "$1" == "$(hy_port)" ]] && systemctl is-active --quiet eyad-hysteria && return 0
    ! ss -Hulnp "( sport = :$1 )" 2>/dev/null | grep -q .
}

hy_apply() {   # port obfs : write config + unit, open firewall, move UDP Custom out of the way
    hy_write_conf "$1" "$2" || return 1
    cat > "$HY_UNIT" <<UEOF
[Unit]
Description=EYAD TECH Hysteria v1.3.5
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=$HY_BIN -c $HY_CONF server
WorkingDirectory=$HY_DIR
Restart=always
RestartSec=3
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
UEOF
    command -v ufw >/dev/null 2>&1 && ufw allow "$1/udp" >/dev/null 2>&1
    ovpn_udpc_refresh
    systemctl daemon-reload && systemctl enable eyad-hysteria >/dev/null 2>&1 && systemctl restart eyad-hysteria \
        && sleep 2 && systemctl is-active --quiet eyad-hysteria
}

hy_setup() {   # install / repair, keeping the current port and obfs
    local p o
    hy_download || return 1
    p="$(hy_port)"; o="$(hy_obfs)"; [[ -n "$o" ]] || o="$(openssl rand -hex 12)"
    hy_port_ok "$p" || { echo "UDP port $p is not available"; return 1; }
    rm -f "$APP_DIR/.no_hysteria"
    hy_apply "$p" "$o"
}
hy_auto() { [[ -f "$APP_DIR/.no_hysteria" ]] && return 0; hy_setup; }

hy_show() {
    local ip d sni insecure=0 p o
    hy_installed || { warn "Hysteria is not installed."; return; }
    ip="$(get_ip)"; p="$(hy_port)"; o="$(hy_obfs)"; d="$(get_domain_v2)"
    if [[ "$(jq -r .cert "$HY_CONF")" == "$HY_DIR/self.crt" ]]; then sni="www.bing.com"; insecure=1; else sni="$d"; fi
    ui_copyline "HYSTERIA v1 URI" "hysteria://${ip}:${p}?protocol=udp&peer=${sni}&insecure=${insecure}&upmbps=20&downmbps=50&obfs=xplus&obfsParam=${o}#EYAD-Hysteria1"
    echo; ui_head "CLIENT JSON"
    jq -n --arg s "$ip:$p" --arg o "$o" --arg n "$sni" --argjson i "$insecure" \
        '{server:$s, protocol:"udp", obfs:$o, server_name:$n, insecure:($i==1), up_mbps:20, down_mbps:50, socks5:{listen:"127.0.0.1:1080"}}'
}

hy_menu() {
    local c p o
    while true; do
        ui_menu_page "HYSTERIA v1.3.5"
        ui_title "STATUS"
        if systemctl is-active --quiet eyad-hysteria 2>/dev/null; then ui_check ok "$(eg hy-status 2>/dev/null || echo "running · UDP $(hy_port)")"
        elif hy_installed; then ui_check fail "installed, not running"
        else ui_check skip "not installed"; fi
        ui_bot
        ui_opts "1:Install / repair" "2:Status / log" "3:Restart" "4:Show URI / JSON" "5:Change obfs" "6:Change port" "7:Uninstall"
        ui_select c
        case "$c" in
            1) if hy_setup >>"$LOG_FILE" 2>&1; then ok "Hysteria is running."; else err "Failed (see $LOG_FILE)."; fi; pause ;;
            2) ui_page "HYSTERIA › STATUS"; systemctl status eyad-hysteria --no-pager -n 10 2>&1 | cut -c1-150 | ui_block "STATUS"; pause ;;
            3) if systemctl restart eyad-hysteria; then ok "Restarted."; else err "Restart failed."; fi; pause ;;
            4) ui_page "HYSTERIA › CLIENT"; hy_show; pause ;;
            5) hy_installed || { warn "Install first."; pause; continue; }
               ui_in "Obfs [random]" o; [[ -n "$o" ]] || o="$(openssl rand -hex 12)"
               [[ "$o" =~ ^[A-Za-z0-9._-]{8,64}$ ]] || { err "8-64: letters, numbers . _ -"; pause; continue; }
               if hy_apply "$(hy_port)" "$o"; then save_on_change_backup; ok "Changed. Old client configs stop working."; hy_show; else err "Failed."; fi; pause ;;
            6) hy_installed || { warn "Install first."; pause; continue; }
               ask_num "UDP port" "$(hy_port)" 1 65535 || { pause; continue; }; p="$NUM"
               hy_port_ok "$p" || { err "Port is reserved or busy."; pause; continue; }
               if hy_apply "$p" "$(hy_obfs)"; then save_on_change_backup; ok "Now on UDP $p."; else err "Failed."; fi; pause ;;
            7) confirm "Uninstall Hysteria?" && { systemctl disable --now eyad-hysteria >/dev/null 2>&1; rm -f "$HY_UNIT"; rm -rf "$HY_DIR"; touch "$APP_DIR/.no_hysteria"; systemctl daemon-reload; ok "Removed."; }; pause ;;
            menu) return ;;
            *) warn "Invalid option"; sleep 1 ;;
        esac
    done
}

# ---------------------------- Telemetry -------------------------------------
count_online() {   # SSH sessions + OpenVPN devices + unique Xray accounts active during the last 60 seconds
    local s x o=0
    ovpn_installed && o="$(eg online-ovpn 2>/dev/null)"
    [[ "$o" =~ ^[0-9]+$ ]] || o=0
    s="$(ps -eo args= 2>/dev/null | grep -E '^sshd(-session)?: [A-Za-z0-9_-]+(@[^ ]+)? *$' | grep -cvE ': root(@| |$)')"
    x="$(eg online-xray 2>/dev/null)"
    [[ "$x" =~ ^[0-9]+$ ]] || x=0
    echo $(( ${s:-0} + o + x ))
}

main "$@"
