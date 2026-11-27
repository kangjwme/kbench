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
@@MAIN@@
__KBENCH_MAIN__
KBENCH_SELF=$KB_TMP
export KBENCH_SELF
exec "$KB_BASH" "$KB_TMP" "$@"
