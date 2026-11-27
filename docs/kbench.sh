#!/bin/sh
# =============================================================================
#  KBench - cross-platform server benchmark
#
#  One command on any system (Linux / macOS / FreeBSD / OpenBSD / NetBSD):
#      curl -fsSL https://kangjwme.github.io/kbench/kbench.sh | sh
#      wget -qO-  https://kangjwme.github.io/kbench/kbench.sh | sh
#  With options:
#      curl -fsSL https://kangjwme.github.io/kbench/kbench.sh | sh -s -- -q -o report.html
#
#  This first part is plain POSIX sh: it works under sh, dash, ash (BusyBox),
#  zsh and bash. It finds bash (installing it with the system package manager
#  when missing), extracts the main program to a temp file and runs it.
#  The temp file is deleted when the program exits.
#
#  Environment: KBENCH_LANG=en|zh-tw|zh-cn   KBENCH_YES=1 (no prompts)
# =============================================================================

kb_lang=${KBENCH_LANG:-en}
kb_prev=""
for kb_a in "$@"; do
    case $kb_prev in -L|--lang) kb_lang=$kb_a ;; esac
    case $kb_a in -y|--yes) KBENCH_YES=1 ;; esac
    kb_prev=$kb_a
done

kb_msg() {  # kb_msg <english> <traditional chinese> <simplified chinese>
    case $kb_lang in
        tw|zh-tw|zh_TW*|zh-hant) printf '%s\n' "$2" >&2 ;;
        cn|zh-cn|zh_CN*|zh-hans|zh) printf '%s\n' "$3" >&2 ;;
        *) printf '%s\n' "$1" >&2 ;;
    esac
}

kb_find_bash() {
    for kb_b in /opt/homebrew/bin/bash /usr/local/bin/bash /usr/pkg/bin/bash \
                "$(command -v bash 2>/dev/null)" /bin/bash /usr/bin/bash; do
        if [ -n "$kb_b" ] && [ -x "$kb_b" ]; then printf '%s' "$kb_b"; return 0; fi
    done
    return 1
}

kb_install_bash() {
    if   command -v apk     >/dev/null 2>&1; then set -- apk add --no-cache bash
    elif command -v pkg     >/dev/null 2>&1; then set -- pkg install -y bash
    elif command -v pkg_add >/dev/null 2>&1; then set -- pkg_add -I bash
    elif command -v pkgin   >/dev/null 2>&1; then set -- pkgin -y install bash
    elif command -v apt-get >/dev/null 2>&1; then set -- apt-get install -y bash
    elif command -v dnf     >/dev/null 2>&1; then set -- dnf install -y bash
    elif command -v yum     >/dev/null 2>&1; then set -- yum install -y bash
    elif command -v pacman  >/dev/null 2>&1; then set -- pacman -S --noconfirm bash
    elif command -v zypper  >/dev/null 2>&1; then set -- zypper -n install bash
    elif command -v opkg    >/dev/null 2>&1; then opkg update >/dev/null 2>&1; set -- opkg install bash
    else return 1
    fi
    if [ "$(id -u)" -ne 0 ] && [ -z "${TERMUX_VERSION:-}" ]; then
        if   command -v sudo >/dev/null 2>&1; then set -- sudo "$@"
        elif command -v doas >/dev/null 2>&1; then set -- doas "$@"
        else
            kb_msg "Root privileges are required to install bash." "安裝 bash 需要 root 權限。" "安装 bash 需要 root 权限。"
            return 1
        fi
    fi
    kb_msg "Running: $*" "執行: $*" "执行: $*"
    "$@"
}

if ! KB_BASH=$(kb_find_bash); then
    kb_msg "KBench needs bash, which is not installed on this system." \
           "KBench 需要 bash，但此系統尚未安裝。" \
           "KBench 需要 bash，但此系统尚未安装。"
    kb_ok=${KBENCH_YES:-0}
    if [ "$kb_ok" != 1 ] && ( : </dev/tty ) 2>/dev/null; then
        kb_msg "Install bash with the system package manager now? [y/N]" \
               "要用系統套件管理器安裝 bash 嗎? [y/N]" \
               "要用系统包管理器安装 bash 吗? [y/N]"
        read -r kb_ans </dev/tty
        case $kb_ans in [yY]*) kb_ok=1 ;; esac
    fi
    if [ "$kb_ok" = 1 ] && kb_install_bash && KB_BASH=$(kb_find_bash); then
        :
    else
        kb_msg "Please install bash and run KBench again." "請安裝 bash 後再執行一次 KBench。" "请安装 bash 后再运行一次 KBench。"
        exit 1
    fi
fi

KB_TMP=$(mktemp "${TMPDIR:-/tmp}/kbench.XXXXXX" 2>/dev/null) || KB_TMP="${TMPDIR:-/tmp}/kbench.$$"
cat >"$KB_TMP" <<'__KBENCH_MAIN__'
#!/usr/bin/env bash
# =============================================================================
#  KBench - cross-platform server benchmark (main program)
#  Paged CLI menu / quick & full modes / single tests / HTML report / i18n
#
#  Platforms: Linux (glibc, musl/BusyBox, WSL, Termux), macOS, FreeBSD,
#             OpenBSD, NetBSD.  Compatible with bash 3.2+ (stock macOS bash).
#  Normally started by the POSIX launcher in dist/kbench.sh:
#      curl -fsSL <URL>/kbench.sh | sh
# =============================================================================

VERSION="1.2.0"
PROG="KBench"
set -o pipefail

has() { command -v "$1" >/dev/null 2>&1; }

# UTF-8 locale so ${#str} counts characters (needed for CJK alignment)
for _loc in C.UTF-8 C.utf8 en_US.UTF-8 en_US.utf8 UTF-8; do
    _t=$(LC_ALL=$_loc "$BASH" -c 's="中文"; echo ${#s}' 2>/dev/null)
    if [[ $_t == 2 ]]; then export LC_ALL="$_loc"; break; fi
done
unset _loc _t

