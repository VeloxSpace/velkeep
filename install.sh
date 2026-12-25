#!/bin/bash
# Velkeep 面板 V6.2.20
LOCAL_VERSION="6.2.20"
if [ "$(id -u)" -ne 0 ]; then echo "❌ 用 root 运行：先 sudo -i，再重跑安装命令。"; exit 1; fi

cat << 'EOF' > /usr/local/bin/vk
#!/bin/bash 
# 定义内部颜色变量
blue='\033[38;5;39m'
green='\033[1;32m'
yellow='\033[1;33m' 
cyan='\033[1;36m'
red='\033[1;31m'
purple='\033[38;5;207m' 
plain='\033[0m'
LOCAL_VERSION="6.2.20"
if [ "$(id -u)" -ne 0 ]; then echo -e "${red}❌ 用 root 运行：先 sudo -i，再输 vk。${plain}"; exit 1; fi
if command -v apt-get >/dev/null 2>&1; then
    PKG_INSTALL="apt-get install -yqq"
    PKG_REMOVE="apt-get remove --purge -yqq"
    PKG_CLEAN="apt-get autoremove -yqq && apt-get clean"
elif command -v yum >/dev/null 2>&1; then
    PKG_INSTALL="yum install -yq"
    PKG_REMOVE="yum remove -yq"
    PKG_CLEAN="yum autoremove -yq && yum clean all"
else
    echo -e "${red}❌ 拦：只支持 Ubuntu/Debian/CentOS！${plain}"
    exit 1
fi

require_deps() {
    local missing=()
    for pkg in "$@"; do
        # 命令不存在才加清单
        if ! command -v "$pkg" >/dev/null 2>&1; then
            missing+=("$pkg")
        fi
    done
    
    # 提前返回逻辑 (Early Return)
    if [ ${#missing[@]} -eq 0 ]; then return 0; fi
    
    echo -e "${yellow}⚙️ 安装缺失依赖: ${missing[*]}...${plain}"
    $PKG_INSTALL "${missing[@]}" >/dev/null 2>&1
}

# ================= 全局拦截函数 =================
check_virt_safe() {
    local feature_name="$1"
    local virt_type=$(systemd-detect-virt 2>/dev/null || echo "unknown")
    if [[ "$virt_type" == "lxc" || "$virt_type" == "openvz" ]]; then
        echo -e "\n${red}❌ 拦：测到为 $virt_type 容器架构！${plain}\n${yellow}容器共享宿主机内核，不能做【$feature_name】。已拦！${plain}"
        return 1 # 阻断
    fi
    return 0 # 放行
}
# ====================================================

detect_warp() {
    DETECTED_PROXY_PORT=$(ss -nltp 2>/dev/null | grep -E 'warp-svc|warp-go' | awk '{print $4}' | grep -E '127\.0\.0\.1|::1' | awk -F':' '{print $NF}' | head -n 1)
    # 原生 WARP (vx)：warp-local-in 127.0.0.1:40000，trace 验真
    if [[ -z "$DETECTED_PROXY_PORT" ]] && ss -nlt 2>/dev/null | grep -qE '127\.0\.0\.1:40000\b'; then
        timeout 2 curl -s -x socks5h://127.0.0.1:40000 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | grep -q "warp=on" && DETECTED_PROXY_PORT="40000"
    fi
    DETECTED_WARP_IFACE=""
    if [[ -z "$DETECTED_PROXY_PORT" ]]; then
        for iface in wgcf warp wg0; do
            if ip link show "$iface" >/dev/null 2>&1; then DETECTED_WARP_IFACE="$iface"; break; fi
        done
    fi
}
# 原生 WARP (vx)：warp-ep + warp-local-in 40000，无独立服务
_native_warp_on() {
    systemctl is-active --quiet vx-core.service 2>/dev/null || return 1
    [ -f /etc/vx_vne/config.json ] || return 1
    grep -q '"warp-ep"' /etc/vx_vne/config.json 2>/dev/null
}
# ====================================================

valid_tg_token() { [[ "$1" =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]]; }
valid_tg_chatid() { [[ "$1" =~ ^-?[0-9]+$ ]]; }
write_tg_conf() {
    local token="$1" chatid="$2" conf="${3:-/etc/velkeep_tg.conf}"
    valid_tg_token "$token" && valid_tg_chatid "$chatid" || return 1
    printf 'GLOBAL_TG_TOKEN=%q\nGLOBAL_TG_CHATID=%q\n' "$token" "$chatid" > "$conf" && chmod 600 "$conf"
}
tg_format_hint() { echo -e "${red}❌ 格式不对：Token「数字:字母数字」，Chat ID 纯数字（群可带负号）。未写入，重输。${plain}"; }

check_core_latest() {
    local cache="/tmp/velkeep_core_latest.cache" now ts sb_latest xray_latest mh_latest
    now=$(date +%s); ts=0
    if [ -f "$cache" ]; then read -r ts sb_latest xray_latest mh_latest < "$cache" 2>/dev/null; fi
    if [ -z "$sb_latest" ] || [ $((now - ${ts:-0})) -gt 1800 ]; then
        local d; d=$(mktemp -d /tmp/velkeep-core.XXXXXX) || return
        curl -fsSL --max-time 5 https://api.github.com/repos/SagerNet/sing-box/releases/latest 2>/dev/null | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d'"' -f4 > "$d/sb" &
        curl -fsSL --max-time 5 https://api.github.com/repos/XTLS/Xray-core/releases/latest 2>/dev/null | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d'"' -f4 > "$d/xray" &
        curl -fsSL --max-time 5 https://api.github.com/repos/MetaCubeX/mihomo/releases/latest 2>/dev/null | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d'"' -f4 > "$d/mh" &
        wait
        sb_latest=$(cat "$d/sb"); xray_latest=$(cat "$d/xray"); mh_latest=$(cat "$d/mh")
        rm -rf "$d"
        [ -n "$sb_latest$xray_latest$mh_latest" ] && printf '%s %s %s %s\n' "$now" "${sb_latest:--}" "${xray_latest:--}" "${mh_latest:--}" > "$cache"
    fi
    [ "$sb_latest" = "-" ] && sb_latest=""; [ "$xray_latest" = "-" ] && xray_latest=""; [ "$mh_latest" = "-" ] && mh_latest=""
    echo -e "${cyan}--- 🌐 核心最新版 ---${plain}"
    [ -n "$sb_latest" ] && echo -e "  🚀 Sing-box 最新：${green}${sb_latest}${plain}" || echo -e "  🚀 Sing-box 最新：${yellow}网络不可达，跳过${plain}"
    [ -n "$xray_latest" ] && echo -e "  🛸 Xray 最新：${green}${xray_latest}${plain}" || echo -e "  🛸 Xray 最新：${yellow}网络不可达，跳过${plain}"
    [ -n "$mh_latest" ] && echo -e "  ⚔️ Mihomo 最新：${green}${mh_latest}${plain}" || echo -e "  ⚔️ Mihomo 最新：${yellow}网络不可达，跳过${plain}"
}
# ====================================================

fetch_script() {
    local url="$1"; shift
    local tmp; tmp=$(mktemp /tmp/velkeep-fetch.XXXXXX) || return 1
    if ! curl -fsSL --max-time 15 "$url" -o "$tmp"; then
        echo -e "${red}❌ 下载失败：$url，查网络后重试。${plain}"
        rm -f "$tmp"; return 1
    fi
    if [[ ! -s "$tmp" ]]; then
        echo -e "${red}❌ 下载为空：$url，查网络后重试。${plain}"
        rm -f "$tmp"; return 1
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
# ====================================================

# 流媒体/AI 解锁检测引用自家 VeloxUnlock 成品(单独仓, 不内嵌引擎):
# 运行时拉最新版 Release 二进制+校验文件, sha256 对上才跑, 缓存按版本命名复用;
# 查不到最新版(断网/限流)回退缓存里已有的最新一版; 环境变量 VELOXUNLOCK_VERSION 可钉版
run_unlock_test() {
    local arch bin sum cache base ver cached
    case "$(uname -m)" in
        x86_64|amd64) arch=amd64 ;;
        aarch64|arm64) arch=arm64 ;;
        *) echo -e "${red}❌ 这台架构 $(uname -m) 没现成检测程序，测不了。${plain}"; return 0 ;;
    esac
    cache="/var/cache/velkeep"; mkdir -p "$cache" 2>/dev/null
    ver="${VELOXUNLOCK_VERSION:-}"
    if [ -z "$ver" ]; then
        ver=$(curl -fsSL --max-time 10 "https://api.github.com/repos/VeloxSpace/VeloxUnlock/releases/latest" 2>/dev/null | grep -m1 '"tag_name"' | cut -d'"' -f4)
    fi
    if [ -z "$ver" ]; then
        cached=$(ls "$cache"/velox-unlock-v*-linux-"$arch" 2>/dev/null | grep -v '\.sha256$' | sort -V | tail -1)
        if [ -n "$cached" ]; then
            ver=$(basename "$cached" | sed "s/^velox-unlock-//;s/-linux-$arch$//")
            echo -e "${yellow}⚠️ 查不到最新版，先用缓存的 $ver 测。${plain}"
        else
            echo -e "${red}❌ 查不到检测程序最新版，本地也没缓存。查网络后重试。${plain}"; return 0
        fi
    fi
    bin="$cache/velox-unlock-$ver-linux-$arch"; sum="$bin.sha256"
    base="https://github.com/VeloxSpace/VeloxUnlock/releases/download/$ver"
    if [[ ! -x "$bin" || ! -s "$sum" ]]; then
        echo -e "${cyan}⬇️ 下载检测程序 $ver...${plain}"
        if ! curl -fsSL --max-time 60 "$base/velox-unlock-linux-$arch" -o "$bin.tmp" || ! curl -fsSL --max-time 30 "$base/velox-unlock-linux-$arch.sha256" -o "$sum.tmp"; then
            rm -f "$bin.tmp" "$sum.tmp"
            cached=$(ls "$cache"/velox-unlock-v*-linux-"$arch" 2>/dev/null | grep -v '\.sha256$' | sort -V | tail -1)
            if [ -n "$cached" ] && [ "$cached" != "$bin" ]; then
                ver=$(basename "$cached" | sed "s/^velox-unlock-//;s/-linux-$arch$//")
                bin="$cached"; sum="$bin.sha256"
                echo -e "${yellow}⚠️ 新版下不下来，先用缓存的 $ver 测。${plain}"
            else
                echo -e "${red}❌ 下载检测程序失败，查网络后重试。${plain}"; return 0
            fi
        else
            mv "$bin.tmp" "$bin"; mv "$sum.tmp" "$sum"; chmod +x "$bin"
        fi
    fi
    if ! (cd "$cache" && sha256sum -c "$(basename "$sum")" >/dev/null 2>&1) && ! echo "$(awk '{print $1}' "$sum")"  "$bin" | sha256sum -c - >/dev/null 2>&1; then
        echo -e "${red}❌ 检测程序校验对不上，已删缓存，重新进 11 号再下。${plain}"; rm -f "$bin" "$sum"; return 0
    fi
    timeout 180 "$bin" "$@"
    [ $? -eq 124 ] && echo -e "\n${yellow}⏱️ 检测超过 3 分钟没结束，已停掉。网络慢，稍后重测。${plain}"
    return 0
}
# ====================================================


