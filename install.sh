#!/bin/bash
# Velkeep 面板 V6.2.28
LOCAL_VERSION="6.2.28"
if command -v timeout >/dev/null 2>&1; then systemctl() { timeout 5 systemctl "$@"; }; fi
if [ "$(id -u)" -ne 0 ]; then echo "❌ 用 root 运行：sudo -i 后重跑。"; exit 1; fi
VK_TMP=$(mktemp /usr/local/bin/.vk.XXXXXX) || { echo "❌ 建临时文件失败，旧面板未动。"; exit 1; }
trap 'rm -f "$VK_TMP"; echo "已中断，旧面板未动。"; exit 130' INT
cat << 'EOF' > "$VK_TMP" || { rm -f "$VK_TMP"; echo "❌ 写临时文件失败，旧面板未动。"; exit 1; }
#!/bin/bash 
blue='\033[38;5;39m'
green='\033[1;32m'
yellow='\033[1;33m' 
cyan='\033[1;36m'
red='\033[1;31m'
purple='\033[38;5;207m' 
plain='\033[0m'
LOCAL_VERSION="6.2.28"
if command -v timeout >/dev/null 2>&1; then systemctl() { timeout 5 systemctl "$@"; }; fi
if [ "$(id -u)" -ne 0 ]; then echo -e "${red}❌ 用 root 运行：sudo -i 后输 vk。${plain}"; exit 1; fi
if command -v apt-get >/dev/null 2>&1; then
    PKG_INSTALL="apt-get install -yqq"
    PKG_REMOVE="apt-get remove --purge -yqq"
    PKG_CLEAN_KIND="apt"
elif command -v yum >/dev/null 2>&1; then
    PKG_INSTALL="yum install -yq"
    PKG_REMOVE="yum remove -yq"
    PKG_CLEAN_KIND="yum"
else
    echo -e "${red}❌ 只支持 Ubuntu/Debian/CentOS！${plain}"; exit 1; fi
pkg_clean() {
    if [ "$PKG_CLEAN_KIND" = "apt" ]; then
        apt-get autoremove -yqq && apt-get clean
    else
        yum autoremove -yq && yum clean all; fi; }
require_deps() {
    local missing=()
    for pkg in "$@"; do
        if ! command -v "$pkg" >/dev/null 2>&1; then
            missing+=("$pkg"); fi; done
    if [ ${#missing[@]} -eq 0 ]; then return 0; fi
    echo -e "${yellow}⚙️ 装依赖: ${missing[*]}...${plain}"
    $PKG_INSTALL "${missing[@]}" >/dev/null 2>&1; }
VK_INTERRUPTED=0
vk_on_int() { VK_INTERRUPTED=1; echo -e "\n${yellow}已中断，返回上级。${plain}"; }
trap vk_on_int INT
vk_interrupted() { [ "$VK_INTERRUPTED" = "1" ]; }
vk_read() {
    local _var="$1" _prompt="${2:-}" _rc _buf="" _chunk="" _first=1
    VK_INTERRUPTED=0
    while true; do
        if [ "$_first" = "1" ] && [ -n "$_prompt" ]; then IFS= read -r -t 0.2 -p "$_prompt" _chunk; else IFS= read -r -t 0.2 _chunk; fi
        _rc=$?; _first=0
        if vk_interrupted; then VK_INTERRUPTED=0; printf -v "$_var" '%s' "$_buf$_chunk"; return 130; fi
        if [ "$_rc" -eq 0 ]; then printf -v "$_var" '%s' "$_buf$_chunk"; return 0; fi
        if [ "$_rc" -gt 128 ]; then _buf="$_buf$_chunk"; continue; fi
        printf -v "$_var" '%s' "$_buf$_chunk"; return 1; done; }
vk_read_secret() {
    local _var="$1" _prompt="${2:-}" _rc _buf="" _chunk="" _first=1
    VK_INTERRUPTED=0
    while true; do
        if [ "$_first" = "1" ]; then IFS= read -r -s -t 0.2 -p "$_prompt" _chunk; else IFS= read -r -s -t 0.2 _chunk; fi
        _rc=$?; _first=0
        if vk_interrupted; then VK_INTERRUPTED=0; echo ""; printf -v "$_var" '%s' "$_buf$_chunk"; return 130; fi
        if [ "$_rc" -eq 0 ]; then echo ""; printf -v "$_var" '%s' "$_buf$_chunk"; return 0; fi
        if [ "$_rc" -gt 128 ]; then _buf="$_buf$_chunk"; continue; fi
        echo ""; printf -v "$_var" '%s' "$_buf$_chunk"; return 1; done; }
vk_ver_cmp() {
    [[ "$1" =~ ^[0-9]+(\.[0-9]+)*$ ]] && [[ "$2" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo 2; return; }
    local -a _a _b; local _i _n _x _y
    IFS=. read -ra _a <<< "$1"; IFS=. read -ra _b <<< "$2"
    _n=${#_a[@]}; [ "${#_b[@]}" -gt "$_n" ] && _n=${#_b[@]}
    for ((_i=0; _i<_n; _i++)); do
        _x=$((10#${_a[_i]:-0})); _y=$((10#${_b[_i]:-0}))
        if [ "$_x" -lt "$_y" ]; then echo -1; return; elif [ "$_x" -gt "$_y" ]; then echo 1; return; fi; done
    echo 0; }
vk_valid_ssh_pubkey() {
    local _key="$1" _type _b64 _rest _tmp _ktmp _sz _len _embedded _rc
    case "$_key" in *$'\n'*|*$'\r'*) return 1 ;; esac
    read -r _type _b64 _rest <<< "$_key"
    case "$_type" in
        ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521|sk-ssh-ed25519@openssh.com|sk-ecdsa-sha2-nistp256@openssh.com|ssh-ed25519-cert-v01@openssh.com|ssh-rsa-cert-v01@openssh.com|ecdsa-sha2-nistp256-cert-v01@openssh.com|ecdsa-sha2-nistp384-cert-v01@openssh.com|ecdsa-sha2-nistp521-cert-v01@openssh.com) ;;
        *) return 1 ;; esac
    [[ "$_b64" =~ ^[A-Za-z0-9+/]+={0,2}$ ]] || return 1
    [ "${#_b64}" -ge 40 ] || return 1
    _tmp=$(mktemp /tmp/velkeep-key.XXXXXX) || return 1
    if ! printf '%s' "$_b64" | base64 -d > "$_tmp" 2>/dev/null; then rm -f "$_tmp"; return 1; fi
    _sz=$(stat -c %s "$_tmp" 2>/dev/null || echo 0)
    if [ "${_sz:-0}" -le $((4 + ${#_type} + 4)) ]; then rm -f "$_tmp"; return 1; fi
    _len=$(od -An -tu1 -N4 "$_tmp" 2>/dev/null | awk '{print $1*16777216+$2*65536+$3*256+$4}')
    _embedded=$(dd if="$_tmp" bs=1 skip=4 count="${#_type}" 2>/dev/null | tr -d '\000')
    rm -f "$_tmp"
    [ "$_len" = "${#_type}" ] && [ "$_embedded" = "$_type" ] || return 1
    if command -v ssh-keygen >/dev/null 2>&1; then
        _ktmp=$(mktemp /tmp/velkeep-key.XXXXXX) || return 1
        printf '%s\n' "$_key" > "$_ktmp"
        ssh-keygen -l -f "$_ktmp" >/dev/null 2>&1; _rc=$?
        rm -f "$_ktmp"
        return $_rc; fi
    return 0; }
VK_KEY_REASON=""
vk_has_usable_ssh_key() {
    VK_KEY_REASON="没找到可用公钥"
    local _files _f _d _line _key _t _found=0 _seen=""
    if [ -n "${VK_SSH_AUTHORIZED_KEYS:-}" ]; then _files="$VK_SSH_AUTHORIZED_KEYS"; else _files="$HOME/.ssh/authorized_keys /root/.ssh/authorized_keys"; fi
    for _f in $_files; do
        case " $_seen " in *" $_f "*) continue ;; esac; _seen="$_seen $_f"
        [ -f "$_f" ] && [ -s "$_f" ] || continue
        _d=$(dirname "$_f")
        if [ -n "$(find "$_d" -maxdepth 0 -perm /022 2>/dev/null)" ] || [ -n "$(find "$_f" -maxdepth 0 -perm /022 2>/dev/null)" ]; then
            VK_KEY_REASON="$_f 权限太宽（sshd 会拒），先 chmod 700 ~/.ssh 再 chmod 600 ~/.ssh/authorized_keys"
            continue; fi
        while IFS= read -r _line || [ -n "$_line" ]; do
            case "$_line" in ''|'#'*) continue ;; esac
            _key="$_line"
            for _t in ssh-ed25519 ssh-rsa ecdsa-sha2-nistp256 ecdsa-sha2-nistp384 ecdsa-sha2-nistp521 sk-ssh-ed25519@openssh.com sk-ecdsa-sha2-nistp256@openssh.com; do
                case "$_line" in
                    "$_t "*) _key="$_line"; break ;;
                    *" $_t "*) _key="$_t ${_line#* $_t }"; break ;; esac; done
            vk_valid_ssh_pubkey "$_key" && return 0
            _found=1
        done < "$_f"; done
    [ "$_found" = "1" ] && VK_KEY_REASON="authorized_keys 无可用公钥（格式/校验不过）"
    return 1; }
VK_SSHD_CONFIG="${VK_SSHD_CONFIG:-/etc/ssh/sshd_config}"
VK_SSHD_DROPIN_DIR="${VK_SSHD_DROPIN_DIR:-/etc/ssh/sshd_config.d}"
VK_SSHD_BAK=""
vk_sshd_backup() {
    local _f
    VK_SSHD_BAK=$(mktemp -d /tmp/velkeep-sshd.XXXXXX) || return 1
    cp -a "$VK_SSHD_CONFIG" "$VK_SSHD_BAK/sshd_config" 2>/dev/null || { rm -rf "$VK_SSHD_BAK"; VK_SSHD_BAK=""; return 1; }
    for _f in 00-velkeep-sec.conf 99-velkeep-sec.conf 99-velox-sec.conf; do
        [ -e "$VK_SSHD_DROPIN_DIR/$_f" ] && cp -a "$VK_SSHD_DROPIN_DIR/$_f" "$VK_SSHD_BAK/$_f" 2>/dev/null; done
    return 0; }
vk_sshd_rollback() {
    local _f
    [ -n "$VK_SSHD_BAK" ] && [ -d "$VK_SSHD_BAK" ] || return 1
    cp -a "$VK_SSHD_BAK/sshd_config" "$VK_SSHD_CONFIG" 2>/dev/null
    mkdir -p "$VK_SSHD_DROPIN_DIR" 2>/dev/null
    for _f in 00-velkeep-sec.conf 99-velkeep-sec.conf 99-velox-sec.conf; do
        if [ -e "$VK_SSHD_BAK/$_f" ]; then cp -a "$VK_SSHD_BAK/$_f" "$VK_SSHD_DROPIN_DIR/$_f" 2>/dev/null; else rm -f "$VK_SSHD_DROPIN_DIR/$_f"; fi; done
    systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
    rm -rf "$VK_SSHD_BAK"; VK_SSHD_BAK=""; }
vk_sshd_discard_backup() { [ -n "$VK_SSHD_BAK" ] && rm -rf "$VK_SSHD_BAK"; VK_SSHD_BAK=""; }
vk_sshd_apply() {
    local _mode="${1:-reload}" _rc
    if ! sshd -t -f "$VK_SSHD_CONFIG" 2>/dev/null; then
        echo -e "${red}❌ SSH 配置校验没过，已恢复，没改。${plain}"
        vk_sshd_rollback; return 1; fi
    if [ "$_mode" = "restart" ]; then
        systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null; _rc=$?
    else
        systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null; _rc=$?; fi
    if vk_interrupted; then
        VK_INTERRUPTED=0
        echo -e "${yellow}已中断，恢复 SSH 配置...${plain}"
        vk_sshd_rollback; return 1; fi
    if [ "$_rc" -ne 0 ]; then
        echo -e "${red}❌ SSH 服务${_mode}失败，已恢复。查 journalctl -u ssh。${plain}"
        vk_sshd_rollback; return 1; fi
    return 0; }
vk_sshd_effective() { sshd -T -f "$VK_SSHD_CONFIG" 2>/dev/null | awk -v k="$1" '$1==k{print $2; exit}'; }
vk_set_sshd_option() {
    local _k="$1" _v="$2"
    if grep -qiE "^#?[[:space:]]*${_k}[[:space:]]" "$VK_SSHD_CONFIG" 2>/dev/null; then
        sed -i -E "s/^#?[[:space:]]*${_k}[[:space:]].*/${_k} ${_v}/I" "$VK_SSHD_CONFIG"
    else
        printf '%s %s\n' "$_k" "$_v" >> "$VK_SSHD_CONFIG"; fi; }
vk_write_sshd_dropin() {
    mkdir -p "$VK_SSHD_DROPIN_DIR" 2>/dev/null || return 1
    printf 'PasswordAuthentication %s\nPubkeyAuthentication %s\n' "$1" "$2" > "$VK_SSHD_DROPIN_DIR/00-velkeep-sec.conf" || return 1
    chmod 600 "$VK_SSHD_DROPIN_DIR/00-velkeep-sec.conf" 2>/dev/null || return 1
    rm -f "$VK_SSHD_DROPIN_DIR/99-velkeep-sec.conf" "$VK_SSHD_DROPIN_DIR/99-velox-sec.conf"; }
vk_remove_sshd_dropins() { rm -f "$VK_SSHD_DROPIN_DIR/00-velkeep-sec.conf" "$VK_SSHD_DROPIN_DIR/99-velkeep-sec.conf" "$VK_SSHD_DROPIN_DIR/99-velox-sec.conf"; }
vk_sshd_verify() {
    local _pwd _key
    _pwd=$(vk_sshd_effective passwordauthentication); _key=$(vk_sshd_effective pubkeyauthentication)
    if [ "${_pwd,,}" = "$1" ] && [ "${_key,,}" = "$2" ]; then
        vk_sshd_discard_backup; return 0; fi
    echo -e "${red}❌ 生效值不对（密码=${_pwd:-未知} 密钥=${_key:-未知}，想要 密码=$1 密钥=$2），已恢复。可能被 drop-in 抢先。${plain}"
    vk_sshd_rollback; return 1; }
vk_port_in_use() {
    local _port="$1" _line
    if command -v ss >/dev/null 2>&1; then
        _line=$(ss -tlnp 2>/dev/null | awk -v p=":$_port" 'NR>1 && $4 ~ p"$" {print; exit}')
        if [ -n "$_line" ]; then echo "$_line"; return 0; fi
        return 1; fi
    return 2; }
check_virt_safe() {
    local feature_name="$1"
    local virt_type=$(systemd-detect-virt 2>/dev/null || echo "unknown")
    if [[ "$virt_type" == "lxc" || "$virt_type" == "openvz" ]]; then
        echo -e "\n${red}❌ $virt_type 容器架构！${plain}\n${yellow}容器不能做【$feature_name】，已拦！${plain}"; return 1; fi
    return 0; }
detect_warp() {
    DETECTED_PROXY_PORT=$(ss -nltp 2>/dev/null | grep -E 'warp-svc|warp-go' | awk '{print $4}' | grep -E '127\.0\.0\.1|::1' | awk -F':' '{print $NF}' | head -n 1)
    if [[ -z "$DETECTED_PROXY_PORT" ]] && ss -nlt 2>/dev/null | grep -qE '127\.0\.0\.1:40000\b'; then
        timeout 2 curl -s -x socks5h://127.0.0.1:40000 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | vk_warp_trace_on && DETECTED_PROXY_PORT="40000"; fi
    DETECTED_WARP_IFACE=""
    if [[ -z "$DETECTED_PROXY_PORT" ]]; then
        for iface in $VK_WARP_IFACES; do
            if ip link show "$iface" >/dev/null 2>&1; then DETECTED_WARP_IFACE="$iface"; break; fi; done; fi; }
_native_warp_on() {
    systemctl is-active --quiet vx-core.service 2>/dev/null || return 1
    [ -f /etc/vx_vne/config.json ] || return 1
    grep -q '"warp-ep"' /etc/vx_vne/config.json 2>/dev/null; }
vk_taipei_now() { TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S'; }
vk_valid_ipv4() {
    local _ip="$1" _o1 _o2 _o3 _o4 _o
    [[ "$_ip" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || return 1
    IFS=. read -r _o1 _o2 _o3 _o4 <<< "$_ip"
    for _o in "$_o1" "$_o2" "$_o3" "$_o4"; do
        [ "$((10#$_o))" -le 255 ] || return 1; done
    return 0; }
vk_warp_trace_on() { grep -qE '^warp=(on|plus)[[:space:]]*$'; }
VK_WARP_IFACES="CloudflareWARP wgcf warp wg0"
vk_find_acme_bin() {
    local _c _cron_path
    for _c in "${LE_WORKING_DIR:-}/acme.sh" "$(command -v acme.sh 2>/dev/null)" \
              "$HOME/.acme.sh/acme.sh" "/root/.acme.sh/acme.sh" \
              "/usr/local/bin/acme.sh" "/opt/acme.sh/acme.sh" "/usr/local/acme.sh/acme.sh"; do
        [ -n "$_c" ] && [ -f "$_c" ] && { echo "$_c"; return 0; }; done
    _cron_path=$(crontab -l 2>/dev/null | grep -oE '/[^[:space:]"'\'';]*/acme\.sh' | head -n 1)
    [ -n "$_cron_path" ] && [ -f "$_cron_path" ] && { echo "$_cron_path"; return 0; }
    return 1; }
VK_UNIT_DIRS="${VK_UNIT_DIRS:-/etc/systemd/system /run/systemd/system /usr/local/lib/systemd/system /usr/lib/systemd/system /lib/systemd/system}"
vk_unit_exists() {
    local _u="${1%.service}" _d
    case "$_u" in ''|*/*) return 1 ;; esac
    for _d in $VK_UNIT_DIRS; do
        if [ -e "$_d/$_u.service" ] || [ -L "$_d/$_u.service" ]; then return 0; fi
    done
    case "$_u" in
        *@*)
            _u="${_u%@*}@"
            for _d in $VK_UNIT_DIRS; do
                if [ -e "$_d/$_u.service" ] || [ -L "$_d/$_u.service" ]; then return 0; fi
            done ;;
    esac
    return 1; }
vk_enabled_services() {
    local _p="${1:-}" _d _f _n
    for _d in "$_p"/etc/systemd/system/*.wants "$_p"/etc/systemd/system/*.requires "$_p"/run/systemd/system/*.wants "$_p"/run/systemd/system/*.requires "$_p"/usr/local/lib/systemd/system/*.wants "$_p"/usr/local/lib/systemd/system/*.requires "$_p"/usr/lib/systemd/system/*.wants "$_p"/usr/lib/systemd/system/*.requires "$_p"/lib/systemd/system/*.wants "$_p"/lib/systemd/system/*.requires; do
        [ -d "$_d" ] || continue
        for _f in "$_d"/*.service; do
            if [ -e "$_f" ] || [ -L "$_f" ]; then _n="${_f##*/}"; printf '%s\n' "${_n%.service}"; fi
        done
    done | sort -u; }
core_installed() {
    local _core="$1"
    if command -v "$_core" >/dev/null 2>&1 || [ -f "/usr/local/bin/$_core" ] || [ -n "${VK_CORE_ARGV[$_core]:-}" ]; then return 0; fi
    case "$_core" in
        xray) [ -f "/usr/local/x-ui/bin/xray-linux-amd64" ] || [ -f "/usr/local/x-ui/bin/xray" ] || [ -f "/usr/local/bin/aegis-xray" ] || vk_unit_exists xray || vk_unit_exists x-ui || vk_unit_exists 3x-ui ;;
        sing-box) [ -f "/etc/s-box/sing-box" ] || vk_unit_exists sing-box || vk_unit_exists s-box || vk_unit_exists vx-core ;;
        mihomo) [ -f "/usr/local/bin/clash-meta" ] || [ -f "/usr/local/bin/mihomo" ] || vk_unit_exists mihomo || vk_unit_exists clash-meta || vk_unit_exists clash ;;
        cloudflared) [ -f "/usr/local/bin/cloudflared" ] || vk_unit_exists cloudflared || vk_unit_exists velkeep-argo || vk_unit_exists argo || vk_unit_exists vx-argo ;;
        *) return 1 ;; esac; }
vk_proc_start_epoch() {
    local _etimes
    _etimes=$(ps -o etimes= -p "$1" 2>/dev/null | tr -d ' ')
    [[ "$_etimes" =~ ^[0-9]+$ ]] || return 1
    echo $(( $(date +%s) - _etimes )); }
vk_argo_fresh_log_url() {
    local _file="$1" _start="$2" _mtime
    [ -f "$_file" ] || return 1
    [[ "$_start" =~ ^[0-9]+$ ]] || return 1
    _mtime=$(stat -c %Y "$_file" 2>/dev/null) || return 1
    [ "${_mtime:-0}" -ge $(( _start - 5 )) ] || return 1
    grep -oE '[a-zA-Z0-9.-]+\.trycloudflare\.com' "$_file" 2>/dev/null | tail -n 1; }
vk_system_tz() {
    local _tz
    _tz=$(timedatectl show -p Timezone --value 2>/dev/null)
    [ -z "$_tz" ] && _tz=$(readlink /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||')
    [ -z "$_tz" ] && [ -f /etc/timezone ] && _tz=$(cat /etc/timezone 2>/dev/null)
    [[ "$_tz" =~ ^[A-Za-z0-9_+./-]+$ ]] && echo "$_tz"; }
vk_cron_strip() {
    awk -v begin="# velkeep-$1-tz-begin" -v end="# velkeep-$1-tz-end" -v script="$2" '
        $0 == begin { skip=1; next }
        $0 == end { skip=0; next }
        skip { next }
        index($0, script) { next }
        { print }'; }
vk_sys_hm_to_taipei() {
    local _epoch
    _epoch=$(date -d "today $1:$2" +%s 2>/dev/null) || return 1
    TZ=Asia/Taipei date -d "@$_epoch" +'%H:%M' 2>/dev/null; }
vk_is_own_reboot_cron() {
    printf '%s\n' "$1" | grep -qE '^[[:space:]]*0[[:space:]]+([0-9]|1[0-9]|2[0-3])[[:space:]]+(\*[[:space:]]+\*[[:space:]]+(\*|[0-7])|([1-9]|1[0-9]|2[0-8])[[:space:]]+\*[[:space:]]+\*)[[:space:]]+(sudo[[:space:]]+)?(/sbin/|/usr/sbin/|/bin/|/usr/bin/)?(reboot|systemctl[[:space:]]+reboot|shutdown[[:space:]]+-r[[:space:]]+now)([[:space:]]+>>?[[:space:]]*/dev/null[[:space:]]+2>&1)?[[:space:]]*$'; }
vk_strip_own_reboot_cron() {
    local _line
    while IFS= read -r _line || [ -n "$_line" ]; do
        vk_is_own_reboot_cron "$_line" || printf '%s\n' "$_line"; done; }
vk_valid_hostname() {
    local _h="$1" _label
    [ -n "$_h" ] && [ "${#_h}" -le 253 ] || return 1
    case "$_h" in .*|*.|*..*|*[!A-Za-z0-9.-]*) return 1 ;; esac
    local IFS=.
    for _label in $_h; do
        [ -n "$_label" ] && [ "${#_label}" -le 63 ] || return 1
        case "$_label" in -*|*-) return 1 ;; esac; done
    unset IFS
    [[ "$_h" =~ ^[0-9]+(\.[0-9]+)*$ ]] && return 1
    return 0; }
vk_update_hosts_hostname() {
    local _old="$1" _new="$2" _hosts="${3:-/etc/hosts}" _tmp _rc
    _tmp=$(mktemp /tmp/velkeep-hosts.XXXXXX) || return 1
    awk -v old="$_old" -v new="$_new" '
        $1 == "127.0.0.1" || $1 == "127.0.1.1" {
            seen=1; out=$1
            if ($1 == "127.0.0.1") out=out" localhost"
            if (new != "localhost") out=out" "new
            for (i=2; i<=NF; i++) {
                if ($i ~ /^#/) { for (j=i; j<=NF; j++) out=out" "$j; break }
                if ($i == "localhost" || $i == new) continue
                if ($i == old && old != new) continue
                out=out" "$i; }
            print out; next; }
        { print }
        END { if (!seen) print "127.0.0.1 localhost "new }
    ' "$_hosts" > "$_tmp" 2>/dev/null; _rc=$?
    if [ "$_rc" -ne 0 ] || [ ! -s "$_tmp" ]; then rm -f "$_tmp"; return 1; fi
    cat "$_tmp" > "$_hosts" 2>/dev/null; _rc=$?
    rm -f "$_tmp"
    [ "$_rc" -eq 0 ] && awk -v n="$_new" '($1=="127.0.0.1" || $1=="127.0.1.1") {for (i=2;i<=NF;i++) if ($i==n) found=1} END {exit !found}' "$_hosts" 2>/dev/null; }
vk_persist_iptables() {
    if command -v netfilter-persistent >/dev/null 2>&1; then
        netfilter-persistent save >/dev/null 2>&1 && return 0
        return 1
    fi
    local _ok=1
    if [ -d /etc/iptables ] && command -v iptables-save >/dev/null 2>&1; then
        iptables-save > /etc/iptables/rules.v4 2>/dev/null && _ok=0
        command -v ip6tables-save >/dev/null 2>&1 && ip6tables-save > /etc/iptables/rules.v6 2>/dev/null
    fi
    if [ -f /etc/sysconfig/iptables ] && command -v iptables-save >/dev/null 2>&1; then
        iptables-save > /etc/sysconfig/iptables 2>/dev/null && _ok=0
        [ -f /etc/sysconfig/ip6tables ] && command -v ip6tables-save >/dev/null 2>&1 && ip6tables-save > /etc/sysconfig/ip6tables 2>/dev/null
    fi
    return $_ok
}
vk_remove_defender_rules() {
    local _log="${1:-/var/log/velkeep-defender.log}" _ip _fw _fail=0 _n
    [ -f "$_log" ] || return 0
    for _ip in $(sed -n 's/.*封禁攻击 IP:[[:space:]]*//p' "$_log" 2>/dev/null | awk '{print $1}' | sort -u); do
        case "$_ip" in *:*) _fw=ip6tables ;; *) _fw=iptables ;; esac
        command -v "$_fw" >/dev/null 2>&1 || continue
        _n=0
        while "$_fw" -C INPUT -s "$_ip" -j DROP 2>/dev/null && [ "$_n" -lt 20 ]; do
            "$_fw" -D INPUT -s "$_ip" -j DROP 2>/dev/null || break
            _n=$((_n + 1))
        done
        "$_fw" -C INPUT -s "$_ip" -j DROP 2>/dev/null && _fail=1
    done
    vk_persist_iptables >/dev/null 2>&1
    return $_fail
}
vk_link_backup() {
    local _src="$1" _dst="$2" _bak=""
    if [ -L "$_dst" ] && [ "$(readlink "$_dst" 2>/dev/null)" = "$_src" ]; then return 0; fi
    if [ -e "$_dst" ] || [ -L "$_dst" ]; then
        _bak="${_dst}.velkeep.bak.$(date +%Y%m%d%H%M%S)"
        [ -e "$_bak" ] && _bak="${_bak}.$$"
        mv "$_dst" "$_bak" 2>/dev/null || return 1
        echo -e "${yellow:-}⚠️ $_dst 已有文件/链接，已备份为 $_bak。${plain:-}"
    fi
    if ln -s "$_src" "$_dst" 2>/dev/null && [ "$(readlink "$_dst" 2>/dev/null)" = "$_src" ]; then
        return 0
    fi
    rm -f "$_dst"
    [ -n "$_bak" ] && mv "$_bak" "$_dst" 2>/dev/null
    return 1
}
valid_tg_token() { [[ "$1" =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]]; }
valid_tg_chatid() { [[ "$1" =~ ^-?[0-9]+$ ]]; }
write_tg_conf() {
    local token="$1" chatid="$2" conf="${3:-/etc/velkeep_tg.conf}"
    valid_tg_token "$token" && valid_tg_chatid "$chatid" || return 1
    printf 'GLOBAL_TG_TOKEN=%q\nGLOBAL_TG_CHATID=%q\n' "$token" "$chatid" > "$conf" && chmod 600 "$conf"
}
tg_format_hint() { echo -e "${red}❌ 格式不对：Token「数字:字母数字」，Chat ID 纯数字（群可负）。未写入，重输。${plain}"; }
check_core_latest() {
    local cache="/run/velkeep_core_latest.cache" now ts sb_latest xray_latest mh_latest
    now=$(date +%s); ts=0
    if [ -f "$cache" ]; then read -r ts sb_latest xray_latest mh_latest < "$cache" 2>/dev/null; fi
    if [ -z "$sb_latest" ] || [ -z "$xray_latest" ] || [ -z "$mh_latest" ] || [ "$sb_latest" = "-" ] || [ "$xray_latest" = "-" ] || [ "$mh_latest" = "-" ] || [ $((now - ${ts:-0})) -gt 1800 ]; then
        local d; d=$(mktemp -d /tmp/velkeep-core.XXXXXX) || return
        curl -fsSL --max-time 5 https://api.github.com/repos/SagerNet/sing-box/releases/latest 2>/dev/null | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d'"' -f4 > "$d/sb" &
        curl -fsSL --max-time 5 https://api.github.com/repos/XTLS/Xray-core/releases/latest 2>/dev/null | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d'"' -f4 > "$d/xray" &
        curl -fsSL --max-time 5 https://api.github.com/repos/MetaCubeX/mihomo/releases/latest 2>/dev/null | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d'"' -f4 > "$d/mh" &
        wait
        sb_latest=$(cat "$d/sb"); xray_latest=$(cat "$d/xray"); mh_latest=$(cat "$d/mh")
        rm -rf "$d"
        if [ -n "$sb_latest" ] && [ -n "$xray_latest" ] && [ -n "$mh_latest" ]; then
            local _ct; _ct=$(mktemp /run/.velkeep-core.XXXXXX 2>/dev/null) && printf '%s %s %s %s\n' "$now" "$sb_latest" "$xray_latest" "$mh_latest" > "$_ct" && mv -f "$_ct" "$cache" || rm -f "${_ct:-}"
        fi
    fi
    [ "$sb_latest" = "-" ] && sb_latest=""; [ "$xray_latest" = "-" ] && xray_latest=""; [ "$mh_latest" = "-" ] && mh_latest=""
    echo -e "${cyan}--- 🌐 核心最新版 ---${plain}"
    [ -n "$sb_latest" ] && echo -e "  🚀 Sing-box 最新：${green}${sb_latest}${plain}" || echo -e "  🚀 Sing-box 最新：${yellow}网络不可达${plain}"
    [ -n "$xray_latest" ] && echo -e "  🛸 Xray 最新：${green}${xray_latest}${plain}" || echo -e "  🛸 Xray 最新：${yellow}网络不可达${plain}"
    [ -n "$mh_latest" ] && echo -e "  ⚔️ Mihomo 最新：${green}${mh_latest}${plain}" || echo -e "  ⚔️ Mihomo 最新：${yellow}网络不可达${plain}"
}
fetch_script() {
    local url="$1"; shift
    local tmp; tmp=$(mktemp /tmp/velkeep-fetch.XXXXXX) || return 1
    if ! curl -fsSL --max-time 15 "$url" -o "$tmp"; then
        echo -e "${red}❌ 下载失败：$url，查网络重试。${plain}"; rm -f "$tmp"; return 1
    fi
    if [[ ! -s "$tmp" ]]; then
        echo -e "${red}❌ 下载为空：$url，查网络重试。${plain}"; rm -f "$tmp"; return 1
    fi
    if [ "${FETCH_SCRIPT_TIMEOUT:-0}" -gt 0 ] 2>/dev/null; then
        timeout "$FETCH_SCRIPT_TIMEOUT" bash "$tmp" "$@"
    else
        bash "$tmp" "$@"
    fi
    local rc=$?
    rm -f "$tmp"
    return $rc
}
run_unlock_test() {
    local arch bin sum cache base ver cached
    case "$(uname -m)" in
        x86_64|amd64) arch=amd64 ;;
        aarch64|arm64) arch=arm64 ;;
        *) echo -e "${red}❌ 架构 $(uname -m) 无检测程序。${plain}"; return 0 ;;
    esac
    cache="/var/cache/velkeep"; mkdir -p "$cache" 2>/dev/null
    find "$cache" -maxdepth 1 -name 'velox-unlock-*.tmp' -mmin +30 -delete 2>/dev/null
    ver="${VELOXUNLOCK_VERSION:-}"
    if [ -z "$ver" ]; then
        ver=$(curl -fsSL --max-time 10 "https://api.github.com/repos/VeloxSpace/VeloxUnlock/releases/latest" 2>/dev/null | grep -m1 '"tag_name"' | cut -d'"' -f4)
    fi
    if [ -z "$ver" ]; then
        cached=$(ls "$cache"/velox-unlock-v*-linux-"$arch" 2>/dev/null | grep -v '\.sha256$' | sort -V | tail -1)
        if [ -n "$cached" ]; then
            ver=$(basename "$cached" | sed "s/^velox-unlock-//;s/-linux-$arch$//")
            echo -e "${yellow}⚠️ 查不到最新版，用缓存 $ver。${plain}"
        else
            echo -e "${red}❌ 查不到最新版且无缓存，查网络重试。${plain}"; return 0
        fi
    fi
    bin="$cache/velox-unlock-$ver-linux-$arch"; sum="$bin.sha256"
    base="https://github.com/VeloxSpace/VeloxUnlock/releases/download/$ver"
    if [[ ! -x "$bin" || ! -s "$sum" ]]; then
        echo -e "${cyan}⬇️ 下载 $ver...${plain}"
        if ! curl -fsSL --max-time 60 "$base/velox-unlock-linux-$arch" -o "$bin.tmp" || ! curl -fsSL --max-time 30 "$base/velox-unlock-linux-$arch.sha256" -o "$sum.tmp"; then
            rm -f "$bin.tmp" "$sum.tmp"
            cached=$(ls "$cache"/velox-unlock-v*-linux-"$arch" 2>/dev/null | grep -v '\.sha256$' | sort -V | tail -1)
            if [ -n "$cached" ] && [ "$cached" != "$bin" ]; then
                ver=$(basename "$cached" | sed "s/^velox-unlock-//;s/-linux-$arch$//")
                bin="$cached"; sum="$bin.sha256"
                echo -e "${yellow}⚠️ 新版下载失败，用缓存 $ver。${plain}"
            else
                echo -e "${red}❌ 下载失败，查网络重试。${plain}"; return 0
            fi
        else
            mv "$bin.tmp" "$bin"; mv "$sum.tmp" "$sum"; chmod +x "$bin"
        fi
    fi
    if ! (cd "$cache" && sha256sum -c "$(basename "$sum")" >/dev/null 2>&1) && ! echo "$(awk '{print $1}' "$sum")"  "$bin" | sha256sum -c - >/dev/null 2>&1; then
        echo -e "${red}❌ 校验对不上，已删缓存，重进 11 号再下。${plain}"; rm -f "$bin" "$sum"; return 0
    fi
    local _old
    for _old in "$cache"/velox-unlock-*; do
        [ -e "$_old" ] || continue
        [ "$_old" = "$bin" ] || [ "$_old" = "$sum" ] || rm -f "$_old"
    done
    timeout --foreground 180 "$bin" "$@"
    local _rc=$?
    if [ "$_rc" -eq 124 ]; then
        echo -e "\n${yellow}⏱️ 检测超 3 分钟，已停。稍后重测。${plain}"
    elif [ "$_rc" -eq 130 ] || [ "$_rc" -eq 143 ]; then
        echo -e "\n${yellow}已中断检测。${plain}"
    elif [ "$_rc" -ne 0 ]; then
        echo -e "\n${red}❌ 检测异常退出（$_rc），结果不完整。${plain}"
    fi
    return 0
}
validate_backup_links() {
    local tarball="$1" members roots="" exact="" m rest c1 c2 c3 rem rem2 root
    members=$(tar -tzf "$tarball" 2>/dev/null) || return 1
    while IFS= read -r m; do
        [ -z "$m" ] && continue
        case "$m" in /*) ;; *) m="/$m" ;; esac
        case "$m" in */) ;; *) exact="${exact}
${m}" ;; esac
        rest="${m#/}"; c1="${rest%%/*}"; rem="${rest#*/}"
        [ "$rem" = "$rest" ] && continue
        c2="${rem%%/*}"; rem2="${rem#*/}"
        if [ "$rem2" = "$rem" ]; then
            case "$m" in */) ;; *) continue ;; esac
        fi
        c3="${rem2%%/*}"
        root=""
        case "$c1" in
            root|etc|opt|srv) root="/$c1/$c2" ;;
            home) [ -n "$c3" ] && [ "$rem2" != "$rem" ] && root="/home/$c2/$c3" ;;
            var) case "$c2" in www|lib) [ "$rem2" != "$rem" ] && root="/var/$c2/$c3" ;; *) root="/var/$c2" ;; esac ;;
            usr) [ "$rem2" != "$rem" ] && root="/usr/$c2/$c3" ;;
            *) root="/$c1/$c2" ;;
        esac
        [ -z "$root" ] && continue
        case "
${roots}
" in *"
${root}
"*) ;; *) roots="${roots}
${root}" ;; esac
    done <<< "$members"
    local line name target prefix resolved ok r part out
    local -a parts
    while IFS= read -r line; do
        case "$line" in l*|h*) ;; *) continue ;; esac
        if [[ "$line" == *" -> "* ]]; then
            target="${line##* -> }"; prefix="${line% -> *}"
        elif [[ "$line" == *" link to "* ]]; then
            target="${line##* link to }"; prefix="${line% link to *}"
        else
            continue
        fi
        name=$(printf '%s' "$prefix" | awk '{$1=$2=$3=$4=$5=""; sub(/^ +/,""); print}')
        case "$name" in /*) ;; *) name="/$name" ;; esac
        if [[ "$target" == /* ]]; then
            resolved="$target"
        elif [[ "$line" == h* ]]; then
            resolved="/$target"
        else
            resolved="$(dirname "$name")/$target"
        fi
        out=""; IFS='/' read -ra parts <<< "$resolved"
        for part in "${parts[@]}"; do
            case "$part" in
                ""|.) ;;
                ..) out="${out%/*}" ;;
                *) out="$out/$part" ;;
            esac
        done
        resolved="${out:-/}"
        case "$resolved" in
            /etc/passwd|/etc/shadow|/etc/gshadow|/etc/sudoers|/etc/sudoers.d/*|*/.ssh|*/.ssh/*)
                echo -e "${red}❌ 敏感路径链接: $name -> $target，拒绝解包。${plain}"; return 1 ;;
        esac
        ok=0
        while IFS= read -r r; do
            [ -z "$r" ] && continue
            case "$resolved" in "$r"|"$r"/*) ok=1; break ;; esac
        done <<< "$roots"
        if [ "$ok" -eq 0 ] && printf '%s\n' "$exact" | grep -qxF "$resolved"; then ok=1; fi
        if [ "$ok" -eq 0 ]; then
            echo -e "${red}❌ 范围外链接: $name -> $target，拒绝解包。${plain}"; return 1
        fi
    done < <(tar -tvzf "$tarball" 2>/dev/null)
    return 0
}
if [ "$1" == "restore" ]; then
    echo -e "\n${blue}=== 🧳 Velkeep 恢复 ===${plain}"; ENC_FILE=$(ls -t /root/Velkeep_Assets_Backup*.tar.gz.enc /root/Velox_Assets_Backup*.tar.gz.enc 2>/dev/null | head -n 1)
    PLAIN_FILE=$(ls -t /root/Velkeep_Assets_Backup*.tar.gz /root/Velox_Assets_Backup*.tar.gz 2>/dev/null | head -n 1)
    if [ -z "$ENC_FILE" ] && [ -z "$PLAIN_FILE" ]; then
        echo -e "${red}❌ /root 下没找到备份包！${plain}\n${yellow}先把备份包 (.tar.gz/.enc) 放 /root 再执行。${plain}"; exit 1
    fi
    USED_FILE=""; USED_ENC=0
    if [ -n "$ENC_FILE" ] && [ -n "$PLAIN_FILE" ]; then
        _enc_mt=$(stat -c %Y "$ENC_FILE" 2>/dev/null || echo 0)
        _plain_mt=$(stat -c %Y "$PLAIN_FILE" 2>/dev/null || echo 0)
        echo -e "加密包: ${cyan}$ENC_FILE${plain}（$(date -d "@$_enc_mt" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)）\n明文包: ${cyan}$PLAIN_FILE${plain}（$(date -d "@$_plain_mt" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)）"
        if [ "$_plain_mt" -gt "$_enc_mt" ]; then
            USED_FILE="$PLAIN_FILE"; USED_ENC=0
            echo -e "${yellow}⚠️ 明文包更新，用它恢复；旧加密包保留。${plain}"
        else
            USED_FILE="$ENC_FILE"; USED_ENC=1
            echo -e "${yellow}⚠️ 加密包更新，用它恢复；旧明文包保留。${plain}"
        fi
    elif [ -n "$ENC_FILE" ]; then
        USED_FILE="$ENC_FILE"; USED_ENC=1
        echo -e "加密包: ${cyan}$ENC_FILE${plain}"
    else
        USED_FILE="$PLAIN_FILE"; USED_ENC=0
        echo -e "备份包: ${cyan}$PLAIN_FILE${plain}"
    fi
    echo -e "${yellow}⚠️ 将用 $USED_FILE 覆盖本机文件！${plain}"
    read -p "👉 确认恢复？(y/n): " confirm_restore
    [[ "${confirm_restore,,}" != "y" ]] && { echo -e "${yellow}已取消，备份包保留。${plain}"; exit 0; }
    WORK_TAR=$(mktemp /root/.velkeep_restore.XXXXXX) || { echo -e "${red}❌ 建临时文件失败，备份包保留。${plain}"; exit 1; }
    chmod 600 "$WORK_TAR"
    trap 'rm -f "$WORK_TAR"' EXIT
    trap 'rm -f "$WORK_TAR"; echo -e "\n已中断，明文临时文件已删，备份包保留。"; exit 130' INT
    DECRYPTED=0
    if [ "$USED_ENC" -eq 1 ]; then
        echo -e "${cyan}🔐 加密包，解密中...${plain}"
        read -s -p "👉 加密密码: " decrypt_pwd; echo ""
        if ! VK_RESTORE_PWD="$decrypt_pwd" openssl enc -d -aes-256-cbc -pbkdf2 -pass env:VK_RESTORE_PWD -in "$USED_FILE" -out "$WORK_TAR" 2>/dev/null; then
            unset decrypt_pwd
            echo -e "${red}❌ 密码错或包损坏，解密失败。加密包保留。${plain}"; exit 1
        fi
        unset decrypt_pwd
        DECRYPTED=1
        echo -e "${green}✅ 解密成功${plain}"
    else
        if ! cp -a "$USED_FILE" "$WORK_TAR"; then
            echo -e "${red}❌ 复制失败，原包保留。${plain}"; exit 1
        fi
        chmod 600 "$WORK_TAR"
    fi
    echo -e "${cyan}⏳ 校验备份包...${plain}"
    if ! tar -tzf "$WORK_TAR" >/dev/null 2>&1; then
        echo -e "${red}❌ 校验失败，包可能损坏。原包保留。${plain}"; exit 1
    fi
    if tar -tzf "$WORK_TAR" | grep -qE '(^|/)\.\.(/|$)'; then
        echo -e "${red}❌ 有 ../ 穿越路径，拒绝解包，原包保留。${plain}"; exit 1
    fi
    if ! validate_backup_links "$WORK_TAR"; then
        exit 1
    fi
    if tar -tzf "$WORK_TAR" 2>/dev/null | grep -qx '/root/.velkeep_filelist.txt'; then
        MANIFEST_TMP=$(mktemp /tmp/velkeep-filelist.XXXXXX)
        tar -xOzf "$WORK_TAR" /root/.velkeep_filelist.txt > "$MANIFEST_TMP" 2>/dev/null
        MANIFEST_BAD=0
        while IFS=$'\t' read -r want_hash fpath; do
            [ -z "$fpath" ] && continue
            got_hash=$(tar -xOzf "$WORK_TAR" "$fpath" 2>/dev/null | sha256sum | cut -d' ' -f1)
            if [ "$got_hash" != "$want_hash" ]; then echo -e "${red}❌ 清单校验不过: $fpath${plain}"; MANIFEST_BAD=1; break; fi
        done < "$MANIFEST_TMP"
        rm -f "$MANIFEST_TMP"
        if [ "$MANIFEST_BAD" -eq 1 ]; then
            echo -e "${red}❌ 清单校验失败，拒绝覆盖。原包保留。${plain}"; exit 1
        fi
        echo -e "${green}✅ 清单校验通过${plain}"
    else
        echo -e "${yellow}旧包无清单，跳过。${plain}"
    fi
    RESTORED_UNITS=$(tar -tzf "$WORK_TAR" 2>/dev/null | grep -E '^/etc/systemd/system/[^/]+\.service$' | sed 's|.*/||' | grep -v '@' | sort -u)
    RESTORED_SSHD=0
    tar -tzf "$WORK_TAR" 2>/dev/null | grep -qE '^/etc/ssh/sshd_config(\.d/.*)?$' && RESTORED_SSHD=1
    RUNNING_SVCS=""
    for svc in sing-box xray mihomo cloudflared nginx velkeep-defender tg_boot_alert fail2ban vnstat; do
        systemctl is-active --quiet "$svc" 2>/dev/null && RUNNING_SVCS="$RUNNING_SVCS $svc"
    done
    echo -e "${green}✅ 校验通过，解包覆盖...${plain}"
    if ! tar -xzpPf "$WORK_TAR" -C / >/dev/null 2>&1; then
        echo -e "${red}❌ 解包失败，原包保留。查后重试。${plain}"; exit 1
    fi
    echo -e "${green}✅ 文件覆盖完成${plain}"; _restore_fail=""
    if [ -f "/root/crontab_backup.txt" ]; then
        if crontab /root/crontab_backup.txt 2>/dev/null; then
            echo -e "✅ [定时任务] 已恢复"
        else
            echo -e "${red}❌ 定时任务恢复失败。${plain}"; _restore_fail="$_restore_fail 定时任务"
        fi
    fi
    rm -f /root/.velkeep_filelist.txt
    if systemctl daemon-reload 2>/dev/null; then
        echo -e "✅ systemd 已 daemon-reload"
    else
        echo -e "${red}❌ systemctl daemon-reload 失败。${plain}"; _restore_fail="$_restore_fail daemon-reload"
    fi
    for unit in $RESTORED_UNITS; do
        if [ -f "/etc/systemd/system/$unit" ]; then
            if systemctl enable "$unit" >/dev/null 2>&1; then
                echo -e "✅ 已 enable $unit"
            else
                echo -e "${yellow}⚠️ $unit enable 失败，自己查。${plain}"; _restore_fail="$_restore_fail enable:$unit"
            fi
        fi
    done
    if [ -n "$RUNNING_SVCS" ]; then
        for svc in $RUNNING_SVCS; do
            if systemctl restart "$svc" 2>/dev/null && systemctl is-active --quiet "$svc" 2>/dev/null; then
                echo -e "✅ 已重启 $svc，在跑"
            else
                echo -e "${yellow}⚠️ $svc 重启后未确认在跑，查 systemctl status $svc${plain}"; _restore_fail="$_restore_fail 重启:$svc"
            fi
        done
    else
        echo -e "${yellow}恢复前无运行服务，不重启（已 enable，重启机器自启）。${plain}"
    fi
    if [ "$RESTORED_SSHD" -eq 1 ]; then
        if ! sshd -t -f "$VK_SSHD_CONFIG" 2>/dev/null; then
            echo -e "${red}❌ SSH 配置校验不过，没 reload。勿关当前窗口，修好 /etc/ssh/sshd_config 再 systemctl reload ssh。${plain}"; _restore_fail="$_restore_fail SSH配置校验"
        elif systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null; then
            echo -e "✅ SSH 已 reload（新开窗口测通再关旧窗）"
        else
            echo -e "${red}❌ SSH reload 失败，未生效，查 systemctl status ssh。${plain}"; _restore_fail="$_restore_fail SSH-reload"
        fi
    fi
    if [ -n "$_restore_fail" ]; then
        echo -e "\n${yellow}⚠️ 文件已覆盖，未验:$_restore_fail 。备份包 $USED_FILE 保留，修好重跑 vk restore。${plain}"; exit 1
    fi
    rm -f "$USED_FILE" /root/crontab_backup.txt /root/.velkeep_filelist.txt
    trap - EXIT INT
    rm -f "$WORK_TAR"
    echo -e "\n${green}🎉 恢复成功，已删备份包 $USED_FILE。${plain}\n${purple}节点/证书/安全设置已恢复！${plain}\n"; exit 0
fi
declare -A VK_CORE_ARGV=() VK_CORE_UNIT=()
VK_ARGV_ARR=()
core_alias_match() {
    case "$1" in
        sing-box) [ "$2" = "sing-box" ] ;;
        xray) case "$2" in xray|aegis-xray|xray-linux-amd64|xray-linux-arm64|xray-linux-386) return 0 ;; *) return 1 ;; esac ;;
        mihomo) case "$2" in mihomo|clash-meta) return 0 ;; *) return 1 ;; esac ;;
        cloudflared) [ "$2" = "cloudflared" ] ;;
        *) return 1 ;;
    esac
}
get_core_pids() {
    local _name="$1" _d _pid _argv0 _base _exe
    for _d in /proc/[0-9]*; do
        _pid="${_d#/proc/}"
        [ "$_pid" = "$$" ] && continue
        [ -r "$_d/cmdline" ] || continue
        IFS= read -r -d '' _argv0 < "$_d/cmdline" 2>/dev/null || continue
        [ -n "$_argv0" ] || continue
        _base="${_argv0##*/}"
        if core_alias_match "$_name" "$_base"; then echo "$_pid"; continue; fi
        _exe=$(readlink "$_d/exe" 2>/dev/null); _base="${_exe##*/}"; _base="${_base% (deleted)}"
        if [ -n "$_exe" ] && core_alias_match "$_name" "$_base"; then echo "$_pid"; fi
    done
}
get_core_pid() { get_core_pids "$1" | head -n 1; }
find_unit_by_pid() {
    local _pid="$1" _unit
    [ -n "$_pid" ] || return 0
    _unit=$(cat "/proc/$_pid/cgroup" 2>/dev/null | grep -oE 'system\.slice/[^/]+\.service' | head -n1 | sed 's|system.slice/||')
    [ -z "$_unit" ] && _unit=$(systemctl status "$_pid" 2>/dev/null | head -n1 | grep -oE '[a-zA-Z0-9@_.-]+\.service' | head -n1)
    [[ "$_unit" =~ ^[a-zA-Z0-9@_.-]+\.service$ ]] || return 0
    if echo "$_unit" | grep -qiE 'cron|systemd|init|session|user@|docker|containerd'; then return 0; fi
    echo "${_unit%.service}"
}
collect_related_units() {
    case "$1" in
        sing-box) echo "vx-core sing-box s-box singbox" ;;
        xray) echo "xray x-ui 3x-ui" ;;
        mihomo) echo "mihomo clash-meta clash" ;;
        cloudflared) echo "cloudflared vx-argo velkeep-argo argo" ;;
    esac
}
core_unit_exists() { vk_unit_exists "$1"; }
core_capture() {
    local _name="$1" _pid="$2" _unit
    [ -n "$_pid" ] && [ -r "/proc/$_pid/cmdline" ] || return 0
    VK_CORE_ARGV["$_name"]=$(base64 -w0 "/proc/$_pid/cmdline" 2>/dev/null)
    _unit=$(find_unit_by_pid "$_pid")
    [ -n "$_unit" ] && VK_CORE_UNIT["$_name"]="$_unit"
    return 0
}
core_decode_argv() {
    local _name="$1" _base
    VK_ARGV_ARR=()
    [ -n "${VK_CORE_ARGV[$_name]:-}" ] || return 1
    local _arg
    while IFS= read -r -d '' _arg; do VK_ARGV_ARR+=("$_arg"); done < <(printf '%s' "${VK_CORE_ARGV[$_name]}" | base64 -d 2>/dev/null)
    while [ "${#VK_ARGV_ARR[@]}" -gt 0 ] && [ -z "${VK_ARGV_ARR[${#VK_ARGV_ARR[@]}-1]}" ]; do unset "VK_ARGV_ARR[${#VK_ARGV_ARR[@]}-1]"; done
    [ "${#VK_ARGV_ARR[@]}" -gt 0 ] || return 1
    _base="${VK_ARGV_ARR[0]##*/}"
    core_alias_match "$_name" "$_base" || return 1
    if [[ "${VK_ARGV_ARR[0]}" == */* ]]; then [ -x "${VK_ARGV_ARR[0]}" ] || return 1
    else command -v "${VK_ARGV_ARR[0]}" >/dev/null 2>&1 || return 1; fi
    return 0
}
send_tg_core() {
    local _action="$1" _core="$2"
    [ -f /etc/velkeep_tg.conf ] || return 0
    source /etc/velkeep_tg.conf 2>/dev/null
    [ -n "$GLOBAL_TG_TOKEN" ] && [ -n "$GLOBAL_TG_CHATID" ] || return 0
    local _msg="🔧 <b>[Velkeep 核心通知]</b>
主机: <code>$(hostname)</code>
操作: <b>${_action}</b>
核心: <code>${_core}</code>
台北时间: $(vk_taipei_now)"
    local _if
    _if=$(ip -4 route ls 2>/dev/null | grep default | grep -v tun | grep -v warp | grep -v wg | awk '{print $5}' | head -n 1)
    if [ -n "$_if" ]; then
        curl --interface "$_if" -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$_msg" >/dev/null 2>&1 &
    else
        curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$_msg" >/dev/null 2>&1 &
    fi
}
core_confirm_collateral() {
    local _name="$1"; shift
    local _u _warn=""
    for _u in "$@"; do
        case "$_u" in
            vx-core) _warn="${_warn} vx-core(vx整套节点)" ;;
            x-ui|3x-ui) _warn="${_warn} ${_u}(面板+节点)" ;;
            s-box) _warn="${_warn} s-box(整套节点)" ;;
        esac
    done
    [ -z "$_warn" ] && return 0
    echo -e "${yellow}⚠️ 会连带停/重启:${_warn}，节点都会断一下。${plain}"
    local _conf
    vk_read _conf "👉 确认连带操作？(y/n): " || return 130
    [[ "${_conf,,}" == "y" ]] || { echo -e "${yellow}已取消，没动。${plain}"; return 1; }
    return 0
}
core_stop_target() {
    local _name="$1" _pid="$2" _unit="$3" _rc=0
    if [ -n "$_unit" ]; then
        systemctl stop "$_unit" 2>/dev/null || _rc=1
        sleep 1
    fi
    if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
        kill -TERM "$_pid" 2>/dev/null
        sleep 1
        if kill -0 "$_pid" 2>/dev/null; then kill -KILL "$_pid" 2>/dev/null; sleep 0.5; fi
    fi
    return $_rc
}
core_wait_pid() {
    local _name="$1" _i
    for ((_i=0; _i<10; _i++)); do
        [ -n "$(get_core_pid "$_name")" ] && return 0
        vk_interrupted && return 130
        sleep 0.5
    done
    [ -n "$(get_core_pid "$_name")" ]
}
do_stop() {
    local _name="$1" _pid _unit="" _targets="" _u _count _rc
    _pid=$(get_core_pid "$_name")
    _count=$(get_core_pids "$_name" | wc -l)
    if [ -n "$_pid" ]; then
        core_capture "$_name" "$_pid"
        _unit=$(find_unit_by_pid "$_pid")
        [ -n "$_unit" ] && _targets="$_unit"
        [ "${_count:-0}" -gt 1 ] && echo -e "${yellow}⚠️ ${_count} 个 ${_name} 进程，只停 PID ${_pid}${_unit:+（服务 ${_unit}）}，其余不动。${plain}"
    else
        for _u in $(collect_related_units "$_name"); do
            systemctl is-active --quiet "$_u" 2>/dev/null && _targets="$_targets $_u"
        done
        _targets=$(echo $_targets)
        if [ -z "$_targets" ]; then echo -e "${yellow}[${_name}] 没在跑，无需停。${plain}"; return 0; fi
    fi
    core_confirm_collateral "$_name" $_targets; _rc=$?
    [ "$_rc" -ne 0 ] && return $_rc
    echo -e "${cyan}>>> 停止 [${_name}] ...${plain}"
    if [ -n "$_pid" ]; then
        core_stop_target "$_name" "$_pid" "$_unit"
    else
        for _u in $_targets; do systemctl stop "$_u" 2>/dev/null; done
        sleep 1
    fi
    if vk_interrupted; then
        VK_INTERRUPTED=0
        if [ -n "$(get_core_pid "$_name")" ]; then echo -e "${yellow}已中断，[${_name}] 还在跑。${plain}"; else echo -e "${yellow}已中断，[${_name}] 已停。${plain}"; fi
        return 130
    fi
    if [ -n "$(get_core_pid "$_name")" ]; then
        echo -e "${red}❌ 停止失败，${_name} 仍在跑（可能被自动拉起）。${plain}"; return 1
    fi
    echo -e "${green}✅ [${_name}] 已停止${plain}"; send_tg_core "停止" "$_name"; return 0
}
do_restart() {
    local _name="$1" _pid _unit="" _was_running=0 _rc _u _candidates="" _conf
    _pid=$(get_core_pid "$_name")
    if [ -n "$_pid" ]; then
        _was_running=1
        [ "$(get_core_pids "$_name" | wc -l)" -gt 1 ] && echo -e "${yellow}⚠️ 多个 ${_name} 进程，只重启 PID ${_pid}，其余不动。${plain}"
        core_capture "$_name" "$_pid"
        _unit=$(find_unit_by_pid "$_pid")
    elif [ -n "${VK_CORE_UNIT[$_name]:-}" ] && core_unit_exists "${VK_CORE_UNIT[$_name]}"; then
        _unit="${VK_CORE_UNIT[$_name]}"
    fi
    if [ "$_was_running" -eq 0 ] && [ -z "$_unit" ] && ! core_decode_argv "$_name"; then
        for _u in $(collect_related_units "$_name"); do
            core_unit_exists "$_u" && _candidates="$_candidates $_u"
        done
        _candidates=$(echo $_candidates)
        case " $_candidates " in
            *" "*" "*) ;;
        esac
        if [ "$(echo $_candidates | wc -w)" -eq 1 ]; then
            _unit="$_candidates"
            echo -e "${yellow}⚠️ [${_name}] 没在跑，将启动服务 ${_unit}。${plain}"
            vk_read _conf "👉 确认启动 ${_unit}？(y/n): " || return 130
            [[ "${_conf,,}" == "y" ]] || { echo -e "${yellow}已取消，没动。${plain}"; return 1; }
        elif [ -n "$_candidates" ]; then
            echo -e "${red}❌ [${_name}] 没在跑，候选服务多个（${_candidates}），不盲起。用原面板/服务启动。${plain}"; return 1
        fi
    fi
    core_confirm_collateral "$_name" $_unit; _rc=$?
    [ "$_rc" -ne 0 ] && return $_rc
    echo -e "${cyan}>>> 重启 [${_name}] ...${plain}"
    if [ "$_was_running" -eq 1 ]; then
        core_stop_target "$_name" "$_pid" "$_unit"
        if vk_interrupted; then
            VK_INTERRUPTED=0
            echo -e "${yellow}已中断，试拉回原服务...${plain}"
            if [ -n "$_unit" ]; then systemctl start "$_unit" 2>/dev/null; elif core_decode_argv "$_name"; then nohup "${VK_ARGV_ARR[@]}" >/dev/null 2>&1 & fi
            sleep 1
            if [ -n "$(get_core_pid "$_name")" ]; then echo -e "${yellow}[${_name}] 已恢复运行。${plain}"; else echo -e "${red}❌ [${_name}] 没拉回来，查服务状态。${plain}"; fi
            return 130
        fi
        if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
            echo -e "${red}❌ 原进程 ${_pid} 没停掉，重启中止。${plain}"; return 1
        fi
    fi
    if [ -n "$_unit" ]; then
        if systemctl restart "$_unit" 2>/dev/null || systemctl start "$_unit" 2>/dev/null; then
            core_wait_pid "$_name"; _rc=$?
            if [ "$_rc" -eq 0 ]; then
                echo -e "${green}✅ [${_name}] 重启成功（服务 ${_unit}）${plain}"; send_tg_core "重启" "$_name"; return 0
            fi
            [ "$_rc" -eq 130 ] && VK_INTERRUPTED=0
            echo -e "${red}❌ 服务 ${_unit} 已启动，但 ${_name} 没起来。查 journalctl -u ${_unit}。${plain}"; return 1
        fi
        echo -e "${red}❌ 服务 ${_unit} 启动失败，未换方式拉。查 journalctl -u ${_unit}。${plain}"; return 1
    fi
    if core_decode_argv "$_name"; then
        if [ "$_was_running" -eq 0 ]; then
            echo -e "${yellow}⚠️ [${_name}] 没在跑，将用原程序 ${VK_ARGV_ARR[0]} 启动。${plain}"
            vk_read _conf "👉 确认启动？(y/n): " || return 130
            [[ "${_conf,,}" == "y" ]] || { echo -e "${yellow}已取消，没动。${plain}"; return 1; }
        fi
        if [ "$_name" = "cloudflared" ]; then
            rm -f /run/velkeep-argo.log
            (umask 077; : > /run/velkeep-argo.log) 2>/dev/null
            nohup "${VK_ARGV_ARR[@]}" > /run/velkeep-argo.log 2>&1 &
        else
            nohup "${VK_ARGV_ARR[@]}" >/dev/null 2>&1 &
        fi
        core_wait_pid "$_name"; _rc=$?
        if [ "$_rc" -eq 0 ]; then
            echo -e "${green}✅ [${_name}] 已用原程序启动${plain}"; send_tg_core "重启" "$_name"; return 0
        fi
        [ "$_rc" -eq 130 ] && VK_INTERRUPTED=0
        echo -e "${red}❌ [${_name}] 原程序没站住，查其日志/配置。${plain}"; return 1
    fi
    if [ "$_name" = "sing-box" ] && [ -x /usr/local/bin/sing-box ]; then
        local _conf_file
        for _conf_file in /etc/vx_vne/config.json /etc/sing-box/config.json /usr/local/etc/sing-box/config.json; do
            if [ -f "$_conf_file" ]; then
                echo -e "${yellow}⚠️ 无原服务/命令，测到配置 ${_conf_file}。${plain}"
                vk_read _conf "👉 用 sing-box + 此配置启动？(y/n): " || return 130
                [[ "${_conf,,}" == "y" ]] || { echo -e "${yellow}已取消，没动。${plain}"; return 1; }
                nohup /usr/local/bin/sing-box run -c "$_conf_file" >/dev/null 2>&1 &
                core_wait_pid sing-box; _rc=$?
                if [ "$_rc" -eq 0 ]; then
                    echo -e "${green}✅ Sing-box 已用 ${_conf_file} 拉起${plain}"; send_tg_core "重启" "sing-box"; return 0
                fi
                [ "$_rc" -eq 130 ] && VK_INTERRUPTED=0
                echo -e "${red}❌ Sing-box 没起来，查配置 ${_conf_file}。${plain}"; return 1
            fi
        done
    fi
    echo -e "${red}❌ 重启失败：不知 [${_name}] 原启动方式，不盲执行。用原面板/服务启动。${plain}"; return 1
}
STATUS_DIR=$(mktemp -d /tmp/velkeep-status.XXXXXX) || { echo -e "${red}❌ 建状态目录失败。${plain}"; exit 1; }
chmod 700 "$STATUS_DIR" 2>/dev/null
rm -f /tmp/.velkeep_sing-box_cmd.cache /tmp/.velkeep_xray_cmd.cache /tmp/.velkeep_mihomo_cmd.cache /tmp/.velkeep_cloudflared_cmd.cache 2>/dev/null
VK_REFRESH_PID=""
cleanup_velkeep_status() {
    if [ -n "${VK_REFRESH_PID:-}" ]; then
        kill "$VK_REFRESH_PID" 2>/dev/null
        wait "$VK_REFRESH_PID" 2>/dev/null
        VK_REFRESH_PID=""
    fi
    case "$STATUS_DIR" in /tmp/velkeep-status.*) rm -rf "$STATUS_DIR" 2>/dev/null ;; esac
}
trap cleanup_velkeep_status EXIT
vk_refresh_core_state() {
    local _c _state="not_installed" _ts=0 _now
    for _c in sing-box xray mihomo cloudflared; do
        if [ -n "$(get_core_pid "$_c")" ]; then echo "running"; return 0; fi
    done
    _now=$(date +%s)
    [ -f "$STATUS_DIR/core-installed.ts" ] && _ts=$(cat "$STATUS_DIR/core-installed.ts" 2>/dev/null || echo 0)
    [[ "$_ts" =~ ^[0-9]+$ ]] || _ts=0
    if [ -f "$STATUS_DIR/core-installed.stat" ] && [ $((_now - _ts)) -ge 0 ] && [ $((_now - _ts)) -le 60 ]; then
        _state=$(cat "$STATUS_DIR/core-installed.stat" 2>/dev/null)
        case "$_state" in stopped|not_installed) echo "$_state"; return 0 ;; esac
    fi
    _state="not_installed"
    for _c in sing-box xray mihomo cloudflared; do
        core_installed "$_c" && _state="stopped"
    done
    printf '%s\n' "$_state" > "$STATUS_DIR/core-installed.stat.tmp.$$" && mv "$STATUS_DIR/core-installed.stat.tmp.$$" "$STATUS_DIR/core-installed.stat"
    printf '%s\n' "$_now" > "$STATUS_DIR/core-installed.ts.tmp.$$" && mv "$STATUS_DIR/core-installed.ts.tmp.$$" "$STATUS_DIR/core-installed.ts"
    echo "$_state"; }
refresh_status_async() {
    local lock="$STATUS_DIR/refresh.lock"
    if [ -n "${VK_REFRESH_PID:-}" ] && ! kill -0 "$VK_REFRESH_PID" 2>/dev/null; then
        wait "$VK_REFRESH_PID" 2>/dev/null; VK_REFRESH_PID=""
    fi
    if [ -d "$lock" ]; then
        local lock_ts
        lock_ts=$(stat -c %Y "$lock" 2>/dev/null || echo 0)
        if [ $(($(date +%s) - lock_ts)) -gt 15 ]; then
            rm -rf "$lock" 2>/dev/null
        fi
    fi
    if mkdir "$lock" 2>/dev/null; then
        (
            vk_refresh_core_state > "$STATUS_DIR/sb.stat"
                if sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -q bbr; then
                sys_rmem=$(sysctl -n net.core.rmem_max 2>/dev/null | tr -d '\r')
                if [[ "$sys_rmem" == "67108864" ]]; then
                    echo "bbr_64m" > "$STATUS_DIR/bbr.stat"
                elif [[ "$sys_rmem" == "33554432" ]]; then
                    echo "bbr_32m" > "$STATUS_DIR/bbr.stat"
                elif [[ "$sys_rmem" == "16777216" ]]; then
                    echo "bbr_16m" > "$STATUS_DIR/bbr.stat"
                elif [[ "$sys_rmem" == "8388608" ]]; then
                    echo "bbr_8m" > "$STATUS_DIR/bbr.stat"
                else
                    echo "bbr_native" > "$STATUS_DIR/bbr.stat"
                fi
            else
                echo "off" > "$STATUS_DIR/bbr.stat"
            fi
            if systemctl is-active --quiet velkeep-defender 2>/dev/null || systemctl is-active --quiet fail2ban 2>/dev/null; then
                echo "running" > "$STATUS_DIR/f2b.stat"
            elif [ -f "/etc/systemd/system/velkeep-defender.service" ] || command -v fail2ban-client &>/dev/null; then
                echo "stopped" > "$STATUS_DIR/f2b.stat"
            else
                echo "not_installed" > "$STATUS_DIR/f2b.stat"
            fi
            if [ -f "/usr/local/bin/ssh_tg_alert.sh" ]; then
                echo "deployed" > "$STATUS_DIR/tg.stat"
            else
                echo "not_set" > "$STATUS_DIR/tg.stat"
            fi
            if [ -f "/usr/local/bin/velkeep_traffic_alert.sh" ]; then
                echo "deployed" > "$STATUS_DIR/traffic.stat"
            else
                echo "not_set" > "$STATUS_DIR/traffic.stat"
            fi
            local vts=0 vnow=$(date +%s)
            [ -f "$STATUS_DIR/version.ts" ] && vts=$(cat "$STATUS_DIR/version.ts" 2>/dev/null || echo 0)
            if [ ! -f "$STATUS_DIR/version.stat" ] || [ $((vnow - ${vts:-0})) -gt 3600 ]; then
                local remote=$(curl -fsL -m 5 "https://raw.githubusercontent.com/VeloxSpace/velkeep/main/install.sh" 2>/dev/null | grep -m 1 "LOCAL_VERSION=" | cut -d '"' -f2)
                remote=$(echo "$remote" | tr -d '\n' | tr -d '\r')
                [[ "$remote" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || remote="unknown"
                echo "$remote" > "$STATUS_DIR/version.stat"
                if [ "$remote" = "unknown" ]; then echo 0 > "$STATUS_DIR/version.ts"; else date +%s > "$STATUS_DIR/version.ts"; fi
            fi
            wts=0; [ -f "$STATUS_DIR/warn.ts" ] && wts=$(cat "$STATUS_DIR/warn.ts" 2>/dev/null || echo 0)
            if [ ! -f "$STATUS_DIR/warn.stat" ] || [ $(($(date +%s) - ${wts:-0})) -gt 600 ]; then
                warn_msg=""
                _cer_seen=""; _cer_min=""; _cer_bad=0
                for cer in /root/.acme.sh/*/*.cer "$HOME"/.acme.sh/*/*.cer; do
                    [ -f "$cer" ] || continue
                    case " $_cer_seen " in *" $cer "*) continue ;; esac
                    _cer_seen="$_cer_seen $cer"
                    end=$(openssl x509 -in "$cer" -noout -enddate 2>/dev/null | cut -d= -f2)
                    [ -n "$end" ] || continue
                    end_ts=$(date -d "$end" +%s 2>/dev/null) || continue
                    [ -n "$end_ts" ] || continue
                    days=$(( (end_ts - $(date +%s)) / 86400 ))
                    if [ "$days" -lt 10 ]; then
                        _cer_bad=$((_cer_bad + 1))
                        if [ -z "$_cer_min" ] || [ "$days" -lt "$_cer_min" ]; then _cer_min="$days"; fi
                    fi
                done
                if [ "$_cer_bad" -gt 0 ]; then
                    if [ "$_cer_min" -lt 0 ]; then warn_msg="$warn_msg ⚠️证书过期$(( -_cer_min ))天(${_cer_bad}张,21号查)"
                    else warn_msg="$warn_msg ⚠️证书剩${_cer_min}天(${_cer_bad}张,21号查)"; fi
                fi
                if [ -f /usr/local/bin/velkeep_traffic_alert.sh ]; then
                    lim=$(grep -oE '^LIMIT_GB="?[0-9]+' /usr/local/bin/velkeep_traffic_alert.sh 2>/dev/null | grep -oE '[0-9]+$')
                    iface=$(grep -oE '^IFACE="[^"]+' /usr/local/bin/velkeep_traffic_alert.sh 2>/dev/null | cut -d'"' -f2)
                    mode=$(grep -oE '^MODE_NAME="[^"]+' /usr/local/bin/velkeep_traffic_alert.sh 2>/dev/null | cut -d'"' -f2)
                    if [ -n "$lim" ] && [ -n "$iface" ] && command -v vnstat >/dev/null 2>&1; then
                        used=$(vnstat -i "$iface" --oneline b 2>/dev/null | awk -F';' -v mode="$mode" '{if($1=="1"){b=(mode=="出站上传(TX)")?$10:$11}else{b=(mode=="出站上传(TX)")?$11:$12}; printf "%.1f", b/1073741824}')
                        pct=$(awk -v u="$used" -v l="$lim" 'BEGIN{ if(l>0) printf "%d", u*100/l; else print 0 }')
                        [ "${pct:-0}" -ge 80 ] && warn_msg="$warn_msg ⚠️流量已用${pct}%(${used}/${lim}GiB)"
                    fi
                fi
                echo "$warn_msg" > "$STATUS_DIR/warn.stat"; date +%s > "$STATUS_DIR/warn.ts"
            fi
            date +%s > "$STATUS_DIR/timestamp"
            rmdir "$lock" 2>/dev/null
        ) &
        VK_REFRESH_PID=$!
    fi
}
get_status() {
    local key="$1"
    local file="$STATUS_DIR/${key}.stat"
    local ts_file="$STATUS_DIR/timestamp"
    local now=$(date +%s)
    local ts=0
    [ -f "$ts_file" ] && ts=$(cat "$ts_file" 2>/dev/null || echo 0)
    if [ ! -f "$file" ] || [ $((now - ts)) -gt 3 ]; then
        refresh_status_async
    fi
    if [ -f "$file" ]; then
        cat "$file" 2>/dev/null
    else
        echo "unknown"
    fi
}
while true; do
    sb_raw=$(get_status sb)
    case "$sb_raw" in
        running)       sb_stat=$(echo -e "${green}[运行中]${plain}") ;;
        stopped)       sb_stat=$(echo -e "${red}[已停止]${plain}") ;;
        not_installed) sb_stat=$(echo -e "${yellow}[未安装]${plain}") ;;
        *)             sb_stat=$(echo -e "${yellow}[检测中]${plain}") ;;
    esac
    bbr_raw=$(get_status bbr)
    case "$bbr_raw" in
        bbr_64m)    bbr_stat=$(echo -e "${purple}[加速中-64MB 极速版]${plain}") ;;
        bbr_32m)    bbr_stat=$(echo -e "${purple}[加速中-32MB 极速版]${plain}") ;;
        bbr_16m)    bbr_stat=$(echo -e "${green}[加速中-16MB 标准版]${plain}") ;;
        bbr_8m)     bbr_stat=$(echo -e "${yellow}[加速中-8MB 轻量版]${plain}") ;;
        bbr_native) bbr_stat=$(echo -e "${cyan}[加速中-系统原生版]${plain}") ;;
        off)        bbr_stat=$(echo -e "${yellow}[未生效]${plain}") ;;
        *)          bbr_stat=$(echo -e "${yellow}[检测中]${plain}") ;;
    esac
    f2b_raw=$(get_status f2b)
    case "$f2b_raw" in
        running)       f2b_stat=$(echo -e "${green}[守护中]${plain}") ;;
        stopped)       f2b_stat=$(echo -e "${red}[已停止]${plain}") ;;
        not_installed) f2b_stat=$(echo -e "${yellow}[未安装]${plain}") ;;
        *)             f2b_stat=$(echo -e "${yellow}[检测中]${plain}") ;;
    esac
    tg_raw=$(get_status tg)
    case "$tg_raw" in
        deployed) tg_stat=$(echo -e "${green}[已部署]${plain}") ;;
        *)        tg_stat=$(echo -e "${yellow}[没设置]${plain}") ;;
    esac
    traffic_raw=$(get_status traffic)
    case "$traffic_raw" in
        deployed) traffic_stat=$(echo -e "${green}[已部署]${plain}") ;;
        *)        traffic_stat=$(echo -e "${yellow}[没设置]${plain}") ;;
    esac
    REMOTE_VERSION=$(get_status version)
    case "$(vk_ver_cmp "$REMOTE_VERSION" "$LOCAL_VERSION")" in
        1) OTA_NOTICE="${red}🔥 新版本 [V${REMOTE_VERSION}]，按 i 升级!${plain}" ;;
        0) OTA_NOTICE="${green}V${LOCAL_VERSION} (最新版)${plain}" ;;
        -1) OTA_NOTICE="${yellow}V${LOCAL_VERSION} (本地新于线上 V${REMOTE_VERSION})${plain}" ;;
        *) OTA_NOTICE="${yellow}V${LOCAL_VERSION} (查不到最新版)${plain}" ;;
    esac
    warn_msg=$(get_status warn)
    refresh_status_async
    clear
echo -e "${cyan}██╗   ██╗███████╗██╗     ██████╗ ██╗  ██╗${plain}\n${cyan}██║   ██║██╔════╝██║    ██╔═══██╗╚██╗██╔╝${plain}\n${blue}██║   ██║█████╗  ██║    ██║   ██║ ╚███╔╝ ${plain}\n${blue}╚██╗ ██╔╝██╔══╝  ██║    ██║   ██║ ██╔██╗ ${plain}\n${purple} ╚████╔╝ ███████╗███████╗╚██████╔╝██╔╝ ██╗${plain}\n${purple}  ╚═══╝  ╚══════╝╚══════╝ ╚═════╝ ╚═╝  ╚═╝${plain}\n${cyan}=======================================================${plain}\n   👨‍💻 作者GitHub : ${blue}github.com/VeloxSpace${plain}\n   📝 作者博客 : ${blue}222382.xyz${plain}\n   ✈️ 作者Telegram   : ${blue}@Velox95${plain}\n   📡 内核状态   : ${OTA_NOTICE}"
[ -n "$warn_msg" ] && [ "$warn_msg" != "unknown" ] && echo -e "   ${red}🚨$warn_msg${plain}"
echo -e "${cyan}=======================================================${plain}\n${blue}[ 一：系统运维 ]${plain}\n  ${green}1.${plain}  📊 ${green}系统信息${plain}\n  ${green}2.${plain}  💾 ${green}磁盘占用${plain}\n  ${green}3.${plain}  ⏱️ ${green}运行时间/负载${plain}\n  ${green}4.${plain}  📊 ${green}内存报告${plain}\n  ${green}5.${plain}  📈 ${green}CPU/内存监控 (q 退出)${plain}\n\n${blue}[ 二：网络调优 ]${plain}\n  ${green}6.${plain}  📦 ${green}代理核心管理${plain} ${sb_stat}\n  ${green}7.${plain}  🌐 ${green}WARP/Argo 出站详情${plain}\n  ${green}8.${plain}  🚀 ${green}BBR 加速${plain} ${bbr_stat}\n  ${green}9.${plain}  🧹 ${green}清理垃圾/释放内存${plain}\n  ${green}10.${plain} 🔄 ${green}重启 VPS (SSH 掉线)${plain}\n\n${blue}[ 三：代理核心 ]${plain}\n  ${cyan}11.${plain} 🎬 ${cyan}流媒体解锁检测${plain}\n  ${cyan}12.${plain} 🛡️ ${cyan}IP 纯净度/风险检测${plain}\n  ${cyan}13.${plain} 🛰️ ${cyan}线路检测${plain}\n  ${cyan}14.${plain} 🚨 ${cyan}SSH 登录 TG 报警/开机通知${plain} ${tg_stat}\n\n${blue}[ 四：防御/自动化 ]${plain}\n  ${purple}15.${plain} 📈 ${purple}流量统计${plain} ${traffic_stat}\n  ${purple}16.${plain} 💽 ${purple}Swap 管理${plain}\n  ${purple}17.${plain} 📝 ${purple}改主机名${plain}\n  ${purple}18.${plain} 🔄 ${purple}系统维护/换内核 (高危)${plain}\n  ${purple}19.${plain} 🚨 ${purple}SSH 安全防御${plain} ${f2b_stat}\n\n${blue}[ 五：备份/扫描 ]${plain}\n  ${yellow}20.${plain} ⏱️ ${yellow}定时任务${plain}\n  ${yellow}21.${plain} 🔐 ${yellow}Acme 证书${plain}\n  ${yellow}22.${plain} 🧳 ${yellow}资产备份${plain}\n  ${yellow}23.${plain} 🔍 ${yellow}全机资产扫描${plain}"
    echo -e "${cyan}  ---------------------------------------------------${plain}\n  ${purple}i.${plain} 🔄 ${purple}升级${plain}\n  ${red}U.${plain} 🗑️  ${red}卸载${plain}\n  ${red}0.${plain} ❌ ${red}退出${plain}\n${cyan}=====================================================${plain}"; echo -ne "选 [${green}1${plain}-${yellow}23${plain}, ${purple}i${plain}, ${red}U${plain}, ${red}0${plain}]: "; vk_read choice; _vk_rc=$?
    if [ "$_vk_rc" -eq 1 ]; then echo -e "\n${green}再见！${plain}\n"; exit 0; fi
    if [ "$_vk_rc" -eq 130 ]; then continue; fi
    case "$choice" in ''|*[!0-9]*) ;; *) choice=$((10#$choice)) ;; esac
    case $choice in
        1) echo -e "\n${blue}--- 系统 ---${plain}"; hostnamectl; echo -e "系统: ${green}$(cat /etc/os-release | grep PRETTY_NAME | cut -d'"' -f2)${plain}" ;;
        2) echo -e "\n${blue}--- 磁盘 ---${plain}"; df -h ;;
        3) echo -e "\n${blue}--- 状态 ---${plain}"; uptime ;;
        4) echo -e "\n${blue}--- 📊 内存 ---${plain}"; free -h --si ;;
        5)
            while true; do
                echo -e "\n${cyan}--- CPU/内存 (top) ---${plain}\n${yellow}Shift+M 内存排序 | d 改间隔 | i 隐藏空闲 | q 退出${plain}"; vk_read top_choice "👉 回车进 top，0 返回: " || break
                if [[ -z "$top_choice" ]]; then
                    top
                    break
                elif [[ "$top_choice" == "0" ]]; then
                    echo -e "${green}已返回${plain}"; sleep 0.5; break
                else
                    echo -e "${red}❌ 输错：回车或 0${plain}"; sleep 1.2
                fi
            done
            ;;
        6)
        while true; do
            clear
            echo -e "\n${blue}=== 📦 核心检测/管理 ===${plain}\n${yellow}台北时间：${green}$(vk_taipei_now)${plain}\n"
            for core in sing-box xray mihomo cloudflared; do
                display=""
                case $core in
                    sing-box)    display="🚀 Sing-box" ;;
                    xray)        display="🛸 Xray" ;;
                    mihomo)      display="⚔️ Mihomo" ;;
                    cloudflared) display="🚇 Cloudflared/Argo" ;;
                esac
                pid=$(get_core_pid "$core")
                if [ -n "$pid" ]; then
                    unit=$(find_unit_by_pid "$pid")
                    version="未知"
                    bin=$(readlink "/proc/$pid/exe" 2>/dev/null); bin="${bin% (deleted)}"
                    if [ -x "$bin" ]; then
                        version=$($bin version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[a-zA-Z0-9.-]*' | head -n1)
                        [ -z "$version" ] && version=$($bin -v 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[a-zA-Z0-9.-]*' | head -n1)
                        [ -z "$version" ] && version="未知"
                    fi
                    echo -e " ${display} : ${green}运行中 ✅${plain}  PID:${cyan}${pid}${plain}  版本:${cyan}${version}${plain}"
                    [ -n "$unit" ] && echo -e "    └─ 服务: ${yellow}${unit}${plain}"
               else
                    is_installed=0
                    core_installed "$core" && is_installed=1
                    if [ "$is_installed" -eq 1 ]; then
                        echo -e " ${display} : ${red}已停止 ❌${plain}"
                    else
                        echo -e " ${display} : ${yellow}未安装 ⚠️${plain}"
                    fi
                fi
            done
            check_core_latest
            echo -e "\n${cyan}📡 [监听 TCP/UDP]${plain}"
            if ! command -v ss >/dev/null 2>&1; then
                echo -e "${yellow}测不到（无 ss），不判${plain}"
            else
                ss_all=$(ss -tunlp 2>/dev/null); ss_rc=$?
                ss_out=$(echo "$ss_all" | grep -E 'sing-box|xray|mihomo|clash|cloudflared' || true)
                if [ "$ss_rc" -ne 0 ]; then
                    echo -e "${yellow}测不到（ss= $ss_rc），不判${plain}"
                elif [ -n "$ss_out" ]; then
                    echo "$ss_out"
                else
                    echo -e "${yellow}无监听${plain}"
                fi
            fi
            echo -e "\n${cyan}🔄 [IPv4 DNAT 跳跃]${plain}"
            if ! command -v iptables >/dev/null 2>&1; then
                echo -e "${yellow}测不到（无 iptables），不判${plain}"
            else
                dnat4_all=$(iptables -t nat -nL PREROUTING 2>/dev/null); dnat4_rc=$?
                dnat4=$(echo "$dnat4_all" | grep DNAT || true)
                if [ "$dnat4_rc" -ne 0 ]; then echo -e "${yellow}测不到（iptables 返回 $dnat4_rc，权限/后端），不判${plain}"
                elif [ -n "$dnat4" ]; then echo "$dnat4"
                else echo -e "${yellow}无残留${plain}"; fi
            fi
            echo -e "\n${cyan}🔄 [IPv6 DNAT 跳跃]${plain}"
            if ! command -v ip6tables >/dev/null 2>&1; then
                echo -e "${yellow}测不到（无 ip6tables），不判${plain}"
            else
                dnat6_all=$(ip6tables -t nat -nL PREROUTING 2>/dev/null); dnat6_rc=$?
                dnat6=$(echo "$dnat6_all" | grep DNAT || true)
                if [ "$dnat6_rc" -ne 0 ]; then echo -e "${yellow}测不到（ip6tables 返回 $dnat6_rc，权限/后端），不判${plain}"
                elif [ -n "$dnat6" ]; then echo "$dnat6"
                else echo -e "${yellow}无残留${plain}"; fi
            fi
            echo -e "\n${cyan}🌍 出口: ${green}$(curl -sS --max-time 3 https://ip.gs 2>/dev/null || echo '失败')${plain}\n\n${cyan}------------------------------------------------${plain}\n  ${green}1.${plain} 重启 Sing-box\n  ${red}2.${plain} 停止 Sing-box\n  ${green}3.${plain} 重启 Xray\n  ${red}4.${plain} 停止 Xray\n  ${green}5.${plain} 重启 Mihomo\n  ${red}6.${plain} 停止 Mihomo\n  ${green}7.${plain} 重启 Cloudflared/Argo ${yellow}(临时URL会变)${plain}\n  ${yellow}0.${plain} 返回\n${cyan}------------------------------------------------${plain}"; vk_read core_op "👉 选 [0-7]: " || break
            case $core_op in
                1)
                    vk_read conf "⚠️ 重启 Sing-box？(y/n): " || break
                    if [[ "${conf,,}" == "y" ]]; then do_restart "sing-box"; [ $? -eq 130 ] && break; fi
                    ;;
                2)
                    vk_read conf "⚠️ 停止 Sing-box？(y/n): " || break
                    if [[ "${conf,,}" == "y" ]]; then do_stop "sing-box"; [ $? -eq 130 ] && break; fi
                    ;;
                3)
                    vk_read conf "⚠️ 重启 Xray？(y/n): " || break
                    if [[ "${conf,,}" == "y" ]]; then do_restart "xray"; [ $? -eq 130 ] && break; fi
                    ;;
                4)
                    vk_read conf "⚠️ 停止 Xray？(y/n): " || break
                    if [[ "${conf,,}" == "y" ]]; then do_stop "xray"; [ $? -eq 130 ] && break; fi
                    ;;
                5)
                    vk_read conf "⚠️ 重启 Mihomo？(y/n): " || break
                    if [[ "${conf,,}" == "y" ]]; then do_restart "mihomo"; [ $? -eq 130 ] && break; fi
                    ;;
                6)
                    vk_read conf "⚠️ 停止 Mihomo？(y/n): " || break
                    if [[ "${conf,,}" == "y" ]]; then do_stop "mihomo"; [ $? -eq 130 ] && break; fi
                    ;;
                7)
                    echo -e "${yellow}⚠️ 临时 Argo 重启后 URL 变${plain}"; vk_read conf "⚠️ 重启 Cloudflared/Argo？(y/n): " || break
                    if [[ "${conf,,}" == "y" ]]; then do_restart "cloudflared"; [ $? -eq 130 ] && break; fi
                    ;;
                0) break ;;
                *) echo -e "${red}无效${plain}"; sleep 1 ;;
            esac
            if [[ "$core_op" =~ ^[1-7]$ ]]; then vk_read _vk_pause "👉 回车..." || break; fi
        done
        ;;
     7)
        echo -e "\n${blue}=== 🌐 WARP/Argo 出站详情 ===${plain}\n${yellow}检测中...${plain}\n\n${cyan}[ WARP 状态 ]${plain}"
        warp_status="off"
        warp_ip=""
        proxy_mode=""
        warp_socks_port=""
        warp_trace_seen=0
        detect_warp
        if systemctl is-active --quiet warp-go 2>/dev/null || systemctl is-active --quiet wg-quick@wgcf 2>/dev/null || systemctl is-active --quiet warp-svc 2>/dev/null || _native_warp_on || [ -n "$DETECTED_PROXY_PORT" ] || [ -n "$DETECTED_WARP_IFACE" ]; then
            trace=$(timeout 3 curl -s4 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || echo "error")
            echo "$trace" | grep -qE '^warp=' && warp_trace_seen=1
            if echo "$trace" | vk_warp_trace_on; then
                warp_status="on"
                warp_ip=$(echo "$trace" | grep ip= | cut -d= -f2)
            fi
            if [[ "$warp_status" == "off" ]]; then
                for iface in $VK_WARP_IFACES; do
                    if ip link show "$iface" >/dev/null 2>&1; then
                        trace=$(timeout 3 curl --interface "$iface" -s4 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || echo "error")
                        echo "$trace" | grep -qE '^warp=' && warp_trace_seen=1
                        if echo "$trace" | vk_warp_trace_on; then
                            warp_status="on"
                            warp_ip=$(echo "$trace" | grep ip= | cut -d= -f2)
                            proxy_mode=" ${purple}(网卡路由: $iface)${plain}"
                            break
                        fi
                    fi
                done
            fi
            if [[ "$warp_status" == "off" ]]; then
                proxy_ports=$(ss -nltp 2>/dev/null | grep -E 'warp-svc|warp-go' | awk '{print $4}' | grep -E '127\.0\.0\.1|::1' | awk -F':' '{print $NF}' | sort -u)
                if _native_warp_on; then proxy_ports="$proxy_ports 40000"; fi
                [ -n "$DETECTED_PROXY_PORT" ] && proxy_ports="$proxy_ports $DETECTED_PROXY_PORT"
                for port in $proxy_ports; do
                    trace=$(timeout 3 curl -x socks5h://127.0.0.1:$port -s4 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || echo "error")
                    echo "$trace" | grep -qE '^warp=' && warp_trace_seen=1
                    if echo "$trace" | vk_warp_trace_on; then
                        warp_status="on"
                        warp_ip=$(echo "$trace" | grep ip= | cut -d= -f2)
                        proxy_mode=" ${purple}(SOCKS5 端口: $port)${plain}"
                        warp_socks_port="$port"
                        break
                    fi
                done
            fi
            if [[ "$warp_status" == "on" ]]; then
                echo -e " 🛡️  WARP 状态 : ${green}已开并接管 ✅${plain}${proxy_mode}"
                warp_ip4=""; warp_ip6=""
                if [[ "$warp_ip" == *:* ]]; then
                    warp_ip6="$warp_ip"
                elif [ -n "$warp_ip" ]; then
                    warp_ip4="$warp_ip"
                fi
                if [ -z "$warp_ip4" ] || [ -z "$warp_ip6" ]; then
                    _sp="${warp_socks_port:-}"
                    [ -z "$_sp" ] && _sp=$(ss -nltp 2>/dev/null | grep -E 'warp-svc|warp-go' | awk '{print $4}' | grep -E '127\.0\.0\.1|::1' | awk -F':' '{print $NF}' | head -n1)
                    [ -z "$_sp" ] && _native_warp_on && _sp="40000"
                    [ -z "$_sp" ] && _sp="$DETECTED_PROXY_PORT"
                    if [ -n "$_sp" ]; then
                        if [ -z "$warp_ip4" ]; then
                            t4=$(timeout 3 curl -x socks5h://127.0.0.1:$_sp -s4 https://1.1.1.1/cdn-cgi/trace 2>/dev/null)
                            warp_ip4=$(echo "$t4" | grep '^ip=' | cut -d= -f2 | head -n1)
                            if [ -z "$warp_ip4" ] || [[ "$warp_ip4" == *:* ]]; then
                                warp_ip4=$(timeout 3 curl -x socks5h://127.0.0.1:$_sp -s4 https://api.ipify.org 2>/dev/null | tr -d '\r\n')
                                [[ "$warp_ip4" == *:* ]] && warp_ip4=""
                            fi
                        fi
                        if [ -z "$warp_ip6" ]; then
                            t6=$(timeout 3 curl -x socks5h://127.0.0.1:$_sp -s6 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null)
                            warp_ip6=$(echo "$t6" | grep '^ip=' | cut -d= -f2 | head -n1)
                            if [ -z "$warp_ip6" ]; then
                                t6=$(timeout 3 curl -x socks5h://127.0.0.1:$_sp -s https://api6.ipify.org 2>/dev/null | tr -d '\r\n')
                                [[ "$t6" == *:* ]] && warp_ip6="$t6"
                            fi
                        fi
                    else
                        if [ -z "$warp_ip4" ]; then
                            t4=$(timeout 3 curl -s4 https://1.1.1.1/cdn-cgi/trace 2>/dev/null)
                            warp_ip4=$(echo "$t4" | grep '^ip=' | cut -d= -f2 | head -n1)
                            if [ -z "$warp_ip4" ] || [[ "$warp_ip4" == *:* ]]; then
                                warp_ip4=$(timeout 3 curl -s4 https://api.ipify.org 2>/dev/null | tr -d '\r\n')
                                [[ "$warp_ip4" == *:* ]] && warp_ip4=""
                            fi
                        fi
                        if [ -z "$warp_ip6" ]; then
                            t6=$(timeout 3 curl --interface "$iface" -s6 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null)
                            warp_ip6=$(echo "$t6" | grep '^ip=' | cut -d= -f2 | head -n1)
                        fi
                    fi
                fi
                echo -e " 🛡️  IPv4 出口 : ${cyan}${warp_ip4:-没测到}${plain} (CF)\n 🛡️  IPv6 出口 : ${cyan}${warp_ip6:-没测到}${plain} (CF)"
            elif [ "$warp_trace_seen" -eq 0 ]; then
                echo -e " 🛡️  WARP 状态 : ${yellow}在跑，trace 不通测不到接管（查网络重进 7） ⚠️${plain}"
            else
                echo -e " 🛡️  WARP 状态 : ${yellow}在跑未接管（查路由/代理） ⚠️${plain}"
            fi
        else
            echo -e " 🛡️  WARP 状态 : ${red}没开/未部署 ❌${plain}"
        fi
        echo -e "\n${cyan}[ Argo 状态 ]${plain}"
        _argo_is_probe_pid() {
            local pid="$1"
            [ -z "$pid" ] || [ ! -d "/proc/$pid" ] && return 1
            if grep -qE 'docker|containerd|kubepods|libpod' /proc/$pid/cgroup 2>/dev/null; then
                return 0
            fi
            local cmd
            cmd=$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null)
            if echo "$cmd" | grep -qE '/run/secrets/cf_tunnel'; then
                return 0
            fi
            return 1
        }
        ACTIVE_ARGO_SVC=""
        for svc in cloudflared velkeep-argo argo; do
            if systemctl is-active --quiet "$svc" 2>/dev/null; then
                ACTIVE_ARGO_SVC="$svc"
                break
            fi
        done
        NODE_ARGO_PIDS=""
        PROBE_ARGO_PIDS=""
        for pid in $(pgrep -x cloudflared 2>/dev/null); do
            if _argo_is_probe_pid "$pid"; then
                PROBE_ARGO_PIDS="$PROBE_ARGO_PIDS $pid"
            else
                NODE_ARGO_PIDS="$NODE_ARGO_PIDS $pid"
            fi
        done
        NODE_ARGO_PIDS=$(echo $NODE_ARGO_PIDS)
        PROBE_ARGO_PIDS=$(echo $PROBE_ARGO_PIDS)
        if [ -n "$PROBE_ARGO_PIDS" ]; then
        echo -e " 📡 容器 cloudflared: ${green}运行中${plain} ${yellow}(不算节点)${plain}"
        fi
        ARGO_START_EPOCH=""
        for pid in $NODE_ARGO_PIDS; do
            _st=$(vk_proc_start_epoch "$pid") || continue
            if [ -z "$ARGO_START_EPOCH" ] || [ "$_st" -lt "$ARGO_START_EPOCH" ]; then ARGO_START_EPOCH="$_st"; fi
        done
        if [ -z "$ARGO_START_EPOCH" ] && [ -n "$ACTIVE_ARGO_SVC" ]; then
            _st_raw=$(systemctl show "$ACTIVE_ARGO_SVC" -p ExecMainStartTimestamp --value 2>/dev/null)
            [ -n "$_st_raw" ] && ARGO_START_EPOCH=$(date -d "$_st_raw" +%s 2>/dev/null)
        fi
        ARGO_QUICK=0
        for pid in $NODE_ARGO_PIDS; do
            tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null | grep -qE '(^| )--url( |=)' && ARGO_QUICK=1
        done
        if [ -n "$ACTIVE_ARGO_SVC" ] || [ -n "$NODE_ARGO_PIDS" ]; then
            echo -e " 🚇 节点 Argo: ${green}运行中 ✅${plain}"
            if [ "$ARGO_QUICK" -eq 0 ] && [ -f "/etc/cloudflared/config.yml" ] && grep -q "tunnel:" "/etc/cloudflared/config.yml" 2>/dev/null; then
                tunnel_id=$(grep "tunnel:" /etc/cloudflared/config.yml | awk '{print $2}' | tr -d '"' | tr -d "'")
                echo -e " 🔗 链路: ${purple}本地配置（固定）${plain}\n 🆔 UUID: ${cyan}${tunnel_id}${plain} ${green}✅${plain}"
            else
                argo_token_live=""
                if [ -n "$ACTIVE_ARGO_SVC" ]; then
                    argo_token_live=$(systemctl cat "$ACTIVE_ARGO_SVC" 2>/dev/null | grep -oE 'ey[A-Za-z0-9_-]{50,}' | head -n 1)
                fi
                if [ -z "$argo_token_live" ] && [ -n "$NODE_ARGO_PIDS" ]; then
                    for pid in $NODE_ARGO_PIDS; do
                        argo_token_live=$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null | grep -oE 'ey[A-Za-z0-9_-]{50,}' | head -n 1)
                        [ -n "$argo_token_live" ] && break
                    done
                fi
                if [ "$ARGO_QUICK" -eq 0 ] && [ -n "$argo_token_live" ]; then
                    echo -e " 🔗 链路: ${purple}Token（固定）${plain}\n 🔑 凭证: ${cyan}[绑定]${plain} ${green}✅${plain}"
                elif [ "$ARGO_QUICK" -eq 0 ] && { { [ -n "$ACTIVE_ARGO_SVC" ] && systemctl cat "$ACTIVE_ARGO_SVC" 2>/dev/null | grep -q -- '--token-file'; } \
                  || { [ -n "$NODE_ARGO_PIDS" ] && for _p in $NODE_ARGO_PIDS; do tr '\0' ' ' < /proc/$_p/cmdline 2>/dev/null; done | grep -q -- '--token-file'; }; }; then
                    echo -e " 🔗 链路: ${purple}Token-File（固定）${plain}\n 🔑 凭证: ${cyan}[外部文件]${plain} ${green}✅${plain}"
                else
                    argo_url=""
                    if [ -n "$ARGO_START_EPOCH" ]; then
                        argo_url=$(vk_argo_fresh_log_url /run/velkeep-argo.log "$ARGO_START_EPOCH")
                        if [ -z "$argo_url" ] && [ -n "$ACTIVE_ARGO_SVC" ]; then
                            argo_url=$(journalctl -u "$ACTIVE_ARGO_SVC" --no-pager -n 200 --since "@$((ARGO_START_EPOCH - 5))" 2>/dev/null \
                                | grep -oE '[a-zA-Z0-9.-]+\.trycloudflare\.com' | tail -n 1)
                        fi
                        if [ -z "$argo_url" ] && [ -n "$NODE_ARGO_PIDS" ]; then
                            argo_url=$(journalctl _COMM=cloudflared --no-pager -n 200 --since "@$((ARGO_START_EPOCH - 5))" 2>/dev/null \
                                | grep -oE '[a-zA-Z0-9.-]+\.trycloudflare\.com' | tail -n 1)
                        fi
                        if [ -z "$argo_url" ]; then
                            for _dir in /etc/s-box /etc/x-ui /usr/local/x-ui /etc/s-ui \
                                        /etc/sing-box /usr/local/etc/sing-box /tmp; do
                                [ -d "$_dir" ] || continue
                                while IFS= read -r _lf; do
                                    argo_url=$(vk_argo_fresh_log_url "$_lf" "$ARGO_START_EPOCH")
                                    [ -n "$argo_url" ] && break
                                done < <(find "$_dir" -maxdepth 3 -type f \( -name '*.log' -o -name '*.json' -o -name '*.yaml' -o -name '*.yml' -o -name '*.txt' \) -newermt "@$((ARGO_START_EPOCH - 5))" 2>/dev/null | head -n 50)
                                [ -n "$argo_url" ] && break
                            done
                        fi
                    fi
                    if [ -n "$argo_url" ]; then
                        echo -e " 🔗 链路: ${cyan}https://${argo_url}${plain} ${yellow}(临时，可作 SNI)${plain}\n 💡 ${yellow}重启后域名变，重部署后再复制${plain}"
                    elif [ -z "$ARGO_START_EPOCH" ]; then
                        echo -e " 🔗 链路: ${yellow}Argo 在跑，无启动时刻，不报旧域名${plain}\n 💡 ${yellow}固定隧道去 CF 看域名；临时隧道重启后重进 7${plain}"
                    else
                        echo -e " 🔗 链路: ${yellow}Argo 在跑，日志无新 SNI（旧域名失效不报）${plain}\n 💡 ${yellow}稍等重进 7；固定隧道去 CF 看域名${plain}"
                    fi
                fi
            fi
        else
            echo -e " 🚇 节点 Argo: ${red}未运行 ❌${plain}"
            if [ -n "$PROBE_ARGO_PIDS" ]; then
                echo -e " 💡 ${cyan}仅容器 cloudflared，节点 Argo 没开${plain}"
            fi
        fi
        echo ""; vk_read _vk_pause "👉 回车/0返回..."; ;;
     8)
        echo -e "\n${blue}=== 🚀 BBR/网络调优 ===${plain}"
        check_virt_safe "网络协议栈修改" || { echo ""; vk_read _vk_pause "👉 回车返回"; continue; }
        kernel_version=$(uname -r | awk -F- '{print $1}')
        kernel_main=$(echo $kernel_version | awk -F. '{print $1"."$2}')
        current_cc=$(sysctl net.ipv4.tcp_congestion_control 2>/dev/null | awk '{print $3}')
        BBR_CONF="/etc/sysctl.d/99-velkeep-bbr-ultimate.conf"
        awk -v ver="$kernel_main" 'BEGIN {if (ver < 4.9) exit 0; else exit 1}' && {
            echo -e "${red}❌ 内核 $kernel_version <4.9，开 BBR 会断网！${plain}"; echo ""; vk_read _vk_pause "👉 回车返回"; continue
        }
        echo -e "🔎 ${cyan}内核:${plain} ${kernel_version}\n🚥 ${cyan}拥塞算法:${plain} ${yellow}${current_cc}${plain}"
        if [[ "$current_cc" == *"bbr"* ]]; then
            sys_rmem=$(sysctl -n net.core.rmem_max 2>/dev/null | tr -d '\r')
            if [[ "$sys_rmem" == "67108864" ]]; then
                echo -e "🚀 ${cyan}档位:${plain} ${purple}64MB 极速${plain}"
            elif [[ "$sys_rmem" == "33554432" ]]; then
                echo -e "🚀 ${cyan}档位:${plain} ${purple}32MB 极速${plain}"
            elif [[ "$sys_rmem" == "16777216" ]]; then
                echo -e "🛡️ ${cyan}档位:${plain} ${green}16MB 标准${plain}"
            elif [[ "$sys_rmem" == "8388608" ]]; then
                echo -e "⚠️ ${cyan}档位:${plain} ${yellow}8MB 轻量${plain}"
            else
                echo -e "🌐 ${cyan}档位:${plain} ${cyan}原生（未扩缓冲）${plain}"
            fi
        fi
        echo -e "${blue}---------------------------------------------------${plain}"
        if [[ "$current_cc" == *"bbr"* && ( -f "$BBR_CONF" || -f /etc/sysctl.d/99-velox-bbr-ultimate.conf ) ]]; then
            echo -e "${green}✅ BBR 已正常${plain}"; vk_read act_rm "👉 卸 BBR/调优？(y/n，0返回): " || continue
            [ "$act_rm" = "0" ] && continue
            if [[ "${act_rm,,}" == "y" ]]; then
                echo -e "\n${yellow}卸载中...${plain}"
                VK_INTERRUPTED=0
                rm -f "$BBR_CONF" /etc/sysctl.d/99-velox-bbr-ultimate.conf /etc/sysctl.d/99-velox-bbr.conf /etc/modules-load.d/velkeep-bbr.conf /etc/modules-load.d/velox-bbr.conf /etc/sysctl.d/99-velkeep-network.conf /etc/sysctl.d/99-velox-network.conf 2>/dev/null
                sysctl -w net.ipv4.tcp_congestion_control=cubic >/dev/null 2>&1; _bbr_rc1=$?
                sysctl -w net.core.default_qdisc=fq_codel >/dev/null 2>&1
                sysctl --system >/dev/null 2>&1; _bbr_rc2=$?
                DEFAULT_IF=$(ip route get 8.8.8.8 2>/dev/null | awk '{print $5}' | head -n 1)
                [ -n "$DEFAULT_IF" ] && tc qdisc del dev $DEFAULT_IF root >/dev/null 2>&1
                _bbr_cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
                if vk_interrupted; then
                    VK_INTERRUPTED=0
                    echo -e "${yellow}已中断：配置已删，拥塞算法 ${_bbr_cc:-未知}。重进 8 确认${plain}"
                elif [ ! -f "$BBR_CONF" ] && [ "$_bbr_cc" != "bbr" ]; then
                    echo -e "${green}✅ BBR/调优已清${plain}"
                else
                    echo -e "${red}❌ 未清净：配置$([ -f "$BBR_CONF" ] && echo 还在 || echo 已删)，拥塞算法 ${_bbr_cc:-未知}（sysctl= $_bbr_rc1/$_bbr_rc2）。${plain}"
                fi
            fi
            echo ""; vk_read _vk_pause "👉 回车返回"; continue
        fi
        vk_read act_add "👉 开 TCP/UDP/BBR 调优？(y/n，0返回): " || continue
        [ "$act_add" = "0" ] && continue
        [[ "${act_add,,}" != "y" ]] && { echo ""; vk_read _vk_pause "👉 回车/0返回..."; continue; }
        _bbr_prev_cc="$current_cc"; VK_INTERRUPTED=0
        echo -e "\n${cyan}>>> 清旧规则，写调优...${plain}"
        rm -f /etc/sysctl.d/99-velkeep-bbr.conf /etc/sysctl.d/99-velox-bbr.conf /etc/sysctl.d/99-velox-bbr-ultimate.conf /etc/modules-load.d/velox-bbr.conf /etc/sysctl.d/99-velkeep-network.conf /etc/sysctl.d/99-velox-network.conf 2>/dev/null
        modprobe tcp_bbr 2>/dev/null
        echo "tcp_bbr" > /etc/modules-load.d/velkeep-bbr.conf
        total_mem=$(free -m | awk '/^Mem:/{print $2}')
        echo -e "🧠 ${cyan}内存: ${plain}${total_mem} MB"
        BBR_TMP=$(mktemp /etc/sysctl.d/.99-velkeep-bbr.XXXXXX) || { echo -e "${red}❌ 建临时配置失败，未改${plain}"; continue; }
        cat <<EOF_BBR > "$BBR_TMP"
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.ipv4.tcp_ecn=1
net.ipv4.tcp_fastopen=3
fs.file-max=1048576
net.ipv4.ip_local_port_range=1024 65535
EOF_BBR
        if [[ "$total_mem" -ge 2000 ]]; then
            echo -e "🚀 ${green}内存≥2GB，32MB 极速${plain}"
            cat <<EOF_BBR >> "$BBR_TMP"
net.ipv4.tcp_rmem = 8192 262144 33554432
net.ipv4.tcp_wmem = 8192 262144 33554432
net.core.rmem_max = 33554432
net.core.wmem_max = 33554432
net.ipv4.udp_mem = 131072 262144 524288
net.ipv4.udp_rmem_min = 16384
net.ipv4.udp_wmem_min = 16384
net.core.netdev_max_backlog = 16384
EOF_BBR
        elif [[ "$total_mem" -ge 800 ]]; then
            echo -e "🛡️ ${green}内存≥800MB，16MB 标准${plain}"
            cat <<EOF_BBR >> "$BBR_TMP"
net.ipv4.tcp_rmem = 4096 87380 16777216
net.ipv4.tcp_wmem = 4096 65536 16777216
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.ipv4.udp_mem = 65536 131072 262144
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192
net.core.netdev_max_backlog = 8192
EOF_BBR
        else
            echo -e "⚠️ ${yellow}内存<800MB，8MB 轻量${plain}"
            cat <<EOF_BBR >> "$BBR_TMP"
net.ipv4.tcp_rmem = 4096 87380 8388608
net.ipv4.tcp_wmem = 4096 65536 8388608
net.core.rmem_max = 8388608
net.core.wmem_max = 8388608
net.ipv4.udp_mem = 32768 65536 131072
net.core.netdev_max_backlog = 4096
EOF_BBR
        fi
        if vk_interrupted || ! mv -f "$BBR_TMP" "$BBR_CONF"; then
            rm -f "$BBR_TMP" "$BBR_CONF" /etc/modules-load.d/velkeep-bbr.conf
            [ -n "$_bbr_prev_cc" ] && sysctl -w net.ipv4.tcp_congestion_control="$_bbr_prev_cc" >/dev/null 2>&1
            if vk_interrupted; then VK_INTERRUPTED=0; echo -e "\n${yellow}已中断，半成品已清，拥塞算法恢复 ${_bbr_prev_cc:-原样}。${plain}"
            else echo -e "\n${red}❌ 调优配置失败，已清，未生效${plain}"; fi
            echo ""; vk_read _vk_pause "👉 回车返回"; continue
        fi
        sysctl --system >/dev/null 2>&1; _bbr_sysctl_rc=$?
        _bbr_cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
        if vk_interrupted; then
            VK_INTERRUPTED=0
            rm -f "$BBR_CONF" /etc/modules-load.d/velkeep-bbr.conf
            [ -n "$_bbr_prev_cc" ] && sysctl -w net.ipv4.tcp_congestion_control="$_bbr_prev_cc" >/dev/null 2>&1
            echo -e "\n${yellow}已中断，配置已清，拥塞算法恢复 ${_bbr_prev_cc:-原样}。${plain}"
        elif [ "$_bbr_cc" = "bbr" ]; then
            echo -e "\n${green}🎉 BBR 已生效${plain}"
        else
            echo -e "\n${red}❌ 启用失败：拥塞算法 ${_bbr_cc:-未知}（sysctl= $_bbr_sysctl_rc），环境受限，配置已清${plain}"
            rm -f "$BBR_CONF" /etc/modules-load.d/velkeep-bbr.conf /etc/sysctl.d/99-velox-bbr-ultimate.conf /etc/modules-load.d/velox-bbr.conf
        fi
        echo ""; vk_read _vk_pause "👉 回车返回"; ;;
    9)
        while true; do
            clear
            echo -e "\n${blue}=== 🧹 清理 ===${plain}\n  ${green}1.${plain} 🧹 清理（日志/apt/旧内核/Docker缓存/内存）\n  ${yellow}2.${plain} 🛑 停 WARP（停+关自启，留配置）\n  ${red}3.${plain} 🗑️ 卸 WARP（各形态，卸净才算）\n  ${cyan}0.${plain} 🔙 返回\n${cyan}---------------------------------------------------${plain}"; read -p "👉 选 [0-3]: " clean_choice
            case $clean_choice in
               1)
                    echo -e "\n${red}⚠️ 删了找不回，看清再确认：${plain}\n  1. 卸 fwupd 并 mask（刷固件须重装）\n  2. 删 3 天前/超 200M 日志，上限设 200M 并重启 journald\n  3. autoremove + 清 apt/yum 缓存\n  4. 删 Snap 缓存、VS Code 旧 server（留最新）\n  5. Docker 缓存（不动容器/镜像/卷）\n  6. 释放缓存；旧内核另行确认"; read -p "👉 执行清理？(y/n)[回车=n]: " _clean_confirm
                    if [[ "${_clean_confirm,,}" != "y" ]]; then
                        echo -e "${yellow}已取消，未删${plain}"; read -p "👉 回车继续"; continue
                    fi
                    _clean_fail=""
                    echo -e "\n${yellow}清依赖/缓存...${plain}"; echo -e -n " 🗑️  1. 卸 fwupd... "
                    systemctl stop fwupd 2>/dev/null
                    systemctl disable fwupd 2>/dev/null
                    systemctl mask fwupd 2>/dev/null
                    $PKG_REMOVE fwupd >/dev/null 2>&1; _step_rc=$?
                    if command -v fwupdmgr >/dev/null 2>&1; then
                        echo -e "[${yellow}fwupd 未卸掉 ⚠️${plain}]"; _clean_fail="$_clean_fail fwupd"
                    else
                        echo -e "[${green}完成 ✅${plain}]"
                    fi
                    echo -n " 📝  2. 清日志（留 3 天/上限 200M）... "
                    if command -v journalctl >/dev/null 2>&1; then
                        journalctl --vacuum-time=3d >/dev/null 2>&1
                        journalctl --vacuum-size=200M >/dev/null 2>&1
                    fi
                    _jd_conf="/etc/systemd/journald.conf"
                    if grep -qE '^[#[:space:]]*SystemMaxUse=' "$_jd_conf" 2>/dev/null; then
                        sed -i -E 's|^[#[:space:]]*SystemMaxUse=.*|SystemMaxUse=200M|' "$_jd_conf"
                    elif grep -q '^\[Journal\]' "$_jd_conf" 2>/dev/null; then
                        sed -i '/^\[Journal\]/a SystemMaxUse=200M' "$_jd_conf"
                    else
                        printf '\n[Journal]\nSystemMaxUse=200M\n' >> "$_jd_conf"
                    fi
                    systemctl restart systemd-journald 2>/dev/null
                    if grep -qE '^SystemMaxUse=200M' "$_jd_conf" 2>/dev/null; then
                        echo -e "[${green}日志完成 ✅（上限 200M）${plain}]"
                    else
                        echo -e "[${yellow}日志上限未写入 ⚠️${plain}]"; _clean_fail="$_clean_fail journald上限"
                    fi
                    echo -n " 📦  3. 清 apt/yum 缓存... "
                    if command -v apt-get >/dev/null 2>&1; then
                        apt-get clean >/dev/null 2>&1
                        apt-get autoremove -y >/dev/null 2>&1; _step_rc=$?
                        rm -rf /var/cache/apt/archives/partial /var/cache/apt/archives/*.deb 2>/dev/null
                        rm -f /var/cache/apt/pkgcache.bin /var/cache/apt/srcpkgcache.bin 2>/dev/null
                    else
                        pkg_clean >/dev/null 2>&1; _step_rc=$?
                    fi
                    rm -rf /var/lib/snapd/cache/* 2>/dev/null
                    _VS_DIR="/root/.vscode-server/cli/servers"
                    if [ -d "$_VS_DIR" ]; then
                        (cd "$_VS_DIR" && ls -1t | tail -n +2 | xargs -I {} rm -rf "{}" 2>/dev/null)
                    fi
                    if [ "$_step_rc" -eq 0 ]; then
                        echo -e "[${green}包缓存完成 ✅${plain}]"
                    else
                        echo -e "[${yellow}autoremove 返回 $_step_rc，未清净 ⚠️${plain}]"; _clean_fail="$_clean_fail autoremove"
                    fi
                    echo -n " ⚡  4. 释放缓存... "
                    sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
                    echo -e "[${green}内存已恢复 ✅${plain}]\n 🐧  5. 查旧内核..."
                    _running_k=$(uname -r)
                    _old_images=""
                    if command -v dpkg >/dev/null 2>&1; then
                        _old_images=$(dpkg -l 'linux-image-*' 2>/dev/null | awk '/^ii/{print $2}' | grep -E '^linux-image-[0-9]' | grep -v "linux-image-${_running_k}" | grep -v 'linux-image-generic' | grep -v 'linux-image-gcp' | grep -v 'linux-image-aws' | grep -v 'linux-image-azure' || true)
                    fi
                    if [ -n "$_old_images" ]; then
                        echo -e "   ${yellow}当前内核: ${cyan}${_running_k}${plain}\n   ${yellow}将删（不动当前）:${plain}"; echo "$_old_images" | sed 's/^/     - /'; read -p "   👉 卸以上旧内核？(y/n)[回车=n]: " _purge_k
                        if [[ "${_purge_k,,}" == "y" ]]; then
                            if command -v apt-get >/dev/null 2>&1; then
                                DEBIAN_FRONTEND=noninteractive apt-get purge -y $_old_images >/dev/null 2>&1; _step_rc=$?
                                DEBIAN_FRONTEND=noninteractive apt-get autoremove -y >/dev/null 2>&1
                            fi
                            if [ "${_step_rc:-1}" -eq 0 ]; then
                                echo -e "   [${green}旧内核已清 ✅${plain}]"
                            else
                                echo -e "   [${yellow}旧内核未卸净（= ${_step_rc:-?}）⚠️${plain}]"; _clean_fail="$_clean_fail 旧内核"
                            fi
                        else
                            echo -e "   [${cyan}跳过旧内核${plain}]"
                        fi
                    else
                        echo -e "   [${cyan}无旧内核，跳过${plain}]"
                    fi
                    if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
                        _dk_cache=$(docker system df --format '{{.Type}} {{.Size}}' 2>/dev/null | awk '/^Build Cache/{print $3}')
                        echo -e " 🐳  6. Docker 缓存 ${_dk_cache:-未知}，清中（不动容器/镜像/卷）..."
                        _dk_out=$(docker builder prune -f 2>/dev/null); _step_rc=$?
                        _dk_total=$(printf '%s\n' "$_dk_out" | awk '/^Total:/{print $2}')
                        if [ "$_step_rc" -eq 0 ]; then
                            echo -e "   [${green}缓存已清 ✅ 腾出 ${_dk_total:-0B}${plain}]"
                        else
                            echo -e "   [${yellow}Docker 缓存未清（= $_step_rc）⚠️${plain}]"; _clean_fail="$_clean_fail Docker缓存"
                        fi
                    fi
                    if [ -z "$_clean_fail" ]; then
                        echo -e "\n${green}🎉 清理完。代理/业务配置未动，Docker 只删构建缓存${plain}\n${yellow}journal 活跃日志清不掉正常；apt lists 大可 apt-get update${plain}"
                    else
                        echo -e "\n${yellow}⚠️ 跑完，未清净:$_clean_fail 。余已清，代理/业务未动${plain}"
                    fi
                    read -p "👉 回车继续"
                    ;;
                2)
                    echo -e "\n${yellow}>>> 停 WARP（停+关自启，留配置）...${plain}"
                    if _native_warp_on; then
                        echo -e "${yellow}⚠️ 原生 WARP 在 vx 核心内，无独立服务${plain}\n${yellow}重启核心停不掉，面板不改 vx 配置${plain}\n  ${red}1.${plain} 停 vx-core（节点全断）\n  ${cyan}2.${plain} 只清缓存（WARP 不停）\n  ${yellow}0.${plain} 取消"; read -p "👉 选 [0-2]: " _native_choice
                        case "$_native_choice" in
                            1)
                                read -p "⚠️ 停 vx-core？节点全断 (y/n)[回车=n]: " _confirm_stop_core
                                if [[ "${_confirm_stop_core,,}" == "y" ]]; then
                                    systemctl stop vx-core.service 2>/dev/null
                                    sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
                                    if systemctl is-active --quiet vx-core.service 2>/dev/null; then
                                        echo -e "${red}❌ vx-core 还在跑，WARP 未停。查 systemctl status vx-core${plain}"
                                    else
                                        echo -e "${green}✅ vx-core 已停，WARP 随停（配置未动）${plain}"
                                    fi
                                else
                                    echo -e "${yellow}已取消，未动${plain}"
                                fi
                                ;;
                            2)
                                sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
                                echo -e "${cyan}缓存已清，WARP 未停：去 vx 关，或选 1${plain}"; ;;
                            *) echo -e "${yellow}已取消，未动${plain}" ;;
                        esac
                    else
                        systemctl stop warp-svc warp-go wg-quick@wgcf 2>/dev/null
                        systemctl disable warp-svc warp-go wg-quick@wgcf 2>/dev/null
                        pkill -9 -x warp-svc 2>/dev/null; pkill -9 -x warp-go 2>/dev/null
                        sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
                        _warp_still=""
                        for _svc in warp-svc warp-go wg-quick@wgcf; do
                            systemctl is-active --quiet "$_svc" 2>/dev/null && _warp_still="$_warp_still $_svc(在跑)"
                            systemctl is-enabled --quiet "$_svc" 2>/dev/null && _warp_still="$_warp_still $_svc(自启)"
                        done
                        pgrep -x warp-svc >/dev/null 2>&1 && _warp_still="$_warp_still warp-svc"
                        pgrep -x warp-go >/dev/null 2>&1 && _warp_still="$_warp_still warp-go"
                        if [ -z "$_warp_still" ]; then
                            echo -e "${green}✅ WARP 已停+关自启，配置未动（恢复: systemctl enable --now 服务）${plain}"
                        else
                            echo -e "${yellow}⚠️ 未停净:$_warp_still 。配置未动，查 systemctl status${plain}"
                        fi
                    fi
                    read -p "👉 回车继续"
                    ;;
                3)
                    _warp_forms=""
                    command -v warp-cli >/dev/null 2>&1 || command -v warp-svc >/dev/null 2>&1 && _warp_forms="$_warp_forms 官方(cloudflare-warp)"
                    command -v warp-go >/dev/null 2>&1 && _warp_forms="$_warp_forms warp-go"
                    { [ -f /etc/wireguard/wgcf.conf ] || command -v wgcf >/dev/null 2>&1; } && _warp_forms="$_warp_forms wgcf"
                    _native_warp_on && _warp_forms="$_warp_forms 原生WARP(vx内,卸不掉)"
                    echo -e "\n${yellow}WARP 形态:${_warp_forms:- 无}${plain}\n${red}⚠️ 停+关自启 warp-svc/warp-go/wg-quick@wgcf，卸 cloudflare-warp 包，删 /var/lib/cloudflare-warp、/etc/cloudflare-warp、~/.local/share/cloudflare-warp、apt 源/keyring、/etc/wireguard/wgcf.conf（有才删）。原生 WARP 在 vx 内，卸不掉会报残留${plain}"; read -p "⚠️ 卸 WARP？(y/n)[回车=n]: " confirm_warp
                    if [[ "${confirm_warp,,}" == "y" ]]; then
                        echo -e "\n${cyan}>>> 卸载中...${plain}"
                        warp-cli disconnect 2>/dev/null
                        systemctl stop warp-svc warp-go wg-quick@wgcf 2>/dev/null
                        systemctl disable warp-svc warp-go wg-quick@wgcf 2>/dev/null
                        pkill -9 -x "warp-svc" 2>/dev/null; pkill -9 -x "warp-go" 2>/dev/null
                        $PKG_REMOVE cloudflare-warp 2>/dev/null; _warp_pkg_rc=$?
                        rm -rf /var/lib/cloudflare-warp /etc/cloudflare-warp ~/.local/share/cloudflare-warp \
                               /etc/apt/sources.list.d/cloudflare-client.list /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg \
                               /etc/wireguard/wgcf.conf 2>/dev/null
                        if ! ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1; then echo -e "${yellow}⚠️ ping 不通 1.1.1.1（禁 ping/网络？）。未改 /etc/resolv.conf，自查 DNS${plain}"; fi
                        sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
                        _warp_left=""
                        command -v warp-cli >/dev/null 2>&1 && _warp_left="$_warp_left warp-cli"
                        command -v warp-svc >/dev/null 2>&1 && _warp_left="$_warp_left warp-svc"
                        command -v warp-go >/dev/null 2>&1 && _warp_left="$_warp_left warp-go(二进制在,只停服务)"
                        command -v wgcf >/dev/null 2>&1 && _warp_left="$_warp_left wgcf(二进制在)"
                        [ -e /etc/wireguard/wgcf.conf ] && _warp_left="$_warp_left wgcf.conf"
                        [ -e /var/lib/cloudflare-warp ] && _warp_left="$_warp_left /var/lib/cloudflare-warp"
                        [ -e /etc/cloudflare-warp ] && _warp_left="$_warp_left /etc/cloudflare-warp"
                        for _svc in warp-svc warp-go wg-quick@wgcf; do
                            systemctl is-active --quiet "$_svc" 2>/dev/null && _warp_left="$_warp_left $_svc(在跑)"
                        done
                        pgrep -x warp-svc >/dev/null 2>&1 && _warp_left="$_warp_left warp-svc"
                        pgrep -x warp-go >/dev/null 2>&1 && _warp_left="$_warp_left warp-go"
                        for _iface in CloudflareWARP wgcf warp; do
                            ip link show "$_iface" >/dev/null 2>&1 && _warp_left="$_warp_left 网卡 $_iface"
                        done
                        _native_warp_on && _warp_left="$_warp_left 原生WARP(去vx关)"
                        if [ -z "$_warp_left" ]; then
                            echo -e "${green}✅ WARP 已卸净${plain}"
                        else
                            echo -e "${yellow}⚠️ 未卸净:$_warp_left 。处理后重进 9-3${plain}"
                        fi
                    else
                        echo -e "${yellow}已取消。${plain}"
                    fi
                    read -p "👉 回车继续"
                    ;;
                0) break ;;
                *) echo -e "\n${red}❌ 无效。${plain}"; sleep 1 ;;
            esac
        done
        ;;
     10) 
        echo -e "\n${red}⚠️ 警告：将重启整台 VPS！${plain}\n${yellow}SSH 将断，1-2 分钟后重连${plain}"; vk_read c "整机重启？(y/n，0返回): " || continue
        if [[ "$c" == "y" || "$c" == "Y" ]]; then reboot; else echo -e "${yellow}已取消${plain}"; fi
        ;;
    11)
        while true; do
        echo -e "\n${blue}=== 🎬 流媒体/AI 检测 (VeloxUnlock) ===${plain}\n${cyan}📡 测代理...${plain}"
        require_deps curl
        command -v ss >/dev/null 2>&1 || echo -e "${yellow}⚠️ 无 ss，WARP 端口测不到；没测到≠没开${plain}"
        detect_warp
        proxy_port="$DETECTED_PROXY_PORT"
        warp_iface="$DETECTED_WARP_IFACE"
        if [[ -n "$proxy_port" ]]; then
            echo -e "\n${yellow}💡 WARP 代理端口 $proxy_port，可对比出口${plain}"
        elif [[ -n "$warp_iface" ]]; then
            echo -e "\n${yellow}💡 WARP 网卡 $warp_iface，只能测当前出口${plain}"
        else
            echo -e "\n${yellow}>>> 无 WARP，只测原生${plain}"
        fi
        echo -e "  ${green}1.${plain} 🌍 原生检测 (IPv4)\n  ${cyan}2.${plain} 🎯 原生 vs WARP (IPv4)\n  ${green}3.${plain} 🌍 原生检测 (IPv6)\n  ${cyan}4.${plain} 🎯 原生 vs WARP (IPv6)\n  ${yellow}0.${plain} 🔙 返回"; read -p "👉 选 [0-4]，回车=1: " test_choice
        case "${test_choice:-1}" in
            0) break ;;
            1) run_unlock_test --preset all -m 4 ;;
            3) run_unlock_test --preset all -m 6 ;;
            2|4)
                if [[ -z "$proxy_port" ]]; then
                    echo -e "\n${red}❌ 无 WARP 端口，不能对比。开 WARP 或选 1/3${plain}"; read -p "👉 回车返回"; continue
                fi
                _m=4; [ "$test_choice" = 4 ] && _m=6
                run_unlock_test --preset all -m "$_m" --socks5 "socks5h://127.0.0.1:$proxy_port" --compare
                ;;
            *) echo -e "\n${red}❌ 输入 0 到 4。${plain}"; sleep 1; continue ;;
        esac
        echo -e "\n${yellow}------------------------------------------${plain}"; read -p "👉 测完，回车返回" < /dev/tty
        done
        ;;
    12)
        echo -e "\n${blue}=== 🛡️ IP 纯净度 ===${plain}\n${yellow}检测中...${plain}\n"
        require_deps curl jq
        VPS_IP=$(curl -s4 --connect-timeout 3 --max-time 5 https://api.ipify.org 2>/dev/null | tr -d '[:space:]')
        vk_valid_ipv4 "$VPS_IP" || VPS_IP=$(curl -s4 --connect-timeout 3 --max-time 5 https://ip.gs 2>/dev/null | tr -d '[:space:]')
        vk_valid_ipv4 "$VPS_IP" || VPS_IP=""
        if [ -n "$VPS_IP" ]; then
            echo -e "🌍 出站 IP: ${cyan}${VPS_IP}${plain}\n\n${cyan}--- 🌐 IP-API ---${plain}"
            JSON_DATA=$(curl -sL --connect-timeout 3 --max-time 8 "http://ip-api.com/json/$VPS_IP?lang=zh-CN&fields=status,message,country,regionName,city,isp,org,as,mobile,proxy,hosting" 2>/dev/null)
            JSON_RC=$?
            if [ "$JSON_RC" -eq 0 ] && echo "$JSON_DATA" | jq -e '.status == "success" and (.mobile|type=="boolean") and (.proxy|type=="boolean") and (.hosting|type=="boolean")' >/dev/null 2>&1; then
                echo -e "  🔹 国家      : $(echo "$JSON_DATA" | jq -r '.country')\n  🔹 省/州        : $(echo "$JSON_DATA" | jq -r '.regionName')\n  🔹 城市           : $(echo "$JSON_DATA" | jq -r '.city')\n  🔹 ISP     : $(echo "$JSON_DATA" | jq -r '.isp')\n  🔹 机构       : $(echo "$JSON_DATA" | jq -r '.org')\n  🔹 ASN         : $(echo "$JSON_DATA" | jq -r '.as')"
                is_mobile=$(echo "$JSON_DATA" | jq -r '.mobile')
                is_proxy=$(echo "$JSON_DATA" | jq -r '.proxy')
                is_hosting=$(echo "$JSON_DATA" | jq -r '.hosting')
                echo -e "  🔹 移动 : $( [ "$is_mobile" == "true" ] && echo "\033[1;33m是\033[0m" || echo "否" )\n  🔹 代理标记   : $( [ "$is_proxy" == "true" ] && echo "\033[1;31m是(高风险)\033[0m" || echo "\033[1;32m否(干净)\033[0m" )\n  🔹 机房 IP        : $( [ "$is_hosting" == "true" ] && echo "\033[1;33m是 (Hosting)\033[0m" || echo "\033[1;32m否(家宽)\033[0m" )"
            else
                echo -e "${yellow}⚠️ IP-API 测不到，未判定，不当家宽。稍后重测${plain}"
            fi
            echo -e "\n${cyan}--- 🏢 IPinfo ---${plain}"
            IPINFO_ORG=$(curl -s4 --connect-timeout 3 --max-time 5 "https://ipinfo.io/$VPS_IP/org" 2>/dev/null | tr -d '\r')
            case "$IPINFO_ORG" in ''|'{'*|*'error'*|*'Error'*) IPINFO_ORG="测不到" ;; esac
            echo -e "  🔹 归属       : ${yellow}${IPINFO_ORG}${plain}\n${green}💡 说明：${plain}家宽解锁好；机房易验证码；被标代理建议套 WARP\n\n🔗 ${cyan}Scamalytics 欺诈分: ${plain}\033[4;34mhttps://scamalytics.com/ip/$VPS_IP\033[0m"
        else
            echo -e "${red}❌ 拿不到公网 IPv4，未判定。查网络重测${plain}"
        fi
        echo -e "\n${yellow}------------------------------------------${plain}"; vk_read _vk_pause "👉 回车/0返回..."; ;;
          13)
                    while true; do
                        clear
                        echo -e "\n${blue}=== 🛰️ 线路检测 (NextTrace) ===${plain}\n${yellow}💡 静态工具；没装先问，装后留用${plain}\n${cyan}--------------------------------------------------------${plain}"
                        ensure_nexttrace() {
                            if command -v nexttrace >/dev/null 2>&1; then return 0; fi
                            echo -e "\n${yellow}⚠️ 无 NextTrace。${plain}\n${yellow}官方脚本安装: ${plain}curl -sL https://nxtrace.org/nt | bash"; read -p " 👉 自动安装？(y/n): " _nt_install
                            if [[ "${_nt_install,,}" != "y" ]]; then
                                echo -e "${yellow}已取消${plain}"
                                return 1
                            fi
                            echo -e "${cyan}⏳ 装 NextTrace...${plain}"
                            if fetch_script https://nxtrace.org/nt; then
                                hash -r 2>/dev/null
                                export PATH="$PATH:/usr/local/bin:/usr/bin"
                                if command -v nexttrace >/dev/null 2>&1; then
                                    echo -e "${green}✅ 装好${plain}"
                                    return 0
                                fi
                            fi
                            echo -e "${red}❌ 安装失败，查网络重试${plain}"
                            return 1
                        }
                        run_fast_trace() {
                            local _fifo _stage=1 _line _rc _cancelled=0 _timed_out=0
                            _fifo=$(mktemp -u /tmp/velkeep-nt.XXXXXX) || return 1
                            mkfifo "$_fifo" || return 1
                            _NT_INTERRUPTED=0
                            trap '_NT_INTERRUPTED=1; [ -n "${_NT_PID:-}" ] && { kill -9 -- -"$_NT_PID" 2>/dev/null; kill -9 "$_NT_PID" 2>/dev/null; }' INT
                            setsid nexttrace --fast-trace < "$_fifo" &
                            _NT_PID=$!
                            exec 3>"$_fifo"
                            echo -e "${red}👉 输 0/Ctrl+C 返回${plain}"
                            while kill -0 "$_NT_PID" 2>/dev/null; do
                                if ! IFS= read -r _line; then
                                    _cancelled=1
                                    kill -9 -- -"$_NT_PID" 2>/dev/null; kill -9 "$_NT_PID" 2>/dev/null
                                    break
                                fi
                                [ "$_NT_INTERRUPTED" = 1 ] && break
                                if ! kill -0 "$_NT_PID" 2>/dev/null; then break; fi
                                _line=$(echo "$_line" | tr -d '[:space:]')
                                [ -z "$_line" ] && continue
                                if [ "$_line" = "0" ]; then
                                    _cancelled=1
                                    echo -e "${yellow}已返回${plain}"
                                    kill -9 -- -"$_NT_PID" 2>/dev/null; kill -9 "$_NT_PID" 2>/dev/null
                                    break
                                fi
                                if [ "$_stage" = 1 ] && ! [[ "$_line" =~ ^[12]$ ]]; then
                                    echo -e "${red}❌ IP 类型输 1/2，0 返回，重输：${plain}"; continue
                                fi
                                if [ "$_stage" = 2 ] && ! [[ "$_line" =~ ^[1-6]$ ]]; then
                                    echo -e "${red}❌ ISP 输编号，0 返回，重输：${plain}"
                                    continue
                                fi
                                printf '%s\n' "$_line" >&3
                                _stage=$((_stage + 1))
                                [ "$_stage" -gt 2 ] && break
                            done
                            local _i=0
                            while [ "$_cancelled" != 1 ] && kill -0 "$_NT_PID" 2>/dev/null && [ "$_i" -lt 1800 ]; do
                                [ "$_NT_INTERRUPTED" = 1 ] && break
                                sleep 0.1; _i=$((_i + 1))
                            done
                            { [ "$_cancelled" = 1 ] || [ "$_NT_INTERRUPTED" = 1 ]; } && wait "$_NT_PID" 2>/dev/null
                            if kill -0 "$_NT_PID" 2>/dev/null; then
                                if [ "$_NT_INTERRUPTED" != 1 ] && [ "$_cancelled" != 1 ]; then _timed_out=1; fi
                                kill -9 -- -"$_NT_PID" 2>/dev/null; kill -9 "$_NT_PID" 2>/dev/null
                                local _j=0
                                while kill -0 "$_NT_PID" 2>/dev/null && [ "$_j" -lt 30 ]; do sleep 0.1; _j=$((_j + 1)); done
                                kill -9 -- -"$_NT_PID" 2>/dev/null || kill -9 "$_NT_PID" 2>/dev/null
                            fi
                            wait "$_NT_PID" 2>/dev/null; _rc=$?
                            exec 3>&-
                            [ "$_timed_out" = 1 ] && _rc=124
                            { [ "$_cancelled" = 1 ] || [ "$_NT_INTERRUPTED" = 1 ]; } && _rc=130
                            trap vk_on_int INT
                            rm -f "$_fifo"
                            _NT_PID=""
                            [ "$_NT_INTERRUPTED" = 1 ] && echo -e "\n${yellow}已中断${plain}"
                            [ "$_timed_out" = 1 ] && echo -e "\n${yellow}⏱️ 超 180 秒已停，结果不全${plain}"
                            return $_rc
                        }
                        run_nexttrace() {
                            local _rc
                            _NT_INTERRUPTED=0
                            trap '_NT_INTERRUPTED=1' INT
                            nexttrace "$@"; _rc=$?
                            trap vk_on_int INT
                            if [ "$_NT_INTERRUPTED" = 1 ]; then echo -e "\n${yellow}已中断${plain}"; return 130; fi
                            return $_rc
                        }
                        CLIENT_IP=$(who am i | awk '{print $NF}' | tr -d '()')
                        [[ -z "$CLIENT_IP" ]] && CLIENT_IP=$(echo "${SSH_CLIENT:-}" | awk '{print $1}')
                        VPS_IP=$(curl -4 -fsS --max-time 3 https://ifconfig.me 2>/dev/null || echo "VPS IP")
                        echo -e "  📡 本地 IP (SSH): ${cyan}${CLIENT_IP:-未检测到}${plain}\n  🖥️  VPS IP: ${cyan}${VPS_IP}${plain}\n${cyan}--------------------------------------------------------${plain}\n  ${green}1.${plain} 🌐 回程扫描（->国内三网）"
                        if [ -n "$CLIENT_IP" ]; then
                            echo -e "  ${green}2.${plain} 🎯 回程到本机"
                        else
                            echo -e "  ${yellow}2.${plain} 🎯 回程到本机 (${red}无本地 IP，选 3 手输${plain})"
                        fi
                        echo -e "  ${green}3.${plain} 📍 手动测路由\n  ${purple}0.${plain} 🔙 返回\n${cyan}--------------------------------------------------------${plain}"; read -p " 👉 选 [0-3]: " trace_choice
                        case $trace_choice in
                            1)
                                ensure_nexttrace || { read -p "👉 回车返回"; continue; }
                                echo -e "\n${cyan}扫描中...${plain}\n${yellow}亚洲机回国勿绕美，美西勿绕欧；CN2/AS4809、联通/AS9929、移动/AS58807 优质${plain}"
                                run_fast_trace; _trace_rc=$?
                                if [ "$_trace_rc" -eq 0 ]; then echo -e "\n${green}✅ 扫描完${plain}"
                                elif [ "$_trace_rc" -eq 130 ]; then echo -e "\n${yellow}扫描中断，未测完${plain}"
                                elif [ "$_trace_rc" -eq 124 ]; then echo -e "\n${red}❌ 扫描超时，结果不全${plain}"
                                else echo -e "\n${red}❌ 扫描失败（= $_trace_rc）${plain}"; fi
                                read -p "👉 回车返回"
                                continue
                                ;;
                            2)
                                if [ -z "$CLIENT_IP" ]; then
                                    echo -e "${red}❌ 无 SSH IP，选 3 手输${plain}"; read -p "👉 回车返回"
                                    continue
                                fi
                                ensure_nexttrace || { read -p "👉 回车返回"; continue; }
                                echo -e "\n${cyan}=== 回程 VPS -> ${CLIENT_IP} ===${plain}\n${yellow}亚洲机回国勿绕美，美西勿绕欧；CN2/AS4809、联通/AS9929、移动/AS58807 优质${plain}"
                                run_nexttrace "$CLIENT_IP"; _trace_rc=$?
                                if [ "$_trace_rc" -eq 0 ]; then echo -e "\n${green}✅ 测完${plain}"
                                elif [ "$_trace_rc" -eq 130 ]; then echo -e "\n${yellow}追踪中断，未测完${plain}"
                                else echo -e "\n${red}❌ 追踪失败（= $_trace_rc）${plain}"; fi
                                read -p "👉 回车返回"
                                continue
                                ;;
                            3)
                                ensure_nexttrace || { read -p "👉 回车返回"; continue; }
                                echo -e "\n${cyan}=== 📍 手动测路由 ===${plain}\n${purple}📌 路由非对称，测 VPS 出向${plain}\n${red}❌ 勿填本 VPS IP！${plain}\n${cyan}--------------------------------------------------------${plain}\n${yellow}❓ 测本机->VPS 去程？${plain}\n${yellow}👉 本机执行：${plain}\n   💻 Windows (CMD/PowerShell) :  ${green}tracert -d ${VPS_IP}${plain}\n   🍎 macOS/Linux       :  ${green}traceroute -n ${VPS_IP}${plain}\n${cyan}--------------------------------------------------------${plain}"; read -p " 📡 目标 IP（0/回车取消）: " target_ip
                                target_ip=$(echo "$target_ip" | tr -d '[:space:]')
                                if [ -z "$target_ip" ] || [ "$target_ip" = "0" ]; then
                                    echo -e "${yellow}已取消${plain}"; read -p "👉 回车返回"
                                    continue
                                fi
                                if ! [[ "$target_ip" =~ ^[0-9a-fA-F:.]+$ ]]; then
                                    echo -e "${red}❌ IP 格式不对${plain}"; read -p "👉 回车返回"
                                    continue
                                fi
                                echo -e "\n${cyan}追踪 VPS -> $target_ip ...${plain}\n"
                                run_nexttrace "$target_ip"; _trace_rc=$?
                                if [ "$_trace_rc" -eq 0 ]; then echo -e "\n${green}✅ 测完${plain}"
                                elif [ "$_trace_rc" -eq 130 ]; then echo -e "\n${yellow}追踪中断，未测完${plain}"
                                else echo -e "\n${red}❌ 追踪失败（= $_trace_rc）${plain}"; fi
                                read -p "👉 回车返回"
                                continue
                                ;;
                            0)
                                break
                                ;;
                            *)
                                echo -e "${red}❌ 输 0-3${plain}"; sleep 1
                                ;;
                        esac
                    done
                    ;;
       14)
            while true; do
                echo -e "\n${blue}=== 🚨 Telegram 报警 ===${plain}"
                TG_CONF="/etc/velkeep_tg.conf"
                GLOBAL_TG_TOKEN=""; GLOBAL_TG_CHATID=""
                if [ -f "$TG_CONF" ]; then source "$TG_CONF" 2>/dev/null; fi
                if valid_tg_token "${GLOBAL_TG_TOKEN:-}" && valid_tg_chatid "${GLOBAL_TG_CHATID:-}"; then
                    TG_CRED_STAT="${green}已配置 ✅${plain}"
                elif [ -f "$TG_CONF" ]; then
                    TG_CRED_STAT="${yellow}凭证不全/格式错 ⚠️${plain}"
                else
                    TG_CRED_STAT="${yellow}未配置 ⚠️${plain}"
                fi
                _alert_script=0; _alert_hook=0
                [ -x "/usr/local/bin/ssh_tg_alert.sh" ] && _alert_script=1
                if grep -qs "ssh_tg_alert.sh" /etc/profile.d/velkeep-ssh-alert.sh /etc/profile /etc/bash.bashrc 2>/dev/null; then _alert_hook=1; fi
                if [ "$_alert_script" -eq 1 ] && [ "$_alert_hook" -eq 1 ]; then
                    ALERT_STAT="${green}已部署 ✅${plain}"
                elif [ "$_alert_script" -eq 1 ]; then
                    ALERT_STAT="${yellow}钩子没了，不触发 ⚠️ (选 1 重部署)${plain}"
                elif [ "$_alert_hook" -eq 1 ]; then
                    ALERT_STAT="${yellow}脚本没了，不触发 ⚠️ (选 1 重部署)${plain}"
                else
                    ALERT_STAT="${yellow}未部署 ⚠️${plain}"
                fi
                _boot_script=0; _boot_enabled=0
                [ -x "/usr/local/bin/tg_boot_alert.sh" ] && _boot_script=1
                systemctl is-enabled --quiet tg_boot_alert.service 2>/dev/null && _boot_enabled=1
                if [ "$_boot_script" -eq 1 ] && [ "$_boot_enabled" -eq 1 ]; then
                    BOOT_STAT="${green}已部署 ✅${plain}"
                elif [ "$_boot_script" -eq 1 ]; then
                    BOOT_STAT="${yellow}服务未启用，重启不发 ⚠️ (选 1 重部署)${plain}"
                elif [ "$_boot_enabled" -eq 1 ]; then
                    BOOT_STAT="${yellow}脚本没了，重启不发 ⚠️ (选 1 重部署)${plain}"
                else
                    BOOT_STAT="${yellow}未部署 ⚠️${plain}"
                fi
                P_CRON=$(crontab -l 2>/dev/null | grep "velkeep_pulse_alert.sh" | grep -v '^#' | head -n 1)
                if [ -n "$P_CRON" ] && [ -x "/usr/local/bin/velkeep_pulse_alert.sh" ]; then
                    P_MIN_RAW=$(echo "$P_CRON" | awk '{print $1}')
                    P_HOUR_RAW=$(echo "$P_CRON" | awk '{print $2}')
                    if [[ "$P_MIN_RAW" =~ ^[0-9]+$ && "$P_HOUR_RAW" =~ ^[0-9]+$ ]]; then
                        if crontab -l 2>/dev/null | grep -qx "# velkeep-pulse-tz-begin"; then
                            PULSE_STAT="${green}运行中 ✅ (台北 $(printf '%02d:%02d' "$((10#$P_HOUR_RAW))" "$((10#$P_MIN_RAW))")播报)${plain}"
                        else
                            _p_taipei=$(vk_sys_hm_to_taipei "$P_HOUR_RAW" "$P_MIN_RAW")
                            PULSE_STAT="${yellow}运行中 ⚠️ (旧版，台北约 ${_p_taipei:-?}播报；选 2 重部署)${plain}"
                        fi
                    else
                        PULSE_STAT="${yellow}定时格式错 ⚠️ (选 2 重部署)${plain}"
                    fi
                elif [ -n "$P_CRON" ]; then
                    PULSE_STAT="${yellow}脚本没了/不可执行，不播报 ⚠️ (选 2 重部署)${plain}"
                elif [ -x "/usr/local/bin/velkeep_pulse_alert.sh" ]; then
                    PULSE_STAT="${yellow}定时没了，不播报 ⚠️ (选 2 重部署)${plain}"
                else
                    PULSE_STAT="${yellow}未部署 ⚠️${plain}"
                fi
                W_CRON=$(crontab -l 2>/dev/null | grep "velkeep_watchdog.sh" | grep -v '^#' | head -n 1)
                if [ -n "$W_CRON" ] && [ -x "/usr/local/bin/velkeep_watchdog.sh" ]; then
                    WATCHDOG_STAT="${green}运行中 ✅${plain}"
                elif [ -n "$W_CRON" ]; then
                    WATCHDOG_STAT="${yellow}脚本没了/不可执行 ⚠️ (选 3 重部署)${plain}"
                elif [ -x "/usr/local/bin/velkeep_watchdog.sh" ]; then
                    WATCHDOG_STAT="${yellow}定时没了 ⚠️ (选 3 重部署)${plain}"
                else
                    WATCHDOG_STAT="${yellow}未部署 ⚠️${plain}"
                fi
                echo -e "  TG凭证: $TG_CRED_STAT | SSH报警: $ALERT_STAT | 开机: $BOOT_STAT\n  日报: $PULSE_STAT | 掉线: $WATCHDOG_STAT\n  ${green}1.${plain} 🚀 部署/重置 SSH+开机报警\n  ${cyan}2.${plain} 📊 部署/重置日报\n  ${yellow}3.${plain} ⚡ 部署/重置掉线监控\n  ${red}4.${plain} 🗑️ 卸报警/日报/监控\n  ${purple}5.${plain} ⚙️ TG 凭证管理\n      ${yellow}└─ 改/删凭证${plain}\n  ${green}6.${plain} ✉️ 手动测试发送\n  ${cyan}0.${plain} 🔙 返回\n${cyan}----------------------------------------------------------------------${plain}"; read -p "👉 选 [0-6]: " tg_main_choice
                case "$tg_main_choice" in
                    1)
                        require_deps curl jq
                        if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${yellow}⚠️ 无全局 TG 凭证${plain}"
                            vk_read_secret tg_token "👉 TG Bot Token（不显示）: "
                            read -p "👉 TG Chat ID: " tg_chatid
                            if [[ -z "$tg_token" || -z "$tg_chatid" ]]; then
                                echo -e "${red}❌ 输入为空，已取消部署。${plain}"; read -p "👉 回车继续"; continue
                            fi
                            if ! valid_tg_token "$tg_token" || ! valid_tg_chatid "$tg_chatid"; then
                                tg_format_hint; read -p "👉 回车继续"; continue
                            fi
                            echo -e "\n${cyan}向 Telegram 验证凭证...${plain}"
                            tg_check=$(curl -s4m5 "https://api.telegram.org/bot${tg_token}/getMe" || echo "failed")
                            if ! echo "$tg_check" | grep -q '"ok":true'; then
                                echo -e "${red}❌ 验证失败：Token 错/连不上，未写入${plain}"; read -p "👉 回车继续"; continue
                            fi
                            echo -e "${green}✅ 验证通过${plain}"
                            write_tg_conf "$tg_token" "$tg_chatid" "$TG_CONF"
                            chmod 600 "$TG_CONF"
                            GLOBAL_TG_TOKEN="$tg_token"
                            GLOBAL_TG_CHATID="$tg_chatid"
                        else
                            echo -e "\n${green}✅ 已有凭证，复用${plain}"
                        fi
                        echo -e "${cyan}写 SSH/开机报警...${plain}"
                        cat << 'EOF2' > /usr/local/bin/ssh_tg_alert.sh
#!/bin/bash
if [ -n "$SUDO_USER" ]; then
    _gp=$(awk '/^PPid:/{print $2}' "/proc/$PPID/status" 2>/dev/null)
    _real=$(tr '\0' '\n' < "/proc/$_gp/environ" 2>/dev/null | sed -n 's/^SSH_CLIENT=//p' | head -n 1)
    [ -n "$_real" ] && SSH_CLIENT="$_real"
fi
[ -n "$SSH_CLIENT" ] || exit 0
[ -r /etc/velkeep_tg.conf ] || exit 0
source /etc/velkeep_tg.conf
if [ -z "$TG_ALERT_TRIGGERED" ]; then
    export TG_ALERT_TRIGGERED=1
    USER_IP=$(echo $SSH_CLIENT | awk '{print $1}')
    echo "$USER_IP" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}$|^[0-9a-fA-F:]+$' || exit 0
    if [ -n "$USER_IP" ]; then
        GEO_INFO=$(curl -s4m3 "http://ip-api.com/line/$USER_IP?lang=zh-CN&fields=country,city,isp" | tr '\n' ' ' | sed 's/ $//')
        [ -z "$GEO_INFO" ] && GEO_INFO="未知/超时"
        MSG="🚨 <b>[Velkeep SSH 登录]</b>
Sir，<code>$(hostname)</code> 已登录
👉 <b>来源:</b> <code>$USER_IP</code>
🌍 <b>归属:</b> $GEO_INFO
⏰ <b>台北时间:</b> $(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')"
        MAIN_IF=$(ip -4 route ls | grep default | grep -v tun | grep -v warp | grep -v wg | awk '{print $5}' | head -n 1)
        if [ -n "$MAIN_IF" ]; then
            curl --interface "$MAIN_IF" -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" --data-urlencode chat_id="${GLOBAL_TG_CHATID}" --data-urlencode text="$MSG" -d parse_mode="HTML" > /dev/null 2>&1 &
        else
            curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" --data-urlencode chat_id="${GLOBAL_TG_CHATID}" --data-urlencode text="$MSG" -d parse_mode="HTML" > /dev/null 2>&1 &
        fi
    fi
fi
EOF2
                        chown root:root /usr/local/bin/ssh_tg_alert.sh; chmod 755 /usr/local/bin/ssh_tg_alert.sh
                        sed -i '/ssh_tg_alert.sh/d' /etc/profile /etc/bash.bashrc
                        mkdir -p /etc/profile.d
                        if command -v sudo >/dev/null 2>&1; then
                            mkdir -p /etc/sudoers.d
                            _sd_tmp=$(mktemp /etc/sudoers.d/.velkeep-ssh-alert.XXXXXX 2>/dev/null)
                            if [ -n "$_sd_tmp" ] && printf '%s\n' 'Defaults!/usr/local/bin/ssh_tg_alert.sh env_keep += "SSH_CLIENT"' 'ALL ALL=(root) NOPASSWD: /usr/local/bin/ssh_tg_alert.sh ""' > "$_sd_tmp" && chown root:root "$_sd_tmp" && chmod 440 "$_sd_tmp" && { ! command -v visudo >/dev/null 2>&1 || visudo -c -f "$_sd_tmp" >/dev/null 2>&1; } && mv -f "$_sd_tmp" /etc/sudoers.d/velkeep-ssh-alert; then
                                echo -e "${green}✅ 普通用户登录报警已授权（只准跑报警脚本，凭证仍600）${plain}"
                            else
                                [ -n "$_sd_tmp" ] && rm -f "$_sd_tmp"
                                echo -e "${yellow}⚠️ sudoers写入失败，普通用户登录可能不报警，root登录不受影响${plain}"
                            fi
                        fi
                        cat << 'EOF_HOOK' > /etc/profile.d/velkeep-ssh-alert.sh
if [ -n "$SSH_CLIENT" ] && [ -z "$TG_ALERT_TRIGGERED" ]; then
    export TG_ALERT_TRIGGERED=1
    if [ "$(id -u)" -eq 0 ]; then
        env -u TG_ALERT_TRIGGERED /usr/local/bin/ssh_tg_alert.sh >/dev/null 2>&1 &
    elif command -v sudo >/dev/null 2>&1; then
        sudo -n /usr/local/bin/ssh_tg_alert.sh >/dev/null 2>&1 &
    else
        env -u TG_ALERT_TRIGGERED /usr/local/bin/ssh_tg_alert.sh >/dev/null 2>&1 &
    fi
fi
EOF_HOOK
                        chown root:root /etc/profile.d/velkeep-ssh-alert.sh; chmod 644 /etc/profile.d/velkeep-ssh-alert.sh
                        cat << 'EOF2' > /usr/local/bin/tg_boot_alert.sh
#!/bin/bash
source /etc/velkeep_tg.conf
export TZ="Asia/Taipei"
sleep 30
if timeout 5 systemctl is-active --quiet sing-box 2>/dev/null || pgrep -x "sing-box" >/dev/null 2>&1; then SB_STAT="运行中 ✅"; else SB_STAT="未运行/未安装 ⚠️"; fi
if timeout 5 systemctl is-active --quiet xray 2>/dev/null || pgrep -x "xray" >/dev/null 2>&1 || pgrep -x "aegis-xray" >/dev/null 2>&1 ; then XR_STAT="运行中 ✅"; else XR_STAT="未运行/未安装 ⚠️"; fi
ARGO_STAT="未运行/无自启 ⚠️"
if timeout 5 systemctl is-active --quiet cloudflared 2>/dev/null || timeout 5 systemctl is-active --quiet velkeep-argo 2>/dev/null || timeout 5 systemctl is-active --quiet argo 2>/dev/null; then
    ARGO_STAT="运行中 ✅"
else
    for _apid in $(pgrep -x cloudflared 2>/dev/null); do
        if ! grep -qE 'docker|containerd|kubepods|libpod' /proc/$_apid/cgroup 2>/dev/null \
           && ! tr '\0' ' ' < /proc/$_apid/cmdline 2>/dev/null | grep -qE '/run/secrets/cf_tunnel'; then
            ARGO_STAT="运行中 ✅"
            break
        fi
    done
fi
if pgrep -x "mihomo" >/dev/null 2>&1 || pgrep -x "clash-meta" >/dev/null 2>&1; then MH_STAT="运行中 ✅"; elif command -v mihomo >/dev/null 2>&1 || [ -f /usr/local/bin/mihomo ] || [ -f /usr/local/bin/clash-meta ]; then MH_STAT="未运行 ⚠️"; else MH_STAT="未安装 ⚠️"; fi
if timeout 5 systemctl is-active --quiet warp-go 2>/dev/null || timeout 5 systemctl is-active --quiet wg-quick@wgcf 2>/dev/null || timeout 5 systemctl is-active --quiet warp-svc 2>/dev/null || ip link show CloudflareWARP >/dev/null 2>&1 || ip link show wgcf >/dev/null 2>&1 || ip link show wg0 >/dev/null 2>&1 || ip link show warp >/dev/null 2>&1 || { timeout 5 systemctl is-active --quiet vx-core.service 2>/dev/null && grep -q '"warp-ep"' /etc/vx_vne/config.json 2>/dev/null; } || ss -nlt 2>/dev/null | grep -qE '127\.0\.0\.1:40000\b'; then WARP_STAT="已就绪 ✅"; else WARP_STAT="没开/未安装 ⚠️"; fi
MSG="🟢 <b>[Velkeep 已恢复]</b>
Sir，<code>$(hostname)</code> 已重启连网
📊 <b>核心</b>
🚀 Sing-box : $SB_STAT
🛸 Xray     : $XR_STAT
⚔️ Mihomo   : $MH_STAT
🚇 Argo: $ARGO_STAT
🛡️ WARP: $WARP_STAT
⏰ 台北时间: $(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')"
MAIN_IF=$(ip -4 route ls | grep default | grep -v tun | grep -v warp | grep -v wg | awk '{print $5}' | head -n 1)
for _try in 1 2 3; do
    if [ -n "$MAIN_IF" ]; then _resp=$(curl --interface "$MAIN_IF" -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" --data-urlencode chat_id="${GLOBAL_TG_CHATID}" --data-urlencode text="$MSG" -d parse_mode="HTML" 2>/dev/null)
    else _resp=$(curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" --data-urlencode chat_id="${GLOBAL_TG_CHATID}" --data-urlencode text="$MSG" -d parse_mode="HTML" 2>/dev/null); fi
    echo "$_resp" | grep -q '"ok":true' && break
    [ "$_try" -lt 3 ] && sleep 10
done
EOF2
                        chmod +x /usr/local/bin/tg_boot_alert.sh
                        cat << EOF3 > /etc/systemd/system/tg_boot_alert.service
[Unit]
Description=Telegram Boot Alert
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/bin/tg_boot_alert.sh
[Install]
WantedBy=multi-user.target
EOF3
                        systemctl daemon-reload; systemctl enable tg_boot_alert.service > /dev/null 2>&1
                        if [ -x /usr/local/bin/ssh_tg_alert.sh ] && grep -qs "ssh_tg_alert.sh" /etc/profile.d/velkeep-ssh-alert.sh && [ -x /usr/local/bin/tg_boot_alert.sh ] && systemctl is-enabled --quiet tg_boot_alert.service 2>/dev/null; then
                            echo -e "\n${green}✅ TG 报警部署成功${plain}"
                        else
                            echo -e "\n${yellow}⚠️ 验不过：钩子 $(grep -qs ssh_tg_alert.sh /etc/profile.d/velkeep-ssh-alert.sh && echo 在 || echo 无) / 开机服务 $(systemctl is-enabled tg_boot_alert.service 2>/dev/null || echo 未启用)。查后选 1 重部署${plain}"
                        fi
                        read -p "👉 回车继续"
                        ;;
                    2)
                        if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${red}❌ 先选 5/1 配 TG 凭证${plain}"; read -p "👉 回车继续"; continue
                        fi
                        echo -e "\n${yellow}💡 台北时间，24 小时制${plain}"
                        _pulse_line=$(crontab -l 2>/dev/null | grep 'velkeep_pulse_alert' | grep -v '^#' | head -n 1)
                        DEF_H=$(echo "$_pulse_line" | awk '{print $2}'); DEF_M=$(echo "$_pulse_line" | awk '{print $1}')
                        if [[ "$DEF_H" =~ ^[0-9]+$ && "$DEF_M" =~ ^[0-9]+$ ]] && ! crontab -l 2>/dev/null | grep -qx "# velkeep-pulse-tz-begin"; then
                            _def_taipei=$(vk_sys_hm_to_taipei "$DEF_H" "$DEF_M")
                            if [ -n "$_def_taipei" ]; then DEF_H=$((10#${_def_taipei%%:*})); DEF_M=$((10#${_def_taipei##*:})); fi
                        fi
                        [[ "$DEF_H" =~ ^[0-9]+$ ]] || DEF_H=8; [[ "$DEF_M" =~ ^[0-9]+$ ]] || DEF_M=15
                        read -p "👉 小时 0-23 [回车=$DEF_H]: " p_hour
                        p_hour=${p_hour:-$DEF_H}
                        read -p "👉 分钟 0-59 [回车=$DEF_M]: " p_min
                        p_min=${p_min:-$DEF_M}
                        if ! [[ "$p_hour" =~ ^[0-9]+$ && "$p_min" =~ ^[0-9]+$ ]] || [ "$p_hour" -lt 0 ] || [ "$p_hour" -gt 23 ] || [ "$p_min" -lt 0 ] || [ "$p_min" -gt 59 ]; then
                            echo -e "${red}❌ 时间格式不对${plain}"; read -p "👉 回车继续"; continue
                        fi
                        p_hour=$((10#$p_hour)); p_min=$((10#$p_min))
                        echo -e "${cyan}生成日报...${plain}"
                        cat << 'EOF_P' > /usr/local/bin/velkeep_pulse_alert.sh
#!/bin/bash
source /etc/velkeep_tg.conf
export TZ="Asia/Taipei"
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
core_radar() {
    local core_name=$1 aliases="" units="" paths="" a u path
    case "$core_name" in
        sing-box) aliases="sing-box"; units="vx-core sing-box s-box"; paths="/etc/s-box/sing-box /usr/local/bin/sing-box" ;;
        xray) aliases="xray aegis-xray"; units="xray x-ui 3x-ui"; paths="/usr/local/x-ui/bin/xray-linux-amd64 /usr/local/x-ui/bin/xray /usr/local/bin/aegis-xray /usr/local/bin/xray" ;;
        mihomo) aliases="mihomo clash-meta"; units="mihomo clash-meta clash"; paths="/usr/local/bin/mihomo /usr/local/bin/clash-meta" ;;
        *) aliases="$core_name"; units="$core_name"; paths="/usr/local/bin/$core_name" ;;
    esac
    for a in $aliases; do
        if pgrep -x "$a" >/dev/null 2>&1; then echo "🟢 正常"; return; fi
    done
    for u in $units; do
        if timeout 5 systemctl is-active --quiet "$u" 2>/dev/null; then echo "🟢 正常"; return; fi
    done
    for a in $aliases; do
        command -v "$a" >/dev/null 2>&1 && { echo "🔴 掉线"; return; }
    done
    for path in $paths "/etc/s-box/${core_name}" "/opt/${core_name}/${core_name}" "/root/${core_name}"; do
        [ -f "$path" ] && { echo "🔴 掉线"; return; }
    done
    for u in $units; do
        for _ud in /etc/systemd/system /run/systemd/system /usr/local/lib/systemd/system /usr/lib/systemd/system /lib/systemd/system; do
            if [ -e "$_ud/${u}.service" ] || [ -L "$_ud/${u}.service" ]; then echo "🔴 掉线"; return; fi
        done
    done
    echo "⚪ 未安装"
}
SB_LIVE=$(core_radar "sing-box")
XR_LIVE=$(core_radar "xray")
MH_LIVE=$(core_radar "mihomo")
IP_ADDR=$(curl -s4m3 api.ipify.org || curl -s4m3 icanhazip.com || echo "未知")
UP_TIME=$(uptime -p | sed 's/up //')
LOAD_AVG=$(cat /proc/loadavg | awk '{print $1" "$2" "$3}')
MEM_TOTAL=$(free -h | awk '/Mem:/ {print $2}' | sed 's/i//g')
MEM_USED=$(free -h | awk '/Mem:/ {print $3}' | sed 's/i//g')
MEM_PCT=$(free -m | awk '/Mem:/ {printf "%.0f", $3/$2*100}')
DISK_TOTAL=$(df -h / | awk '/\// {print $2}' | sed 's/i//g')
DISK_USED=$(df -h / | awk '/\// {print $3}' | sed 's/i//g')
DISK_PCT=$(df -h / | awk '/\// {print $5}')
MSG="📊 <b>[Velkeep 每日体检晨报]</b>"$'\n'"--------------------------------------"$'\n'"🖥️ <b>主机:</b> <code>$(hostname)</code>"$'\n'"⏰ <b>台北:</b> $(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')"$'\n'"🌍 <b>IP:</b> <code>${IP_ADDR}</code>"$'\n'"⏱️ <b>存活:</b> ${UP_TIME}"$'\n'"🔥 <b>[系统硬件开销]</b>"$'\n'"⚙️ <b>负载:</b> <code>${LOAD_AVG}</code> (排队指数)"$'\n'"📦 <b>内存:</b> <code>${MEM_USED} / ${MEM_TOTAL} (已用 ${MEM_PCT}%)</code>"$'\n'"💽 <b>磁盘:</b> <code>${DISK_USED} / ${DISK_TOTAL} (已用 ${DISK_PCT})</code>"$'\n'"🛡️ <b>[节点核心存活状态]</b>"$'\n'"🚀 Sing-box : ${SB_LIVE}"$'\n'"🛸 Xray     : ${XR_LIVE}"$'\n'"⚔️ Mihomo   : ${MH_LIVE}"$'\n'"--------------------------------------"$'\n'"<i>(此消息为每日例行存活打卡)</i>"
MAIN_IF=$(ip -4 route ls | grep default | grep -v tun | grep -v warp | grep -v wg | awk '{print $5}' | head -n 1)
if [ -n "$MAIN_IF" ]; then
    curl --interface "$MAIN_IF" -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" > /dev/null 2>&1
else
    curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" > /dev/null 2>&1
fi
EOF_P
                        chmod +x /usr/local/bin/velkeep_pulse_alert.sh
                        _sys_tz=$(vk_system_tz)
                        {
                            crontab -l 2>/dev/null | vk_cron_strip pulse velkeep_pulse_alert.sh
                            echo -e "# velkeep-pulse-tz-begin\nCRON_TZ=Asia/Taipei\n$p_min $p_hour * * * /usr/local/bin/velkeep_pulse_alert.sh"
                            [ -n "$_sys_tz" ] && echo "CRON_TZ=$_sys_tz"
                            echo "# velkeep-pulse-tz-end"
                        } | crontab -; _pulse_cron_rc=${PIPESTATUS[1]}
                        formatted_min=$(printf "%02d" $p_min)
                        if [ "$_pulse_cron_rc" -eq 0 ] && [ -x /usr/local/bin/velkeep_pulse_alert.sh ] && crontab -l 2>/dev/null | grep -q "velkeep_pulse_alert.sh"; then
                            echo -e "\n${green}✅ 已部署：每天台北 ${p_hour}:${formatted_min} 发日报（台北时间）。${plain}"
                        else
                            echo -e "\n${red}❌ 日报部署失败（crontab $_pulse_cron_rc）。${plain}"
                        fi
                        read -p "👉 回车..."
                        ;;
                    3)
                        if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${red}❌ 拦：先配 TG 凭证！${plain}"
                            read -p "👉 回车..."; continue
                        fi
                        cat << 'EOF_WATCH' > /usr/local/bin/velkeep_watchdog.sh
#!/bin/bash
source /etc/velkeep_tg.conf
export TZ="Asia/Taipei"
if command -v flock >/dev/null 2>&1; then exec 9>/tmp/velkeep_watchdog.lock; flock -n 9 || exit 0; fi
check_core() {
    local name="$1" aliases="$2" units="$3" paths="$4" a u path installed=0 running=0
    for a in $aliases; do pgrep -x "$a" >/dev/null 2>&1 && running=1; done
    if [ "$running" -eq 0 ]; then
        for a in $aliases; do command -v "$a" >/dev/null 2>&1 && installed=1; done
        for path in $paths; do [ -f "$path" ] && installed=1; done
        for u in $units; do
            [ -e "/etc/systemd/system/${u}.service" ] || [ -e "/run/systemd/system/${u}.service" ] || [ -e "/usr/lib/systemd/system/${u}.service" ] || [ -e "/lib/systemd/system/${u}.service" ] && installed=1
        done
        [ "$installed" -eq 0 ] && return 0
        for u in $units; do timeout 5 systemctl is-active --quiet "$u" 2>/dev/null && running=1; done
    fi
    local FLAG_FILE="/tmp/${name}_dead.flag" MSG
    if [ "$running" -eq 0 ]; then
        if [ ! -f "$FLAG_FILE" ]; then
            MSG="🚨 <b>[Velkeep 掉线报警]</b>"$'\n'"--------------------------------------"$'\n'"🖥️ <code>$(hostname)</code>"$'\n'"⚠️ <code>${name}</code> 已掉线！"$'\n'"⏰ <b>台北:</b> $(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')"$'\n'"--------------------------------------"$'\n'"<i>Sir，尽快处理！</i>"
            curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" > /dev/null 2>&1
            touch "$FLAG_FILE"
        fi
    else
        if [ -f "$FLAG_FILE" ]; then
            MSG="🟢 <b>[Velkeep 核心恢复]</b>"$'\n'"--------------------------------------"$'\n'"🖥️ <code>$(hostname)</code>"$'\n'"✅ <code>${name}</code> 已恢复！"$'\n'"⏰ <b>台北:</b> $(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')"$'\n'"--------------------------------------"$'\n'"<i>(已恢复)</i>"
            curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" > /dev/null 2>&1
            rm -f "$FLAG_FILE"
        fi
    fi
}
check_core "sing-box" "sing-box" "vx-core sing-box s-box" "/etc/s-box/sing-box /usr/local/bin/sing-box"
check_core "xray" "xray aegis-xray" "xray x-ui 3x-ui" "/usr/local/x-ui/bin/xray-linux-amd64 /usr/local/x-ui/bin/xray /usr/local/bin/aegis-xray /usr/local/bin/xray"
check_core "mihomo" "mihomo clash-meta" "mihomo clash-meta clash" "/usr/local/bin/mihomo /usr/local/bin/clash-meta"
check_core "cloudflared" "cloudflared" "cloudflared velkeep-argo argo vx-argo" "/usr/local/bin/cloudflared"
EOF_WATCH
                        chmod +x /usr/local/bin/velkeep_watchdog.sh
                        crontab -l 2>/dev/null | grep -v "velkeep_watchdog.sh" | crontab -
                        (crontab -l 2>/dev/null; echo "* * * * * /usr/local/bin/velkeep_watchdog.sh") | crontab -; _wd_cron_rc=${PIPESTATUS[1]}
                        if [ "$_wd_cron_rc" -eq 0 ] && [ -x /usr/local/bin/velkeep_watchdog.sh ] && crontab -l 2>/dev/null | grep -q "velkeep_watchdog.sh"; then
                            echo -e "\n${green}✅ 已部署：每分钟查核心，掉线≤1分钟报警。${plain}"
                        else
                            echo -e "\n${red}❌ 掉线监控部署失败（crontab $_wd_cron_rc）。${plain}"
                        fi
                        read -p "👉 回车..."
                        ;;
                    4)
                        if [ ! -f "/usr/local/bin/ssh_tg_alert.sh" ] && [ ! -f "/etc/profile.d/velkeep-ssh-alert.sh" ] && [ ! -f "/usr/local/bin/tg_boot_alert.sh" ] && [ ! -f "/usr/local/bin/velkeep_pulse_alert.sh" ] && [ ! -f "/usr/local/bin/velkeep_watchdog.sh" ] && ! crontab -l 2>/dev/null | grep -qE "velkeep_pulse_alert.sh|velkeep_watchdog.sh|ssh_tg_alert.sh"; then
                            echo -e "\n${yellow}⚠️ 当前无防护，无需卸。${plain}"
                        else
                            echo -e "\n${red}⚠️ 将删：登录报警+钩子（含 profile/bashrc 行）、开机通知、日报/掉线+定时。TG 凭证留。${plain}"
                            read -p "👉 确认卸报警？(y/n) [回车=n]: " _del_alert_confirm
                            if [[ "${_del_alert_confirm,,}" != "y" ]]; then
                                echo -e "${yellow}取消，报警保留。${plain}"
                            else
                                rm -f /usr/local/bin/ssh_tg_alert.sh /etc/profile.d/velkeep-ssh-alert.sh /etc/sudoers.d/velkeep-ssh-alert /usr/local/bin/tg_boot_alert.sh /etc/systemd/system/tg_boot_alert.service /usr/local/bin/velkeep_pulse_alert.sh /usr/local/bin/velkeep_watchdog.sh /tmp/*_dead.flag
                                for _pf in /etc/profile /etc/bash.bashrc; do [ -f "$_pf" ] && sed -i '/ssh_tg_alert.sh/d' "$_pf"; done
                                systemctl disable --now tg_boot_alert.service >/dev/null 2>&1
                                systemctl daemon-reload 2>/dev/null
                                if crontab -l 2>/dev/null | grep -qE "api.telegram.org|velkeep_pulse_alert.sh|velkeep_watchdog.sh|velkeep-pulse-tz"; then
                                    crontab -l 2>/dev/null | vk_cron_strip pulse velkeep_pulse_alert.sh | grep -vE "api.telegram.org|velkeep_watchdog.sh" | crontab -
                                fi
                                _alert_left=""
                                [ -e /usr/local/bin/ssh_tg_alert.sh ] && _alert_left="$_alert_left 登录报警"
                                [ -e /etc/profile.d/velkeep-ssh-alert.sh ] && _alert_left="$_alert_left 钩子"
                                [ -e /etc/sudoers.d/velkeep-ssh-alert ] && _alert_left="$_alert_left sudoers"
                                grep -qs "ssh_tg_alert.sh" /etc/profile /etc/bash.bashrc 2>/dev/null && _alert_left="$_alert_left profile钩子"
                                [ -e /usr/local/bin/tg_boot_alert.sh ] && _alert_left="$_alert_left 开机通知"
                                [ -e /etc/systemd/system/tg_boot_alert.service ] && _alert_left="$_alert_left 开机服务"
                                crontab -l 2>/dev/null | grep -qE "velkeep_pulse_alert.sh|velkeep_watchdog.sh" && _alert_left="$_alert_left 定时"
                                if [ -z "$_alert_left" ]; then
                                    echo -e "${green}✅ 报警已卸，钩子已删（凭证留）${plain}"
                                else
                                    echo -e "${yellow}⚠️ 未卸净，残:$_alert_left。${plain}"
                                fi
                            fi
                        fi
                        read -p "👉 回车..."
                        ;;
                    5)
                        if [[ -n "$GLOBAL_TG_TOKEN" ]]; then
                            echo -e "TG 凭证: ${green}已配 ✅${plain}"
                        else
                            echo -e "${yellow}⚠️ 凭证为空。${plain}"
                        fi
                        echo -e "\n选：\n  ${green}1.${plain} 重输覆盖\n  ${red}2.${plain} 删凭证+卸报警\n  ${yellow}0.${plain} 返回"
                        read -p "👉 选 [0-2]: " cred_choice
                        case "$cred_choice" in
                            1)
                                vk_read_secret new_token "🔑 输新 TG Token（不显示）: "; read -p "💬 输新 TG Chat ID: " new_chatid
                                if ! valid_tg_token "$new_token" || ! valid_tg_chatid "$new_chatid"; then
                                    tg_format_hint
                                else
                                    _tg_check=$(curl -s4m5 "https://api.telegram.org/bot${new_token}/getMe" 2>/dev/null)
                                    if ! printf '%s' "$_tg_check" | grep -q '"ok":true'; then
                                        echo -e "${red}❌ 新凭证验证失败，未覆写，旧凭证留。${plain}"
                                    elif write_tg_conf "$new_token" "$new_chatid" /etc/velkeep_tg.conf && chmod 600 /etc/velkeep_tg.conf; then
                                        GLOBAL_TG_TOKEN=""; GLOBAL_TG_CHATID=""
                                        source "$TG_CONF" 2>/dev/null
                                        if [ "$GLOBAL_TG_TOKEN" = "$new_token" ] && [ "$GLOBAL_TG_CHATID" = "$new_chatid" ]; then
                                            echo -e "${green}✅ 凭证已覆写（600）${plain}"
                                        else
                                            echo -e "${red}❌ 读回对不上，未覆写，重选 5-1。${plain}"
                                        fi
                                    else
                                        echo -e "${red}❌ 凭证写入失败。${plain}"
                                    fi
                                fi
                                new_token=""; new_chatid=""
                                ;;
                            2)
                                echo -e "\n${red}⚠️ 将删 TG 凭证+全部报警（登录/开机/日报/掉线+定时）。删后须重配才能报警。${plain}"
                                read -p "👉 确认删凭证+卸报警？(y/n) [回车=n]: " _del_cred_confirm
                                if [[ "${_del_cred_confirm,,}" != "y" ]]; then
                                    echo -e "${yellow}取消，凭证/报警留。${plain}"
                                else
                                    rm -f /etc/velkeep_tg.conf
                                    unset GLOBAL_TG_TOKEN GLOBAL_TG_CHATID
                                    tg_token=""; tg_chatid=""; new_token=""; new_chatid=""; MASKED_TOKEN=""; MASKED_CHAT=""
                                    rm -f /usr/local/bin/ssh_tg_alert.sh /etc/profile.d/velkeep-ssh-alert.sh /etc/sudoers.d/velkeep-ssh-alert /usr/local/bin/tg_boot_alert.sh /etc/systemd/system/tg_boot_alert.service /usr/local/bin/velkeep_pulse_alert.sh /usr/local/bin/velkeep_watchdog.sh /tmp/*_dead.flag
                                    for _pf in /etc/profile /etc/bash.bashrc; do [ -f "$_pf" ] && sed -i '/ssh_tg_alert.sh/d' "$_pf"; done
                                    systemctl disable --now tg_boot_alert.service >/dev/null 2>&1
                                    if crontab -l 2>/dev/null | grep -qE "api.telegram.org|velkeep_pulse_alert.sh|velkeep_watchdog.sh|velkeep-pulse-tz"; then
                                        crontab -l 2>/dev/null | vk_cron_strip pulse velkeep_pulse_alert.sh | grep -vE "api.telegram.org|velkeep_watchdog.sh" | crontab -
                                    fi
                                    systemctl daemon-reload 2>/dev/null
                                    _cred_left=""
                                    [ -e /etc/velkeep_tg.conf ] && _cred_left="$_cred_left 凭证"
                                    [ -e /etc/profile.d/velkeep-ssh-alert.sh ] && _cred_left="$_cred_left 钩子"
                                    [ -e /etc/sudoers.d/velkeep-ssh-alert ] && _cred_left="$_cred_left sudoers"
                                    grep -qs "ssh_tg_alert.sh" /etc/profile /etc/bash.bashrc 2>/dev/null && _cred_left="$_cred_left profile钩子"
                                    [ -e /usr/local/bin/ssh_tg_alert.sh ] && _cred_left="$_cred_left 登录报警"
                                    crontab -l 2>/dev/null | grep -qE "velkeep_pulse_alert.sh|velkeep_watchdog.sh" && _cred_left="$_cred_left 定时"
                                    if [ -z "$_cred_left" ]; then
                                        echo -e "${green}🗑️ TG 凭证已删，变量清，报警已卸、钩子已删！${plain}"
                                    else
                                        echo -e "${yellow}⚠️ 未删净，残:$_cred_left。变量清。${plain}"
                                    fi
                                fi
                                ;;
                        esac
                        read -p "👉 回车..."
                        ;;
                    6)
                        if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${yellow}⚠️ 未配 TG 凭证，先选 5。${plain}"
                        else
                            TEST_MSG="✉️ <b>[Velkeep 测试]</b>"$'\n'"<code>$(hostname)</code>"$'\n'"台北: $(TZ="Asia/Taipei" date +'%Y-%m-%d %H:%M:%S')"$'\n'"登录报警: $([ -x /usr/local/bin/ssh_tg_alert.sh ] && grep -qs ssh_tg_alert.sh /etc/profile.d/velkeep-ssh-alert.sh /etc/profile /etc/bash.bashrc && echo 已部署 || echo 未部署/缺钩子)"$'\n'"开机通知: $([ -x /usr/local/bin/tg_boot_alert.sh ] && systemctl is-enabled --quiet tg_boot_alert.service 2>/dev/null && echo 已部署 || echo 未部署)"$'\n'"日报: $([ -x /usr/local/bin/velkeep_pulse_alert.sh ] && crontab -l 2>/dev/null | grep -q velkeep_pulse_alert.sh && echo 已部署 || echo 未部署)"$'\n'"掉线: $([ -x /usr/local/bin/velkeep_watchdog.sh ] && crontab -l 2>/dev/null | grep -q velkeep_watchdog.sh && echo 已部署 || echo 未部署)"
                            TEST_RESP=$(curl -s -m 10 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" --data-urlencode chat_id="${GLOBAL_TG_CHATID}" --data-urlencode text="$TEST_MSG" -d parse_mode="HTML" 2>/dev/null)
                            TEST_RC=$?
                            if [ "$TEST_RC" -ne 0 ]; then
                                echo -e "${red}❌ 发送失败（curl $TEST_RC），查网络。${plain}"
                            elif echo "$TEST_RESP" | grep -q '"ok":true'; then
                                echo -e "${green}✅ 已发，去 TG 看。${plain}"
                            else
                                echo -e "${red}❌ TG 拒绝：$(echo "$TEST_RESP" | grep -o '"description":"[^"]*"' | cut -d'"' -f4)${plain}"
                            fi
                        fi
                        read -p "👉 回车..."
                        ;;
                    0) break ;;
                    *) echo -e "\n${red}❌ 选项无效！${plain}"; sleep 1 ;;
                esac
            done
            ;;
   15)
        DEFAULT_IF=$(ip -4 route ls | grep default | grep -vE 'tun|warp|wg|tailscale' | awk '{print $5}' | head -n 1)
        [ -z "$DEFAULT_IF" ] && DEFAULT_IF=$(ip route get 8.8.8.8 | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -n 1)
        virt_type=$(systemd-detect-virt 2>/dev/null || echo "unknown")
        if [[ "$virt_type" == "lxc" || "$virt_type" == "openvz" ]]; then
            echo -e "\n${yellow}⚠️ $virt_type 容器，vnstat 可能跑不了，报错找主机商。${plain}${plain}"
            sleep 2
        fi
        require_deps vnstat jq
        if [ -f /etc/vnstat.conf ]; then
            if grep -qE '^;?MonthlyMonths' /etc/vnstat.conf; then
                sed -i -E 's/^;?MonthlyMonths.*/MonthlyMonths 12/' /etc/vnstat.conf
            else
                echo 'MonthlyMonths 12' >> /etc/vnstat.conf
            fi
        fi
        TG_CONF="/etc/velkeep_tg.conf"
        while true; do
            if [ -f "/usr/local/bin/velkeep_traffic_alert.sh" ]; then
                LIMIT_VAL=$(grep "^LIMIT_GB=" /usr/local/bin/velkeep_traffic_alert.sh | cut -d '=' -f2 | tr -d '"')
                MODE_STR=$(grep "^MODE_NAME=" /usr/local/bin/velkeep_traffic_alert.sh | cut -d '=' -f2 | tr -d '"')
                GUARD_STAT="${green}运行✅(上限:${LIMIT_VAL}GiB |模式:${MODE_STR})${plain}"
            else
                GUARD_STAT="${yellow}未部署⚠️${plain}"
            fi
            if [ -f "$TG_CONF" ] && grep -q "GLOBAL_TG_TOKEN" "$TG_CONF"; then TG_STAT="${green}已绑✅${plain}"; else TG_STAT="${yellow}未绑⚠️${plain}"; fi
            clear
            echo -e "${cyan}=======================================================${plain}\n      📈 流量统计\n      网卡: ${yellow}$DEFAULT_IF${plain}\n${cyan}=======================================================${plain}\n  ${green}1.${plain} 📊 看板（流量/账单）\n  ${red}2.${plain} 🚨 防护 [防护: $GUARD_STAT | TG: $TG_STAT]\n  ${purple}3.${plain} 📈 实时网速\n  ${yellow}0.${plain} 🔙 返回\n-------------------------------------------------------"
            read -p "👉 选 [0-3]: " traffic_choice
            case $traffic_choice in
                1)
                    awk 'BEGIN { printf "%-12s | %-12s | %-12s | %-12s\n", "🌐 网卡", "⬇️ 下载", "⬆️ 上传", "🔄 总计"; printf "-------------------------------------------------------------\n"; } NR > 2 { rx = $2; tx = $10; total = rx + tx; if (rx > 1073741824) {rx_str = sprintf("%.2f GiB", rx/1073741824)} else if (rx > 1048576) {rx_str = sprintf("%.2f MiB", rx/1048576)} else {rx_str = sprintf("%.2f KiB", rx/1024)} if (tx > 1073741824) {tx_str = sprintf("%.2f GiB", tx/1073741824)} else if (tx > 1048576) {tx_str = sprintf("%.2f MiB", tx/1048576)} else {tx_str = sprintf("%.2f KiB", tx/1024)} if (total > 1073741824) {total_str = sprintf("%.2f GiB", total/1073741824)} else if (total > 1048576) {total_str = sprintf("%.2f MiB", total/1048576)} else {total_str = sprintf("%.2f KiB", total/1024)} if ($1 != "lo:") { printf "%-14s | %-14s | %-14s | %-14s\n", $1, rx_str, tx_str, total_str; } }' /proc/net/dev
                    systemctl enable vnstat >/dev/null 2>&1
                    systemctl start vnstat >/dev/null 2>&1
                    if ! vnstat -i $DEFAULT_IF >/dev/null 2>&1; then
                        systemctl stop vnstat >/dev/null 2>&1
                        vnstat --add -i $DEFAULT_IF >/dev/null 2>&1
                        vnstat --create -i $DEFAULT_IF >/dev/null 2>&1
                        chown -R vnstat:vnstat /var/lib/vnstat >/dev/null 2>&1
                        systemctl start vnstat >/dev/null 2>&1
                    fi
                    VNSTAT_OUT=$(vnstat -i $DEFAULT_IF -m 2>&1)
                    if echo "$VNSTAT_OUT" | grep -qE "Not enough data|not found|No data"; then
                        ping -c 2 8.8.8.8 >/dev/null 2>&1
                        vnstat -u -i $DEFAULT_IF >/dev/null 2>&1
                        sleep 1 
                        VNSTAT_OUT=$(vnstat -i $DEFAULT_IF -m 2>&1)
                        if echo "$VNSTAT_OUT" | grep -qE "Not enough data|not found|No data"; then
                            echo -e "${yellow}⚠️ 库刚建，采集中，稍候看！${plain}"
                        else
                            echo -e "${green}✅ 统计已开，网卡 [$DEFAULT_IF]。${plain}\n${cyan}$VNSTAT_OUT${plain}"
                        fi
                    else
                        echo -e "${cyan}$VNSTAT_OUT${plain}"
                    fi
                    read -p "👉 回车..."
                    ;;
               2)
                    if ! command -v vnstat >/dev/null 2>&1; then
                        echo -e "\n${red}❌ 先选 [1] 激活流量库！${plain}"
                        read -p "👉 回车..."; continue
                    fi
                    if [ -f "/usr/local/bin/velkeep_traffic_alert.sh" ]; then
                        echo -e "\n${green}✅ 防护已部署！${plain}"
                        read -p "👉 选 (r重配/d卸载/n返回): " guard_choice
                        if [[ "${guard_choice,,}" == "d" ]]; then
                            rm -f /usr/local/bin/velkeep_traffic_alert.sh
                            crontab -l 2>/dev/null | grep -v "velkeep_traffic_alert.sh" | crontab -
                            echo -e "${green}✅ 防护已卸！${plain}"
                            read -p "👉 回车..."; continue
                        elif [[ "${guard_choice,,}" != "r" ]]; then continue; fi
                    fi
                    echo -e "\n${blue}--- 🚨 流量防护 ---${plain}\n  ${cyan}1.${plain} 【单向】仅上传（GCP等）\n  ${cyan}2.${plain} 【双向】上下行（RN）"
                    read -p "👉 选模式 [1-2, 回车取消]: " mode_choice
                    if [ "$mode_choice" == "1" ]; then MODE_NAME="出站上传(TX)"; echo -e "✅ 已选${green}单向${plain}"
                    elif [ "$mode_choice" == "2" ]; then MODE_NAME="双向总计(Total)"; echo -e "✅ 已选${green}双向${plain}"
                    else echo -e "${yellow}取消。${plain}"; sleep 1; continue; fi
                    echo -e "\n⚠️  ${yellow}留 5% 缓冲（如1000填950）；每小时整点查，非实时。${plain}"
                    DEF_LIMIT=$(grep -oE '^LIMIT_GB="?[0-9]+' /usr/local/bin/velkeep_traffic_alert.sh 2>/dev/null | grep -oE '[0-9]+$')
                    if [ -n "$DEF_LIMIT" ]; then
                        read -p "👉 月上限 GiB [回车沿用 $DEF_LIMIT]: " limit_gb; limit_gb=${limit_gb:-$DEF_LIMIT}
                    else
                        read -p "👉 月上限 GiB [回车取消]: " limit_gb
                    fi
                    if [[ ! "$limit_gb" =~ ^[0-9]+$ ]] || [ "$((10#$limit_gb))" -eq 0 ]; then echo -e "${red}❌ 上限须为 >0 整数 GiB，取消。${plain}"; sleep 1; continue; fi
                    limit_gb=$((10#$limit_gb))
                    tg_token=""; tg_chatid=""; GLOBAL_TG_TOKEN=""; GLOBAL_TG_CHATID=""
                    if [ -f "$TG_CONF" ]; then
                        source "$TG_CONF"
                        if valid_tg_token "${GLOBAL_TG_TOKEN:-}" && valid_tg_chatid "${GLOBAL_TG_CHATID:-}"; then
                            tg_token="$GLOBAL_TG_TOKEN"; tg_chatid="$GLOBAL_TG_CHATID"
                        fi
                    fi
                    if [ -z "$tg_token" ] || [ -z "$tg_chatid" ]; then
                        vk_read_secret tg_token "👉 输 TG Token（不显示）[回车取消]: "
                        [ -z "$tg_token" ] && continue
                        read -p "👉 输 TG Chat ID[回车取消]: " tg_chatid
                        [ -z "$tg_chatid" ] && continue
                        if ! valid_tg_token "$tg_token" || ! valid_tg_chatid "$tg_chatid"; then
                            tg_format_hint; read -p "回车..."; continue
                        fi
                        if ! curl -s4m5 "https://api.telegram.org/bot${tg_token}/getMe" | grep -q '"ok":true'; then
                            echo -e "${red}❌ 验证失败，未写！${plain}"; read -p "回车..."; continue
                        fi
                        write_tg_conf "$tg_token" "$tg_chatid" "$TG_CONF"
                        chmod 600 "$TG_CONF"
                    fi
                    cat << EOF_ALERT > /usr/local/bin/velkeep_traffic_alert.sh
#!/bin/bash
source /etc/velkeep_tg.conf
IFACE="$DEFAULT_IF"
LIMIT_GB="$limit_gb"
MODE_NAME="$MODE_NAME"
USAGE_GB=\$(vnstat -i "\$IFACE" --oneline b 2>/dev/null | awk -F';' -v mode="\$MODE_NAME" 'BEGIN{CONVFMT="%f"; OFMT="%f"} {
    if (\$1 == "1") { bytes = (mode == "出站上传(TX)") ? \$10 : \$11 }
    else if (\$1 == "2") { bytes = (mode == "出站上传(TX)") ? \$11 : \$12 }
    else { bytes = 0 }
    printf "%.2f", bytes / 1073741824
}')
case "\$USAGE_GB" in ''|*[!0-9.]*) exit 0 ;; esac
TRIGGER_100=\$(awk -v u="\$USAGE_GB" -v l="\$LIMIT_GB" 'BEGIN{print (u >= l) ? 1 : 0}')
TRIGGER_80=\$(awk -v u="\$USAGE_GB" -v l="\$LIMIT_GB" 'BEGIN{print (u >= l * 0.8) ? 1 : 0}')
CURRENT_MONTH=\$(TZ=Asia/Taipei date +%Y-%m)
LOCK_80="/tmp/velkeep_warn_80_\${CURRENT_MONTH}.lock"
LOCK_100="/tmp/velkeep_warn_100_\${CURRENT_MONTH}.lock"
for _old_lock in /tmp/velkeep_warn_*_*.lock; do
    [ -e "\$_old_lock" ] || continue
    case "\$_old_lock" in *"_\${CURRENT_MONTH}.lock") ;; *) rm -f "\$_old_lock" ;; esac
done
if [ "\$TRIGGER_100" -eq 1 ]; then
    if [ ! -f "\$LOCK_100" ]; then
        MSG="🚨 <b>[Velkeep 流量超限]</b>"$'\n'"Sir，<code>\$(hostname)</code> 本月【\$MODE_NAME】已达 <b>\${USAGE_GB} GiB</b>！"$'\n'"超上限 \${LIMIT_GB} GiB，尽快处理！"$'\n'"⏰ <b>台北:</b> \$(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')"
        curl -s -m 5 -X POST "https://api.telegram.org/bot\$GLOBAL_TG_TOKEN/sendMessage" -d "chat_id=\$GLOBAL_TG_CHATID" -d "parse_mode=HTML" --data-urlencode "text=\$MSG" >/dev/null 2>&1
        touch "\$LOCK_100"
    fi
elif [ "\$TRIGGER_80" -eq 1 ]; then
    if [ ! -f "\$LOCK_80" ]; then
        LIMIT_80=\$(awk -v l="\$LIMIT_GB" 'BEGIN{print l * 0.8}')
        MSG="⚠️ <b>[Velkeep 流量预警]</b>"$'\n'"Sir，<code>\$(hostname)</code> 本月【\$MODE_NAME】已达 <b>\${USAGE_GB} GiB</b>！"$'\n'"达 80% 线 (\${LIMIT_80} GiB)，注意用量！"$'\n'"⏰ <b>台北:</b> \$(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')"
        curl -s -m 5 -X POST "https://api.telegram.org/bot\$GLOBAL_TG_TOKEN/sendMessage" -d "chat_id=\$GLOBAL_TG_CHATID" -d "parse_mode=HTML" --data-urlencode "text=\$MSG" >/dev/null 2>&1
        touch "\$LOCK_80"
    fi
fi
EOF_ALERT
                    chmod +x /usr/local/bin/velkeep_traffic_alert.sh; _traffic_chmod_rc=$?
                    crontab -l 2>/dev/null | grep -v "velkeep_traffic_alert.sh" | crontab -
                    (crontab -l 2>/dev/null; echo "0 * * * * /usr/local/bin/velkeep_traffic_alert.sh") | crontab -; _traffic_cron_rc=${PIPESTATUS[1]}
                    _vnstat_raw=$(vnstat -i "$DEFAULT_IF" --oneline b 2>/dev/null)
                    USAGE_GB=$(printf '%s' "$_vnstat_raw" | awk -F';' -v mode="$MODE_NAME" '{if($1=="1"){b=(mode=="出站上传(TX)")?$10:$11}else if($1=="2"){b=(mode=="出站上传(TX)")?$11:$12}else{exit}; if(b !~ /^[0-9]+$/) exit; printf "%.2f", b/1073741824}')
                    WARN_GB=$(awk -v l="$limit_gb" 'BEGIN{print l * 0.8}')
                    _traffic_deployed=0
                    [ "$_traffic_chmod_rc" -eq 0 ] && [ "$_traffic_cron_rc" -eq 0 ] && [ -x /usr/local/bin/velkeep_traffic_alert.sh ] && crontab -l 2>/dev/null | grep -q "velkeep_traffic_alert.sh" && _traffic_deployed=1
                    if [ "$_traffic_deployed" -ne 1 ]; then
                        echo -e "\n${red}❌ 防护部署失败（chmod $_traffic_chmod_rc/crontab $_traffic_cron_rc）。${plain}"
                    elif [ -z "$USAGE_GB" ]; then
                        echo -e "\n${yellow}⚠️ 脚本/定时已写，vnstat 无数据，用量测不到，测试未发。先选 1 确认有数据再重部署；期间不误报。${plain}"
                    else
                        TEST_MSG="🟢 <b>[Velkeep 流量测试]</b>"$'\n'"<code>$(hostname)</code> 防护已开"$'\n'"👉 <b>网卡:</b> $DEFAULT_IF"$'\n'"👉 <b>模式:</b> $MODE_NAME"$'\n'"📊 <b>已用:</b> ${USAGE_GB} GiB"$'\n'"⚠️ <b>预警线:</b> ${WARN_GB} GiB"$'\n'"🛑 <b>上限:</b> ${limit_gb} GiB"$'\n'"⏱️ 每小时整点查，超线下次才发信，非实时。"
                        _tg_resp=$(curl -s -m 5 -X POST "https://api.telegram.org/bot$tg_token/sendMessage" -d "chat_id=$tg_chatid" -d "parse_mode=HTML" --data-urlencode "text=$TEST_MSG" 2>/dev/null)
                        if printf '%s' "$_tg_resp" | grep -q '"ok":true'; then
                            echo -e "\n${green}✅ [$MODE_NAME] 防护已部署（已用 ${USAGE_GB} GiB，每小时查）${plain}\n${purple}🔔 TG 测试已发，去看！${plain}"
                        else
                            echo -e "\n${yellow}⚠️ 脚本/定时已写、用量 ${USAGE_GB} GiB，但 TG 测试未发，报警未验证。去 14 号测凭证。${plain}"
                        fi
                    fi
                    tg_token=""; tg_chatid=""
                    read -p "👉 回车..."
                    ;;
                3)
                    clear
                    echo -e "${cyan}=======================================================${plain}\n     📈 实时网速\n     💡 ${yellow}按任意键退出${plain}\n${cyan}=======================================================${plain}\n\n\n"
                    while true; do
                        if [ ! -d "/sys/class/net/$DEFAULT_IF/statistics" ]; then
                            echo -e "\n${red}❌ 找不到网卡 [$DEFAULT_IF]。${plain}"
                            break
                        fi
                        RX1=$(cat /sys/class/net/$DEFAULT_IF/statistics/rx_bytes 2>/dev/null || echo 0)
                        TX1=$(cat /sys/class/net/$DEFAULT_IF/statistics/tx_bytes 2>/dev/null || echo 0)
                        read -t 1 -n 1 -s key
                        if [[ $? -eq 0 ]]; then break; fi
                        RX2=$(cat /sys/class/net/$DEFAULT_IF/statistics/rx_bytes 2>/dev/null || echo 0)
                        TX2=$(cat /sys/class/net/$DEFAULT_IF/statistics/tx_bytes 2>/dev/null || echo 0)
                        RX_KB=$(( (RX2 - RX1) / 1024 ))
                        TX_KB=$(( (TX2 - TX1) / 1024 ))
                        RX_BAR_LEN=$((RX_KB / 50)); [[ $RX_BAR_LEN -gt 35 ]] && RX_BAR_LEN=35
                        TX_BAR_LEN=$((TX_KB / 50)); [[ $TX_BAR_LEN -gt 35 ]] && TX_BAR_LEN=35
                        RX_BAR=$(printf '%*s' $RX_BAR_LEN '' | tr ' ' '#')
                        TX_BAR=$(printf '%*s' $TX_BAR_LEN '' | tr ' ' '#')
                        printf "\033[4A⬇️ 下载: \033[1;32m%7s\033[0m KB/s | \033[1;36m%-35s\033[0m\n⬆️ 上传: \033[1;31m%7s\033[0m KB/s | \033[1;33m%-35s\033[0m\n\n👉 \033[1;33m监控中（任意键退出）\033[0m\033[K\n" "$RX_KB" "$RX_BAR" "$TX_KB" "$TX_BAR"
                    done
                    echo -e "\n${green}✅ 已退出。${plain}"
                    sleep 0.5
                    ;;
                0) break ;;
                *) echo -e "\n${red}❌ 选项无效。${plain}"; sleep 1 ;;
            esac
        done
        ;;
   16)
        check_virt_safe "Swap 虚拟内存硬盘挂载" || { vk_read _vk_pause "👉 回车..."; continue; }
        current_swap=$(free -m | awk '/Swap/ {print $2}')
        if [ "$current_swap" -gt "0" ]; then
            echo -e "${green}✅ 已开 ${current_swap} MB Swap。${plain}"
            vk_read del_swap "👉 关闭并卸载 Swap？(y/n): " || continue
            if [[ "${del_swap,,}" == "y" ]]; then
                echo -e "${yellow}只关 /swapfile，不动 zram/分区。${plain}"
                VK_INTERRUPTED=0
                if grep -q '^/swapfile[[:space:]]' /proc/swaps 2>/dev/null && ! swapoff /swapfile 2>/dev/null; then
                    echo -e "${red}❌ swapoff 失败，/swapfile/fstab 未动，稍后重试。${plain}"
                elif grep -q '^/swapfile[[:space:]]' /proc/swaps 2>/dev/null; then
                    echo -e "${red}❌ /proc/swaps 里 /swapfile 还在，未关掉，文件/fstab 未动，稍后重试。${plain}"
                else
                    rm -f /swapfile; sed -i '\|^/swapfile[[:space:]]|d' /etc/fstab
                    if vk_interrupted; then VK_INTERRUPTED=0; echo -e "${yellow}已中断：/swapfile $([ -f /swapfile ] && echo 还在 || echo 已删)，重进 16 确认。${plain}"
                    elif [ ! -f /swapfile ] && ! grep -q '^/swapfile[[:space:]]' /etc/fstab 2>/dev/null; then echo -e "${green}✅ Swap 已卸！${plain}"
                    else echo -e "${red}❌ 未清净：/swapfile $([ -f /swapfile ] && echo 还在 || echo 已删)，fstab $(grep -q '^/swapfile[[:space:]]' /etc/fstab 2>/dev/null && echo 有行 || echo 已清)。${plain}"; fi
                fi
            fi
        else
            echo -e "${yellow}⚠️ 未开 Swap，小内存易爆内存宕机！${plain}"
            vk_read add_swap "👉 创建 Swap？(y/n): " || continue
            if [[ "${add_swap,,}" == "y" ]]; then
                vk_read swap_size "👉 Swap GiB（整数，如2）: " || continue
                avail_bytes=$(df -B1 --output=avail / 2>/dev/null | tail -1 | tr -dc '0-9')
                avail_gib=0; swap_max=0
                if [[ "$avail_bytes" =~ ^[0-9]+$ ]]; then
                    avail_gib=$((avail_bytes / 1073741824))
                    _swap_reserve=$((avail_gib / 10)); [ "$_swap_reserve" -lt 2 ] && _swap_reserve=2
                    swap_max=$((avail_gib - _swap_reserve)); [ "$swap_max" -lt 0 ] && swap_max=0
                fi
                [[ "$swap_size" =~ ^[0-9]+$ ]] && swap_size=$((10#$swap_size))
                if [[ "$swap_size" =~ ^[0-9]+$ ]] && [ "$swap_size" -ge 1 ] && [ "$swap_max" -ge 1 ] && [ "$swap_size" -le "$swap_max" ]; then
                    echo -e "${cyan}⚙️ 建 ${swap_size}GiB Swap...（Ctrl+C 清理半截）${plain}"
                    VK_INTERRUPTED=0
                    if { fallocate -l ${swap_size}G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=$((swap_size * 1024)) status=progress; } && chmod 600 /swapfile && mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile && ! vk_interrupted; then
                        if grep -q '^/swapfile[[:space:]]' /proc/swaps 2>/dev/null; then
                            if grep -q '^/swapfile[[:space:]]' /etc/fstab 2>/dev/null || echo '/swapfile none swap sw 0 0' >> /etc/fstab; then
                                echo -e "${green}✅ ${swap_size}GiB Swap 已启用，开机挂。${plain}"
                            else
                                echo -e "${yellow}⚠️ 已启用，写 fstab 失败，重启不自动挂。自补一行 /swapfile none swap sw 0 0${plain}"
                            fi
                        else
                            echo -e "${red}❌ /proc/swaps 无 /swapfile，未启用，半成品已清。${plain}"
                            swapoff /swapfile 2>/dev/null; rm -f /swapfile
                        fi
                    elif vk_interrupted; then
                        VK_INTERRUPTED=0
                        grep -q '^/swapfile[[:space:]]' /proc/swaps 2>/dev/null && swapoff /swapfile 2>/dev/null
                        rm -f /swapfile; sed -i '\|^/swapfile[[:space:]]|d' /etc/fstab 2>/dev/null
                        echo -e "${yellow}已中断，半截已清，fstab 无行。${plain}"
                    else
                        grep -q '^/swapfile[[:space:]]' /proc/swaps 2>/dev/null && swapoff /swapfile 2>/dev/null
                        rm -f /swapfile
                        echo -e "${red}❌ 建 Swap 失败，半成品已清，fstab 未改。${plain}"
                    fi
                else
                    echo -e "${red}❌ 容量不对：须 >0 整数 GiB；可用约 ${avail_gib:-0}GiB，最多 ${swap_max:-0}GiB。${plain}"
                fi
            fi
        fi
        vk_read _vk_pause "👉 回车..."
        ;;
    17)
        _old_hostname=$(hostname)
        echo -e "当前: ${yellow}${_old_hostname}${plain}\n  ${green}1.${plain} 🔄 恢复默认（localhost）\n  ${cyan}0.${plain} 🔙 返回"
        read -p "👉 新主机名（字母数字-.)，或 [0-1]: " new_hostname
        if [ "$new_hostname" == "0" ] || [ -z "$new_hostname" ]; then
            echo -e "\n${yellow}取消。${plain}"
        else
            [ "$new_hostname" == "1" ] && new_hostname="localhost"
            if ! vk_valid_hostname "$new_hostname"; then
                echo -e "\n${red}❌ 主机名不合法，未改：每段字母/数字/连字符，不以连字符起止，≤63字符，非纯数字/IP。${plain}"
            elif ! hostnamectl set-hostname "$new_hostname" 2>/dev/null; then
                echo -e "\n${red}❌ 改名失败，主机名/hosts 未动，当前: $(hostname)${plain}"
            elif [ "$(hostname)" != "$new_hostname" ]; then
                echo -e "\n${red}❌ 主机名仍 $(hostname)，未生效。${plain}"
            elif vk_update_hosts_hostname "$_old_hostname" "$new_hostname"; then
                echo -e "\n${green}✅ 已改: $new_hostname ${plain}\n💡 hosts 已同步（别名留），重连 SSH 看新名。"
            else
                echo -e "\n${yellow}⚠️ 已改 $new_hostname，hosts 同步失败，sudo 可能报错。自在 hosts 127.0.0.1 行加 $new_hostname。${plain}"
            fi
        fi
        if [ "$new_hostname" != "0" ] && [ -n "$new_hostname" ]; then
            read -p "👉 回车..."
        fi
        ;;
           18)
                    while true; do
                        clear
                        echo -e "\n${blue}=== 🛡️ 系统维护/换内核 ===${plain}\n  ${green}1.${plain} 🟢 常规维护（只软件）\n  ${red}2.${plain} 🔴 换内核（仅 Debian/Ubuntu）\n  ${purple}0.${plain} 🔙 返回\n--------------------------------------------------------"
                        vk_read update_choice " 👉 选 [0-2]: " || break
                        case $update_choice in
                            1)
                                VK_INTERRUPTED=0; _maint_rc=0; _upgradable=""
                                if command -v apt-get >/dev/null 2>&1; then
                                    export DEBIAN_FRONTEND=noninteractive
                                    echo -e "${cyan}更新软件列表...${plain}"
                                    apt-get update; _maint_rc=$?
                                    if [ "$_maint_rc" -eq 0 ] && ! vk_interrupted; then
                                        _upgradable=$(apt-get -s upgrade 2>/dev/null | grep -c '^Inst ' || true)
                                        echo -e "${cyan}可升 ${_upgradable} 个，升级中...${plain}"
                                        apt-get -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" upgrade -y; _maint_rc=$?
                                    fi
                                    if [ "$_maint_rc" -eq 0 ] && ! vk_interrupted; then
                                        apt-get check; _maint_rc=$?
                                        if [ "$_maint_rc" -eq 0 ] && [ -n "$(dpkg --audit 2>/dev/null)" ]; then
                                            dpkg --audit; _maint_rc=1
                                        fi
                                    fi
                                elif command -v dnf >/dev/null 2>&1; then
                                    dnf check-update; _maint_rc=$?
                                    [ "$_maint_rc" -eq 100 ] && _maint_rc=0
                                    if [ "$_maint_rc" -eq 0 ] && ! vk_interrupted; then
                                        dnf upgrade -y --exclude=kernel*; _maint_rc=$?
                                    fi
                                elif command -v yum >/dev/null 2>&1; then
                                    yum check-update; _maint_rc=$?
                                    [ "$_maint_rc" -eq 100 ] && _maint_rc=0
                                    if [ "$_maint_rc" -eq 0 ] && ! vk_interrupted; then
                                        yum upgrade -y --exclude=kernel* --exclude=kernel-*-*; _maint_rc=$?
                                    fi
                                else
                                    _maint_rc=1
                                fi
                                if vk_interrupted; then
                                    VK_INTERRUPTED=0
                                    echo -e "\n${yellow}已中断，升级未完，可能留半截状态，重跑维护或 apt-get -f install 修。${plain}"
                                elif [ "$_maint_rc" -ne 0 ]; then
                                    echo -e "\n${red}❌ 升级失败（$_maint_rc），看报错。${plain}"
                                else
                                    if pkg_clean >/dev/null 2>&1; then
                                        echo -e "\n${green}✅ 维护完毕${_upgradable:+（可升 ${_upgradable} 个已处理）}，已清理。${plain}"
                                    else
                                        echo -e "\n${yellow}⚠️ 已升级，清理失败，自查。${plain}"
                                    fi
                                fi
                                vk_read _vk_pause "👉 回车..." || break
                                continue
                                ;;
                            2)
                                echo -e "
${red}⚠️ 换内核有开不了机风险，仅限能 VNC/串口救援的机器。${plain}"
                                echo -e "${yellow}当前内核：${cyan}$(uname -r)${plain}；出问题用 VNC 进 GRUB 选旧内核。${plain}"
                                vk_read confirm_upgrade " 💀 懂救援才继续，输大写 YES: " || break
                                if [[ "$confirm_upgrade" != "YES" ]]; then
                                    echo -e "\n${green}已撤销。✅${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                if ! command -v apt-get >/dev/null 2>&1; then
                                    echo -e " ❌ ${red}拦：只支持 Debian/Ubuntu！${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                VIRT_TYPE=$(systemd-detect-virt 2>/dev/null || echo "unknown")
                                if [[ "$VIRT_TYPE" == "lxc" || "$VIRT_TYPE" == "openvz" || "$VIRT_TYPE" == "wsl" ]]; then
                                    echo -e " ❌ ${red}拦：共享内核 [$VIRT_TYPE]，不能换！${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                DISK_FREE=$(df -m / | awk 'NR==2 {print $4}')
                                if [ -n "$DISK_FREE" ] && [ "$DISK_FREE" -lt 1024 ]; then
                                    echo -e " ❌ ${red}拦：空间不足（剩 ${DISK_FREE}MB），易写满盘！${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                echo -e " ✅ ${green}预检过（$VIRT_TYPE|余 ${DISK_FREE}MB）${plain}\n\n${cyan}查新内核...${plain}"
                                VK_INTERRUPTED=0
                                apt-get update -yqq; _maint_rc=$?
                                if vk_interrupted || [ "$_maint_rc" -ne 0 ]; then
                                    VK_INTERRUPTED=0
                                    echo -e "${red}❌ 查更新失败/中断（$_maint_rc），内核未动。${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                _full_sim=$(apt-get -s full-upgrade 2>/dev/null)
                                NEW_KERNELS=$(printf '%s\n' "$_full_sim" | grep -E '^Inst linux-image' || true)
                                if [ -z "$NEW_KERNELS" ]; then
                                    echo -e "${green}✅ [$(uname -r)] 已最新！${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                _inst_n=$(printf '%s\n' "$_full_sim" | grep -c '^Inst ' || true)
                                _remv_n=$(printf '%s\n' "$_full_sim" | grep -c '^Remv ' || true)
                                echo -e "${yellow}新内核包预览：${plain}"; echo "$NEW_KERNELS"; echo -e "${red}⚠️ 注意：下一步 apt-get full-upgrade 全升（装/升 ${_inst_n}，卸 ${_remv_n}），可能装依赖、卸冲突包。${plain}"; printf '%s\n' "$_full_sim" | grep -E '^(Inst|Remv) ' | head -n 40
                                [ "$_inst_n" -gt 40 ] && echo -e "${yellow}…共 ${_inst_n} 个，只列 40。${plain}"
                                vk_read confirm_upgrade2 " 👉 确认 full-upgrade 全升？输大写 YES: " || break
                                if [[ "$confirm_upgrade2" != "YES" ]]; then
                                    echo -e "\n${green}已撤销。${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                echo -e "\n${yellow}🚀 装新内核中...${plain}"
                                export DEBIAN_FRONTEND=noninteractive
                                export UCF_FORCE_KEEP_CURRENT=true
                                VK_INTERRUPTED=0
                                apt-get -yqq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" full-upgrade; _maint_rc=$?
                                if vk_interrupted; then
                                    VK_INTERRUPTED=0
                                    echo -e "\n${yellow}已中断，装内核未完，别重启，先 apt-get -f install 修。${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                if [ "$_maint_rc" -ne 0 ]; then
                                    echo -e "\n${red}❌ 装内核失败（$_maint_rc），看报错，别重启，先修包状态。${plain}"
                                    vk_read _vk_pause "👉 回车..." || break
                                    continue
                                fi
                                apt-get autoremove -yqq || echo -e "${yellow}⚠️ 新内核已装，清理失败，自查。${plain}"
                                echo -e "\n${green}🎉 已装新内核，重启才生效！${plain}\n${yellow}📌 当前旧内核: ${cyan}$(uname -r)${plain}${yellow}，重启后切换。${plain}"
                                vk_read reboot_choice " 👉 重启？输 y/yes 才重启，其余不重启: " || break
                                case "${reboot_choice,,}" in
                                    y|yes)
                                        echo -e "${green}重启...🚀${plain}"
                                        reboot || echo -e "${red}❌ 重启失败，手动 reboot。${plain}"
                                        ;;
                                    *)
                                        echo -e "${yellow}不重启，稍后手动 reboot 才生效。${plain}"
                                        vk_read _vk_pause "👉 回车..." || break
                                        continue
                                        ;;
                                esac
                                ;;
                            0)
                                break
                                ;;
                            *)
                                echo -e "${red}选项不对 [0-2]${plain}"
                                sleep 1
                                ;;
                        esac
                    done
                    ;;
    19)
        while true; do
            current_port=$(sshd -T -f "$VK_SSHD_CONFIG" 2>/dev/null | awk '/^port /{print $2; exit}')
            [ -z "$current_port" ] && current_port=$(grep -iE "^Port " "$VK_SSHD_CONFIG" | awk '{print $2}' | head -n 1)
            [ -z "$current_port" ] && current_port="22默认"
            pwd_auth=$(sshd -T -f "$VK_SSHD_CONFIG" 2>/dev/null | awk '/^passwordauthentication/{print $2; exit}')
            key_auth=$(sshd -T -f "$VK_SSHD_CONFIG" 2>/dev/null | awk '/^pubkeyauthentication/{print $2; exit}')
            [ -z "$pwd_auth" ] && pwd_auth=$(grep -i "^PasswordAuthentication" "$VK_SSHD_CONFIG" | awk '{print $2}' | tr -d '\r' | head -n 1)
            [ -z "$key_auth" ] && key_auth=$(grep -i "^PubkeyAuthentication" "$VK_SSHD_CONFIG" | awk '{print $2}' | tr -d '\r' | head -n 1)
            [ -z "$key_auth" ] && key_auth="yes"
            if [[ "${key_auth,,}" == "yes" && "${pwd_auth,,}" == "no" ]]; then
                login_status="${green}只密钥 🛡️${plain}"; pw_toggle="重开密码"; key_toggle="关密钥（开密码）"
            elif [[ "${key_auth,,}" == "yes" ]] && [ -f ~/.ssh/authorized_keys ] && [ -s ~/.ssh/authorized_keys ]; then
                login_status="${yellow}密钥+密码（建议关密码） ⚠️${plain}"; pw_toggle="关密码"; key_toggle="关密钥（开密码）"
            elif [[ "${key_auth,,}" == "no" ]]; then
                login_status="${red}只密码（密钥关） 🚨${plain}"; pw_toggle="密码开"; key_toggle="开密钥（关密码）"
            else
                login_status="${red}纯密码 🚨${plain}"; pw_toggle="关密码"; key_toggle="开密钥"
            fi
            defender_status="${red}裸奔（未防爆破）${plain}"
            if systemctl is-active --quiet velkeep-defender 2>/dev/null; then
                defender_status="${cyan}已激活（Bash防爆破）${plain}"
            elif systemctl is-active --quiet fail2ban 2>/dev/null; then
                defender_status="${purple}已激活（Fail2Ban）${plain}"
            fi
            echo -e "\n${blue}=== 🚨 SSH 安全 ===${plain}\n🔹 端口: [${cyan}$current_port${plain}] |模式: [$login_status]\n🔹 防御: [$defender_status]\n${yellow}💡 云厂商有默认普通账号，开密码后用 root+root密码直连，别用普通账号！${plain}\n${cyan}--------------------------------------------------------------------------------${plain}\n  ${green}1.${plain} 🕵️  在线用户/踢人\n  ${green}2.${plain} 💣  攻击日志\n  ${cyan}3.${plain} 🚪  改 SSH 端口（22=默认）\n  ${yellow}4.${plain} 🔑  密码登录开关（$pw_toggle）\n  ${purple}5.${plain} 🚀  部署密钥关密码\n  ${purple}6.${plain} ⚙️  密钥登录开关（$key_toggle）\n  ${red}7.${plain} 🛡️  防御（防爆破/Fail2Ban）\n  ${green}8.${plain} 🔑  改 Root 密码\n  ${yellow}0.${plain} 🔙  返回\n${cyan}--------------------------------------------------------------------------------${plain}"
            vk_read ssh_choice "👉 选安全操作 [0-8]: " || break
            case $ssh_choice in
                1)
                    w
                    vk_read target_pts "👉 终端号（如 pts/1，0返回）: " || break
                    if [[ "$target_pts" == "0" || -z "$target_pts" ]]; then continue; fi
                    if [[ -n "$target_pts" && "$target_pts" =~ ^pts/[0-9]+$ ]]; then
                        _pts_line=$(w -h 2>/dev/null | awk -v t="$target_pts" '$2 == t {print; exit}')
                        if [ -n "$_pts_line" ]; then
                            target_ip=$(printf '%s' "$_pts_line" | awk '{print $3}')
                            case "$target_ip" in ''|-|'::1'|127.0.0.1) target_ip="未知IP或隐藏来源" ;; esac
                            echo -e "\n${yellow}🎯 目标: [$target_pts] IP:[$target_ip]${plain}\n  ${cyan}1.${plain} 🥾 踢出\n  ${cyan}2.${plain} 🧱 拉黑+踢（尽量存盘）\n  ${cyan}3.${plain} 👻 恶搞\n  ${yellow}0.${plain} 🔙 返回"
                            vk_read punish_choice "👉 选操作 [0-3]: " || break
                            case $punish_choice in
                                0) echo -e "${yellow}取消。${plain}" ;;
                                1)
                                    if pkill -KILL -t "$target_pts" 2>/dev/null; then sleep 0.5; if w -h 2>/dev/null | awk -v t="$target_pts" '$2 == t {found=1} END {exit !found}'; then echo -e "${yellow}⚠️ 已发信号，终端还在，自确认。${plain}"; else echo -e "${green}✅ 已踢出！${plain}"; fi
                                    else echo -e "${red}❌ 踢出失败，可能已断开。${plain}"; fi ;;
                                2)
                                    _ban_ok=0; _ban_persist=0
                                    case "$target_ip" in *:*) _ban_fw=ip6tables ;; *) _ban_fw=iptables ;; esac
                                    if [ "$target_ip" = "未知IP或隐藏来源" ]; then echo -e "${yellow}⚠️ 无来源 IP，只能踢。${plain}"
                                    elif ! command -v "$_ban_fw" >/dev/null 2>&1; then echo -e "${red}❌ 未装 $_ban_fw，不能拉黑。${plain}"
                                    elif "$_ban_fw" -C INPUT -s "$target_ip" -j DROP 2>/dev/null; then _ban_ok=1; echo -e "${yellow}IP 已拉黑。${plain}"
                                    elif "$_ban_fw" -A INPUT -s "$target_ip" -j DROP 2>/dev/null && "$_ban_fw" -C INPUT -s "$target_ip" -j DROP 2>/dev/null; then _ban_ok=1
                                    else echo -e "${red}❌ $_ban_fw 拉黑失败。${plain}"; fi
                                    if [ "$_ban_ok" -eq 1 ] && vk_persist_iptables; then _ban_persist=1; fi
                                    if pkill -KILL -t "$target_pts" 2>/dev/null; then
                                        if [ "$_ban_ok" -eq 1 ] && [ "$_ban_persist" -eq 1 ]; then echo -e "${green}✅ 已拉黑 $target_ip 并踢，规则已存盘，重启仍生效。${plain}"
                                        elif [ "$_ban_ok" -eq 1 ]; then echo -e "${yellow}✅ 已拉黑 $target_ip 并踢，无存盘机制，重启失效。装 iptables-persistent 后重拉黑。${plain}"
                                        else echo -e "${yellow}已踢，未拉黑。${plain}"; fi
                                    else echo -e "${red}❌ 踢出失败。${plain}"; fi ;;
                                3)
                                    printf '\n\n\033[1;31m[FATAL WARNING] UNAUTHORIZED ACCESS. CONNECTION TERMINATED.\033[0m\n' > "/dev/$target_pts" 2>/dev/null || echo -e "${yellow}⚠️ 警告未发，直接踢。${plain}"
                                    sleep 2
                                    if pkill -KILL -t "$target_pts" 2>/dev/null; then echo -e "${green}✅ 已恶搞并踢！${plain}"; else echo -e "${red}❌ 踢出失败。${plain}"; fi ;;
                                *) echo -e "${red}取消。${plain}" ;;
                            esac
                        else
                            echo -e "${red}⚠️ 找不到终端 [$target_pts]！${plain}"
                        fi
                    else
                        echo -e "${red}⚠️ 格式不对，须如 pts/1。${plain}"
                    fi
                    ;;
               2)
                    _attacks_tmp=$(mktemp /tmp/velkeep-attacks.XXXXXX) || { echo -e "${red}❌ 临时文件失败。${plain}"; continue; }
                    _attacks_all=$(mktemp /tmp/velkeep-attacks-all.XXXXXX) || { echo -e "${red}❌ 临时文件失败。${plain}"; rm -f "$_attacks_tmp"; continue; }
                    {
                        [ -f "/var/log/auth.log" ] && grep "Failed password" /var/log/auth.log 2>/dev/null
                        [ -f "/var/log/auth.log.1" ] && grep "Failed password" /var/log/auth.log.1 2>/dev/null
                        [ -f "/var/log/secure" ] && grep "Failed password" /var/log/secure 2>/dev/null
                        [ -f "/var/log/secure.1" ] && grep "Failed password" /var/log/secure.1 2>/dev/null
                        command -v journalctl &>/dev/null && journalctl -u ssh -u sshd --no-pager 2>/dev/null | grep "Failed password"
                    } | sort -u | awk '{for (i=1; i<NF; i++) if ($i == "from") {print $(i+1); break}}' | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}$|^[0-9A-Fa-f:]*:[0-9A-Fa-f:]+$' > "$_attacks_all"
                    TOTAL=$(grep -c . "$_attacks_all" || true)
                    _attack_ips=$(sort -u "$_attacks_all" | grep -c . || true)
                    sort "$_attacks_all" | uniq -c | sort -nr | head -n 10 > "$_attacks_tmp"
                    rm -f "$_attacks_all"
                    if [ ! -s "$_attacks_tmp" ]; then
                        echo -e "${green}🎉 无攻击记录！${plain}"
                    else
                        echo -e "${yellow}总次数: ${red}${TOTAL}${plain}（${_attack_ips} IP，前10）\n${yellow}-----------------------------${plain}\n${yellow}次数|IP${plain}\n${cyan}$(cat "$_attacks_tmp")${plain}"
                    fi
                    rm -f "$_attacks_tmp"
                    ;;
             3)
            vk_read new_port "✍️ 新 SSH 端口（1000-65535，22恢复，0返回）: " || break
            if [[ "$new_port" == "0" || -z "$new_port" ]]; then continue; fi
            if [[ ! "$new_port" =~ ^[0-9]{1,5}$ ]] || [[ "$new_port" =~ ^0[0-9] ]]; then
                echo -e "\n${red}❌ 拦：端口须纯数字、无前导0，取消。${plain}"; sleep 1; continue
            fi
            new_port_num=$((10#$new_port))
            if [ "$new_port_num" -gt 65535 ]; then
                echo -e "\n${red}❌ 拦：超上限 65535！${plain}"; sleep 1; continue
            fi
            if [ "$new_port_num" -ne 22 ] && [ "$new_port_num" -lt 1000 ]; then
                echo -e "\n${red}❌ 拦：<1000 为保留端口（22除外）！${plain}"; sleep 1; continue
            fi
            cur_port_num=$(vk_sshd_effective port)
            [ -z "$cur_port_num" ] && cur_port_num=$(grep -iE "^Port " "$VK_SSHD_CONFIG" 2>/dev/null | awk '{print $2}' | head -n 1)
            [ -z "$cur_port_num" ] && cur_port_num=22
            if [ "$new_port_num" -eq "$cur_port_num" ]; then
                echo -e "\n${yellow}已在 $new_port_num，无需改。${plain}"; sleep 1; continue
            fi
            occ_line=$(vk_port_in_use "$new_port_num"); occ_rc=$?
            if [ "$occ_rc" -eq 0 ]; then
                echo -e "\n${red}❌ 拦：$new_port_num 已占用，未改：${plain}\n$occ_line"; sleep 2; continue
            elif [ "$occ_rc" -eq 2 ]; then
                echo -e "\n${yellow}⚠️ 无 ss 查占用，改完验监听，失败恢复原端口。${plain}"
            fi
            fw_hint=""
            if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi "Status: active"; then
                if ufw status 2>/dev/null | grep -qE "(^|[[:space:]])${new_port_num}/tcp"; then fw_hint="ufw已放行 $new_port_num/tcp。"
                else fw_hint="⚠️ ufw 未放行 $new_port_num/tcp，先放行再断旧连接。"; fi
            fi
            if command -v firewall-cmd >/dev/null 2>&1 && [ "$(firewall-cmd --state 2>/dev/null)" = "running" ]; then
                if firewall-cmd --query-port="${new_port_num}/tcp" >/dev/null 2>&1; then fw_hint="$fw_hint firewalld 已放行。"
                else fw_hint="$fw_hint ⚠️ firewalld 未放行 $new_port_num/tcp。"; fi
            fi
            echo -e "\n${yellow}⚠️ 安全组面板改不了，须在云控制台放行 $new_port_num。${fw_hint}${plain}"
            vk_read fw_confirm "👉 已放行 $new_port_num，或改完立即放行？(y/n): " || break
            if [[ "${fw_confirm,,}" != "y" ]]; then echo -e "${yellow}取消，端口未改，先放行。${plain}"; sleep 1; continue; fi
            vk_sshd_backup || { echo -e "${red}❌ 备份失败，未改。${plain}"; sleep 1; continue; }
            cp -a "$VK_SSHD_CONFIG" "$VK_SSHD_CONFIG.velkeep.bak" 2>/dev/null
            if ! vk_set_sshd_option Port "$new_port_num"; then
                echo -e "${red}❌ 写端口失败，已恢复。${plain}"; vk_sshd_rollback; sleep 1; continue
            fi
            if systemctl is-active --quiet ssh.socket 2>/dev/null || systemctl is-enabled --quiet ssh.socket 2>/dev/null; then
                systemctl stop ssh.socket >/dev/null 2>&1
                systemctl disable ssh.socket >/dev/null 2>&1
                systemctl mask ssh.socket >/dev/null 2>&1 || echo -e "${yellow}⚠️ ssh.socket 未 mask，重启后端口不对查它。${plain}"
            fi
            systemctl daemon-reload 2>/dev/null
            if ! vk_sshd_apply restart; then
                vk_read _vk_pause "👉 回车..." || break
                continue
            fi
            eff_port=$(vk_sshd_effective port)
            vk_port_in_use "$new_port_num" >/dev/null; occ_rc=$?
            if [ "$eff_port" != "$new_port_num" ] || [ "$occ_rc" -eq 1 ]; then
                echo -e "${red}❌ 未在 $new_port_num 监听（生效 ${eff_port:-未知}），恢复 $cur_port_num...${plain}"
                vk_sshd_rollback
                vk_read _vk_pause "👉 回车..." || break
                continue
            fi
            vk_sshd_discard_backup
            vps_ip=$(curl -s4m3 api.ipify.org 2>/dev/null || echo "你的IP")
            if vk_port_in_use "$cur_port_num" >/dev/null; then
                echo -e "\n${cyan}================ 🚨 SSH 端口已改 🚨 =================${plain}\n${yellow}⚠️ 新端口 $new_port_num 已监听，原端口 $cur_port_num 还在监听，自查 drop-in/ssh.socket。${plain}"
            else
                echo -e "\n${cyan}================ 🚨 SSH 端口已改 🚨 =================${plain}\n${green}✅ $new_port_num 已监听（$cur_port_num 已关）${plain}"
            fi
            echo -e "👉 当前窗口别关，新开窗口测：\n${cyan}ssh root@${vps_ip} -p ${new_port_num}${plain}\n${yellow}测通前别关；连不上查安全组。${plain}\n${cyan}=================================================================${plain}"
            vk_read _vk_pause "👉 测通后回车..." || break
            ;;
                4)
                    if [[ "${key_auth,,}" == "no" ]]; then
                        echo -e "\n${red}❌ 拦：密钥登录已关，关密码会失联！${plain}"
                   elif [[ "${pwd_auth,,}" == "no" ]]; then
                        if vk_sshd_backup; then
                            vk_remove_sshd_dropins; vk_set_sshd_option PasswordAuthentication yes
                            if vk_sshd_apply reload && vk_sshd_verify yes yes; then
                                echo -e "\n${yellow}🔓 密码登录已开！${plain}"
                            fi
                        else echo -e "\n${red}❌ 备份失败，未改。${plain}"; fi
                    elif ! vk_has_usable_ssh_key; then
                        echo -e "\n${red}❌ 拦：${VK_KEY_REASON}，关密码会锁死。先选 5 部署密钥并测通。${plain}"
                    else
                        vk_read confirm_key "⚠️ 关密码登录？（新窗口免密测通才关） (y/n): " || break
                        if [[ "${confirm_key,,}" == "y" ]]; then
                            if vk_sshd_backup; then
                                vk_set_sshd_option PasswordAuthentication no
                                if vk_write_sshd_dropin no yes && vk_sshd_apply reload && vk_sshd_verify no yes; then
                                    echo -e "\n${green}✅ 密码登录已关！${plain}"
                                elif [ -n "$VK_SSHD_BAK" ]; then
                                    echo -e "${red}❌ 写配置失败，已恢复，密码未关。${plain}"; vk_sshd_rollback
                                fi
                            else echo -e "\n${red}❌ 备份失败，未改。${plain}"; fi
                        else echo -e "${yellow}取消，密码保持开。${plain}"; fi
                    fi
                    ;;
                 5)
                        echo -e "\n${cyan}=== 🔐 部署密钥关密码 ===${plain}\n${yellow}电脑 PowerShell 跑，复制公钥：${plain}\n  ${green}cat ~/.ssh/id_ed25519.pub${plain}\n  无钥匙先跑 ${cyan}ssh-keygen -t ed25519${plain} （一路回车）。\n"
                        vk_read ssh_pub_key "✍️  粘贴公钥整行（ssh-ed25519/ssh-rsa/ecdsa-开头，回车取消）: " || break
                        ssh_pub_key=$(printf '%s' "$ssh_pub_key" | sed -e 's/^[ \t]*//' -e 's/[ \t]*$//' -e 's/\r//g')
                    if [[ -z "$ssh_pub_key" ]]; then
                        echo -e "\n${yellow}⚠️ 未输入，取消。${plain}"
                        continue
                    fi
                    if ! vk_valid_ssh_pubkey "$ssh_pub_key"; then
                        echo -e "\n${red}❌ 公钥校验不过：须整行公钥，非私钥、不截断、不多行，未写入。${plain}"
                    elif ! mkdir -p ~/.ssh || ! chmod 700 ~/.ssh; then
                        echo -e "\n${red}❌ 建 ~/.ssh/改权限失败，未写入。${plain}"
                    else
                        _key_write_ok=1
                        if [ -f ~/.ssh/authorized_keys ] && grep -qxF "$ssh_pub_key" ~/.ssh/authorized_keys 2>/dev/null; then
                            echo -e "\n${yellow}💡 公钥已存在。${plain}"
                        else
                            if [ -s ~/.ssh/authorized_keys ] && [ -n "$(tail -c 1 ~/.ssh/authorized_keys 2>/dev/null)" ]; then printf '\n' >> ~/.ssh/authorized_keys || _key_write_ok=0; fi
                            printf '%s\n' "$ssh_pub_key" >> ~/.ssh/authorized_keys || _key_write_ok=0
                            chmod 600 ~/.ssh/authorized_keys || _key_write_ok=0
                            if [ "$_key_write_ok" -eq 1 ] && grep -qxF "$ssh_pub_key" ~/.ssh/authorized_keys 2>/dev/null; then
                                echo -e "\n${green}✅ 公钥已写入并校验通过。${plain}"
                            else
                                _key_write_ok=0
                                echo -e "\n${red}❌ 公钥写入失败，密码未动。${plain}"
                            fi
                        fi
                        if [ "$_key_write_ok" -eq 1 ] && ! vk_has_usable_ssh_key; then
                            _key_write_ok=0
                            echo -e "${red}❌ 已写但验可用未过：${VK_KEY_REASON}，修好再关密码。${plain}"
                        fi
                        if [ "$_key_write_ok" -eq 1 ]; then
                            echo -e "${red}🚨 警告：当前窗口别关，防锁死！${plain}\n${cyan}👉 新开窗口测密钥免密登录！${plain}"
                            vk_read lock_pwd "👉 新窗口免密成功，关密码？(y/n): " || break
                            if [[ "${lock_pwd,,}" == "y" ]]; then
                                if vk_sshd_backup; then
                                    vk_set_sshd_option PasswordAuthentication no; vk_set_sshd_option PubkeyAuthentication yes
                                    if vk_write_sshd_dropin no yes && vk_sshd_apply reload && vk_sshd_verify no yes; then
                                        echo -e "\n${green}✅ 密码登录已关！${plain}\n\n${red}⚠️ 私钥丢了进不了：备份到加密U盘/密码管理器，勿明文发微信/TG/网盘。${plain}"
                                        vk_read _vk_pause "👉 备份私钥后回车..." || break
                                    elif [ -n "$VK_SSHD_BAK" ]; then
                                        echo -e "${red}❌ 写配置失败，已恢复，密码未关。${plain}"; vk_sshd_rollback
                                    fi
                                else echo -e "\n${red}❌ 备份失败，未关密码。${plain}"; fi
                            else
                                echo -e "\n${yellow}🛡️ 密码留作后路，测通后选 4 关。${plain}"
                            fi
                        fi
                    fi
                    ;;
                6)
                    if [[ "${key_auth,,}" == "no" ]]; then
                        if ! vk_has_usable_ssh_key; then
                            echo -e "${red}❌ 拦：${VK_KEY_REASON}，不能关密码，先选 5 部署测通。${plain}"
                        else
                            echo -e "${yellow}将开密钥、关密码，先确认新窗口免密能进。${plain}"
                            vk_read confirm_close_pwd "👉 新窗口免密测通，确认关密码？(y/n): " || break
                            if [[ "${confirm_close_pwd,,}" == "y" ]]; then
                                if vk_sshd_backup; then
                                    vk_set_sshd_option PubkeyAuthentication yes; vk_set_sshd_option PasswordAuthentication no
                                    if vk_write_sshd_dropin no yes && vk_sshd_apply reload && vk_sshd_verify no yes; then
                                        echo -e "${green}✅ 纯密钥，密码已关。${plain}"
                                    elif [ -n "$VK_SSHD_BAK" ]; then
                                        echo -e "${red}❌ 写配置失败，已恢复，未关密码。${plain}"; vk_sshd_rollback
                                    fi
                                else echo -e "${red}❌ 备份失败，未改。${plain}"; fi
                            else echo -e "${yellow}取消，没改。${plain}"; fi
                        fi
                    else
                        echo -e "${red}🚨 警告：将关密钥登录，强制开密码作后路防失联！${plain}"
                        _root_pw_state=$(passwd -S root 2>/dev/null | awk '{print $2}')
                        [ "$_root_pw_state" != "P" ] && echo -e "${red}⚠️ root 密码锁定/未设，关密钥后可能进不去，先选 8 设密码。${plain}"
                        _permit_root=$(vk_sshd_effective permitrootlogin)
                        case "${_permit_root,,}" in no|prohibit-password|forced-commands-only) echo -e "${red}⚠️ PermitRootLogin=${_permit_root}，root 密码直连会被拒，想清后路。${plain}" ;; esac
                        vk_read confirm_off_key "👉 关闭密钥登录？(y/n): " || break
                        if [[ "${confirm_off_key,,}" == "y" ]]; then
                            if vk_sshd_backup; then
                                vk_remove_sshd_dropins
                                vk_set_sshd_option PasswordAuthentication yes; vk_set_sshd_option PubkeyAuthentication no
                                if vk_sshd_apply reload && vk_sshd_verify yes no; then
                                    echo -e "${cyan}✅ 密钥已关，纯密码。${plain}"
                                fi
                            else echo -e "${red}❌ 备份失败，未改。${plain}"; fi
                        else
                            echo -e "${yellow}取消，保持防护。${plain}"
                        fi
                    fi
                    ;;
               7)
                    echo -e "\n${blue}--- 🚀 SSH 防御 ---${plain}\n  ${cyan}1.${plain} 🟢 部署 Bash 防爆破\n  ${cyan}2.${plain} 🗑️ ${red}卸 Bash 防爆破${plain}\n  ${purple}3.${plain} 🛡️ 装 Fail2Ban\n  ${purple}4.${plain} 🗑️ ${red}卸 Fail2Ban${plain}\n  ${yellow}5.${plain} 📜 战果/封禁名单\n  ${yellow}0.${plain} 🔙 返回"
                    vk_read def_choice "👉 选操作 [0-5]: " || break
                   if [[ "$def_choice" == "0" ]]; then continue; fi
                   if [ "$def_choice" == "1" ]; then
                        cat << 'EOF_DEFENDER' > /usr/local/bin/velkeep-defender.sh
#!/bin/bash
mkdir -p /run/velkeep-defender 2>/dev/null; chmod 700 /run/velkeep-defender 2>/dev/null
if [ -f /var/log/auth.log ]; then LOG_CMD="tail -Fn0 /var/log/auth.log"
elif [ -f /var/log/secure ]; then LOG_CMD="tail -Fn0 /var/log/secure"
else LOG_CMD="journalctl -u ssh -u sshd -fn0"; fi
eval "$LOG_CMD" | awk '/Failed password/ {print $(NF-3)}' | while read IP; do
    if [ -n "$IP" ]; then
        COUNT=$(grep -Fxc "$IP" /run/velkeep-defender/ip_counts.txt 2>/dev/null || true); COUNT=${COUNT:-0}
        if [ "$COUNT" -ge 4 ]; then
            if [[ "$IP" =~ ":" ]]; then FW_CMD="ip6tables"; else FW_CMD="iptables"; fi
            if ! $FW_CMD -C INPUT -s "$IP" -j DROP &>/dev/null; then 
                $FW_CMD -I INPUT -s "$IP" -j DROP
                echo "$(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S') - 💥 封禁攻击 IP: $IP" >> /var/log/velkeep-defender.log
                if command -v netfilter-persistent >/dev/null 2>&1; then
                    netfilter-persistent save >/dev/null 2>&1
                elif command -v iptables-save >/dev/null 2>&1; then
                    iptables-save > /etc/sysconfig/iptables 2>/dev/null
                    [ -d /etc/iptables ] && iptables-save > /etc/iptables/iptables.rules 2>/dev/null
                    if [ "$FW_CMD" = "ip6tables" ] && command -v ip6tables-save >/dev/null 2>&1; then
                        ip6tables-save > /etc/sysconfig/ip6tables 2>/dev/null
                        [ -d /etc/iptables ] && ip6tables-save > /etc/iptables/rules.v6 2>/dev/null
                    fi
                fi
            fi
            sed -i "/^$IP$/d" /run/velkeep-defender/ip_counts.txt 2>/dev/null
        else 
            echo "$IP" >> /run/velkeep-defender/ip_counts.txt
        fi
    fi
done
EOF_DEFENDER
                        chmod +x /usr/local/bin/velkeep-defender.sh
                        if ! bash -n /usr/local/bin/velkeep-defender.sh 2>/dev/null; then echo -e "${red}❌ 防御脚本语法错，未部署。${plain}"; continue; fi
                        cat << 'EOF_SVC' > /etc/systemd/system/velkeep-defender.service
[Unit]
Description=Velkeep SSH Defender Auto-Ban Daemon
After=network.target
[Service]
ExecStart=/usr/local/bin/velkeep-defender.sh
RuntimeDirectory=velkeep-defender
RuntimeDirectoryMode=0700
Restart=always
RestartSec=3
[Install]
WantedBy=multi-user.target
EOF_SVC
                        systemctl daemon-reload 2>/dev/null
                        if systemctl enable --now velkeep-defender >/dev/null 2>&1 && systemctl is-active --quiet velkeep-defender 2>/dev/null; then
                            echo -e "${green}✅ Bash 防爆破已部署，错5次封IP。${plain}"
                        else
                            echo -e "${red}❌ Bash 防爆破未启动，查 journalctl -u velkeep-defender。${plain}"
                        fi
                    elif [ "$def_choice" == "2" ]; then
                        systemctl disable --now velkeep-defender >/dev/null 2>&1; _def_rc=$?
                        vk_remove_defender_rules /var/log/velkeep-defender.log; _def_rules_rc=$?
                        rm -f /usr/local/bin/velkeep-defender.sh /etc/systemd/system/velkeep-defender.service /run/velkeep-defender/ip_counts.txt /var/log/velkeep-defender.log
                        systemctl daemon-reload 2>/dev/null
                        if systemctl is-active --quiet velkeep-defender 2>/dev/null; then
                            echo -e "${red}❌ 防御服务还在跑，未卸净，查 systemctl status velkeep-defender。${plain}"
                        elif [ "$_def_rules_rc" -ne 0 ]; then
                            echo -e "${yellow}⚠️ 服务已卸，有封禁规则未删，自查 iptables -L INPUT -n。${plain}"
                        elif [ ! -f /usr/local/bin/velkeep-defender.sh ] && [ ! -f /etc/systemd/system/velkeep-defender.service ]; then
                            echo -e "${green}✅ Bash 防爆破已卸，封禁规则已删。${plain}"
                        else
                            echo -e "${yellow}⚠️ 服务已停，文件未删净，自查。${plain}"
                        fi
                    elif [ "$def_choice" == "3" ]; then
                        virt_type=$(systemd-detect-virt 2>/dev/null || echo "unknown")
                        if [[ "$virt_type" == "lxc" || "$virt_type" == "openvz" ]]; then
                            echo -e "\n${red}❌ 拦：容器 ($virt_type) 装 Fail2Ban 会断网，用 Bash 防爆破！${plain}"
                        else
                           _f2b_ok=1
                           if ! command -v fail2ban-client >/dev/null 2>&1; then
                                $PKG_INSTALL fail2ban >/dev/null 2>&1 || _f2b_ok=0
                                command -v fail2ban-client >/dev/null 2>&1 || _f2b_ok=0
                            fi
                            if [ "$_f2b_ok" -eq 0 ]; then echo -e "${red}❌ Fail2Ban 安装失败，未部署，查包管理器。${plain}"; continue; fi
                            mkdir -p /etc/fail2ban 2>/dev/null
                            if [ -f /var/log/auth.log ]; then LOG_CFG="logpath = /var/log/auth.log"
                            elif [ -f /var/log/secure ]; then LOG_CFG="logpath = /var/log/secure"
                            else LOG_CFG="backend = systemd"; fi
                            SSH_REAL_PORT=$(sshd -T -f "$VK_SSHD_CONFIG" 2>/dev/null | awk '$1=="port"{print $2; exit}'); [ -z "$SSH_REAL_PORT" ] && SSH_REAL_PORT=22
                            if [ -f /etc/fail2ban/jail.local ]; then
                                _jail_bak="/etc/fail2ban/jail.local.velkeep.bak.$(date +%Y%m%d%H%M%S)"
                                if cp -a /etc/fail2ban/jail.local "$_jail_bak" 2>/dev/null; then
                                    echo -e "${yellow}jail.local 已备份: $_jail_bak（将覆盖）${plain}"
                                else
                                    echo -e "${red}❌ jail.local 备份失败，未覆盖/部署。${plain}"; continue
                                fi
                            fi
                            cat << EOF_F2B > /etc/fail2ban/jail.local
[sshd]
enabled = true
port = $SSH_REAL_PORT
filter = sshd
$LOG_CFG
maxretry = 5
bantime = 86400
EOF_F2B
                            systemctl enable --now fail2ban >/dev/null 2>&1; systemctl restart fail2ban >/dev/null 2>&1
                            if systemctl is-active --quiet fail2ban 2>/dev/null; then
                                echo -e "${green}✅ Fail2Ban 已部署（封24h）${plain}"
                            else
                                echo -e "${red}❌ Fail2Ban 未启动，查 journalctl -u fail2ban。${plain}"
                            fi
                        fi
                    elif [ "$def_choice" == "4" ]; then
                        systemctl disable --now fail2ban >/dev/null 2>&1
                        $PKG_REMOVE fail2ban >/dev/null 2>&1; _f2b_rc=$?
                        rm -rf /etc/fail2ban
                        if systemctl is-active --quiet fail2ban 2>/dev/null; then
                            echo -e "${red}❌ Fail2Ban 还在跑，未删净。${plain}"
                        elif [ "$_f2b_rc" -ne 0 ] && command -v fail2ban-client >/dev/null 2>&1; then
                            echo -e "${yellow}⚠️ 服务已停、配置已删，包未卸（$_f2b_rc），自查包管理器。${plain}"
                        else
                            echo -e "${green}✅ Fail2Ban 已删！${plain}"
                        fi
                    elif [ "$def_choice" == "5" ]; then
                        if systemctl is-active --quiet velkeep-defender 2>/dev/null; then
                            [ -f "/var/log/velkeep-defender.log" ] && tail -n 15 /var/log/velkeep-defender.log || echo "无封禁记录！"
                        elif systemctl is-active --quiet fail2ban 2>/dev/null; then
                            fail2ban-client status sshd
                        else
                            echo -e "\n${yellow}⚠️ 未开防御！${plain}"
                        fi
                    else echo -e "${red}❌ 输入无效。${plain}"; fi
                    ;;
                     8)
                        echo -e "\n${cyan}=== 🔑 改 Root 密码 ===${plain}\n${yellow}注意：云控制台旧密码不更新。${plain}\n${cyan}--------------------------------------------------------${plain}"
                        vk_read confirm_pwd " 👉 改 Root 密码？(y/n): " || break
                         if [[ "${confirm_pwd,,}" == "y" ]]; then
                         echo -e "\n${purple}👇 输新密码（不显示）：${plain}"
                         passwd root
                          if [ $? -eq 0 ]; then
                         echo -e "\n${green}✅ 密码已改，牢记。${plain}"
                            else
                        echo -e "\n${red}❌ 改密码失败，查输入/权限。${plain}"
                        fi
                         else
                         echo -e "\n${yellow}取消，未改。${plain}"
                     fi
                     vk_read _vk_pause "👉 回车..." || break
                     continue
                  ;;
                0) break ;;
                *) echo -e "\n${red}❌ 输入无效。${plain}" ;;
            esac
            if [[ "$ssh_choice" != "0" ]]; then
                vk_read _vk_pause "👉 回车..." || break
            fi
        done
        ;;
       20)
        while true; do
            clear
            echo -e "\n${blue}=== ⏱️ 定时任务 ===${plain}"; SYS_TZ=$(timedatectl show -p Timezone --value 2>/dev/null || echo "未知")
            echo -e "系统时区：${green}${SYS_TZ}${plain}\n台北：${green}$(TZ=Asia/Taipei date +"%Y-%m-%d %H:%M:%S")${plain}；重启按系统时区，日报/证书按台北。\n\n${cyan}【重启】${plain}\n  ${green}1.${plain} 每天重启      ${red}11.${plain} 删重启任务\n  ${green}2.${plain} 每周重启\n  ${green}3.${plain} 每月重启\n\n${cyan}【任务】${plain}\n  ${purple}5.${plain} 📜 看任务  ${purple}6.${plain} ✍️  编辑 crontab\n ${red}55.${plain} 💥 清空任务     ${yellow}0.${plain} 🔙 返回\n--------------------------------------------------------"
            vk_read cron_choice "👉 选 [0, 1, 2, 3, 5, 6, 11, 55]: " || break
            case $cron_choice in
                1)
                    DEF_H=$(crontab -l 2>/dev/null | while IFS= read -r _cl; do vk_is_own_reboot_cron "$_cl" && { printf '%s' "$_cl" | awk '{print $2}'; break; }; done)
                    if [[ "$DEF_H" =~ ^[0-9]+$ ]]; then
                        vk_read h "👉 每天几点（0-23） [回车沿用 $DEF_H]: " || break; h=${h:-$DEF_H}
                    else
                        vk_read h "👉 每天几点（0-23） [回车取消]: " || break
                    fi
                    if [[ "$h" =~ ^[0-9]+$ && "$h" -ge 0 && "$h" -le 23 ]]; then
                        h=$((10#$h))
                        { crontab -l 2>/dev/null | vk_strip_own_reboot_cron; echo "0 $h * * * /sbin/reboot >/dev/null 2>&1"; } | crontab -; _cron_rc=${PIPESTATUS[1]}
                        if [ "$_cron_rc" -eq 0 ] && crontab -l 2>/dev/null | grep -qxF "0 $h * * * /sbin/reboot >/dev/null 2>&1"; then echo -e "\n${green}✅ 已设：每天系统时区 $h:00 重启。${plain}"; else echo -e "\n${red}❌ 写入失败，未设。${plain}"; fi
                    else
                        echo -e "\n${yellow}⚠️ 输入不对/取消，未改。${plain}"
                    fi
                    ;;
                2) 
                    vk_read d "👉 星期几（1-7，7=周日） [回车取消]: " || break; vk_read h "👉 几点（0-23） [回车取消]: " || break
                    if [[ "$d" =~ ^[1-7]$ && "$h" =~ ^[0-9]+$ && "$h" -ge 0 && "$h" -le 23 ]]; then
                        h=$((10#$h))
                        [ "$d" == "7" ] && d=0
                        { crontab -l 2>/dev/null | vk_strip_own_reboot_cron; echo "0 $h * * $d /sbin/reboot >/dev/null 2>&1"; } | crontab -; _cron_rc=${PIPESTATUS[1]}
                        if [ "$_cron_rc" -eq 0 ] && crontab -l 2>/dev/null | grep -qxF "0 $h * * $d /sbin/reboot >/dev/null 2>&1"; then echo -e "\n${green}✅ 已设：每周 $d 系统时区 $h:00 重启。${plain}"; else echo -e "\n${red}❌ 写入失败，未设。${plain}"; fi
                    else
                        echo -e "\n${yellow}⚠️ 输入不对/取消，未改。${plain}"
                    fi
                    ;;
                3)
                    vk_read d "👉 每月几号重启(1-28)[回车取消]: " || break
                    vk_read h "👉 几点(0-23)[回车取消]: " || break
                    if [[ "$d" =~ ^(0?[1-9]|1[0-9]|2[0-8])$ && "$h" =~ ^[0-9]+$ && "$h" -ge 0 && "$h" -le 23 ]]; then
                        d=$((10#$d)); h=$((10#$h))
                        { crontab -l 2>/dev/null | vk_strip_own_reboot_cron; echo "0 $h $d * * /sbin/reboot >/dev/null 2>&1"; } | crontab -; _cron_rc=${PIPESTATUS[1]}
                        if [ "$_cron_rc" -eq 0 ] && crontab -l 2>/dev/null | grep -qxF "0 $h $d * * /sbin/reboot >/dev/null 2>&1"; then echo -e "\n${green}✅ 已设：每月$d号 $h:00重启(系统时区)${plain}"; else echo -e "\n${red}❌ 写入失败，未设${plain}"; fi
                    else
                        echo -e "\n${yellow}⚠️ 输入不对/取消，未改${plain}"
                    fi ;;
                11)
                    _own_reboot_lines=$(crontab -l 2>/dev/null | while IFS= read -r _cl; do vk_is_own_reboot_cron "$_cl" && printf '%s\n' "$_cl"; done)
                    if [ -z "$_own_reboot_lines" ]; then
                        echo -e "\n${yellow}无面板自有重启任务，不用删。你的其它行不动${plain}"
                    else
                        echo -e "\n${yellow}只删下面面板重启行，你的任务不动：${plain}"
                        printf '%s\n' "$_own_reboot_lines" | sed 's/^/  /'
                        vk_read _del_reboot_confirm "⚠️ 删以上重启任务？(y/n)[n]: " || break
                        if [[ "${_del_reboot_confirm,,}" != "y" ]]; then
                            echo -e "${yellow}已取消，保留${plain}"
                        else
                            crontab -l 2>/dev/null | vk_strip_own_reboot_cron | crontab -; _cron_rc=${PIPESTATUS[1]}
                            _left_reboot=$(crontab -l 2>/dev/null | while IFS= read -r _cl; do vk_is_own_reboot_cron "$_cl" && printf '%s\n' "$_cl"; done)
                            if [ "$_cron_rc" -eq 0 ] && [ -z "$_left_reboot" ]; then echo -e "\n${green}✅ 已删重启任务${plain}"; else echo -e "\n${red}❌ 删除失败，还在($_cron_rc)${plain}"; fi; fi
                    fi ;;
                5)
                    echo -e "\n${yellow}定时任务：${plain}"
                    crontab -l 2>/dev/null || echo -e "${cyan}无定时任务${plain}"
                    echo -e "${yellow}--------------------------------------------------------${plain}" ;;
                6)
                    echo -e "\n${cyan}编辑crontab(Ctrl+X/:wq保存退出)${plain}"
                    VK_INTERRUPTED=0
                    crontab -e; _cron_rc=$?
                    if vk_interrupted; then VK_INTERRUPTED=0; echo -e "\n${yellow}已中断，以编辑器保存为准，选5确认${plain}"
                    elif [ "$_cron_rc" -eq 0 ]; then echo -e "\n${green}✅ 编辑结束${plain}"
                    else echo -e "\n${red}❌ 编辑失败($_cron_rc)，可能未保存${plain}"; fi ;;
                55)
                    echo -e "\n${yellow}全部定时任务，清空连证书续签/备份一起删：${plain}"
                    crontab -l 2>/dev/null || echo "（无定时任务）"
                    vk_read clear_all "⚠️ 清空全部定时任务？(y/n): " || break
                    if [[ "${clear_all,,}" == "y" ]]; then
                        crontab -r 2>/dev/null; _cron_rc=$?
                        if ! crontab -l >/dev/null 2>&1; then echo -e "\n${red}💥 已清空全部定时任务！${plain}"
                        else echo -e "\n${red}❌ 清空失败，还在($_cron_rc)${plain}"; fi
                    else
                        echo -e "\n${yellow}已取消${plain}"
                    fi ;;
                0)
                    echo -e "\n${green}返回...${plain}"
                    break ;;
                *)
                    echo -e "\n${red}❌ 指令不对${plain}" ;; esac
            if [[ "$cron_choice" != "0" ]]; then
                echo ""
                vk_read _vk_pause "👉 回车继续" || break; fi
        done ;;
       21)
        while true; do
            clear
            echo -e "\n${blue}=== 🔐 Acme证书管理 ===${plain}"
            ACME_BIN=$(vk_find_acme_bin)
            if [ -z "$ACME_BIN" ]; then
                echo -e "${yellow}⚠️ 没测到Acme.sh。${plain}\n可能未申请证书/用了别的工具"
            else
                echo -e "${cyan}本地证书：${plain}\n${yellow}-------------------------------------------------------------------------------------------------------------------${plain}"
                "$ACME_BIN" --list
                echo -e "${yellow}-------------------------------------------------------------------------------------------------------------------${plain}"; fi
            echo -e "\n${green}💡 ${plain}acme自动续签；剩<10天未续再手动强制续\n\n  ${green}1.${plain} 🚀 强制续签\n  ${red}2.${plain} 🗑️ 删除证书\n  ${purple}3.${plain} ⏰ 到期TG预警\n  ${yellow}0.${plain} 🔙 返回\n${cyan}--------------------------------------------------------------------------------${plain}"
            vk_read acme_choice "👉 选 [0-3]: " || break
            case $acme_choice in
                1)
                    [ -z "$ACME_BIN" ] && { echo -e "${red}未装Acme.sh${plain}"; vk_read _vk_pause "回车继续" || break; continue; }
                    vk_read renew_domain "✍️ 主域名(回车返回): " || break
                    [ -z "$renew_domain" ] && continue
                    if ! [[ "$renew_domain" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]; then
                        echo -e "${red}❌ 域名格式不对，已取消${plain}"
                    elif [ -n "$renew_domain" ]; then
                        WAS_ACTIVE=""
                        for _svc in nginx apache2 sing-box xray x-ui 3x-ui v2ray; do
                            systemctl is-active --quiet "$_svc" 2>/dev/null && WAS_ACTIVE="$WAS_ACTIVE $_svc"; done
                        PORT80_USER=$(ss -tlnp 2>/dev/null | awk '$4 ~ /:80$/ {print}' | head -1)
                        if [ -n "$PORT80_USER" ] && ! echo "$PORT80_USER" | grep -qE 'nginx|apache'; then
                            echo -e "${yellow}⚠️ 80端口被占：${plain}$PORT80_USER"
                            vk_read cont_renew "👉 不强杀，继续可能失败。继续？(y/n): " || break
                            [[ "${cont_renew,,}" != "y" ]] && { echo -e "${yellow}已取消${plain}"; vk_read _vk_pause "👉 回车继续" || break; continue; }; fi
                        PRE_HOOK="timeout 5 systemctl stop nginx apache2 >/dev/null 2>&1"
                        POST_HOOK="timeout 5 systemctl restart $WAS_ACTIVE >/dev/null 2>&1"
                        echo -e "${cyan}⏳ 续签 ${renew_domain} ...${plain}"
                        VK_INTERRUPTED=0
                        if "$ACME_BIN" --renew -d "$renew_domain" --force --ecc --pre-hook "$PRE_HOOK" --post-hook "$POST_HOOK" || { ! vk_interrupted && "$ACME_BIN" --renew -d "$renew_domain" --force --pre-hook "$PRE_HOOK" --post-hook "$POST_HOOK"; }; then
                            echo -e "${green}✅ 续签成功${plain}"
                        elif vk_interrupted; then
                            VK_INTERRUPTED=0
                            for _svc in $WAS_ACTIVE; do systemctl is-active --quiet "$_svc" 2>/dev/null || systemctl restart "$_svc" 2>/dev/null; done
                            echo -e "${yellow}已中断，未续好；原服务已试拉回，自己确认${plain}"
                        else
                            echo -e "${red}❌ 续签失败，看acme报错${plain}"; fi
                    else
                        echo -e "${red}域名为空${plain}"; fi
                    vk_read _vk_pause "👉 回车继续" || break ;;
                2)
                    [ -z "$ACME_BIN" ] && { echo -e "${red}未装Acme.sh${plain}"; vk_read _vk_pause "回车继续" || break; continue; }
                    vk_read del_domain "✍️ 要删的主域名(回车取消): " || break
                    if [ -n "$del_domain" ] && ! [[ "$del_domain" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]; then
                        echo -e "${red}❌ 域名格式不对，未删${plain}"
                    elif [ -n "$del_domain" ]; then
                        vk_read conf "⚠️ 删 ${del_domain} 证书？(y/n): " || break
                        if [[ "${conf,,}" == "y" ]]; then
                            "$ACME_BIN" --remove -d "$del_domain" --ecc 2>/dev/null
                            "$ACME_BIN" --remove -d "$del_domain" 2>/dev/null
                            ACME_HOME=$(dirname "$ACME_BIN"); rm -rf "$ACME_HOME/$del_domain" "$ACME_HOME/${del_domain}_ecc"
                            if [ ! -e "$ACME_HOME/$del_domain" ] && [ ! -e "$ACME_HOME/${del_domain}_ecc" ]; then
                                echo -e "${green}✅ 已删除${plain}"
                            else
                                echo -e "${red}❌ 没删净，自己查 $ACME_HOME${plain}"; fi
                        else
                            echo -e "${yellow}已取消${plain}"; fi
                    else
                        echo -e "${yellow}已取消${plain}"; fi
                    vk_read _vk_pause "👉 回车继续" || break ;;
                3)
                    while true; do
                        clear
                        echo -e "\n${blue}=== ⏰ 到期TG预警 ===${plain}"
                        if [ -f "/etc/velkeep_tg.conf" ]; then
                            source /etc/velkeep_tg.conf 2>/dev/null
                            if [ -n "$GLOBAL_TG_TOKEN" ]; then
                                MASKED_TOKEN="${GLOBAL_TG_TOKEN:0:8}********${GLOBAL_TG_TOKEN: -4}"
                                MASKED_CHAT="${GLOBAL_TG_CHATID:0:3}****${GLOBAL_TG_CHATID: -2}"
                                echo -e "Token: ${green}${MASKED_TOKEN}${plain}\nChatID: ${green}${MASKED_CHAT}${plain}"
                            else
                                echo -e "${yellow}未配TG凭证${plain}"; fi
                        else
                            echo -e "${yellow}未配TG凭证${plain}"; fi
                        if crontab -l 2>/dev/null | grep -q "velkeep_cert_alert.sh" && [ -x /usr/local/bin/velkeep_cert_alert.sh ]; then
                            if crontab -l 2>/dev/null | grep -qx "# velkeep-cert-tz-begin"; then
                                echo -e "探针: ${green}已部署✅(每天台北时间03:00)${plain}"
                            else
                                echo -e "探针: ${yellow}已部署⚠️(旧:系统时区03:00；选1重部署改台北时间)${plain}"; fi
                        elif crontab -l 2>/dev/null | grep -q "velkeep_cert_alert.sh"; then
                            echo -e "探针: ${yellow}定时在，脚本没了⚠️(选1重部署)${plain}"
                        else
                            echo -e "探针: ${yellow}未部署 ⚠️${plain}"; fi
                        echo -e "------------------------------------------------\n  ${green}1.${plain} 部署/重置探针\n  ${cyan}2.${plain} 手动测试(发TG)\n  ${red}3.${plain} 卸载探针\n  ${yellow}0.${plain} 返回"
                        vk_read cert_op "👉 选 [0-3]: " || break
                        case $cert_op in
                            1)
                                if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                                    echo -e "${red}❌ 先去 14 号配置 TG凭证${plain}"
                                else
                                    cat << 'EOF_CERT' > /usr/local/bin/velkeep_cert_alert.sh
#!/bin/bash
source /etc/velkeep_tg.conf 2>/dev/null
[ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ] && exit 0
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
export TZ="Asia/Taipei"
ACME_BIN=""
for _c in "${LE_WORKING_DIR:-}/acme.sh" "$(command -v acme.sh 2>/dev/null)" \
          "$HOME/.acme.sh/acme.sh" "/root/.acme.sh/acme.sh" \
          "/usr/local/bin/acme.sh" "/opt/acme.sh/acme.sh" "/usr/local/acme.sh/acme.sh"; do
    [ -n "$_c" ] && [ -f "$_c" ] && { ACME_BIN="$_c"; break; }; done
if [ -z "$ACME_BIN" ]; then
    _cron_path=$(crontab -l 2>/dev/null | grep -oE '/[^[:space:]"'\'';]*/acme\.sh' | head -n 1)
    [ -n "$_cron_path" ] && [ -f "$_cron_path" ] && ACME_BIN="$_cron_path"; fi
ALERT_MSG=""
check_cert() {
    local domain="$1" cert_file="$2" end_date end_ts now_ts days_left
    [ -f "$cert_file" ] || return 0
    end_date=$(openssl x509 -enddate -noout -in "$cert_file" 2>/dev/null | cut -d= -f2)
    [ -n "$end_date" ] || return 0
    end_ts=$(date -d "$end_date" +%s 2>/dev/null) || return 0
    [ -n "$end_ts" ] || return 0
    now_ts=$(date +%s)
    days_left=$(( (end_ts - now_ts) / 86400 ))
    if [ "$days_left" -lt 0 ]; then
        ALERT_MSG="${ALERT_MSG}
🚨 域名: <code>${domain}</code>
已过期: <b>$(( -days_left )) 天</b>
到期: ${end_date}"
    elif [ "$days_left" -le 7 ]; then
        ALERT_MSG="${ALERT_MSG}
⚠️ 域名: <code>${domain}</code>
剩余: <b>${days_left} 天</b>
到期: ${end_date}"
    fi
}
if [ -n "$ACME_BIN" ]; then
    ACME_HOME=$(dirname "$ACME_BIN")
    while read -r line; do
        domain=$(echo "$line" | awk '{print $1}')
        [ -z "$domain" ] && continue
        check_cert "$domain" "$ACME_HOME/${domain}_ecc/fullchain.cer"
        check_cert "$domain" "$ACME_HOME/${domain}/fullchain.cer"
    done < <("$ACME_BIN" --list 2>/dev/null | tail -n +2)
else
    _seen=""
    for cert_file in "$HOME"/.acme.sh/*/fullchain.cer /root/.acme.sh/*/fullchain.cer; do
        [ -f "$cert_file" ] || continue
        case " $_seen " in *" $cert_file "*) continue ;; esac
        _seen="$_seen $cert_file"
        check_cert "$(basename "$(dirname "$cert_file")")" "$cert_file"; done; fi
[ -z "$ALERT_MSG" ] && exit 0
MSG="🚨 <b>[Velkeep 证书到期预警]</b>
主机: <code>$(hostname)</code>
台北时间: $(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')
--------------------------------------
以下已过期/7天内到期：
${ALERT_MSG}
--------------------------------------
⚠️ 查acme续签，或面板21强制续签"
curl -s -m 8 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" \
    -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" >/dev/null 2>&1
EOF_CERT
                                    chmod +x /usr/local/bin/velkeep_cert_alert.sh; _cert_rc=$?
                                    _sys_tz=$(vk_system_tz)
                                    {
                                        crontab -l 2>/dev/null | vk_cron_strip cert velkeep_cert_alert.sh
                                        echo -e "# velkeep-cert-tz-begin\nCRON_TZ=Asia/Taipei\n0 3 * * * /usr/local/bin/velkeep_cert_alert.sh"
                                        [ -n "$_sys_tz" ] && echo "CRON_TZ=$_sys_tz"
                                        echo "# velkeep-cert-tz-end"
                                    } | crontab -; _cron_rc=${PIPESTATUS[1]}
                                    if [ "$_cert_rc" -eq 0 ] && [ "$_cron_rc" -eq 0 ] && [ -x /usr/local/bin/velkeep_cert_alert.sh ] && crontab -l 2>/dev/null | grep -q "velkeep_cert_alert.sh"; then
                                        echo -e "${green}✅ 已部署，每天台北时间03:00查${plain}"
                                    else
                                        echo -e "${red}❌ 部署失败(chmod $_cert_rc/crontab $_cron_rc)${plain}"; fi; fi
                                vk_read _vk_pause "回车继续" || break ;;
                            2)
                                if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                                    echo -e "${red}❌ 未配TG凭证${plain}"
                                else
                                    TEST_MSG="🟢 <b>[Velkeep 证书预警测试]</b>
主机: <code>$(hostname)</code>
台北时间: $(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M:%S')
--------------------------------------
手动测试，收到即通道正常。
"
                                    _tg_resp=$(curl -s -m 8 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$TEST_MSG" 2>/dev/null)
                                    if echo "$_tg_resp" | grep -q '"ok":true'; then
                                        echo -e "${green}✅ 测试已发，查TG${plain}"
                                    else
                                        echo -e "${red}❌ 测试未发：Token/ID错或连不上TG${plain}"; fi; fi
                                vk_read _vk_pause "回车继续" || break ;;
                            3)
                                vk_read conf "⚠️ 卸载预警探针？(y/n): " || break
                                if [[ "${conf,,}" == "y" ]]; then
                                    rm -f /usr/local/bin/velkeep_cert_alert.sh
                                    crontab -l 2>/dev/null | vk_cron_strip cert velkeep_cert_alert.sh | crontab -; _cron_rc=${PIPESTATUS[1]}
                                    if [ ! -f /usr/local/bin/velkeep_cert_alert.sh ] && ! crontab -l 2>/dev/null | grep -q "velkeep_cert_alert.sh"; then
                                        echo -e "${green}✅ 已卸载${plain}"
                                    else
                                        echo -e "${red}❌ 没卸净(crontab $_cron_rc)，自己查${plain}"; fi
                                else
                                    echo -e "${yellow}已取消${plain}"; fi
                                vk_read _vk_pause "回车继续" || break ;;
                            0) break ;;
                            *) echo -e "${red}无效${plain}"; sleep 1 ;; esac
                    done ;;
                0) break ;;
                *) echo -e "${red}无效${plain}"; sleep 1 ;; esac
        done ;;
       22)
        while true; do
            echo -e "\n${blue}=== 🧳 备份/子机 ===${plain}\n  ${green}1.${plain} 📦 资产打包\n  ${cyan}2.${plain} 🤝 加子机\n  ${purple}3.${plain} 🚀 群发指令\n  ${red}4.${plain} 🗑️ 解散子机\n  ${yellow}0.${plain} 返回\n--------------------------------------------------------"
            vk_read fleet_choice "👉 选 [0-4]: " || break
            case $fleet_choice in
                1)
                    echo -e "\n${blue}--- 🧳 资产打包 ---${plain}"
                    MOD_NAMES=(); MOD_PATHS=(); MOD_DEFAULT=()
                    CORE_FOUND=""
                    for dir in /etc/vx_vne /etc/x-ui /etc/3x-ui /etc/s-box /etc/sing-box /usr/local/etc/sing-box /etc/xray /usr/local/etc/xray /etc/mihomo /root/agsbx; do
                        [ -e "$dir" ] && CORE_FOUND="$CORE_FOUND $dir"; done
                    [ -n "$CORE_FOUND" ] && MOD_NAMES+=("核心配置") && MOD_PATHS+=("${CORE_FOUND# }") && MOD_DEFAULT+=(1)
                    ACME_FOUND=""
                    [ -d "/root/.acme.sh" ] && ACME_FOUND="/root/.acme.sh"
                    [ -d "$HOME/.acme.sh" ] && ACME_FOUND="$HOME/.acme.sh"
                    [ -n "$ACME_FOUND" ] && MOD_NAMES+=("Acme证书") && MOD_PATHS+=("$ACME_FOUND") && MOD_DEFAULT+=(1)
                    [ -f "/etc/velkeep_tg.conf" ] && MOD_NAMES+=("TG凭证") && MOD_PATHS+=("/etc/velkeep_tg.conf") && MOD_DEFAULT+=(1)
                    if crontab -l > /root/crontab_backup.txt 2>/dev/null && [ -s /root/crontab_backup.txt ]; then
                        MOD_NAMES+=("定时任务"); MOD_PATHS+=("/root/crontab_backup.txt"); MOD_DEFAULT+=(1)
                    else
                        rm -f /root/crontab_backup.txt; fi
                    [ -d /etc/nginx ] && MOD_NAMES+=("Nginx配置") && MOD_PATHS+=("/etc/nginx") && MOD_DEFAULT+=(1)
                    [ -f /usr/local/bin/vx ] && MOD_NAMES+=("vx程序") && MOD_PATHS+=("/usr/local/bin/vx") && MOD_DEFAULT+=(1)
                    SVC_FOUND=""
                    for svc in /etc/systemd/system/*.service; do
                        [ -f "$svc" ] && [ ! -L "$svc" ] && SVC_FOUND="$SVC_FOUND $svc"; done
                    [ -n "$SVC_FOUND" ] && MOD_NAMES+=("systemd服务") && MOD_PATHS+=("${SVC_FOUND# }") && MOD_DEFAULT+=(1)
                    if [ -d /opt ]; then
                        for proj in /opt/*/; do
                            proj="${proj%/}"
                            [ -d "$proj" ] && MOD_NAMES+=("可选·/opt $(basename "$proj")") && MOD_PATHS+=("$proj") && MOD_DEFAULT+=(0); done; fi
                    [ -d /var/lib/docker/volumes ] && MOD_NAMES+=("可选·Docker卷") && MOD_PATHS+=("/var/lib/docker/volumes") && MOD_DEFAULT+=(0)
                    fmt_size() { awk -v b="$1" 'BEGIN{ if(b>=1073741824) printf "%.1fG",b/1073741824; else if(b>=1048576) printf "%.1fM",b/1048576; else if(b>=1024) printf "%.0fK",b/1024; else printf "%dB",b }'; }
                    TOTAL_BYTES=0
                    if [ ${#MOD_NAMES[@]} -gt 0 ]; then
                        echo -e "${cyan}资产([默认打]回车打包，[可选]默认不打)：${plain}"
                        for i in "${!MOD_NAMES[@]}"; do
                            sz=$(timeout 15 du -sb ${MOD_PATHS[$i]} 2>/dev/null | awk '{s+=$1} END{print s+0}')
                            fc=$(timeout 15 find ${MOD_PATHS[$i]} -type f 2>/dev/null | wc -l)
                            tag="默认打"; [ "${MOD_DEFAULT[$i]}" = "0" ] && tag="可选"
                            note=""; [ "$sz" -gt 47185920 ] && note=" ${red}⚠️超45MB推不了TG${plain}"
                            [ "${MOD_DEFAULT[$i]}" = "1" ] && TOTAL_BYTES=$((TOTAL_BYTES+sz))
                            echo -e "  $((i+1)). [${tag}] ${MOD_NAMES[$i]}  $(fmt_size "$sz")  ${fc}文件  ${MOD_PATHS[$i]}${note}"; done
                        _total_note=""; [ "$TOTAL_BYTES" -gt 47185920 ] && _total_note=" ${red}(超45MB推不了TG)${plain}"
                        echo -e "  默认预计: $(fmt_size "$TOTAL_BYTES")${_total_note}"
                    else
                        echo -e "${yellow}没扫到资产，下一步可加路径${plain}"; fi
                    OPT_NUMS=""; DEF_NUM=""
                    for i in "${!MOD_NAMES[@]}"; do
                        if [ "${MOD_DEFAULT[$i]}" = "0" ]; then OPT_NUMS="$OPT_NUMS $((i+1))"; elif [ -z "$DEF_NUM" ]; then DEF_NUM=$((i+1)); fi; done
                    echo -e "回车=只打[默认打]"
                    [ -n "$OPT_NUMS" ] && echo -e "  输${OPT_NUMS}=默认+这几项可选"
                    [ -n "$DEF_NUM" ] && echo -e "  输 $DEF_NUM=去掉第$DEF_NUM项"
                    echo -e "  ${red}输0=返回${plain}"
                    echo -e -n "${yellow}👉 回车/编号(0返回): ${plain}"; vk_read pack_confirm || { rm -f /root/crontab_backup.txt; break; }
                    pack_confirm="${pack_confirm//、/,}"; pack_confirm="${pack_confirm//，/,}"; pack_confirm="${pack_confirm//；/,}"; pack_confirm="${pack_confirm//;/,}"; pack_confirm="${pack_confirm// /,}"
                    _pack_norm=""; for tok in ${pack_confirm//,/ }; do case "$tok" in ''|*[!0-9]*) _pack_norm="${_pack_norm:+$_pack_norm,}$tok" ;; *) _pack_norm="${_pack_norm:+$_pack_norm,}$((10#$tok))" ;; esac; done; pack_confirm="$_pack_norm"
                    if [ "$pack_confirm" = "0" ]; then
                        rm -f /root/crontab_backup.txt; echo -e "${yellow}已取消。${plain}"; continue; fi
                    for tok in ${pack_confirm//,/ }; do
                        case "$tok" in ''|*[!0-9]*) echo -e "${yellow}⚠️ 编号$tok不懂，忽略${plain}" ;;
                            *) [ "$tok" -lt 1 ] || [ "$tok" -gt ${#MOD_NAMES[@]} ] && echo -e "${yellow}⚠️ 无第$tok项，忽略(共${#MOD_NAMES[@]}项)${plain}" ;; esac; done
                    BACKUP_ITEMS=()
                    for i in "${!MOD_NAMES[@]}"; do
                        sel="${MOD_DEFAULT[$i]}"
                        case ",${pack_confirm// /}," in *",$((i+1)),"*) [ "$sel" = "1" ] && sel=0 || sel=1 ;; esac
                        if [ "$sel" = "1" ]; then BACKUP_ITEMS+=(${MOD_PATHS[$i]});
                        elif [ "${MOD_DEFAULT[$i]}" = "1" ]; then echo -e "⏭️  不打 ${MOD_NAMES[$i]}"; fi; done
                    LAST_CUSTOM=()
                    [ -f /etc/velkeep_backup.conf ] && mapfile -t LAST_CUSTOM < /etc/velkeep_backup.conf
                    echo -e "${yellow}⚠️别打包token/密钥！${plain}"
                    if [ ${#LAST_CUSTOM[@]} -gt 0 ]; then
                        echo -e "上次自定义: ${LAST_CUSTOM[*]}"
                        vk_read custom_path "👉 额外目录？回车用上次，输路径改选，0跳过: " || { rm -f /root/crontab_backup.txt; break; }
                    else
                        vk_read custom_path "👉 额外目录？回车/0跳过: " || { rm -f /root/crontab_backup.txt; break; }; fi
                    NEW_CUSTOM=()
                    if [ "$custom_path" = "0" ]; then
                        echo -e "${yellow}已跳过${plain}"
                    elif [ -z "$custom_path" ] && [ ${#LAST_CUSTOM[@]} -gt 0 ]; then
                        for custom_path in "${LAST_CUSTOM[@]}"; do
                            [ -e "$custom_path" ] && BACKUP_ITEMS+=("$custom_path") && NEW_CUSTOM+=("$custom_path") && echo -e "📦 已加: ${yellow}$custom_path${plain}"; done
                    else
                        while [ -n "$custom_path" ] && [ "$custom_path" != "0" ]; do
                            if [ ! -e "$custom_path" ]; then
                                echo -e "${red}找不到，跳过: $custom_path${plain}"
                            elif echo "$custom_path" | grep -qiE 'token|secret|\.key$|id_rsa|id_ed25519|credential'; then
                                echo -e "${red}⚠️像密钥: $custom_path${plain}"
                                vk_read confirm_secret "👉 打进包？(y/n)[n]: " || { rm -f /root/crontab_backup.txt; break; }
                                if [[ "${confirm_secret,,}" == "y" ]]; then BACKUP_ITEMS+=("$custom_path"); NEW_CUSTOM+=("$custom_path"); echo -e "📦 已加: ${yellow}$custom_path${plain}"; else echo -e "${yellow}已跳过。${plain}"; fi
                            else
                                BACKUP_ITEMS+=("$custom_path"); NEW_CUSTOM+=("$custom_path"); echo -e "📦 已加: ${yellow}$custom_path${plain}"; fi
                            vk_read custom_path "👉 再加路径(回车/0结束): " || { rm -f /root/crontab_backup.txt; break; }; done; fi
                    if [ ${#NEW_CUSTOM[@]} -gt 0 ]; then printf '%s\n' "${NEW_CUSTOM[@]}" > /etc/velkeep_backup.conf; chmod 600 /etc/velkeep_backup.conf; fi
                    [ -f /etc/velkeep_backup.conf ] && BACKUP_ITEMS+=("/etc/velkeep_backup.conf")
                    case " ${BACKUP_ITEMS[*]} " in *" /root/crontab_backup.txt "*) ;; *) rm -f /root/crontab_backup.txt ;; esac
                    if [ ${#BACKUP_ITEMS[@]} -eq 0 ]; then
                        echo -e "${red}❌ 无可打包，已取消${plain}"; rm -f /root/crontab_backup.txt; continue; fi
                    MANIFEST="/root/.velkeep_filelist.txt"
                    : > "$MANIFEST"
                    while IFS= read -r -d '' f; do
                        printf '%s\t%s\n' "$(sha256sum < "$f" | cut -d' ' -f1)" "$f" >> "$MANIFEST"
                    done < <(find "${BACKUP_ITEMS[@]}" -type f ! -name '.velkeep_filelist.txt' -print0 2>/dev/null)
                    BACKUP_ITEMS+=("$MANIFEST")
                    vk_read_secret backup_pwd "🔐 加密密码(不显示，恢复用同一个；留空不加密/不推TG): " || { rm -f "$MANIFEST" /root/crontab_backup.txt; echo -e "${yellow}已中断，未生成包${plain}"; break; }
                    if [ -n "$backup_pwd" ]; then
                        vk_read_secret backup_pwd2 "🔐 再输一遍: " || { backup_pwd=""; rm -f "$MANIFEST" /root/crontab_backup.txt; echo -e "${yellow}已中断，未生成包${plain}"; break; }
                        if [ "$backup_pwd" != "$backup_pwd2" ]; then
                            backup_pwd=""; backup_pwd2=""
                            rm -f "$MANIFEST" /root/crontab_backup.txt
                            echo -e "${red}❌ 两次密码不同，已取消。重选1再打${plain}"
                            continue; fi
                        backup_pwd2=""; fi
                    BACKUP_FILE="/root/Velkeep_Assets_Backup_$(TZ=Asia/Taipei date +%Y%m%d_%H%M%S).tar.gz"
                    _bak_n=1
                    while [ -e "$BACKUP_FILE" ] || [ -e "$BACKUP_FILE.enc" ]; do
                        BACKUP_FILE="/root/Velkeep_Assets_Backup_$(TZ=Asia/Taipei date +%Y%m%d_%H%M%S)_${_bak_n}.tar.gz"
                        _bak_n=$((_bak_n + 1)); done
                    VK_INTERRUPTED=0
                    if ! tar --exclude=/root/Velkeep_Assets_Backup.tar.gz --exclude='/root/Velkeep_Assets_Backup_*.tar.gz*' -czpPf "$BACKUP_FILE" "${BACKUP_ITEMS[@]}"; then
                        if vk_interrupted; then VK_INTERRUPTED=0; echo -e "${yellow}已中断，半成品已删，原文件未动${plain}"
                        else echo -e "${red}❌ 打包失败，半成品已删。看tar报错${plain}"; fi
                        rm -f "$BACKUP_FILE" "$MANIFEST" /root/crontab_backup.txt; backup_pwd=""; continue; fi
                    rm -f "$MANIFEST" /root/crontab_backup.txt; chmod 600 "$BACKUP_FILE" 2>/dev/null || echo -e "${yellow}⚠️ 权限非600，自己chmod 600 $BACKUP_FILE${plain}"
                    if [ -n "$backup_pwd" ]; then
                        VK_INTERRUPTED=0
                        if VK_BACKUP_PWD="$backup_pwd" openssl enc -aes-256-cbc -salt -pbkdf2 -pass env:VK_BACKUP_PWD -in "$BACKUP_FILE" -out "$BACKUP_FILE.enc" && [ -s "$BACKUP_FILE.enc" ]; then
                            rm -f "$BACKUP_FILE"; BACKUP_FILE="$BACKUP_FILE.enc"; chmod 600 "$BACKUP_FILE" 2>/dev/null || echo -e "${yellow}⚠️ 加密包权限非600，自己chmod 600${plain}"
                            echo -e "${green}✅ 已加密，密码记牢${plain}"
                        elif vk_interrupted; then
                            VK_INTERRUPTED=0
                            echo -e "${yellow}已中断加密，只留未加密包，不推TG${plain}"; rm -f "$BACKUP_FILE.enc"; backup_pwd=""
                        else
                            echo -e "${red}❌ 加密失败，只留未加密包${plain}"; rm -f "$BACKUP_FILE.enc"; backup_pwd=""; fi
                    else
                        echo -e "${yellow}⚠️ 未加密，可能含凭证，妥善存放${plain}"; fi
                    SSH_PORT=$(grep -iE "^Port " /etc/ssh/sshd_config 2>/dev/null | awk '{print $2}'); [ -z "$SSH_PORT" ] && SSH_PORT="22"
                    echo -e "${green}🎉 完成: ${cyan}$BACKUP_FILE${plain} ($(fmt_size "$(stat -c %s "$BACKUP_FILE" 2>/dev/null || echo 0)"))"
                    TG_OK=0
                    if [ -f /etc/velkeep_tg.conf ]; then
                        ( source /etc/velkeep_tg.conf; [ -n "$GLOBAL_TG_TOKEN" ] && [ -n "$GLOBAL_TG_CHATID" ] ) && TG_OK=1; fi
                    PKG_BYTES=$(stat -c %s "$BACKUP_FILE" 2>/dev/null || echo 0)
                    if [ "$TG_OK" = "1" ] && [ "$PKG_BYTES" -gt 47185920 ]; then
                        echo -e "${red}⚠️ 包 $(fmt_size "$PKG_BYTES") 超45MB，推不了TG${plain}"
                        vk_read big_choice "👉 回车存本地，s看分包: " || break
                        if [ "$big_choice" = "s" ]; then
                            echo -e "分包: ${green}split -b 40M $BACKUP_FILE $BACKUP_FILE.part-${plain}分片传；新机合并: ${green}cat $BACKUP_FILE.part-* > $(basename "$BACKUP_FILE")${plain} 再 vk restore。\n或回22号分两次打"; fi
                        echo -e "${yellow}包只留本地: $BACKUP_FILE${plain}"
                    elif [ "$TG_OK" = "1" ]; then
                        vk_read send_tg "👉 推TG？(回车推，n跳过): " || send_tg="n"
                        if [[ "${send_tg,,}" != "n" ]]; then
                            if [ -z "$backup_pwd" ]; then
                                echo -e "${red}❌ 无密码不发明文TG，只留本地${plain}"
                            else
                                TG_FLAG=$(mktemp /tmp/velkeep-tgflag.XXXXXX 2>/dev/null)
                                (
                                    source /etc/velkeep_tg.conf
                                    CAPTION="🔐 <b>[Velkeep 加密备份]</b>
主机: <code>$(hostname)</code>
台北时间: <code>$(TZ=Asia/Taipei date +'%Y-%m-%d %H:%M')</code>
⚠️ <b>用刚设密码解密</b>"
                                    TG_RESP=$(curl -s -F "chat_id=$GLOBAL_TG_CHATID" -F "document=@$BACKUP_FILE" -F "caption=$CAPTION" -F "parse_mode=HTML" "https://api.telegram.org/bot$GLOBAL_TG_TOKEN/sendDocument")
                                    if echo "$TG_RESP" | grep -q '"ok":true'; then
                                        rm -f "$BACKUP_FILE"; [ -n "$TG_FLAG" ] && echo 1 > "$TG_FLAG"
                                        echo -e "${green}✅ TG推送成功，本地包已删，去Bot查收${plain}"
                                    else
                                        echo -e "${red}❌ 推送失败(Token/ID或网络)，本地包保留${plain}"; fi
                                ); fi; fi; fi
                    backup_pwd=""
                    [ -n "${TG_FLAG:-}" ] && [ ! -s "$TG_FLAG" ] && rm -f "$TG_FLAG"
                    echo -e "\n${yellow}恢复到新机：${plain}"
                    if [ -n "${TG_FLAG:-}" ] && [ -s "$TG_FLAG" ]; then
                        rm -f "$TG_FLAG"; TG_FLAG=""
                        echo -e "  1. 电脑TG里下载包\n  2. 电脑PowerShell上传新机(路径按实际改，端口/IP换新机)：\n     ${green}scp -P 22 \"D:\\Downloads\\Telegram Desktop\\$(basename "$BACKUP_FILE")\" root@新机IP:/root/${plain}"
                    else
                        echo -e "  1. 电脑PowerShell下载包(旧IP换本机IP)：\n     ${green}scp -P $SSH_PORT root@旧IP:$BACKUP_FILE ./${plain}\n  2. 上传新机(路径按实际改，端口/IP换新机)：\n     ${green}scp -P 22 $(basename "$BACKUP_FILE") root@新机IP:/root/${plain}"; fi
                    echo -e "  3. 新机装面板：${green}bash <(curl -Ls https://raw.githubusercontent.com/VeloxSpace/velkeep/main/install.sh)${plain}\n  4. 新机 ${green}vk restore${plain}，输密码恢复" ;;
                2)
                    echo -e "\n${blue}--- 🤝 加子机 ---${plain}\n生成密钥写入目标机"
                    vk_read target_ip "👉 子机IP(回车取消): " || break
                    [ -z "$target_ip" ] && continue
                    if ! mkdir -p ~/.ssh || ! chmod 700 ~/.ssh || [ "$(stat -c %a ~/.ssh 2>/dev/null)" != "700" ]; then
                        echo -e "${red}❌ ~/.ssh/700失败，未加${plain}"; continue; fi
                    if [ ! -f ~/.ssh/velkeep_fleet_rsa ]; then
                        echo -e "${yellow}生成密钥...${plain}"
                        if ! ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/velkeep_fleet_rsa >/dev/null 2>&1 || [ ! -f ~/.ssh/velkeep_fleet_rsa.pub ]; then
                            echo -e "${red}❌ 密钥生成失败，未加${plain}"; continue; fi
                        chmod 600 ~/.ssh/velkeep_fleet_rsa ~/.ssh/velkeep_fleet_rsa.pub 2>/dev/null; fi
                    if [ -n "$target_ip" ]; then
                        vk_read target_port "👉 SSH端口(默认22): " || break
                        [ -z "$target_port" ] && target_port=22
                        echo -e "\n${cyan}连接中：输yes，再输root密码${plain}"
                        ssh-copy-id -i ~/.ssh/velkeep_fleet_rsa.pub -p "$target_port" "root@$target_ip"
                        if [ $? -eq 0 ]; then
                            echo "$target_ip:$target_port" >> /root/.velkeep_fleet_nodes.txt
                            sort -u /root/.velkeep_fleet_nodes.txt -o /root/.velkeep_fleet_nodes.txt
                            echo -e "${green}✅ 互信成功 [$target_ip]${plain}"
                        else
                            echo -e "${red}❌ 互信失败，查IP/端口/密码${plain}"; fi
                    fi ;;
                3)
                    if [ ! -s /root/.velkeep_fleet_nodes.txt ]; then
                        echo -e "\n${red}⚠️ 无子机，先选2添加${plain}"
                    else
                        echo -e "\n${blue}--- 🚀 群发指令 ---${plain}\n子机："
                        awk -F: '{print " - 🟢 IP: "$1" ("$2")"}' /root/.velkeep_fleet_nodes.txt
                        echo -e "${cyan}--------------------------------------------------------${plain}\n💡 如 ${yellow}uptime${plain}/${yellow}df -h${plain}(重启/关机会断开子机)"
                        vk_read fleet_cmd "👉 指令(回车取消): " || break
                        [ -z "$fleet_cmd" ] && continue
                        if [ -n "$fleet_cmd" ]; then
                            _fleet_n=$(grep -c . /root/.velkeep_fleet_nodes.txt)
                            echo -e "\n${red}⚠️ 将在${_fleet_n}台执行: ${fleet_cmd}${plain}"
                            vk_read _fleet_confirm "👉 群发？(y/n)[n]: " || break
                            if [[ "${_fleet_confirm,,}" != "y" ]]; then
                                echo -e "${yellow}已取消${plain}"; continue; fi
                            echo -e "\n${purple}📡 群发中...${plain}"
                            _fleet_ok=0; _fleet_fail=0; VK_INTERRUPTED=0
                            for node in $(cat /root/.velkeep_fleet_nodes.txt); do
                                ip=$(echo "$node" | cut -d: -f1)
                                port=$(echo "$node" | cut -d: -f2)
                                echo -e "\n${yellow}[$ip]：${plain}"
                                ssh -i ~/.ssh/velkeep_fleet_rsa -o ConnectTimeout=10 -o StrictHostKeyChecking=no -p "$port" "root@$ip" "$fleet_cmd"; _fleet_rc=$?
                                if [ "$_fleet_rc" -eq 0 ]; then _fleet_ok=$((_fleet_ok+1))
                                else _fleet_fail=$((_fleet_fail+1)); echo -e "${red}[$ip]失败($_fleet_rc)${plain}"; fi
                                if vk_interrupted; then VK_INTERRUPTED=0; echo -e "${yellow}已中断，后面未发${plain}"; break; fi; done
                            if [ "$_fleet_fail" -eq 0 ]; then echo -e "\n${green}🎉 群发完：${_fleet_ok}台成功${plain}"
                            else echo -e "\n${yellow}群发完：成功${_fleet_ok}，失败${_fleet_fail}(看上面)${plain}"; fi; fi
                    fi ;;
                4)
                    echo -e "\n${blue}--- 🗑️ 解散子机 ---${plain}\n${yellow}逐台撤子机公钥，再删本地名单/密钥。撤不掉会报${plain}"
                    vk_read confirm_disband "⚠️ 解散子机(撤公钥+删名单/密钥)？(y/n)[n]: " || break
                    if [[ "${confirm_disband,,}" == "y" ]]; then
                        _revoke_fail=""
                        if [ -s /root/.velkeep_fleet_nodes.txt ] && [ -f ~/.ssh/velkeep_fleet_rsa ] && [ -f ~/.ssh/velkeep_fleet_rsa.pub ]; then
                            _fleet_pub=$(cat ~/.ssh/velkeep_fleet_rsa.pub)
                            for node in $(cat /root/.velkeep_fleet_nodes.txt); do
                                ip=$(echo "$node" | cut -d: -f1); port=$(echo "$node" | cut -d: -f2); [ -z "$port" ] && port=22
                                echo -e "${cyan}撤 $ip 公钥...${plain}"
                                if printf '%s\n' "$_fleet_pub" | ssh -i ~/.ssh/velkeep_fleet_rsa -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no -p "$port" "root@$ip" 'IFS= read -r k; f="$HOME/.ssh/authorized_keys"; [ -f "$f" ] || exit 0; grep -qxF -- "$k" "$f" || exit 0; grep -vxF -- "$k" "$f" > "$f.velkeep.tmp"; [ $? -le 1 ] || exit 1; chmod 600 "$f.velkeep.tmp" && mv "$f.velkeep.tmp" "$f" && ! grep -qxF -- "$k" "$f"'; then
                                    echo -e "${green}✅ $ip 公钥已撤${plain}"
                                else
                                    echo -e "${red}❌ $ip公钥未撤，自己去删authorized_keys里velkeep行${plain}"
                                    _revoke_fail="$_revoke_fail $ip"
                                fi; done
                            _fleet_pub=""
                        elif [ -s /root/.velkeep_fleet_nodes.txt ]; then
                            echo -e "${yellow}⚠️ 本地密钥不在，无法自动撤，自己去每台删authorized_keys里velkeep行${plain}"
                            _revoke_fail=" 全部(无密钥)"; fi
                        if [ -n "$_revoke_fail" ]; then
                            vk_read _disband_anyway "⚠️ 公钥未撤:$_revoke_fail。仍删名单/密钥？删后无法自动撤。(y/n)[n]: " || break
                            if [[ "${_disband_anyway,,}" != "y" ]]; then
                                echo -e "${yellow}已停，名单/密钥保留，修好再解散${plain}"
                                continue; fi; fi
                        rm -f /root/.velkeep_fleet_nodes.txt ~/.ssh/velkeep_fleet_rsa ~/.ssh/velkeep_fleet_rsa.pub
                        if [ ! -f /root/.velkeep_fleet_nodes.txt ] && [ ! -f ~/.ssh/velkeep_fleet_rsa ]; then
                            if [ -z "$_revoke_fail" ]; then
                                echo -e "${green}✅ 已解散：公钥已撤，名单/密钥已删${plain}"
                            else
                                echo -e "${yellow}⚠️ 名单/密钥已删，未撤公钥:$_revoke_fail，自己删${plain}"; fi
                        else
                            echo -e "${red}❌ 没删净，自己查${plain}"; fi
                    else
                        echo -e "${yellow}已取消。${plain}"
                    fi ;;
                0) break ;;
                *) echo -e "\n${red}❌ 无效${plain}" ;; esac
            if [[ "$fleet_choice" != "0" ]]; then
                echo ""
                vk_read _vk_pause "👉 回车继续" || break; fi
        done ;;
     23)
        clear
        echo -e "\n${blue}=== 🔍 Velkeep 资产扫描 ===${plain}\n${yellow}只读，不改东西${plain}\n"
        SCAN_P="${VELKEEP_SCAN_PREFIX:-}"
        echo -e "${cyan}📡 一：端口监听${plain}\n--------------------------------------------------------"
        command -v ss >/dev/null 2>&1 || echo -e "  ${yellow}测不到监听(无ss)，下面不算数${plain}"
        for scan_proto in tcp udp; do
            declare -A scan_map=()
            while read -r scan_line; do
                scan_port=$(echo "$scan_line" | awk '{print $4}' | awk -F':' '{print $NF}')
                scan_proc=$(echo "$scan_line" | grep -oP 'users:\(\("\K[^"]+')
                [ -n "$scan_port" ] && scan_proc="${scan_proc:-未知}" && scan_map["$scan_proc"]="${scan_map[$scan_proc]}$scan_port,"
            done < <(ss -${scan_proto:0:1}lnp 2>/dev/null | tail -n +2)
            if [ ${#scan_map[@]} -gt 0 ]; then
                scan_out=""
                for scan_k in $(printf '%s\n' "${!scan_map[@]}" | sort | head -n 8); do
                    scan_out="$scan_out $scan_k(${scan_map[$scan_k]%,})"; done
                echo -e "  ${scan_proto^^}:$scan_out"
            else
                echo -e "  ${scan_proto^^}: 无监听"; fi
            unset scan_map; done
        echo -e "\n${cyan}🧬 二：服务与定时${plain}\n--------------------------------------------------------"
        IGNORE_SVCS="systemd|ssh|cron|dbus|getty|polkit|rsyslog|network|ufw|kmod|apparmor|user@|modprobe|resolv|auditd|multipath|unattended|rsync|logrotate|cloud-|google-|amazon-|aliyun|qcloud|tat_agent|snapd|lvm2|apport|blk-availability|chrony|netfilter|finalrd|systemd-journald"
        scan_svcs=$(systemctl list-units --type=service --state=active --no-pager 2>/dev/null | awk '{print $1}' | grep '\.service' | grep -vE "$IGNORE_SVCS" | sed 's/\.service$//')
        scan_svc_n=$(printf '%s\n' "$scan_svcs" | grep -c .)
        echo -e "  服务${scan_svc_n}: $(printf '%s\n' "$scan_svcs" | head -n 14 | paste -sd' ' -)"
        scan_timers=$(systemctl list-timers --no-pager --no-legend 2>/dev/null | awk '{print $(NF-1)}' | grep '\.timer' | sed 's/\.timer$//')
        scan_timer_n=$(printf '%s\n' "$scan_timers" | grep -c .)
        echo -e "  定时器${scan_timer_n}: $(printf '%s\n' "$scan_timers" | head -n 10 | paste -sd' ' -)"
        scan_cron_n=$(crontab -l 2>/dev/null | grep -cvE '^\s*(#|$)')
        scan_cron_users=$(ls "$SCAN_P/var/spool/cron/crontabs" 2>/dev/null | paste -sd' ' -)
        scan_cron_d=$(ls "$SCAN_P/etc/cron.d" 2>/dev/null | grep -c .)
        echo -e "  定时: root ${scan_cron_n:-0} | 用户 ${scan_cron_users:-无} | cron.d ${scan_cron_d:-0}\n\n${cyan}🐳 三：Docker${plain}\n--------------------------------------------------------"
        if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
            scan_c_run=$(docker ps -q 2>/dev/null | grep -c .)
            scan_c_all=$(docker ps -aq 2>/dev/null | grep -c .)
            scan_img_n=$(docker images -q 2>/dev/null | sort -u | grep -c .)
            scan_vol_n=$(docker volume ls -q 2>/dev/null | grep -c .)
            scan_df=$(docker system df --format '{{.Type}} {{.Size}}' 2>/dev/null | paste -sd' ' -)
            echo -e "  容器 ${scan_c_run}/${scan_c_all} | 镜像${scan_img_n} | 卷${scan_vol_n}"
            [ -n "$scan_df" ] && echo -e "  占用: $scan_df"
            docker ps --format "  📦 {{.Names}} | {{.Image}} | {{.Status}}" 2>/dev/null | head -n 6
        elif command -v docker >/dev/null 2>&1; then
            echo -e "  ⚪ Docker未跑"
        else
            echo -e "  ⚪ 无Docker"; fi
        echo -e "\n${cyan}🌐 四：Nginx 站点${plain}\n--------------------------------------------------------"
        NGINX_DIR="${VELKEEP_NGINX_DIR:-/etc/nginx}"
        if command -v nginx >/dev/null 2>&1; then
            ngx_ver=$(nginx -v 2>&1 | sed 's/.*nginx\///')
            if systemctl is-active --quiet nginx 2>/dev/null || pgrep -x nginx >/dev/null 2>&1; then ngx_stat="运行✅"; else ngx_stat="未运行 ⚠️"; fi
            ngx_ports=$(ss -tlnp 2>/dev/null | grep -i nginx | awk '{print $4}' | awk -F: '{print $NF}' | sort -un | paste -sd, -)
            echo -e "  版 $ngx_ver | $ngx_stat | 监听 ${ngx_ports:-无}"
            if nginx -t >/dev/null 2>&1; then echo -e "  配置: ✅"; else echo -e "  配置: ❌ 跑nginx -t"; fi
            ngx_found=0; ngx_shown=0
            for ngx_f in "$NGINX_DIR"/sites-enabled/* "$NGINX_DIR"/conf.d/*.conf; do
                [ -f "$ngx_f" ] || continue
                ngx_names=$(sed 's/#.*//' "$ngx_f" 2>/dev/null | grep -E '(^|[[:space:]{])server_name[[:space:]]' | sed -E 's/.*server_name[[:space:]]+//; s/[;}].*//' | paste -sd' ' -)
                ngx_listen=$(sed 's/#.*//' "$ngx_f" 2>/dev/null | grep -E '(^|[[:space:]{])listen[[:space:]]' | sed -E 's/.*listen[[:space:]]+//; s/[[:space:];}].*//' | sort -uV | paste -sd, -)
                [ -n "$ngx_names$ngx_listen" ] || continue
                ngx_found=$((ngx_found+1))
                if [ "$ngx_shown" -lt 6 ]; then
                    printf "  🌍 站点 \033[1;33m%-30s\033[0m | 监听 %s\n" "${ngx_names:-（无）}" "${ngx_listen:-无}"
                    ngx_shown=$((ngx_shown+1))
                fi; done
            [ "$ngx_found" = "0" ] && echo -e "  ⚪ 无站点配置"
            [ "$ngx_found" -gt 6 ] && echo -e "  …共$ngx_found个，只列6个"
        else
            echo -e "  ⚪ 无Nginx"; fi
        echo -e "\n${cyan}🌿 五：Git 仓库${plain}\n--------------------------------------------------------"
        if command -v git >/dev/null 2>&1; then
            git_repos=$(timeout 10 find ${VELKEEP_GIT_ROOTS:-/root /opt /srv /var/www /home} -maxdepth 4 -name .git -type d -prune 2>/dev/null | head -n 8)
            if [ -n "$git_repos" ]; then
                echo "$git_repos" | while read -r git_d; do
                    repo_dir=$(dirname "$git_d")
                    branch=$(timeout 3 git -C "$repo_dir" branch --show-current 2>/dev/null)
                    [ -n "$branch" ] || branch=$(timeout 3 git -C "$repo_dir" rev-parse --abbrev-ref HEAD 2>/dev/null)
                    last=$(timeout 3 git -C "$repo_dir" log -1 --format='%h %ad' --date=short 2>/dev/null)
                    if [ -n "$(timeout 3 git --no-optional-locks -C "$repo_dir" status --porcelain 2>/dev/null | head -n 1)" ]; then dirty="有改动⚠️"; else dirty="干净 ✅"; fi
                    printf "  🌿 仓库 \033[1;33m%-30s\033[0m | 分支%s | 最近%s | %s\n" "$repo_dir" "${branch:-?}" "${last:-无提交}" "$dirty"; done
            else
                echo -e "  ⚪ 未找到Git仓库"; fi
        else
            echo -e "  ⚪ 无Git"; fi
        echo -e "\n${cyan}🗄️ 六：数据库${plain}\n--------------------------------------------------------"
        scan_db_found=0
        for scan_db in "MySQL/MariaDB:$SCAN_P/var/lib/mysql" "PostgreSQL:$SCAN_P/var/lib/postgresql" "Redis:$SCAN_P/var/lib/redis" "MongoDB:$SCAN_P/var/lib/mongodb"; do
            scan_db_name="${scan_db%%:*}"; scan_db_dir="${scan_db#*:}"
            if [ -d "$scan_db_dir" ]; then
                scan_db_found=1
                echo -e "  $scan_db_name: $scan_db_dir | $(timeout 8 du -sh "$scan_db_dir" 2>/dev/null | awk '{print $1}')"
            fi; done
        scan_sqlite=$(timeout 8 find ${VELKEEP_GIT_ROOTS:-/root /opt /srv /var/www /home} -maxdepth 4 \( -name '*.db' -o -name '*.sqlite' -o -name '*.sqlite3' \) -type f 2>/dev/null | head -n 6)
        if [ -n "$scan_sqlite" ]; then
            scan_db_found=1
            echo "$scan_sqlite" | while read -r scan_f; do
                echo -e "  SQLite: $scan_f | $(timeout 5 du -h "$scan_f" 2>/dev/null | awk '{print $1}')"; done
        fi
        [ "$scan_db_found" = "0" ] && echo -e "  ⚪ 无数据库目录"
        echo -e "\n${cyan}👤 七：账号与密钥${plain}\n--------------------------------------------------------"
        scan_users=$(awk -F: '($3==0 || $3>=1000) && $7 !~ /(nologin|false)$/ {print $1}' "$SCAN_P/etc/passwd" 2>/dev/null | paste -sd' ' -)
        echo -e "  用户: ${scan_users:-无}"
        scan_keys=0
        for scan_kf in "$SCAN_P/root/.ssh/authorized_keys" "$SCAN_P"/home/*/.ssh/authorized_keys; do
            [ -f "$scan_kf" ] && scan_keys=$((scan_keys + $(awk '$0 !~ /^[[:space:]]*#/ && /(^|[[:space:]])(ssh-ed25519|ssh-rsa|ecdsa-sha2-|sk-ssh-ed25519|sk-ecdsa-sha2-)/ {c++} END {print c+0}' "$scan_kf" 2>/dev/null))); done
        scan_ssh_port=$(sshd -T 2>/dev/null | awk '$1=="port"{print $2; exit}')
        [ -n "$scan_ssh_port" ] || scan_ssh_port=$(grep -hE '^\s*Port\s+' "$SCAN_P/etc/ssh/sshd_config" "$SCAN_P"/etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk '{print $2; exit}')
        scan_ssh_pw=$(sshd -T 2>/dev/null | awk '$1=="passwordauthentication"{print $2; exit}')
        echo -e "  公钥${scan_keys} | SSH端口${scan_ssh_port:-22} | 密码登录 ${scan_ssh_pw:-未知}\n\n${cyan}🧱 八：防火墙${plain}\n--------------------------------------------------------"
        scan_fw=""
        if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
            scan_ufw_n=$(ufw status numbered 2>/dev/null | grep -cE '^\[ *[0-9]+\]')
            [ "${scan_ufw_n:-0}" -eq 0 ] && scan_ufw_n=$(ufw status 2>/dev/null | grep -ciE 'allow|deny|reject|limit')
            scan_fw="ufw | 规则${scan_ufw_n:-0}"
        elif systemctl is-active --quiet firewalld 2>/dev/null; then
            scan_fw="firewalld | 区域 $(firewall-cmd --get-active-zones 2>/dev/null | grep -cv 'interfaces:')"
        elif command -v nft >/dev/null 2>&1 && [ -n "$(nft list ruleset 2>/dev/null | head -n 1)" ]; then
            scan_fw="nftables | 规则行 $(nft list ruleset 2>/dev/null | grep -c .)"
        elif command -v iptables >/dev/null 2>&1 && [ -n "$(iptables -S 2>/dev/null | head -n 1)" ]; then
            scan_ipt_rules=$(iptables -S 2>/dev/null | grep -vc '^-P')
            scan_ipt_policy=$(iptables -S 2>/dev/null | awk '$1=="-P" && $2=="INPUT" {print $3; exit}')
            if [ "${scan_ipt_rules:-0}" -gt 0 ]; then
                scan_fw="iptables | 规则${scan_ipt_rules} | INPUT ${scan_ipt_policy:-未知}"
            elif [ "$scan_ipt_policy" = "DROP" ] || [ "$scan_ipt_policy" = "REJECT" ]; then
                scan_fw="iptables | INPUT ${scan_ipt_policy}(无规则)"
            fi
        fi
        if [ -n "$scan_fw" ]; then echo -e "  $scan_fw"; else echo -e "  ${red}⚠️ 无启用防火墙${plain}"; fi
        echo -e "\n${cyan}💾 九：磁盘${plain}\n--------------------------------------------------------"
        df -hP -x tmpfs -x devtmpfs -x overlay 2>/dev/null | tail -n +2 | head -n 6 | while read -r scan_fs scan_size scan_used scan_avail scan_pct scan_mnt; do
            scan_warn=""; [ "${scan_pct%\%}" -ge 85 ] 2>/dev/null && scan_warn=" ${red}⚠️ 快满${plain}"
            echo -e "  $scan_mnt: $scan_used/$scan_size ($scan_pct)$scan_warn"; done
        scan_inode=$(df -iP -x tmpfs -x devtmpfs -x overlay 2>/dev/null | tail -n +2 | awk '{gsub(/%/,"",$5); if($5>=85) print $6" "$5"%"}' | paste -sd' ' -)
        [ -n "$scan_inode" ] && echo -e "  ${red}⚠️ inode 快满: $scan_inode${plain}"
        scan_swap=$(awk 'NR>1{printf "%s %sMB ", $1, $3/1024}' "$SCAN_P/proc/swaps" 2>/dev/null)
        echo -e "  Swap: ${scan_swap:-无}\n\n${cyan}💽 十：备份与大文件${plain}\n--------------------------------------------------------"
        scan_bak=$(timeout 8 find ${VELKEEP_GIT_ROOTS:-/root /opt /srv /var/www /home} -maxdepth 3 \( -name '*.tar.gz' -o -name '*.tgz' -o -name '*.enc' -o -name '*.zip' \) -type f 2>/dev/null | head -n 6)
        if [ -n "$scan_bak" ]; then
            echo "$scan_bak" | while read -r scan_f; do
                echo -e "  📦 备份: $scan_f | $(timeout 5 du -h "$scan_f" 2>/dev/null | awk '{print $1}')"; done
        else
            echo -e "  ⚪ 未找到备份包"
        fi
        [ -d "$SCAN_P/var/log" ] && echo -e "  日志: $(timeout 8 du -sh "$SCAN_P/var/log" 2>/dev/null | awk '{print $1}')"
        echo -e "  大文件 Top 8:"
        timeout 15 du -sh ${VELKEEP_BIG_PATHS:-/opt/* /var/www/* /root/* /home/* /usr/local/bin/* /usr/local/etc/* /root/.acme.sh/* /etc/nginx/conf.d/* /etc/x-ui /etc/3x-ui /etc/sing-box /etc/xray /etc/v2ray} 2>/dev/null \
          | grep -vE "google-cloud-ops-agent" \
          | grep -E "^[0-9.]+[BKMGT]" \
          | sort -rh | head -n 8 | while read size path; do
            printf "  📁 路径 \033[1;33m%-30s\033[0m | 大小 \033[1;31m%s\033[0m\n" "$path" "$size"; done
        echo -e "\n${cyan}🔐 十一：证书清单${plain}\n--------------------------------------------------------"
        scan_cert_found=0
        scan_acme=""
        [ -f "$SCAN_P/root/.acme.sh/acme.sh" ] && scan_acme="$SCAN_P/root/.acme.sh/acme.sh"
        [ -z "$scan_acme" ] && [ -z "$SCAN_P" ] && scan_acme=$(vk_find_acme_bin)
        [ -z "$scan_acme" ] && [ -f "$HOME/.acme.sh/acme.sh" ] && scan_acme="$HOME/.acme.sh/acme.sh"
        if [ -n "$scan_acme" ]; then
            scan_certs=$("$scan_acme" --list 2>/dev/null | awk 'NR>1 && NF>=2 {print "  🔐 "$1" | 续签日 "$NF}')
            if [ -n "$scan_certs" ]; then echo "$scan_certs"; scan_cert_found=1; fi
        fi
        if [ -d "$SCAN_P/etc/letsencrypt/live" ]; then
            for scan_cf in $(timeout 5 find "$SCAN_P/etc/letsencrypt/live" -maxdepth 2 -name cert.pem 2>/dev/null | head -n 10); do
                scan_cd=$(basename "$(dirname "$scan_cf")")
                scan_ce=$(openssl x509 -enddate -noout -in "$scan_cf" 2>/dev/null | cut -d= -f2)
                echo -e "  🔐 $scan_cd | 到期 ${scan_ce:-未知}"; scan_cert_found=1; done
        fi
        [ "$scan_cert_found" -eq 0 ] && echo -e "  ⚪ 无acme/letsencrypt证书"
        echo -e "\n${cyan}🚀 十二：开机启动项${plain}\n--------------------------------------------------------"
        scan_boot=$(vk_enabled_services "$SCAN_P")
        scan_boot_n=$(printf '%s\n' "$scan_boot" | grep -c .)
        scan_boot_user=$(printf '%s\n' "$scan_boot" | grep -vE "$IGNORE_SVCS|getty|console|plymouth|keyboard|setvtrgb|haveged|rc-local" | grep .)
        echo -e "  自启服务${scan_boot_n:-0}"
        if [ -n "$scan_boot_user" ]; then
            echo -e "  ${yellow}非系统自启: $(printf '%s\n' "$scan_boot_user" | head -n 14 | paste -sd' ' -)${plain}"
        else
            echo -e "  非系统自启: 无"
        fi
        echo -e "\n${green}🎉 扫描完。${plain}\n${yellow}去22号按上面路径备份${plain}\n\n${yellow}------------------------------------------${plain}"
        read -p "👉 回车返回" ;;
       i|I)
            echo -e "\n${blue}=== 🔄 在线升级 ===${plain}"
            UPDATE_URL="https://raw.githubusercontent.com/VeloxSpace/velkeep/main/install.sh?t=$RANDOM"
            OTA_DIR=$(mktemp -d /tmp/velkeep-ota.XXXXXX) || { echo -e "${red}❌ 临时目录失败，旧面板未动${plain}"; vk_read _vk_pause "👉 回车返回"; continue; }
            OTA_TMP="$OTA_DIR/update.sh"; OTA_BAK="$OTA_DIR/panel.bak"
            ota_ok=0; VK_INTERRUPTED=0
            if curl -fsSL --max-time 15 "$UPDATE_URL" -o "$OTA_TMP" && [[ -s "$OTA_TMP" ]]; then
                if vk_interrupted; then
                    VK_INTERRUPTED=0
                    echo -e "${yellow}下载中断，旧面板未动${plain}"
                elif bash -n "$OTA_TMP" 2>/dev/null && grep -q 'LOCAL_VERSION="' "$OTA_TMP" && grep -q '/usr/local/bin/vk' "$OTA_TMP"; then
                    ota_remote=$(grep -m 1 'LOCAL_VERSION="' "$OTA_TMP" | cut -d '"' -f2)
                    case "$(vk_ver_cmp "$ota_remote" "$LOCAL_VERSION")" in
                        0) echo -e "${green}✅ 已最新 V${LOCAL_VERSION}${plain}" ;;
                        -1) echo -e "${yellow}⚠️ 线上V${ota_remote}比本地V${LOCAL_VERSION}旧，不降级${plain}" ;;
                        1)
                            echo -e "${cyan}新版V${ota_remote}(本地V${LOCAL_VERSION})，升级中...${plain}"
                            sed -i -e '/^vk[[:space:]]*$/d' -e '/^velox[[:space:]]*$/d' "$OTA_TMP"
                            if ! cp -a /usr/local/bin/vk "$OTA_BAK" 2>/dev/null; then
                                echo -e "${red}❌ 备份失败，不升级${plain}"
                            elif bash "$OTA_TMP" && ! vk_interrupted && bash -n /usr/local/bin/vk 2>/dev/null && [ "$(grep -m 1 'LOCAL_VERSION="' /usr/local/bin/vk | cut -d '"' -f2)" = "$ota_remote" ]; then
                                ota_ok=1
                            else
                                if vk_interrupted; then VK_INTERRUPTED=0; echo -e "${yellow}中断，恢复旧面板...${plain}"
                                else echo -e "${red}❌ 新版失败，恢复旧面板...${plain}"; fi
                                _ota_rb=$(mktemp /usr/local/bin/.vk.XXXXXX 2>/dev/null)
                                if [ -n "$_ota_rb" ] && cp -a "$OTA_BAK" "$_ota_rb" && chmod 755 "$_ota_rb" && mv -f "$_ota_rb" /usr/local/bin/vk; then
                                    vk_link_backup /usr/local/bin/vk /usr/local/bin/velkeep; vk_link_backup /usr/local/bin/vk /usr/local/bin/velox
                                    echo -e "${yellow}旧版V${LOCAL_VERSION}已恢复${plain}"
                                else
                                    rm -f "${_ota_rb:-}"
                                    echo -e "${red}❌ 回滚失败，备份$OTA_BAK，别关窗口，手动cp回/usr/local/bin/vk${plain}"
                                    OTA_DIR=""
                                fi
                            fi ;;
                        *) echo -e "${red}❌ 新版号读不出(${ota_remote:-空})，不升级${plain}" ;; esac
                else
                    echo -e "${red}❌ 新版校验不过，旧面板保留${plain}"
                fi
            else
                if vk_interrupted; then VK_INTERRUPTED=0; echo -e "${yellow}下载中断，旧面板未动${plain}"
                else echo -e "${red}❌ 下载失败，旧面板未动。查网络重试${plain}"; fi
            fi
            [ -n "$OTA_DIR" ] && rm -rf "$OTA_DIR"
            if [ "$ota_ok" = "1" ]; then
                echo -e "\n${green}✅ 升级完，打开新面板...${plain}"; sleep 1
                exec /usr/local/bin/velkeep
            fi
            vk_read _vk_pause "👉 回车返回" ;;
       U|u)
            echo -e "\n${red}=======================================================${plain}\n${red}                ⚠️ 卸载                ${plain}\n${red}=======================================================${plain}\n${yellow}将删：面板/监控/报警脚本与登录钩子、TG凭证、面板定时任务(含20号重启，只删自有行)、子机名单/密钥(子机公钥需自己删)、防爆破iptables规则${plain}\n${red}⚠️ 还会删/root备份包(Velkeep/Velox_Assets_Backup*.tar.gz*)，重置网络：删sysctl配置、BBR改回cubic、删tc队列${plain}\n${yellow}vnstat/Swap/Fail2Ban/SSH密码/authorized_keys逐个问，不默认删${plain}\n${green}代理核心、Nginx伪装页、隧道不动${plain}\n"
            read -p "👉 卸载并删以上(含备份包/重置BBR)？(y/n)[n]: " confirm_uninstall
            if [[ "${confirm_uninstall,,}" == "y" ]]; then
                echo -e "\n${cyan}🚀 开始卸载...${plain}"
                echo -n "1. 删面板/监控/报警... "
                rm -f /usr/local/bin/vk /usr/local/bin/velkeep /usr/local/bin/velox /root/velkeep.sh 2>/dev/null
                rm -f /tmp/velkeep_argo_guerilla.log /run/velkeep-argo.log /tmp/.velkeep_* 2>/dev/null
                rm -f /root/Velkeep_Assets_Backup*.tar.gz* /root/Velox_Assets_Backup*.tar.gz* /root/crontab_backup.txt 2>/dev/null
                rm -f /root/.velkeep_filelist.txt /root/.velkeep_restore.tar.gz /root/velox.sh
                rm -rf /var/cache/velkeep
                rm -f /tmp/velkeep_core_latest.cache /run/velkeep_core_latest.cache /tmp/velkeep_warn_*.lock /tmp/.velkeep_tg_pushed /tmp/velkeep_attacks.tmp /tmp/velkeep_panel.bak /tmp/velkeep_update.sh
                rm -f /tmp/velkeep-attacks.* /tmp/velkeep-tgflag.* /tmp/velkeep-key.* 2>/dev/null
                rm -rf /tmp/velkeep-core.* /tmp/velkeep-fetch.* /tmp/velkeep-nt.* /tmp/velkeep-filelist.* /tmp/velkeep-ota.* /tmp/velkeep-sshd.*
                rm -f /usr/local/bin/ssh_tg_alert.sh /usr/local/bin/tg_boot_alert.sh /usr/local/bin/ssh_tg_alert.sh.bak /usr/local/bin/tg_boot_alert.sh.bak /etc/sudoers.d/velkeep-ssh-alert
                rm -f /usr/local/bin/velkeep_pulse_alert.sh /usr/local/bin/velkeep_watchdog.sh /usr/local/bin/velox_pulse_alert.sh /usr/local/bin/velox_watchdog.sh /usr/local/bin/velox_traffic_alert.sh /usr/local/bin/velox_cert_alert.sh /tmp/*_dead.flag
                rm -f /usr/local/bin/velkeep_pulse_alert.sh.bak /usr/local/bin/velkeep_watchdog.sh.bak /usr/local/bin/velox_pulse_alert.sh.bak /usr/local/bin/velox_watchdog.sh.bak
                for _pf in /etc/profile /etc/bash.bashrc; do [ -f "$_pf" ] && sed -i '/ssh_tg_alert.sh/d' "$_pf"; done; rm -f /etc/profile.d/velkeep-ssh-alert.sh /etc/profile.d/velkeep-ssh-alert.sh.bak /etc/ssh/sshd_config.velkeep.bak
                systemctl disable --now tg_boot_alert.service >/dev/null 2>&1
                rm -f /etc/systemd/system/tg_boot_alert.service
                rm -rf /tmp/velkeep_status 2>/dev/null
                systemctl daemon-reload
                echo -e "[${green}已删${plain}]"
                echo -n "1.5 清TG凭证/定时... "
                rm -f /etc/velkeep_tg.conf /etc/velox_tg.conf /etc/velox_tg.conf.bak /etc/velkeep_backup.conf /usr/local/bin/velkeep_traffic_alert.sh /usr/local/bin/velkeep_cert_alert.sh
                crontab -l 2>/dev/null | vk_cron_strip pulse velkeep_pulse_alert.sh | vk_cron_strip cert velkeep_cert_alert.sh | grep -vE "(velkeep|velox)_(traffic_alert|pulse_alert|watchdog|cert_alert).sh" | vk_strip_own_reboot_cron | crontab -
                echo -e "[${green}已清${plain}]"
                if command -v vnstat >/dev/null 2>&1; then
                    read -p "👉 删vnstat/历史流量？(y/n)[n保留]: " remove_vnstat
                    if [[ "${remove_vnstat,,}" == "y" ]]; then
                        systemctl disable --now vnstat >/dev/null 2>&1
                        $PKG_REMOVE vnstat >/dev/null 2>&1
                        rm -rf /var/lib/vnstat /etc/vnstat.conf
                        echo -e "1.6 vnstat已删 [${green}完成${plain}]"
                    else
                        echo -e "1.6 vnstat已保留 [${cyan}跳过${plain}]"
                    fi
                fi
                echo -n "2. 删防爆破/封禁日志... "
                systemctl disable --now velkeep-defender velox-defender >/dev/null 2>&1
                vk_remove_defender_rules /var/log/velkeep-defender.log; _u_def_rc=$?
                vk_remove_defender_rules /var/log/velox-defender.log || _u_def_rc=1
                rm -f /usr/local/bin/velkeep-defender.sh /etc/systemd/system/velkeep-defender.service /usr/local/bin/velox-defender.sh /etc/systemd/system/velox-defender.service
                rm -f /run/velkeep-defender/ip_counts.txt /var/log/velkeep-defender.log /var/log/velox-defender.log
                systemctl daemon-reload 2>/dev/null
                if [ "$_u_def_rc" -eq 0 ]; then echo -e "[${green}已删，规则已清${plain}]"; else echo -e "[${yellow}服务已删，iptables规则未净，自己查iptables -L INPUT -n${plain}]"; fi
                echo -n "3. 删子机密钥/名单... "
                rm -f /root/.velkeep_fleet_nodes.txt /root/.velox_fleet_nodes.txt /root/.velox_fleet_nodes.txt.bak ~/.ssh/velkeep_fleet_rsa ~/.ssh/velkeep_fleet_rsa.pub ~/.ssh/velox_fleet_rsa ~/.ssh/velox_fleet_rsa.pub ~/.ssh/velox_fleet_rsa.bak ~/.ssh/velox_fleet_rsa.pub.bak
                echo -e "[${green}已删${plain}]"
               echo -n "4. 抹网络调优(TCP/UDP/BBR)... "
               rm -f /etc/sysctl.d/99-velkeep-*.conf /etc/sysctl.d/99-velox-*.conf /etc/modules-load.d/velkeep-*.conf /etc/modules-load.d/velox-*.conf 2>/dev/null
                sysctl -w net.ipv4.tcp_congestion_control=cubic >/dev/null 2>&1
                sysctl --system > /dev/null 2>&1
                DEFAULT_IF=$(ip route get 8.8.8.8 2>/dev/null | awk '{print $5}' | head -n 1)
                [ -n "$DEFAULT_IF" ] && tc qdisc del dev $DEFAULT_IF root >/dev/null 2>&1
                echo -e "[${green}已删${plain}]"
                if [ -f /swapfile ]; then
                    read -p "👉 删/swapfile？(y/n)[n保留]: " remove_swap
                    if [[ "${remove_swap,,}" == "y" ]]; then
                        if grep -q '^/swapfile[[:space:]]' /proc/swaps 2>/dev/null && ! swapoff /swapfile 2>/dev/null; then
                            echo -e "5. ${red}swapoff失败，未删[未删]${plain}"
                        elif grep -q '^/swapfile[[:space:]]' /proc/swaps 2>/dev/null; then
                            echo -e "5. ${red}swapoff后仍在/proc/swaps，未删[未删]${plain}"
                        else
                            rm -f /swapfile
                            sed -i '\|^/swapfile[[:space:]]|d' /etc/fstab
                            if [ ! -f /swapfile ]; then echo -e "5. Swap已删 [${green}完成${plain}]"; else echo -e "5. ${yellow}/swapfile未删，自己查[未净]${plain}"; fi
                        fi
                    else
                        echo -e "5. Swap保留 [${cyan}跳过${plain}]"
                    fi
                else
                    echo -e "5. 无/swapfile [${cyan}跳过${plain}]"
                fi
                echo -e "6. 主机名/hosts保留 [${cyan}跳过${plain}]"
                if command -v fail2ban-client >/dev/null 2>&1; then
                    echo -e "\n${yellow}⚠️ 测到Fail2Ban${plain}"
                    read -p "👉 卸载Fail2Ban？(y/n): " remove_f2b
                    if [[ "${remove_f2b,,}" == "y" ]]; then
                        echo -n "删Fail2Ban... "
                        systemctl disable --now fail2ban >/dev/null 2>&1
                        $PKG_REMOVE fail2ban >/dev/null 2>&1
                        rm -rf /etc/fail2ban
                        echo -e "[${green}已删${plain}]"
                    else
                        echo -e "${cyan}保留Fail2Ban${plain}"
                    fi
                fi
                echo -n "8. 查SSH状态... "
                _u_pwd_auth=$(vk_sshd_effective passwordauthentication)
                [ -z "$_u_pwd_auth" ] && _u_pwd_auth=$(grep -iE "^[[:space:]]*PasswordAuthentication[[:space:]]" "$VK_SSHD_CONFIG" 2>/dev/null | awk '{print $2}' | head -n 1)
                if [ "${_u_pwd_auth,,}" = "no" ]; then
                    echo -e "[${yellow}密码登录已关${plain}]\n${red}🚨丢了私钥就再也进不了服务器！${plain}"
                    read -p "👉 重开密码登录？(y/n)[n]: " restore_pwd
                    if [[ "${restore_pwd,,}" == "y" ]]; then
                        vk_remove_sshd_dropins
                        vk_set_sshd_option PasswordAuthentication yes
                        if ! sshd -t -f "$VK_SSHD_CONFIG" 2>/dev/null; then
                            echo -e "${red}❌ SSH校验不过，未重开。别关窗口，修好再reload${plain}"
                        elif systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null; then
                            _u_pwd_after=$(vk_sshd_effective passwordauthentication)
                            if [ "${_u_pwd_after,,}" = "yes" ]; then
                                echo -e "${green}✅ 密码登录已重开(已验)${plain}"
                            else
                                echo -e "${yellow}⚠️ 已reload但生效值${_u_pwd_after:-未知}，可能被drop-in覆盖，未算重开${plain}"
                            fi
                        else
                            echo -e "${red}❌ reload失败，未重开，自己查systemctl status ssh${plain}"
                        fi
                    else
                        echo -e "${cyan}🛡️ 保持关闭${plain}"
                    fi
                else
                    echo -e "[${green}密码登录: ${_u_pwd_auth:-未知/默认开}${plain}]"
                fi
                if [ -s ~/.ssh/authorized_keys ]; then
                    echo -e "\n${purple}🧹 测到SSH公钥。${plain}\n⚠️ ${red}清空后免密设备全踢出！${plain}"
                    read -p "👉 清空authorized_keys？(y/n): " clear_keys
                    if [[ "${clear_keys,,}" == "y" ]]; then
                        > ~/.ssh/authorized_keys
                        if [ ! -s ~/.ssh/authorized_keys ]; then
                            echo -e "${green}✅ 公钥已清空！${plain}"
                        else
                            echo -e "${yellow}⚠️ 未清空，自己查${plain}"
                        fi
                    else
                        echo -e "${cyan}保留公钥${plain}"
                    fi
                fi
                echo -e "\n${green}🎉 卸载完！${plain}\n${purple}代理资产未动${plain}\n"
                exit
            else
                echo -e "\n${yellow}已取消卸载${plain}"
                sleep 1
            fi ;;
      0)   echo -e "\n${green}再见！${plain}\n"; exit ;;
        *) echo -e "\n${red}❌ 输入错误${plain}"; sleep 1 ;; esac
    if [[ "$choice" =~ ^[1-4]$ ]]; then
        echo -e "\n${cyan}回车继续${plain}"
        vk_read _vk_pause || { echo -e "\n${green}再见！${plain}\n"; exit 0; }
    fi; done
EOF
if ! bash -n "$VK_TMP" 2>/dev/null; then rm -f "$VK_TMP"; echo "❌ 新面板语法不过，旧面板未动"; exit 1; fi
if ! grep -q "LOCAL_VERSION=\"$LOCAL_VERSION\"" "$VK_TMP"; then rm -f "$VK_TMP"; echo "❌ 新面板版本不对，旧面板未动"; exit 1; fi
chmod 755 "$VK_TMP" || { rm -f "$VK_TMP"; echo "❌ 加执行权限失败，旧面板未动"; exit 1; }
mv -f "$VK_TMP" /usr/local/bin/vk || { rm -f "$VK_TMP"; echo "❌ 新面板就位失败，旧面板未动。"; exit 1; }
trap - INT
if [ ! -x /usr/local/bin/vk ] || ! bash -n /usr/local/bin/vk 2>/dev/null; then
    echo "❌ 就位后校验不过，别用，重跑安装"
    exit 1
fi
_mig_fail=0
_mig_rename() { sed -e 's/VeloxSpace/__VELKEEP_KEEP_SPACE__/g' -e 's/Velox95/__VELKEEP_KEEP_95__/g' -e 's/Velox/Velkeep/g' -e 's/velox/velkeep/g' -e 's/__VELKEEP_KEEP_SPACE__/VeloxSpace/g' -e 's/__VELKEEP_KEEP_95__/Velox95/g' "$1"; }
if [ ! -f /etc/velkeep_tg.conf ] && [ -f /etc/velox_tg.conf ]; then
    if cp -a /etc/velox_tg.conf /etc/velkeep_tg.conf && chmod 600 /etc/velkeep_tg.conf && cmp -s /etc/velox_tg.conf /etc/velkeep_tg.conf && [ "$(stat -c %a /etc/velkeep_tg.conf 2>/dev/null)" = "600" ]; then
        if mv /etc/velox_tg.conf /etc/velox_tg.conf.bak; then
            echo "✅ TG配置已迁移 velox_tg.conf->velkeep_tg.conf(.bak)"
        else
            echo "⚠️ TG配置已迁移，旧文件备份失败，还在:/etc/velox_tg.conf"
            _mig_fail=1
        fi
    else
        rm -f /etc/velkeep_tg.conf
        echo "⚠️ TG配置迁移失败，旧的保留:/etc/velox_tg.conf"
        _mig_fail=1
    fi
fi
_mig_cron=$(crontab -l 2>/dev/null)
_mig_cron_changed=0
_mig_done_names=""
for _mig_name in pulse_alert watchdog traffic_alert cert_alert; do
    _mig_old="/usr/local/bin/velox_${_mig_name}.sh"
    _mig_new="/usr/local/bin/velkeep_${_mig_name}.sh"
    if [ -f "$_mig_old" ] && [ ! -f "$_mig_new" ]; then
        _mig_tmp=$(mktemp /usr/local/bin/.velkeep-mig.XXXXXX 2>/dev/null)
        if [ -n "$_mig_tmp" ] && _mig_rename "$_mig_old" > "$_mig_tmp" && [ -s "$_mig_tmp" ] && bash -n "$_mig_tmp" 2>/dev/null && chmod 755 "$_mig_tmp" && mv "$_mig_tmp" "$_mig_new" && [ -x "$_mig_new" ]; then
            echo "✅ 脚本已迁移 velox_${_mig_name}.sh->velkeep_${_mig_name}.sh"
        else
            [ -n "$_mig_tmp" ] && rm -f "$_mig_tmp"
            echo "⚠️ velox_${_mig_name}.sh迁移失败，旧的保留"
            _mig_fail=1
        fi
    fi
    if [ -f "$_mig_new" ] && printf '%s\n' "$_mig_cron" | grep -q "velox_${_mig_name}\.sh"; then
        _mig_cron=$(printf '%s\n' "$_mig_cron" | sed "s/velox_${_mig_name}\\.sh/velkeep_${_mig_name}.sh/g")
        _mig_cron_changed=1
    fi
    [ -f "$_mig_new" ] && _mig_done_names="$_mig_done_names $_mig_name"
    if printf '%s\n' "$_mig_cron" | grep -q "velkeep_${_mig_name}\.sh" && [ ! -f "$_mig_new" ]; then
        echo "⚠️ 任务指向velkeep_${_mig_name}.sh但脚本不在，面板重部署"
    fi; done
_mig_cron_ok=1
if [ "$_mig_cron_changed" = "1" ]; then
    printf '%s\n' "$_mig_cron" | awk '{ if ($0 ~ /velkeep_(pulse_alert|watchdog|traffic_alert|cert_alert)\.sh/) { if (seen[$0]++) next } print }' | crontab -
    if [ "${PIPESTATUS[1]}" -ne 0 ] || crontab -l 2>/dev/null | grep -qE 'velox_(pulse_alert|watchdog|traffic_alert|cert_alert)\.sh'; then
        _mig_cron_ok=0
        echo "⚠️ 定时改指失败，旧脚本保留"
        _mig_fail=1
    else
        echo "✅ 定时已改指velkeep脚本"
    fi
fi
if [ "$_mig_cron_ok" = "1" ]; then
    for _mig_name in $_mig_done_names; do
        rm -f "/usr/local/bin/velox_${_mig_name}.sh"; done
fi
for _mig_f in ssh_tg_alert.sh tg_boot_alert.sh; do
    if [ -f "/usr/local/bin/${_mig_f}" ] && grep -qE "velox_tg\.conf|velox-argo" "/usr/local/bin/${_mig_f}"; then
        _mig_tmp=$(mktemp /usr/local/bin/.velkeep-mig.XXXXXX 2>/dev/null)
        if [ -n "$_mig_tmp" ] && _mig_rename "/usr/local/bin/${_mig_f}" > "$_mig_tmp" && bash -n "$_mig_tmp" 2>/dev/null && chmod 755 "$_mig_tmp" && mv "$_mig_tmp" "/usr/local/bin/${_mig_f}" && ! grep -qE "velox_tg\.conf|velox-argo" "/usr/local/bin/${_mig_f}"; then
            echo "✅ ${_mig_f}已改读velkeep_tg.conf"
        else
            [ -n "$_mig_tmp" ] && rm -f "$_mig_tmp"
            echo "⚠️ ${_mig_f}改读失败，旧文件保留"
            _mig_fail=1
        fi
    fi; done
for _mig_f in ssh_tg_alert.sh tg_boot_alert.sh velkeep_pulse_alert.sh velkeep_watchdog.sh velox_pulse_alert.sh velox_watchdog.sh; do
    _mig_p="/usr/local/bin/${_mig_f}"
    _old1="北京""时间"; _old2="Asia/""Shanghai"; _old3="神盾局""警告"; _old4="系统复苏""通知"
    if [ -f "$_mig_p" ] && grep -qE "${_old1}|${_old2}|${_old3}|${_old4}" "$_mig_p"; then
        if cp -a "$_mig_p" "${_mig_p}.bak" && sed -i -e "s/${_old1}/台北时间/g" -e "s#${_old2}#Asia/Taipei#g" -e "s/${_old3}/SSH登录警告/g" -e "s/${_old4}/系统恢复通知/g" "$_mig_p" && chmod +x "$_mig_p" && ! grep -qE "${_old1}|${_old2}|${_old3}|${_old4}" "$_mig_p"; then
            echo "✅ ${_mig_f}文案/时区已刷新(.bak)"
        else
            [ -f "${_mig_p}.bak" ] && cp -a "${_mig_p}.bak" "$_mig_p" && chmod +x "$_mig_p"
            echo "⚠️ ${_mig_f}刷新失败，已恢复备份"
            _mig_fail=1
        fi
    fi; done
if [ -f /usr/local/bin/velkeep_pulse_alert.sh ] && grep -q '\[硬件\]' /usr/local/bin/velkeep_pulse_alert.sh && ! grep -q '负载' /usr/local/bin/velkeep_pulse_alert.sh; then
    if cp -a /usr/local/bin/velkeep_pulse_alert.sh /usr/local/bin/velkeep_pulse_alert.sh.bak && sed -i -e 's#\[日报\]#[Velkeep 每日体检晨报]#' -e 's#🖥️ <code>#🖥️ <b>主机:</b> <code>#' -e 's#⏱️ ${UP_TIME}#⏱️ <b>存活:</b> ${UP_TIME}#' -e 's#\[硬件\]#[系统硬件开销]#' -e 's#⚙️ <code>#⚙️ <b>负载:</b> <code>#' -e 's#(用 ${MEM_PCT}%)</code>#(已用 ${MEM_PCT}%)</code>#' -e 's#📦 <code>#📦 <b>内存:</b> <code>#' -e 's#(用 ${DISK_PCT})</code>#(已用 ${DISK_PCT})</code>#' -e 's#💽 <code>#💽 <b>磁盘:</b> <code>#' -e 's#\[核心\]#[节点核心存活状态]#' /usr/local/bin/velkeep_pulse_alert.sh && chmod +x /usr/local/bin/velkeep_pulse_alert.sh && grep -q '负载' /usr/local/bin/velkeep_pulse_alert.sh && bash -n /usr/local/bin/velkeep_pulse_alert.sh; then
        echo "✅ 日报标签已恢复(.bak)"
    else
        [ -f /usr/local/bin/velkeep_pulse_alert.sh.bak ] && cp -a /usr/local/bin/velkeep_pulse_alert.sh.bak /usr/local/bin/velkeep_pulse_alert.sh && chmod +x /usr/local/bin/velkeep_pulse_alert.sh
        echo "⚠️ 日报标签刷新失败，已恢复备份"
    fi
fi
for _mig_f in ssh_tg_alert.sh tg_boot_alert.sh velkeep_pulse_alert.sh velox_pulse_alert.sh velkeep_watchdog.sh velox_watchdog.sh velkeep_traffic_alert.sh; do
    _mig_p="/usr/local/bin/${_mig_f}"
    if [ -f "$_mig_p" ] && grep -q '阵地' "$_mig_p"; then
        if cp -a "$_mig_p" "${_mig_p}.bak" && sed -i 's/阵地/主机/g' "$_mig_p" && chmod +x "$_mig_p" && bash -n "$_mig_p" && ! grep -q '阵地' "$_mig_p"; then
            echo "✅ ${_mig_f}通报阵地已改主机(.bak)"
        else
            [ -f "${_mig_p}.bak" ] && cp -a "${_mig_p}.bak" "$_mig_p" && chmod +x "$_mig_p"
            echo "⚠️ ${_mig_f}阵地改主机失败，已恢复备份"
        fi
    fi; done
for _mig_f in ssh_tg_alert.sh velkeep_watchdog.sh velox_watchdog.sh velkeep_traffic_alert.sh velkeep_pulse_alert.sh; do
    _mig_p="/usr/local/bin/${_mig_f}"
    if [ -f "$_mig_p" ] && grep -qE '\[(SSH 登录|掉线|核心恢复|流量超限|流量预警|日报)\]' "$_mig_p"; then
        if cp -a "$_mig_p" "${_mig_p}.bak" && sed -i -e 's#\[SSH 登录\]#[Velkeep SSH 登录]#g' -e 's#\[掉线\]#[Velkeep 掉线报警]#g' -e 's#\[核心恢复\]#[Velkeep 核心恢复]#g' -e 's#\[流量超限\]#[Velkeep 流量超限]#g' -e 's#\[流量预警\]#[Velkeep 流量预警]#g' -e 's#\[日报\]#[Velkeep 每日体检晨报]#g' "$_mig_p" && chmod +x "$_mig_p" && bash -n "$_mig_p" && ! grep -qE '\[(SSH 登录|掉线|核心恢复|流量超限|流量预警|日报)\]' "$_mig_p"; then
            echo "✅ ${_mig_f}通报标题已加Velkeep(.bak)"
        else
            [ -f "${_mig_p}.bak" ] && cp -a "${_mig_p}.bak" "$_mig_p" && chmod +x "$_mig_p"
            echo "⚠️ ${_mig_f}标题刷新失败，已恢复备份"
        fi
    fi; done
if [ -f /usr/local/bin/ssh_tg_alert.sh ] && [ -f /etc/profile.d/velkeep-ssh-alert.sh ]; then
    chown root:root /usr/local/bin/ssh_tg_alert.sh 2>/dev/null; chmod 755 /usr/local/bin/ssh_tg_alert.sh 2>/dev/null
    if command -v sudo >/dev/null 2>&1 && [ ! -f /etc/sudoers.d/velkeep-ssh-alert ]; then
        mkdir -p /etc/sudoers.d
        _sd_tmp=$(mktemp /etc/sudoers.d/.velkeep-ssh-alert.XXXXXX 2>/dev/null)
        if [ -n "$_sd_tmp" ] && printf '%s\n' 'Defaults!/usr/local/bin/ssh_tg_alert.sh env_keep += "SSH_CLIENT"' 'ALL ALL=(root) NOPASSWD: /usr/local/bin/ssh_tg_alert.sh ""' > "$_sd_tmp" && chown root:root "$_sd_tmp" && chmod 440 "$_sd_tmp" && { ! command -v visudo >/dev/null 2>&1 || visudo -c -f "$_sd_tmp" >/dev/null 2>&1; } && mv -f "$_sd_tmp" /etc/sudoers.d/velkeep-ssh-alert; then
            echo "✅ SSH报警已补普通用户授权(只准跑报警脚本，凭证仍600)"
        else
            [ -n "$_sd_tmp" ] && rm -f "$_sd_tmp"
            echo "⚠️ SSH报警sudoers写入失败，普通用户登录可能不报警"
            _mig_fail=1
        fi
    fi
    if ! grep -q 'sudo -n /usr/local/bin/ssh_tg_alert.sh' /etc/profile.d/velkeep-ssh-alert.sh; then
        if cp -a /etc/profile.d/velkeep-ssh-alert.sh /etc/profile.d/velkeep-ssh-alert.sh.bak && cat > /etc/profile.d/velkeep-ssh-alert.sh <<'EOF_HOOK' && chown root:root /etc/profile.d/velkeep-ssh-alert.sh && chmod 644 /etc/profile.d/velkeep-ssh-alert.sh && bash -n /etc/profile.d/velkeep-ssh-alert.sh; then
if [ -n "$SSH_CLIENT" ] && [ -z "$TG_ALERT_TRIGGERED" ]; then
    export TG_ALERT_TRIGGERED=1
    if [ "$(id -u)" -eq 0 ]; then
        env -u TG_ALERT_TRIGGERED /usr/local/bin/ssh_tg_alert.sh >/dev/null 2>&1 &
    elif command -v sudo >/dev/null 2>&1; then
        sudo -n /usr/local/bin/ssh_tg_alert.sh >/dev/null 2>&1 &
    else
        env -u TG_ALERT_TRIGGERED /usr/local/bin/ssh_tg_alert.sh >/dev/null 2>&1 &
    fi
fi
EOF_HOOK
            echo "✅ SSH报警hook已升级(普通用户走sudo，.bak)"
        else
            [ -f /etc/profile.d/velkeep-ssh-alert.sh.bak ] && cp -a /etc/profile.d/velkeep-ssh-alert.sh.bak /etc/profile.d/velkeep-ssh-alert.sh
            echo "⚠️ SSH报警hook升级失败，已恢复备份"
            _mig_fail=1
        fi
    fi
fi
if [ ! -f /root/.velkeep_fleet_nodes.txt ] && [ -f /root/.velox_fleet_nodes.txt ]; then
    if cp -a /root/.velox_fleet_nodes.txt /root/.velkeep_fleet_nodes.txt && cmp -s /root/.velox_fleet_nodes.txt /root/.velkeep_fleet_nodes.txt && mv /root/.velox_fleet_nodes.txt /root/.velox_fleet_nodes.txt.bak; then
        echo "✅ 子机清单已迁移(.bak)"
    else
        echo "⚠️ 子机清单迁移失败，旧的保留:/root/.velox_fleet_nodes.txt"
        _mig_fail=1
    fi
elif [ -f /root/.velkeep_fleet_nodes.txt ] && [ -f /root/.velox_fleet_nodes.txt ]; then
    echo "⚠️ 新旧清单都在，未覆盖，旧的保留:/root/.velox_fleet_nodes.txt"
fi
if [ ! -f ~/.ssh/velkeep_fleet_rsa ] && [ -f ~/.ssh/velox_fleet_rsa ]; then
    if mkdir -p ~/.ssh && chmod 700 ~/.ssh && cp -a ~/.ssh/velox_fleet_rsa ~/.ssh/velkeep_fleet_rsa && chmod 600 ~/.ssh/velkeep_fleet_rsa && cmp -s ~/.ssh/velox_fleet_rsa ~/.ssh/velkeep_fleet_rsa; then
        mv ~/.ssh/velox_fleet_rsa ~/.ssh/velox_fleet_rsa.bak && chmod 600 ~/.ssh/velox_fleet_rsa.bak
        if [ -f ~/.ssh/velox_fleet_rsa.pub ] && [ ! -f ~/.ssh/velkeep_fleet_rsa.pub ]; then
            cp -a ~/.ssh/velox_fleet_rsa.pub ~/.ssh/velkeep_fleet_rsa.pub && cmp -s ~/.ssh/velox_fleet_rsa.pub ~/.ssh/velkeep_fleet_rsa.pub && mv ~/.ssh/velox_fleet_rsa.pub ~/.ssh/velox_fleet_rsa.pub.bak
        fi
        echo "✅ 子机密钥已迁移(600,.bak)"
    else
        rm -f ~/.ssh/velkeep_fleet_rsa
        echo "⚠️ 子机密钥迁移失败，旧的保留:~/.ssh/velox_fleet_rsa"
        _mig_fail=1
    fi
elif [ -f ~/.ssh/velkeep_fleet_rsa ] && [ -f ~/.ssh/velox_fleet_rsa ]; then
    echo "⚠️ 新旧密钥都在，未覆盖，旧的保留:~/.ssh/velox_fleet_rsa"
fi
for pair in "velox-defender velkeep-defender" "velox-argo velkeep-argo"; do
    set -- $pair; old_svc="$1"; new_svc="$2"
    if [ -f "/etc/systemd/system/${old_svc}.service" ]; then
        if [ -f "/etc/systemd/system/${new_svc}.service" ]; then
            echo "⚠️ 新服务${new_svc}已在，旧${old_svc}保留，手动清"
        elif systemctl is-active --quiet "$old_svc" 2>/dev/null; then
            _mig_svc_tmp=$(mktemp /etc/systemd/system/.velkeep-mig.XXXXXX 2>/dev/null)
            _mig_svc_ok=0
            if [ -n "$_mig_svc_tmp" ] && _mig_rename "/etc/systemd/system/${old_svc}.service" > "$_mig_svc_tmp" && [ -s "$_mig_svc_tmp" ] && mv "$_mig_svc_tmp" "/etc/systemd/system/${new_svc}.service"; then
                _mig_svc_ok=1
                if [ -f "/usr/local/bin/${old_svc}.sh" ]; then
                    _mig_sh_tmp=$(mktemp /usr/local/bin/.velkeep-mig.XXXXXX 2>/dev/null)
                    if [ -n "$_mig_sh_tmp" ] && _mig_rename "/usr/local/bin/${old_svc}.sh" > "$_mig_sh_tmp" && bash -n "$_mig_sh_tmp" 2>/dev/null && chmod 755 "$_mig_sh_tmp" && mv "$_mig_sh_tmp" "/usr/local/bin/${new_svc}.sh"; then
                        :
                    else
                        [ -n "$_mig_sh_tmp" ] && rm -f "$_mig_sh_tmp"
                        _mig_svc_ok=0
                    fi
                fi
            else
                [ -n "$_mig_svc_tmp" ] && rm -f "$_mig_svc_tmp"
            fi
            if [ "$_mig_svc_ok" != "1" ]; then
                rm -f "/etc/systemd/system/${new_svc}.service" "/usr/local/bin/${new_svc}.sh"
                systemctl daemon-reload 2>/dev/null
                echo "⚠️ ${new_svc}迁移失败，旧${old_svc}保留"
                _mig_fail=1
                continue
            fi
            systemctl daemon-reload 2>/dev/null
            systemctl disable --now "$old_svc" >/dev/null 2>&1
            if systemctl enable --now "$new_svc" >/dev/null 2>&1 && sleep 1 && systemctl is-active --quiet "$new_svc" 2>/dev/null; then
                rm -f "/etc/systemd/system/${old_svc}.service" "/usr/local/bin/${old_svc}.sh"
                systemctl daemon-reload 2>/dev/null
                echo "✅ ${old_svc}已迁移为${new_svc}并启动"
            else
                systemctl disable --now "$new_svc" >/dev/null 2>&1
                rm -f "/etc/systemd/system/${new_svc}.service" "/usr/local/bin/${new_svc}.sh"
                systemctl daemon-reload 2>/dev/null
                if systemctl enable --now "$old_svc" >/dev/null 2>&1 && systemctl is-active --quiet "$old_svc" 2>/dev/null; then
                    echo "⚠️ ${new_svc}启动失败，已恢复${old_svc}在跑"
                else
                    echo "❌ ${new_svc}启动失败，${old_svc}未恢复，自己查systemctl status ${old_svc}"
                fi
                _mig_fail=1
            fi
        else
            echo "⚠️ ${old_svc}未运行，保留，面板重部署"
        fi
    fi; done
unset _mig_cron _mig_cron_changed _mig_name _mig_old _mig_new _mig_f _mig_p _mig_tmp _mig_done_names _mig_cron_ok pair old_svc new_svc
_mig_link() {
    _link_src="$1"; _link_dst="$2"; _link_bak=""
    if [ -L "$_link_dst" ] && [ "$(readlink "$_link_dst" 2>/dev/null)" = "$_link_src" ]; then return 0; fi
    if [ -e "$_link_dst" ] || [ -L "$_link_dst" ]; then
        _link_bak="${_link_dst}.velkeep.bak.$(date +%Y%m%d%H%M%S)"
        [ -e "$_link_bak" ] && _link_bak="${_link_bak}.$$"
        mv "$_link_dst" "$_link_bak" 2>/dev/null || return 1
        echo "⚠️ $_link_dst已有文件/链接，已备份$_link_bak"
    fi
    if ln -s "$_link_src" "$_link_dst" 2>/dev/null && [ "$(readlink "$_link_dst" 2>/dev/null)" = "$_link_src" ]; then
        return 0
    fi
    rm -f "$_link_dst"
    [ -n "$_link_bak" ] && mv "$_link_bak" "$_link_dst" 2>/dev/null
    return 1
}
chmod +x /usr/local/bin/vk || _mig_fail=1
_mig_link /usr/local/bin/vk /usr/local/bin/velkeep || { echo "❌ velkeep软链失败(原文件已恢复)，用vk"; _mig_fail=1; }
_mig_link /usr/local/bin/vk /usr/local/bin/velox || { echo "❌ velox软链失败(原文件已恢复)，用vk"; _mig_fail=1; }
if [ "$_mig_fail" = "1" ]; then
    echo "⚠️ Velkeep V${LOCAL_VERSION}已装，有迁移没成(旧文件保留)，不影响面板。处理后输vk"
fi
echo -e "\033[1;32m✅ Velkeep V${LOCAL_VERSION} (vk/velkeep/velox)部署完！输vk\033[0m"
velox