# =============================================================================
# i18n - message catalog: key|English|繁體中文|简体中文
#   Values are printf formats: use %s for arguments and %% for a literal %.
#   Stored as plain variables (_Men_key, _Mtw_key, _Mcn_key) - no bash-4 maps.
# =============================================================================
while IFS='|' read -r _k _en _tw _cn; do
    [[ -z $_k || $_k == \#* ]] && continue
    printf -v "_Men_$_k" '%s' "$_en"
    printf -v "_Mtw_$_k" '%s' "$_tw"
    printf -v "_Mcn_$_k" '%s' "$_cn"
done <<'CATALOG'
tagline|Linux server benchmark|Linux 主機檢測腳本|Linux 服务器测试脚本
lang_name|English|繁體中文|简体中文
html_lang|en|zh-Hant|zh-Hans
interrupted|Interrupted|已中斷|已中断
unknown|Unknown|未知|未知
on|on|開|开
off|off|關|关
# ---- test names / descriptions
n_sys|System Info|主機硬體資訊|主机硬件信息
n_net|Network Info|網路資訊|网络信息
n_disk|Disk Usage|硬碟使用資訊|硬盘使用信息
n_speed|Speed Test|網路速度測試|网络速度测试
n_cpu|CPU Benchmark|CPU 跑分|CPU 跑分
n_mem|Memory Test|記憶體實測|内存实测
n_io|Disk I/O|磁碟 IO 測試|磁盘 IO 测试
n_latency|Global Latency|全球延遲測試|全球延迟测试
n_gb|Geekbench 6|Geekbench 6|Geekbench 6
n_ookla|Speedtest (Ookla)|Speedtest (Ookla)|Speedtest (Ookla)
d_sys|CPU model/cores/cache, memory, OS, virtualization, load|CPU 型號/核心/快取、記憶體、系統、虛擬化、負載|CPU 型号/核心/缓存、内存、系统、虚拟化、负载
d_net|Public IPv4/IPv6, ASN, location, NICs, DNS, TCP congestion control|公網 IPv4/IPv6、ASN、地區、網卡、DNS、TCP 擁塞控制|公网 IPv4/IPv6、ASN、地区、网卡、DNS、TCP 拥塞控制
d_disk|Partition usage, physical disks (SSD/HDD), inodes|分割區使用率、實體磁碟 (SSD/HDD)、inode|分区使用率、物理磁盘 (SSD/HDD)、inode
d_speed|Cloudflare multi-thread download/upload, latency, jitter|Cloudflare 多線程下載/上傳、延遲、抖動|Cloudflare 多线程下载/上传、延迟、抖动
d_cpu|sysbench or built-in integer test + OpenSSL crypto throughput|sysbench 或內建整數運算 + OpenSSL 加密吞吐|sysbench 或内置整数运算 + OpenSSL 加密吞吐
d_mem|sysbench or real tmpfs read/write bandwidth|sysbench 或 tmpfs 實際讀寫頻寬|sysbench 或 tmpfs 实际读写带宽
d_io|fio 4K/64K/512K/1M random R/W, or dd sequential|fio 4K/64K/512K/1M 隨機讀寫，或 dd 循序讀寫|fio 4K/64K/512K/1M 随机读写，或 dd 顺序读写
d_latency|TCP connect latency to regional endpoints|到各地區節點的 TCP 連線延遲|到各地区节点的 TCP 连接延迟
d_ookla|Ookla Speedtest CLI: nearest server, latency, download/upload|Ookla Speedtest CLI：最近伺服器、延遲、下載/上傳|Ookla Speedtest CLI：最近服务器、延迟、下载/上传
d_gb|Download & run Geekbench 6 (slow, uploads results)|下載並執行 Geekbench 6 (耗時、會上傳結果)|下载并运行 Geekbench 6 (耗时、会上传结果)
# ---- modes
m_quick|Quick|快速檢測|快速检测
m_full|Full|完整檢測|完整检测
m_custom|Custom|自訂|自定义
# ---- system info
k_host|Hostname|主機名稱|主机名
k_cpu_model|CPU Model|CPU 型號|CPU 型号
k_cpu_cores|CPU Cores|CPU 核心數|CPU 核心数
v_threads|%s threads|%s 執行緒|%s 线程
v_sockets| / %s socket(s)| / %s 插槽| / %s 插槽
v_tpc| / %s thread(s) per core| / 每核 %s 執行緒| / 每核 %s 线程
k_cpu_freq|CPU Frequency|CPU 頻率|CPU 频率
k_cpu_cache|CPU Cache|CPU 快取|CPU 缓存
v_yes|✔ Enabled|✔ 支援|✔ 支持
v_no|✘ Disabled|✘ 不支援|✘ 不支持
v_nested|✔ Enabled (nested virt OK)|✔ 支援 (可巢狀虛擬化)|✔ 支持 (可嵌套虚拟化)
k_mem|Memory|記憶體|内存
v_used_of|%s used / %s total|%s 已用 / %s 總計|%s 已用 / %s 总计
k_swap|Swap|Swap|Swap
v_swap_off|Not enabled|未啟用|未启用
k_os|OS|作業系統|操作系统
k_kernel|Kernel|核心版本|内核版本
k_arch|Architecture|架構|架构
k_virt|Virtualization|虛擬化|虚拟化
v_dedicated|None (bare metal / dedicated)|無 (實體機 / 獨立伺服器)|无 (物理机 / 独立服务器)
v_unknown_hv|VM (unknown hypervisor)|VM (未知 hypervisor)|VM (未知 hypervisor)
k_uptime|Uptime|開機時間|运行时间
v_uptime|%s days, %s hours, %s min|%s 天 %s 小時 %s 分|%s 天 %s 小时 %s 分
k_load|Load Average|系統負載|系统负载
# ---- network info
w_nocurl|curl not found, skipping public IP info|找不到 curl，略過公網資訊|找不到 curl，跳过公网信息
k_ipv4|Public IPv4|公網 IPv4|公网 IPv4
k_ipv6|Public IPv6|公網 IPv6|公网 IPv6
v_noconn|✘ No connectivity|✘ 無連線|✘ 无连接
k_asn|ASN / ISP|ASN / 業者|ASN / 运营商
k_geo|Location|地理位置|地理位置
k_cfcolo|Cloudflare PoP|Cloudflare 節點|Cloudflare 节点
k_tcp|TCP Congestion|TCP 擁塞控制|TCP 拥塞控制
k_dns|DNS Servers|DNS 伺服器|DNS 服务器
k_route|Default Interface|預設路由網卡|默认路由网卡
th_iface|Interface|網卡|网卡
th_state|State|狀態|状态
th_mtu|MTU|MTU|MTU
th_addr|Address|位址|地址
# ---- disk usage
th_fs|Filesystem|檔案系統|文件系统
th_type|Type|類型|类型
th_size|Size|容量|容量
th_used|Used|已用|已用
th_avail|Avail|可用|可用
th_pct|Use%%|使用%%|使用%%
th_mount|Mounted on|掛載點|挂载点
k_disk_total|Local disks total|本機磁碟合計|本机磁盘合计
k_inode|Root inodes|根目錄 inode|根目录 inode
th_disk|Disk|實體磁碟|物理磁盘
th_model|Model|型號|型号
v_hdd|HDD/virtual|HDD/虛擬|HDD/虚拟
# ---- speed test
sec_speed|Speed Test (Cloudflare, %s threads)|網路速度測試 (Cloudflare, %s 線程)|网络速度测试 (Cloudflare, %s 线程)
w_need_curl|curl is required|需要 curl|需要 curl
k_result|Result|結果|结果
v_skipped|Skipped|略過|跳过
k_status|Status|狀態|状态
v_cf_fail|✘ Cannot reach speed.cloudflare.com|✘ 無法連線至 speed.cloudflare.com|✘ 无法连接 speed.cloudflare.com
k_latency|Latency (TCP)|延遲 (TCP)|延迟 (TCP)
k_jitter|Jitter|抖動|抖动
sp_dl|Testing download (%ss)...|下載測試中 (%ss)...|下载测试中 (%ss)...
sp_ul|Testing upload (%ss)...|上傳測試中 (%ss)...|上传测试中 (%ss)...
k_dl|Download|下載速度|下载速度
k_ul|Upload|上傳速度|上传速度
nt_speed|Note: HTTP speed depends on the Cloudflare PoP and thread count; for reference only|註: HTTP 測速受 Cloudflare 節點與線程數影響，數值僅供參考|注: HTTP 测速受 Cloudflare 节点与线程数影响，数值仅供参考
n_proxy|⚠ HTTP(S) proxy detected; latency/speed may reflect the proxy, not this host|⚠ 偵測到 HTTP(S) 代理設定，延遲與速度可能是到代理伺服器的數值|⚠ 检测到 HTTP(S) 代理设置，延迟与速度可能是到代理服务器的数值
# ---- CPU
i_no_sysbench|sysbench not found, using built-in integer test (install sysbench for comparable scores)|未安裝 sysbench，使用內建整數運算測試 (安裝 sysbench 可得到可比較分數)|未安装 sysbench，使用内置整数运算测试 (安装 sysbench 可获得可比较分数)
sp_single|Single-core test...|單核測試中...|单核测试中...
sp_multi|%s-core test...|%s 核測試中...|%s 核测试中...
sp_sysbench|Running sysbench...|sysbench 測試中...|sysbench 测试中...
k_sb_single|sysbench 1 thread|sysbench 單核|sysbench 单核
k_sb_multi|sysbench %s threads|sysbench %s 核|sysbench %s 核
k_bi_single|Built-in 1 core|內建單核分數|内置单核分数
k_bi_multi|Built-in %s cores|內建 %s 核分數|内置 %s 核分数
v_eff|%s  (scaling %s)|%s  (效率 %s)|%s  (效率 %s)
n_bi|Built-in score = prime trial-division work per second ×1000; compare only across the same script version|內建分數 = 每秒完成的質數試除工作量 ×1000，僅適合同一腳本版本間比較|内置分数 = 每秒完成的质数试除工作量 ×1000，仅适合同一脚本版本间比较
sp_ossl|OpenSSL test...|OpenSSL 測試中...|OpenSSL 测试中...
k_aes1|AES-256-GCM 1 core|AES-256-GCM 單核|AES-256-GCM 单核
k_sha1|SHA-256 1 core|SHA-256 單核|SHA-256 单核
k_aesn|AES-256-GCM %s cores|AES-256-GCM %s 核|AES-256-GCM %s 核
# ---- memory
k_sb_w|sysbench write|sysbench 寫入|sysbench 写入
k_sb_r|sysbench read|sysbench 讀取|sysbench 读取
k_tmpfs_w|tmpfs write (%sMB)|tmpfs 寫入 (%sMB)|tmpfs 写入 (%sMB)
k_tmpfs_r|tmpfs read (%sMB)|tmpfs 讀取 (%sMB)|tmpfs 读取 (%sMB)
k_memcpy|Kernel memory copy|核心記憶體複製|内核内存复制
w_shm_low|/dev/shm or available memory too small, skipping tmpfs test|/dev/shm 或可用記憶體不足，略過 tmpfs 測試|/dev/shm 或可用内存不足，跳过 tmpfs 测试
w_no_shm|No writable /dev/shm|找不到可寫入的 /dev/shm|找不到可写入的 /dev/shm
nt_mem|sysbench not installed; tmpfs test measures write/read bandwidth of really allocated memory (single thread)|未安裝 sysbench；tmpfs 測試反映實際配置記憶體後的寫入/讀取頻寬 (單執行緒)|未安装 sysbench；tmpfs 测试反映实际分配内存后的写入/读取带宽 (单线程)
# ---- disk I/O
sec_io|Disk I/O (dir: %s)|磁碟 IO 測試 (目錄: %s)|磁盘 IO 测试 (目录: %s)
w_io_space|Less than 600MB free, skipping|可用空間不足 600MB，略過|可用空间不足 600MB，跳过
th_bs|Block|區塊|块大小
th_read|Read (IOPS)|讀取 (IOPS)|读取 (IOPS)
th_write|Write (IOPS)|寫入 (IOPS)|写入 (IOPS)
th_total|Total (IOPS)|合計 (IOPS)|合计 (IOPS)
sp_fio|fio %s running...|fio %s 測試中...|fio %s 测试中...
v_failed|Failed|失敗|失败
n_fio|fio random R/W 50/50, iodepth=64, 2 jobs|fio 隨機讀寫 50/50, iodepth=64, 2 jobs|fio 随机读写 50/50, iodepth=64, 2 jobs
i_no_fio|fio not found, using dd sequential R/W (512MB × 3 runs, averaged)|未安裝 fio，改用 dd 循序讀寫 (每次 512MB，跑 3 次取平均)|未安装 fio，改用 dd 顺序读写 (每次 512MB，跑 3 次取平均)
sp_dd|dd run %s...|dd 第 %s 次...|dd 第 %s 次...
k_run|Run %s|第 %s 次|第 %s 次
v_wr|write %s / read %s|寫 %s / 讀 %s|写 %s / 读 %s
k_avg_w|Average write|平均寫入|平均写入
k_avg_r|Average read|平均讀取|平均读取
nt_io|Install fio for 4K random IOPS (closer to real workloads)|安裝 fio 可取得 4K 隨機讀寫 IOPS (較能反映實際使用)|安装 fio 可获得 4K 随机读写 IOPS (更能反映实际使用)
# ---- latency
sec_latency|Global Latency (TCP connect, best of 3)|全球延遲測試 (TCP 連線, 3 次取最佳)|全球延迟测试 (TCP 连接, 3 次取最佳)
th_node|Node|節點|节点
th_host|Host|主機|主机
th_lat|Latency|延遲|延迟
v_timeout|Timeout|逾時|超时
sp_latency|Measuring latency...|延遲測試中...|延迟测试中...
loc_taipei|Taipei (HiNet)|台北 (HiNet)|台北 (HiNet)
loc_tokyo|Tokyo (Vultr)|東京 (Vultr)|东京 (Vultr)
loc_sg|Singapore (Vultr)|新加坡 (Vultr)|新加坡 (Vultr)
loc_fra|Frankfurt (Vultr)|法蘭克福 (Vultr)|法兰克福 (Vultr)
loc_lon|London (Vultr)|倫敦 (Vultr)|伦敦 (Vultr)
loc_fre|US West, San Jose (Vultr)|美西 San Jose (Vultr)|美西 San Jose (Vultr)
loc_nwk|US East, New Jersey (Vultr)|美東 New Jersey (Vultr)|美东 New Jersey (Vultr)
# ---- geekbench
v_arch_unsup|Unsupported architecture %s|不支援的架構 %s|不支持的架构 %s
w_gb_mem|Less than 1GB RAM; Geekbench may fail or be OOM-killed|記憶體低於 1GB，Geekbench 可能失敗或被 OOM|内存低于 1GB，Geekbench 可能失败或被 OOM
sp_gb_dl|Downloading %s ...|下載 %s ...|下载 %s ...
v_dl_fail|Download failed (%s)|下載失敗 (%s)|下载失败 (%s)
n_gb_ver|Set KBENCH_GB_VERSION to choose another version|可用環境變數 KBENCH_GB_VERSION 指定版本|可用环境变量 KBENCH_GB_VERSION 指定版本
sp_gb_run|Running Geekbench (about 5-10 min)...|Geekbench 執行中 (約 5~10 分鐘)...|Geekbench 运行中 (约 5~10 分钟)...
k_gb_single|Single-core score|單核分數|单核分数
k_gb_multi|Multi-core score|多核分數|多核分数
k_gb_url|Result URL|結果網址|结果网址
v_ok_unsup|No Ookla speedtest binary for this platform; install speedtest or speedtest-cli|此平台沒有 Ookla speedtest 程式，請自行安裝 speedtest 或 speedtest-cli|此平台没有 Ookla speedtest 程序，请自行安装 speedtest 或 speedtest-cli
sp_ok_run|Running Ookla speedtest...|Ookla speedtest 測試中...|Ookla speedtest 测试中...
k_server|Server|伺服器|服务器
k_ok_url|Result URL|結果網址|结果网址
v_ok_fail|Speedtest failed or returned no data|Speedtest 失敗或沒有回傳資料|Speedtest 失败或没有返回数据
v_gb_nourl|Not available (Geekbench server may not have responded)|未取得 (Geekbench 伺服器可能未回應)|未获取 (Geekbench 服务器可能未响应)
# ---- HTML report
html_title|Server Benchmark Report|主機檢測報告|服务器测试报告
html_host|Host|主機|主机
html_mode|Mode|模式|模式
html_time|Generated|產生時間|生成时间
# ---- run / pager
r_info|Mode: %s · Tests: %s · %s|模式: %s ・ 項目: %s ・ %s|模式: %s ・ 项目: %s ・ %s
r_done|✔ Done in %s s|✔ 完成，耗時 %s 秒|✔ 完成，耗时 %s 秒
r_html|✔ HTML report: %s|✔ HTML 報告: %s|✔ HTML 报告: %s
r_view|[Enter] View results page by page  [q] Back to menu|[Enter] 以分頁檢視結果  [q] 返回主選單|[Enter] 分页查看结果  [q] 返回主菜单
pg_title|Results|結果檢視|结果查看
pg_page|Page %s/%s|第 %s/%s 頁|第 %s/%s 页
pg_help|[←/p] Prev  [→/n] Next  [1-9] Jump  [a] All  [h] Export HTML  [q] Back|[←/p] 上一頁  [→/n] 下一頁  [1-9] 跳頁  [a] 全部  [h] 匯出 HTML  [q] 返回|[←/p] 上一页  [→/n] 下一页  [1-9] 跳页  [a] 全部  [h] 导出 HTML  [q] 返回
pg_file|Output file [%s]: |輸出檔名 [%s]: |输出文件名 [%s]:
pg_saved|✔ Saved %s|✔ 已輸出 %s|✔ 已输出 %s
anykey|Press any key to return...|按任意鍵返回...|按任意键返回...
# ---- menus
tab_main|Main|主選單|主菜单
tab_custom|Custom|自訂項目|自定义项目
tab_settings|Settings|設定|设置
st_line|HTML: %s · Mask IP: %s · I/O dir: %s · Lang: %s|HTML 輸出: %s ・ 遮蔽 IP: %s ・ IO 目錄: %s ・ 語言: %s|HTML 输出: %s ・ 隐藏 IP: %s ・ IO 目录: %s ・ 语言: %s
mm_quick|System + network + disk usage + speed test (~30 s)|硬體資訊 + 網路資訊 + 硬碟使用 + 網速 (約 30 秒)|硬件信息 + 网络信息 + 硬盘使用 + 网速 (约 30 秒)
mm_full|Everything except the optional tests: system, network, IP quality, unlock, speed, iperf3, CPU, memory, disk I/O, latency, China routes (~5-8 min)|除選用項目外全部執行：系統、網路、IP 品質、解鎖、測速、iperf3、CPU、記憶體、磁碟 IO、延遲、三網路由 (約 5~8 分鐘)|除可选项目外全部运行：系统、网络、IP 质量、解锁、测速、iperf3、CPU、内存、磁盘 IO、延迟、三网路由 (约 5~8 分钟)
mm_custom|Pick individual tests|自行勾選要執行的單項測試|自行勾选要执行的单项测试
mm_settings|HTML output, IP masking, test dir, language|HTML 輸出、IP 遮蔽、測試目錄、語言|HTML 输出、IP 隐藏、测试目录、语言
mm_view|View last results|檢視上次結果|查看上次结果
mm_quit|Quit|離開|退出
mm_prompt|Select (Tab/→ next tab): |請選擇 (Tab/→ 切換分頁): |请选择 (Tab/→ 切换分页):
tag_quick|quick|快速|快速
tag_full|full|完整|完整
tag_opt|optional|選用|可选
cu_help|Type test numbers to toggle (e.g. 1 3 12)  [a] all  [c] clear  [r/Enter] run  [b] back|輸入項目編號切換 (例如 1 3 12)  [a] 全選  [c] 清除  [r/Enter] 執行  [b] 返回|输入项目编号切换 (例如 1 3 12)  [a] 全选  [c] 清除  [r/Enter] 运行  [b] 返回
back|[b] Back |[b] 返回 |[b] 返回
se_html|HTML output|HTML 輸出|HTML 输出
se_mask|Mask public IP|遮蔽公網 IP|隐藏公网 IP
se_iodir|Disk I/O directory|磁碟 IO 目錄|磁盘 IO 目录
se_speed|Speed test|網速測試|网速测试
se_speed_v|%s s × %s threads|%s 秒 × %s 線程|%s 秒 × %s 线程
se_lang|Language|語言|语言
se_fname|File name [%s]: |檔名 [%s]: |文件名 [%s]:
se_dir|Directory: |目錄: |目录:
se_secs|Seconds (3-30): |秒數 (3-30): |秒数 (3-30):
se_threads|Threads (1-16): |線程 (1-16): |线程 (1-16):
# ---- CLI
e_arg|Unknown option: %s|未知參數: %s|未知参数: %s
e_test|Unknown test: %s (see -l)|未知測試項目: %s (用 -l 查看)|未知测试项目: %s (用 -l 查看)
e_lang|Unsupported language: %s (use en, zh-tw, zh-cn)|不支援的語言: %s (可用 en, zh-tw, zh-cn)|不支持的语言: %s (可用 en, zh-tw, zh-cn)
e_nontty|Non-interactive shell: use -q, -f or -t|非互動環境，請使用 -q / -f / -t 參數|非交互环境，请使用 -q / -f / -t 参数
u_usage|Usage: bash kbench.sh [options]|用法: bash kbench.sh [選項]|用法: bash kbench.sh [选项]
u_none|(no options)        open the interactive paged menu|(無參數)            開啟互動式分頁選單|(无参数)            打开交互式分页菜单
u_q|-q, --quick         quick check (%s)|-q, --quick         快速檢測 (%s)|-q, --quick         快速检测 (%s)
u_f|-f, --full          full benchmark (%s)|-f, --full          完整檢測 (%s)|-f, --full          完整检测 (%s)
u_t|-t, --tests LIST    run selected tests, comma separated, e.g. -t cpu,mem,io|-t, --tests LIST    只執行指定項目，以逗號分隔，例: -t cpu,mem,io|-t, --tests LIST    只运行指定项目，以逗号分隔，例: -t cpu,mem,io
u_o|-o, --html FILE     also write an HTML report|-o, --html FILE     同時輸出 HTML 報告|-o, --html FILE     同时输出 HTML 报告
u_m|-m, --mask          mask public IPs in the output|-m, --mask          遮蔽輸出中的公網 IP|-m, --mask          隐藏输出中的公网 IP
u_d|-d, --dir DIR       directory for the disk I/O test (default: current)|-d, --dir DIR       磁碟 IO 測試目錄 (預設目前目錄)|-d, --dir DIR       磁盘 IO 测试目录 (默认当前目录)
u_L|-L, --lang LANG     UI language: en, zh-tw, zh-cn (or env KBENCH_LANG)|-L, --lang LANG     介面語言: en, zh-tw, zh-cn (或環境變數 KBENCH_LANG)|-L, --lang LANG     界面语言: en, zh-tw, zh-cn (或环境变量 KBENCH_LANG)
u_n|-n, --no-pager      don't open the paged viewer after running|-n, --no-pager      跑完不進入分頁檢視|-n, --no-pager      运行后不进入分页查看
u_l|-l, --list          list all tests|-l, --list          列出所有測試項目|-l, --list          列出所有测试项目
u_h|-h, --help          show this help|-h, --help          顯示說明|-h, --help          显示帮助
# ---- platform / dependencies
k_env|Environment|執行環境|运行环境
k_pkg|Package Manager|套件管理器|包管理器
plat_line|Platform: %s · Tools: %s|平台: %s ・ 工具: %s|平台: %s ・ 工具: %s
w_no_tmpfs|No tmpfs (/dev/shm) on this OS; running the kernel memory copy test only|此作業系統沒有 tmpfs (/dev/shm)，僅執行核心記憶體複製測試|此操作系统没有 tmpfs (/dev/shm)，仅运行内核内存复制测试
nt_io_cache|Read speed may include the OS page cache on this platform|此平台的讀取速度可能包含系統快取|此平台的读取速度可能包含系统缓存
v_gb_linux|The Geekbench CLI test is only supported on Linux|Geekbench CLI 測試僅支援 Linux|Geekbench CLI 测试仅支持 Linux
e_os|Unsupported OS: %s (supported: Linux, macOS, FreeBSD, OpenBSD, NetBSD)|不支援的作業系統: %s (支援 Linux、macOS、FreeBSD、OpenBSD、NetBSD)|不支持的操作系统: %s (支持 Linux、macOS、FreeBSD、OpenBSD、NetBSD)
se_deps|Install bench tools|安裝測試工具|安装测试工具
se_deps_v|curl / sysbench / fio / smartmontools / iperf3 / traceroute via %s|透過 %s 安裝 curl / sysbench / fio / smartmontools / iperf3 / traceroute|通过 %s 安装 curl / sysbench / fio / smartmontools / iperf3 / traceroute
dp_none|All optional tools are already installed|所有選用工具都已安裝|所有可选工具都已安装
dp_nopm|No supported package manager found. Please install manually: %s|找不到支援的套件管理器，請手動安裝: %s|找不到支持的包管理器，请手动安装: %s
dp_noroot|Root privileges are required (run as root, or install sudo / doas)|需要 root 權限 (請以 root 執行，或安裝 sudo / doas)|需要 root 权限 (请以 root 运行，或安装 sudo / doas)
dp_confirm|Missing tools: %s. Install them with %s? [y/N] |缺少工具: %s，要用 %s 安裝嗎? [y/N] |缺少工具: %s，要用 %s 安装吗? [y/N] 
dp_installing|Installing %s...|安裝 %s 中...|安装 %s 中...
dp_auto|Missing tools: %s. Install temporarily with %s (removed when KBench exits)? [Y/n] |缺少工具: %s，要用 %s 暫時安裝嗎 (KBench 結束時自動移除)? [Y/n] |缺少工具: %s，要用 %s 临时安装吗 (KBench 退出时自动移除)? [Y/n] 
dp_hint|Missing tools: %s (run with -y to install them automatically, or -i to keep them)|缺少工具: %s (加 -y 可自動安裝，加 -i 則永久安裝)|缺少工具: %s (加 -y 可自动安装，加 -i 则永久安装)
dp_removing|Removing temporary tools: %s|移除暫時安裝的工具: %s|移除临时安装的工具: %s
dp_rm_fail|Could not remove automatically (no privileges). Remove manually: %s|無法自動移除 (沒有權限)，請手動移除: %s|无法自动移除 (没有权限)，请手动移除: %s
th_smart_w|Written|總寫入|总写入
th_smart_r|Read|總讀取|总读取
th_poh|Power-on|通電時數|通电时长
nt_smart_hint|Install smartmontools (-i, or answer Y when asked) to show total bytes written/read and power-on hours|安裝 smartmontools 後可顯示總讀寫量與使用時長 (加 -i，或在詢問時回答 Y)|安装 smartmontools 后可显示总读写量与使用时长 (加 -i，或在询问时回答 Y)
nt_smart_none|SMART data unavailable (virtual disk, RAID controller, USB bridge or missing root permission)|無法讀取 SMART (虛擬磁碟、RAID 卡、USB 外接盒或沒有 root 權限)|无法读取 SMART (虚拟磁盘、RAID 卡、USB 外接盒或没有 root 权限)
dp_ok|✔ Installed %s|✔ 已安裝 %s|✔ 已安装 %s
dp_fail|✘ Could not install %s (not in the default repositories?)|✘ 無法安裝 %s (預設套件庫可能沒有)|✘ 无法安装 %s (默认软件源可能没有)
u_i|-i, --install-deps  permanently install curl / sysbench / fio / smartmontools / iperf3 / traceroute|-i, --install-deps  永久安裝 curl / sysbench / fio / smartmontools / iperf3 / traceroute|-i, --install-deps  永久安装 curl / sysbench / fio / smartmontools / iperf3 / traceroute
u_k|-k, --keep-deps     keep tools that KBench installed itself (default: remove on exit)|-k, --keep-deps     保留 KBench 自動安裝的工具 (預設結束時移除)|-k, --keep-deps     保留 KBench 自动安装的工具 (默认退出时移除)
u_nd|    --no-deps       never install missing tools automatically|    --no-deps       不要自動安裝缺少的工具|    --no-deps       不要自动安装缺少的工具
u_y|-y, --yes           answer yes to install prompts|-y, --yes           安裝提示一律回答 yes|-y, --yes           安装提示一律回答 yes
none|none|無|无
n_ipq|IP Quality|IP 品質|IP 质量
n_unlock|Streaming & AI Unlock|串流與 AI 解鎖|流媒体与 AI 解锁
n_route|China Routes|三網回程路由|三网回程路由
n_multi|Multi-region Download|多地區下載|多地区下载
n_iperf|iperf3 Bandwidth|iperf3 頻寬|iperf3 带宽
d_ipq|IP type/risk flags, rDNS, BGP prefix, Google CAPTCHA, DNSBL blacklists, outbound mail ports|IP 類型/風險標記、反向解析、BGP 前綴、Google 驗證碼、DNSBL 黑名單、郵件埠連通性|IP 类型/风险标记、反向解析、BGP 前缀、Google 验证码、DNSBL 黑名单、邮件端口连通性
d_unlock|Netflix, YouTube Premium, ChatGPT, Claude, Gemini, Bilibili, Steam region|Netflix、YouTube Premium、ChatGPT、Claude、Gemini、嗶哩嗶哩、Steam 地區|Netflix、YouTube Premium、ChatGPT、Claude、Gemini、哔哩哔哩、Steam 地区
d_route|Latency + traceroute AS path to China Telecom/Unicom/Mobile (CN2, 9929, CMIN2 detection)|到電信/聯通/移動的延遲與路由 AS 路徑 (辨識 CN2、9929、CMIN2)|到电信/联通/移动的延迟与路由 AS 路径 (识别 CN2、9929、CMIN2)
d_multi|Single-connection download from Vultr, Hetzner and OVH regions (bench.sh style)|從 Vultr、Hetzner、OVH 各地區單線程下載 (類似 bench.sh)|从 Vultr、Hetzner、OVH 各地区单线程下载 (类似 bench.sh)
d_iperf|iperf3 upload/download against public servers worldwide (YABS style)|對全球公開 iperf3 伺服器測上傳/下載 (類似 YABS)|对全球公开 iperf3 服务器测上传/下载 (类似 YABS)
k_iptype|IP type|IP 類型|IP 类型
v_ip_hosting|Datacenter / hosting|資料中心 / 主機代管|数据中心 / 主机托管
v_ip_mobile|Mobile network|行動網路|移动网络
v_ip_proxy|Proxy / VPN flagged|被標記為代理 / VPN|被标记为代理 / VPN
v_ip_res|Residential / business|住宅 / 商業寬頻|住宅 / 商业宽带
k_rdns|Reverse DNS|反向解析|反向解析
k_bgp|BGP prefix|BGP 前綴|BGP 前缀
k_gsearch|Google Search|Google 搜尋|Google 搜索
v_g_ok|✔ Normal|✔ 正常|✔ 正常
v_g_captcha|✘ CAPTCHA required (IP flagged)|✘ 要求驗證碼 (IP 被標記)|✘ 要求验证码 (IP 被标记)
k_dnsbl|DNSBL blacklists|DNSBL 黑名單|DNSBL 黑名单
v_dnsbl_clean|✔ Not listed (%s lists checked)|✔ 未被列入 (檢查 %s 個清單)|✔ 未被列入 (检查 %s 个列表)
v_dnsbl_listed|✘ Listed on: %s|✘ 被列入: %s|✘ 被列入: %s
nt_dnsbl_ref|Query refused by %s (public resolver blocked), not counted|%s 拒絕查詢 (公用解析器被擋)，未計入|%s 拒绝查询 (公用解析器被挡)，未计入
sp_dnsbl|Checking DNS blacklists...|檢查 DNS 黑名單中...|检查 DNS 黑名单中...
sp_mail|Probing mail ports...|檢測郵件埠中...|检测邮件端口中...
th_provider|Provider|服務商|服务商
v_mail_ok|✔ Open|✔ 通|✔ 通
v_mail_no|✘ Blocked|✘ 不通|✘ 不通
nt_mail|Outbound TCP connect to the providers' mail servers; many hosts block port 25|測試對外連到各服務商郵件伺服器的 TCP 連線，許多主機商會封鎖 25 埠|测试对外连到各服务商邮件服务器的 TCP 连接，许多主机商会封锁 25 端口
th_service|Service|服務|服务
th_status|Status|狀態|状态
th_region|Region / detail|地區 / 說明|地区 / 说明
v_unlocked|✔ Unlocked|✔ 解鎖|✔ 解锁
v_blocked|✘ Blocked|✘ 封鎖|✘ 封锁
v_partial|◐ Partial|◐ 部分|◐ 部分
v_unknown2|? Unknown|? 未知|? 未知
v_nf_full|Full library|完整片庫|完整片库
v_nf_none|Originals only / restricted|僅自製劇或受限|仅自制剧或受限
sp_unlock|Probing streaming and AI services...|檢測串流與 AI 服務中...|检测流媒体与 AI 服务中...
nt_unlock|Heuristic probes of each service's public endpoints; results can change when services update|依各服務公開端點判斷，服務更新後結果可能改變|依各服务公开端点判断，服务更新后结果可能改变
w_no_traceroute|traceroute not found, route analysis skipped (install it with -i)|找不到 traceroute，略過路由分析 (可用 -i 安裝)|找不到 traceroute，略过路由分析 (可用 -i 安装)
sp_route|Probing routes to China (parallel)...|探測到中國的路由中 (平行)...|探测到中国的路由中 (并行)...
th_target|Target|目標|目标
th_loss|Loss|遺失|丢包
th_routecls|Line type|線路類型|线路类型
th_aspath|AS path|AS 路徑|AS 路径
c_ct|China Telecom|中國電信|中国电信
c_cu|China Unicom|中國聯通|中国联通
c_cm|China Mobile|中國移動|中国移动
city_bj|Beijing|北京|北京
city_sh|Shanghai|上海|上海
city_gz|Guangzhou|廣州|广州
nt_route|Traceroute from this server towards China; the line type is judged from the first China-side AS on the visible path. ICMP may be filtered at the destination|從本機往中國的 traceroute，線路類型依路徑上第一個中國側 AS 判斷；目的地可能封鎖 ICMP|从本机往中国的 traceroute，线路类型依路径上第一个中国侧 AS 判断；目的地可能封锁 ICMP
th_loc|Location|地點|地点
th_dl|Download|下載|下载
th_up|Upload|上傳|上传
sp_multi|Downloading from %s...|從 %s 下載中...|从 %s 下载中...
nt_multi|Single connection, first 30 MB, at most 8 s per location; distant locations are latency-bound|單一連線、前 30 MB、每地點最多 8 秒；遠距離節點受延遲限制|单一连接、前 30 MB、每地点最多 8 秒；远距离节点受延迟限制
w_no_iperf|iperf3 not found, test skipped (install it with -i)|找不到 iperf3，略過測試 (可用 -i 安裝)|找不到 iperf3，略过测试 (可用 -i 安装)
sp_iperf|iperf3 %s...|iperf3 %s 測試中...|iperf3 %s 测试中...
nt_iperf|iperf3 -P 4, 5 s per direction against public servers; a busy server may fail or be slow|iperf3 -P 4，每方向 5 秒，公開伺服器忙碌時可能失敗或偏慢|iperf3 -P 4，每方向 5 秒，公开服务器忙碌时可能失败或偏慢
u_j|-j, --json FILE     export results as JSON|-j, --json FILE     將結果匯出成 JSON|-j, --json FILE     将结果导出为 JSON
r_json|JSON export: %s|JSON 匯出: %s|JSON 导出: %s
CATALOG
unset _k _en _tw _cn

LANG_CODE=en
LANGS=(en tw cn)
lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
set_lang() {  # en / zh-tw / zh_TW / zh-hant / tw / zh-cn / zh_CN / zh-hans / cn
    case "$(lc "$1")" in
        en|en_*|en-*|english)                       LANG_CODE=en ;;
        tw|zh-tw|zh_tw*|zh-hant|zh_hk*|zh-hk|hant) LANG_CODE=tw ;;
        cn|zh-cn|zh_cn*|zh-hans|zh_sg*|zh|hans)    LANG_CODE=cn ;;
        *) return 1 ;;
    esac
}
# L key [args...] -> translated string (falls back to English, then the key)
L() {
    local _v="_M${LANG_CODE}_$1" _f
    _f=${!_v}
    if [[ -z $_f ]]; then _v="_Men_$1"; _f=${!_v}; fi
    [[ -z $_f ]] && _f=$1
    shift
    # shellcheck disable=SC2059
    printf -- "$_f" "$@"
}
[[ -n ${KBENCH_LANG:-} ]] && set_lang "$KBENCH_LANG"