# 恢复链接校验: 绝对链接指向本次恢复范围(如 /root/.acme.sh)放行,
# 指向范围外敏感路径(/etc/passwd、.ssh等)拒绝; 相对链接解析后逃逸拒绝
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
        # 深度: 文件至少3层或目录至少2层才构成恢复根, 防 /etc 这类大根放行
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
        # 规范化 . 与 ..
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
                echo -e "${red}❌ 包里有指向敏感路径的链接: $name -> $target，拒绝解包，原包保留。${plain}"
                return 1 ;;
        esac
        ok=0
        while IFS= read -r r; do
            [ -z "$r" ] && continue
            case "$resolved" in "$r"|"$r"/*) ok=1; break ;; esac
        done <<< "$roots"
        if [ "$ok" -eq 0 ] && printf '%s\n' "$exact" | grep -qxF "$resolved"; then ok=1; fi
        if [ "$ok" -eq 0 ]; then
            echo -e "${red}❌ 包里有指向恢复范围外的链接: $name -> $target，拒绝解包，原包保留。${plain}"
            return 1
        fi
    done < <(tar -tvzf "$tarball" 2>/dev/null)
    return 0
}

# ================= 🚀 CLI 模式 =================
if [ "$1" == "restore" ]; then
    echo -e "\n${blue}=== 🧳 Velkeep 恢复 ===${plain}"
    # 新旧备份名都认
    ENC_FILE=$(ls -t /root/Velkeep_Assets_Backup*.tar.gz.enc /root/Velox_Assets_Backup*.tar.gz.enc 2>/dev/null | head -n 1)
    PLAIN_FILE=$(ls -t /root/Velkeep_Assets_Backup*.tar.gz /root/Velox_Assets_Backup*.tar.gz 2>/dev/null | head -n 1)
    [ -n "$ENC_FILE" ] && echo -e "测到加密包: ${cyan}$ENC_FILE${plain}"
    [ -z "$ENC_FILE" ] && [ -n "$PLAIN_FILE" ] && echo -e "测到备份包: ${cyan}$PLAIN_FILE${plain}"
    if [ -z "$ENC_FILE" ] && [ -z "$PLAIN_FILE" ]; then
        echo -e "${red}❌ /root 下没找到备份包！${plain}\n${yellow}先把备份包 (.tar.gz/.enc，新旧名都行) 放到 /root 再执行。${plain}"
        exit 1
    fi
    echo -e "${yellow}⚠️ 警告：将覆盖本机对应文件！${plain}"
    read -p "👉 确认执行恢复？(y/n): " confirm_restore
    [[ "${confirm_restore,,}" != "y" ]] && { echo -e "${yellow}已取消。${plain}"; exit 0; }
    WORK_TAR="/root/.velkeep_restore.tar.gz"
    DECRYPTED=0
    if [ -n "$ENC_FILE" ]; then
        echo -e "${cyan}🔐 测到加密包，准备解密...${plain}"
        read -s -p "👉 输入加密密码: " decrypt_pwd; echo ""
        if ! VK_RESTORE_PWD="$decrypt_pwd" openssl enc -d -aes-256-cbc -pbkdf2 -pass env:VK_RESTORE_PWD -in "$ENC_FILE" -out "$WORK_TAR" 2>/dev/null; then
            echo -e "${red}❌ 密码错或包损坏，解密失败。加密包保留未删。${plain}"
            rm -f "$WORK_TAR"; exit 1
        fi
        unset decrypt_pwd
        DECRYPTED=1
        echo -e "${green}✅ 解密成功（加密包恢复完才删）${plain}"
    else
        cp -a "$PLAIN_FILE" "$WORK_TAR"
    fi
    echo -e "${cyan}⏳ 校验备份包完整性...${plain}"
    if ! tar -tzf "$WORK_TAR" >/dev/null 2>&1; then
        echo -e "${red}❌ 校验失败，包可能损坏。加密包和原包都保留未删。${plain}"
        [ "$DECRYPTED" -eq 1 ] && rm -f "$WORK_TAR"
        exit 1
    fi
    # 安全检查：拒绝含 ../ 的路径和指向包外的链接（备份包本就是绝对路径，只拦穿越）
    if tar -tzf "$WORK_TAR" | grep -qE '(^|/)\.\.(/|$)'; then
        echo -e "${red}❌ 包里有 ../ 穿越路径，拒绝解包，原包保留。${plain}"; exit 1
    fi
    if ! validate_backup_links "$WORK_TAR"; then
        rm -f "$WORK_TAR"; exit 1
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
            echo -e "${red}❌ 清单校验失败，拒绝覆盖。原包保留未删。${plain}"
            rm -f "$WORK_TAR"; exit 1
        fi
        echo -e "${green}✅ 清单校验通过（文件列表+sha256）${plain}"
    else
        echo -e "${yellow}旧包无清单，跳过清单校验。${plain}"
    fi
    # 恢复前在跑的服务, 恢复后只重启这些
    RUNNING_SVCS=""
    for svc in sing-box xray mihomo cloudflared nginx velkeep-defender tg_boot_alert fail2ban vnstat; do
        systemctl is-active --quiet "$svc" 2>/dev/null && RUNNING_SVCS="$RUNNING_SVCS $svc"
    done
    echo -e "${green}✅ 校验通过，解包覆盖...${plain}"
    if ! tar -xzpPf "$WORK_TAR" -C / >/dev/null 2>&1; then
        echo -e "${red}❌ 解包失败，加密包和原包都保留未删。查后重试。${plain}"; exit 1
    fi
    echo -e "${green}✅ 资产文件覆盖完成${plain}"
    if [ -f "/root/crontab_backup.txt" ]; then
        crontab /root/crontab_backup.txt 2>/dev/null && echo -e "✅ [定时任务] 已恢复"
    fi
    rm -f /root/.velkeep_filelist.txt
    if [ -n "$RUNNING_SVCS" ]; then
        for svc in $RUNNING_SVCS; do
            if systemctl restart "$svc" 2>/dev/null; then echo -e "✅ 已重启 $svc"; else echo -e "${yellow}⚠️ $svc 重启失败，自己查${plain}"; fi
        done
    else
        echo -e "${yellow}恢复前没在跑的服务，不重启任何服务。${plain}"
    fi
    # 全部恢复成功后才删备份包
    rm -f "$WORK_TAR" "$ENC_FILE" "$PLAIN_FILE" /root/crontab_backup.txt /root/.velkeep_filelist.txt
    echo -e "\n${green}🎉 恢复成功，本地备份包已清理。${plain}\n${purple}节点、证书与安全设置已恢复！${plain}\n"
    exit 0
fi
# =================================================================

# ================= 🚀 主菜单状态 =================
STATUS_DIR="/tmp/velkeep_status"
mkdir -p "$STATUS_DIR" 2>/dev/null
chmod 700 "$STATUS_DIR" 2>/dev/null

cleanup_velkeep_status() {
    rm -rf "$STATUS_DIR" 2>/dev/null
}
trap cleanup_velkeep_status EXIT

refresh_status_async() {
    local lock="$STATUS_DIR/refresh.lock"
    
    # 超 15 秒杀僵尸进程
    if [ -d "$lock" ]; then
        local lock_ts
        lock_ts=$(stat -c %Y "$lock" 2>/dev/null || echo 0)
        if [ $(($(date +%s) - lock_ts)) -gt 15 ]; then
            rm -rf "$lock" 2>/dev/null
        fi
    fi

    if mkdir "$lock" 2>/dev/null; then
        (
            # 代理核心
            if pgrep -x "sing-box" >/dev/null 2>&1 \
               || pgrep -x "xray" >/dev/null 2>&1 \
               || pgrep -x "mihomo" >/dev/null 2>&1 \
               || pgrep -f "clash-meta" >/dev/null 2>&1; then
                echo "running" > "$STATUS_DIR/sb.stat"
            elif command -v sing-box >/dev/null 2>&1 \
               || command -v xray >/dev/null 2>&1 \
               || command -v mihomo >/dev/null 2>&1 \
               || [ -f /usr/local/bin/clash-meta ] \
               || [ -f /usr/local/bin/mihomo ]; then
                echo "stopped" > "$STATUS_DIR/sb.stat"
            else
                echo "not_installed" > "$STATUS_DIR/sb.stat"
            fi

            # BBR
                if sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -q bbr; then
                sys_rmem=$(sysctl -n net.core.rmem_max 2>/dev/null | tr -d '\r')
                if [[ "$sys_rmem" == "33554432" || "$sys_rmem" == "67108864" ]]; then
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

            # SSH 防御
            if systemctl is-active --quiet velkeep-defender 2>/dev/null || systemctl is-active --quiet fail2ban 2>/dev/null; then
                echo "running" > "$STATUS_DIR/f2b.stat"
            elif [ -f "/etc/systemd/system/velkeep-defender.service" ] || command -v fail2ban-client &>/dev/null; then
                echo "stopped" > "$STATUS_DIR/f2b.stat"
            else
                echo "not_installed" > "$STATUS_DIR/f2b.stat"
            fi

            # TG 报警
            if [ -f "/usr/local/bin/ssh_tg_alert.sh" ]; then
                echo "deployed" > "$STATUS_DIR/tg.stat"
            else
                echo "not_set" > "$STATUS_DIR/tg.stat"
            fi

            # 流量统计
            if [ -f "/usr/local/bin/velkeep_traffic_alert.sh" ]; then
                echo "deployed" > "$STATUS_DIR/traffic.stat"
            else
                echo "not_set" > "$STATUS_DIR/traffic.stat"
            fi

            # 版本检查缓存 1 小时
            local vts=0 vnow=$(date +%s)
            [ -f "$STATUS_DIR/version.ts" ] && vts=$(cat "$STATUS_DIR/version.ts" 2>/dev/null || echo 0)
            if [ ! -f "$STATUS_DIR/version.stat" ] || [ $((vnow - ${vts:-0})) -gt 3600 ]; then
                local remote=$(curl -fsL -m 5 "https://raw.githubusercontent.com/VeloxSpace/velkeep/main/install.sh" 2>/dev/null | grep -m 1 "LOCAL_VERSION=" | cut -d '"' -f2)
                [ -z "$remote" ] && remote="$LOCAL_VERSION"
                remote=$(echo "$remote" | tr -d '\n' | tr -d '\r')
                echo "$remote" > "$STATUS_DIR/version.stat"
                date +%s > "$STATUS_DIR/version.ts"
            fi

            # 异常提醒 (证书/流量, 缓存 10 分钟, 正常不显示)
            wts=0; [ -f "$STATUS_DIR/warn.ts" ] && wts=$(cat "$STATUS_DIR/warn.ts" 2>/dev/null || echo 0)
            if [ ! -f "$STATUS_DIR/warn.stat" ] || [ $(($(date +%s) - ${wts:-0})) -gt 600 ]; then
                warn_msg=""
                for cer in /root/.acme.sh/*/*.cer "$HOME"/.acme.sh/*/*.cer; do
                    [ -f "$cer" ] || continue
                    end=$(openssl x509 -in "$cer" -noout -enddate 2>/dev/null | cut -d= -f2)
                    [ -n "$end" ] || continue
                    days=$(( ($(date -d "$end" +%s 2>/dev/null || echo 0) - $(date +%s)) / 86400 ))
                    [ "$days" -lt 10 ] && warn_msg="$warn_msg ⚠️证书剩${days}天"
                    break
                done
                if [ -f /usr/local/bin/velkeep_traffic_alert.sh ]; then
                    lim=$(grep -oE '^LIMIT_GB="?[0-9]+' /usr/local/bin/velkeep_traffic_alert.sh 2>/dev/null | grep -oE '[0-9]+$')
                    iface=$(grep -oE '^IFACE="[^"]+' /usr/local/bin/velkeep_traffic_alert.sh 2>/dev/null | cut -d'"' -f2)
                    mode=$(grep -oE '^MODE_NAME="[^"]+' /usr/local/bin/velkeep_traffic_alert.sh 2>/dev/null | cut -d'"' -f2)
                    if [ -n "$lim" ] && [ -n "$iface" ] && command -v vnstat >/dev/null 2>&1; then
                        used=$(vnstat -i "$iface" --oneline b 2>/dev/null | awk -F';' -v mode="$mode" '{if($1=="1"){b=(mode=="出站上传(TX)")?$10:$11}else{b=(mode=="出站上传(TX)")?$11:$12}; printf "%.1f", b/1073741824}')
                        pct=$(awk -v u="$used" -v l="$lim" 'BEGIN{ if(l>0) printf "%d", u*100/l; else print 0 }')
                        [ "${pct:-0}" -ge 80 ] && warn_msg="$warn_msg ⚠️流量已用${pct}%(${used}/${lim}GB)"
                    fi
                fi
                echo "$warn_msg" > "$STATUS_DIR/warn.stat"; date +%s > "$STATUS_DIR/warn.ts"
            fi
            date +%s > "$STATUS_DIR/timestamp"
            rmdir "$lock" 2>/dev/null
        ) &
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
# ========================================================

while true; do
    # 异步状态读取
    sb_raw=$(get_status sb)
    case "$sb_raw" in
        running)       sb_stat=$(echo -e "${green}[运行中]${plain}") ;;
        stopped)       sb_stat=$(echo -e "${red}[已停止]${plain}") ;;
        not_installed) sb_stat=$(echo -e "${yellow}[未安装]${plain}") ;;
        *)             sb_stat=$(echo -e "${yellow}[检测中]${plain}") ;;
    esac

    bbr_raw=$(get_status bbr)
    case "$bbr_raw" in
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
    [ -z "$REMOTE_VERSION" ] && REMOTE_VERSION="$LOCAL_VERSION"
    if [ "$REMOTE_VERSION" != "$LOCAL_VERSION" ] && [ "$REMOTE_VERSION" != "404: Not Found" ] && [ -n "$REMOTE_VERSION" ] && [ "$REMOTE_VERSION" != "unknown" ]; then
        OTA_NOTICE="${red}🔥 发现新版本 [V${REMOTE_VERSION}] ! 请按 i 升级!${plain}"
    else
        OTA_NOTICE="${green}V${LOCAL_VERSION} (最新版)${plain}"
    fi

    warn_msg=$(get_status warn)
    refresh_status_async   # 主动后台刷新，保证下次更准

    clear
# 署名区
echo -e "${cyan}██╗   ██╗███████╗██╗     ██████╗ ██╗  ██╗${plain}\n${cyan}██║   ██║██╔════╝██║    ██╔═══██╗╚██╗██╔╝${plain}\n${blue}██║   ██║█████╗  ██║    ██║   ██║ ╚███╔╝ ${plain}"
echo -e "${blue}╚██╗ ██╔╝██╔══╝  ██║    ██║   ██║ ██╔██╗ ${plain}\n${purple} ╚████╔╝ ███████╗███████╗╚██████╔╝██╔╝ ██╗${plain}\n${purple}  ╚═══╝  ╚══════╝╚══════╝ ╚═════╝ ╚═╝  ╚═╝${plain}"
echo -e "${cyan}=======================================================${plain}\n   👨‍💻 作者GitHub项目 : ${blue}github.com/VeloxSpace${plain}\n   📝 作者Velo.x博客 : ${blue}222382.xyz${plain}"
echo -e "   ✈️ 作者Telegram   : ${blue}@Velox95${plain}\n   📡 面板内核状态   : ${OTA_NOTICE}"
[ -n "$warn_msg" ] && [ "$warn_msg" != "unknown" ] && echo -e "   ${red}🚨$warn_msg${plain}"
echo -e "${cyan}=======================================================${plain}"
    # ==============================================
    # 一：系统运维
    echo -e "${blue}[ 一：系统运维 ]${plain}\n  ${green}1.${plain}  📊 ${green}系统信息 (CPU/内存/磁盘)${plain}\n  ${green}2.${plain}  💾 ${green}磁盘占用 (各分区用量)${plain}"
    echo -e "  ${green}3.${plain}  ⏱️ ${green}运行时间/负载${plain}\n  ${green}4.${plain}  📊 ${green}内存报告 (静态快照)${plain}\n  ${green}5.${plain}  📈 ${green}CPU/内存实时监控 (q 退出)${plain}"
    
    # 二：网络调优
    echo -e "\n${blue}[ 二：网络调优 ]${plain}\n  ${green}6.${plain}  📦 ${green}代理核心管理 (启停/TCP·UDP·DNAT)${plain} ${sb_stat}"
    echo -e "  ${green}7.${plain}  🌐 ${green}WARP/Argo 出站详情 (只看不改)${plain}\n  ${green}8.${plain}  🚀 ${green}BBR 加速 (网络调优)${plain} ${bbr_stat}\n  ${green}9.${plain}  🧹 ${green}清理垃圾/释放内存 (日志/缓存/旧内核)${plain}"
    echo -e "  ${green}10.${plain} 🔄 ${green}重启 VPS (SSH 会掉线)${plain}"
    
    # 三：代理核心
    echo -e "\n${blue}[ 三：代理核心 ]${plain}\n  ${cyan}11.${plain} 🎬 ${cyan}流媒体解锁检测 (Netflix/ChatGPT 等，原生+WARP)${plain}"
    echo -e "  ${cyan}12.${plain} 🛡️ ${cyan}IP 纯净度/风险检测${plain}\n  ${cyan}13.${plain} 🛰️ ${cyan}线路检测 (NextTrace 回程路由)${plain}\n  ${cyan}14.${plain} 🚨 ${cyan}SSH 登录 TG 报警/开机通知${plain} ${tg_stat}"
    
    # 四：防御/自动化
    echo -e "\n${blue}[ 四：防御/自动化 ]${plain}\n  ${purple}15.${plain} 📈 ${purple}流量统计 (防超额/防停机)${plain} ${traffic_stat}"
    echo -e "  ${purple}16.${plain} 💽 ${purple}Swap 管理 (虚拟内存)${plain}\n  ${purple}17.${plain} 📝 ${purple}改主机名 (重连 SSH 后生效)${plain}\n  ${purple}18.${plain} 🔄 ${purple}系统维护/换内核 (高危)${plain}"
    echo -e "  ${purple}19.${plain} 🚨 ${purple}SSH 安全防御 (防爆破/Fail2Ban)${plain} ${f2b_stat}"
   
    # 五：备份/扫描
    echo -e "\n${blue}[ 五：备份/扫描 ]${plain}\n  ${yellow}20.${plain} ⏱️ ${yellow}定时任务 (自动重启/清理等)${plain}"
    echo -e "  ${yellow}21.${plain} 🔐 ${yellow}Acme 证书 (查到期/强制续签)${plain}\n  ${yellow}22.${plain} 🧳 ${yellow}资产备份 (打包/子机群发/TG 保管)${plain}\n  ${yellow}23.${plain} 🔍 ${yellow}全机资产扫描 (端口/服务/文件/账号)${plain}"
    
    echo -e "${cyan}  ---------------------------------------------------${plain}\n  ${purple}i.${plain} 🔄 ${purple}在线升级${plain}\n  ${red}U.${plain} 🗑️  ${red}卸载面板${plain}\n  ${red}0.${plain} ❌ ${red}退出${plain}\n${cyan}=====================================================${plain}"
    
    echo -ne "选 [${green}1${plain}-${yellow}23${plain}, ${purple}i${plain}, ${red}U${plain}, ${red}0${plain}]: "
    read choice
    
    case $choice in
        1) echo -e "\n${blue}--- 系统信息 ---${plain}"; hostnamectl; echo -e "操作系统: ${green}$(cat /etc/os-release | grep PRETTY_NAME | cut -d'"' -f2)${plain}" ;;
        2) echo -e "\n${blue}--- 磁盘 ---${plain}"; df -h ;;
        3) echo -e "\n${blue}--- 运行状态 ---${plain}"; uptime ;;
        4) echo -e "\n${blue}--- 📊 静态内存报告 ---${plain}"; free -h --si ;;
        5)
            while true; do
                echo -e "\n${cyan}--- 实时监控 CPU / 内存 (top) ---${plain}\n${yellow}Shift+M 按内存排序 | d→秒数→回车 改刷新间隔 | i 隐藏空闲 | q 退出${plain}"
                read -p "👉 回车进 top 监控，或输 0 返回: " top_choice
                
                if [[ -z "$top_choice" ]]; then
                    # 回车进 top
                    top
                    break
                elif [[ "$top_choice" == "0" ]]; then
                    # 捕捉到 0，返回
                    echo -e "${green}>>> 安全撤退。${plain}"
                    sleep 0.5
                    break
                else
                    # 乱输警告重选
                    echo -e "${red}❌ 拦：输入不对！请回车，或输入 0！${plain}"
                    sleep 1.2
                fi
            done
            ;;
        6)
        # ================= 代理核心检测 + 管理 =================
        send_tg_core() {
            local action="$1" core="$2"
            [ ! -f /etc/velkeep_tg.conf ] && return
            source /etc/velkeep_tg.conf 2>/dev/null
            [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ] && return
            local MSG="🔧 <b>[Velkeep 核心操作通知]</b>
主机: <code>$(hostname)</code>
操作: <b>${action}</b>
核心: <code>${core}</code>
时间: $(date +'%Y-%m-%d %H:%M:%S')"
            local MAIN_IF=$(ip -4 route ls | grep default | grep -v tun | grep -v warp | grep -v wg | awk '{print $5}' | head -n 1)
            if [ -n "$MAIN_IF" ]; then
                curl --interface "$MAIN_IF" -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" \
                    -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" \
                    --data-urlencode "text=$MSG" >/dev/null 2>&1 &
            else
                curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" \
                    -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" \
                    --data-urlencode "text=$MSG" >/dev/null 2>&1 &
            fi
        }

        get_core_info() {
            local name="$1" pid=""
            if [ "$name" = "mihomo" ]; then
                pid=$(pgrep -f "mihomo|clash-meta" 2>/dev/null | head -n1)
            elif [ "$name" = "cloudflared" ]; then
                pid=$(pgrep -f "cloudflared|cloudflared.*tunnel" 2>/dev/null | head -n1)
            else
                pid=$(pgrep -f "[/ ]${name}( |$)|${name} run|${name}-linux" 2>/dev/null | head -n1)
            fi
            [ -z "$pid" ] && return
            [ ! -r "/proc/$pid/cmdline" ] && return
            local full_cmd=$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null | sed 's/ $//')
            echo "$pid $full_cmd"
        }

       find_unit_by_pid() {
            local pid="$1"
            [ -z "$pid" ] && return
            local unit=$(cat /proc/$pid/cgroup 2>/dev/null | grep -oE 'system\.slice/[^/]+\.service' | head -n1 | sed 's|system.slice/||')
            [ -z "$unit" ] && unit=$(systemctl status "$pid" 2>/dev/null | head -n1 | grep -oE '[a-zA-Z0-9@_.-]+\.service' | head -n1)
            
            # 白名单：cron/systemd/docker 等系统服务不杀
            if echo "$unit" | grep -qiE 'cron|systemd|init|session|user@|docker|containerd'; then
                return
            fi
            [ -n "$unit" ] && echo "$unit"
        }

        collect_related_units() {
            local name="$1"
            local units="" info pid unit
            info=$(get_core_info "$name")
            if [ -n "$info" ]; then
                pid=$(echo "$info" | awk '{print $1}')
                unit=$(find_unit_by_pid "$pid")
                [ -n "$unit" ] && units="$unit"
            fi
            case "$name" in
                sing-box)    units="$units vx-core sing-box s-box singbox" ;;
                xray)        units="$units xray x-ui 3x-ui" ;;
                mihomo)      units="$units mihomo clash-meta clash" ;;
                cloudflared) units="$units cloudflared vx-argo velkeep-argo argo" ;;
            esac
            echo "$units" | tr ' ' '\n' | sort -u | tr '\n' ' '
        }

      do_stop() {
            local name="$1"
            echo -e "${cyan}>>> 停止 [${name}] ...${plain}"

            # 停进程前提取并存下最后日志
            local info=$(get_core_info "$name")
            if [ -n "$info" ]; then
                echo "$info" | sed -E "s/^[[:space:]]*[0-9]+[[:space:]]+//" > "/tmp/.velkeep_${name}_cmd.cache"
            fi

            local units=$(collect_related_units "$name")
            local u
            for u in $units; do
                systemctl stop "$u" 2>/dev/null
            done
            sleep 1

            local info=$(get_core_info "$name")
            if [ -n "$info" ]; then
                local pid=$(echo "$info" | awk '{print $1}')
                kill -TERM "$pid" 2>/dev/null
                [ "$name" != "cloudflared" ] && pkill -TERM -x "$name" 2>/dev/null
                [ "$name" = "mihomo" ] && pkill -TERM -x "clash-meta" 2>/dev/null
                sleep 1
                if kill -0 "$pid" 2>/dev/null; then
                    kill -KILL "$pid" 2>/dev/null
                    [ "$name" != "cloudflared" ] && pkill -KILL -x "$name" 2>/dev/null
                    sleep 0.5
                fi
            fi

            if [ -n "$(get_core_info "$name")" ]; then
                echo -e "${red}❌ 停止失败，仍有进程残留${plain}"
                return 1
            else
                echo -e "${green}✅ [${name}] 已停止${plain}"
                send_tg_core "停止" "$name"
                return 0
            fi
        }

        do_restart() {
            local name="$1"
            echo -e "${cyan}>>> 重启 [${name}] ...${plain}"

            # 读存下的日志
            local info=$(get_core_info "$name")
            local old_cmd=""
            if [ -n "$info" ]; then
                old_cmd=$(echo "$info" | sed -E "s/^[[:space:]]*[0-9]+[[:space:]]+//")
                echo "$old_cmd" > "/tmp/.velkeep_${name}_cmd.cache"
            else
                [ -f "/tmp/.velkeep_${name}_cmd.cache" ] && old_cmd=$(cat "/tmp/.velkeep_${name}_cmd.cache")
            fi

            local units=$(collect_related_units "$name")
            local u

            for u in $units; do
                systemctl stop "$u" 2>/dev/null
            done
            sleep 0.5
            [ "$name" != "cloudflared" ] && pkill -TERM -x "$name" 2>/dev/null
            [ "$name" = "mihomo" ] && pkill -TERM -x "clash-meta" 2>/dev/null
            sleep 0.5
            [ "$name" != "cloudflared" ] && pkill -KILL -x "$name" 2>/dev/null
            [ "$name" = "mihomo" ] && pkill -KILL -x "clash-meta" 2>/dev/null

            # 优先 systemd 拉起
            for u in $units; do
                if systemctl list-unit-files 2>/dev/null | grep -qi "^${u}.service"; then
                    systemctl restart "$u" 2>/dev/null && break
                fi
            done
            sleep 1

            if [ -n "$(get_core_info "$name")" ]; then
                echo -e "${green}✅ [${name}] 重启成功 (Systemd)${plain}"
                send_tg_core "重启" "$name"
                return 0
            fi

            # 无服务：原命令拉起
            if [ -n "$old_cmd" ]; then
                echo -e "${yellow}⚠️ Systemd 唤醒失败，使用原命令拉起...${plain}"
                # 临时 Argo 输出存临时文件
                if [ "$name" = "cloudflared" ]; then
                    nohup $old_cmd > /tmp/velkeep_argo_guerilla.log 2>&1 &
                else
                    nohup $old_cmd >/dev/null 2>&1 &
                fi
                sleep 2
                if [ -n "$(get_core_info "$name")" ]; then
                    echo -e "${green}✅ [${name}] 已通过原命令复活${plain}"
                    send_tg_core "重启" "$name"
                    return 0
                fi
            fi

            # sing-box 路径兜底
            if [ "$name" = "sing-box" ]; then
                for conf in /etc/vx_vne/config.json /etc/sing-box/config.json /usr/local/etc/sing-box/config.json; do
                    if [ -f "$conf" ] && [ -x /usr/local/bin/sing-box ]; then
                        nohup /usr/local/bin/sing-box run -c "$conf" >/dev/null 2>&1 &
                        sleep 2
                        if [ -n "$(get_core_info sing-box)" ]; then
                            echo -e "${green}✅ Sing-box 已用 $conf 拉起${plain}"
                            send_tg_core "重启" "sing-box"
                            return 0
                        fi
                    fi
                done
            fi

            echo -e "${red}❌ 重启失败${plain}"
            return 1
        }

        while true; do
            clear
            echo -e "\n${blue}=== 📦 代理核心检测 + 管理 ===${plain}"
            echo -e "${yellow}当前台北时间：${green}$(date +"%Y-%m-%d %H:%M:%S")${plain}\n"

            for core in sing-box xray mihomo cloudflared; do
                display=""
                case $core in
                    sing-box)    display="🚀 Sing-box" ;;
                    xray)        display="🛸 Xray" ;;
                    mihomo)      display="⚔️ Mihomo" ;;
                    cloudflared) display="🚇 Cloudflared/Argo" ;;
                esac

                info=$(get_core_info "$core")
                if [ -n "$info" ]; then
                    pid=$(echo "$info" | awk '{print $1}')
                    unit=$(find_unit_by_pid "$pid")
                    version="未知"
                    bin=$(echo "$info" | awk '{print $2}')
                    if [ -x "$bin" ]; then
                        version=$($bin version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[a-zA-Z0-9.-]*' | head -n1)
                        [ -z "$version" ] && version=$($bin -v 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[a-zA-Z0-9.-]*' | head -n1)
                        [ -z "$version" ] && version="未知"
                    fi
                    echo -e " ${display} : ${green}运行中 ✅${plain}  PID:${cyan}${pid}${plain}  版本:${cyan}${version}${plain}"
                    [ -n "$unit" ] && echo -e "    └─ 服务: ${yellow}${unit}${plain}"
               else
                    # 各种安装路径特征库（注意：不要加 local，防 Bash 报错）
                    is_installed=0
                    if command -v "$core" >/dev/null 2>&1 || [ -f "/usr/local/bin/$core" ] || [ -f "/tmp/.velkeep_${core}_cmd.cache" ]; then is_installed=1
                    elif [ "$core" = "xray" ] && { [ -f "/usr/local/x-ui/bin/xray-linux-amd64" ] || [ -f "/usr/local/x-ui/bin/xray" ] || systemctl list-unit-files 2>/dev/null | grep -qi "x-ui.service"; }; then is_installed=1
                    elif [ "$core" = "sing-box" ] && { [ -f "/etc/s-box/sing-box" ] || systemctl list-unit-files 2>/dev/null | grep -qiE "sing-box|s-box|vx-core"; }; then is_installed=1
                    elif [ "$core" = "mihomo" ] && { [ -f "/usr/local/bin/clash-meta" ] || [ -f "/usr/local/bin/mihomo" ] || systemctl list-unit-files 2>/dev/null | grep -qiE "mihomo|clash"; }; then is_installed=1
                    elif [ "$core" = "cloudflared" ] && { [ -f "/usr/local/bin/cloudflared" ] || command -v cloudflared >/dev/null 2>&1; }; then is_installed=1
                    fi

                    if [ "$is_installed" -eq 1 ]; then
                        echo -e " ${display} : ${red}已停止 ❌${plain}"
                    else
                        echo -e " ${display} : ${yellow}未安装 ⚠️${plain}"
                    fi
                fi
            done

            check_core_latest
            echo -e "\n${cyan}📡 [核心进程监听 TCP/UDP]${plain}"
            ss_out=$(ss -tunlp 2>/dev/null | grep -E 'sing-box|xray|mihomo|clash|cloudflared' || true)
            if [ -n "$ss_out" ]; then
                echo "$ss_out"
            else
                echo -e "${yellow}无监听${plain}"
            fi

            echo -e "\n${cyan}🔄 [IPv4 端口跳跃 DNAT]${plain}"
            dnat4=$(iptables -t nat -nL PREROUTING 2>/dev/null | grep DNAT || true)
            [ -n "$dnat4" ] && echo "$dnat4" || echo -e "${yellow}干净无残留${plain}"

            echo -e "\n${cyan}🔄 [IPv6 端口跳跃 DNAT]${plain}"
            dnat6=$(ip6tables -t nat -nL PREROUTING 2>/dev/null | grep DNAT || true)
            [ -n "$dnat6" ] && echo "$dnat6" || echo -e "${yellow}干净无残留${plain}"

            echo -e "\n${cyan}🌍 公网出口: ${green}$(curl -sS --max-time 3 https://ip.gs 2>/dev/null || echo '获取失败')${plain}"

            echo -e "\n${cyan}------------------------------------------------${plain}\n  ${green}1.${plain} 重启 Sing-box"
            echo -e "  ${red}2.${plain} 停止 Sing-box\n  ${green}3.${plain} 重启 Xray\n  ${red}4.${plain} 停止 Xray"
            echo -e "  ${green}5.${plain} 重启 Mihomo\n  ${red}6.${plain} 停止 Mihomo\n  ${green}7.${plain} 重启 Cloudflared/Argo ${yellow}(临时隧道会变URL)${plain}"
            echo -e "  ${yellow}0.${plain} 返回\n${cyan}------------------------------------------------${plain}"
            read -p "👉 选 [0-7]: " core_op

            case $core_op in
                1)
                    read -p "⚠️ 确认重启 Sing-box？(y/n): " conf
                    [[ "${conf,,}" == "y" ]] && do_restart "sing-box"
                    ;;
                2)
                    read -p "⚠️ 确认停止 Sing-box？(y/n): " conf
                    [[ "${conf,,}" == "y" ]] && do_stop "sing-box"
                    ;;
                3)
                    read -p "⚠️ 确认重启 Xray？(y/n): " conf
                    [[ "${conf,,}" == "y" ]] && do_restart "xray"
                    ;;
                4)
                    read -p "⚠️ 确认停止 Xray？(y/n): " conf
                    [[ "${conf,,}" == "y" ]] && do_stop "xray"
                    ;;
                5)
                    read -p "⚠️ 确认重启 Mihomo？(y/n): " conf
                    [[ "${conf,,}" == "y" ]] && do_restart "mihomo"
                    ;;
                6)
                    read -p "⚠️ 确认停止 Mihomo？(y/n): " conf
                    [[ "${conf,,}" == "y" ]] && do_stop "mihomo"
                    ;;
                7)
                    echo -e "${yellow}⚠️ 临时 Argo 隧道重启后 URL 会变化${plain}"
                    read -p "⚠️ 确认重启 Cloudflared/Argo？(y/n): " conf
                    [[ "${conf,,}" == "y" ]] && do_restart "cloudflared"
                    ;;
                0) break ;;
                *) echo -e "${red}无效选择${plain}"; sleep 1 ;;
            esac

            [[ "$core_op" =~ ^[1-7]$ ]] && read -p "👉 按回车继续..."
        done
        ;;
        
     7)
        echo -e "\n${blue}=== 🌐 WARP/Argo 出站详情 ===${plain}\n${yellow}调用检测网络出站链路，稍候...${plain}\n"
        
        # ================= 👇 WARP 检测 👇 =================
        echo -e "${cyan}[ WARP 解锁状态 ]${plain}"
        warp_status="off"
        warp_ip=""
        proxy_mode=""
        warp_socks_port=""

        if systemctl is-active --quiet warp-go 2>/dev/null || systemctl is-active --quiet wg-quick@wgcf 2>/dev/null || systemctl is-active --quiet warp-svc 2>/dev/null || _native_warp_on; then
            
            # 1. 直连 (timeout 防假死)
            trace=$(timeout 3 curl -s4 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || echo "error")
            if echo "$trace" | grep -q "warp=on"; then
                warp_status="on"
                warp_ip=$(echo "$trace" | grep ip= | cut -d= -f2)
            fi

            # 2. 测虚拟网卡 (WG 衍生版)
            if [[ "$warp_status" == "off" ]]; then
                for iface in wgcf warp wg0; do
                    if ip link show "$iface" >/dev/null 2>&1; then
                        trace=$(timeout 3 curl --interface "$iface" -s4 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || echo "error")
                        if echo "$trace" | grep -q "warp=on"; then
                            warp_status="on"
                            warp_ip=$(echo "$trace" | grep ip= | cut -d= -f2)
                            proxy_mode=" ${purple}(虚拟网卡路由: $iface)${plain}"
                            break
                        fi
                    fi
                done
            fi

            # 3. 本地 SOCKS5 (动态抓端口)
            if [[ "$warp_status" == "off" ]]; then
                proxy_ports=$(ss -nltp 2>/dev/null | grep -E 'warp-svc|warp-go' | awk '{print $4}' | grep -E '127\.0\.0\.1|::1' | awk -F':' '{print $NF}' | sort -u)
                # 原生 WARP (vx)：sing-box warp-local-in 固定 127.0.0.1:40000
                if _native_warp_on; then proxy_ports="$proxy_ports 40000"; fi
                for port in $proxy_ports; do
                    trace=$(timeout 3 curl -x socks5h://127.0.0.1:$port -s4 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || echo "error")
                    if echo "$trace" | grep -q "warp=on"; then
                        warp_status="on"
                        warp_ip=$(echo "$trace" | grep ip= | cut -d= -f2)
                        proxy_mode=" ${purple}(SOCKS5 局部代理 | 自动捕获端口: $port)${plain}"
                        warp_socks_port="$port"
                        break
                    fi
                done
            fi

            if [[ "$warp_status" == "on" ]]; then
                echo -e " 🛡️  WARP 状态 : ${green}已开并成功接管流量 ✅${plain}${proxy_mode}"
                warp_ip4=""; warp_ip6=""
                if [[ "$warp_ip" == *:* ]]; then
                    warp_ip6="$warp_ip"
                elif [ -n "$warp_ip" ]; then
                    warp_ip4="$warp_ip"
                fi

                if [ -z "$warp_ip4" ] || [ -z "$warp_ip6" ]; then
                    _sp="${warp_socks_port:-}"
                    [ -z "$_sp" ] && _sp=$(ss -nltp 2>/dev/null | grep -E 'warp-svc|warp-go' | awk '{print $4}' | grep -E '127\.0\.0\.1|::1' | awk -F':' '{print $NF}' | head -n1)
                    # 原生 WARP (vx)：无 warp-svc/warp-go 时用 40000
                    [ -z "$_sp" ] && _native_warp_on && _sp="40000"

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
                            # V6 改走 api6.ipify.org（vx 同款）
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
                            # 虚拟网卡 WARP 须绑网卡测
                            t6=$(timeout 3 curl --interface "$iface" -s6 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null)
                            warp_ip6=$(echo "$t6" | grep '^ip=' | cut -d= -f2 | head -n1)
                        fi
                    fi
                fi

                echo -e " 🛡️  出口 IPv4 : ${cyan}${warp_ip4:-没测到}${plain} (Cloudflare 节点)\n 🛡️  出口 IPv6 : ${cyan}${warp_ip6:-没测到/没启用}${plain} (Cloudflare 节点)"
            else
                echo -e " 🛡️  WARP 状态 : ${yellow}服务在跑但没接管流量 (查路由/代理配置) ⚠️${plain}"
            fi
        else
            echo -e " 🛡️  WARP 状态 : ${red}没开或未部署 ❌${plain}"
        fi
             # ================= 👇 Argo 检测（节点/容器分开）👇 =================
        echo -e "\n${cyan}[ Argo 隧道状态 ]${plain}"

        # 判断 cloudflared 是否容器探针
        _argo_is_probe_pid() {
            local pid="$1"
            [ -z "$pid" ] || [ ! -d "/proc/$pid" ] && return 1
            # cgroup 落在 docker/containerd 里 → 容器
            if grep -qE 'docker|containerd|kubepods|libpod' /proc/$pid/cgroup 2>/dev/null; then
                return 0
            fi
            local cmd
            cmd=$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null)
            # 容器内 常用 token-file + /run/secrets
            # 只把容器内 secrets 挂载判为容器探针，放行宿主机 --token-file
            if echo "$cmd" | grep -qE '/run/secrets/cf_tunnel'; then
                return 0
            fi
            return 1
        }

        # 宿主机 systemd 节点向服务
        ACTIVE_ARGO_SVC=""
        for svc in cloudflared velkeep-argo argo; do
            if systemctl is-active --quiet "$svc" 2>/dev/null; then
                ACTIVE_ARGO_SVC="$svc"
                break
            fi
        done

        # 分类 PID：节点 vs 探针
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

        # 探针不计节点 Argo
        if [ -n "$PROBE_ARGO_PIDS" ]; then
        echo -e " 📡 容器内 cloudflared : ${green}运行中${plain} ${yellow}(不计入节点 Argo)${plain}"
        fi

        # ========== 以下只报「节点 Argo」==========
        if [ -n "$ACTIVE_ARGO_SVC" ] || [ -n "$NODE_ARGO_PIDS" ]; then
            echo -e " 🚇 节点 Argo 进程 : ${green}运行中 ✅${plain}"

            # 1) 本地 config 固定隧道
            if [ -f "/etc/cloudflared/config.yml" ] && grep -q "tunnel:" "/etc/cloudflared/config.yml" 2>/dev/null; then
                tunnel_id=$(grep "tunnel:" /etc/cloudflared/config.yml | awk '{print $2}' | tr -d '"' | tr -d "'")
                echo -e " 🔗 链路模式 : ${purple}本地配置 (固定隧道)${plain}\n 🆔 隧道 UUID : ${cyan}${tunnel_id}${plain} ${green}✅${plain}"

            else
                # 2) 宿主机 Token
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

                if [ -n "$argo_token_live" ]; then
                    echo -e " 🔗 链路模式 : ${purple}Token 模式 (固定隧道)${plain}\n 🔑 绑定凭证 : ${cyan}[已绑定]${plain} ${green}✅${plain}"
                elif { [ -n "$ACTIVE_ARGO_SVC" ] && systemctl cat "$ACTIVE_ARGO_SVC" 2>/dev/null | grep -q -- '--token-file'; } \
                  || { [ -n "$NODE_ARGO_PIDS" ] && for _p in $NODE_ARGO_PIDS; do tr '\0' ' ' < /proc/$_p/cmdline 2>/dev/null; done | grep -q -- '--token-file'; }; then
                    echo -e " 🔗 链路模式 : ${purple}Token-File 模式 (固定隧道)${plain}\n 🔑 绑定凭证 : ${cyan}[外部凭证文件托管]${plain} ${green}✅${plain}"
                else
                    # 3) 临时隧道：优先无服务日志，再按节点服务/PID 关联近期日志，避免旧 journal 脏 URL
                    argo_url=""
                    [ -f /tmp/velkeep_argo_guerilla.log ] && \
                        argo_url=$(grep -oE '[a-zA-Z0-9.-]+\.trycloudflare\.com' /tmp/velkeep_argo_guerilla.log 2>/dev/null | tail -n 1)

                    if [ -z "$argo_url" ] && [ -n "$ACTIVE_ARGO_SVC" ]; then
                        argo_url=$(journalctl -u "$ACTIVE_ARGO_SVC" --no-pager -n 80 --since "30 min ago" 2>/dev/null \
                            | grep -oE '[a-zA-Z0-9.-]+\.trycloudflare\.com' | tail -n 1)
                    fi

                    # 有节点 PID 才用 _COMM=cloudflared 并限时间，降探针历史污染
                    if [ -z "$argo_url" ] && [ -n "$NODE_ARGO_PIDS" ]; then
                        argo_url=$(journalctl _COMM=cloudflared --no-pager -n 50 --since "30 min ago" 2>/dev/null \
                            | grep -oE '[a-zA-Z0-9.-]+\.trycloudflare\.com' | tail -n 1)
                    fi
                 # 4) 常见脚本落盘（s-box / x-ui 等）
                    if [ -z "$argo_url" ]; then
                        for _dir in /etc/s-box /etc/x-ui /usr/local/x-ui /etc/s-ui \
                                    /etc/sing-box /usr/local/etc/sing-box /tmp; do
                            [ -d "$_dir" ] || continue
                            argo_url=$(grep -rsoE --include='*.log' --include='*.json' \
                                --include='*.yaml' --include='*.yml' --include='*.txt' \
                                '[a-zA-Z0-9.-]+\.trycloudflare\.com' "$_dir" 2>/dev/null | \
                                sed 's/.*://' | tail -n 1)
                            [ -n "$argo_url" ] && break
                        done
                    fi

                    if [ -n "$argo_url" ]; then
                        echo -e " 🔗 链路模式 : ${cyan}https://${argo_url}${plain} ${yellow}(临时隧道，可复制为 SNI)${plain}\n 💡 ${yellow}重启后临时域名会变，重部署后再来复制。${plain}"
                    else
                        echo -e " 🔗 链路模式 : ${yellow}节点 Argo 运行中，但未抓到 trycloudflare SNI${plain}\n 💡 ${yellow}刚启动稍等再进 7；固定隧道到 CF Zero Trust 看域名。${plain}"
                    fi
                fi
            fi
        else
            echo -e " 🚇 节点 Argo 进程 : ${red}未运行 ❌${plain}"
            if [ -n "$PROBE_ARGO_PIDS" ]; then
                echo -e " 💡 ${cyan}仅测到容器内 cloudflared，节点侧 Argo 没开。${plain}"
            fi
        fi
        echo ""
        read -p "👉 回车继续..."
        ;;
        
     8)
        echo -e "\n${blue}=== 🚀 BBR 引擎与网络调优 (自适应防爆版) ===${plain}"
        
        check_virt_safe "网络协议栈修改" || { echo ""; read -p "👉 回车返回..."; continue; }

        kernel_version=$(uname -r | awk -F- '{print $1}')
        kernel_main=$(echo $kernel_version | awk -F. '{print $1"."$2}')
        current_cc=$(sysctl net.ipv4.tcp_congestion_control 2>/dev/null | awk '{print $3}')
        BBR_CONF="/etc/sysctl.d/99-velkeep-bbr-ultimate.conf"
        
        awk -v ver="$kernel_main" 'BEGIN {if (ver < 4.9) exit 0; else exit 1}' && {
            echo -e "${red}❌ 内核 ($kernel_version) 低于 4.9，开 BBR 会断网！${plain}"
            echo ""; read -p "👉 回车返回..."; continue
        }

       # === 👇 态势感知检测 👇 ===
        echo -e "🔎 ${cyan}系统内核版本:${plain} ${kernel_version}\n🚥 ${cyan}当前拥塞算法 (CC):${plain} ${yellow}${current_cc}${plain}"
        
        if [[ "$current_cc" == *"bbr"* ]]; then
            # 删除 local 声明和回车符
            sys_rmem=$(sysctl -n net.core.rmem_max 2>/dev/null | tr -d '\r')
            if [[ "$sys_rmem" == "33554432" || "$sys_rmem" == "67108864" ]]; then
                echo -e "🚀 ${cyan}调优档位:${plain} ${purple}32MB 极速版 (大内存/高并发)${plain}"
            elif [[ "$sys_rmem" == "16777216" ]]; then
                echo -e "🛡️ ${cyan}调优档位:${plain} ${green}16MB 标准版 (性能/稳定兼顾)${plain}"
            elif [[ "$sys_rmem" == "8388608" ]]; then
                echo -e "⚠️ ${cyan}调优档位:${plain} ${yellow}8MB 轻量版 (小内存机)${plain}"
            else
                echo -e "🌐 ${cyan}调优档位:${plain} ${cyan}系统原生版 (没扩缓冲)${plain}"
            fi
        fi
        echo -e "${blue}---------------------------------------------------${plain}"
        # === 👆 检测结束 👆 ===

        if [[ "$current_cc" == *"bbr"* && ( -f "$BBR_CONF" || -f /etc/sysctl.d/99-velox-bbr-ultimate.conf ) ]]; then
            echo -e "${green}✅ BBR 加速引擎已在正常！${plain}"
            read -p "👉 卸载 BBR/网络调优？(y/n): " act_rm
            if [[ "${act_rm,,}" == "y" ]]; then
                echo -e "\n${yellow}执行卸载...${plain}"
                rm -f "$BBR_CONF" /etc/sysctl.d/99-velox-bbr-ultimate.conf /etc/sysctl.d/99-velox-bbr.conf /etc/modules-load.d/velkeep-bbr.conf /etc/modules-load.d/velox-bbr.conf /etc/sysctl.d/99-velkeep-network.conf /etc/sysctl.d/99-velox-network.conf 2>/dev/null
                # 不删 /etc/sysctl.conf 里用户自己的行，面板配置只在 sysctl.d
                sysctl -w net.ipv4.tcp_congestion_control=cubic >/dev/null 2>&1
                sysctl -w net.core.default_qdisc=fq_codel >/dev/null 2>&1
                sysctl --system >/dev/null 2>&1
                DEFAULT_IF=$(ip route get 8.8.8.8 2>/dev/null | awk '{print $5}' | head -n 1)
                [ -n "$DEFAULT_IF" ] && tc qdisc del dev $DEFAULT_IF root >/dev/null 2>&1
                echo -e "${green}✅ BBR/调优已清除，恢复原厂！${plain}"
            fi
            echo ""; read -p "👉 回车返回..."; continue
        fi

        read -p "👉 确认开启 TCP/UDP/BBR 调优？(y/n): " act_add
        [[ "${act_add,,}" != "y" ]] && { echo ""; read -p "👉 回车返回..."; continue; }

        echo -e "\n${cyan}>>> 清旧规则，写新调优...${plain}"
        rm -f /etc/sysctl.d/99-velkeep-bbr.conf /etc/sysctl.d/99-velox-bbr.conf /etc/sysctl.d/99-velox-bbr-ultimate.conf /etc/modules-load.d/velox-bbr.conf /etc/sysctl.d/99-velkeep-network.conf /etc/sysctl.d/99-velox-network.conf 2>/dev/null
        
        modprobe tcp_bbr 2>/dev/null
        echo "tcp_bbr" > /etc/modules-load.d/velkeep-bbr.conf

        total_mem=$(free -m | awk '/^Mem:/{print $2}')
        echo -e "🧠 ${cyan}测到内存: ${plain}${total_mem} MB"

        cat <<EOF_BBR > "$BBR_CONF"
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.ipv4.tcp_ecn=1
net.ipv4.tcp_fastopen=3
fs.file-max=1048576
net.ipv4.ip_local_port_range=1024 65535
EOF_BBR

        if [[ "$total_mem" -ge 2000 ]]; then
            echo -e "🚀 ${green}内存 ≥2GB，用 32MB 极速版！${plain}"
            cat <<EOF_BBR >> "$BBR_CONF"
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
            echo -e "🛡️ ${green}内存 ≥800MB，用 16MB 标准版！${plain}"
            cat <<EOF_BBR >> "$BBR_CONF"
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
            echo -e "⚠️ ${yellow}内存 <800MB，用 8MB 轻量版！${plain}"
            cat <<EOF_BBR >> "$BBR_CONF"
net.ipv4.tcp_rmem = 4096 87380 8388608
net.ipv4.tcp_wmem = 4096 65536 8388608
net.core.rmem_max = 8388608
net.core.wmem_max = 8388608
net.ipv4.udp_mem = 32768 65536 131072
net.core.netdev_max_backlog = 4096
EOF_BBR
        fi

        sysctl --system >/dev/null 2>&1
        
        if sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -q bbr; then
            echo -e "\n${green}🎉 BBR 调优已生效！${plain}"
        else
            echo -e "\n${red}❌ 启用失败：内核或云厂商环境受限。${plain}"
            rm -f "$BBR_CONF" /etc/modules-load.d/velkeep-bbr.conf /etc/sysctl.d/99-velox-bbr-ultimate.conf /etc/modules-load.d/velox-bbr.conf
        fi
        echo ""; read -p "👉 回车返回..."
        ;;
        
    9)
        while true; do
            clear
            echo -e "\n${blue}=== 🧹 清理 ===${plain}\n  ${green}1.${plain} 🧹 清理 (日志/apt缓存/旧内核/Docker构建缓存/释放内存)"
            echo -e "  ${yellow}2.${plain} 🛑 停 WARP (只停进程，不删配置)\n  ${red}3.${plain} 🗑️ 卸载 WARP 防护 (删客户端)\n  ${cyan}0.${plain} 🔙 返回"
            echo -e "${cyan}---------------------------------------------------${plain}"
            read -p "👉 选清理模式 [0-3]: " clean_choice

            case $clean_choice in
               1)
                    echo -e "\n${yellow}清理无用依赖/缓存...${plain}"
                    
                    echo -e "   ${cyan}fwupd 是固件更新服务，VPS 用不上，停用省约 160MB 内存。${plain}"
                    
                    echo -e -n " 🗑️  1. 卸载 fwupd 并清依赖... "
                    systemctl stop fwupd 2>/dev/null
                    systemctl disable fwupd 2>/dev/null
                    systemctl mask fwupd 2>/dev/null
                    $PKG_REMOVE fwupd >/dev/null 2>&1
                    echo -e "[${green}清理完毕 ✅${plain}]"
                    
                    echo -n " 📝  2. 清理 Systemd 历史日志 (保留近 3 天 / 上限 200M)... "
                    if command -v journalctl >/dev/null 2>&1; then
                        journalctl --vacuum-time=3d >/dev/null 2>&1
                        journalctl --vacuum-size=200M >/dev/null 2>&1
                    fi
                    # journal 上限 SystemMaxUse=200M，超了自动删旧，不用手动清
                    _jd_conf="/etc/systemd/journald.conf"
                    if grep -qE '^[#[:space:]]*SystemMaxUse=' "$_jd_conf" 2>/dev/null; then
                        sed -i -E 's|^[#[:space:]]*SystemMaxUse=.*|SystemMaxUse=200M|' "$_jd_conf"
                    elif grep -q '^\[Journal\]' "$_jd_conf" 2>/dev/null; then
                        sed -i '/^\[Journal\]/a SystemMaxUse=200M' "$_jd_conf"
                    else
                        printf '\n[Journal]\nSystemMaxUse=200M\n' >> "$_jd_conf"
                    fi
                    systemctl restart systemd-journald 2>/dev/null
                    echo -e "[${green}日志清理完成 ✅（上限 200M 已设）${plain}]"
                    
                    echo -n " 📦  3. 清理 apt/yum 缓存与残余依赖... "
                    if command -v apt-get >/dev/null 2>&1; then
                        apt-get clean >/dev/null 2>&1
                        apt-get autoremove -y >/dev/null 2>&1
                        # apt lists 删后 update 重建
                        rm -rf /var/cache/apt/archives/partial /var/cache/apt/archives/*.deb 2>/dev/null
                        rm -f /var/cache/apt/pkgcache.bin /var/cache/apt/srcpkgcache.bin 2>/dev/null
                    else
                        $PKG_CLEAN >/dev/null 2>&1
                    fi
                    # Snap/VS Code 缓存手动清
                    rm -rf /var/lib/snapd/cache/* 2>/dev/null
                    _VS_DIR="/root/.vscode-server/cli/servers"
                    if [ -d "$_VS_DIR" ]; then
                        (cd "$_VS_DIR" && ls -1t | tail -n +2 | xargs -I {} rm -rf "{}" 2>/dev/null)
                    fi
                    echo -e "[${green}包缓存清理完毕 ✅${plain}]"
                    
                    echo -n " ⚡  4. 停用强制释放缓存内存... "
                    sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
                    echo -e "[${green}内存正常恢复 ✅${plain}]"
                    
                    # 5. 旧内核：只卸非当前运行的 linux-image，不动脚本/Docker/配置
                    echo -e " 🐧  5. 检测可安全移除的旧内核..."
                    _running_k=$(uname -r)
                    _old_images=""
                    if command -v dpkg >/dev/null 2>&1; then
                        _old_images=$(dpkg -l 'linux-image-*' 2>/dev/null | awk '/^ii/{print $2}' | grep -E '^linux-image-[0-9]' | grep -v "linux-image-${_running_k}" | grep -v 'linux-image-generic' | grep -v 'linux-image-gcp' | grep -v 'linux-image-aws' | grep -v 'linux-image-azure' || true)
                    fi
                    if [ -n "$_old_images" ]; then
                        echo -e "   ${yellow}当前运行内核: ${cyan}${_running_k}${plain}\n   ${yellow}将删以下旧内核（不动当前内核）:${plain}"
                        echo "$_old_images" | sed 's/^/     - /'
                        read -p "   👉 确认卸载以上旧内核？(y/n) [回车默认 n]: " _purge_k
                        if [[ "${_purge_k,,}" == "y" ]]; then
                            if command -v apt-get >/dev/null 2>&1; then
                                DEBIAN_FRONTEND=noninteractive apt-get purge -y $_old_images >/dev/null 2>&1
                                DEBIAN_FRONTEND=noninteractive apt-get autoremove -y >/dev/null 2>&1
                            fi
                            echo -e "   [${green}旧内核已清理 ✅${plain}]"
                        else
                            echo -e "   [${cyan}已跳过旧内核清理${plain}]"
                        fi
                    else
                        echo -e "   [${cyan}未发现可移除的旧内核，已跳过${plain}]"
                    fi
                    
                    
                    # 6. Docker 构建缓存：只删做镜像的中间层，不动容器/镜像/数据卷
                    if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
                        _dk_cache=$(docker system df --format '{{.Type}} {{.Size}}' 2>/dev/null | awk '/^Build Cache/{print $3}')
                        echo -e " 🐳  6. Docker 构建缓存 ${_dk_cache:-未知}，清理中（只删缓存，不动容器/镜像/数据卷）..."
                        _dk_total=$(docker builder prune -f 2>/dev/null | awk '/^Total:/{print $2}')
                        echo -e "   [${green}构建缓存已清理 ✅ 腾出 ${_dk_total:-0B}${plain}]"
                    fi
                    echo -e "\n${green}🎉 清理完成。没动代理与业务配置，Docker 只删了构建缓存。${plain}\n${yellow}journal 活跃日志清不掉属正常；apt lists 若仍偏大，可手动 apt-get update${plain}"
                    read -p "👉 回车继续..."
                    ;;
                2)
                    echo -e "\n${yellow}>>> 软性关闭 WARP 释放内存...${plain}"
                    if _native_warp_on; then
                        # 原生 WARP 在 sing-box 内：重启核心会断一下节点，默认只清缓存
                        read -p "⚠️ WARP 在核心里，重启会断一下节点。只清缓存回车；重启核心输 y: " confirm_vx_restart
                        if [[ "${confirm_vx_restart,,}" == "y" ]]; then
                            systemctl restart vx-core.service 2>/dev/null
                            echo -e "${green}✅ 节点核心已重启。${plain}"
                        else
                            echo -e "${cyan}没重启核心，只清了缓存。${plain}"
                        fi
                        sync; echo 3 > /proc/sys/vm/drop_caches
                        echo -e "${green}✅ 缓存已清理。${plain}"
                    else
                        systemctl stop warp-svc warp-go wg-quick@wgcf 2>/dev/null; systemctl disable warp-svc warp-go wg-quick@wgcf 2>/dev/null
                        pkill -9 warp-svc 2>/dev/null; pkill -9 warp-go 2>/dev/null
                        sync; echo 3 > /proc/sys/vm/drop_caches
                        echo -e "${green}✅ WARP 已停，配置未动。${plain}"
                    fi
                    read -p "👉 回车继续..."
                    ;;
                3)
                    read -p "⚠️ 确认卸载 WARP 吗？(y/n): " confirm_warp
                    if [[ "${confirm_warp,,}" == "y" ]]; then
                        echo -e "\n${cyan}>>> 执行断网与卸载...${plain}"
                        warp-cli disconnect 2>/dev/null
                        systemctl stop warp-svc 2>/dev/null; systemctl disable warp-svc 2>/dev/null
                        pkill -9 -f "warp-svc" 2>/dev/null
                        $PKG_REMOVE cloudflare-warp 2>/dev/null
                        rm -rf /var/lib/cloudflare-warp /etc/cloudflare-warp ~/.local/share/cloudflare-warp \
                               /etc/apt/sources.list.d/cloudflare-client.list /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg 2>/dev/null
                        if ! ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1; then echo -e "${yellow}⚠️ 当前 ping 不通 1.1.1.1，可能是禁 ping 或网络问题。没有改你的 /etc/resolv.conf，请自己确认 DNS 是否正常。${plain}"; fi
                        sync; echo 3 > /proc/sys/vm/drop_caches
                        echo -e "${green}✅ WARP 已卸载！${plain}"
                    else
                        echo -e "${yellow}已取消。${plain}"
                    fi
                    read -p "👉 回车继续..."
                    ;;
                0) break ;;
                *) echo -e "\n${red}❌ 无效选择。${plain}"; sleep 1 ;;
            esac
        done
        ;;
        
     10) 
        echo -e "\n${red}⚠️ 警告：此操作将重启整台 VPS 服务器！${plain}\n${yellow}执行后 SSH 会断开，等 1-2 分钟再连。${plain}"
        read -p "确定要整机重启吗？(y/n): " c
        [[ "$c" == "y" || "$c" == "Y" ]] && reboot 
        ;;
        
    11)
        while true; do
        echo -e "\n${blue}=== 🎬 流媒体/AI 解锁检测 (VeloxUnlock) ===${plain}\n${cyan}📡 检测代理环境...${plain}"
        require_deps curl
        detect_warp
        proxy_port="$DETECTED_PROXY_PORT"
        warp_iface="$DETECTED_WARP_IFACE"
        if [[ -n "$proxy_port" ]]; then
            echo -e "\n${yellow}💡 测到 WARP 代理 (端口: $proxy_port)，可对比原生和 WARP 出口${plain}"
        elif [[ -n "$warp_iface" ]]; then
            echo -e "\n${yellow}💡 测到 WARP 虚拟网卡 ($warp_iface)，对比模式用不了，只能测当前出口${plain}"
        else
            echo -e "\n${yellow}>>> 没测到 WARP，只能测原生出口。${plain}"
        fi
        echo -e "  ${green}1.${plain} 🌍 原生出口检测 (IPv4)\n  ${cyan}2.${plain} 🎯 原生 vs WARP 对比检测 (IPv4)\n  ${green}3.${plain} 🌍 原生出口检测 (IPv6)\n  ${cyan}4.${plain} 🎯 原生 vs WARP 对比检测 (IPv6)\n  ${yellow}0.${plain} 🔙 返回"
        read -p "👉 选 [0-4]，回车选 1: " test_choice
        case "${test_choice:-1}" in
            0) break ;;
            1) run_unlock_test --preset all -m 4 ;;
            3) run_unlock_test --preset all -m 6 ;;
            2|4)
                if [[ -z "$proxy_port" ]]; then
                    echo -e "\n${red}❌ 没测到 WARP 代理端口，对比测不了。先开 WARP，或选 1/3 测原生。${plain}"
                    read -p "👉 按回车返回检测菜单..."; continue
                fi
                _m=4; [ "$test_choice" = 4 ] && _m=6
                run_unlock_test --preset all -m "$_m" --socks5 "socks5h://127.0.0.1:$proxy_port" --compare
                ;;
            *) echo -e "\n${red}❌ 输入 0 到 4。${plain}"; sleep 1; continue ;;
        esac
        echo -e "\n${yellow}------------------------------------------${plain}"
        read -p "👉 检测完毕！回车返回检测菜单..." < /dev/tty
        done
        ;;
        
    12)
        echo -e "\n${blue}=== 🛡️ IP 纯净度/风险检测 ===${plain}\n${yellow}查出站 IP 纯净度...${plain}\n"

        # 用 jq 提取
        require_deps curl jq

        VPS_IP=$(curl -s4m 3 https://api.ipify.org || curl -s4m 3 https://ip.gs)
        
        if [ -n "$VPS_IP" ]; then
            echo -e "🌍 当前出站 IP: ${cyan}${VPS_IP}${plain}\n"
            echo -e "${cyan}--- 🌐 国际核心数据库 (IP-API) 解析 ---${plain}"
            
            # jq 解析 JSON，不怕字段顺序
            JSON_DATA=$(curl -sL "http://ip-api.com/json/$VPS_IP?lang=zh-CN&fields=country,regionName,city,isp,org,as,mobile,proxy,hosting" 2>/dev/null)
            
            if echo "$JSON_DATA" | jq -e . >/dev/null 2>&1; then
                echo -e "  🔹 国家/地区      : $(echo "$JSON_DATA" | jq -r '.country')"
                echo -e "  🔹 省份/州        : $(echo "$JSON_DATA" | jq -r '.regionName')"
                echo -e "  🔹 城市           : $(echo "$JSON_DATA" | jq -r '.city')"
                echo -e "  🔹 ISP 运营商     : $(echo "$JSON_DATA" | jq -r '.isp')"
                echo -e "  🔹 所属机构       : $(echo "$JSON_DATA" | jq -r '.org')"
                echo -e "  🔹 ASN 号         : $(echo "$JSON_DATA" | jq -r '.as')"
                
                is_mobile=$(echo "$JSON_DATA" | jq -r '.mobile')
                is_proxy=$(echo "$JSON_DATA" | jq -r '.proxy')
                is_hosting=$(echo "$JSON_DATA" | jq -r '.hosting')
                
                echo -e "  🔹 移动网络(手机) : $( [ "$is_mobile" == "true" ] && echo "\033[1;33m是\033[0m" || echo "否" )"
                echo -e "  🔹 VPN/代理标记   : $( [ "$is_proxy" == "true" ] && echo "\033[1;31m是 (高风险)\033[0m" || echo "\033[1;32m否 (干净)\033[0m" )"
                echo -e "  🔹 机房 IP        : $( [ "$is_hosting" == "true" ] && echo "\033[1;33m是 (Hosting)\033[0m" || echo "\033[1;32m否 (原生家宽)\033[0m" )"
            else
                echo -e "${red}❌ API 响应异常或解析失败。${plain}"
            fi
            
            echo -e "\n${cyan}--- 🏢 IPinfo 国际 ASN 辅助认证 ---${plain}"
            IPINFO_ORG=$(curl -s4m 3 https://ipinfo.io/$VPS_IP/org 2>/dev/null)
            echo -e "  🔹 核心归属       : ${yellow}${IPINFO_ORG:-获取超时}${plain}"

            echo -e "
${green}💡 说明：${plain}原生 IP 解锁较好；机房 IP 可能遇验证码；被标记为代理建议套 WARP 出口。"
            
            echo -e "\n🔗 ${cyan}Scamalytics 欺诈分数: ${plain}\033[4;34mhttps://scamalytics.com/ip/$VPS_IP\033[0m"
        else
            echo -e "${red}❌ 拿不到本机 IP，查网络连接。${plain}"
        fi
        
        echo -e "\n${yellow}------------------------------------------${plain}"
        read -p "👉 回车返回..."
        ;;

          13)
                    while true; do
                        clear
                        echo -e "\n${blue}=== 🛰️ 线路质量检测 (NextTrace) ===${plain}\n${yellow}💡 静态工具，不常驻，测完释放${plain}\n${cyan}--------------------------------------------------------${plain}"

                        ensure_nexttrace() {
                            if command -v nexttrace >/dev/null 2>&1; then return 0; fi
                            echo -e "\n${yellow}⚠️ 没测到 NextTrace 路由追踪组件。${plain}\n${yellow}将执行官方脚本安装: ${plain}curl -sL https://nxtrace.org/nt | bash"
                            read -p " 👉 是否允许系统自动安装？(y/n): " _nt_install
                            if [[ "${_nt_install,,}" != "y" ]]; then
                                echo -e "${yellow}已取消安装。${plain}"
                                return 1
                            fi
                            echo -e "${cyan}⏳ 安装 NextTrace...${plain}"
                            if fetch_script https://nxtrace.org/nt; then
                                hash -r 2>/dev/null
                                export PATH="$PATH:/usr/local/bin:/usr/bin"
                                if command -v nexttrace >/dev/null 2>&1; then
                                    echo -e "${green}✅ 安装成功${plain}"
                                    return 0
                                fi
                            fi
                            echo -e "${red}❌ 安装失败，查网络后重试。${plain}"
                            return 1
                        }

                        # 先 who am i 拿 IP，失败用 SSH_CLIENT
                        CLIENT_IP=$(who am i | awk '{print $NF}' | tr -d '()')
                        [[ -z "$CLIENT_IP" ]] && CLIENT_IP=$(echo "${SSH_CLIENT:-}" | awk '{print $1}')
                        VPS_IP=$(curl -4 -fsS --max-time 3 https://ifconfig.me 2>/dev/null || echo "当前VPS公网IP")

                        echo -e "  📡 你的本地网络 IP (SSH 来源): ${cyan}${CLIENT_IP:-未检测到}${plain}\n  🖥️  当前 VPS 公网 IP (仅供参考): ${cyan}${VPS_IP}${plain}\n${cyan}--------------------------------------------------------${plain}"
                        echo -e "  ${green}1.${plain} 🌐 回程扫描 (本 VPS -> 国内三网)"
                        if [ -n "$CLIENT_IP" ]; then
                            echo -e "  ${green}2.${plain} 🎯 回程到你电脑"
                        else
                            echo -e "  ${yellow}2.${plain} 🎯 回程到你电脑 (${red}没拿到本地 IP，用选项 3 手输${plain})"
                        fi
                        echo -e "  ${green}3.${plain} 📍 手动测路由 (指定目标 IP/本地去程指令)\n  ${purple}0.${plain} 🔙 返回\n${cyan}--------------------------------------------------------${plain}"
                        read -p " 👉 选模式 [0-3]: " trace_choice

                        case $trace_choice in
                            1)
                                ensure_nexttrace || { read -p "👉 回车返回..."; continue; }
                                echo -e "\n${cyan}回程扫描中...${plain}\n${yellow}要点：亚洲机回国不该绕美国，美西不该绕欧洲；CN2/AS4809、联通A网/AS9929、移动CMIN2/AS58807 是优质线路。${plain}"
                                nexttrace --fast-trace
                                echo -e "\n${green}✅ 扫描结束。${plain}"
                                read -p "👉 回车返回..."
                                continue
                                ;;
                            2)
                                if [ -z "$CLIENT_IP" ]; then
                                    echo -e "${red}❌ 没拿到 SSH 来源 IP，用选项 3 手输。${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                ensure_nexttrace || { read -p "👉 回车返回..."; continue; }
                                echo -e "\n${cyan}=== 追踪回程：VPS -> ${CLIENT_IP} ===${plain}\n${yellow}要点：亚洲机回国不该绕美国，美西不该绕欧洲；CN2/AS4809、联通A网/AS9929、移动CMIN2/AS58807 是优质线路。${plain}"
                                nexttrace "$CLIENT_IP"
                                echo -e "\n${green}✅ 检测结束。${plain}"
                                read -p "👉 回车返回..."
                                continue
                                ;;
                            3)
                                ensure_nexttrace || { read -p "👉 回车返回..."; continue; }
                                echo -e "\n${cyan}=== 📍 手动测路由与去程指令 ===${plain}\n${purple}📌 注意：路由非对称，这里测的是 VPS 往外发的包。${plain}"
                                echo -e "${red}❌ 别填本 VPS 的 IP，那是测自己！${plain}\n${cyan}--------------------------------------------------------${plain}\n${yellow}❓ 测【你电脑 -> 本 VPS】去程？${plain}"
                                echo -e "${yellow}👉 复制下面指令，在本地电脑执行：${plain}\n   💻 Windows (CMD/PowerShell) :  ${green}tracert -d ${VPS_IP}${plain}\n   🍎 macOS/Linux (终端)       :  ${green}traceroute -n ${VPS_IP}${plain}"
                                echo -e "${cyan}--------------------------------------------------------${plain}"
                                read -p " 📡 测【本 VPS -> 其它 IP】输目标 IP (回车取消): " target_ip
                                target_ip=$(echo "$target_ip" | tr -d '[:space:]')
                                if [ -z "$target_ip" ]; then
                                    echo -e "${yellow}已取消查询。${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                if ! [[ "$target_ip" =~ ^[0-9a-fA-F:.]+$ ]]; then
                                    echo -e "${red}❌ 格式不对：输入正确的 IP 地址。${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                echo -e "\n${cyan}追踪从本 VPS 到目标 IP: [$target_ip] 的路由...${plain}\n"
                                nexttrace "$target_ip"
                                echo -e "\n${green}✅ 检测结束。${plain}"
                                read -p "👉 回车返回..."
                                continue
                                ;;
                            0)
                                break
                                ;;
                            *)
                                echo -e "${red}❌ 指令错误，输入 0-3。${plain}"
                                sleep 1
                                ;;
                        esac
                    done
                    ;;
        
       14)
            while true; do
                echo -e "\n${blue}=== 🚨 Telegram 全局防护与报警监控中枢 ===${plain}"
                TG_CONF="/etc/velkeep_tg.conf"

                # 全局凭证状态
                if [ -f "$TG_CONF" ] && grep -q "GLOBAL_TG_TOKEN" "$TG_CONF"; then
                    source "$TG_CONF"
                    TG_CRED_STAT="${green}已配置 ✅${plain}"
                else
                    TG_CRED_STAT="${yellow}未配置 ⚠️${plain}"
                fi

                # SSH 报警状态
                if [ -f "/usr/local/bin/ssh_tg_alert.sh" ]; then
                    ALERT_STAT="${green}运行中 ✅${plain}"
                else
                    ALERT_STAT="${yellow}未部署 ⚠️${plain}"
                fi

                # 日报状态
                P_CRON=$(crontab -l 2>/dev/null | grep "velkeep_pulse_alert.sh")
                if [ -n "$P_CRON" ]; then
                    P_MIN_RAW=$(echo "$P_CRON" | awk '{print $1}')
                    P_HOUR_RAW=$(echo "$P_CRON" | awk '{print $2}')
                    
                    # 格式化：补齐前导零 (8:5 -> 08:05)
                    P_MIN_FMT=$(printf "%02d" "$P_MIN_RAW")
                    P_HOUR_FMT=$(printf "%02d" "$P_HOUR_RAW")
                    
                    PULSE_STAT="${green}运行中 ✅ (每天 ${P_HOUR_FMT}:${P_MIN_FMT} 播报)${plain}"
                else
                    PULSE_STAT="${yellow}未部署 ⚠️${plain}"
                fi

                # 秒级监控状态
                W_CRON=$(crontab -l 2>/dev/null | grep "velkeep_watchdog.sh")
                if [ -n "$W_CRON" ]; then
                    WATCHDOG_STAT="${green}运行中 ✅${plain}"
                else
                    WATCHDOG_STAT="${yellow}未部署 ⚠️${plain}"
                fi

                if [ -f "/usr/local/bin/tg_boot_alert.sh" ]; then BOOT_STAT="${green}已部署 ✅${plain}"; else BOOT_STAT="${yellow}未部署 ⚠️${plain}"; fi
                echo -e "  TG凭证: $TG_CRED_STAT | SSH登录报警: $ALERT_STAT | 开机通知: $BOOT_STAT"
                echo -e "  每日日报: $PULSE_STAT | 掉线监控: $WATCHDOG_STAT"
                echo -e "  ${green}1.${plain} 🚀 部署/重置 [SSH 登录+开机] 报警\n  ${cyan}2.${plain} 📊 部署/重置 [每日存活日报]\n  ${yellow}3.${plain} ⚡ 部署/重置 [核心秒级监控]"
                echo -e "  ${red}4.${plain} 🗑️ 卸载 SSH、开机、日报及监控防护\n  ${purple}5.${plain} ⚙️ 全局 TG 机器人凭证管理\n      ${yellow}└─ 改/删全局 TG 凭证${plain}\n  ${green}6.${plain} ✉️ 手动测试发送 (验证凭证与通道)"
                echo -e "  ${cyan}0.${plain} 🔙 返回\n${cyan}----------------------------------------------------------------------${plain}"
                read -p "👉 选 [0-6]: " tg_main_choice

                case "$tg_main_choice" in
                    1)
                        # 装依赖
                        require_deps curl jq

                        if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${yellow}⚠️ 没测到系统全局公共池有 TG 凭证！${plain}"
                            read -p "👉 输入你的 TG Bot Token: " tg_token
                            read -p "👉 输入你的 TG Chat ID: " tg_chatid
                            
                            if [[ -z "$tg_token" || -z "$tg_chatid" ]]; then
                                echo -e "${red}❌ 输入为空，已取消部署。${plain}"
                                read -p "👉 回车继续..."; continue
                            fi

                            if ! valid_tg_token "$tg_token" || ! valid_tg_chatid "$tg_chatid"; then
                                tg_format_hint; read -p "👉 回车继续..."; continue
                            fi
                            echo -e "\n${cyan}向 Telegram 验证凭证连通性...${plain}"
                            tg_check=$(curl -s4m5 "https://api.telegram.org/bot${tg_token}/getMe" || echo "failed")
                            if ! echo "$tg_check" | grep -q '"ok":true'; then
                                echo -e "${red}❌ 验证失败：Token 错或连不上 TG API。未写入！${plain}"
                                read -p "👉 回车继续..."; continue
                            fi
                            
                            echo -e "${green}✅ 验证通过！Telegram已确认身份。${plain}"
                            write_tg_conf "$tg_token" "$tg_chatid" "$TG_CONF"
                            # 必须加锁，防报警模块重复初始化
                            chmod 600 "$TG_CONF"
                            GLOBAL_TG_TOKEN="$tg_token"
                            GLOBAL_TG_CHATID="$tg_chatid"
                        else
                            echo -e "\n${green}✅ 已有全局 TG 凭证，直接复用！${plain}"
                        fi

                        echo -e "${cyan}写入 SSH 登录/开机报警...${plain}"
                        
                        cat << 'EOF2' > /usr/local/bin/ssh_tg_alert.sh
#!/bin/bash
# 只在 SSH 登录时运行；普通用户读不了 600 配置就静默退出，不报错
[ -n "$SSH_CLIENT" ] || exit 0
[ -r /etc/velkeep_tg.conf ] || exit 0
source /etc/velkeep_tg.conf
if [ -z "$TG_ALERT_TRIGGERED" ]; then
    export TG_ALERT_TRIGGERED=1
    USER_IP=$(echo $SSH_CLIENT | awk '{print $1}')
    if [ -n "$USER_IP" ]; then
        GEO_INFO=$(curl -s4m3 "http://ip-api.com/line/$USER_IP?lang=zh-CN&fields=country,city,isp" | tr '\n' ' ' | sed 's/ $//')
        [ -z "$GEO_INFO" ] && GEO_INFO="未知归属地或查询超时"
        MSG="🚨 <b>[SSH 登录警告]</b>
Sir，你的服务器 <code>$(hostname)</code> 刚刚被登录了！
👉 <b>来源 IP:</b> <code>$USER_IP</code>
🌍 <b>IP 溯源:</b> $GEO_INFO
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
                        chmod +x /usr/local/bin/ssh_tg_alert.sh
                        sed -i '/ssh_tg_alert.sh/d' /etc/profile /etc/bash.bashrc
                        mkdir -p /etc/profile.d
                        cat << 'EOF_HOOK' > /etc/profile.d/velkeep-ssh-alert.sh
# 子进程运行，不污染登录 shell 的变量和时区
if [ -n "$SSH_CLIENT" ] && [ -z "$TG_ALERT_TRIGGERED" ]; then
    export TG_ALERT_TRIGGERED=1
    env -u TG_ALERT_TRIGGERED /usr/local/bin/ssh_tg_alert.sh >/dev/null 2>&1 &
fi
EOF_HOOK
                        
                        cat << 'EOF2' > /usr/local/bin/tg_boot_alert.sh
#!/bin/bash
source /etc/velkeep_tg.conf
export TZ="Asia/Taipei"
sleep 30
if systemctl is-active --quiet sing-box 2>/dev/null || pgrep -x "sing-box" >/dev/null 2>&1; then SB_STAT="运行中 ✅"; else SB_STAT="未运行/未安装 ⚠️"; fi
if systemctl is-active --quiet xray 2>/dev/null || pgrep -x "xray" >/dev/null 2>&1 || pgrep -x "aegis-xray" >/dev/null 2>&1 || pgrep -f "[/ ]xray( |$)|aegis-xray|xray-linux" >/dev/null 2>&1; then XR_STAT="运行中 ✅"; else XR_STAT="未运行/未安装 ⚠️"; fi
ARGO_STAT="未运行/无自启 ⚠️"
if systemctl is-active --quiet cloudflared 2>/dev/null || systemctl is-active --quiet velkeep-argo 2>/dev/null || systemctl is-active --quiet argo 2>/dev/null; then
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
if pgrep -x "mihomo" >/dev/null 2>&1 || pgrep -f "clash-meta" >/dev/null 2>&1; then MH_STAT="运行中 ✅"; elif command -v mihomo >/dev/null 2>&1 || [ -f /usr/local/bin/mihomo ] || [ -f /usr/local/bin/clash-meta ]; then MH_STAT="未运行 ⚠️"; else MH_STAT="未安装 ⚠️"; fi
if systemctl is-active --quiet warp-go 2>/dev/null || systemctl is-active --quiet wg-quick@wgcf 2>/dev/null || systemctl is-active --quiet warp-svc 2>/dev/null || ip link show wg0 >/dev/null 2>&1 || ip link show warp >/dev/null 2>&1 || { systemctl is-active --quiet vx-core.service 2>/dev/null && grep -q '"warp-ep"' /etc/vx_vne/config.json 2>/dev/null; }; then WARP_STAT="已就绪 ✅"; else WARP_STAT="没开/未安装 ⚠️"; fi
MSG="🟢 <b>[Velkeep 系统恢复通知]</b>
Sir，你的服务器 <code>$(hostname)</code> 已重启并连网！
📊 <b>【核心检测报告】</b>
🚀 Sing-box : $SB_STAT
🛸 Xray     : $XR_STAT
⚔️ Mihomo   : $MH_STAT
🚇 Argo 隧道: $ARGO_STAT
🛡️ WARP 出站: $WARP_STAT
⏰ 台北时间: $(date +'%Y-%m-%d %H:%M:%S')"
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
                        echo -e "\n${green}✅ TG 报警防护部署成功${plain}"
                        read -p "👉 回车继续..."
                        ;;

                    2)
                        if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${red}❌ 拦：先用 [选项 5] 或 [选项 1] 配 TG 凭证！${plain}"
                            read -p "👉 回车继续..."; continue
                        fi
                        
                        echo -e "\n${yellow}💡 按台北时间，24 小时制输入。${plain}"
                        _pulse_line=$(crontab -l 2>/dev/null | grep 'velkeep_pulse_alert' | head -n 1)
                        DEF_H=$(echo "$_pulse_line" | awk '{print $2}'); DEF_M=$(echo "$_pulse_line" | awk '{print $1}')
                        [[ "$DEF_H" =~ ^[0-9]+$ ]] || DEF_H=8; [[ "$DEF_M" =~ ^[0-9]+$ ]] || DEF_M=15
                        read -p "👉 日报小时 (0-23) [回车默认 $DEF_H]: " p_hour
                        p_hour=${p_hour:-$DEF_H}
                        read -p "👉 日报分钟 (0-59) [回车默认 $DEF_M]: " p_min
                        p_min=${p_min:-$DEF_M}
                        
                        if ! [[ "$p_hour" =~ ^[0-9]+$ && "$p_min" =~ ^[0-9]+$ ]] || [ "$p_hour" -lt 0 ] || [ "$p_hour" -gt 23 ] || [ "$p_min" -lt 0 ] || [ "$p_min" -gt 59 ]; then
                            echo -e "${red}❌ 格式不对！输入正确时间范围。${plain}"
                            read -p "👉 回车继续..."; continue
                        fi
                        
                        echo -e "${cyan}生成日报脚本...${plain}"
                        cat << 'EOF_P' > /usr/local/bin/velkeep_pulse_alert.sh
#!/bin/bash
source /etc/velkeep_tg.conf

# 1：补 PATH（Cron 用）
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# 2：核心检测函数
core_radar() {
    local core_name=$1
    
    # 一层：进程在跑即算
    if pgrep -x "$core_name" >/dev/null 2>&1 || ps -ef | grep -v grep | grep -wq "$core_name" || systemctl is-active --quiet "$core_name" 2>/dev/null; then
        echo "🟢 正常"
        return
    fi

    # 二层：查安装路径
    # 路径1：PATH 查
    if command -v "$core_name" >/dev/null 2>&1 || which "$core_name" >/dev/null 2>&1; then
        echo "🔴 掉线"
        return
    fi
    
  # 路径2：常见脚本路径
    local check_paths=(
        "/etc/s-box/${core_name}"
        "/usr/local/x-ui/bin/${core_name}"
        "/usr/local/x-ui/bin/${core_name}-linux-amd64"
        "/etc/x-ui/bin/${core_name}"
        "/opt/${core_name}/${core_name}"
        "/root/${core_name}"
    )
    for path in "${check_paths[@]}"; do
        if [ -f "$path" ]; then
            echo "🔴 掉线"
            return
        fi
    done

    # 路径3：systemd 注册表
    if systemctl list-unit-files 2>/dev/null | grep -iq "${core_name}"; then
        echo "🔴 掉线"
        return
    fi

    # 三层都没 = 没装
    echo "⚪ 未安装"
}

# 返回状态
SB_LIVE=$(core_radar "sing-box")
XR_LIVE=$(core_radar "xray")
MH_LIVE=$(core_radar "mihomo")
[ "$MH_LIVE" == "⚪ 未安装" ] && MH_LIVE=$(core_radar "clash-meta")

IP_ADDR=$(curl -s4m3 api.ipify.org || curl -s4m3 icanhazip.com || echo "未知")
UP_TIME=$(uptime -p | sed 's/up //')
LOAD_AVG=$(cat /proc/loadavg | awk '{print $1" "$2" "$3}')
MEM_TOTAL=$(free -h | awk '/Mem:/ {print $2}' | sed 's/i//g')
MEM_USED=$(free -h | awk '/Mem:/ {print $3}' | sed 's/i//g')
MEM_PCT=$(free -m | awk '/Mem:/ {printf "%.0f", $3/$2*100}')
DISK_TOTAL=$(df -h / | awk '/\// {print $2}' | sed 's/i//g')
DISK_USED=$(df -h / | awk '/\// {print $3}' | sed 's/i//g')
DISK_PCT=$(df -h / | awk '/\// {print $5}')

MSG="📊 <b>[Velkeep 每日存活日报]</b>
--------------------------------------
🖥️ <b>主机:</b> <code>$(hostname)</code>
🌍 <b>IP:</b> <code>${IP_ADDR}</code>
⏱️ <b>存活:</b> ${UP_TIME}

🔥 <b>[系统硬件开销]</b>
⚙️ <b>负载:</b> <code>${LOAD_AVG}</code> (排队指数)
📦 <b>内存:</b> <code>${MEM_USED} / ${MEM_TOTAL} (已用 ${MEM_PCT}%)</code>
💽 <b>磁盘:</b> <code>${DISK_USED} / ${DISK_TOTAL} (已用 ${DISK_PCT})</code>

🛡️ <b>[节点核心存活状态]</b>
🚀 Sing-box : ${SB_LIVE}
🛸 Xray     : ${XR_LIVE}
⚔️ Mihomo   : ${MH_LIVE}
--------------------------------------
<i>(此消息为每日例行存活打卡)</i>"
MAIN_IF=$(ip -4 route ls | grep default | grep -v tun | grep -v warp | grep -v wg | awk '{print $5}' | head -n 1)
if [ -n "$MAIN_IF" ]; then
    curl --interface "$MAIN_IF" -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" > /dev/null 2>&1
else
    curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" > /dev/null 2>&1
fi
EOF_P
                        chmod +x /usr/local/bin/velkeep_pulse_alert.sh
                        crontab -l 2>/dev/null | grep -v "velkeep_pulse_alert.sh" | crontab -
                        (crontab -l 2>/dev/null; echo "$p_min $p_hour * * * /usr/local/bin/velkeep_pulse_alert.sh") | crontab -
                        # 分钟补零
                        formatted_min=$(printf "%02d" $p_min)
                        echo -e "\n${green}✅ 部署成功每天台北时间 ${p_hour}:${formatted_min} 发存活日报。${plain}"
                        read -p "👉 回车继续..."
                        ;;

                    3)
                        if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${red}❌ 拦：先配置 TG 机器人凭证！${plain}"
                            read -p "👉 回车继续..."; continue
                        fi
                        
                        echo -e "\n${cyan}向系统写入多核秒级监控探针...${plain}"
                        # 扫描核心进程
                        cat << 'EOF_WATCH' > /usr/local/bin/velkeep_watchdog.sh
#!/bin/bash
source /etc/velkeep_tg.conf
declare -a CORE_TARGETS=("sing-box" "xray" "cloudflared" "velkeep-argo" "mihomo" "clash-meta")

for PROC in "${CORE_TARGETS[@]}"; do
    # 命令存在才监控
    if command -v "$PROC" >/dev/null 2>&1 || [ -f "/usr/local/bin/$PROC" ] || [ -f "/usr/bin/$PROC" ]; then
        FLAG_FILE="/tmp/${PROC}_dead.flag"
        if ! pgrep -x "$PROC" > /dev/null; then
            if [ ! -f "$FLAG_FILE" ]; then
                MSG="🚨 <b>[核心掉线警告]</b>
--------------------------------------
🖥️ <b>主机:</b> <code>$(hostname)</code>
⚠️ <b>状态:</b> <code>${PROC}</code> 核心已掉线！
⏰ <b>时间:</b> $(date +'%Y-%m-%d %H:%M:%S')
--------------------------------------
<i>Sir，节点核心掉线，请尽快上线处理！</i>"
                curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" > /dev/null 2>&1
                touch "$FLAG_FILE"
            fi
        else
            if [ -f "$FLAG_FILE" ]; then
                MSG="🟢 <b>[核心恢复]</b>
--------------------------------------
🖥️ <b>主机:</b> <code>$(hostname)</code>
✅ <b>状态:</b> <code>${PROC}</code> 核心已恢复！
⏰ <b>时间:</b> $(date +'%Y-%m-%d %H:%M:%S')
--------------------------------------
<i>(检测：系统已恢复正常运作)</i>"
                curl -s -m 5 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" > /dev/null 2>&1
                rm -f "$FLAG_FILE"
            fi
        fi
    fi
done
EOF_WATCH
                        chmod +x /usr/local/bin/velkeep_watchdog.sh
                        crontab -l 2>/dev/null | grep -v "velkeep_watchdog.sh" | crontab -
                        (crontab -l 2>/dev/null; echo "* * * * * /usr/local/bin/velkeep_watchdog.sh") | crontab -
                        echo -e "\n${green}✅ 部署成功监控已覆盖本机所有核心！${plain}"
                        read -p "👉 回车继续..."
                        ;;

                    4)
                        if [ ! -f "/usr/local/bin/ssh_tg_alert.sh" ] && ! crontab -l 2>/dev/null | grep -qE "velkeep_pulse_alert.sh|velkeep_watchdog.sh"; then
                            echo -e "\n${yellow}⚠️ 当前未部署任何防护，不用卸载。${plain}"
                        else
                            echo -e "\n${yellow}进行清除...${plain}"
                            rm -f /usr/local/bin/ssh_tg_alert.sh /usr/local/bin/tg_boot_alert.sh /etc/systemd/system/tg_boot_alert.service /usr/local/bin/velkeep_pulse_alert.sh /usr/local/bin/velkeep_watchdog.sh /tmp/*_dead.flag
                            sed -i '/ssh_tg_alert.sh/d' /etc/profile /etc/bash.bashrc
                            systemctl disable --now tg_boot_alert.service >/dev/null 2>&1
                            systemctl daemon-reload
                            
                            echo -e "${yellow}扫描定时任务旧版残余...${plain}"
                            if crontab -l 2>/dev/null | grep -qE "api.telegram.org|velkeep_pulse_alert.sh|velkeep_watchdog.sh"; then
                                crontab -l 2>/dev/null | grep -vE "api.telegram.org|velkeep_pulse_alert.sh|velkeep_watchdog.sh" | crontab -
                                echo -e "${green}✅ 报警/日报/秒级监控已清理！${plain}"
                            fi
                            echo -e "${green}✅ 本地报警已卸载 (全局凭证保留)${plain}"
                        fi
                        read -p "👉 回车继续..."
                        ;;

                    5)
                        echo -e "\n${cyan}=== ⚙️ 全局 TG 机器人凭证管理 ===${plain}"
                        if [[ -n "$GLOBAL_TG_TOKEN" ]]; then
                            echo -e "全局 TG 凭证: ${green}已配置 ✅${plain} (全脚本通用，不显示内容)"
                        else
                            echo -e "${yellow}⚠️ 当前全局池为空。${plain}"
                        fi
                        echo -e "\n选：\n  ${green}1.${plain} 重新输入并覆盖配置\n  ${red}2.${plain} 删全局凭证 (同时卸载所有报警)\n  ${yellow}0.${plain} 取消并返回"
                        read -p "👉 选 [0-2]: " cred_choice
                        case "$cred_choice" in
                            1)
                                read -p "🔑 输入新的 TG Bot Token: " new_token
                                read -p "💬 输入新的 TG Chat ID: " new_chatid
                                if valid_tg_token "$new_token" && valid_tg_chatid "$new_chatid"; then
                                    write_tg_conf "$new_token" "$new_chatid" /etc/velkeep_tg.conf
                                    chmod 600 /etc/velkeep_tg.conf  # 👈 补上这一行：强锁！
                                    source "$TG_CONF"
                                    echo -e "${green}✅ 全局凭证已覆写！${plain}"
                                else
                                    tg_format_hint
                                fi
                                ;;
                            2)
                                rm -f /etc/velkeep_tg.conf
                                unset GLOBAL_TG_TOKEN
                                unset GLOBAL_TG_CHATID
                                echo -e "${green}🗑️ 全局 TG 配置已被蒸发！${plain}"
                                
                                if [ -f "/usr/local/bin/ssh_tg_alert.sh" ] || crontab -l 2>/dev/null | grep -qE "velkeep_pulse_alert.sh|velkeep_watchdog.sh"; then
                                    rm -f /usr/local/bin/ssh_tg_alert.sh /usr/local/bin/tg_boot_alert.sh /etc/systemd/system/tg_boot_alert.service /usr/local/bin/velkeep_pulse_alert.sh /usr/local/bin/velkeep_watchdog.sh /tmp/*_dead.flag
                                    sed -i '/ssh_tg_alert.sh/d' /etc/profile /etc/bash.bashrc
                                    systemctl disable --now tg_boot_alert.service >/dev/null 2>&1
                                    if crontab -l 2>/dev/null | grep -qE "api.telegram.org|velkeep_pulse_alert.sh|velkeep_watchdog.sh"; then
                                        crontab -l 2>/dev/null | grep -vE "api.telegram.org|velkeep_pulse_alert.sh|velkeep_watchdog.sh" | crontab -
                                    fi
                                    echo -e "${yellow}⚠️ 已卸载所有本地报警！${plain}"
                                fi
                                systemctl daemon-reload
                                ;;
                        esac
                        read -p "👉 回车继续..."
                        ;;
                    6)
                        if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${yellow}⚠️ 还没配 TG 凭证，先选 5 配置，配好再测。${plain}"
                        else
                            TEST_MSG="✉️ <b>[Velkeep 手动测试]</b>
主机: <code>$(hostname)</code>
台北时间: $(TZ="Asia/Taipei" date +'%Y-%m-%d %H:%M:%S')
SSH登录报警: $([ -f /usr/local/bin/ssh_tg_alert.sh ] && echo 已部署 || echo 未部署)
开机通知: $([ -f /usr/local/bin/tg_boot_alert.sh ] && echo 已部署 || echo 未部署)
每日日报: $(crontab -l 2>/dev/null | grep -q velkeep_pulse_alert.sh && echo 已部署 || echo 未部署)
掉线监控: $(crontab -l 2>/dev/null | grep -q velkeep_watchdog.sh && echo 已部署 || echo 未部署)"
                            echo -e "\n${cyan}发送测试消息...${plain}"
                            TEST_RESP=$(curl -s -m 10 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" --data-urlencode chat_id="${GLOBAL_TG_CHATID}" --data-urlencode text="$TEST_MSG" -d parse_mode="HTML" 2>/dev/null)
                            TEST_RC=$?
                            if [ "$TEST_RC" -ne 0 ]; then
                                echo -e "${red}❌ 发送失败：连不上 TG API (curl 返回码 $TEST_RC)，查网络。${plain}"
                            elif echo "$TEST_RESP" | grep -q '"ok":true'; then
                                echo -e "${green}✅ 发送成功，去 TG 看测试消息。${plain}"
                            else
                                echo -e "${red}❌ TG 拒绝：$(echo "$TEST_RESP" | grep -o '"description":"[^"]*"' | cut -d'"' -f4)${plain}"
                            fi
                        fi
                        read -p "👉 回车继续..."
                        ;;
                    0) break ;;
                    *) echo -e "\n${red}❌ 无效选择！${plain}"; sleep 1 ;;
                esac
            done
            ;;
   15)
        DEFAULT_IF=$(ip -4 route ls | grep default | grep -vE 'tun|warp|wg|tailscale' | awk '{print $5}' | head -n 1)
        [ -z "$DEFAULT_IF" ] && DEFAULT_IF=$(ip route get 8.8.8.8 | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -n 1)
        
        # 🚀 核心升级：架构预警
        virt_type=$(systemd-detect-virt 2>/dev/null || echo "unknown")
        if [[ "$virt_type" == "lxc" || "$virt_type" == "openvz" ]]; then
            echo -e "\n${yellow}⚠️ 架构预警：测到为 $virt_type 容器环境！${plain}\n精简容器可能跑不了 vnstat，报错请找主机商。${plain}"
            sleep 2
        fi

        # 用 vnstat+jq，不用 bc
        require_deps vnstat jq
        # 月账单留近 12 个月
        if [ -f /etc/vnstat.conf ]; then
            if grep -qE '^;?MonthlyMonths' /etc/vnstat.conf; then
                sed -i -E 's/^;?MonthlyMonths.*/MonthlyMonths 12/' /etc/vnstat.conf
            else
                echo 'MonthlyMonths 12' >> /etc/vnstat.conf
            fi
        fi
        TG_CONF="/etc/velkeep_tg.conf"

        while true; do
            # 防护状态
            if [ -f "/usr/local/bin/velkeep_traffic_alert.sh" ]; then
                LIMIT_VAL=$(grep "^LIMIT_GB=" /usr/local/bin/velkeep_traffic_alert.sh | cut -d '=' -f2 | tr -d '"')
                MODE_STR=$(grep "^MODE_NAME=" /usr/local/bin/velkeep_traffic_alert.sh | cut -d '=' -f2 | tr -d '"')
                GUARD_STAT="${green}运行中✅ (上限:${LIMIT_VAL}G | 模式:${MODE_STR})${plain}"
            else
                GUARD_STAT="${yellow}未部署⚠️${plain}"
            fi

            if [ -f "$TG_CONF" ] && grep -q "GLOBAL_TG_TOKEN" "$TG_CONF"; then TG_STAT="${green}已绑定✅${plain}"; else TG_STAT="${yellow}未绑定⚠️${plain}"; fi

            clear
            echo -e "${cyan}=======================================================${plain}\n      📈 流量统计\n      当前监听主网卡: ${yellow}$DEFAULT_IF${plain}"
            echo -e "${cyan}=======================================================${plain}\n  ${green}1.${plain} 📊 看板 (本次流量 & 本月账单)\n  ${red}2.${plain} 🚨 部署防护 [防护: $GUARD_STAT | TG: $TG_STAT]"
            echo -e "  ${purple}3.${plain} 📈 实时网速 (TUI)\n  ${yellow}0.${plain} 🔙 返回\n-------------------------------------------------------"
            read -p "👉 选 [0-3]: " traffic_choice

            case $traffic_choice in
                1)
                    echo -e "\n${blue}=== 📊 本次开机以来流量 ===${plain}"
                    awk '
                    BEGIN {
                        printf "%-12s | %-12s | %-12s | %-12s\n", "🌐 网卡接口", "⬇️ 下载量", "⬆️ 上传量", "🔄 流量总计"
                        printf "-------------------------------------------------------------\n"
                    }
                    NR > 2 {
                        rx = $2; tx = $10; total = rx + tx;
                        if (rx > 1073741824) {rx_str = sprintf("%.2f GB", rx/1073741824)} else if (rx > 1048576) {rx_str = sprintf("%.2f MB", rx/1048576)} else {rx_str = sprintf("%.2f KB", rx/1024)}
                        if (tx > 1073741824) {tx_str = sprintf("%.2f GB", tx/1073741824)} else if (tx > 1048576) {tx_str = sprintf("%.2f MB", tx/1048576)} else {tx_str = sprintf("%.2f KB", tx/1024)}
                        if (total > 1073741824) {total_str = sprintf("%.2f GB", total/1073741824)} else if (total > 1048576) {total_str = sprintf("%.2f MB", total/1048576)} else {total_str = sprintf("%.2f KB", total/1024)}
                        if ($1 != "lo:") {
                            printf "%-14s | %-14s | %-14s | %-14s\n", $1, rx_str, tx_str, total_str
                        }
                    }
                    ' /proc/net/dev

                    echo -e "\n${blue}=== 🗓️ 月度账单 (重启不丢) ===${plain}"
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
                            echo -e "${yellow}⚠️ 数据库刚建，采集中，稍候再看！${plain}"
                        else
                            echo -e "${green}✅ 流量统计已开，接管 [$DEFAULT_IF] 网卡。${plain}\n${cyan}$VNSTAT_OUT${plain}"
                        fi
                    else
                        echo -e "${cyan}$VNSTAT_OUT${plain}"
                    fi
                    echo -e "\n${yellow}💡 与主机商账单有微小偏差是统计时间差，正常。${plain}"
                    read -p "👉 回车继续..."
                    ;;
                    
               2)
                    if ! command -v vnstat >/dev/null 2>&1; then
                        echo -e "\n${red}❌ 先执行选项 [1] 激活流量库！${plain}"
                        read -p "👉 回车继续..."; continue
                    fi

                    if [ -f "/usr/local/bin/velkeep_traffic_alert.sh" ]; then
                        echo -e "\n${green}✅ 已部署流量防护！${plain}"
                        read -p "👉 选 (r:重新配置 / d:卸载 / n:返回): " guard_choice
                        if [[ "${guard_choice,,}" == "d" ]]; then
                            rm -f /usr/local/bin/velkeep_traffic_alert.sh
                            crontab -l 2>/dev/null | grep -v "velkeep_traffic_alert.sh" | crontab -
                            echo -e "${green}✅ 流量防护已卸载！${plain}"
                            read -p "👉 回车继续..."; continue
                        elif [[ "${guard_choice,,}" != "r" ]]; then continue; fi
                    fi

                    echo -e "\n${blue}--- 🚨 部署流量防护/TG 预警 ---${plain}\n  ${cyan}1.${plain} 【单向出站计费】 (仅算上传，如 GCP、AWS、Azure)\n  ${cyan}2.${plain} 【双向总计】 (上下行全算，如 RN)"
                    read -p "👉 选计费模式 [1-2, 回车取消]: " mode_choice
                    
                    if [ "$mode_choice" == "1" ]; then MODE_NAME="出站上传(TX)"; echo -e "✅ 已选择: ${green}单向出站模式${plain}"
                    elif [ "$mode_choice" == "2" ]; then MODE_NAME="双向总计(Total)"; echo -e "✅ 已选择: ${green}双向总计模式${plain}"
                    else echo -e "${yellow}已取消。${plain}"; sleep 1; continue; fi

                    echo -e "\n⚠️  ${yellow}建议留 5% 额度作缓冲（如 1000G 填 950）！${plain}"
                    DEF_LIMIT=$(grep -oE '^LIMIT_GB="?[0-9]+' /usr/local/bin/velkeep_traffic_alert.sh 2>/dev/null | grep -oE '[0-9]+$')
                    if [ -n "$DEF_LIMIT" ]; then
                        read -p "👉 每月流量上限 GB [回车沿用 $DEF_LIMIT]: " limit_gb; limit_gb=${limit_gb:-$DEF_LIMIT}
                    else
                        read -p "👉 每月流量上限 GB [回车取消]: " limit_gb
                    fi
                    if [[ ! "$limit_gb" =~ ^[0-9]+$ ]]; then echo -e "${red}❌ 格式不对，已取消。${plain}"; sleep 1; continue; fi
                    
                    if [ -f "$TG_CONF" ]; then
                        source "$TG_CONF"
                        if [ -n "$GLOBAL_TG_TOKEN" ] && [ -n "$GLOBAL_TG_CHATID" ]; then
                            echo -e "\n${green}✅ 复用全局 TG 配置${plain}"
                            tg_token="$GLOBAL_TG_TOKEN"; tg_chatid="$GLOBAL_TG_CHATID"
                        fi
                    fi

                    if [ -z "$tg_token" ] || [ -z "$tg_chatid" ]; then
                        read -p "👉 输入 TG Bot Token [回车取消]: " tg_token
                        [ -z "$tg_token" ] && continue
                        read -p "👉 输入 TG Chat ID [回车取消]: " tg_chatid
                        [ -z "$tg_chatid" ] && continue
                        
                        if ! valid_tg_token "$tg_token" || ! valid_tg_chatid "$tg_chatid"; then
                            tg_format_hint; read -p "回车继续..."; continue
                        fi
                        echo -e "\n${cyan}验证凭证连通性...${plain}"
                        if ! curl -s4m5 "https://api.telegram.org/bot${tg_token}/getMe" | grep -q '"ok":true'; then
                            echo -e "${red}❌ 验证失败，未写入！${plain}"; read -p "回车继续..."; continue
                        fi
                        write_tg_conf "$tg_token" "$tg_chatid" "$TG_CONF"
                        # 必须加锁，防报警模块重复初始化
                        chmod 600 "$TG_CONF"
                    fi

                    echo -e "\n${cyan}生成监控...${plain}"
                    
                    cat << EOF_ALERT > /usr/local/bin/velkeep_traffic_alert.sh
#!/bin/bash
source /etc/velkeep_tg.conf
IFACE="$DEFAULT_IF"
LIMIT_GB="$limit_gb"
MODE_NAME="$MODE_NAME"

# 纯 awk 计算，防科学计数法
USAGE_GB=\$(vnstat -i "\$IFACE" --oneline b 2>/dev/null | awk -F';' -v mode="\$MODE_NAME" 'BEGIN{CONVFMT="%f"; OFMT="%f"} {
    if (\$1 == "1") { bytes = (mode == "出站上传(TX)") ? \$10 : \$11 }
    else if (\$1 == "2") { bytes = (mode == "出站上传(TX)") ? \$11 : \$12 }
    else { bytes = 0 }
    printf "%.2f", bytes / 1073741824
}')

[ -z "\$USAGE_GB" ] && exit 0

# awk 浮点比较
TRIGGER_100=\$(awk -v u="\$USAGE_GB" -v l="\$LIMIT_GB" 'BEGIN{print (u >= l) ? 1 : 0}')
TRIGGER_80=\$(awk -v u="\$USAGE_GB" -v l="\$LIMIT_GB" 'BEGIN{print (u >= l * 0.8) ? 1 : 0}')

CURRENT_MONTH=\$(date +%Y-%m)
LOCK_80="/tmp/velkeep_warn_80_\${CURRENT_MONTH}.lock"
LOCK_100="/tmp/velkeep_warn_100_\${CURRENT_MONTH}.lock"