# -----------------------------------------------------------------------------
# Test registry & options
# -----------------------------------------------------------------------------
TEST_IDS=(sys net ipq unlock disk speed multi iperf cpu mem io latency route ookla gb)
QUICK_SET=(sys net disk speed)
FULL_SET=(sys net ipq unlock disk speed multi iperf cpu mem io latency route)

HTML_OUT=""
MASK_IP=0
INTERACTIVE=1
PAGER=1
ASSUME_YES=0
JSON_OUT=""
KEEP_DEPS=0
NO_DEPS=0
DEPS_PRIV=""
DEPS_NEW=()
MODE_KEY="m_custom"
SPEED_TIME=8
SPEED_THREADS=4
CF_BASE="https://speed.cloudflare.com"
GB_VERSION="${KBENCH_GB_VERSION:-6.4.0}"
PICKED=" "

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/kbench.XXXXXX" 2>/dev/null)" || { WORKDIR="${TMPDIR:-/tmp}/kbench.$$"; mkdir -p "$WORKDIR"; }
RESULT_FILE="$WORKDIR/results.tsv"
: >"$RESULT_FILE"
cleanup() {
    deps_cleanup
    rm -rf "$WORKDIR"
    # the launcher extracts this program to a temp file: leave no trace
    [[ -n ${KBENCH_SELF:-} && -f $KBENCH_SELF && $KBENCH_SELF == */kbench.* ]] && rm -f "$KBENCH_SELF"
    [[ -t 2 ]] && printf '\033[?25h' >&2
    return 0
}
trap cleanup EXIT
trap 'echo; L interrupted; echo; exit 130' INT TERM HUP

# -----------------------------------------------------------------------------
# Look & generic helpers
# -----------------------------------------------------------------------------
if [[ -t 1 ]]; then
    C_RST=$'\033[0m'; C_B=$'\033[1m'; C_DIM=$'\033[2m'; C_REV=$'\033[7m'
    C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YLW=$'\033[33m'; C_BLU=$'\033[34m'; C_CYN=$'\033[36m'; C_MAG=$'\033[35m'
else
    C_RST=""; C_B=""; C_DIM=""; C_REV=""; C_RED=""; C_GRN=""; C_YLW=""; C_BLU=""; C_CYN=""; C_MAG=""
fi
LINE_W=72

hr()    { printf '%s\n' "${C_DIM}$(printf '%*s' "$LINE_W" '' | tr ' ' "${1:--}")${C_RST}"; }
info()  { printf ' %s›%s %s\n' "$C_CYN" "$C_RST" "$*"; }
warn()  { printf ' %s!%s %s\n' "$C_YLW" "$C_RST" "$*"; }
cls()   { [[ -t 1 ]] || return 0; clear 2>/dev/null || printf '\033[H\033[2J'; }

# display width (CJK = 2 columns)
dwidth() { local s="$1" na="${1//[ -~]/}"; echo $(( ${#s} + ${#na} )); }
pad() { local s="$1" w="$2" d; d=$(dwidth "$s"); printf '%s%*s' "$s" $(( w > d ? w - d : 0 )) ''; }

# high-resolution clock: bash 5 builtin > GNU date > perl > python > seconds
if [[ -n ${EPOCHREALTIME:-} ]]; then
    now() { local t=$EPOCHREALTIME; echo "${t/,/.}"; }
elif [[ $(date +%N 2>/dev/null) =~ ^[0-9]+$ ]]; then
    now() { date +%s.%N; }
elif has perl; then
    now() { perl -MTime::HiRes=time -e 'printf "%.6f\n", time'; }
elif has python3; then
    now() { python3 -c 'import time; print("%.6f" % time.time())'; }
else
    now() { date +%s; }
fi
elapsed() { awk -v a="$1" -v b="$(now)" 'BEGIN{printf "%.3f", b-a}'; }

cpu_count() {
    local n
    n=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null)
    [[ $n =~ ^[0-9]+$ ]] || n=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null)
    [[ $n =~ ^[0-9]+$ ]] && (( n > 0 )) || n=$(sysctl -n hw.ncpu 2>/dev/null)
    [[ $n =~ ^[0-9]+$ ]] && (( n > 0 )) || n=1
    echo "$n"
}
arch_bits() {
    local b; b=$(getconf LONG_BIT 2>/dev/null)
    if [[ -z $b ]]; then case $(uname -m) in *64*|s390x) b=64 ;; *) b=32 ;; esac; fi
    echo "$b"
}
sc() { sysctl -n "$1" 2>/dev/null; }
host_name() { hostname 2>/dev/null || uname -n; }

human_bytes() {
    awk -v b="$1" 'BEGIN{split("B KiB MiB GiB TiB PiB",u," ");i=1;while(b>=1024&&i<6){b/=1024;i++}printf (i==1?"%d %s":"%.2f %s"),b,u[i]}'
}
hsize() {  # compact: 252.4G
    awk -v b="$1" 'BEGIN{split("B K M G T P",u," ");i=1;while(b>=1024&&i<6){b/=1024;i++}printf ((b>=100||i==1)?"%.0f%s":"%.1f%s"),b,u[i]}'
}
human_speed() { awk -v b="$1" 'BEGIN{m=b*8/1000000; if(m>=1000) printf "%.2f Gbps",m/1000; else printf "%.2f Mbps",m}'; }
human_rate()  { awk -v b="$1" 'BEGIN{m=b/1000000; if(m>=1000) printf "%.2f GB/s",m/1000; else printf "%.1f MB/s",m}'; }

json_get() { sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\{0,1\}\([^\",}]*\)\"\{0,1\}.*/\1/p" | head -n1; }

mask_ip() {
    local ip="$1"
    [[ $MASK_IP -eq 0 || -z $ip ]] && { echo "$ip"; return; }
    if [[ $ip == *:* ]]; then echo "$(echo "$ip" | cut -d: -f1-2):****:****"
    else echo "$(echo "$ip" | cut -d. -f1-2).*.*"; fi
}
mask_text() {  # mask every IPv4 / global IPv6 inside a string
    [[ $MASK_IP -eq 0 ]] && { printf '%s' "$1"; return; }
    printf '%s' "$1" | sed -E -e 's/([0-9]+\.[0-9]+)\.[0-9]+\.[0-9]+/\1.*.*/g' \
                            -e 's/(^|[ ])([0-9a-fA-F]{1,4}:[0-9a-fA-F]{1,4}):[0-9a-fA-F:]+/\1\2:****/g'
}

spinner_run() {  # spinner_run "message" cmd... ; spinner goes to stderr so stdout can be captured
    local msg="$1"; shift
    "$@" &
    local pid=$! i=0 s='|/-\'
    if [[ -t 2 ]]; then
        printf '\033[?25l' >&2
        while kill -0 "$pid" 2>/dev/null; do
            printf '\r %s%s%s %s ' "$C_MAG" "${s:$((i++ % 4)):1}" "$C_RST" "$msg" >&2; sleep 0.15
        done
        printf '\r%*s\r' $(( $(dwidth "$msg") + 6 )) '' >&2
        printf '\033[?25h' >&2
    fi
    wait "$pid"
}

# rate_of BYTES cmd... -> bytes/s (fails when cmd fails)
rate_of() {
    local b="$1" s e; shift
    s=$(now); "$@" >/dev/null 2>&1 || return 1; e=$(elapsed "$s")
    awk -v b="$b" -v e="$e" 'BEGIN{if(e<=0)e=0.001; printf "%.0f", b/e}'
}

# -----------------------------------------------------------------------------
# Terminal input (works with `curl | sh`: keys come from /dev/tty)
# -----------------------------------------------------------------------------
TTY_OK=0
( : </dev/tty ) 2>/dev/null && TTY_OK=1
tty_read() {
    local k
    if (( TTY_OK )); then IFS= read -rsn1 k </dev/tty; else IFS= read -rsn1 k; fi
    printf '%s' "$k"
}
tty_line() {
    local l
    if (( TTY_OK )); then IFS= read -r l </dev/tty; else IFS= read -r l; fi
    printf '%s' "$l"
}

# =============================================================================
# Platform detection (the OS adaptation layer)
# =============================================================================
OS_TYPE="" OS_NAME="" OS_FAMILY="" OS_ENV="" PKG_MGR="" DD_GNU=0 DD_SYNC=()

osr() { sed -n "s/^$1=//p" /etc/os-release 2>/dev/null | tr -d '"' | head -n1; }

detect_platform() {
    case $(uname -s) in
        Linux)  OS_TYPE=linux ;;
        Darwin) OS_TYPE=darwin ;;
        FreeBSD|OpenBSD|NetBSD|DragonFly) OS_TYPE=bsd ;;
        *) OS_TYPE=other ;;
    esac
    local envs=() id like
    case $OS_TYPE in
        linux)
            OS_NAME=$(osr PRETTY_NAME); [[ -z $OS_NAME ]] && OS_NAME="Linux $(uname -r)"
            id=$(osr ID); like=$(osr ID_LIKE)
            case " $id $like " in
                *" debian "*|*" ubuntu "*)              OS_FAMILY=debian ;;
                *" rhel "*|*" fedora "*|*" centos "*)   OS_FAMILY=rhel ;;
                *" alpine "*)                           OS_FAMILY=alpine ;;
                *" arch "*)                             OS_FAMILY=arch ;;
                *" suse "*|*" opensuse "*)              OS_FAMILY=suse ;;
                *) OS_FAMILY=${id:-linux} ;;
            esac
            grep -qi microsoft /proc/version 2>/dev/null && envs+=("WSL")
            if [[ -n ${TERMUX_VERSION:-} || ${PREFIX:-} == *com.termux* ]]; then
                envs+=("Termux"); OS_NAME="Android (Termux)"; OS_FAMILY=termux
            fi
            ;;
        darwin)
            OS_NAME="macOS $(sw_vers -productVersion 2>/dev/null)"; OS_FAMILY=darwin ;;
        bsd)
            if has freebsd-version; then OS_NAME="FreeBSD $(freebsd-version 2>/dev/null)"
            else OS_NAME="$(uname -s) $(uname -r)"; fi
            OS_FAMILY=bsd ;;
    esac
    if df --help 2>&1 | grep -qi busybox || readlink "$(command -v df 2>/dev/null)" 2>/dev/null | grep -q busybox; then
        envs+=("BusyBox")
    fi
    OS_ENV="${envs[*]}"

    local pm
    case $OS_TYPE in
        linux)  for pm in apt-get dnf yum apk pacman zypper xbps-install emerge opkg; do has "$pm" && { PKG_MGR=$pm; break; }; done ;;
        darwin) for pm in brew port; do has "$pm" && { PKG_MGR=$pm; break; }; done ;;
        bsd)    for pm in pkg pkg_add pkgin; do has "$pm" && { PKG_MGR=$pm; break; }; done ;;
    esac
    [[ $OS_FAMILY == termux ]] && has pkg && PKG_MGR=pkg

    # dd flavours: GNU (fdatasync, iflag=direct), BusyBox (fsync), BSD/macOS (neither)
    if dd --version 2>&1 | grep -q GNU; then DD_GNU=1; DD_SYNC=(conv=fdatasync)
    elif [[ $OS_ENV == *BusyBox* ]]; then DD_SYNC=(conv=fsync)
    fi
}
pkg_label() { local p=${PKG_MGR:-}; p=${p/apt-get/apt}; p=${p/xbps-install/xbps}; printf '%s' "${p:-$(L none)}"; }
tools_line() {
    local t out=""
    for t in curl sysbench fio smartctl iperf3 traceroute; do
        if has "$t"; then out+="$t ${C_GRN}✔${C_RST}${C_DIM} "; else out+="$t ${C_RED}✘${C_RST}${C_DIM} "; fi
    done
    printf '%s' "$out"
}
platform_label() { printf '%s (%s%s) · %s' "$OS_NAME" "$OS_TYPE" "${OS_ENV:+, $OS_ENV}" "$(pkg_label)"; }

# -----------------------------------------------------------------------------
# Optional tool installation through the native package manager
# -----------------------------------------------------------------------------
missing_tools() { local t out=""; for t in curl sysbench fio smartctl iperf3 traceroute; do has "$t" || out+="$t "; done; printf '%s' "${out% }"; }

pkg_install() {  # pkg_install <priv-cmd|""> <package>
    local priv=$1 p=$2
    case $PKG_MGR in
        apt-get) $priv env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$p" ;;
        dnf|yum) $priv "$PKG_MGR" install -y -q "$p" ;;
        apk)     $priv apk add --no-cache -q "$p" ;;
        pacman)  $priv pacman -S --noconfirm --needed "$p" ;;
        zypper)  $priv zypper -n -q install "$p" ;;
        xbps-install) $priv xbps-install -y "$p" ;;
        opkg)    $priv opkg install "$p" ;;
        emerge)  $priv emerge --quiet "$p" ;;
        brew)    brew install -q "$p" ;;
        port)    $priv port -N install "$p" ;;
        pkg)     $priv pkg install -y "$p" ;;
        pkg_add) $priv pkg_add -I "$p" ;;
        pkgin)   $priv pkgin -y install "$p" ;;
        *) return 1 ;;
    esac >/dev/null 2>&1
}

pkg_remove() {  # pkg_remove <priv-cmd|""> <package>
    case $PKG_MGR in
        apt-get) $1 env DEBIAN_FRONTEND=noninteractive apt-get remove -y -qq "$2" ;;
        dnf|yum) $1 "$PKG_MGR" remove -y -q "$2" ;;
        apk)     $1 apk del -q "$2" ;;
        pacman)  $1 pacman -R --noconfirm "$2" ;;
        zypper)  $1 zypper -n -q remove "$2" ;;
        xbps-install) $1 xbps-remove -y "$2" ;;
        opkg)    $1 opkg remove "$2" ;;
        emerge)  $1 emerge --quiet --unmerge "$2" ;;
        brew)    brew uninstall "$2" ;;
        port)    $1 port -N uninstall "$2" ;;
        pkg)     $1 pkg delete -y "$2" ;;
        pkg_add) $1 pkg_delete "$2" ;;
        pkgin)   $1 pkgin -y remove "$2" ;;
        *) return 1 ;;
    esac >/dev/null 2>&1
}

tool_pkg() { case $1 in smartctl) printf 'smartmontools' ;; *) printf '%s' "$1" ;; esac; }

# privileges: Homebrew and Termux must NOT run as root
deps_priv() {
    DEPS_PRIV=""
    if [[ $PKG_MGR != brew && $OS_FAMILY != termux && $(id -u) -ne 0 ]]; then
        if has sudo; then DEPS_PRIV=sudo; sudo -v || return 1
        elif has doas; then DEPS_PRIV=doas
        else warn "$(L dp_noroot)"; return 1; fi
    fi
    return 0
}

# deps_install <ephemeral 0|1> tool...   (ephemeral tools are removed again on exit)
deps_install() {
    local eph=$1 t; shift
    deps_priv || return 1
    case $PKG_MGR in
        apt-get) $DEPS_PRIV apt-get update -qq >/dev/null 2>&1 ;;
        dnf|yum) [[ $OS_FAMILY == rhel && $(osr ID) != fedora ]] && $DEPS_PRIV "$PKG_MGR" install -y -q epel-release >/dev/null 2>&1 ;;
        pacman)  $DEPS_PRIV pacman -Sy --noconfirm >/dev/null 2>&1 ;;
        opkg)    $DEPS_PRIV opkg update >/dev/null 2>&1 ;;
    esac
    for t in "$@"; do
        if spinner_run "$(L dp_installing "$t")" pkg_install "$DEPS_PRIV" "$(tool_pkg "$t")" && { hash -r; has "$t"; }; then
            printf '  %s%s%s\n' "$C_GRN" "$(L dp_ok "$t")" "$C_RST"
            (( eph )) && DEPS_NEW+=("$t")
        else
            printf '  %s%s%s\n' "$C_YLW" "$(L dp_fail "$t")" "$C_RST"
        fi
    done
    hash -r
    return 0
}

# explicit install (-i / menu): permanent
install_deps() {  # install_deps [yes]
    local miss
    miss=$(missing_tools)
    if [[ -z $miss ]]; then info "$(L dp_none)"; return 0; fi
    if [[ -z $PKG_MGR ]]; then warn "$(L dp_nopm "$miss")"; return 1; fi
    if [[ ${1:-} != yes && $ASSUME_YES -ne 1 ]]; then
        printf '\n  %s' "$(L dp_confirm "$miss" "$(pkg_label)")"
        [[ $(tty_read) == [yY] ]] || { echo; return 1; }
        echo
    fi
    # shellcheck disable=SC2086
    deps_install 0 $miss
}

# Is a SMART-capable (non-virtual) physical disk present?
smart_wanted() {
    [[ -f /.dockerenv || -f /run/.containerenv ]] && return 1
    disk_rows | awk -F'\t' '$1!~/^(vd|xvd)/ && $4!~/QEMU|VBOX|VMware|Virtual|Msft|PersistentDisk|Elastic Block|Xen|Amazon/{f=1} END{exit !f}'
}

# tools the selected tests would like to use but are missing
need_tools() {
    local id t out=""
    for id in "$@"; do
        local want=""
        case $id in
            net|speed|latency|ookla|gb|ipq|unlock|multi) want=curl ;;
            cpu|mem) want=sysbench ;;
            io) want=fio ;;
            disk) smart_wanted && want=smartctl ;;
            route) want="curl traceroute" ;;
            iperf) want="curl iperf3" ;;
        esac
        for t in $want; do
            has "$t" || [[ " $out " == *" $t "* ]] || out+="$t "
        done
    done
    printf '%s' "${out% }"
}