if [ "\$TRIGGER_100" -eq 1 ]; then
    if [ ! -f "\$LOCK_100" ]; then
        MSG="🚨 <b>[Velkeep 流量超限]</b>
Sir，你的机器 <code>\$(hostname)</code> 本月【\$MODE_NAME】已涨至 <b>\${USAGE_GB} GB</b>！
已超上限 \${LIMIT_GB} GB，尽快处理防超额！"
        curl -s -m 5 -X POST "https://api.telegram.org/bot\$GLOBAL_TG_TOKEN/sendMessage" -d "chat_id=\$GLOBAL_TG_CHATID" -d "parse_mode=HTML" --data-urlencode "text=\$MSG" >/dev/null 2>&1
        touch "\$LOCK_100"
    fi
elif [ "\$TRIGGER_80" -eq 1 ]; then
    if [ ! -f "\$LOCK_80" ]; then
        LIMIT_80=\$(awk -v l="\$LIMIT_GB" 'BEGIN{print l * 0.8}')
        MSG="⚠️ <b>[Velkeep 流量超标预警]</b>
Sir注意！你的机器 <code>\$(hostname)</code> 本月【\$MODE_NAME】已达 <b>\${USAGE_GB} GB</b>！
已到 80% 预警线 (\${LIMIT_80} GB)，注意用量！"
        curl -s -m 5 -X POST "https://api.telegram.org/bot\$GLOBAL_TG_TOKEN/sendMessage" -d "chat_id=\$GLOBAL_TG_CHATID" -d "parse_mode=HTML" --data-urlencode "text=\$MSG" >/dev/null 2>&1
        touch "\$LOCK_80"
    fi
fi
EOF_ALERT
                    chmod +x /usr/local/bin/velkeep_traffic_alert.sh
                    crontab -l 2>/dev/null | grep -v "velkeep_traffic_alert.sh" | crontab -
                    (crontab -l 2>/dev/null; echo "0 * * * * /usr/local/bin/velkeep_traffic_alert.sh") | crontab -
                    
                    # 🚀 发测试消息
                    USAGE_GB=$(vnstat -i "$DEFAULT_IF" --oneline b 2>/dev/null | awk -F';' -v mode="$MODE_NAME" '{if($1=="1"){b=(mode=="出站上传(TX)")?$10:$11}else{b=(mode=="出站上传(TX)")?$11:$12}; printf "%.2f", b/1073741824}')
                    WARN_GB=$(awk -v l="$limit_gb" 'BEGIN{print l * 0.8}')
                    TEST_MSG="🟢 <b>[Velkeep 流量统计]</b> 部署测试！
服务器 <code>$(hostname)</code> 流量防护已开启！
👉 <b>监控网卡:</b> $DEFAULT_IF
👉 <b>监控模式:</b> $MODE_NAME
📊 <b>当前已用:</b> ${USAGE_GB} GB
⚠️ <b>预警线:</b> ${WARN_GB} GB (达到自动报警)
🛑 <b>上限:</b> ${limit_gb} GB (达到发信)"
                    curl -s -m 5 -X POST "https://api.telegram.org/bot$tg_token/sendMessage" -d "chat_id=$tg_chatid" -d "parse_mode=HTML" --data-urlencode "text=$TEST_MSG" >/dev/null 2>&1
                    
                    echo -e "\n${green}✅ [$MODE_NAME] 防护已部署！${plain}\n${purple}🔔 已发 TG 测试消息，去看！${plain}"
                    read -p "👉 回车继续..."
                    ;;
                    
                3)
                    clear
                    echo -e "${cyan}=======================================================${plain}\n     📈 Velkeep 视窗 - 无闪烁实时网络监控仪\n     💡 ${yellow}按任意键退出${plain}\n${cyan}=======================================================${plain}\n\n\n"
                    
                    while true; do
                        if [ ! -d "/sys/class/net/$DEFAULT_IF/statistics" ]; then
                            echo -e "\n${red}❌ 无法定位网卡 [$DEFAULT_IF]。${plain}"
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
                        
                        # ANSI 原地刷新防闪屏
                        printf "\033[4A"
                        printf "⬇️  下载: \033[1;32m%7s\033[0m KB/s | \033[1;36m%-35s\033[0m\n" "$RX_KB" "$RX_BAR"
                        printf "⬆️  上传: \033[1;31m%7s\033[0m KB/s | \033[1;33m%-35s\033[0m\n" "$TX_KB" "$TX_BAR"
                        echo -e "\n👉 \033[1;33m实时监控中... (按任意键退出)\033[0m\033[K"
                    done
                    echo -e "\n${green}✅ 已退出监控。${plain}"
                    sleep 0.5
                    ;;
                0) break ;;
                *) echo -e "\n${red}❌ 无效选择。${plain}"; sleep 1 ;;
            esac
        done
        ;;
        
   16)
        echo -e "\n${blue}--- 💽 自定义虚拟内存 (Swap) 管理 ---${plain}"
        check_virt_safe "Swap 虚拟内存硬盘挂载" || { read -p "👉 回车继续..."; continue; }

        current_swap=$(free -m | awk '/Swap/ {print $2}')
        if [ "$current_swap" -gt "0" ]; then
            echo -e "${green}✅ 测到当前已开 ${current_swap} MB 虚拟内存。${plain}"
            read -p "👉 是否需要【关闭并卸载】虚拟内存？(y/n): " del_swap
            if [[ "${del_swap,,}" == "y" ]]; then
                echo -e "${yellow}只关闭 /swapfile 这一个文件，不动 zram 和分区 swap...${plain}"
                swapoff /swapfile 2>/dev/null
                rm -f /swapfile
                sed -i '\|^/swapfile[[:space:]]|d' /etc/fstab
                echo -e "${green}✅ 虚拟内存已清空卸载！${plain}"
            fi
        else
            echo -e "${yellow}⚠️ 没开 Swap，小内存机器容易爆内存宕机！${plain}"
            read -p "👉 是否创建虚拟内存文件？(y/n): " add_swap
            if [[ "${add_swap,,}" == "y" ]]; then
                read -p "👉 Swap 大小 GB (纯数字，如 2): " swap_size
                avail_gb=$(df -BG --output=avail / 2>/dev/null | tail -1 | tr -dc '0-9')
                if [[ "$swap_size" =~ ^[0-9]+$ ]] && [ "$swap_size" -ge 1 ] && [ -n "$avail_gb" ] && [ "$swap_size" -lt "$avail_gb" ]; then
                    echo -e "${cyan}⚙️ 划拨 ${swap_size}GB 硬盘做 Swap...${plain}"
                    if { fallocate -l ${swap_size}G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=$((swap_size * 1024)) status=progress; } && chmod 600 /swapfile && mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile; then
                        grep -q '^/swapfile[[:space:]]' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
                        echo -e "${green}✅ ${swap_size}GB Swap 已启用。${plain}"
                    else
                        rm -f /swapfile
                        echo -e "${red}❌ 创建 Swap 失败，已清理半成品，没有改 /etc/fstab。${plain}"
                    fi
                else
                    echo -e "${red}❌ 容量不对：填大于 0 的数字 GB，要小于磁盘剩余（约 ${avail_gb:-未知}GB）。${plain}"
                fi
            fi
        fi
        
        echo ""
        read -p "👉 回车继续..."
        ;;
        
    17)
        echo -e "\n${blue}--- 📝 修改主机名 (VPS 改名/洗白) ---${plain}"
        echo -e "当前主机名: ${yellow}$(hostname)${plain}"
        echo -e "  ${green}1.${plain} 🔄 恢复系统默认主机名 (洗白为: localhost)\n  ${cyan}0.${plain} 🔙 返回"
        read -p "👉 新主机名 (英文/数字)，或输 [0-1] 选操作: " new_hostname
        
        if [ "$new_hostname" == "0" ] || [ -z "$new_hostname" ]; then
            echo -e "\n${yellow}已取消，返回。${plain}"
        elif [ "$new_hostname" == "1" ]; then
            hostnamectl set-hostname "localhost"
            # 修 /etc/hosts（sudo 解析）
            grep -qE '^127\.0\.0\.1[[:space:]]' /etc/hosts && sed -i -E "s/^127\.0\.0\.1[[:space:]]+.*/127.0.0.1 localhost/" /etc/hosts || echo "127.0.0.1 localhost" >> /etc/hosts
            echo -e "\n${green}✅ 主机名已洗白为系统默认: localhost ${plain}\n💡 重连 SSH 后看到新名！"
        elif [[ "$new_hostname" =~ ^[a-zA-Z0-9-]+$ ]]; then
            hostnamectl set-hostname "$new_hostname"
            # 同步 /etc/hosts
            grep -qE '^127\.0\.0\.1[[:space:]]' /etc/hosts && sed -i -E "s/^127\.0\.0\.1[[:space:]]+.*/127.0.0.1 localhost $new_hostname/" /etc/hosts || echo "127.0.0.1 localhost $new_hostname" >> /etc/hosts
            echo -e "\n${green}✅ 主机名已修改为: $new_hostname ${plain}\n💡 提示: 重连 SSH 终端后即可生效！"
        else
            echo -e "\n${red}❌ 格式不对：主机名只能字母/数字/连字符。${plain}"
        fi
        
        if [ "$new_hostname" != "0" ] && [ -n "$new_hostname" ]; then
            echo ""
            read -p "👉 回车继续..."
        fi
        ;;
        
           18)
                    while true; do
                        clear
                        echo -e "\n${blue}=== 🛡️ 系统维护/换内核 ===${plain}\n  ${green}1.${plain} 🟢 常规维护 (只更新软件，安全)"
                        echo -e "  ${red}2.${plain} 🔴 内核换心 (仅限 Debian/Ubuntu | 超限制，强升内核)\n  ${purple}0.${plain} 🔙 返回\n--------------------------------------------------------"
                        read -p " 👉 选维护级别 [0-2]: " update_choice
                        
                        case $update_choice in
                            1)
                                echo -e "\n${yellow}常规升级（软件/库，不动内核）...${plain}"
                                if command -v apt-get >/dev/null 2>&1; then
                                    echo -e "${cyan}📦 Ubuntu/Debian 极限更新...${plain}"
                                    export DEBIAN_FRONTEND=noninteractive
                                    apt-get update -yqq
                                    apt-get -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" upgrade -yqq
                                elif command -v dnf >/dev/null 2>&1; then
                                    echo -e "${cyan}📦 RHEL/Fedora 极限更新...${plain}"
                                    dnf check-update -q
                                    dnf upgrade -yq --exclude=kernel*
                                elif command -v yum >/dev/null 2>&1; then
                                    echo -e "${cyan}📦 CentOS 极限更新...${plain}"
                                    yum check-update -q
                                    yum upgrade -yq --exclude=kernel* --exclude=kernel-*-*
                                fi
                                echo -e "\n${cyan}🧹 清理...${plain}"
                                $PKG_CLEAN >/dev/null 2>&1
                                echo -e "\n${green}✅ 常规维护完毕，冗余包已清理。${plain}"
                                read -p "👉 回车返回..."
                                continue
                                ;;
                            2)
                                echo -e "