# before a run: offer to install missing tools temporarily (removed on exit)
auto_deps() {
    (( NO_DEPS )) && return 0
    local miss; miss=$(need_tools "$@")
    [[ -z $miss ]] && return 0
    [[ -z $PKG_MGR ]] && return 0
    if (( ! ASSUME_YES )); then
        if (( ! TTY_OK )); then warn "$(L dp_hint "$miss")"; return 0; fi
        printf '\n  %s' "$(L dp_auto "$miss" "$(pkg_label)")"
        [[ $(tty_read) != [nN] ]] || { echo; return 0; }
        echo
    fi
    # shellcheck disable=SC2086
    deps_install 1 $miss
}

# on exit: remove what this run installed (unless --keep-deps)
deps_cleanup() {
    (( ${#DEPS_NEW[@]} )) || return 0
    (( KEEP_DEPS )) && { DEPS_NEW=(); return 0; }
    local t list="${DEPS_NEW[*]}"
    DEPS_NEW=()
    printf '\n  %s%s%s\n' "$C_DIM" "$(L dp_removing "$list")" "$C_RST" >&2
    local priv=$DEPS_PRIV
    if [[ -n $priv ]]; then priv="$priv -n"; $priv true >/dev/null 2>&1 || { warn "$(L dp_rm_fail "$list")" >&2; return 0; }; fi
    for t in $list; do pkg_remove "$priv" "$(tool_pkg "$t")" </dev/null || warn "$(L dp_rm_fail "$t")" >&2; done
    return 0
}

proxy_note() {
    [[ -n "${https_proxy:-}${HTTPS_PROXY:-}${http_proxy:-}${HTTP_PROXY:-}" ]] && note "$(L n_proxy)"
    return 0
}

# -----------------------------------------------------------------------------
# Result store (TSV): type \t section \t fields...
#   S=section  K=key/value  W=column widths  H=table header  R=table row  N=note
# -----------------------------------------------------------------------------
CUR_SEC=""
clean() { local v="${1//$'\t'/ }"; v="${v//$'\n'/ }"; printf '%s' "$v"; }

sec() {
    CUR_SEC="$1"
    printf 'S\t%s\t%s\n' "$1" "$(clean "$2")" >>"$RESULT_FILE"
    echo; printf ' %s%s▌ %s%s\n' "$C_B" "$C_BLU" "$2" "$C_RST"; hr
}
kv() {
    local k="$1" v="${2:-N/A}" c="${3:-}"
    printf 'K\t%s\t%s\t%s\n' "$CUR_SEC" "$(clean "$k")" "$(clean "$v")" >>"$RESULT_FILE"
    printf '  %s : %s%s%s\n' "$(pad "$k" 20)" "$c" "$v" "${c:+$C_RST}"
}
note() {
    printf 'N\t%s\t%s\n' "$CUR_SEC" "$(clean "$1")" >>"$RESULT_FILE"
    printf '  %s%s%s\n' "$C_DIM" "$1" "$C_RST"
}
TBL_W=()
tbl_head() {  # tbl_head "w1,w2,..." col1 col2 ...
    IFS=',' read -r -a TBL_W <<<"$1"
    printf 'W\t%s\t%s\n' "$CUR_SEC" "$1" >>"$RESULT_FILE"; shift
    local line="H"$'\t'"$CUR_SEC" i=0 out="  " c
    for c in "$@"; do line+=$'\t'"$(clean "$c")"; out+="$(pad "$c" "${TBL_W[i]:-10}") "; i=$((i+1)); done
    printf '%s\n' "$line" >>"$RESULT_FILE"
    printf '%s%s%s\n' "$C_B" "$out" "$C_RST"
}
tbl_row() {
    local line="R"$'\t'"$CUR_SEC" i=0 out="  " c
    for c in "$@"; do c=${c:--}; line+=$'\t'"$(clean "$c")"; out+="$(pad "$c" "${TBL_W[i]:-10}") "; i=$((i+1)); done
    printf '%s\n' "$line" >>"$RESULT_FILE"
    printf '%s\n' "$out"
}

# =============================================================================
# Test 1: System info  (collectors per OS fill the S_* variables)
# =============================================================================
detect_virt_linux() {
    local v=""
    has systemd-detect-virt && v=$(systemd-detect-virt 2>/dev/null)
    if [[ -z $v || $v == none ]]; then
        if [[ -f /.dockerenv ]]; then v="docker"
        elif [[ -f /run/.containerenv ]]; then v="podman"
        elif grep -qa 'container=lxc' /proc/1/environ 2>/dev/null; then v="lxc"
        elif grep -q '^flags.* hypervisor' /proc/cpuinfo 2>/dev/null; then v="$(L v_unknown_hv)"
        else
            v=none
            local prod; prod=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
            [[ $prod == *KVM* || $prod == *QEMU* ]] && v=kvm
            [[ $prod == *VMware* ]] && v=vmware
            [[ $prod == *VirtualBox* ]] && v=virtualbox
            [[ $prod == *"Virtual Machine"* ]] && v=hyperv
        fi
    fi
    echo "$v"
}

boot_uptime() {  # from kern.boottime ("{ sec = 1700000000, ... }" or plain epoch)
    local b; b=$(sc kern.boottime)
    [[ $b =~ sec\ =\ ([0-9]+) ]] && b=${BASH_REMATCH[1]}
    [[ $b =~ ^[0-9]+$ ]] && echo $(( $(date +%s) - b ))
}

sys_linux() {
    if has lscpu; then
        local lcpu; lcpu=$(LC_ALL=C lscpu 2>/dev/null)
        S_MODEL=$(awk -F: '/^Model name/{sub(/^[ \t]+/,"",$2);print $2;exit}' <<<"$lcpu")
        S_SOCKETS=$(awk -F: '/^Socket\(s\)/{gsub(/ /,"",$2);print $2;exit}' <<<"$lcpu")
        S_TPC=$(awk -F: '/^Thread\(s\) per core/{gsub(/ /,"",$2);print $2;exit}' <<<"$lcpu")
        S_L1=$(awk -F: '/^L1d/{sub(/^[ \t]+/,"",$2);print $2;exit}' <<<"$lcpu")
        S_L2=$(awk -F: '/^L2/{sub(/^[ \t]+/,"",$2);print $2;exit}' <<<"$lcpu")
        S_L3=$(awk -F: '/^L3/{sub(/^[ \t]+/,"",$2);print $2;exit}' <<<"$lcpu")
    fi
    [[ -z $S_MODEL ]] && S_MODEL=$(awk -F: '/model name|Hardware|cpu model|^Processor/{sub(/^[ \t]+/,"",$2);print $2;exit}' /proc/cpuinfo 2>/dev/null)
    S_FREQ=$(awk -F: '/cpu MHz/{printf "%.0f MHz",$2;exit}' /proc/cpuinfo 2>/dev/null)
    if [[ -z $S_FREQ && -r /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq ]]; then
        S_FREQ="$(( $(cat /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq) / 1000 )) MHz"
    fi
    if grep -qiw aes /proc/cpuinfo 2>/dev/null; then S_AES=1; else S_AES=0; fi
    if grep -qEw 'vmx|svm' /proc/cpuinfo 2>/dev/null; then S_VMX=1; else S_VMX=0; fi
    read -r S_MT S_MU S_ST S_SU < <(awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2;ha=1} /^MemFree:/{f=$2}
        /^Buffers:/{b=$2} /^Cached:/{c=$2} /^SwapTotal:/{st=$2} /^SwapFree:/{sf=$2}
        END{if(!ha)a=f+b+c; printf "%.0f %.0f %.0f %.0f", t*1024, (t-a)*1024, st*1024, (st-sf)*1024}' /proc/meminfo)
    S_UP=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
    S_LOAD=$(awk '{print $1", "$2", "$3}' /proc/loadavg 2>/dev/null)
    S_VIRT=$(detect_virt_linux)
}

sys_darwin() {
    local phys hz feat lvl b
    S_MODEL=$(sc machdep.cpu.brand_string)
    phys=$(sc hw.physicalcpu)
    [[ $phys =~ ^[0-9]+$ ]] && (( phys > 0 )) && S_TPC=$(( S_CORES / phys ))
    S_SOCKETS=$(sc hw.packages)
    hz=$(sc hw.cpufrequency); [[ $hz =~ ^[0-9]+$ ]] && S_FREQ="$(( hz / 1000000 )) MHz"
    for lvl in 1d 2 3; do
        b=$(sc "hw.l${lvl}cachesize")
        [[ $b =~ ^[0-9]+$ ]] && (( b > 0 )) && printf -v "S_L${lvl%d}" '%s' "$(human_bytes "$b")"
    done
    if [[ $(uname -m) == arm64 ]]; then
        if [[ $(sc hw.optional.arm.FEAT_AES) == 1 ]]; then S_AES=1; else S_AES=0; fi
        if [[ $(sc kern.hv_support) == 1 ]]; then S_VMX=1; else S_VMX=0; fi
    else
        feat=" $(sc machdep.cpu.features) "
        if [[ $feat == *" AES "* ]]; then S_AES=1; else S_AES=0; fi
        if [[ $feat == *" VMX "* ]]; then S_VMX=1; else S_VMX=0; fi
    fi
    S_MT=$(sc hw.memsize)
    S_MU=$(vm_stat 2>/dev/null | awk '/page size of/{ps=$8} /^Pages active/{a=$3} /^Pages wired down/{w=$4} /occupied by compressor/{c=$5}
        END{gsub(/\./,"",a); gsub(/\./,"",w); gsub(/\./,"",c); if(ps) printf "%.0f", (a+w+c)*ps}')
    read -r S_ST S_SU < <(sc vm.swapusage | awk 'function b(s,  n,u){n=s+0;u=substr(s,length(s));if(u=="K")n*=1024;if(u=="M")n*=1048576;if(u=="G")n*=1073741824;return n}
        {for(i=1;i<NF;i++){if($i=="total")t=b($(i+2)); if($i=="used")u=b($(i+2))}} END{printf "%.0f %.0f", t, u}')
    S_UP=$(boot_uptime)
    S_LOAD=$(sc vm.loadavg | awk '{gsub(/[{}]/,""); print $1", "$2", "$3}')
    if [[ $(sc kern.hv_vmm_present) == 1 ]]; then S_VIRT="$(L v_unknown_hv)"; else S_VIRT=none; fi
}

sys_bsd() {
    local f dm=/var/run/dmesg.boot ps act wire
    S_MODEL=$(sc hw.model)
    f=$(sc dev.cpu.0.freq); [[ -z $f ]] && f=$(sc hw.cpuspeed); [[ -z $f ]] && f=$(sc hw.clockrate)
    [[ $f =~ ^[0-9]+$ ]] && S_FREQ="$f MHz"
    if [[ -r $dm ]]; then
        if grep -q 'AESNI' "$dm"; then S_AES=1; else S_AES=0; fi
        if grep -qE '[<,](VMX|SVM)[,>]' "$dm"; then S_VMX=1; else S_VMX=0; fi
    fi
    S_MT=$(sc hw.physmem64); [[ $S_MT =~ ^[0-9]+$ ]] || S_MT=$(sc hw.physmem)
    ps=$(sc hw.pagesize); act=$(sc vm.stats.vm.v_active_count); wire=$(sc vm.stats.vm.v_wire_count)
    [[ $ps =~ ^[0-9]+$ && $act =~ ^[0-9]+$ ]] && S_MU=$(( (act + ${wire:-0}) * ps ))
    if has swapinfo; then
        read -r S_ST S_SU < <(swapinfo -k 2>/dev/null | awk 'NR>1 && $1!="Total"{t+=$2;u+=$3} END{printf "%.0f %.0f", t*1024, u*1024}')
    elif has swapctl; then
        read -r S_ST S_SU < <(swapctl -sk 2>/dev/null | awk '{t=$2; u=$5} END{printf "%.0f %.0f", t*1024, u*1024}')
    fi
    S_UP=$(boot_uptime)
    S_LOAD=$(sc vm.loadavg | awk '{gsub(/[{}]/,""); print $1", "$2", "$3}')
    S_VIRT=$(sc kern.vm_guest)
    [[ $(sc security.jail.jailed) == 1 ]] && S_VIRT="jail"
    [[ -z $S_VIRT ]] && S_VIRT=none
}

test_sys() {
    sec sys "$(L n_sys)"
    S_MODEL="" S_SOCKETS="" S_TPC="" S_FREQ="" S_L1="" S_L2="" S_L3="" S_AES="" S_VMX=""
    S_MT="" S_MU="" S_ST="" S_SU="" S_UP="" S_LOAD="" S_VIRT=""
    S_CORES=$(cpu_count)
    case $OS_TYPE in
        linux)  sys_linux ;;
        darwin) sys_darwin ;;
        *)      sys_bsd ;;
    esac
    [[ -z $S_VIRT || $S_VIRT == none ]] && S_VIRT="$(L v_dedicated)"

    kv "$(L k_host)" "$(host_name)"
    kv "$(L k_cpu_model)" "${S_MODEL:-$(L unknown)}" "$C_CYN"
    kv "$(L k_cpu_cores)" "$(L v_threads "$S_CORES")${S_SOCKETS:+$(L v_sockets "$S_SOCKETS")}${S_TPC:+$(L v_tpc "$S_TPC")}"
    kv "$(L k_cpu_freq)" "${S_FREQ:-$(L unknown)}"
    local cache=""
    [[ -n $S_L1 ]] && cache+="L1d: $S_L1 / "
    [[ -n $S_L2 ]] && cache+="L2: $S_L2 / "
    [[ -n $S_L3 ]] && cache+="L3: $S_L3 / "
    [[ -n $cache ]] && kv "$(L k_cpu_cache)" "${cache% / }"
    [[ $S_AES == 1 ]] && kv "AES-NI" "$(L v_yes)" "$C_GRN"
    [[ $S_AES == 0 ]] && kv "AES-NI" "$(L v_no)" "$C_RED"
    [[ $S_VMX == 1 ]] && kv "VM-x / AMD-V" "$(L v_nested)" "$C_GRN"
    [[ $S_VMX == 0 ]] && kv "VM-x / AMD-V" "$(L v_no)" "$C_YLW"
    [[ $S_MT =~ ^[0-9]+$ ]] && kv "$(L k_mem)" "$(L v_used_of "$(human_bytes "${S_MU:-0}")" "$(human_bytes "$S_MT")")"
    if [[ $S_ST =~ ^[0-9]+$ ]] && (( S_ST > 0 )); then
        kv "$(L k_swap)" "$(L v_used_of "$(human_bytes "${S_SU:-0}")" "$(human_bytes "$S_ST")")"
    else
        kv "$(L k_swap)" "$(L v_swap_off)"
    fi
    kv "$(L k_os)" "$OS_NAME"
    kv "$(L k_kernel)" "$(uname -s) $(uname -r)"
    kv "$(L k_arch)" "$(uname -m) ($(arch_bits) Bit)"
    [[ -n $OS_ENV ]] && kv "$(L k_env)" "$OS_ENV"
    kv "$(L k_virt)" "$S_VIRT"
    kv "$(L k_pkg)" "$(pkg_label)"
    if [[ $S_UP =~ ^[0-9]+$ ]]; then
        kv "$(L k_uptime)" "$(L v_uptime $((S_UP / 86400)) $((S_UP % 86400 / 3600)) $((S_UP % 3600 / 60)))"
    fi
    kv "$(L k_load)" "${S_LOAD:-$(L unknown)}"
}

# =============================================================================
# Test 2: Network info
# =============================================================================
cf_trace() { curl -s"$1" -m 6 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null; }

default_iface() {
    local g=""
    if [[ $OS_TYPE == linux ]]; then
        g=$(awk '$2=="00000000"{print $1;exit}' /proc/net/route 2>/dev/null)
        [[ -z $g ]] && has ip && g=$(ip route show default 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1);exit}}')
    else
        g=$(route -n get default 2>/dev/null | awk '/interface:/{print $2;exit}')
    fi
    printf '%s' "$g"
}
dns_servers() {
    local d; d=$(awk '/^nameserver/{printf "%s ",$2}' /etc/resolv.conf 2>/dev/null)
    if [[ -z $d && $OS_TYPE == darwin ]] && has scutil; then
        d=$(scutil --dns 2>/dev/null | awk '/nameserver\[[0-9]+\]/ && !s[$3]++ {printf "%s ",$3}')
    fi
    printf '%s' "$d"
}
tcp_cc() {
    local c="" q=""
    case $OS_TYPE in
        linux) c=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)
               q=$(cat /proc/sys/net/core/default_qdisc 2>/dev/null) ;;
        bsd)   c=$(sc net.inet.tcp.cc.algorithm) ;;
    esac
    [[ -n $c ]] && printf '%s%s' "$c" "${q:+ (qdisc: $q)}"
}
# one line per interface: name \t state \t mtu \t addresses
iface_rows() {
    local p ifc st mtu addr gw="$1"
    if [[ $OS_TYPE == linux && -d /sys/class/net ]]; then
        for p in /sys/class/net/*; do
            ifc=${p##*/}
            [[ $ifc == lo || $ifc == ifb* || $ifc == veth* ]] && continue
            st=$(cat "$p/operstate" 2>/dev/null); mtu=$(cat "$p/mtu" 2>/dev/null); addr=""
            if has ip; then
                addr=$(ip -o addr show dev "$ifc" 2>/dev/null | awk '{print $4}' | head -n2 | paste -sd' ' -)
            elif has ifconfig; then
                addr=$(ifconfig "$ifc" 2>/dev/null | awk '$1=="inet"{sub(/^addr:/,"",$2);print $2}' | head -n2 | paste -sd' ' -)
            elif [[ $ifc == "$gw" ]]; then
                addr=$(hostname -I 2>/dev/null | awk '{print $1}')
            fi
            printf '%s\t%s\t%s\t%s\n' "$ifc" "${st:-?}" "${mtu:-?}" "${addr:--}"
        done
    elif has ifconfig; then
        local list
        list=$(ifconfig -l 2>/dev/null) || list=$(ifconfig -a 2>/dev/null | sed -nE 's/^([A-Za-z0-9._-]+):.*/\1/p')
        for ifc in $list; do
            case $ifc in lo*|gif*|stf*|utun*|awdl*|llw*|anpi*|pflog*|enc*|ipsec*|ap[0-9]*) continue ;; esac
            ifconfig "$ifc" 2>/dev/null | awk -v n="$ifc" '
                NR==1 { for(i=1;i<=NF;i++) if($i=="mtu") m=$(i+1); st=($0 ~ /[<,]UP[,>]/)?"up":"down" }
                /status:/ { st=($2=="active")?"up":"down" }
                $1=="inet" && c<2 { a=a (a?" ":"") $2; c++ }
                $1=="inet6" && $2 !~ /^fe80/ && c<2 { a=a (a?" ":"") $2; c++ }
                END { printf "%s\t%s\t%s\t%s\n", n, (st?st:"?"), (m?m:"?"), (a?a:"-") }'
        done
    fi
}

test_net() {
    sec net "$(L n_net)"
    local t4 t6 ip4 ip6 j org city region country cc tcp dns gw
    if has curl; then
        t4=$(cf_trace 4); ip4=$(sed -n 's/^ip=//p' <<<"$t4")
        t6=$(cf_trace 6); ip6=$(sed -n 's/^ip=//p' <<<"$t6")
        if [[ -n $ip4 ]]; then kv "$(L k_ipv4)" "$(mask_ip "$ip4")" "$C_GRN"; else kv "$(L k_ipv4)" "$(L v_noconn)" "$C_RED"; fi
        if [[ -n $ip6 ]]; then kv "$(L k_ipv6)" "$(mask_ip "$ip6")" "$C_GRN"; else kv "$(L k_ipv6)" "$(L v_noconn)" "$C_DIM"; fi
        j=$(curl -s -m 6 "https://ipinfo.io/${ip4:-$ip6}/json" 2>/dev/null)
        org=$(json_get org <<<"$j"); city=$(json_get city <<<"$j")
        region=$(json_get region <<<"$j"); country=$(json_get country <<<"$j")
        [[ -n $org ]] && kv "$(L k_asn)" "$org"
        [[ -n $city$country ]] && kv "$(L k_geo)" "${city:+$city, }${region:+$region, }$country"
        cc=$(sed -n 's/^colo=//p' <<<"${t4:-$t6}"); [[ -n $cc ]] && kv "$(L k_cfcolo)" "$cc"
    else
        warn "$(L w_nocurl)"
    fi
    tcp=$(tcp_cc)
    [[ -n $tcp || $OS_TYPE == linux ]] && kv "$(L k_tcp)" "${tcp:-$(L unknown)}" "$([[ $tcp == bbr* ]] && echo "$C_GRN")"
    dns=$(dns_servers); kv "$(L k_dns)" "${dns:-$(L unknown)}"
    gw=$(default_iface); kv "$(L k_route)" "${gw:-$(L unknown)}"

    local rows ifc st mtu addr
    rows=$(iface_rows "$gw")
    if [[ -n $rows ]]; then
        echo
        tbl_head 14,8,8,40 "$(L th_iface)" "$(L th_state)" "$(L th_mtu)" "$(L th_addr)"
        while IFS=$'\t' read -r ifc st mtu addr; do
            tbl_row "$ifc" "$st" "$mtu" "$(mask_text "$addr")"
        done <<<"$rows"
    fi
}