${red}⚠️ 换内核有开不了机的风险，只在能开 VNC/串口救援的机器上操作。${plain}"
                                echo -e "${yellow}当前内核：${cyan}$(uname -r)${plain}；出问题时用云厂商 VNC 进 GRUB，选旧内核开机。${plain}"
                                
                                read -p " 💀 确认已懂救援方法，输大写 YES 继续: " confirm_upgrade
                                if [[ "$confirm_upgrade" != "YES" ]]; then
                                    echo -e "\n${green}指令已撤销。敬畏，这不丢人。✅${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                
                                echo -e "\n${cyan}启动架构环境检测...${plain}"
                                
                                if ! command -v apt-get >/dev/null 2>&1; then
                                    echo -e " ❌ ${red}拦：只支持 Debian/Ubuntu！${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                
                                VIRT_TYPE=$(systemd-detect-virt 2>/dev/null || echo "unknown")
                                if [[ "$VIRT_TYPE" == "lxc" || "$VIRT_TYPE" == "openvz" || "$VIRT_TYPE" == "wsl" ]]; then
                                    echo -e " ❌ ${red}拦：共享内核 [$VIRT_TYPE]！不能换内核！${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                
                                DISK_FREE=$(df -m / | awk 'NR==2 {print $4}')
                                if [ -n "$DISK_FREE" ] && [ "$DISK_FREE" -lt 1024 ]; then
                                    echo -e " ❌ ${red}拦：根目录空间不足 (剩 ${DISK_FREE}MB)！强写易写满盘！${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                
                                echo -e " ✅ ${green}预检通过 (架构: $VIRT_TYPE | 磁盘余量: ${DISK_FREE}MB)${plain}"
                                
                                # 换核预检
                                echo -e "\n${cyan}查官方源有无新内核...${plain}"
                                apt-get update -yqq
                                NEW_KERNELS=$(apt-get -s dist-upgrade 2>/dev/null | grep -E '^Inst linux-image' || true)
                                
                                if [ -z "$NEW_KERNELS" ]; then
                                    echo -e "${green}✅ 当前 [$(uname -r)] 已是最新内核！${plain}"
                                    echo -e "${yellow}不用换，已取消！${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                
                                echo -e "${yellow}将获取的新内核补给包预览：${plain}"
                                echo "$NEW_KERNELS"
                                read -p " 👉 确认装新内核？再输大写 YES: " confirm_upgrade2
                                if [[ "$confirm_upgrade2" != "YES" ]]; then
                                    echo -e "\n${green}指令已撤销。${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                fi
                                
                                echo -e "\n${yellow}🚀 装新内核中...${plain}"
                                
                                export DEBIAN_FRONTEND=noninteractive
                                export UCF_FORCE_KEEP_CURRENT=true
                                
                                apt-get -yqq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" full-upgrade
                                apt-get autoremove -yqq
                                
                                echo -e "\n${green}🎉 内核换心管理执行完毕！${plain}\n${red}🚨 新内核要重启才生效！${plain}"
                                echo -e "${yellow}📌 当前还是旧内核: ${cyan}$(uname -r)${plain}${yellow}，重启后切新内核。${plain}"
                                read -p " 👉 执行重启？(y/n) [回车默认 n]: " reboot_choice
                                if [[ -z "$reboot_choice" || "$reboot_choice" == "n" || "$reboot_choice" == "N" ]]; then
                                    echo -e "${yellow}记得稍后手动 reboot！${plain}"
                                    read -p "👉 回车返回..."
                                    continue
                                else
                                    echo -e "${green}重启... 我们星辰大海再见！🚀${plain}"
                                    reboot
                                fi
                                ;;
                            0)
                                break
                                ;;
                            *)
                                echo -e "${red}输入正确的选项 [0-2]${plain}"
                                sleep 1
                                ;;
                        esac
                    done
                    ;;
        
    19)
        while true; do
           # SSH 实际配置检测
           # sshd -T 读真实配置
            current_port=$(sshd -T 2>/dev/null | awk '/^port /{print $2; exit}')
            [ -z "$current_port" ] && current_port=$(grep -iE "^Port " /etc/ssh/sshd_config | awk '{print $2}' | head -n 1)
            [ -z "$current_port" ] && current_port="22 (默认)"

            pwd_auth=$(sshd -T 2>/dev/null | awk '/^passwordauthentication/{print $2; exit}')
            key_auth=$(sshd -T 2>/dev/null | awk '/^pubkeyauthentication/{print $2; exit}')
            
            # sshd -T 失效退回读文本
            [ -z "$pwd_auth" ] && pwd_auth=$(grep -i "^PasswordAuthentication" /etc/ssh/sshd_config | awk '{print $2}' | tr -d '\r' | head -n 1)
            [ -z "$key_auth" ] && key_auth=$(grep -i "^PubkeyAuthentication" /etc/ssh/sshd_config | awk '{print $2}' | tr -d '\r' | head -n 1)
            
            # Pubkey 默认开
            [ -z "$key_auth" ] && key_auth="yes"

            if [[ "${key_auth,,}" == "yes" && "${pwd_auth,,}" == "no" ]]; then
                login_status="${green}只密钥登录 🛡️${plain}"; pw_toggle="重开密码"; key_toggle="关密钥(联动开密码)"
            elif [[ "${key_auth,,}" == "yes" ]] && [ -f ~/.ssh/authorized_keys ] && [ -s ~/.ssh/authorized_keys ]; then
                login_status="${yellow}密钥/密码混合 (建议关密码) ⚠️${plain}"; pw_toggle="关密码"; key_toggle="关密钥(联动开密码)"
            elif [[ "${key_auth,,}" == "no" ]]; then
                login_status="${red}只密码登录 (密钥关) 🚨${plain}"; pw_toggle="密码保持开"; key_toggle="开密钥(联动关密码)"
            else
                login_status="${red}纯密码登录 🚨${plain}"; pw_toggle="关密码"; key_toggle="开启密钥"
            fi

            defender_status="${red}裸奔中 (未部署防暴力破解)${plain}"
            if systemctl is-active --quiet velkeep-defender 2>/dev/null; then
                defender_status="${cyan}已激活 (纯 Bash 轻量防爆破)${plain}"
            elif systemctl is-active --quiet fail2ban 2>/dev/null; then
                defender_status="${purple}已激活 (Fail2Ban 防护)${plain}"
            fi

            echo -e "\n${blue}=== 🚨 SSH 安全 ===${plain}\n🔹 状态 -> 端口: [${cyan}$current_port${plain}] | 模式: [$login_status]"
            echo -e "🔹 实时防御: [$defender_status]\n${yellow}💡 注意：云厂商（如 GCP/AWS）有默认普通账号。开密码登录后，${plain}\n${yellow}   SSH 客户端要用 root 用户名+root 密码直连，别用原普通账号！${plain}"
            echo -e "${cyan}--------------------------------------------------------------------------------${plain}\n  ${green}1.${plain} 🕵️  看在线 SSH 用户/踢人\n  ${green}2.${plain} 💣  看被拦的攻击日志"
            echo -e "  ${cyan}3.${plain} 🚪  修改 SSH 端口 (输入 22 即可恢复默认)\n  ${yellow}4.${plain} 🔑  切换【密码】登录开关 (执行: $pw_toggle)\n  ${purple}5.${plain} 🚀  部署密钥并关密码 (初次推荐)"
            echo -e "  ${purple}6.${plain} ⚙️  切换【密钥】登录开关 (执行: $key_toggle)\n  ${red}7.${plain} 🛡️  部署/卸载防御 (防爆破/Fail2Ban)\n  ${green}8.${plain} 🔑  改 Root 密码 (不经云面板在换锁)"
            echo -e "  ${yellow}0.${plain} 🔙  返回\n${cyan}--------------------------------------------------------------------------------${plain}"
            read -p "👉 选安全操作 [0-8]: " ssh_choice
            
            case $ssh_choice in
                1)
                    echo -e "\n${blue}--- 🕵️ 查看当前在线 SSH 用户 ---${plain}"
                    w
                    echo -e "${cyan}---------------------------------------------------${plain}"
                    read -p "👉 要踢的终端号 (如 pts/1，0 返回): " target_pts
                    if [[ "$target_pts" == "0" || -z "$target_pts" ]]; then continue; fi
                    if [[ -n "$target_pts" && "$target_pts" =~ ^pts/[0-9]+$ ]]; then
                        if w | grep -q "$target_pts"; then
                            target_ip=$(w | grep "$target_pts" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -1)
                            [ -z "$target_ip" ] && target_ip="未知IP或隐藏来源"
                            
                            echo -e "\n${yellow}🎯 已锁定目标: 终端 [$target_pts] | 来源 IP: [$target_ip]${plain}\n  ${cyan}1.${plain} 🥾 踢出\n  ${cyan}2.${plain} 🧱 永久拉黑\n  ${cyan}3.${plain} 👻 恶搞\n  ${yellow}0.${plain} 🔙 取消返回"
                            read -p "👉 选操作 [0-3]: " punish_choice
                            case $punish_choice in
                                0) echo -e "${yellow}已取消。${plain}" ;;
                                1) pkill -KILL -t "$target_pts" 2>/dev/null; echo -e "${green}✅ 已踢出！${plain}" ;;
                                2)
                                    [ "$target_ip" != "未知IP或隐藏来源" ] && iptables -A INPUT -s "$target_ip" -j DROP
                                    pkill -KILL -t "$target_pts" 2>/dev/null; echo -e "${green}✅ 已永久拉黑！${plain}" ;;
                                3)
                                    echo -e "\n${purple}😈 发送死神警告...${plain}"
                                    bash -c "echo -e '\n\n\033[1;31m[FATAL WARNING] UNAUTHORIZED ACCESS. CONNECTION TERMINATED.\033[0m' > /dev/$target_pts" 2>/dev/null
                                    sleep 2
                                    pkill -KILL -t "$target_pts" 2>/dev/null; echo -e "${green}✅ 恶搞完毕并踢出！${plain}" ;;
                                *) echo -e "${red}取消。${plain}" ;;
                            esac
                        else
                            echo -e "${red}⚠️ 找不到终端 [$target_pts]！${plain}"
                        fi
                    else
                        echo -e "${red}⚠️ 格式不对！必须输入如 pts/1 格式。${plain}"
                    fi
                    ;;
               2)
                    echo -e "\n${blue}--- 💣 攻击日志 Top 10 ---${plain}"
                    {
                        [ -f "/var/log/auth.log" ] && grep "Failed password" /var/log/auth.log 2>/dev/null
                        [ -f "/var/log/auth.log.1" ] && grep "Failed password" /var/log/auth.log.1 2>/dev/null
                        [ -f "/var/log/secure" ] && grep "Failed password" /var/log/secure 2>/dev/null
                        [ -f "/var/log/secure.1" ] && grep "Failed password" /var/log/secure.1 2>/dev/null
                        command -v journalctl &>/dev/null && journalctl -u ssh -u sshd --no-pager 2>/dev/null | grep "Failed password"
                    } | awk '{print $(NF-3)}' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | sort | uniq -c | sort -nr | head -n 10 > /tmp/velkeep_attacks.tmp
                    
                    TOTAL=$(awk '{sum+=$1} END{print sum+0}' /tmp/velkeep_attacks.tmp)
                    
                    if [ ! -s /tmp/velkeep_attacks.tmp ]; then
                        echo -e "${green}🎉 日志里没查到攻击记录！${plain}"
                    else
                        echo -e "${yellow}累计攻击总次数: ${red}${TOTAL}${plain}\n${yellow}-----------------------------${plain}\n${yellow}次数   |   攻击者 IP${plain}"
                        echo -e "${cyan}$(cat /tmp/velkeep_attacks.tmp)${plain}"
                    fi
                    rm -f /tmp/velkeep_attacks.tmp
                    ;;
             3)
            read -p "✍️ 输入新的 SSH 端口号 (1000-65535, 恢复 22, 输入 0 返回): " new_port
            if [[ "$new_port" == "0" || -z "$new_port" ]]; then continue; fi
            
            # 1. 非数字/超 5 位拦
            if [[ ! "$new_port" =~ ^[0-9]+$ ]] || [ "${#new_port}" -gt 5 ]; then
                echo -e "\n${red}❌ 拦：端口最多 5 位数！已取消！${plain}"
                sleep 2
                continue # 拒绝向下传导，直接弹回大屏
            fi
            
            # 2. 超 65535 拦
            if [ "$new_port" -gt 65535 ]; then
                echo -e "\n${red}❌ 拦：超过端口上限 65535！${plain}"
                sleep 2
                continue
            fi
            
            # 3. 1000 以下保留端口拦
            if [ "$new_port" -ne 22 ] && [ "$new_port" -lt 1000 ]; then
                echo -e "\n${red}❌ 拦：1000 以下为保留端口（22 除外）！${plain}"
                sleep 2
                continue
            fi

            # ===============================================================
            # 预检过，改端口
            # ===============================================================
            echo -e "\n${cyan}>>> 改 SSH 端口（不碰 Include/drop-in）...${plain}"
            cp -a /etc/ssh/sshd_config /etc/ssh/sshd_config.velkeep.bak
            sed -i "s/^#\?Port .*/Port $new_port/g" /etc/ssh/sshd_config
            grep -q "^Port " /etc/ssh/sshd_config || echo "Port $new_port" >> /etc/ssh/sshd_config
            if ! sshd -t 2>/dev/null; then
                cp -a /etc/ssh/sshd_config.velkeep.bak /etc/ssh/sshd_config
                echo -e "${red}❌ SSH 校验没过，已恢复原配置，端口没改。${plain}"
                sleep 2; continue
            fi
            
            if systemctl is-active --quiet ssh.socket 2>/dev/null || systemctl is-enabled --quiet ssh.socket 2>/dev/null; then
                echo -e "${yellow}>>> 卸载 systemd socket 劫持回路，释放 22 端口监听...${plain}"
                systemctl stop ssh.socket >/dev/null 2>&1
                systemctl disable ssh.socket >/dev/null 2>&1
                systemctl mask ssh.socket >/dev/null 2>&1
            fi
            
            systemctl daemon-reload
            systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null
            
            # UI 输出
            vps_ip=$(curl -s4m3 api.ipify.org || echo "你的VPS真实IP")
            echo -e "\n${cyan}================ 🚨 SSH 门禁重组竣工 🚨 =================${plain}\n${green}✅ 唯一放行大门已锁定为: ${new_port}${plain}"
            echo -e "👉 Sir，用新指令连接：\n${cyan}ssh root@${vps_ip} -p ${new_port}${plain}\n${cyan}=================================================================${plain}"
            echo -e ""
            read -p "👉 确认能连后回车返回..."
            ;;
                4)
                    if [[ "${key_auth,,}" == "no" ]]; then
                        echo -e "\n${red}❌ 拦：当前密钥登录处于【关闭】状态！${plain}\n${yellow}关密码将导致你失联，操作已被已拦！${plain}"
                   elif [[ "${pwd_auth,,}" == "no" ]]; then
                        rm -f /etc/ssh/sshd_config.d/00-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velox-sec.conf 2>/dev/null
                        sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/g' /etc/ssh/sshd_config
                        systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
                        echo -e "\n${yellow}🔓 密码登录已【重新开启】！(已降级)${plain}"
                    elif ! grep -qsE '^(ssh-|ecdsa-)' ~/.ssh/authorized_keys /root/.ssh/authorized_keys; then
                        echo -e "\n${red}❌ 拦：没找到 SSH 公钥，关密码会锁住自己。先选项 5 部署密钥、新开窗口测通再关。${plain}"
                    else
                        read -p "⚠️ 确认关密码登录？(没配好密钥会失联) (y/n): " confirm_key
                        if [[ "${confirm_key,,}" == "y" ]]; then
                            sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/g' /etc/ssh/sshd_config
                            mkdir -p /etc/ssh/sshd_config.d 2>/dev/null
                            echo -e "PasswordAuthentication no\nPubkeyAuthentication yes" > /etc/ssh/sshd_config.d/00-velkeep-sec.conf
                            chmod 600 /etc/ssh/sshd_config.d/00-velkeep-sec.conf 2>/dev/null; rm -f /etc/ssh/sshd_config.d/99-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velox-sec.conf
                            systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
                            echo -e "\n${green}✅ 密码登录已【永久关闭】！(已关)${plain}"
                        fi
                    fi
                    ;;
                 5)
                        echo -e "\n${cyan}=== 🔐 部署密钥并关闭密码登录 ===${plain}\n${yellow}在你电脑 PowerShell 跑下面这条，复制公钥：${plain}\n  ${green}cat ~/.ssh/id_ed25519.pub${plain}\n  没钥匙先跑 ${cyan}ssh-keygen -t ed25519${plain} 生成（一路回车）。\n"
                        read -p "✍️  粘贴公钥 (ssh- 开头，回车取消): " ssh_pub_key
                        # 去首尾空格/换行
                        ssh_pub_key=$(echo "$ssh_pub_key" | sed -e 's/^[ \t]*//' -e 's/[ \t]*$//' -e 's/\r//g')
                    
                    # 空输入返回
                    if [[ -z "$ssh_pub_key" || ${#ssh_pub_key} -lt 20 ]]; then
                        echo -e "\n${yellow}⚠️ 没输入，已取消。${plain}"
                        continue
                    fi

                    # 验公钥格式
                    if [[ "$ssh_pub_key" == ssh-rsa* ]] || [[ "$ssh_pub_key" == ssh-ed25519* ]] || [[ "$ssh_pub_key" == ecdsa-sha2* ]]; then
                        mkdir -p ~/.ssh && chmod 700 ~/.ssh
                        
                        # 去重
                        if ! grep -q "$ssh_pub_key" ~/.ssh/authorized_keys 2>/dev/null; then
                            echo "$ssh_pub_key" >> ~/.ssh/authorized_keys
                            chmod 600 ~/.ssh/authorized_keys
                            echo -e "\n${green}✅ 公钥已写入至 ~/.ssh/authorized_keys！${plain}"
                        else
                            echo -e "\n${yellow}💡 公钥已存在，不重复加。${plain}"
                        fi
                        
                        # 警告先测试
                        echo -e "${red}🚨 警告：防把你自己锁在门外，请【】保持当前窗口不关！${plain}\n${cyan}👉 新开一个终端窗口，测密钥能否免密码登录！${plain}"
                        
                        read -p "👉 新窗口免密成功后，关密码登录？(y/n): " lock_pwd
                        if [[ "$lock_pwd" == "y" || "$lock_pwd" == "Y" ]]; then
                            sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/g' /etc/ssh/sshd_config
                            sed -i 's/^#\?PubkeyAuthentication.*/PubkeyAuthentication yes/g' /etc/ssh/sshd_config
                                    
                            mkdir -p /etc/ssh/sshd_config.d 2>/dev/null
                            echo -e "PasswordAuthentication no\nPubkeyAuthentication yes" > /etc/ssh/sshd_config.d/00-velkeep-sec.conf
                            chmod 600 /etc/ssh/sshd_config.d/00-velkeep-sec.conf 2>/dev/null; rm -f /etc/ssh/sshd_config.d/99-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velox-sec.conf
                                    
                            systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
                            echo -e "\n${green}✅ 密码登录已关！${plain}"
                            echo -e "
${red}⚠️ 私钥丢了就进不了服务器：请备份到加密 U 盘或密码管理器，不要明文发微信/TG/网盘。${plain}"
                            read -p "👉 会备份私钥（回车继续）..."
                        else
                            echo -e "\n${yellow}🛡️ 密码登录保留作紧急后路。测通后用本菜单【选项 4】手动关！${plain}"
                        fi
                    else 
                        echo -e "\n${red}❌ 格式不对：要粘贴 ssh-rsa/ssh-ed25519 开头的公钥，不是私钥。${plain}"
                    fi
                    ;;
                6)
                    echo -e "\n${blue}--- ⚙️ 联动：切换密钥登录防护 ---${plain}"
                    if [[ "${key_auth,,}" == "no" ]] && ! grep -qsE '^(ssh-|ecdsa-)' ~/.ssh/authorized_keys /root/.ssh/authorized_keys; then
                        echo -e "${red}❌ 拦：没找到 SSH 公钥，不能关密码。先选项 5 部署并测通。${plain}"
                    elif [[ "${key_auth,,}" == "no" ]]; then
                        echo -e "${yellow}开密钥登录，关密码登录...${plain}"
                        sed -i 's/^#\?PubkeyAuthentication.*/PubkeyAuthentication yes/g' /etc/ssh/sshd_config
                        sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/g' /etc/ssh/sshd_config
                                    
                        mkdir -p /etc/ssh/sshd_config.d 2>/dev/null
                        echo -e "PasswordAuthentication no\nPubkeyAuthentication yes" > /etc/ssh/sshd_config.d/00-velkeep-sec.conf
                        chmod 600 /etc/ssh/sshd_config.d/00-velkeep-sec.conf 2>/dev/null; rm -f /etc/ssh/sshd_config.d/99-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velox-sec.conf
                                    
                        systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
                        echo -e "${green}✅ 完成：纯密钥登录，密码已关！${plain}"
                    else
                        echo -e "${red}🚨 警告：你请求【关闭】密钥登录防护！${plain}\n${yellow}防失联：强制开密码登录作后路。${plain}"
                        read -p "👉 确定要关闭密钥登录吗？(y/n): " confirm_off_key
                        if [[ "$confirm_off_key" == "y" || "$confirm_off_key" == "Y" ]]; then
                            rm -f /etc/ssh/sshd_config.d/00-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velox-sec.conf 2>/dev/null
                            sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/g' /etc/ssh/sshd_config
                            sed -i 's/^#\?PubkeyAuthentication.*/PubkeyAuthentication no/g' /etc/ssh/sshd_config
                                        
                            systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
                            echo -e "${cyan}✅ 完成：密钥已关，现为纯密码登录。${plain}"
                        else
                            echo -e "${yellow}已取消，保持防护。${plain}"
                        fi
                    fi
                    ;;
               7)
                    echo -e "\n${blue}--- 🚀 Velkeep SSH 防御 ---${plain}\n  ${cyan}1.${plain} 🟢 部署 Bash 防爆破 (0 内存，防 SSH)"
                    echo -e "  ${cyan}2.${plain} 🗑️ ${red}卸载 Bash 防爆破${plain}\n  ${purple}3.${plain} 🛡️ 安装 Fail2Ban (占些内存)\n  ${purple}4.${plain} 🗑️ ${red}卸载 Fail2Ban${plain}"
                    echo -e "  ${yellow}5.${plain} 📜 看防御战果/封禁名单\n  ${yellow}0.${plain} 🔙 返回"
                    read -p "👉 选操作 [0-5]: " def_choice
                    
                   if [[ "$def_choice" == "0" ]]; then continue; fi
                   if [ "$def_choice" == "1" ]; then
                        echo -e "\n${yellow}手搓 Bash 守护进程并写入 Systemd...${plain}"
                        
                        cat << 'EOF_DEFENDER' > /usr/local/bin/velkeep-defender.sh
#!/bin/bash
if [ -f /var/log/auth.log ]; then LOG_CMD="tail -Fn0 /var/log/auth.log"
elif [ -f /var/log/secure ]; then LOG_CMD="tail -Fn0 /var/log/secure"
else LOG_CMD="journalctl -u ssh -u sshd -fn0"; fi

eval "$LOG_CMD" | awk '/Failed password/ {print $(NF-3)}' | while read IP; do
    if [ -n "$IP" ]; then
        COUNT=$(grep -Fxc "$IP" /tmp/velkeep_ip_counts.txt 2>/dev/null || true); COUNT=${COUNT:-0}
        if [ "$COUNT" -ge 4 ]; then
            # 含冒号 = IPv6
            if [[ "$IP" =~ ":" ]]; then FW_CMD="ip6tables"; else FW_CMD="iptables"; fi
            
            if ! $FW_CMD -C INPUT -s "$IP" -j DROP &>/dev/null; then 
                $FW_CMD -I INPUT -s "$IP" -j DROP
                echo "$(date +'%Y-%m-%d %H:%M:%S') - 💥 封禁攻击 IP: $IP" >> /var/log/velkeep-defender.log
                
                # 规则持久化
                if command -v netfilter-persistent >/dev/null 2>&1; then
                    # Ubuntu/Debian 体系
                    netfilter-persistent save >/dev/null 2>&1
                elif command -v iptables-save >/dev/null 2>&1; then
                    iptables-save > /etc/sysconfig/iptables 2>/dev/null
                    [ -d /etc/iptables ] && iptables-save > /etc/iptables/iptables.rules 2>/dev/null
                    # IPv6 规则单独存
                    if [ "$FW_CMD" = "ip6tables" ] && command -v ip6tables-save >/dev/null 2>&1; then
                        ip6tables-save > /etc/sysconfig/ip6tables 2>/dev/null
                        [ -d /etc/iptables ] && ip6tables-save > /etc/iptables/rules.v6 2>/dev/null
                    fi
                fi
            fi
            sed -i "/^$IP$/d" /tmp/velkeep_ip_counts.txt 2>/dev/null
        else 
            echo "$IP" >> /tmp/velkeep_ip_counts.txt
        fi
    fi
done
EOF_DEFENDER
                        chmod +x /usr/local/bin/velkeep-defender.sh
                        
                        cat << 'EOF_SVC' > /etc/systemd/system/velkeep-defender.service
[Unit]
Description=Velkeep SSH Defender Auto-Ban Daemon
After=network.target

[Service]
ExecStart=/usr/local/bin/velkeep-defender.sh
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF_SVC
                        systemctl daemon-reload; systemctl enable --now velkeep-defender >/dev/null 2>&1
                        echo -e "${green}✅ Bash 防爆破已部署：输错 5 次封 IP！${plain}"
                        
                    elif [ "$def_choice" == "2" ]; then
                        systemctl disable --now velkeep-defender >/dev/null 2>&1
                        rm -f /usr/local/bin/velkeep-defender.sh /etc/systemd/system/velkeep-defender.service /tmp/velkeep_ip_counts.txt /var/log/velkeep-defender.log
                        systemctl daemon-reload
                        echo -e "${green}✅ Bash 防爆破已卸载！${plain}"
                        
                    elif [ "$def_choice" == "3" ]; then
                        virt_type=$(systemd-detect-virt 2>/dev/null || echo "unknown")
                        if [[ "$virt_type" == "lxc" || "$virt_type" == "openvz" ]]; then
                            echo -e "\n${red}❌ 拦：容器 ($virt_type) 装 Fail2Ban 会断网，用 Bash 防爆破！${plain}"
                        else
                            echo -e "\n${yellow}调用路由安装 Fail2Ban 工业防护...${plain}"
                           if ! command -v fail2ban-client >/dev/null 2>&1; then
                                $PKG_INSTALL fail2ban >/dev/null 2>&1
                            fi
                            
                            # 🚀  2：适配 Debian 12 / Ubuntu 22+ 的纯 journalctl 环境
                            if [ -f /var/log/auth.log ]; then LOG_CFG="logpath = /var/log/auth.log"
                            elif [ -f /var/log/secure ]; then LOG_CFG="logpath = /var/log/secure"
                            else LOG_CFG="backend = systemd"; fi

                            SSH_REAL_PORT=$(sshd -T 2>/dev/null | awk '$1=="port"{print $2; exit}'); [ -z "$SSH_REAL_PORT" ] && SSH_REAL_PORT=22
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
                            echo -e "${green}✅ Fail2Ban 已部署 (封 24 小时)${plain}"
                        fi
                        
                    elif [ "$def_choice" == "4" ]; then
                        echo -e "\n${yellow}暴力卸载 Fail2Ban...${plain}"
                        systemctl disable --now fail2ban >/dev/null 2>&1
                        $PKG_REMOVE fail2ban >/dev/null 2>&1
                        rm -rf /etc/fail2ban
                        echo -e "${green}✅ Fail2Ban 已删！${plain}"
                        
                    elif [ "$def_choice" == "5" ]; then
                        if systemctl is-active --quiet velkeep-defender 2>/dev/null; then
                            echo -e "\n${cyan}--- 🎖️ Bash 防爆破战果统计 (最新 15 条) ---${plain}"
                            [ -f "/var/log/velkeep-defender.log" ] && tail -n 15 /var/log/velkeep-defender.log || echo "暂无封禁记录！"
                        elif systemctl is-active --quiet fail2ban 2>/dev/null; then
                            echo -e "\n${purple}--- 🎖️ Fail2Ban 拦截战果 ---${plain}"
                            fail2ban-client status sshd
                        else
                            echo -e "\n${yellow}⚠️ 没开任何防御系统！${plain}"
                        fi
                    else echo -e "${red}❌ 无效输入。${plain}"; fi
                    ;;
                     8)
                        echo -e "\n${cyan}=== 🔑 修改 Root 密码 ===${plain}\n${yellow}注意：以新密码为准，云控制台旧密码不更新。${plain}\n${cyan}--------------------------------------------------------${plain}"
                        read -p " 👉 确认要修改 Root 密码吗？(y/n): " confirm_pwd
                         if [[ "${confirm_pwd,,}" == "y" ]]; then
                         echo -e "\n${purple}👇 输新密码（不显示，回车确认）：${plain}"
                         passwd root
                          if [ $? -eq 0 ]; then
                         echo -e "\n${green}✅ 密码已改，牢记新密码。${plain}"
                            else
                        echo -e "\n${red}❌ 改密码失败：查两次输入/权限。${plain}"
                        fi
                         else
                         echo -e "\n${yellow}已取消修改，维持原状。${plain}"
                     fi
                     read -p "👉 回车返回..."
                     continue
                  ;;
                0) break ;;
                *) echo -e "\n${red}❌ 无效输入。${plain}" ;;
            esac
            
            if [[ "$ssh_choice" != "0" ]]; then
                echo ""
                read -p "👉 回车继续..."
            fi
        done
        ;;
    
       20)
        while true; do
            clear
            echo -e "\n${blue}=== ⏱️ 定时任务 ===${plain}\n${yellow}说明：到点自动执行；再次设置会覆盖旧任务，不会重叠跑两遍。${plain}"
            SYS_TZ=$(timedatectl show -p Timezone --value 2>/dev/null || echo "未知")
            echo -e "系统时区：${green}${SYS_TZ}${plain}（不改你的时区）"
            echo -e "台北时间：${green}$(TZ=Asia/Taipei date +"%Y-%m-%d %H:%M:%S")${plain}；定时任务按系统时区算。\n"
            
            echo -e "${cyan}【整机自动重启】${plain}\n  ${green}1.${plain} 每天定时重启      ${red}11.${plain} 删重启任务\n  ${green}2.${plain} 设置 [每周] 定时整机重启"
            echo -e "  ${green}3.${plain} 设置 [每月] 定时整机重启\n\n${cyan}【综合任务管理】${plain}"
            echo -e "  ${purple}5.${plain} 📜 看已生效任务  ${purple}6.${plain} ✍️  手动编辑 crontab\n ${red}55.${plain} 💥 清空所有任务     ${yellow}0.${plain} 🔙 返回\n--------------------------------------------------------"
            read -p "👉 输入调度指令 [0-6, 11, 55]: " cron_choice

            case $cron_choice in
                1)
                    DEF_H=$(crontab -l 2>/dev/null | grep '/sbin/reboot' | head -n 1 | awk '{print $2}')
                    if [[ "$DEF_H" =~ ^[0-9]+$ ]]; then
                        read -p "👉 每天几点重启 (0-23) [回车沿用 $DEF_H]: " h; h=${h:-$DEF_H}
                    else
                        read -p "👉 每天几点重启 (0-23) [回车取消]: " h
                    fi
                    if [[ "$h" =~ ^[0-9]+$ && "$h" -ge 0 && "$h" -le 23 ]]; then
                        # 管道覆写，输出限流
                        (crontab -l 2>/dev/null | grep -v "/sbin/reboot"; echo "0 $h * * * /sbin/reboot >/dev/null 2>&1") | crontab -
                        echo -e "\n${green}✅ 已设：每天系统时区 $h:00 会自动执行重启。${plain}"
                    else
                        echo -e "\n${yellow}⚠️ 输入不对/已取消，未改。${plain}"
                    fi
                    ;;
                2) 
                    read -p "👉 星期几重启 (1-7，7=周日) [回车取消]: " d
                    read -p "👉 几点重启 (0-23) [回车取消]: " h
                    if [[ "$d" =~ ^[1-7]$ && "$h" =~ ^[0-9]+$ && "$h" -ge 0 && "$h" -le 23 ]]; then
                        [ "$d" == "7" ] && d=0
                        (crontab -l 2>/dev/null | grep -v "/sbin/reboot"; echo "0 $h * * $d /sbin/reboot >/dev/null 2>&1") | crontab -
                        echo -e "\n${green}✅ 已设：每周 $d 系统时区 $h:00 自动重启。${plain}"
                    else
                        echo -e "\n${yellow}⚠️ 输入不对/已取消，未改。${plain}"
                    fi
                    ;;
                3) 
                    read -p "👉 每月几号执行重启(1-28) [回车取消]: " d
                    read -p "👉 几点重启 (0-23) [回车取消]: " h
                    if [[ "$d" =~ ^([1-9]|1[0-9]|2[0-8])$ && "$h" =~ ^[0-9]+$ && "$h" -ge 0 && "$h" -le 23 ]]; then
                        (crontab -l 2>/dev/null | grep -v "/sbin/reboot"; echo "0 $h $d * * /sbin/reboot >/dev/null 2>&1") | crontab -
                        echo -e "\n${green}✅ 已设：每月 $d 号系统时区 $h:00 自动重启。${plain}"
                    else
                        echo -e "\n${yellow}⚠️ 输入不对/已取消，未改。${plain}"
                    fi
                    ;;
                11)
                    (crontab -l 2>/dev/null | grep -v "/sbin/reboot") | crontab -
                    echo -e "\n${green}✅ 已删整机重启任务。${plain}"
                    ;;
                5) 
                    echo -e "\n${yellow}👇 已生效定时任务：${plain}"
                    crontab -l 2>/dev/null || echo -e "${cyan}暂无任何激活的定时任务！${plain}"
                    echo -e "${yellow}--------------------------------------------------------${plain}"
                    ;;
                6) 
                    echo -e "\n${cyan}进入 crontab 编辑模式... (按 Ctrl+X 或 :wq 保存退出)${plain}"
                    crontab -e
                    echo -e "\n${green}✅ 手动管理结束。${plain}"
                    ;;
                55)
                    echo -e "\n${yellow}下面是全部定时任务，清空会连证书续签、备份这些一起删掉：${plain}"
                    crontab -l 2>/dev/null || echo "（当前没有定时任务）"
                    read -p "⚠️ 确定清空全部定时任务？(y/n): " clear_all
                    if [[ "${clear_all,,}" == "y" ]]; then
                        crontab -r 2>/dev/null
                        echo -e "\n${red}💥 打击完成！已清空所有定时任务！${plain}"
                    else
                        echo -e "\n${yellow}已取消清空操作。${plain}"
                    fi
                    ;;
                0) 
                    echo -e "\n${green}返回...${plain}"
                    break
                    ;;
                *) 
                    echo -e "\n${red}❌ 指令不对，重输。${plain}"
                    ;;
            esac
            
            if [[ "$cron_choice" != "0" ]]; then
                echo ""
                read -p "👉 回车继续..."
            fi
        done
        ;;
        
       21)
        while true; do
            clear
            echo -e "\n${blue}=== 🔐 Acme 域名证书检测与管理 (全自动版) ===${plain}"
            
            if ! command -v fuser >/dev/null 2>&1; then
                echo -e "${yellow}⚙️ 安装缺失依赖: psmisc...${plain}"
                $PKG_INSTALL psmisc >/dev/null 2>&1
            fi
            
            ACME_BIN=""
            if [ -f "/root/.acme.sh/acme.sh" ]; then ACME_BIN="/root/.acme.sh/acme.sh"
            elif [ -f "$HOME/.acme.sh/acme.sh" ]; then ACME_BIN="$HOME/.acme.sh/acme.sh"; fi

            if [ -z "$ACME_BIN" ]; then
                echo -e "${yellow}⚠️ 没测到 Acme.sh 安装路径。${plain}\n可能没申请过本地证书，或用了别的工具。"
            else
                echo -e "${cyan}👇 本地证书与到期时间：${plain}\n${yellow}-------------------------------------------------------------------------------------------------------------------${plain}"
                "$ACME_BIN" --list
                echo -e "${yellow}-------------------------------------------------------------------------------------------------------------------${plain}"
            fi
            
            echo -e "\n${green}💡 说明：${plain}acme 会自动续签；剩不足 10 天还没续上，再手动强制续签。"
            
            echo -e "\n  ${green}1.${plain} 🚀 强制续签证书\n  ${red}2.${plain} 🗑️ 删除证书\n  ${purple}3.${plain} ⏰ 证书到期 TG 预警管理\n  ${yellow}0.${plain} 🔙 返回\n${cyan}--------------------------------------------------------------------------------${plain}"
            read -p "👉 选 [0-3]: " acme_choice
            
            case $acme_choice in
                1)
                    [ -z "$ACME_BIN" ] && { echo -e "${red}未安装 Acme.sh，无法续签${plain}"; read -p "按回车继续..."; continue; }
                    read -p "✍️ 要续签的主域名 (回车返回): " renew_domain
                    [ -z "$renew_domain" ] && continue
                    if ! [[ "$renew_domain" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]; then
                        echo -e "${red}❌ 域名格式不对，已取消，没动服务。${plain}"
                    elif [ -n "$renew_domain" ]; then
                        # 只停续签前本来就在跑的服务，续完只拉回这些，不强拉停着的
                        WAS_ACTIVE=""
                        for _svc in nginx apache2 sing-box xray x-ui 3x-ui v2ray; do
                            systemctl is-active --quiet "$_svc" 2>/dev/null && WAS_ACTIVE="$WAS_ACTIVE $_svc"
                        done
                        PORT80_USER=$(ss -tlnp 2>/dev/null | awk '$4 ~ /:80$/ {print}' | head -1)
                        if [ -n "$PORT80_USER" ] && ! echo "$PORT80_USER" | grep -qE 'nginx|apache'; then
                            echo -e "${yellow}⚠️ 80 端口现在被别的程序占用：${plain}$PORT80_USER"
                            read -p "👉 不会强杀它。继续可能续签失败，继续？(y/n): " cont_renew
                            [[ "${cont_renew,,}" != "y" ]] && { echo -e "${yellow}已取消续签。${plain}"; read -p "👉 按回车继续..."; continue; }
                        fi
                        PRE_HOOK="systemctl stop nginx apache2 >/dev/null 2>&1"
                        POST_HOOK="systemctl restart $WAS_ACTIVE >/dev/null 2>&1"
                        echo -e "${cyan}⏳ 续签 ${renew_domain} ...${plain}"
                        if "$ACME_BIN" --renew -d "$renew_domain" --force --ecc --pre-hook "$PRE_HOOK" --post-hook "$POST_HOOK" || "$ACME_BIN" --renew -d "$renew_domain" --force --pre-hook "$PRE_HOOK" --post-hook "$POST_HOOK"; then
                            echo -e "${green}✅ 续签成功${plain}"
                        else
                            echo -e "${red}❌ 续签失败，看上面 acme 报错，别当已续好。${plain}"
                        fi
                    else
                        echo -e "${red}域名不能为空${plain}"
                    fi
                    read -p "👉 按回车继续..."
                    ;;
                2)
                    [ -z "$ACME_BIN" ] && { echo -e "${red}未安装 Acme.sh${plain}"; read -p "按回车继续..."; continue; }
                    read -p "✍️ 输入要删除的【主域名】（回车取消）: " del_domain
                    if [ -n "$del_domain" ] && ! [[ "$del_domain" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]; then
                        echo -e "${red}❌ 域名格式不对，已取消，什么没删。${plain}"
                    elif [ -n "$del_domain" ]; then
                        read -p "⚠️ 确认删除 ${del_domain} 的证书？(y/n): " conf
                        if [[ "${conf,,}" == "y" ]]; then
                            "$ACME_BIN" --remove -d "$del_domain" --ecc 2>/dev/null
                            "$ACME_BIN" --remove -d "$del_domain" 2>/dev/null
                            ACME_HOME=$(dirname "$ACME_BIN"); rm -rf "$ACME_HOME/$del_domain" "$ACME_HOME/${del_domain}_ecc"
                            echo -e "${green}✅ 已删除${plain}"
                        else
                            echo -e "${yellow}已取消${plain}"
                        fi
                    else
                        echo -e "${yellow}已取消${plain}"
                    fi
                    read -p "👉 按回车继续..."
                    ;;
                3)
                    while true; do
                        clear
                        echo -e "\n${blue}=== ⏰ 证书到期 TG 预警管理 ===${plain}"
                        
                        # 显示凭证（打码）
                        if [ -f "/etc/velkeep_tg.conf" ]; then
                            source /etc/velkeep_tg.conf 2>/dev/null
                            if [ -n "$GLOBAL_TG_TOKEN" ]; then
                                MASKED_TOKEN="${GLOBAL_TG_TOKEN:0:8}********${GLOBAL_TG_TOKEN: -4}"
                                MASKED_CHAT="${GLOBAL_TG_CHATID:0:3}****${GLOBAL_TG_CHATID: -2}"
                                echo -e "当前 Token : ${green}${MASKED_TOKEN}${plain}\n当前 ChatID: ${green}${MASKED_CHAT}${plain}"
                            else
                                echo -e "${yellow}未配置全局 TG 凭证${plain}"
                            fi
                        else
                            echo -e "${yellow}未配置全局 TG 凭证${plain}"
                        fi

                        if crontab -l 2>/dev/null | grep -q "velkeep_cert_alert.sh"; then
                            echo -e "探针状态  : ${green}已部署 ✅（每天 03:00 检查）${plain}"
                        else
                            echo -e "探针状态  : ${yellow}未部署 ⚠️${plain}"
                        fi

                        echo -e "------------------------------------------------\n  ${green}1.${plain} 部署/重置每日预警探针\n  ${cyan}2.${plain} 手动测试一次（发送测试消息到 TG）\n  ${red}3.${plain} 卸载预警探针\n  ${yellow}0.${plain} 返回"
                        read -p "👉 选 [0-3]: " cert_op

                        case $cert_op in
                            1)
                                if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                                    echo -e "${red}❌ 先去 14 号配置 TG 凭证${plain}"
                                else
                                    cat << 'EOF_CERT' > /usr/local/bin/velkeep_cert_alert.sh
#!/bin/bash
source /etc/velkeep_tg.conf 2>/dev/null
[ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ] && exit 0
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
export TZ="Asia/Taipei"
ACME_BIN=""
[ -f "/root/.acme.sh/acme.sh" ] && ACME_BIN="/root/.acme.sh/acme.sh"
[ -z "$ACME_BIN" ] && [ -f "$HOME/.acme.sh/acme.sh" ] && ACME_BIN="$HOME/.acme.sh/acme.sh"
[ -z "$ACME_BIN" ] && exit 0
ALERT_MSG=""
while read -r line; do
    domain=$(echo "$line" | awk '{print $1}')
    [ -z "$domain" ] && continue
    cert_file=""
    [ -f "/root/.acme.sh/${domain}_ecc/fullchain.cer" ] && cert_file="/root/.acme.sh/${domain}_ecc/fullchain.cer"
    [ -z "$cert_file" ] && [ -f "/root/.acme.sh/${domain}/fullchain.cer" ] && cert_file="/root/.acme.sh/${domain}/fullchain.cer"
    [ -z "$cert_file" ] && continue
    end_date=$(openssl x509 -enddate -noout -in "$cert_file" 2>/dev/null | cut -d= -f2)
    [ -z "$end_date" ] && continue
    end_ts=$(date -d "$end_date" +%s 2>/dev/null)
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
done < <("$ACME_BIN" --list 2>/dev/null | tail -n +2)
[ -z "$ALERT_MSG" ] && exit 0
MSG="🚨 <b>[Velkeep Acme 域名证书到期预警]</b>
主机: <code>$(hostname)</code>
时间: $(date +'%Y-%m-%d %H:%M:%S')
--------------------------------------
以下证书已过期或 7 天内到期：
${ALERT_MSG}
--------------------------------------
⚠️ 查 acme.sh 续签，或面板【21】强制续签！"
curl -s -m 8 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" \
    -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" --data-urlencode "text=$MSG" >/dev/null 2>&1
EOF_CERT
                                    chmod +x /usr/local/bin/velkeep_cert_alert.sh
                                    crontab -l 2>/dev/null | grep -v "velkeep_cert_alert.sh" | crontab -
                                    (crontab -l 2>/dev/null; echo "0 3 * * * /usr/local/bin/velkeep_cert_alert.sh") | crontab -
                                    echo -e "${green}✅ 已部署，每天 03:00 自动检查${plain}"
                                fi
                                read -p "按回车继续..."
                                ;;
                            2)
                                if [ -z "$GLOBAL_TG_TOKEN" ] || [ -z "$GLOBAL_TG_CHATID" ]; then
                                    echo -e "${red}❌ 未配置 TG 凭证${plain}"
                                else
                                    TEST_MSG="🟢 <b>[Velkeep Acme域名证书预警测试]</b>