# =============================================================================
# Test 3: Disk usage  (df -Pk is POSIX: GNU, BusyBox, BSD and macOS all agree)
# =============================================================================
FS_MNT=() FS_TYPE=()
SKIP_FS='^(tmpfs|devtmpfs|squashfs|efivarfs|proc|sysfs|cgroup2?|overlay|nsfs|devfs|autofs|fdescfs|procfs|linprocfs|nullfs|kernfs|ptyfs|mfs|tracefs|debugfs|securityfs|pstore|configfs|fusectl|mqueue|hugetlbfs|binfmt_misc|rpc_pipefs|ramfs|devpts|bpf|nfsd)$'

load_fstypes() {
    FS_MNT=(); FS_TYPE=()
    local mnt type line re_type='^(.+) on (.+) type ([^ ]+)' re_paren='^(.+) on (.+) \(([^,)]+)'
    if [[ $OS_TYPE == linux && -r /proc/mounts ]]; then
        while read -r _ mnt type _; do FS_MNT+=("${mnt//\\040/ }"); FS_TYPE+=("$type"); done </proc/mounts
    else
        while IFS= read -r line; do
            if [[ $line =~ $re_type ]] || [[ $line =~ $re_paren ]]; then
                FS_MNT+=("${BASH_REMATCH[2]}"); FS_TYPE+=("${BASH_REMATCH[3]}")
            fi
        done < <(mount 2>/dev/null)
    fi
}
fstype_of() {
    local i t="?"
    for ((i = 0; i < ${#FS_MNT[@]}; i++)); do [[ ${FS_MNT[i]} == "$1" ]] && t=${FS_TYPE[i]}; done
    printf '%s' "$t"
}
inode_usage() {
    local opt=-Pi; [[ $OS_TYPE != linux ]] && opt=-i
    df "$opt" / 2>/dev/null | awk 'NR==1{for(i=1;i<=NF;i++){h=tolower($i); if(h=="inodes")T=i; if(h=="iused")U=i; if(h=="ifree")F=i}}
        NR==2 && U { u=$U; t=(T?$T:u+$F); if(t>0) printf "%s / %s (%.0f%%)", u, t, u*100/t }'
}
# one line per physical disk: name \t bytes \t rotational(0/1/?) \t model
disk_rows() {
    local d n info sz ssd model
    case $OS_TYPE in
        linux)
            if has lsblk; then
                lsblk -dnbo NAME,SIZE,ROTA,TYPE,MODEL 2>/dev/null | awk '$4=="disk" && $1!~/^(zram|ram|loop)/{
                    m=""; for(i=5;i<=NF;i++) m=m (m?" ":"") $i; printf "%s\t%s\t%s\t%s\n", $1, $2, $3, (m?m:"-") }'
            else
                for d in /sys/block/*; do
                    n=${d##*/}; [[ $n == loop* || $n == ram* || $n == zram* || ! -e $d/device ]] && continue
                    model=$(tr -s ' ' 2>/dev/null <"$d/device/model")
                    printf '%s\t%s\t%s\t%s\n' "$n" "$(( $(cat "$d/size" 2>/dev/null || echo 0) * 512 ))" \
                        "$(cat "$d/queue/rotational" 2>/dev/null || echo '?')" "${model:--}"
                done
            fi ;;
        darwin)
            has diskutil || return 0
            for d in $(diskutil list physical 2>/dev/null | awk '/^\/dev\/disk/{print $1}'); do
                info=$(diskutil info "$d" 2>/dev/null)
                sz=$(sed -nE 's/.*Disk Size:.*\(([0-9]+) Bytes\).*/\1/p' <<<"$info" | head -n1)
                ssd=$(awk -F: '/Solid State/{gsub(/ /,"",$2); print (($2=="Yes")?0:1)}' <<<"$info")
                model=$(awk -F: '/Device \/ Media Name/{sub(/^[ \t]+/,"",$2); print $2}' <<<"$info")
                printf '%s\t%s\t%s\t%s\n' "${d#/dev/}" "${sz:--}" "${ssd:-?}" "${model:--}"
            done ;;
        *)
            if has geom; then
                geom disk list 2>/dev/null | awk '
                    function out(){ if(n!="") printf "%s\t%s\t%s\t%s\n", n, (s?s:"-"), r, (m?m:"-") }
                    /^Geom name:/ { out(); n=$3; s=""; r="?"; m="" }
                    /^[ \t]*Mediasize:/ { s=$2 }
                    /^[ \t]*descr:/ { sub(/^[ \t]*descr:[ \t]*/,""); m=$0 }
                    /^[ \t]*rotationrate:/ { r=($2=="0")?0:(($2 ~ /^[0-9]+$/)?1:"?") }
                    END { out() }'
            else
                for n in $(sc hw.disknames | tr ',' ' '); do printf '%s\t-\t?\t-\n' "${n%%:*}"; done
            fi ;;
    esac
}

test_disk() {
    sec disk "$(L n_disk)"
    load_fstypes
    tbl_head 24,10,8,8,8,6,20 "$(L th_fs)" "$(L th_type)" "$(L th_size)" "$(L th_used)" "$(L th_avail)" "$(L th_pct)" "$(L th_mount)"
    local fs blocks used avail pct mnt type dfs dtype key tot=0 utot=0 seen="|"
    while read -r fs blocks used avail pct mnt; do
        [[ $blocks =~ ^[0-9]+$ ]] && (( blocks > 0 )) || continue
        type=$(fstype_of "$mnt")
        [[ $mnt != / && $type =~ $SKIP_FS ]] && continue
        [[ $OS_TYPE == darwin && $mnt == /System/Volumes/* && $mnt != /System/Volumes/Data ]] && continue
        # totals: real block devices only; APFS volumes share one container
        if [[ $fs == /dev/* || $type == zfs ]]; then
            if [[ $type == apfs ]]; then key="apfs:$blocks"
            elif [[ $type == zfs ]]; then key="zfs:${fs%%/*}"   # datasets share one pool
            else key=$fs; fi
            [[ $seen != *"|$key|"* ]] && tot=$((tot + blocks))
            [[ $seen != *"|$fs|"* ]] && utot=$((utot + used))
            seen+="$key|$fs|"
        fi
        dfs=$fs; dtype=$type
        (( ${#dfs} > 24 )) && dfs="…${dfs: -23}"
        (( ${#dtype} > 10 )) && dtype="${dtype:0:9}…"
        tbl_row "$dfs" "$dtype" "$(hsize $((blocks * 1024)))" "$(hsize $((used * 1024)))" "$(hsize $((avail * 1024)))" "$pct" "$mnt"
    done < <(df -Pk 2>/dev/null | awk 'NR>1')
    echo
    (( tot > 0 )) && kv "$(L k_disk_total)" "$(L v_used_of "$(human_bytes $((utot * 1024)))" "$(human_bytes $((tot * 1024)))")"
    local ino; ino=$(inode_usage); [[ -n $ino ]] && kv "$(L k_inode)" "$ino"

    local rows n s r m t sm=0 w rd poh smv any=0
    has smartctl && sm=1
    rows=$(disk_rows)
    if [[ -n $rows ]]; then
        echo
        if (( sm )); then
            tbl_head 8,11,11,10,10,9,24 "$(L th_disk)" "$(L th_size)" "$(L th_type)" "$(L th_smart_w)" "$(L th_smart_r)" "$(L th_poh)" "$(L th_model)"
        else
            tbl_head 12,12,12,30 "$(L th_disk)" "$(L th_size)" "$(L th_type)" "$(L th_model)"
        fi
        while IFS=$'\t' read -r n s r m; do
            if [[ $r == 0 ]]; then t=SSD; elif [[ $r == 1 ]]; then t=$(L v_hdd); else t="?"; fi
            if [[ $s =~ ^[0-9]+$ ]]; then s=$(human_bytes "$s"); else s="-"; fi
            if (( sm )); then
                smv=$(smart_info "$n"); IFS=$'\t' read -r w rd poh <<<"$smv"
                [[ $w =~ ^[0-9]+$ ]] && { w=$(human_bytes "$w"); any=1; } || w="-"
                [[ $rd =~ ^[0-9]+$ ]] && { rd=$(human_bytes "$rd"); any=1; } || rd="-"
                [[ $poh =~ ^[0-9]+$ ]] && { poh="$poh h"; any=1; } || poh="-"
                tbl_row "$n" "$s" "$t" "$w" "$rd" "$poh" "$m"
            else
                tbl_row "$n" "$s" "$t" "$m"
            fi
        done <<<"$rows"
        if (( sm && ! any )); then note "$(L nt_smart_none)"
        elif (( ! sm )) && smart_wanted; then note "$(L nt_smart_hint)"; fi
    fi
}

# SMART: "bytes written \t bytes read \t power-on hours" for one disk ("-" when unknown).
# smartctl handles NVMe and SATA alike; -n standby never wakes a sleeping HDD.
smart_cmd() {
    if (( $(id -u) == 0 )); then return 0
    elif has sudo && sudo -n true 2>/dev/null; then printf 'sudo -n'
    elif has doas && doas -n true 2>/dev/null; then printf 'doas -n'; fi
}
smart_info() {
    local dev="/dev/$1" pre; pre=$(smart_cmd)
    { $pre smartctl -a -n standby "$dev"; $pre smartctl -l devstat -n standby "$dev"; } </dev/null 2>/dev/null | awk '
        function num(v) { gsub(/[^0-9]/, "", v); return v + 0 }
        function raw(v) { sub(/[^0-9].*/, "", v); return v + 0 }
        /^Sector Size/ { for (i = 1; i <= NF; i++) if ($i == "bytes") { ss = $(i - 1) + 0; break } }
        /^Data Units Written:/ { nw = num($4) * 512000 }
        /^Data Units Read:/    { nr = num($4) * 512000 }
        /^Power On Hours:/     { h = num($4) }
        /^ *9 Power_On_Hours/  { if (!h) h = raw($10) }
        /Accumulated power on time, hours:minutes/ { split($NF, a, ":"); if (!h) h = a[1] + 0 }
        $1 ~ /^0x/ && /Logical Sectors Written/ { dw = $4 + 0 }
        $1 ~ /^0x/ && /Logical Sectors Read/    { dr = $4 + 0 }
        $1 ~ /^0x/ && /Power-on Hours/          { if (!h) h = $4 + 0 }
        /^ *24[12] / {
            m = (ss > 0) ? ss : 512
            if ($2 ~ /32MiB/) m = 33554432; else if ($2 ~ /GiB/) m = 1073741824
            else if ($2 ~ /MiB/) m = 1048576; else if ($2 ~ /GB/) m = 1000000000
            if ($1 == 241) aw = raw($10) * m; else ar = raw($10) * m
        }
        END {
            s = (ss > 0) ? ss : 512
            w = dw ? dw * s : (nw ? nw : aw); r = dr ? dr * s : (nr ? nr : ar)
            printf "%s\t%s\t%s\n", (w ? sprintf("%.0f", w) : "-"), (r ? sprintf("%.0f", r) : "-"), (h ? sprintf("%.0f", h) : "-")
        }'
}