主机: <code>$(hostname)</code>
时间: $(date +'%Y-%m-%d %H:%M:%S')
--------------------------------------
这是一条手动测试消息。
收到说明预警通道正常。"
                                    curl -s -m 8 -X POST "https://api.telegram.org/bot${GLOBAL_TG_TOKEN}/sendMessage" \
                                        -d "chat_id=${GLOBAL_TG_CHATID}" -d "parse_mode=HTML" \
                                        --data-urlencode "text=$TEST_MSG" >/dev/null 2>&1
                                    echo -e "${green}✅ 测试消息已发送，查 Telegram${plain}"
                                fi
                                read -p "按回车继续..."
                                ;;
                            3)
                                read -p "⚠️ 确认卸载证书预警探针？(y/n): " conf
                                if [[ "${conf,,}" == "y" ]]; then
                                    rm -f /usr/local/bin/velkeep_cert_alert.sh
                                    crontab -l 2>/dev/null | grep -v "velkeep_cert_alert.sh" | crontab -
                                    echo -e "${green}✅ 已卸载${plain}"
                                else
                                    echo -e "${yellow}已取消${plain}"
                                fi
                                read -p "按回车继续..."
                                ;;
                            0) break ;;
                            *) echo -e "${red}无效选择${plain}"; sleep 1 ;;
                        esac
                    done
                    ;;
                0) break ;;
                *) echo -e "${red}无效选择${plain}"; sleep 1 ;;
            esac
        done
        ;;
        
       22)
        while true; do
            echo -e "\n${blue}=== 🧳 备份/子机 ===${plain}\n  ${green}1.${plain} 📦 资产打包 (一次确认)"
            echo -e "  ${cyan}2.${plain} 🤝 加子机 (免密互信)\n  ${purple}3.${plain} 🚀 群发指令\n  ${red}4.${plain} 🗑️ 解散子机"
            echo -e "  ${yellow}0.${plain} 返回\n--------------------------------------------------------"
            read -p "👉 选 [0-4]: " fleet_choice
            
            case $fleet_choice in
                1)
                    echo -e "\n${blue}--- 🧳 资产打包 ---${plain}"
                    MOD_NAMES=(); MOD_PATHS=(); MOD_DEFAULT=()
                    CORE_FOUND=""
                    for dir in /etc/vx_vne /etc/x-ui /etc/3x-ui /etc/s-box /etc/sing-box /usr/local/etc/sing-box /etc/xray /usr/local/etc/xray /etc/mihomo /root/agsbx; do
                        [ -e "$dir" ] && CORE_FOUND="$CORE_FOUND $dir"
                    done
                    [ -n "$CORE_FOUND" ] && MOD_NAMES+=("代理核心配置") && MOD_PATHS+=("${CORE_FOUND# }") && MOD_DEFAULT+=(1)
                    ACME_FOUND=""
                    [ -d "/root/.acme.sh" ] && ACME_FOUND="/root/.acme.sh"
                    [ -d "$HOME/.acme.sh" ] && ACME_FOUND="$HOME/.acme.sh"
                    [ -n "$ACME_FOUND" ] && MOD_NAMES+=("Acme 证书") && MOD_PATHS+=("$ACME_FOUND") && MOD_DEFAULT+=(1)
                    [ -f "/etc/velkeep_tg.conf" ] && MOD_NAMES+=("TG 凭证") && MOD_PATHS+=("/etc/velkeep_tg.conf") && MOD_DEFAULT+=(1)
                    if crontab -l > /root/crontab_backup.txt 2>/dev/null && [ -s /root/crontab_backup.txt ]; then
                        MOD_NAMES+=("定时任务"); MOD_PATHS+=("/root/crontab_backup.txt"); MOD_DEFAULT+=(1)
                    else
                        rm -f /root/crontab_backup.txt
                    fi
                    # 可选资产: 存在才列; 小件默认打, 大件(/opt项目/Docker卷)默认不打, 输编号加入
                    [ -d /etc/nginx ] && MOD_NAMES+=("Nginx 配置") && MOD_PATHS+=("/etc/nginx") && MOD_DEFAULT+=(1)
                    [ -f /usr/local/bin/vx ] && MOD_NAMES+=("vx 程序") && MOD_PATHS+=("/usr/local/bin/vx") && MOD_DEFAULT+=(1)
                    SVC_FOUND=""
                    for svc in /etc/systemd/system/*.service; do
                        [ -f "$svc" ] && [ ! -L "$svc" ] && SVC_FOUND="$SVC_FOUND $svc"
                    done
                    [ -n "$SVC_FOUND" ] && MOD_NAMES+=("自建 systemd 服务") && MOD_PATHS+=("${SVC_FOUND# }") && MOD_DEFAULT+=(1)
                    if [ -d /opt ]; then
                        for proj in /opt/*/; do
                            proj="${proj%/}"
                            [ -d "$proj" ] && MOD_NAMES+=("可选·/opt 项目 $(basename "$proj")") && MOD_PATHS+=("$proj") && MOD_DEFAULT+=(0)
                        done
                    fi
                    [ -d /var/lib/docker/volumes ] && MOD_NAMES+=("可选·Docker 数据卷") && MOD_PATHS+=("/var/lib/docker/volumes") && MOD_DEFAULT+=(0)
                    fmt_size() { awk -v b="$1" 'BEGIN{ if(b>=1073741824) printf "%.1fG",b/1073741824; else if(b>=1048576) printf "%.1fM",b/1048576; else if(b>=1024) printf "%.0fK",b/1024; else printf "%dB",b }'; }
                    TOTAL_BYTES=0
                    if [ ${#MOD_NAMES[@]} -gt 0 ]; then
                        echo -e "${cyan}扫描到的资产，标[默认打]的回车就打包，标[可选]的默认不打：${plain}"
                        for i in "${!MOD_NAMES[@]}"; do
                            sz=$(timeout 15 du -sb ${MOD_PATHS[$i]} 2>/dev/null | awk '{s+=$1} END{print s+0}')
                            fc=$(timeout 15 find ${MOD_PATHS[$i]} -type f 2>/dev/null | wc -l)
                            tag="默认打"; [ "${MOD_DEFAULT[$i]}" = "0" ] && tag="可选·默认不打"
                            note=""; [ "$sz" -gt 47185920 ] && note=" ${red}⚠️ 超45MB，推不了TG(Bot上限50MB)，建议分两次打包或只存本地${plain}"
                            [ "${MOD_DEFAULT[$i]}" = "1" ] && TOTAL_BYTES=$((TOTAL_BYTES+sz))
                            echo -e "  $((i+1)). [${tag}] ${MOD_NAMES[$i]}  $(fmt_size "$sz")  ${fc} 个文件  ${MOD_PATHS[$i]}${note}"
                        done
                        echo -e "  默认项预计: $(fmt_size "$TOTAL_BYTES")（压缩后更小；超45MB推不了TG）"
                    else
                        echo -e "${yellow}没扫到可打包资产，可在下一步加自定义路径。${plain}"
                    fi
                    echo -e "怎么选，看例子：\n  直接回车 = 只打上面标[默认打]的\n  输 8 9 10 = 默认的照打，再加上第 8 9 10 项\n  输 2 = 不打第 2 项，其余默认的照打\n  ${red}输 0 = 返回，不打包${plain}"
                    echo -e -n "${yellow}👉 回车，或输编号（输 0 返回）: ${plain}"; read pack_confirm
                    # 编号分隔符容错: 中文顿号/逗号/分号/空格都当英文逗号
                    pack_confirm="${pack_confirm//、/,}"; pack_confirm="${pack_confirm//，/,}"; pack_confirm="${pack_confirm//；/,}"; pack_confirm="${pack_confirm//;/,}"; pack_confirm="${pack_confirm// /,}"
                    if [ "$pack_confirm" = "0" ]; then
                        rm -f /root/crontab_backup.txt; echo -e "${yellow}已取消。${plain}"; continue
                    fi
                    BACKUP_ITEMS=()
                    for i in "${!MOD_NAMES[@]}"; do
                        sel="${MOD_DEFAULT[$i]}"
                        case ",${pack_confirm// /}," in *",$((i+1)),"*) [ "$sel" = "1" ] && sel=0 || sel=1 ;; esac
                        if [ "$sel" = "1" ]; then BACKUP_ITEMS+=(${MOD_PATHS[$i]}); else echo -e "⏭️  不打 ${MOD_NAMES[$i]}"; fi
                    done
                    # 自定义路径: 记住上次 (/etc/velkeep_backup.conf 一行一个, 无敏感值)
                    LAST_CUSTOM=()
                    [ -f /etc/velkeep_backup.conf ] && mapfile -t LAST_CUSTOM < /etc/velkeep_backup.conf
                    echo -e "${yellow}别把 token/密钥打进包，丢包等于丢钥匙。${plain}"
                    if [ ${#LAST_CUSTOM[@]} -gt 0 ]; then
                        echo -e "上次自定义: ${LAST_CUSTOM[*]}"
                        read -p "👉 还要额外打包哪个目录？回车沿用上次，输新路径改选: " custom_path
                    else
                        read -p "👉 还要额外打包哪个目录？没有就回车跳过: " custom_path
                    fi
                    NEW_CUSTOM=()
                    if [ -z "$custom_path" ] && [ ${#LAST_CUSTOM[@]} -gt 0 ]; then
                        for custom_path in "${LAST_CUSTOM[@]}"; do
                            [ -e "$custom_path" ] && BACKUP_ITEMS+=("$custom_path") && NEW_CUSTOM+=("$custom_path") && echo -e "📦 已加: ${yellow}$custom_path${plain}"
                        done
                    else
                        while [ -n "$custom_path" ]; do
                            if [ ! -e "$custom_path" ]; then
                                echo -e "${red}找不到，已跳过: $custom_path${plain}"
                            elif echo "$custom_path" | grep -qiE 'token|secret|\.key$|id_rsa|id_ed25519|credential'; then
                                echo -e "${red}⚠️ 像 token/密钥文件: $custom_path${plain}"
                                read -p "👉 确定打进包？(y/n) [默认 n]: " confirm_secret
                                if [[ "${confirm_secret,,}" == "y" ]]; then BACKUP_ITEMS+=("$custom_path"); NEW_CUSTOM+=("$custom_path"); echo -e "📦 已加: ${yellow}$custom_path${plain}"; else echo -e "${yellow}已跳过。${plain}"; fi
                            else
                                BACKUP_ITEMS+=("$custom_path"); NEW_CUSTOM+=("$custom_path"); echo -e "📦 已加: ${yellow}$custom_path${plain}"
                            fi
                            read -p "👉 再加一个路径（回车结束）: " custom_path
                        done
                    fi
                    if [ ${#NEW_CUSTOM[@]} -gt 0 ]; then printf '%s\n' "${NEW_CUSTOM[@]}" > /etc/velkeep_backup.conf; chmod 600 /etc/velkeep_backup.conf; fi
                    [ -f /etc/velkeep_backup.conf ] && BACKUP_ITEMS+=("/etc/velkeep_backup.conf")
                    if [ ${#BACKUP_ITEMS[@]} -eq 0 ]; then
                        echo -e "${red}❌ 没东西可打包，已取消。${plain}"; continue
                    fi
                    # 包内清单: 路径+sha256, 恢复先校验
                    MANIFEST="/root/.velkeep_filelist.txt"
                    : > "$MANIFEST"
                    while IFS= read -r -d '' f; do
                        printf '%s\t%s\n' "$(sha256sum < "$f" | cut -d' ' -f1)" "$f" >> "$MANIFEST"
                    done < <(find "${BACKUP_ITEMS[@]}" -type f ! -name '.velkeep_filelist.txt' -print0 2>/dev/null)
                    BACKUP_ITEMS+=("$MANIFEST")
                    read -s -p "🔐 设加密密码（输入不显示；恢复时输同一个，记牢。留空不加密也不能推TG）: " backup_pwd; echo ""
                    BACKUP_FILE="/root/Velkeep_Assets_Backup_$(date +%Y%m%d_%H%M).tar.gz"
                    if ! tar --exclude=/root/Velkeep_Assets_Backup.tar.gz --exclude='/root/Velkeep_Assets_Backup_*.tar.gz*' -czpPf "$BACKUP_FILE" "${BACKUP_ITEMS[@]}"; then
                        echo -e "${red}❌ 打包失败，半成品已删，没删原文件。看上面 tar 报错。${plain}"
                        rm -f "$BACKUP_FILE" "$MANIFEST"; backup_pwd=""; continue
                    fi
                    rm -f "$MANIFEST"; chmod 600 "$BACKUP_FILE" 2>/dev/null
                    if [ -n "$backup_pwd" ]; then
                        if VK_BACKUP_PWD="$backup_pwd" openssl enc -aes-256-cbc -salt -pbkdf2 -pass env:VK_BACKUP_PWD -in "$BACKUP_FILE" -out "$BACKUP_FILE.enc"; then
                            rm -f "$BACKUP_FILE"; BACKUP_FILE="$BACKUP_FILE.enc"; chmod 600 "$BACKUP_FILE" 2>/dev/null
                            echo -e "${green}✅ 已加密，密码是解密唯一钥匙，记牢。${plain}"
                        else
                            echo -e "${red}❌ 加密失败，只保留未加密包。${plain}"; rm -f "$BACKUP_FILE.enc"; backup_pwd=""
                        fi
                    else
                        echo -e "${yellow}⚠️ 未加密：包内可能含 TG 凭证等，妥善存放。${plain}"
                    fi
                    SSH_PORT=$(grep -iE "^Port " /etc/ssh/sshd_config 2>/dev/null | awk '{print $2}'); [ -z "$SSH_PORT" ] && SSH_PORT="22"
                    echo -e "${green}🎉 打包完成: ${cyan}$BACKUP_FILE${plain} ($(fmt_size "$(stat -c %s "$BACKUP_FILE" 2>/dev/null || echo 0)"))"
                    TG_OK=0
                    if [ -f /etc/velkeep_tg.conf ]; then
                        ( source /etc/velkeep_tg.conf; [ -n "$GLOBAL_TG_TOKEN" ] && [ -n "$GLOBAL_TG_CHATID" ] ) && TG_OK=1
                    fi
                    PKG_BYTES=$(stat -c %s "$BACKUP_FILE" 2>/dev/null || echo 0)
                    if [ "$TG_OK" = "1" ] && [ "$PKG_BYTES" -gt 47185920 ]; then
                        echo -e "${red}⚠️ 包 $(fmt_size "$PKG_BYTES") 超过45MB，TG Bot上限50MB，推不了，不硬推。${plain}"
                        read -p "👉 回车只存本地，输 s 看分包办法: " big_choice
                        if [ "$big_choice" = "s" ]; then
                            echo -e "分包: ${green}split -b 40M $BACKUP_FILE $BACKUP_FILE.part-${plain}，分片逐个传；新机合并: ${green}cat $BACKUP_FILE.part-* > $(basename "$BACKUP_FILE")${plain} 再 vk restore。"
                            echo -e "或回22号分两次打包：一次默认小件推TG，大件单独存本地。"
                        fi
                        echo -e "${yellow}包只留本地: $BACKUP_FILE${plain}"
                    elif [ "$TG_OK" = "1" ]; then
                        read -p "👉 推到 TG 保管？(回车推，n 跳过): " send_tg
                        if [[ "${send_tg,,}" != "n" ]]; then
                            if [ -z "$backup_pwd" ]; then
                                echo -e "${red}❌ 没设加密密码，不发明文到 TG。包只留本地。${plain}"
                            else
                                (
                                    source /etc/velkeep_tg.conf
                                    CAPTION="🔐 <b>[Velkeep 加密备份]</b>
主机: <code>$(hostname)</code>
时间: <code>$(date +'%Y-%m-%d %H:%M')</code>
⚠️ <b>下载后用刚设的密码解密</b>"
                                    TG_RESP=$(curl -s -F "chat_id=$GLOBAL_TG_CHATID" -F "document=@$BACKUP_FILE" -F "caption=$CAPTION" -F "parse_mode=HTML" "https://api.telegram.org/bot$GLOBAL_TG_TOKEN/sendDocument")
                                    if echo "$TG_RESP" | grep -q '"ok":true'; then
                                        rm -f "$BACKUP_FILE"; echo 1 > /tmp/.velkeep_tg_pushed
                                        echo -e "${green}✅ TG 推送成功，本地包已清理。去 Bot 对话框查收。${plain}"
                                    else
                                        echo -e "${red}❌ 推送失败：Token/ID 错或连不上 TG API。本地包保留。${plain}"
                                    fi
                                )
                            fi
                        fi
                    fi
                    backup_pwd=""
                    echo -e "\n${yellow}恢复到新机，按顺序做：${plain}"
                    if [ -f /tmp/.velkeep_tg_pushed ]; then
                        rm -f /tmp/.velkeep_tg_pushed
                        echo -e "  1. 电脑 TG 的 Bot 对话里，把包文件下载到电脑"
                        echo -e "  2. 电脑打开 PowerShell，上传到新机（命令在电脑跑，不在服务器跑；下面路径只是例子，按你电脑实际下载位置改，TG下载目录因人而异；端口和IP换新机的）："
                        echo -e "     ${green}scp -P 22 \"D:\\Downloads\\Telegram Desktop\\$(basename "$BACKUP_FILE")\" root@新机IP:/root/${plain}"
                    else
                        echo -e "  1. 电脑打开 PowerShell，把包从本机下载到电脑（命令在电脑跑；旧IP换本机IP）："
                        echo -e "     ${green}scp -P $SSH_PORT root@旧IP:$BACKUP_FILE ./${plain}"
                        echo -e "  2. 再上传到新机（路径按你电脑实际位置改；端口和IP换新机的）："
                        echo -e "     ${green}scp -P 22 $(basename "$BACKUP_FILE") root@新机IP:/root/${plain}"
                    fi
                    echo -e "  3. 新机装面板：${green}bash <(curl -Ls https://raw.githubusercontent.com/VeloxSpace/velkeep/main/install.sh)${plain}"
                    echo -e "  4. 新机执行 ${green}vk restore${plain}，输刚才设的密码，自动解密恢复"
                    ;;
                2)
                    echo -e "\n${blue}--- 🤝 加子机 ---${plain}\n💡 生成密钥写入目标机，不动原 SSH 配置！"
                    
                    read -p "👉 目标子机 IP (回车取消): " target_ip
                    [ -z "$target_ip" ] && continue
                    if [ ! -f ~/.ssh/velkeep_fleet_rsa ]; then
                        echo -e "${yellow}生成子机密钥 (velkeep_fleet_rsa)...${plain}"
                        ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/velkeep_fleet_rsa >/dev/null 2>&1
                        # 父目录/私钥收紧权限
                        chmod 700 ~/.ssh 2>/dev/null
                        chmod 600 ~/.ssh/velkeep_fleet_rsa ~/.ssh/velkeep_fleet_rsa.pub 2>/dev/null
                    fi
                    
                    if [ -n "$target_ip" ]; then
                        read -p "👉 输入目标机 SSH 端口 (默认 22): " target_port
                        [ -z "$target_port" ] && target_port=22
                        
                        echo -e "\n${cyan}连接目标机，yes/no 输 yes，再输 root 密码！${plain}"
                        ssh-copy-id -i ~/.ssh/velkeep_fleet_rsa.pub -p "$target_port" "root@$target_ip"
                        
                        if [ $? -eq 0 ]; then
                            echo "$target_ip:$target_port" >> /root/.velkeep_fleet_nodes.txt
                            sort -u /root/.velkeep_fleet_nodes.txt -o /root/.velkeep_fleet_nodes.txt
                            echo -e "${green}✅ 互信成功 [$target_ip] 已加入子机！${plain}"
                        else
                            echo -e "${red}❌ 互信失败，查 IP/端口/密码。${plain}"
                        fi
                    fi
                    ;;
                3)
                    if [ ! -s /root/.velkeep_fleet_nodes.txt ]; then
                        echo -e "\n${red}⚠️ 还没子机，先用 [选项 2] 添加！${plain}"
                    else
                        echo -e "\n${blue}--- 🚀 群发指令 ---${plain}\n子机列表："
                        awk -F: '{print " - 🟢 IP: "$1" (端口: "$2")"}' /root/.velkeep_fleet_nodes.txt
                        echo -e "${cyan}--------------------------------------------------------${plain}\n💡 如 ${yellow}apt update -y${plain} 或者 ${yellow}reboot${plain}"
                        read -p "👉 输入指令 (回车取消): " fleet_cmd
                        [ -z "$fleet_cmd" ] && continue
                        
                        if [ -n "$fleet_cmd" ]; then
                            echo -e "\n${purple}📡 群发中...${plain}"
                            for node in $(cat /root/.velkeep_fleet_nodes.txt); do
                                ip=$(echo "$node" | cut -d: -f1)
                                port=$(echo "$node" | cut -d: -f2)
                                echo -e "\n${yellow}[$ip] 结果：${plain}"
                                ssh -i ~/.ssh/velkeep_fleet_rsa -o ConnectTimeout=10 -o StrictHostKeyChecking=no -p "$port" "root@$ip" "$fleet_cmd"
                            done
                            echo -e "\n${green}🎉 群发完毕！${plain}"
                        fi
                    fi
                    ;;
                4)
                    echo -e "\n${blue}--- 🗑️ 解散子机 ---${plain}"
                    read -p "⚠️ 删群发名单/子机密钥，确认解散？(y/n): " confirm_disband
                    if [[ "${confirm_disband,,}" == "y" ]]; then
                        rm -f /root/.velkeep_fleet_nodes.txt ~/.ssh/velkeep_fleet_rsa ~/.ssh/velkeep_fleet_rsa.pub
                        echo -e "${green}✅ 子机名单/密钥已删！${plain}"
                    else
                        echo -e "${yellow}已取消。${plain}"
                    fi
                    ;;
                0) break ;;
                *) echo -e "\n${red}❌ 无效输入。${plain}" ;;
            esac
            
            if [[ "$fleet_choice" != "0" ]]; then
                echo ""
                read -p "👉 回车继续..."
            fi
        done
        ;;

     23)
        clear
        echo -e "\n${blue}=== 🔍 Velkeep 全机资产扫描 ===${plain}\n${yellow}只读扫描，不改任何东西...${plain}\n"
        SCAN_P="${VELKEEP_SCAN_PREFIX:-}"

        # 一：端口（TCP/UDP 分开，按进程归组）
        echo -e "${cyan}📡 一：端口监听${plain}\n--------------------------------------------------------"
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
                    scan_out="$scan_out $scan_k(${scan_map[$scan_k]%,})"
                done
                echo -e "  ${scan_proto^^}:$scan_out"
            else
                echo -e "  ${scan_proto^^}: 无监听"
            fi
            unset scan_map
        done

        # 二：常驻服务、定时器、定时任务
        echo -e "\n${cyan}🧬 二：常驻服务与定时任务${plain}\n--------------------------------------------------------"
        IGNORE_SVCS="systemd|ssh|cron|dbus|getty|polkit|rsyslog|network|ufw|kmod|apparmor|user@|modprobe|resolv|auditd|multipath|unattended|rsync|logrotate|cloud-|google-|amazon-|aliyun|qcloud|tat_agent|snapd|lvm2|apport|blk-availability|chrony|netfilter|finalrd|systemd-journald"
        scan_svcs=$(systemctl list-units --type=service --state=active --no-pager 2>/dev/null | awk '{print $1}' | grep '\.service' | grep -vE "$IGNORE_SVCS" | sed 's/\.service$//')
        scan_svc_n=$(printf '%s\n' "$scan_svcs" | grep -c .)
        echo -e "  服务 ${scan_svc_n} 个: $(printf '%s\n' "$scan_svcs" | head -n 14 | paste -sd' ' -)"
        scan_timers=$(systemctl list-timers --no-pager --no-legend 2>/dev/null | awk '{print $(NF-1)}' | grep '\.timer' | sed 's/\.timer$//')
        scan_timer_n=$(printf '%s\n' "$scan_timers" | grep -c .)
        echo -e "  定时器 ${scan_timer_n} 个: $(printf '%s\n' "$scan_timers" | head -n 10 | paste -sd' ' -)"
        scan_cron_n=$(crontab -l 2>/dev/null | grep -cvE '^\s*(#|$)')
        scan_cron_users=$(ls "$SCAN_P/var/spool/cron/crontabs" 2>/dev/null | paste -sd' ' -)
        scan_cron_d=$(ls "$SCAN_P/etc/cron.d" 2>/dev/null | grep -c .)
        echo -e "  定时任务: root ${scan_cron_n:-0} 条 | 用户: ${scan_cron_users:-无} | cron.d ${scan_cron_d:-0} 个文件"

        # 三：Docker
        echo -e "\n${cyan}🐳 三：Docker${plain}\n--------------------------------------------------------"
        if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
            scan_c_run=$(docker ps -q 2>/dev/null | grep -c .)
            scan_c_all=$(docker ps -aq 2>/dev/null | grep -c .)
            scan_img_n=$(docker images -q 2>/dev/null | sort -u | grep -c .)
            scan_vol_n=$(docker volume ls -q 2>/dev/null | grep -c .)
            scan_df=$(docker system df --format '{{.Type}} {{.Size}}' 2>/dev/null | paste -sd' ' -)
            echo -e "  容器 运行 ${scan_c_run}/${scan_c_all} | 镜像 ${scan_img_n} 个 | 卷 ${scan_vol_n} 个"
            [ -n "$scan_df" ] && echo -e "  占用: $scan_df"
            docker ps --format "  📦 {{.Names}} | {{.Image}} | {{.Status}}" 2>/dev/null | head -n 6
        elif command -v docker >/dev/null 2>&1; then
            echo -e "  ⚪ Docker 装了但没在跑。"
        else
            echo -e "  ⚪ 没装 Docker，跳过。"
        fi

        # 四：Nginx 站点
        echo -e "\n${cyan}🌐 四：Nginx 站点${plain}\n--------------------------------------------------------"
        NGINX_DIR="${VELKEEP_NGINX_DIR:-/etc/nginx}"
        if command -v nginx >/dev/null 2>&1; then
            ngx_ver=$(nginx -v 2>&1 | sed 's/.*nginx\///')
            if systemctl is-active --quiet nginx 2>/dev/null || pgrep -x nginx >/dev/null 2>&1; then ngx_stat="运行中 ✅"; else ngx_stat="未运行 ⚠️"; fi
            ngx_ports=$(ss -tlnp 2>/dev/null | grep -i nginx | awk '{print $4}' | awk -F: '{print $NF}' | sort -un | paste -sd, -)
            echo -e "  版本: $ngx_ver | 状态: $ngx_stat | 监听: ${ngx_ports:-无}"
            if nginx -t >/dev/null 2>&1; then echo -e "  配置语法: ✅ 正常"; else echo -e "  配置语法: ❌ 有误，跑 nginx -t 看详情"; fi
            ngx_found=0; ngx_shown=0
            for ngx_f in "$NGINX_DIR"/sites-enabled/* "$NGINX_DIR"/conf.d/*.conf; do
                [ -f "$ngx_f" ] || continue
                ngx_names=$(grep -hE '(^|[[:space:]{])server_name[[:space:]]' "$ngx_f" 2>/dev/null | sed -E 's/.*server_name[[:space:]]+//; s/[;}].*//' | paste -sd' ' -)
                ngx_listen=$(grep -hE '(^|[[:space:]{])listen[[:space:]]' "$ngx_f" 2>/dev/null | sed -E 's/.*listen[[:space:]]+//; s/[[:space:];}].*//' | sort -uV | paste -sd, -)
                [ -n "$ngx_names$ngx_listen" ] || continue
                ngx_found=$((ngx_found+1))
                if [ "$ngx_shown" -lt 6 ]; then
                    printf "  🌍 站点: \033[1;33m%-30s\033[0m | 监听: %s\n" "${ngx_names:-（无域名）}" "${ngx_listen:-无}"
                    ngx_shown=$((ngx_shown+1))
                fi
            done
            [ "$ngx_found" = "0" ] && echo -e "  ⚪ 没找到站点配置。"
            [ "$ngx_found" -gt 6 ] && echo -e "  …共 $ngx_found 个站点，只列前 6 个。"
        else
            echo -e "  ⚪ 没装 Nginx，跳过。"
        fi

        # 五：Git 仓库
        echo -e "\n${cyan}🌿 五：Git 仓库${plain}\n--------------------------------------------------------"
        if command -v git >/dev/null 2>&1; then
            git_repos=$(timeout 10 find ${VELKEEP_GIT_ROOTS:-/root /opt /srv /var/www /home} -maxdepth 4 -name .git -type d -prune 2>/dev/null | head -n 8)
            if [ -n "$git_repos" ]; then
                echo "$git_repos" | while read -r git_d; do
                    repo_dir=$(dirname "$git_d")
                    branch=$(timeout 3 git -C "$repo_dir" branch --show-current 2>/dev/null)
                    [ -n "$branch" ] || branch=$(timeout 3 git -C "$repo_dir" rev-parse --abbrev-ref HEAD 2>/dev/null)
                    last=$(timeout 3 git -C "$repo_dir" log -1 --format='%h %ad' --date=short 2>/dev/null)
                    if [ -n "$(timeout 3 git -C "$repo_dir" status --porcelain 2>/dev/null | head -n 1)" ]; then dirty="有未提交改动 ⚠️"; else dirty="干净 ✅"; fi
                    printf "  🌿 仓库: \033[1;33m%-30s\033[0m | 分支: %s | 最近: %s | %s\n" "$repo_dir" "${branch:-?}" "${last:-无提交}" "$dirty"
                done
            else
                echo -e "  ⚪ 常见位置没找到 Git 仓库。"
            fi
        else
            echo -e "  ⚪ 没装 Git，跳过。"
        fi

        # 六：数据库与数据目录（只报存在与体积）
        echo -e "\n${cyan}🗄️ 六：数据库与数据${plain}\n--------------------------------------------------------"
        scan_db_found=0
        for scan_db in "MySQL/MariaDB:$SCAN_P/var/lib/mysql" "PostgreSQL:$SCAN_P/var/lib/postgresql" "Redis:$SCAN_P/var/lib/redis" "MongoDB:$SCAN_P/var/lib/mongodb"; do
            scan_db_name="${scan_db%%:*}"; scan_db_dir="${scan_db#*:}"
            if [ -d "$scan_db_dir" ]; then
                scan_db_found=1
                echo -e "  $scan_db_name: $scan_db_dir | $(du -sh "$scan_db_dir" 2>/dev/null | awk '{print $1}')"
            fi
        done
        scan_sqlite=$(timeout 8 find ${VELKEEP_GIT_ROOTS:-/root /opt /srv /var/www /home} -maxdepth 4 \( -name '*.db' -o -name '*.sqlite' -o -name '*.sqlite3' \) -type f 2>/dev/null | head -n 6)
        if [ -n "$scan_sqlite" ]; then
            scan_db_found=1
            echo "$scan_sqlite" | while read -r scan_f; do
                echo -e "  SQLite: $scan_f | $(du -h "$scan_f" 2>/dev/null | awk '{print $1}')"
            done
        fi
        [ "$scan_db_found" = "0" ] && echo -e "  ⚪ 没发现数据库数据目录。"

        # 七：账号与密钥（只报数量）
        echo -e "\n${cyan}👤 七：账号与密钥${plain}\n--------------------------------------------------------"
        scan_users=$(awk -F: '($3==0 || $3>=1000) && $7 !~ /(nologin|false)$/ {print $1}' "$SCAN_P/etc/passwd" 2>/dev/null | paste -sd' ' -)
        echo -e "  可登录用户: ${scan_users:-无}"
        scan_keys=0
        for scan_kf in "$SCAN_P/root/.ssh/authorized_keys" "$SCAN_P"/home/*/.ssh/authorized_keys; do
            [ -f "$scan_kf" ] && scan_keys=$((scan_keys + $(grep -c . "$scan_kf" 2>/dev/null)))
        done
        scan_ssh_port=$(sshd -T 2>/dev/null | awk '$1=="port"{print $2; exit}')
        [ -n "$scan_ssh_port" ] || scan_ssh_port=$(grep -hE '^\s*Port\s+' "$SCAN_P/etc/ssh/sshd_config" "$SCAN_P"/etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk '{print $2; exit}')
        scan_ssh_pw=$(sshd -T 2>/dev/null | awk '$1=="passwordauthentication"{print $2; exit}')
        echo -e "  授权公钥: ${scan_keys} 把 | SSH 端口: ${scan_ssh_port:-22} | 密码登录: ${scan_ssh_pw:-未知}"

        # 八：防火墙
        echo -e "\n${cyan}🧱 八：防火墙${plain}\n--------------------------------------------------------"
        scan_fw=""
        if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
            scan_ufw_n=$(ufw status numbered 2>/dev/null | grep -cE '^\[ *[0-9]+\]')
            [ "${scan_ufw_n:-0}" -eq 0 ] && scan_ufw_n=$(ufw status 2>/dev/null | grep -ciE 'allow|deny|reject|limit')
            scan_fw="ufw 管理中 | 规则 ${scan_ufw_n:-0} 条"
        elif systemctl is-active --quiet firewalld 2>/dev/null; then
            scan_fw="firewalld 管理中 | 区域 $(firewall-cmd --get-active-zones 2>/dev/null | grep -cv 'interfaces:')"
        elif command -v nft >/dev/null 2>&1 && [ -n "$(nft list ruleset 2>/dev/null | head -n 1)" ]; then
            scan_fw="nftables 管理中 | 规则行 $(nft list ruleset 2>/dev/null | grep -c .)"
        elif command -v iptables >/dev/null 2>&1 && [ "$(iptables -S 2>/dev/null | grep -vc '^-P')" -gt 0 ]; then
            scan_fw="iptables 管理中 | 规则 $(iptables -S 2>/dev/null | grep -vc '^-P') 条"
        fi
        if [ -n "$scan_fw" ]; then echo -e "  $scan_fw"; else echo -e "  ${red}⚠️ 没测到启用的防火墙。${plain}"; fi

        # 九：磁盘与挂载
        echo -e "\n${cyan}💾 九：磁盘与挂载${plain}\n--------------------------------------------------------"
        df -hP -x tmpfs -x devtmpfs -x overlay 2>/dev/null | tail -n +2 | head -n 6 | while read -r scan_fs scan_size scan_used scan_avail scan_pct scan_mnt; do
            scan_warn=""; [ "${scan_pct%\%}" -ge 85 ] 2>/dev/null && scan_warn=" ${red}⚠️ 快满${plain}"
            echo -e "  $scan_mnt: $scan_used/$scan_size ($scan_pct)$scan_warn"
        done
        scan_inode=$(df -iP -x tmpfs -x devtmpfs -x overlay 2>/dev/null | tail -n +2 | awk '{gsub(/%/,"",$5); if($5>=85) print $6" "$5"%"}' | paste -sd' ' -)
        [ -n "$scan_inode" ] && echo -e "  ${red}⚠️ inode 快满: $scan_inode${plain}"
        scan_swap=$(awk 'NR>1{printf "%s %sMB ", $1, $3/1024}' "$SCAN_P/proc/swaps" 2>/dev/null)
        echo -e "  Swap: ${scan_swap:-无}"

        # 十：备份包、日志与大文件
        echo -e "\n${cyan}💽 十：备份与大文件${plain}\n--------------------------------------------------------"
        scan_bak=$(timeout 8 find ${VELKEEP_GIT_ROOTS:-/root /opt /srv /var/www /home} -maxdepth 3 \( -name '*.tar.gz' -o -name '*.tgz' -o -name '*.enc' -o -name '*.zip' \) -type f 2>/dev/null | head -n 6)
        if [ -n "$scan_bak" ]; then
            echo "$scan_bak" | while read -r scan_f; do
                echo -e "  📦 备份包: $scan_f | $(du -h "$scan_f" 2>/dev/null | awk '{print $1}')"
            done
        else
            echo -e "  ⚪ 常见位置没找到备份包。"
        fi
        [ -d "$SCAN_P/var/log" ] && echo -e "  日志目录: $(du -sh "$SCAN_P/var/log" 2>/dev/null | awk '{print $1}')"
        echo -e "  大文件 Top 8:"
        du -sh ${VELKEEP_BIG_PATHS:-/opt/* /var/www/* /root/* /home/* /usr/local/bin/* /usr/local/etc/* /root/.acme.sh/* /etc/nginx/conf.d/* /etc/x-ui /etc/3x-ui /etc/sing-box /etc/xray /etc/v2ray} 2>/dev/null \
          | grep -vE "google-cloud-ops-agent" \
          | grep -E "^[0-9.]+[KMG]" \
          | sort -rh | head -n 8 | while read size path; do
            printf "  📁 路径: \033[1;33m%-30s\033[0m | ⚖️ 大小: \033[1;31m%s\033[0m\n" "$path" "$size"
        done
        # 十一：证书清单（只看域名与到期，不显示密钥）
        echo -e "\n${cyan}🔐 十一：证书清单${plain}\n--------------------------------------------------------"
        scan_cert_found=0
        scan_acme=""
        [ -f "$SCAN_P/root/.acme.sh/acme.sh" ] && scan_acme="$SCAN_P/root/.acme.sh/acme.sh"
        [ -z "$scan_acme" ] && [ -f "$HOME/.acme.sh/acme.sh" ] && scan_acme="$HOME/.acme.sh/acme.sh"
        if [ -n "$scan_acme" ]; then
            scan_certs=$("$scan_acme" --list 2>/dev/null | awk 'NR>1 && NF>=2 {print "  🔐 "$1" | 续签日 "$NF}')
            if [ -n "$scan_certs" ]; then echo "$scan_certs"; scan_cert_found=1; fi
        fi
        if [ -d "$SCAN_P/etc/letsencrypt/live" ]; then
            for scan_cf in $(timeout 5 find "$SCAN_P/etc/letsencrypt/live" -maxdepth 2 -name cert.pem 2>/dev/null | head -n 10); do
                scan_cd=$(basename "$(dirname "$scan_cf")")
                scan_ce=$(openssl x509 -enddate -noout -in "$scan_cf" 2>/dev/null | cut -d= -f2)
                echo -e "  🔐 $scan_cd | 到期 ${scan_ce:-未知}"; scan_cert_found=1
            done
        fi
        [ "$scan_cert_found" -eq 0 ] && echo -e "  ⚪ 没发现 acme/letsencrypt 证书。"

        # 十二：开机启动项（enabled 服务，非系统项醒目）
        echo -e "\n${cyan}🚀 十二：开机启动项${plain}\n--------------------------------------------------------"
        scan_boot=$(systemctl list-unit-files --type=service --state=enabled --no-pager --no-legend 2>/dev/null | awk '{print $1}' | sed 's/\.service$//')
        scan_boot_n=$(printf '%s\n' "$scan_boot" | grep -c .)
        scan_boot_user=$(printf '%s\n' "$scan_boot" | grep -vE "$IGNORE_SVCS|getty|console|plymouth|keyboard|setvtrgb|haveged|rc-local|containerd|docker|nginx|fail2ban|warp|sing-box|xray|vx-|velkeep|polaris" | grep .)
        echo -e "  开机自启服务 ${scan_boot_n:-0} 个"
        if [ -n "$scan_boot_user" ]; then
            echo -e "  ${yellow}非系统自启（自己装的/陌生项看这里）: $(printf '%s\n' "$scan_boot_user" | head -n 14 | paste -sd' ' -)${plain}"
        else
            echo -e "  非系统自启: 无"
        fi

        echo -e "\n${green}🎉 扫描完毕。${plain}\n💡 ${yellow}去 22 号备份，复制上面路径打包！${plain}"

        echo -e "\n${yellow}------------------------------------------${plain}"
        read -p "👉 回车返回..."
        ;;

       i|I)
            echo -e "\n${blue}=== 🔄 在线升级 ===${plain}"
            UPDATE_URL="https://raw.githubusercontent.com/VeloxSpace/velkeep/main/install.sh?t=$RANDOM"
            OTA_TMP="/tmp/velkeep_update.sh"; OTA_BAK="/tmp/velkeep_panel.bak"
            ota_ok=0
            if curl -fsSL --max-time 15 "$UPDATE_URL" -o "$OTA_TMP" && [[ -s "$OTA_TMP" ]]; then
                # 预检：语法、版本行、关键标记都过才覆盖，坏包不动旧面板
                if bash -n "$OTA_TMP" 2>/dev/null && grep -q 'LOCAL_VERSION="' "$OTA_TMP" && grep -q '/usr/local/bin/vk' "$OTA_TMP"; then
                    sed -i -e '/^vk[[:space:]]*$/d' -e '/^velox[[:space:]]*$/d' "$OTA_TMP"
                    cp -a /usr/local/bin/vk "$OTA_BAK" 2>/dev/null
                    if bash "$OTA_TMP" && bash -n /usr/local/bin/vk 2>/dev/null; then
                        ota_ok=1
                    else
                        echo -e "${red}❌ 新版执行失败，已回滚旧面板。${plain}"
                        [ -f "$OTA_BAK" ] && cp -a "$OTA_BAK" /usr/local/bin/vk && chmod +x /usr/local/bin/vk
                        ln -sf /usr/local/bin/vk /usr/local/bin/velkeep; ln -sf /usr/local/bin/vk /usr/local/bin/velox
                    fi
                else
                    echo -e "${red}❌ 新版校验不过（可能没下完整），旧面板保留未覆盖。${plain}"
                fi
            else
                echo -e "${red}❌ 下载失败，旧面板未动，查网络重试。${plain}"
            fi
            rm -f "$OTA_TMP" "$OTA_BAK"
            if [ "$ota_ok" = "1" ]; then
                echo -e "\n${green}✅ 升级完成，打开新面板...${plain}"; sleep 1
                exec /usr/local/bin/velkeep
            fi
            read -p "👉 回车返回..."
            ;;
            
       U|u)
            echo -e "\n${red}=======================================================${plain}\n${red}                ⚠️ 卸载与删除程序                ${plain}"
            echo -e "${red}=======================================================${plain}\n${yellow}💡 卸载将删面板、监控及面板自己的定时任务。${plain}\n${green}🛡️ 放心：代理核心、Nginx 伪装网页和隧道都不动，只卸面板和监控！${plain}"
            echo -e ""
            
            read -p "👉 确定卸载面板并删监控数据？(y/n): " confirm_uninstall
            if [[ "${confirm_uninstall,,}" == "y" ]]; then
                echo -e "\n${cyan}🚀 开始卸载...${plain}"

                # 1. 卸面板/报警
                echo -n "1. 清理面板/监控/报警脚本... "
                rm -f /usr/local/bin/vk /usr/local/bin/velkeep /usr/local/bin/velox /root/velkeep.sh 2>/dev/null
                # nexttrace 保留
                # 清无服务日志/进程缓存
                rm -f /tmp/velkeep_argo_guerilla.log /tmp/.velkeep_* 2>/dev/null
                rm -f /root/Velkeep_Assets_Backup.tar.gz /root/Velkeep_Assets_Backup.tar.gz.enc /root/crontab_backup.txt 2>/dev/null
                rm -f /usr/local/bin/ssh_tg_alert.sh /usr/local/bin/tg_boot_alert.sh
                rm -f /usr/local/bin/velkeep_pulse_alert.sh /usr/local/bin/velkeep_watchdog.sh /tmp/*_dead.flag
                sed -i '/ssh_tg_alert.sh/d' /etc/profile /etc/bash.bashrc; rm -f /etc/profile.d/velkeep-ssh-alert.sh
                systemctl disable --now tg_boot_alert.service >/dev/null 2>&1
                rm -f /etc/systemd/system/tg_boot_alert.service
                rm -rf /tmp/velkeep_status 2>/dev/null
                systemctl daemon-reload 
                echo -e "[${green}已删${plain}]"

                # 1.5 清 TG 凭证/定时任务
                echo -n "1.5 清全局 TG 凭证/相关定时任务... "
                rm -f /etc/velkeep_tg.conf /usr/local/bin/velkeep_traffic_alert.sh /usr/local/bin/velkeep_cert_alert.sh
                crontab -l 2>/dev/null | grep -vE "velkeep_traffic_alert.sh|velkeep_pulse_alert.sh|velkeep_watchdog.sh|velkeep_cert_alert.sh" | crontab -  # 你自己的 reboot 等定时任务保留
                echo -e "[${green}已清洗${plain}]"

                # 1.6 vnstat 是通用工具且存历史流量，默认保留
                if command -v vnstat >/dev/null 2>&1; then
                    read -p "👉 vnstat/历史流量一并删？(y/n) [默认 n 保留]: " remove_vnstat
                    if [[ "${remove_vnstat,,}" == "y" ]]; then
                        systemctl disable --now vnstat >/dev/null 2>&1
                        $PKG_REMOVE vnstat >/dev/null 2>&1
                        rm -rf /var/lib/vnstat /etc/vnstat.conf
                        echo -e "1.6 vnstat 已删除 [${green}完成${plain}]"
                    else
                        echo -e "1.6 vnstat 与历史流量已保留 [${cyan}跳过${plain}]"
                    fi
                fi

                # 2. 卸载 Bash 防爆破
                echo -n "2. 删 Bash 防爆破/封禁日志... "
                systemctl disable --now velkeep-defender >/dev/null 2>&1
                rm -f /usr/local/bin/velkeep-defender.sh /etc/systemd/system/velkeep-defender.service
                rm -f /tmp/velkeep_ip_counts.txt /var/log/velkeep-defender.log
                systemctl daemon-reload
                echo -e "[${green}已删${plain}]"

                # 3. 销毁子机密钥
                echo -n "3. 删子机互信密钥/名单... "
                rm -f /root/.velkeep_fleet_nodes.txt ~/.ssh/velkeep_fleet_rsa ~/.ssh/velkeep_fleet_rsa.pub
                echo -e "[${green}已删${plain}]"

               # 4. 恢复网络默认参数
               echo -n "4. 抹除网络调优 (TCP/UDP/BBR) 并恢复出厂状态... "
               # 🚀 直接动用通配符，不管未来出了什么版，只要是 velkeep 开头的内核配置，一律删除！
               rm -f /etc/sysctl.d/99-velkeep-*.conf /etc/sysctl.d/99-velox-*.conf /etc/modules-load.d/velkeep-*.conf /etc/modules-load.d/velox-*.conf 2>/dev/null
                sysctl -w net.ipv4.tcp_congestion_control=cubic >/dev/null 2>&1
                sysctl --system > /dev/null 2>&1
                DEFAULT_IF=$(ip route get 8.8.8.8 2>/dev/null | awk '{print $5}' | head -n 1)
                [ -n "$DEFAULT_IF" ] && tc qdisc del dev $DEFAULT_IF root >/dev/null 2>&1
                echo -e "[${green}已删${plain}]"

                # 5. 清 Swap
                if [ -f /swapfile ]; then
                    read -p "👉 测到 /swapfile，一并删？(y/n) [默认 n 保留]: " remove_swap
                    if [[ "${remove_swap,,}" == "y" ]]; then
                        swapoff /swapfile >/dev/null 2>&1
                        rm -f /swapfile
                        sed -i '\|^/swapfile[[:space:]]|d' /etc/fstab
                        echo -e "5. Swap 已删除 [${green}完成${plain}]"
                    else
                        echo -e "5. Swap 已保留 [${cyan}跳过${plain}]"
                    fi
                else
                    echo -e "5. 未发现 /swapfile [${cyan}跳过${plain}]"
                fi

                # 6. 主机名和 /etc/hosts 是你的系统设置，卸载面板不动
                echo -e "6. 主机名与 /etc/hosts 保留原样 [${cyan}跳过${plain}]"

                # 7. Fail2Ban 询问
                if command -v fail2ban-client >/dev/null 2>&1; then
                    echo -e "\n${yellow}⚠️ 测到系统中安装了 Fail2Ban 防御防护。${plain}"
                    read -p "👉 是否一并【卸载】Fail2Ban？(y/n): " remove_f2b
                    if [[ "${remove_f2b,,}" == "y" ]]; then
                        echo -n "全网追剿 Fail2Ban 及其依赖残留... "
                        systemctl disable --now fail2ban >/dev/null 2>&1
                        $PKG_REMOVE fail2ban >/dev/null 2>&1
                        rm -rf /etc/fail2ban
                        echo -e "[${green}已删${plain}]"
                    else
                        echo -e "${cyan}跳过 Fail2Ban 卸载，继续防护。${plain}"
                    fi
                fi

                # 8. 后路：SSH 防护降级询问
                echo -n "8. 检测 SSH 防御状态... "
                if grep -qi "^PasswordAuthentication no" /etc/ssh/sshd_config || [ -f /etc/ssh/sshd_config.d/00-velkeep-sec.conf ] || [ -f /etc/ssh/sshd_config.d/99-velkeep-sec.conf ] || [ -f /etc/ssh/sshd_config.d/99-velox-sec.conf ]; then
                    echo -e "[${yellow}检测显示：密码登录已关${plain}]\n\n${red}🚨 注意：本机已关密码登录。${plain}\n${yellow}卸载后若不慎丢了本地私钥，就永远进不了服务器！${plain}"
                    read -p "👉 重开密码登录作后路？(y/n): " restore_pwd
                    
                   if [[ "${restore_pwd,,}" == "y" ]]; then
                        rm -f /etc/ssh/sshd_config.d/00-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velkeep-sec.conf /etc/ssh/sshd_config.d/99-velox-sec.conf 2>/dev/null
                        sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/g' /etc/ssh/sshd_config
                        systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null
                        echo -e "${green}✅ SSH 密码登录已重开！${plain}"
                    else
                        echo -e "${cyan}🛡️ 密码登录保持关闭。${plain}"
                    fi
                else
                    echo -e "[${green}没关，不用处理${plain}]"
                fi

                # 9. 删废弃公钥
                if [ -s ~/.ssh/authorized_keys ]; then
                    echo -e "\n${purple}🧹 测到残留的 SSH 公钥。${plain}\n${yellow}要重置安全设置可一并清空。${plain}\n⚠️ ${red}警告：清空后免密设备全被踢出！${plain}"
                    read -p "👉 清空 ~/.ssh/authorized_keys？(y/n): " clear_keys
                    if [[ "${clear_keys,,}" == "y" ]]; then
                        > ~/.ssh/authorized_keys
                        echo -e "${green}✅ 锁芯已删除！旧公钥垃圾已清除。${plain}"
                    else
                        echo -e "${cyan}已保留你的公钥配置。${plain}"
                    fi
                fi

                echo -e "\n${green}🎉 卸载完毕，监控数据已清除！${plain}\n${purple}代理资产未动！🚀${plain}\n"
                exit
            else
                echo -e "\n${yellow}已取消卸载，将返回...${plain}"
                sleep 1
            fi
            ;;
      0)   echo -e "\n${green}再见！${plain}\n"; exit ;;
        *) echo -e "\n${red}❌ 输入错误，重输！${plain}"; sleep 1 ;;
    esac
    
    # 修双重回车
    # 只有 1 到 4 基础查询在此暂停，其它模块已自带防闪退暂停
    if [[ "$choice" =~ ^[1-4]$ ]]; then
        echo -e "\n${cyan}回车继续...${plain}"; read
    fi
done
EOF

# velox -> velkeep 旧配置迁移 (幂等: 重复跑不重复生成、不覆盖已有新配置)
# 旧名转新名时，账号名 VeloxSpace 和 @Velox95 保护不动
_mig_rename() { sed -e 's/VeloxSpace/__VELKEEP_KEEP_SPACE__/g' -e 's/Velox95/__VELKEEP_KEEP_95__/g' -e 's/Velox/Velkeep/g' -e 's/velox/velkeep/g' -e 's/__VELKEEP_KEEP_SPACE__/VeloxSpace/g' -e 's/__VELKEEP_KEEP_95__/Velox95/g' "$1"; }
if [ ! -f /etc/velkeep_tg.conf ] && [ -f /etc/velox_tg.conf ]; then
    cp -a /etc/velox_tg.conf /etc/velkeep_tg.conf && chmod 600 /etc/velkeep_tg.conf
    mv /etc/velox_tg.conf /etc/velox_tg.conf.bak
    echo "✅ 已迁移旧 TG 配置 velox_tg.conf -> velkeep_tg.conf (旧文件备份 .bak)"
fi
# 通报脚本: 先按旧脚本生成新脚本 (原时间、流量上限等配置一并保留)，新脚本就位才删旧的
_mig_cron=$(crontab -l 2>/dev/null)
_mig_cron_changed=0
for _mig_name in pulse_alert watchdog traffic_alert cert_alert; do
    _mig_old="/usr/local/bin/velox_${_mig_name}.sh"
    _mig_new="/usr/local/bin/velkeep_${_mig_name}.sh"
    if [ -f "$_mig_old" ] && [ ! -f "$_mig_new" ]; then
        if _mig_rename "$_mig_old" > "${_mig_new}.tmp" && mv "${_mig_new}.tmp" "$_mig_new"; then
            chmod +x "$_mig_new"
            echo "✅ 已迁移旧脚本 velox_${_mig_name}.sh -> velkeep_${_mig_name}.sh (配置保留)"
        else
            rm -f "${_mig_new}.tmp"
            echo "⚠️ velox_${_mig_name}.sh 迁移失败，旧脚本/旧任务保留未动"
        fi
    fi
    if [ -f "$_mig_new" ] && printf '%s\n' "$_mig_cron" | grep -q "velox_${_mig_name}\.sh"; then
        _mig_cron=$(printf '%s\n' "$_mig_cron" | sed "s/velox_${_mig_name}\\.sh/velkeep_${_mig_name}.sh/g")
        _mig_cron_changed=1
        echo "✅ 定时任务已改指 velkeep_${_mig_name}.sh (时间不变)"
    fi
    [ -f "$_mig_new" ] && rm -f "$_mig_old"
    if printf '%s\n' "$_mig_cron" | grep -q "velkeep_${_mig_name}\.sh" && [ ! -f "$_mig_new" ]; then
        echo "⚠️ 有任务指向 velkeep_${_mig_name}.sh 但脚本不存在，在面板重部署这项"
    fi
done
if [ "$_mig_cron_changed" = "1" ]; then
    # 同一通报任务只留一条，防新旧两条重复通报
    printf '%s\n' "$_mig_cron" | awk '{ if ($0 ~ /velkeep_(pulse_alert|watchdog|traffic_alert|cert_alert)\.sh/) { if (seen[$0]++) next } print }' | crontab -
fi
# SSH 登录/开机告警文件名没变，但写死了旧 TG 配置路径，改读新配置
for _mig_f in ssh_tg_alert.sh tg_boot_alert.sh; do
    if [ -f "/usr/local/bin/${_mig_f}" ] && grep -qE "velox_tg\.conf|velox-argo" "/usr/local/bin/${_mig_f}"; then
        if _mig_rename "/usr/local/bin/${_mig_f}" > "/usr/local/bin/${_mig_f}.tmp" && mv "/usr/local/bin/${_mig_f}.tmp" "/usr/local/bin/${_mig_f}"; then
            chmod +x "/usr/local/bin/${_mig_f}"
            echo "✅ ${_mig_f} 已改读新 TG 配置 velkeep_tg.conf"
        else
            rm -f "/usr/local/bin/${_mig_f}.tmp"
            echo "⚠️ ${_mig_f} 改读新配置失败，旧文件保留未动"
        fi
    fi
done
# 已部署报警脚本文案/时区刷新 (只改字符串不动逻辑，备份 .bak 只留一份)
for _mig_f in ssh_tg_alert.sh tg_boot_alert.sh velkeep_pulse_alert.sh velkeep_watchdog.sh velox_pulse_alert.sh velox_watchdog.sh; do
    _mig_p="/usr/local/bin/${_mig_f}"
    _old1="北京""时间"; _old2="Asia/""Shanghai"; _old3="神盾局""警告"; _old4="系统复苏""通知"
    if [ -f "$_mig_p" ] && grep -qE "${_old1}|${_old2}|${_old3}|${_old4}" "$_mig_p"; then
        cp -a "$_mig_p" "${_mig_p}.bak"
        sed -i -e "s/${_old1}/台北时间/g" -e "s#${_old2}#Asia/Taipei#g" -e "s/${_old3}/SSH登录警告/g" -e "s/${_old4}/系统恢复通知/g" "$_mig_p"
        chmod +x "$_mig_p"
        echo "✅ ${_mig_f} 文案/时区已刷新为台北口径 (备份 .bak)"
    fi
done
# 已部署 SSH 登录 hook 双重守卫修复: hook 导出的标记不能传给报警脚本，否则脚本判已触发不发送
if [ -f /etc/profile.d/velkeep-ssh-alert.sh ] && grep -q '^    /usr/local/bin/ssh_tg_alert.sh' /etc/profile.d/velkeep-ssh-alert.sh; then
    cp -a /etc/profile.d/velkeep-ssh-alert.sh /etc/profile.d/velkeep-ssh-alert.sh.bak
    sed -i 's#^    /usr/local/bin/ssh_tg_alert.sh#    env -u TG_ALERT_TRIGGERED /usr/local/bin/ssh_tg_alert.sh#' /etc/profile.d/velkeep-ssh-alert.sh
    echo "✅ SSH 登录报警 hook 已修复 (标记不再传给报警脚本)"
fi
# 子机清单和密钥改名迁移 (同一把钥匙，子机已授权不用重装；旧文件留 .bak)
if [ ! -f /root/.velkeep_fleet_nodes.txt ] && [ -f /root/.velox_fleet_nodes.txt ]; then
    cp -a /root/.velox_fleet_nodes.txt /root/.velkeep_fleet_nodes.txt && mv /root/.velox_fleet_nodes.txt /root/.velox_fleet_nodes.txt.bak
    echo "✅ 子机清单已迁移 .velox_fleet_nodes.txt -> .velkeep_fleet_nodes.txt (旧文件备份 .bak)"
elif [ -f /root/.velkeep_fleet_nodes.txt ] && [ -f /root/.velox_fleet_nodes.txt ]; then
    echo "⚠️ 新旧子机清单都在，未覆盖，旧清单保留: /root/.velox_fleet_nodes.txt"
fi
if [ ! -f ~/.ssh/velkeep_fleet_rsa ] && [ -f ~/.ssh/velox_fleet_rsa ]; then
    cp -a ~/.ssh/velox_fleet_rsa ~/.ssh/velkeep_fleet_rsa && chmod 600 ~/.ssh/velkeep_fleet_rsa && mv ~/.ssh/velox_fleet_rsa ~/.ssh/velox_fleet_rsa.bak && chmod 600 ~/.ssh/velox_fleet_rsa.bak
    [ -f ~/.ssh/velox_fleet_rsa.pub ] && [ ! -f ~/.ssh/velkeep_fleet_rsa.pub ] && cp -a ~/.ssh/velox_fleet_rsa.pub ~/.ssh/velkeep_fleet_rsa.pub && mv ~/.ssh/velox_fleet_rsa.pub ~/.ssh/velox_fleet_rsa.pub.bak
    echo "✅ 子机密钥已迁移 velox_fleet_rsa -> velkeep_fleet_rsa (600，旧文件 .bak)"
elif [ -f ~/.ssh/velkeep_fleet_rsa ] && [ -f ~/.ssh/velox_fleet_rsa ]; then
    echo "⚠️ 新旧子机密钥都在，未覆盖，旧密钥保留: ~/.ssh/velox_fleet_rsa"
fi
# defender/argo 服务: 新服务真启动起来才删旧的，启动失败恢复旧服务，绝不删了回不去
for pair in "velox-defender velkeep-defender" "velox-argo velkeep-argo"; do
    set -- $pair; old_svc="$1"; new_svc="$2"
    if [ -f "/etc/systemd/system/${old_svc}.service" ]; then
        if [ -f "/etc/systemd/system/${new_svc}.service" ]; then
            echo "⚠️ 新服务 ${new_svc} 已存在，旧服务 ${old_svc} 保留，手动确认后再清"
        elif systemctl is-active --quiet "$old_svc" 2>/dev/null; then
            _mig_rename "/etc/systemd/system/${old_svc}.service" > "/etc/systemd/system/${new_svc}.service"
            [ -f "/usr/local/bin/${old_svc}.sh" ] && _mig_rename "/usr/local/bin/${old_svc}.sh" > "/usr/local/bin/${new_svc}.sh" && chmod +x "/usr/local/bin/${new_svc}.sh"
            systemctl daemon-reload 2>/dev/null
            systemctl disable --now "$old_svc" >/dev/null 2>&1
            if systemctl enable --now "$new_svc" >/dev/null 2>&1 && sleep 1 && systemctl is-active --quiet "$new_svc" 2>/dev/null; then
                rm -f "/etc/systemd/system/${old_svc}.service" "/usr/local/bin/${old_svc}.sh"
                systemctl daemon-reload 2>/dev/null
                echo "✅ 旧服务 ${old_svc} 已迁移为 ${new_svc} 并启动"
            else
                systemctl disable --now "$new_svc" >/dev/null 2>&1
                rm -f "/etc/systemd/system/${new_svc}.service" "/usr/local/bin/${new_svc}.sh"
                systemctl daemon-reload 2>/dev/null
                systemctl enable --now "$old_svc" >/dev/null 2>&1
                echo "⚠️ ${new_svc} 启动失败，已恢复旧服务 ${old_svc}，没删旧的"
            fi
        else
            echo "⚠️ 旧服务 ${old_svc} 未运行，保留未动，要用在面板重部署"
        fi
    fi
done
unset _mig_cron _mig_cron_changed _mig_name _mig_old _mig_new _mig_f pair old_svc new_svc
# === 迁移结束 ===

chmod +x /usr/local/bin/vk
ln -sf /usr/local/bin/vk /usr/local/bin/velkeep
ln -sf /usr/local/bin/vk /usr/local/bin/velox
echo -e "\033[1;32m✅ Velkeep V${LOCAL_VERSION} () 部署完毕！输入 vk 欣赏！\033[0m"

# 末尾用 velox 拉起: 旧版升级会删此行防套娃, velox 是指向 vk 的兼容软链, 同一个新面板
velox