# =============================================================================
# Test 4: Speed test (Cloudflare)
# =============================================================================
cf_latency() {  # -> "avg jitter" in ms (TCP handshake time)
    local i t arr=()
    for i in 1 2 3 4 5 6; do
        t=$(curl -s -o /dev/null -m 5 -w '%{time_connect} %{time_namelookup}' "$CF_BASE/__down?bytes=0" 2>/dev/null) || continue
        arr+=("$(awk '{printf "%.2f", ($1-$2)*1000}' <<<"$t")")
    done
    (( ${#arr[@]} )) || return 0
    printf '%s\n' "${arr[@]}" | awk 'NF{a[n++]=$1;s+=$1}END{if(!n)exit; m=s/n; for(i=1;i<n;i++){d=a[i]-a[i-1]; j+=(d<0?-d:d)} printf "%.2f %.2f", m, (n>1?j/(n-1):0)}'
}
cf_dl_worker() { curl -s -o /dev/null -m "$SPEED_TIME" -w '%{speed_download}\n' "$CF_BASE/__down?bytes=99000000" >"$WORKDIR/dl.$1" 2>/dev/null; return 0; }
cf_ul_worker() {
    head -c 50000000 /dev/zero 2>/dev/null | curl -s -o /dev/null -m "$SPEED_TIME" -X POST \
        -H 'Content-Type: application/octet-stream' -T - -w '%{speed_upload}\n' "$CF_BASE/__up" >"$WORKDIR/ul.$1" 2>/dev/null
    return 0
}
run_parallel() { local w="$1" i; for ((i = 1; i <= SPEED_THREADS; i++)); do "$w" "$i" & done; wait; }
sum_files() { cat "$WORKDIR"/"$1".* 2>/dev/null | awk '{s+=$1}END{printf "%.0f", s}'; }

test_speed() {
    sec speed "$(L sec_speed "$SPEED_THREADS")"
    has curl || { warn "$(L w_need_curl)"; kv "$(L k_result)" "$(L v_skipped)"; return; }
    local lat dl ul
    lat=$(cf_latency)
    if [[ -z $lat ]]; then kv "$(L k_status)" "$(L v_cf_fail)" "$C_RED"; return; fi
    kv "$(L k_latency)" "${lat%% *} ms"
    kv "$(L k_jitter)" "${lat##* } ms"
    rm -f "$WORKDIR"/dl.* "$WORKDIR"/ul.*
    spinner_run "$(L sp_dl "$SPEED_TIME")" run_parallel cf_dl_worker
    dl=$(sum_files dl); kv "$(L k_dl)" "$(human_speed "$dl")" "$C_GRN"
    spinner_run "$(L sp_ul "$SPEED_TIME")" run_parallel cf_ul_worker
    ul=$(sum_files ul); kv "$(L k_ul)" "$(human_speed "$ul")" "$C_GRN"
    note "$(L nt_speed)"
    proxy_note
}

# =============================================================================
# Optional: Speedtest by Ookla (official CLI, or speedtest-cli)
# =============================================================================
ookla_fetch() {  # download the official CLI into $WORKDIR/ookla; prints binary path
    local arch pkg dir="$WORKDIR/ookla" ver="1.2.0"
    arch=$(uname -m)
    case "$OS_TYPE/$arch" in
        linux/x86_64)              pkg="linux-x86_64" ;;
        linux/aarch64|linux/arm64) pkg="linux-aarch64" ;;
        linux/armv7*|linux/armv6*) pkg="linux-armhf" ;;
        macos/*|darwin/*)          pkg="macosx-universal" ;;
        freebsd/amd64|freebsd/x86_64) pkg="freebsd13-x86_64" ;;
        *) return 1 ;;
    esac
    mkdir -p "$dir"
    curl -sfL -m 120 "https://install.speedtest.net/app/cli/ookla-speedtest-${ver}-${pkg}.tgz" | tar xz -C "$dir" speedtest 2>/dev/null || return 1
    [[ -x $dir/speedtest ]] || return 1
    printf '%s' "$dir/speedtest"
}
test_ookla() {
    sec ookla "$(L n_ookla)"
    local bin="" out="" lat="" jit="" dl="" ul="" srv="" url=""
    if has speedtest && speedtest --version 2>/dev/null | grep -qi ookla; then bin=$(command -v speedtest)
    elif has curl; then bin=$(spinner_run "$(L sp_gb_dl speedtest)" ookla_fetch) || bin=""
    fi
    if [[ -n $bin ]]; then
        out=$(spinner_run "$(L sp_ok_run)" "$BASH" -c '"$0" --accept-license --accept-gdpr -f json 2>/dev/null' "$bin")
        lat=$(grep -o '"latency":[0-9.]*' <<<"$out" | head -n1 | cut -d: -f2)
        jit=$(grep -o '"jitter":[0-9.]*' <<<"$out" | head -n1 | cut -d: -f2)
        dl=$(grep -o '"download":{"bandwidth":[0-9]*' <<<"$out" | grep -o '[0-9]*$')
        ul=$(grep -o '"upload":{"bandwidth":[0-9]*' <<<"$out" | grep -o '[0-9]*$')
        srv=$(grep -o '"server":{[^}]*' <<<"$out" | grep -o '"name":"[^"]*' | head -n1 | cut -d'"' -f4)
        url=$(grep -o 'https://www.speedtest.net/result/c/[a-f0-9-]*' <<<"$out" | head -n1)
    elif has speedtest-cli; then
        out=$(spinner_run "$(L sp_ok_run)" speedtest-cli --simple --share)
        lat=$(awk '/^Ping/{print $2}' <<<"$out")
        dl=$(awk '/^Download/{printf "%.0f",$2*1000000/8}' <<<"$out")
        ul=$(awk '/^Upload/{printf "%.0f",$2*1000000/8}' <<<"$out")
        url=$(grep -o 'http[^ ]*' <<<"$out" | head -n1)
    else
        kv "$(L k_result)" "$(L v_ok_unsup)" "$C_RED"; return
    fi
    if [[ -z $dl || $dl == 0 ]]; then kv "$(L k_status)" "$(L v_ok_fail)" "$C_RED"; return; fi
    [[ -n $srv ]] && kv "$(L k_server)" "$srv"
    [[ -n $lat ]] && kv "$(L k_latency)" "$lat ms"
    [[ -n $jit ]] && kv "$(L k_jitter)" "$jit ms"
    kv "$(L k_dl)" "$(human_speed "$dl")" "$C_GRN"
    kv "$(L k_ul)" "$(human_speed "${ul:-0}")" "$C_GRN"
    [[ -n $url ]] && kv "$(L k_ok_url)" "$url"
    proxy_note
}

# =============================================================================
# Test 5: CPU benchmark
# =============================================================================
# built-in integer test: count primes by trial division, fixed work, timed
cpu_job() { awk -v n="$1" 'BEGIN{c=0;for(i=2;i<=n;i++){p=1;for(j=2;j*j<=i;j++)if(i%j==0){p=0;break}c+=p}print c}' >/dev/null; }
cpu_builtin() {
    local th="$1" n=300000 s e i
    s=$(now)
    for ((i = 0; i < th; i++)); do cpu_job "$n" & done; wait
    e=$(elapsed "$s")
    awk -v t="$th" -v e="$e" 'BEGIN{if(e<=0)e=0.001; printf "%.0f", t*1000/e}'
}
ossl_speed() {   # $1=algo [$2=processes] -> bytes/s at 16KB blocks (empty if unsupported, e.g. LibreSSL)
    local out
    out=$(openssl speed -seconds 3 ${2:+-multi "$2"} -evp "$1" 2>/dev/null | grep -iE "^($1|evp)" | tail -n1)
    awk '{v=$NF; sub(/k$/,"",v); if(v+0>0) printf "%.0f", v*1000}' <<<"$out"
}
sb_cpu() { sysbench cpu --cpu-max-prime=20000 --threads="$1" --time=10 run 2>/dev/null | awk -F: '/events per second/{gsub(/ /,"",$2);print $2}'; }

test_cpu() {
    local th; th=$(cpu_count)
    sec cpu "$(L n_cpu)"
    if has sysbench; then
        local r1 rn
        r1=$(spinner_run "$(L sp_sysbench)" sb_cpu 1)
        kv "$(L k_sb_single)" "${r1:-N/A} events/s" "$C_GRN"
        if (( th > 1 )); then
            rn=$(spinner_run "$(L sp_sysbench)" sb_cpu "$th")
            kv "$(L k_sb_multi "$th")" "${rn:-N/A} events/s" "$C_GRN"
        fi
    else
        info "$(L i_no_sysbench)"
        local s1 sn
        s1=$(spinner_run "$(L sp_single)" cpu_builtin 1)
        kv "$(L k_bi_single)" "$s1" "$C_GRN"
        if (( th > 1 )); then
            sn=$(spinner_run "$(L sp_multi "$th")" cpu_builtin "$th")
            kv "$(L k_bi_multi "$th")" "$(L v_eff "$sn" "$(awk -v a="$s1" -v b="$sn" -v t="$th" 'BEGIN{printf "%.0f%%", b/(a*t)*100}')")" "$C_GRN"
        fi
        note "$(L n_bi)"
    fi
    if has openssl; then
        local aes sha
        aes=$(spinner_run "$(L sp_ossl)" ossl_speed aes-256-gcm)
        sha=$(spinner_run "$(L sp_ossl)" ossl_speed sha256)
        [[ -n $aes ]] && kv "$(L k_aes1)" "$(human_rate "$aes")"
        [[ -n $sha ]] && kv "$(L k_sha1)" "$(human_rate "$sha")"
        if [[ -n $aes ]] && (( th > 1 )); then
            aes=$(spinner_run "$(L sp_ossl)" ossl_speed aes-256-gcm "$th")
            [[ -n $aes ]] && kv "$(L k_aesn "$th")" "$(human_rate "$aes")"
        fi
    fi
}

# =============================================================================
# Test 6: Memory
# =============================================================================
sb_mem() { sysbench memory --memory-block-size=1M --memory-total-size=20G --memory-oper="$1" --threads=1 run 2>/dev/null | grep -oE '[0-9.]+ MiB/sec'; }

test_mem() {
    sec mem "$(L n_mem)"
    if has sysbench; then
        kv "$(L k_sb_w)" "$(sb_mem write)" "$C_GRN"
        kv "$(L k_sb_r)" "$(sb_mem read)" "$C_GRN"
    fi
    # tmpfs read/write actually allocates memory (Linux /dev/shm)
    local shm=/dev/shm avail_mem shm_free size_mb f wr rd cp
    if [[ $OS_TYPE == linux && -d $shm && -w $shm ]]; then
        avail_mem=$(awk '/^MemAvailable:/{print int($2/1024)}' /proc/meminfo)
        [[ -z $avail_mem ]] && avail_mem=$(awk '/^MemFree:/{print int($2/1024)}' /proc/meminfo)
        shm_free=$(df -Pk "$shm" | awk 'NR==2{print int($4/1024)}')
        size_mb=$(( avail_mem / 4 )); (( size_mb > 1024 )) && size_mb=1024
        (( size_mb > shm_free - 16 )) && size_mb=$(( shm_free - 16 ))
        if (( size_mb >= 64 )); then
            f="$shm/kbench.$$"
            wr=$(rate_of $((size_mb * 1048576)) dd if=/dev/zero of="$f" bs=1048576 count="$size_mb")
            rd=$(rate_of $((size_mb * 1048576)) dd if="$f" of=/dev/null bs=1048576)
            rm -f "$f"
            kv "$(L k_tmpfs_w "$size_mb")" "$(human_rate "$wr")" "$C_GRN"
            kv "$(L k_tmpfs_r "$size_mb")" "$(human_rate "$rd")" "$C_GRN"
        else
            warn "$(L w_shm_low)"
        fi
    elif [[ $OS_TYPE == linux ]]; then
        warn "$(L w_no_shm)"
    else
        info "$(L w_no_tmpfs)"
    fi
    cp=$(rate_of $((4096 * 1048576)) dd if=/dev/zero of=/dev/null bs=1048576 count=4096)
    [[ -n $cp ]] && kv "$(L k_memcpy)" "$(human_rate "$cp")"
    has sysbench || note "$(L nt_mem)"
}

# =============================================================================
# Test 7: Disk I/O
# =============================================================================
fio_run() {
    local f="$1" bs="$2" engine=libaio out d
    [[ $OS_TYPE != linux ]] && engine=posixaio
    for d in 1 0; do
        out=$(fio --name=kb --filename="$f" --size=512M --bs="$bs" --rw=randrw --rwmixread=50 --ioengine="$engine" \
            --iodepth=64 --numjobs=2 --direct="$d" --runtime=15 --time_based --group_reporting --minimal 2>/dev/null)
        [[ -z $out ]] && out=$(fio --name=kb --filename="$f" --size=512M --bs="$bs" --rw=randrw --rwmixread=50 \
            --iodepth=64 --numjobs=2 --direct="$d" --runtime=15 --time_based --group_reporting --minimal 2>/dev/null)
        [[ -n $out ]] && break
    done
    echo "$out"
}
disk_write() { dd if=/dev/zero of="$1" bs=1048576 count="$2" "${DD_SYNC[@]}" 2>/dev/null && sync; }
disk_read() {
    if (( DD_GNU )); then dd if="$1" of=/dev/null bs=1048576 iflag=direct 2>/dev/null && return 0; fi
    dd if="$1" of=/dev/null bs=1048576 2>/dev/null
}

test_io() {
    local dir="${IO_DIR:-$PWD}" free_mb f
    sec io "$(L sec_io "$dir")"
    free_mb=$(df -Pk "$dir" 2>/dev/null | awk 'NR==2{print int($4/1024)}')
    if (( ${free_mb:-0} < 600 )); then warn "$(L w_io_space)"; kv "$(L k_result)" "$(L v_skipped)"; return; fi
    f="$dir/.kbench_io.$$"
    if has fio; then
        tbl_head 8,22,22,22 "$(L th_bs)" "$(L th_read)" "$(L th_write)" "$(L th_total)"
        local bs out ri wi rb wb
        for bs in 4k 64k 512k 1m; do
            out=$(spinner_run "$(L sp_fio "$bs")" fio_run "$f" "$bs")
            ri=$(cut -d';' -f8 <<<"$out"); rb=$(cut -d';' -f7 <<<"$out")
            wi=$(cut -d';' -f49 <<<"$out"); wb=$(cut -d';' -f48 <<<"$out")
            if [[ -z $ri || -z $rb ]]; then tbl_row "$bs" "$(L v_failed)" "-" "-"; continue; fi
            tbl_row "$bs" "$(human_rate $((rb * 1024))) (${ri%.*})" "$(human_rate $((wb * 1024))) (${wi%.*})" \
                "$(human_rate $(((rb + wb) * 1024))) ($(( ${ri%.*} + ${wi%.*} )))"
        done
        rm -f "$f"
        note "$(L n_fio)"
    else
        info "$(L i_no_fio)"
        local i w r tw=0 tr=0 b=$((512 * 1048576))
        for i in 1 2 3; do
            w=$(spinner_run "$(L sp_dd "$i")" rate_of "$b" disk_write "$f" 512)
            sync; [[ -w /proc/sys/vm/drop_caches ]] && { echo 3 >/proc/sys/vm/drop_caches; } 2>/dev/null
            r=$(rate_of "$b" disk_read "$f")
            rm -f "$f"
            kv "$(L k_run "$i")" "$(L v_wr "$(human_rate "${w:-0}")" "$(human_rate "${r:-0}")")"
            tw=$((tw + ${w:-0})); tr=$((tr + ${r:-0}))
        done
        kv "$(L k_avg_w)" "$(human_rate $((tw / 3)))" "$C_GRN"
        kv "$(L k_avg_r)" "$(human_rate $((tr / 3)))" "$C_GRN"
        (( DD_GNU )) || note "$(L nt_io_cache)"
        note "$(L nt_io)"
    fi
}

# =============================================================================
# Test 8: Global latency (TCP connect time; no root / ping needed)
# =============================================================================
LAT_TARGETS=(
    "Cloudflare Anycast|1.1.1.1"
    "Google DNS|dns.google"
    "@loc_taipei|speed.hinet.net"
    "@loc_tokyo|hnd-jp-ping.vultr.com"
    "@loc_sg|sgp-ping.vultr.com"
    "@loc_fra|fra-de-ping.vultr.com"
    "@loc_lon|lon-gb-ping.vultr.com"
    "@loc_fre|sjo-ca-us-ping.vultr.com"
    "@loc_nwk|nj-us-ping.vultr.com"
)
tcp_ms() {
    local best="" i t
    for i in 1 2 3; do
        t=$(curl -s -o /dev/null --connect-timeout 4 -m 5 -w '%{time_connect}' "https://$1/" 2>/dev/null)
        [[ -z $t || $t == 0.000000 ]] && continue
        t=$(awk -v t="$t" 'BEGIN{printf "%.1f", t*1000}')
        if [[ -z $best ]] || awk -v a="$t" -v b="$best" 'BEGIN{exit !(a<b)}'; then best=$t; fi
    done
    echo "$best"
}
test_latency() {
    sec latency "$(L sec_latency)"
    has curl || { warn "$(L w_need_curl)"; return; }
    tbl_head 28,32,10 "$(L th_node)" "$(L th_host)" "$(L th_lat)"
    local e name host ms
    for e in "${LAT_TARGETS[@]}"; do
        name=${e%%|*}; host=${e#*|}
        [[ $name == @* ]] && name=$(L "${name#@}")
        ms=$(spinner_run "$(L sp_latency)" tcp_ms "$host")
        if [[ -n $ms ]]; then tbl_row "$name" "$host" "$ms ms"; else tbl_row "$name" "$host" "$(L v_timeout)"; fi
    done
    proxy_note
}

# =============================================================================
# Test 9: Geekbench 6 (optional, Linux only)
# =============================================================================
test_gb() {
    sec gb "$(L n_gb)"
    if [[ $OS_TYPE != linux ]]; then kv "$(L k_result)" "$(L v_gb_linux)"; return; fi
    has curl || { warn "$(L w_need_curl)"; return; }
    local arch pkg url dir="$WORKDIR/gb" out link sc_ mc memk
    arch=$(uname -m)
    case $arch in
        x86_64)        pkg="Geekbench-${GB_VERSION}-Linux.tar.gz" ;;
        aarch64|arm64) pkg="Geekbench-${GB_VERSION}-LinuxARMPreview.tar.gz" ;;
        *) kv "$(L k_result)" "$(L v_arch_unsup "$arch")"; return ;;
    esac
    memk=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
    (( ${memk:-0} < 1000000 )) && warn "$(L w_gb_mem)"
    url="https://cdn.geekbench.com/$pkg"; mkdir -p "$dir"
    if ! spinner_run "$(L sp_gb_dl "$pkg")" "$BASH" -c "curl -sfL -m 300 '$url' | tar xz -C '$dir' --strip-components=1"; then
        kv "$(L k_result)" "$(L v_dl_fail "$url")" "$C_RED"; note "$(L n_gb_ver)"; return
    fi
    out=$(spinner_run "$(L sp_gb_run)" "$BASH" -c '"$0" 2>&1' "$dir/geekbench6")
    link=$(grep -oE 'https://browser.geekbench.com/v6/cpu/[0-9]+' <<<"$out" | head -n1)
    sc_=$(awk '/Single-Core Score/{print $NF;exit}' <<<"$out"); mc=$(awk '/Multi-Core Score/{print $NF;exit}' <<<"$out")
    [[ -n $sc_ ]] && kv "$(L k_gb_single)" "$sc_" "$C_GRN"
    [[ -n $mc ]] && kv "$(L k_gb_multi)" "$mc" "$C_GRN"
    kv "$(L k_gb_url)" "${link:-$(L v_gb_nourl)}"
}

# =============================================================================
# Shared helpers for the network modules (work without dig / nc / jq)
# =============================================================================
UA_BROWSER='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36'
jstr()  { grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n1 | sed -E "s/^\"$1\"[[:space:]]*:[[:space:]]*\"//; s/\"\$//"; }
jbool() { grep -oE "\"$1\"[[:space:]]*:[[:space:]]*(true|false)" | head -n1 | sed -E 's/.*:[[:space:]]*//'; }

run_to() {  # run_to <seconds> cmd... : run cmd, kill it after <seconds> (no coreutils timeout needed)
    local t=$1 pid i; shift
    "$@" & pid=$!
    for ((i = 0; i < t * 10; i++)); do
        kill -0 "$pid" 2>/dev/null || { wait "$pid"; return; }
        sleep 0.1
    done
    disown "$pid" 2>/dev/null; kill "$pid" 2>/dev/null
    return 124
}

# tcp_open <host> <port> [seconds]: can we complete an IPv4 TCP handshake?
# curl's telnet:// scheme only connects, and %{time_connect} is non-zero exactly when the handshake worked
# (bash's /dev/tcp tries IPv6 first and can hang on hosts without IPv6 routes).
tcp_open() {
    local t
    if has curl; then
        t=$(curl -4 -s -o /dev/null --connect-timeout "${3:-4}" -m "${3:-4}" -w '%{time_connect}' "telnet://$1:$2" </dev/null 2>/dev/null)
        awk -v t="${t:-0}" 'BEGIN{exit !(t + 0 > 0)}'
    else
        run_to "${3:-4}" bash -c "exec 3<>/dev/tcp/$1/$2" >/dev/null 2>&1
    fi
}

# dns_query <name> <A|TXT>: answers one per line. Uses dig, host or nslookup when present,
# otherwise Cloudflare DNS-over-HTTPS (so no extra package is ever required).
dns_query() {
    local n=$1 t=$2
    if has dig; then
        dig +short +time=3 +tries=1 "$t" "$n" 2>/dev/null | grep -v '^;' | tr -d '"'
    elif has host; then
        host -W 3 -t "$t" "$n" 2>/dev/null | awk '/has address/{print $NF} /descriptive text/{sub(/^.*descriptive text /,""); gsub(/"/,""); print}'
    elif has nslookup; then
        if [[ $t == TXT ]]; then nslookup -type=TXT "$n" 2>/dev/null | sed -n 's/.*text = //p' | tr -d '"'
        else nslookup -type=A "$n" 2>/dev/null | awk '/^Name:/{f=1} f && /^Address/{print $NF}'; fi
    elif has curl; then
        curl -s -m 5 -H 'accept: application/dns-json' "https://cloudflare-dns.com/dns-query?name=$n&type=$t" 2>/dev/null \
            | grep -oE '"data":"[^"]*"' | sed -E 's/^"data":"//; s/"$//' | tr -d '\\"'
    fi
}

is_public_v4() {
    [[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    local a b; IFS=. read -r a b _ <<<"$1"
    (( a == 10 || a == 127 || a == 0 || a >= 224 )) && return 1
    (( a == 172 && b >= 16 && b <= 31 )) && return 1
    (( a == 192 && b == 168 )) && return 1
    (( a == 169 && b == 254 )) && return 1
    (( a == 100 && b >= 64 && b <= 127 )) && return 1
    return 0
}

asn_of() {  # asn_of <ipv4> -> origin AS number via Team Cymru DNS
    local a b c d txt
    IFS=. read -r a b c d <<<"$1"
    txt=$(dns_query "$d.$c.$b.$a.origin.asn.cymru.com" TXT | head -n1)
    txt=$(awk '{print $1}' <<<"${txt%%|*}")
    [[ $txt =~ ^[0-9]+$ ]] && printf '%s' "$txt"
}

# =============================================================================
# Test: IP quality  (type / risk flags, rDNS, BGP, Google, DNSBL, mail ports)
# =============================================================================
DNSBL_LIST=(zen.spamhaus.org b.barracudacentral.org bl.spamcop.net psbl.surriel.com dnsbl-1.uceprotect.net all.s5h.net cbl.abuseat.org dnsbl.dronebl.org)
MAIL_TARGETS=(
    "Gmail|gmail-smtp-in.l.google.com|smtp.gmail.com|smtp.gmail.com"
    "Outlook|outlook-com.olc.protection.outlook.com|-|smtp-mail.outlook.com"
    "Yahoo|mta5.am0.yahoodns.net|smtp.mail.yahoo.com|smtp.mail.yahoo.com"
    "QQ Mail|mx3.qq.com|smtp.qq.com|smtp.qq.com"
    "163 Mail|163mx01.mxmail.netease.com|smtp.163.com|smtp.163.com"
)

dnsbl_scan() {  # dnsbl_scan <reversed-ip>: prints "listed|name" / "refused|name" / "clean|name"
    local rev=$1 i r
    for i in "${!DNSBL_LIST[@]}"; do
        ( dns_query "$rev.${DNSBL_LIST[i]}" A | head -n1 >"$WORKDIR/bl.$i" ) &
    done
    wait
    for i in "${!DNSBL_LIST[@]}"; do
        r=$(cat "$WORKDIR/bl.$i" 2>/dev/null)
        if [[ $r == 127.255.255.* ]]; then echo "refused|${DNSBL_LIST[i]}"
        elif [[ $r == 127.* ]]; then echo "listed|${DNSBL_LIST[i]}"
        else echo "clean|${DNSBL_LIST[i]}"; fi
    done
}

mail_scan() {
    local e pi=0 name h25 h465 h587
    for e in "${MAIL_TARGETS[@]}"; do
        IFS='|' read -r name h25 h465 h587 <<<"$e"
        [[ $h25  != - ]] && ( tcp_open "$h25"  25  4 && echo 1 || echo 0 ) >"$WORKDIR/ml.$pi.25"  &
        [[ $h465 != - ]] && ( tcp_open "$h465" 465 4 && echo 1 || echo 0 ) >"$WORKDIR/ml.$pi.465" &
        [[ $h587 != - ]] && ( tcp_open "$h587" 587 4 && echo 1 || echo 0 ) >"$WORKDIR/ml.$pi.587" &
        pi=$((pi + 1))
    done
    wait
}

test_ipq() {
    sec ipq "$(L n_ipq)"
    has curl || { warn "$(L w_need_curl)"; return; }
    local ip j hosting proxy mobile typ col rdns dip r pfx asn holder gs
    ip=$(sed -n 's/^ip=//p' <<<"$(cf_trace 4)")
    [[ -z $ip ]] && ip=$(curl -4 -s -m 6 https://api.ipify.org 2>/dev/null)
    if [[ -z $ip ]]; then kv "$(L k_ipv4)" "$(L v_noconn)" "$C_RED"; return; fi
    kv "$(L k_ipv4)" "$(mask_ip "$ip")"

    j=$(curl -s -m 8 "http://ip-api.com/json/$ip?fields=status,mobile,proxy,hosting,reverse" 2>/dev/null)
    if [[ $(jstr status <<<"$j") == success ]]; then
        hosting=$(jbool hosting <<<"$j"); proxy=$(jbool proxy <<<"$j"); mobile=$(jbool mobile <<<"$j")
        typ=$(L v_ip_res); col=$C_GRN
        [[ $mobile == true ]] && { typ=$(L v_ip_mobile); col=$C_GRN; }
        [[ $hosting == true ]] && { typ=$(L v_ip_hosting); col=$C_YLW; }
        [[ $proxy == true ]] && { typ="$typ · $(L v_ip_proxy)"; col=$C_RED; }
        kv "$(L k_iptype)" "$typ" "$col"
        rdns=$(jstr reverse <<<"$j")
        # PTR names often embed the address (1-2-3-4.isp.net): hide that too when masking
        if (( MASK_IP )); then
            dip=${ip//./-}
            rdns=${rdns//$dip/*-*-*-*}; rdns=${rdns//$ip/*.*.*.*}
        fi
        kv "$(L k_rdns)" "$(mask_text "${rdns:--}")"
    fi

    r=$(curl -s -m 8 "https://stat.ripe.net/data/prefix-overview/data.json?resource=$ip" 2>/dev/null)
    pfx=$(grep -oE '"resource":"[^"]*"' <<<"$r" | head -n1 | sed -E 's/.*:"//; s/"$//')
    asn=$(grep -oE '"asn":[0-9]+' <<<"$r" | head -n1 | cut -d: -f2)
    holder=$(jstr holder <<<"$r")
    [[ -n $pfx ]] && kv "$(L k_bgp)" "$(mask_text "$pfx") · AS${asn} ${holder}"

    gs=$(curl -4 -s -m 8 -A "$UA_BROWSER" -o /dev/null -w '%{http_code} %{url_effective}' -L 'https://www.google.com/search?q=kbench&hl=en' 2>/dev/null)
    if [[ $gs == 000* ]]; then :
    elif [[ $gs == 429* || $gs == *"/sorry/"* ]]; then kv "$(L k_gsearch)" "$(L v_g_captcha)" "$C_RED"
    else kv "$(L k_gsearch)" "$(L v_g_ok)" "$C_GRN"; fi

    # DNSBL (IPv4)
    local rev out listed="" refused="" total=0 clean=0 line
    rev=$(awk -F. '{print $4"."$3"."$2"."$1}' <<<"$ip")
    out=$(spinner_run "$(L sp_dnsbl)" dnsbl_scan "$rev")
    while IFS='|' read -r line r; do
        case $line in
            listed)  listed+="$r "; total=$((total + 1)) ;;
            refused) refused+="$r " ;;
            clean)   total=$((total + 1)); clean=$((clean + 1)) ;;
        esac
    done <<<"$out"
    if [[ -n $listed ]]; then kv "$(L k_dnsbl)" "$(L v_dnsbl_listed "${listed% }")" "$C_RED"
    elif (( total > 0 )); then kv "$(L k_dnsbl)" "$(L v_dnsbl_clean "$total")" "$C_GRN"
    else kv "$(L k_dnsbl)" "$(L unknown)"; fi
    [[ -n $refused ]] && note "$(L nt_dnsbl_ref "${refused% }")"

    # outbound mail ports
    spinner_run "$(L sp_mail)" mail_scan
    echo
    tbl_head 12,10,10,10 "$(L th_provider)" "25" "465" "587"
    local pi=0 e name p cells
    for e in "${MAIL_TARGETS[@]}"; do
        name=${e%%|*}; cells=()
        for p in 25 465 587; do
            if [[ ! -e $WORKDIR/ml.$pi.$p ]]; then cells+=("-")
            elif [[ $(cat "$WORKDIR/ml.$pi.$p") == 1 ]]; then cells+=("$(L v_mail_ok)"); else cells+=("$(L v_mail_no)"); fi
        done
        tbl_row "$name" "${cells[@]}"
        pi=$((pi + 1))
    done
    note "$(L nt_mail)"
}

# =============================================================================
# Test: Streaming & AI unlock  (heuristic probes of public endpoints)
# Each ul_* prints "<ok|no|part|unk>|<detail>"
# =============================================================================
ul_curl() { curl -4 -s -m 8 -A "$UA_BROWSER" "$@" 2>/dev/null; }

ul_netflix() {
    local a b ca cb reg
    a=$(curl -4 -sL -m 8 -A "$UA_BROWSER" -o /dev/null -w '%{http_code} %{url_effective}' https://www.netflix.com/title/81280792 2>/dev/null)
    b=$(curl -4 -sL -m 8 -A "$UA_BROWSER" -o /dev/null -w '%{http_code} %{url_effective}' https://www.netflix.com/title/70143836 2>/dev/null)
    ca=${a%% *}; cb=${b%% *}
    if [[ $ca == 000 && $cb == 000 ]]; then echo "unk|"; return; fi
    reg=$(sed -nE 's#.*netflix\.com/([a-z]{2})(-[a-zA-Z]+)?/title.*#\1#p' <<<"$a" | tr '[:lower:]' '[:upper:]')
    if [[ $ca == 200 && $cb == 200 ]]; then echo "ok|$(L v_nf_full)${reg:+ · $reg}"
    elif [[ $ca == 200 || $cb == 200 ]]; then echo "part|${reg}"
    else echo "no|$(L v_nf_none)"; fi
}
ul_youtube() {
    local b cc
    b=$(ul_curl -L -H 'accept-language: en-US' https://www.youtube.com/premium)
    [[ -z $b ]] && { echo "unk|"; return; }
    cc=$(grep -oE '"(countryCode|INNERTUBE_CONTEXT_GL)":"[A-Z]{2}"' <<<"$b" | head -n1 | grep -oE '[A-Z]{2}"$' | tr -d '"')
    if grep -qiE "not available in your country|isn.t available in your country" <<<"$b"; then echo "no|$cc"; else echo "ok|$cc"; fi
}
ul_chatgpt() {
    local loc r
    loc=$(ul_curl https://chatgpt.com/cdn-cgi/trace | sed -n 's/^loc=//p')
    r=$(ul_curl https://api.openai.com/compliance/cookie_requirements -H 'authorization: Bearer null')
    if grep -qi unsupported_country <<<"$r"; then echo "no|$loc"
    elif [[ -n $r ]]; then echo "ok|$loc"
    else echo "unk|$loc"; fi
}
ul_claude() {
    local body code loc
    body=$(curl -4 -s -m 8 -A "$UA_BROWSER" -w '\n%{http_code}' https://api.anthropic.com/ 2>/dev/null); code=${body##*$'\n'}
    loc=$(ul_curl https://claude.ai/cdn-cgi/trace | sed -n 's/^loc=//p')
    case $code in
        404|405|401) echo "ok|$loc" ;;
        403) echo "no|$loc" ;;
        *) echo "unk|$loc" ;;
    esac
}
ul_gemini() {
    local r last
    r=$(curl -4 -sL -m 8 -A "$UA_BROWSER" -w '\n%{http_code} %{url_effective}' https://gemini.google.com/app 2>/dev/null); last=${r##*$'\n'}
    if [[ -z $r || ${last%% *} == 000 ]]; then echo "unk|"
    elif grep -qiE "isn.t currently supported in your country|not available in your country" <<<"$r" || [[ $last == *"/faq"* ]]; then echo "no|"
    else echo "ok|"; fi
}
ul_bili() {  # ul_bili <query>
    local c
    c=$(ul_curl "https://api.bilibili.com/pgc/player/web/playurl?$1&qn=0&type=&otype=json&fourk=1&fnver=0&fnval=16&module=bangumi" | grep -oE '"code":-?[0-9]+' | head -n1 | cut -d: -f2)
    case $c in 0) echo "ok|" ;; -10403) echo "no|" ;; *) echo "unk|${c}" ;; esac
}
ul_bili_cn() { ul_bili 'avid=82846771&ep_id=307247'; }
ul_bili_tw() { ul_bili 'avid=50762638&cid=100279344&ep_id=268176'; }
ul_steam() {
    local cur
    cur=$(ul_curl -H 'cookie: birthtime=0; mature_content=1' https://store.steampowered.com/app/761830 | grep -oE '"priceCurrency" content="[A-Z]+"' | head -n1 | grep -oE '[A-Z]+"$' | tr -d '"')
    if [[ -n $cur ]]; then echo "ok|$cur"; else echo "unk|"; fi
}

UL_CHECKS=(netflix youtube chatgpt claude gemini bili_cn bili_tw steam)
UL_NAMES=("Netflix" "YouTube Premium" "ChatGPT / OpenAI" "Claude (API)" "Google Gemini" "Bilibili CN mainland" "Bilibili HK/MO/TW" "Steam store")

unlock_scan() {
    local i
    for i in "${!UL_CHECKS[@]}"; do "ul_${UL_CHECKS[i]}" >"$WORKDIR/ul.$i" 2>/dev/null & done
    wait
}

test_unlock() {
    sec unlock "$(L n_unlock)"
    has curl || { warn "$(L w_need_curl)"; return; }
    spinner_run "$(L sp_unlock)" unlock_scan
    tbl_head 24,12,26 "$(L th_service)" "$(L th_status)" "$(L th_region)"
    local i r st detail label
    for i in "${!UL_CHECKS[@]}"; do
        r=$(cat "$WORKDIR/ul.$i" 2>/dev/null); st=${r%%|*}; detail=${r#*|}
        case $st in
            ok)   label=$(L v_unlocked) ;;
            no)   label=$(L v_blocked) ;;
            part) label=$(L v_partial) ;;
            *)    label=$(L v_unknown2) ;;
        esac
        tbl_row "${UL_NAMES[i]}" "$label" "${detail:--}"
    done
    note "$(L nt_unlock)"
}

# =============================================================================
# Test: China routes  (latency + traceroute AS path to the three carriers)
# =============================================================================
ROUTE_TARGETS=(
    "ct|bj|219.141.136.12" "cu|bj|202.106.195.68" "cm|bj|221.179.155.161"
    "ct|sh|202.96.209.133" "cu|sh|210.22.97.1"    "cm|sh|211.136.112.200"
    "ct|gz|58.60.188.222"  "cu|gz|210.21.196.6"   "cm|gz|120.196.165.24"
)

route_probe() {  # route_probe <idx> <ip>
    local i=$1 ip=$2 opt=(-n -q 1 -w 1 -m 24)
    [[ $OS_TYPE == linux ]] && (( $(id -u) == 0 )) && opt+=(-I)   # ICMP probes need root; UDP otherwise
    has ping && ping -c 4 "$ip" >"$WORKDIR/rt.$i.ping" 2>&1 &
    traceroute "${opt[@]}" "$ip" >"$WORKDIR/rt.$i.trace" 2>/dev/null
    wait
}

route_scan() {
    local i=0 e ip
    for e in "${ROUTE_TARGETS[@]}"; do
        ip=${e##*|}
        route_probe "$i" "$ip" &
        i=$((i + 1))
    done
    wait
    # resolve the origin AS of every public hop once (12 lookups in parallel)
    local n=0 hop
    cat "$WORKDIR"/rt.*.trace 2>/dev/null | awk '$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ {print $2}' | sort -u >"$WORKDIR/hops.txt"
    : >"$WORKDIR/asn.map"
    while read -r hop; do
        is_public_v4 "$hop" || continue
        ( printf '%s %s\n' "$hop" "$(asn_of "$hop")" >>"$WORKDIR/asn.map" ) &
        (( ++n % 12 == 0 )) && wait
    done <"$WORKDIR/hops.txt"
    wait
}

route_class() {  # route_class "<AS path>" -> line type, judged by the first China-side AS
    local first="" a
    for a in $1; do
        case $a in 4134|4809|4837|9929|10099|9808|58453|58807|23764) first=$a; break ;; esac
    done
    case $first in
        4809)  echo "CN2 GIA" ;;
        4134)  [[ " $1 " == *" 4809 "* ]] && echo "CN2 GT" || echo "163 (AS4134)" ;;
        9929)  echo "CU 9929" ;;
        10099) echo "CUG (AS10099)" ;;
        4837)  echo "CU 4837" ;;
        58807) echo "CMIN2" ;;
        58453) echo "CMI (AS58453)" ;;
        9808)  echo "CMNET (AS9808)" ;;
        23764) echo "CTG (AS23764)" ;;
        *)     echo "-" ;;
    esac
}

test_route() {
    sec route "$(L n_route)"
    has traceroute || { warn "$(L w_no_traceroute)"; kv "$(L k_result)" "$(L v_skipped)"; return; }
    spinner_run "$(L sp_route)" route_scan
    tbl_head 26,10,7,14,36 "$(L th_target)" "$(L th_lat)" "$(L th_loss)" "$(L th_routecls)" "$(L th_aspath)"
    local i=0 e car city ip lat loss path hops cls label shown
    for e in "${ROUTE_TARGETS[@]}"; do
        IFS='|' read -r car city ip <<<"$e"
        label="$(L "c_$car") $(L "city_$city")"
        lat=$(awk '/min\/avg\/max/{sub(/.*= */,""); split($0,a,"/"); print a[2]}' "$WORKDIR/rt.$i.ping" 2>/dev/null)
        loss=$(sed -n 's/.* \([0-9.]*\)% packet loss.*/\1/p' "$WORKDIR/rt.$i.ping" 2>/dev/null | head -n1)
        hops=$(awk '$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ {print $2}' "$WORKDIR/rt.$i.trace" 2>/dev/null)
        path=$(awk 'NR==FNR { if ($2 != "") m[$1] = $2; next } ($1 in m) && m[$1] != last { printf "%s ", m[$1]; last = m[$1] }' "$WORKDIR/asn.map" - <<<"$hops")
        path=${path% }
        cls=$(route_class "$path")
        shown=$(sed 's/\([0-9][0-9]*\)/AS\1/g; s/ / › /g' <<<"$path")
        (( ${#shown} > 36 )) && shown="${shown:0:35}…"
        if [[ -n $lat ]]; then lat="$(awk -v v="$lat" 'BEGIN{printf "%.1f ms", v}')"; else lat=$(L v_timeout); fi
        tbl_row "$label" "$lat" "${loss:--}${loss:+%}" "$cls" "${shown:--}"
        i=$((i + 1))
    done
    note "$(L nt_route)"
}

# =============================================================================
# Test: multi-region download  (bench.sh style, single connection)
# =============================================================================
MULTI_TARGETS=(
    "@loc_tokyo|https://hnd-jp-ping.vultr.com/vultr.com.100MB.bin"
    "Singapore (Hetzner)|https://sin-speed.hetzner.com/100MB.bin"
    "Sydney (Vultr)|https://syd-au-ping.vultr.com/vultr.com.100MB.bin"
    "@loc_fra|https://fra-de-ping.vultr.com/vultr.com.100MB.bin"
    "@loc_lon|https://lon-gb-ping.vultr.com/vultr.com.100MB.bin"
    "Falkenstein (Hetzner)|https://fsn1-speed.hetzner.com/100MB.bin"
    "Roubaix (OVH)|https://proof.ovh.net/files/100Mb.dat"
    "@loc_nwk|https://nj-us-ping.vultr.com/vultr.com.100MB.bin"
    "Ashburn (Hetzner)|https://ash-speed.hetzner.com/100MB.bin"
    "@loc_fre|https://sjo-ca-us-ping.vultr.com/vultr.com.100MB.bin"
    "Hillsboro (Hetzner)|https://hil-speed.hetzner.com/100MB.bin"
    "Sao Paulo (Vultr)|https://sao-br-ping.vultr.com/vultr.com.100MB.bin"
)
dl_probe() {  # dl_probe <url> -> "<bytes/s> <http code>" (first 30 MB, at most 8 s)
    curl -s -L -o /dev/null --connect-timeout 4 -m 8 -r 0-29999999 -w '%{speed_download} %{http_code}' "$1" 2>/dev/null
}
test_multi() {
    sec multi "$(L n_multi)"
    has curl || { warn "$(L w_need_curl)"; return; }
    tbl_head 28,16 "$(L th_loc)" "$(L th_dl)"
    local e name url r spd code
    for e in "${MULTI_TARGETS[@]}"; do
        name=${e%%|*}; url=${e#*|}
        [[ $name == @* ]] && name=$(L "${name#@}")
        r=$(spinner_run "$(L sp_multi "$name")" dl_probe "$url"); spd=${r% *}; code=${r##* }
        if [[ $code == 200 || $code == 206 ]] && awk -v s="${spd:-0}" 'BEGIN{exit !(s > 1000)}'; then
            tbl_row "$name" "$(human_speed "$spd")"
        else
            tbl_row "$name" "$(L v_failed)"
        fi
    done
    note "$(L nt_multi)"
}

# =============================================================================
# Test: iperf3 against public servers  (YABS style)
# =============================================================================
IPERF_TARGETS=(
    "London (Clouvider)|lon.speedtest.clouvider.net|5200|5209"
    "Amsterdam (Eranium)|iperf-ams-nl.eranium.net|5201|5210"
    "Frankfurt (Leaseweb)|speedtest.fra1.de.leaseweb.net|5201|5210"
    "New York (Clouvider)|nyc.speedtest.clouvider.net|5200|5209"
    "Los Angeles (Clouvider)|la.speedtest.clouvider.net|5200|5209"
    "Fremont (HE)|iperf.he.net|5201|5201"
    "Singapore (Leaseweb)|speedtest.sin1.sg.leaseweb.net|5201|5210"
    "Tokyo (Leaseweb)|speedtest.tyo11.jp.leaseweb.net|5201|5210"
    "Hong Kong (Leaseweb)|speedtest.hkg12.hk.leaseweb.net|5201|5210"
)
iperf_mbps() {  # iperf_mbps <host> <port> [-R] -> receiver-side Mbps, empty on failure
    local out
    out=$(run_to 25 iperf3 -c "$1" -p "$2" -P 4 -t 5 -f m ${3:-} 2>/dev/null)
    awk '/receiver/ {
            for (i = 1; i <= NF; i++) if ($i ~ /bits\/sec/) { v = $(i - 1); u = $i }
            val = (u ~ /^G/) ? v * 1000 : (u ~ /^K/) ? v / 1000 : v
            if ($0 ~ /\[SUM\]/) sum = val; else last = val
        }
        END { r = (sum != "") ? sum : last; if (r != "" && r + 0 > 0) printf "%.0f", r }' <<<"$out"
}
iperf_pair() {  # iperf_pair <host> <lo> <hi> -> "up down" Mbps ("" for failed side)
    local host=$1 lo=$2 hi=$3 try p up="" down=""
    for try in 1 2 3; do
        p=$(( lo + RANDOM % (hi - lo + 1) ))
        up=$(iperf_mbps "$host" "$p")
        [[ -n $up ]] && break
    done
    if [[ -n $up ]]; then
        for try in 1 2; do
            p=$(( lo + RANDOM % (hi - lo + 1) ))
            down=$(iperf_mbps "$host" "$p" -R)
            [[ -n $down ]] && break
        done
    fi
    printf '%s %s' "${up:--}" "${down:--}"
}
test_iperf() {
    sec iperf "$(L n_iperf)"
    has iperf3 || { warn "$(L w_no_iperf)"; kv "$(L k_result)" "$(L v_skipped)"; return; }
    tbl_head 28,16,16 "$(L th_loc)" "$(L th_up)" "$(L th_dl)"
    local e name host lo hi r up down
    for e in "${IPERF_TARGETS[@]}"; do
        IFS='|' read -r name host lo hi <<<"$e"
        r=$(spinner_run "$(L sp_iperf "$name")" iperf_pair "$host" "$lo" "$hi"); up=${r% *}; down=${r#* }
        [[ $up =~ ^[0-9]+$ ]] && up="$up Mbps" || up=$(L v_failed)
        [[ $down =~ ^[0-9]+$ ]] && down="$down Mbps" || down="-"
        tbl_row "$name" "$up" "$down"
    done
    note "$(L nt_iperf)"
}

# =============================================================================
# JSON export  (-j FILE)
# =============================================================================
export_json() {
    awk -F'\t' -v host="$(host_name)" -v ts="$(date '+%Y-%m-%dT%H:%M:%S%z')" -v ver="$VERSION" -v prog="$PROG" '
    function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return s }
    function endtable() { if (intable) { tables = tables (nt++ ? ", " : "") "{\"columns\": [" cols "], \"rows\": [" rows "]}"; intable = 0 } }
    function endsec() {
        if (!insec) return
        endtable()
        printf "%s\n    {\"id\": \"%s\", \"title\": \"%s\", \"items\": [%s], \"tables\": [%s], \"notes\": [%s]}", (ns++ ? "," : ""), id, title, items, tables, notes
        insec = 0
    }
    BEGIN { printf "{\n  \"program\": \"%s\",\n  \"version\": \"%s\",\n  \"host\": \"%s\",\n  \"generated\": \"%s\",\n  \"sections\": [", esc(prog), esc(ver), esc(host), esc(ts) }
    $1 == "S" { endsec(); id = esc($2); title = esc($3); items = ""; tables = ""; notes = ""; ni = 0; nt = 0; nn = 0; intable = 0; insec = 1; next }
    $1 == "K" { items = items (ni++ ? ", " : "") "{\"key\": \"" esc($3) "\", \"value\": \"" esc($4) "\"}"; next }
    $1 == "H" { endtable(); intable = 1; cols = ""; rows = ""; nr = 0
                for (i = 3; i <= NF; i++) { h[i - 2] = esc($i); cols = cols (i > 3 ? ", " : "") "\"" h[i - 2] "\"" } next }
    $1 == "R" { r = ""; for (i = 3; i <= NF; i++) r = r (i > 3 ? ", " : "") "\"" h[i - 2] "\": \"" esc($i) "\""
                rows = rows (nr++ ? ", " : "") "{" r "}"; next }
    $1 == "N" { notes = notes (nn++ ? ", " : "") "\"" esc($3) "\""; next }
    END { endsec(); printf "\n  ]\n}\n" }' "$RESULT_FILE" >"$1"
}

# =============================================================================
# HTML report
# =============================================================================
html_esc() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }

export_html() {
    local out="$1" host ts
    host=$(host_name | html_esc); ts=$(date '+%Y-%m-%d %H:%M:%S %Z')
    {
    cat <<EOF
<!DOCTYPE html>
<html lang="$(L html_lang)"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${PROG} · $(L html_title) · ${host}</title>
<style>
:root{--bg:#0f1419;--card:#171d24;--line:#26303b;--fg:#d8dee6;--mut:#8593a3;--acc:#4fb3ff;--ok:#5fd38d}
@media (prefers-color-scheme:light){:root{--bg:#f4f6f9;--card:#fff;--line:#e3e8ee;--fg:#1c2430;--mut:#66727f;--acc:#0a6fd6;--ok:#1a8f4c}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.55 -apple-system,"Segoe UI","Noto Sans TC","Noto Sans SC","PingFang TC",sans-serif}
header{padding:28px 24px 8px;max-width:1360px;margin:auto}
h1{margin:0;font-size:22px;letter-spacing:.5px}h1 span{color:var(--acc)}
.meta{color:var(--mut);font-size:13px;margin-top:4px}
nav{max-width:1360px;margin:12px auto 0;padding:0 24px;display:flex;flex-wrap:wrap;gap:6px}
nav a{font-size:12.5px;color:var(--fg);text-decoration:none;border:1px solid var(--line);padding:4px 10px;border-radius:999px;background:var(--card)}
nav a:hover{border-color:var(--acc);color:var(--acc)}
main{max-width:1360px;margin:auto;padding:16px 24px 40px;column-width:600px;column-gap:16px}
section{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:16px 18px;overflow-x:auto;display:inline-block;width:100%;margin:0 0 16px;break-inside:avoid;-webkit-column-break-inside:avoid;page-break-inside:avoid}
h2{font-size:15px;margin:0 0 10px;padding-bottom:8px;border-bottom:1px solid var(--line)}
table{border-collapse:collapse;width:100%;font-size:13px;margin-bottom:6px}
td,th{padding:5px 8px;text-align:left;vertical-align:top;border-bottom:1px solid var(--line)}
tr:last-child td{border-bottom:0}
table.kv td:first-child{color:var(--mut);white-space:nowrap;width:38%}
table.grid th{color:var(--mut);font-weight:600;white-space:nowrap}
table.grid td{font-variant-numeric:tabular-nums;white-space:nowrap}
table.grid td:last-child{white-space:normal;overflow-wrap:anywhere}
.note{color:var(--mut);font-size:12px;margin:8px 0 0}
.ok{color:var(--ok)}
footer{text-align:center;color:var(--mut);font-size:12px;padding-bottom:30px}
@media print{body{background:#fff}section{box-shadow:none}}
</style></head><body>
<header><h1><span>${PROG}</span> $(L html_title)</h1>
<div class="meta">$(L html_host): ${host} · $(L html_mode): $(L "$MODE_KEY") · $(L html_time): ${ts} · v${VERSION}</div></header>
<nav>
EOF
    awk -F'\t' '$1=="S"{t=$3;gsub(/&/,"\\&amp;",t);gsub(/</,"\\&lt;",t);printf "<a href=\"#%s\">%s</a>\n",$2,t}' "$RESULT_FILE"
    echo "</nav><main>"
    awk -F'\t' '
    function esc(s){gsub(/&/,"\\&amp;",s);gsub(/</,"\\&lt;",s);gsub(/>/,"\\&gt;",s);return s}
    function closetbl(){ if(intbl){print "</table>"; intbl=0} }
    function closesec(){ closetbl(); if(insec){print "</section>"; insec=0} }
    $1=="S"{ closesec(); cls="";
             printf "<section id=\"%s\"%s><h2>%s</h2>\n",$2,cls,esc($3); insec=1; next }
    $1=="K"{ if(intbl!=1){closetbl(); print "<table class=\"kv\">"; intbl=1}
             v=esc($4); if(v ~ /✔|Mbps|Gbps|MB\/s|GB\/s|MiB\/sec|events\/s/) v="<span class=\"ok\">" v "</span>";
             printf "<tr><td>%s</td><td>%s</td></tr>\n",esc($3),v; next }
    $1=="H"{ closetbl(); print "<table class=\"grid\"><tr>"; for(i=3;i<=NF;i++) printf "<th>%s</th>",esc($i); print "</tr>"; intbl=2; next }
    $1=="R"{ printf "<tr>"; for(i=3;i<=NF;i++) printf "<td>%s</td>",esc($i); print "</tr>"; next }
    $1=="N"{ closetbl(); printf "<p class=\"note\">%s</p>\n",esc($3); next }
    END{ closesec() }' "$RESULT_FILE"
    cat <<EOF
</main>
<footer>Generated by ${PROG} v${VERSION} · $(platform_label | html_esc)</footer>
</body></html>
EOF
    } >"$out"
}

# =============================================================================
# Paged result viewer
# =============================================================================
render_section() {  # redraw one section from the TSV store
    local id="$1" w=() t f c i out line all
    while IFS= read -r line; do
        IFS=$'\t' read -r -a all <<<"$line"
        t=${all[0]}; f=("${all[@]:2}")
        case $t in
            S) printf ' %s%s▌ %s%s\n' "$C_B" "$C_BLU" "${f[0]}" "$C_RST"; hr ;;
            K) printf '  %s : %s\n' "$(pad "${f[0]}" 20)" "${f[1]}" ;;
            N) printf '  %s%s%s\n' "$C_DIM" "${f[0]}" "$C_RST" ;;
            W) IFS=',' read -r -a w <<<"${f[0]}" ;;
            H|R) out="  "; i=0
                 for c in "${f[@]}"; do out+="$(pad "$c" "${w[i]:-12}") "; i=$((i+1)); done
                 if [[ $t == H ]]; then printf '\n%s%s%s\n' "$C_B" "$out" "$C_RST"; else printf '%s\n' "$out"; fi ;;
        esac
    done < <(awk -F'\t' -v id="$id" '$2==id' "$RESULT_FILE")
}

pager() {
    local secs=() n p=0 k i s fn
    while IFS= read -r s; do secs+=("$s"); done < <(awk -F'\t' '$1=="S"{print $2}' "$RESULT_FILE")
    n=${#secs[@]}
    (( n == 0 )) && return
    while true; do
        cls
        printf ' %s%s · %s%s   %s%s%s   ' "$C_B" "$PROG" "$(L pg_title)" "$C_RST" "$C_CYN" "$(L pg_page $((p+1)) "$n")" "$C_RST"
        for ((i = 0; i < n; i++)); do if ((i == p)); then printf '%s●%s' "$C_CYN" "$C_RST"; else printf '%s○%s' "$C_DIM" "$C_RST"; fi; done
        echo; echo
        render_section "${secs[p]}"
        echo; hr '='
        printf ' %s%s%s\n' "$C_B" "$(L pg_help)" "$C_RST"
        k=$(tty_read)
        if [[ $k == $'\033' ]]; then k=$(tty_read); k+=$(tty_read); fi
        case $k in
            n|N|l|' '|'[C') (( p < n-1 )) && p=$((p+1)) ;;
            p|P|'[D')       (( p > 0 )) && p=$((p-1)) ;;
            [1-9])          (( k <= n )) && p=$((k-1)) ;;
            a|A)            cls; for s in "${secs[@]}"; do render_section "$s"; echo; done
                            printf '%s%s%s' "$C_DIM" "$(L anykey)" "$C_RST"; tty_read >/dev/null ;;
            h|H)            echo; printf ' %s' "$(L pg_file "${HTML_OUT:-kbench-report.html}")"
                            fn=$(tty_line); fn=${fn:-${HTML_OUT:-kbench-report.html}}
                            export_html "$fn" && printf ' %s%s%s' "$C_GRN" "$(L pg_saved "$(abs_path "$fn")")" "$C_RST"
                            sleep 1.5 ;;
            q|Q)            return ;;
        esac
    done
}
abs_path() { if [[ $1 == /* ]]; then printf '%s' "$1"; else printf '%s/%s' "$PWD" "${1#./}"; fi; }

# =============================================================================
# Run flow
# =============================================================================
banner() {
    printf '%s' "$C_CYN"
    cat <<'EOF'
   _  __ ____                  _
  | |/ /| __ )  ___  _ __   ___| |__
  | ' / |  _ \ / _ \| '_ \ / __| '_ \
  | . \ | |_) |  __/| | | | (__| | | |
  |_|\_\|____/ \___||_| |_|\___|_| |_|
EOF
    printf '%s  %s v%s · %s\n' "$C_RST" "$PROG" "$VERSION" "$(L tagline)"
}

run_tests() {
    local ids=("$@") start id k
    auto_deps "${ids[@]}"
    : >"$RESULT_FILE"
    start=$(now)
    cls
    banner
    printf '  %s%s%s\n' "$C_DIM" "$(L r_info "$(L "$MODE_KEY")" "${#ids[@]}" "$(date '+%Y-%m-%d %H:%M:%S')")" "$C_RST"
    printf '  %s%s%s\n' "$C_DIM" "$(L plat_line "$(platform_label)" "$(tools_line)")" "$C_RST"
    for id in "${ids[@]}"; do "test_$id"; done
    echo; hr '='
    printf '  %s%s%s\n' "$C_GRN" "$(L r_done "$(awk -v e="$(elapsed "$start")" 'BEGIN{printf "%.1f", e}')")" "$C_RST"
    if [[ -n $HTML_OUT ]]; then
        export_html "$HTML_OUT" && printf '  %s%s%s\n' "$C_GRN" "$(L r_html "$(abs_path "$HTML_OUT")")" "$C_RST"
    fi
    if [[ -n $JSON_OUT ]]; then
        export_json "$JSON_OUT" && printf '  %s%s%s\n' "$C_GRN" "$(L r_json "$(abs_path "$JSON_OUT")")" "$C_RST"
    fi
    if [[ $INTERACTIVE -eq 1 && $PAGER -eq 1 ]]; then
        printf '\n  %s%s%s ' "$C_DIM" "$(L r_view)" "$C_RST"
        k=$(tty_read); [[ $k != q && $k != Q ]] && pager
    fi
}

# -----------------------------------------------------------------------------
# Interactive paged menu
# -----------------------------------------------------------------------------
menu_header() {
    cls; banner; echo
    local tabs=(tab_main tab_custom tab_settings) i
    printf ' '
    for ((i = 0; i < ${#tabs[@]}; i++)); do
        if [[ $i -eq $1 ]]; then printf '%s%s %s %s ' "$C_REV" "$C_B" "$(L "${tabs[i]}")" "$C_RST"
        else printf '%s %s %s ' "$C_DIM" "$(L "${tabs[i]}")" "$C_RST"; fi
    done
    echo; hr
}
onoff() { if [[ $1 == 1 ]]; then L on; else L off; fi; }
status_line() {
    printf '  %s%s%s\n' "$C_DIM" "$(L st_line "${HTML_OUT:-$(L off)}" "$(onoff "$MASK_IP")" "${IO_DIR:-$PWD}" "$(L lang_name)")" "$C_RST"
    printf '  %s%s%s\n' "$C_DIM" "$(L plat_line "$(platform_label)" "$(tools_line)")" "$C_RST"
}
menu_item() { printf '  %s%s%s) %s %s%s%s\n' "$C_B" "$1" "$C_RST" "$(pad "$2" 14)" "$C_DIM" "$3" "$C_RST"; }

page_main() {
    local k
    while true; do
        menu_header 0; echo
        menu_item 1 "$(L m_quick)"      "$(L mm_quick)"
        menu_item 2 "$(L m_full)"       "$(L mm_full)"
        menu_item 3 "$(L tab_custom)"   "$(L mm_custom)"
        menu_item 4 "$(L tab_settings)" "$(L mm_settings)"
        [[ -s $RESULT_FILE ]] && menu_item v "$(L mm_view)" ""
        menu_item q "$(L mm_quit)" ""
        echo; status_line; echo
        printf '  %s' "$(L mm_prompt)"
        k=$(tty_read)
        case $k in
            1) MODE_KEY=m_quick; run_tests "${QUICK_SET[@]}" ;;
            2) MODE_KEY=m_full;  run_tests "${FULL_SET[@]}" ;;
            3|$'\t') page_custom ;;
            4) page_settings ;;
            v|V) [[ -s $RESULT_FILE ]] && pager ;;
            $'\033') tty_read >/dev/null; [[ $(tty_read) == C ]] && page_custom ;;
            q|Q) cls; exit 0 ;;
        esac
    done
}

page_custom() {
    local i id k mark tag sel n
    while true; do
        menu_header 1; echo
        for ((i = 0; i < ${#TEST_IDS[@]}; i++)); do
            id=${TEST_IDS[i]}
            mark="[ ]"; [[ $PICKED == *" $id "* ]] && mark="${C_GRN}[✔]${C_RST}"
            if [[ $id == gb || $id == ookla ]]; then tag=$(L tag_opt)
            elif [[ " ${QUICK_SET[*]} " == *" $id "* ]]; then tag=$(L tag_quick)
            else tag=$(L tag_full); fi
            printf '  %s%2d%s) %s %s %s%s · %s%s\n' "$C_B" $((i+1)) "$C_RST" "$mark" "$(pad "$(L "n_$id")" 22)" "$C_DIM" "$tag" "$(L "d_$id")" "$C_RST"
        done
        printf '\n  %s%s%s\n\n' "$C_B" "$(L cu_help)" "$C_RST"
        status_line
        printf '  > '
        k=$(tty_line)
        case $k in
            a|A) PICKED=" ${FULL_SET[*]} " ;;
            c|C) PICKED=" " ;;
            r|R|'')
                sel=(); for id in "${TEST_IDS[@]}"; do [[ $PICKED == *" $id "* ]] && sel+=("$id"); done
                if (( ${#sel[@]} )); then MODE_KEY=m_custom; run_tests "${sel[@]}"; fi ;;
            b|B|q|Q) return ;;
            *) for n in ${k//,/ }; do
                   [[ $n =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#TEST_IDS[@]} )) || continue
                   id=${TEST_IDS[n-1]}
                   if [[ $PICKED == *" $id "* ]]; then PICKED=${PICKED/ $id / }; else PICKED+="$id "; fi
               done ;;
        esac
    done
}

page_settings() {
    local k v i
    while true; do
        menu_header 2; echo
        printf '  %s1%s) %s : %s\n' "$C_B" "$C_RST" "$(pad "$(L se_html)" 20)"  "${HTML_OUT:-$(L off)}"
        printf '  %s2%s) %s : %s\n' "$C_B" "$C_RST" "$(pad "$(L se_mask)" 20)"  "$(onoff "$MASK_IP")"
        printf '  %s3%s) %s : %s\n' "$C_B" "$C_RST" "$(pad "$(L se_iodir)" 20)" "${IO_DIR:-$PWD}"
        printf '  %s4%s) %s : %s\n' "$C_B" "$C_RST" "$(pad "$(L se_speed)" 20)" "$(L se_speed_v "$SPEED_TIME" "$SPEED_THREADS")"
        printf '  %s5%s) %s : %s  %s(en / 繁體中文 / 简体中文)%s\n' "$C_B" "$C_RST" "$(pad "$(L se_lang)" 20)" "$(L lang_name)" "$C_DIM" "$C_RST"
        printf '  %s6%s) %s : %s  %s%s%s\n' "$C_B" "$C_RST" "$(pad "$(L se_deps)" 20)" "$(L se_deps_v "$(pkg_label)")" "$C_DIM" "$(tools_line)" "$C_RST"
        printf '\n  %s%s%s' "$C_B" "$(L back)" "$C_RST"
        k=$(tty_read)
        case $k in
            1) if [[ -n $HTML_OUT ]]; then HTML_OUT=""; else
                   v="kbench-$(date +%Y%m%d-%H%M).html"
                   printf '\n  %s' "$(L se_fname "$v")"; HTML_OUT=$(tty_line); HTML_OUT=${HTML_OUT:-$v}; fi ;;
            2) MASK_IP=$(( 1 - MASK_IP )) ;;
            3) printf '\n  %s' "$(L se_dir)"; v=$(tty_line); [[ -d $v && -w $v ]] && IO_DIR="$v" ;;
            4) printf '\n  %s' "$(L se_secs)"; v=$(tty_line); [[ $v =~ ^[0-9]+$ ]] && (( v >= 3 && v <= 30 )) && SPEED_TIME=$v
               printf '  %s' "$(L se_threads)"; v=$(tty_line); [[ $v =~ ^[0-9]+$ ]] && (( v >= 1 && v <= 16 )) && SPEED_THREADS=$v ;;
            5) for ((i = 0; i < ${#LANGS[@]}; i++)); do [[ ${LANGS[i]} == "$LANG_CODE" ]] && break; done
               LANG_CODE=${LANGS[(i + 1) % ${#LANGS[@]}]} ;;
            6) echo; install_deps; printf '\n  %s%s%s' "$C_DIM" "$(L anykey)" "$C_RST"; tty_read >/dev/null ;;
            *) return ;;
        esac
    done
}

# -----------------------------------------------------------------------------
# CLI
# -----------------------------------------------------------------------------
usage() {
    printf '%s v%s - %s\n\n%s\n' "$PROG" "$VERSION" "$(L tagline)" "$(L u_usage)"
    local k
    for k in u_none u_q u_f u_t u_o u_j u_m u_d u_L u_i u_k u_nd u_y u_n u_l u_h; do
        if [[ $k == u_q ]]; then printf '  %s\n' "$(L u_q "${QUICK_SET[*]}")"
        elif [[ $k == u_f ]]; then printf '  %s\n' "$(L u_f "${FULL_SET[*]}")"
        else printf '  %s\n' "$(L "$k")"; fi
    done
}

main() {
    local sel=() cli=0 id deps=0 a
    # pass 1: language first, so errors/help are translated
    local prev=""
    for a in "$@"; do
        if [[ $prev == -L || $prev == --lang ]]; then set_lang "$a" || { L e_lang "$a"; echo; exit 1; }; fi
        prev=$a
    done
    while [[ $# -gt 0 ]]; do
        case $1 in
            -q|--quick) sel=("${QUICK_SET[@]}"); MODE_KEY=m_quick; cli=1 ;;
            -f|--full)  sel=("${FULL_SET[@]}");  MODE_KEY=m_full;  cli=1 ;;
            -t|--tests) IFS=',' read -r -a sel <<<"${2:-}"; MODE_KEY=m_custom; cli=1; shift ;;
            -o|--html)  HTML_OUT="${2:-}"; shift ;;
            -j|--json)  JSON_OUT="${2:-}"; shift ;;
            -m|--mask)  MASK_IP=1 ;;
            -d|--dir)   IO_DIR="${2:-}"; shift ;;
            -L|--lang)  shift ;;
            -i|--install-deps) deps=1 ;;
            -k|--keep-deps) KEEP_DEPS=1 ;;
            --no-deps)  NO_DEPS=1 ;;
            -y|--yes)   ASSUME_YES=1 ;;
            -n|--no-pager) PAGER=0 ;;
            -l|--list)  for id in "${TEST_IDS[@]}"; do printf '  %-8s %s - %s\n' "$id" "$(pad "$(L "n_$id")" 16)" "$(L "d_$id")"; done; exit 0 ;;
            -h|--help)  usage; exit 0 ;;
            *) L e_arg "$1"; echo; usage; exit 1 ;;
        esac
        shift
    done

    detect_platform
    [[ $OS_TYPE == other ]] && { L e_os "$(uname -s)"; echo; exit 1; }

    if (( deps )); then
        install_deps yes
        (( cli )) || exit 0
    fi

    if (( cli )); then
        for id in "${sel[@]}"; do [[ " ${TEST_IDS[*]} " == *" $id "* ]] || { L e_test "$id"; echo; exit 1; }; done
        (( TTY_OK )) && [[ -t 1 ]] || INTERACTIVE=0
        run_tests "${sel[@]}"
    else
        (( TTY_OK )) || { L e_nontty; echo; exit 1; }
        # curl is needed by the network tests: offer to install it on first start
        if ! has curl && [[ -n $PKG_MGR ]]; then
            cls; banner; echo
            printf '  %s%s%s\n' "$C_DIM" "$(L plat_line "$(platform_label)" "$(tools_line)")" "$C_RST"
            install_deps
        fi
        page_main
    fi
}

main "$@"
__KBENCH_MAIN__
KBENCH_SELF=$KB_TMP
export KBENCH_SELF
exec "$KB_BASH" "$KB_TMP" "$@"
