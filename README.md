# KBench

A cross-platform server benchmark with a paged CLI menu, quick/full modes, single-test selection, HTML reports and i18n (English / 繁體中文 / 简体中文).

## One command, any system

```bash
curl -fsSL https://kangjwme.github.io/kbench/kbench.sh | sh
wget -qO-  https://kangjwme.github.io/kbench/kbench.sh | sh        # systems without curl (Alpine, BusyBox)

# with options
curl -fsSL https://kangjwme.github.io/kbench/kbench.sh | sh -s -- -q -o report.html
curl -fsSL https://kangjwme.github.io/kbench/kbench.sh | sh -s -- -L zh-tw
```

Also available from the raw URL: `https://raw.githubusercontent.com/kangjwme/kbench/main/dist/kbench.sh`.

How it adapts:

1. **Launcher (POSIX sh).** The first part of `kbench.sh` runs under any `sh` (dash, BusyBox ash, bash, zsh). It looks for bash and, if there is none (Alpine, FreeBSD, OpenBSD), offers to install it with the native package manager.
2. **Main program (bash 3.2+).** It works with the stock bash on macOS, so Homebrew isn't needed. The launcher extracts it to a temp file, runs it, and deletes the file on exit.
3. **OS adapters.** Each test reads system data the native way for the platform:

| | Linux | macOS | FreeBSD / OpenBSD / NetBSD |
|---|---|---|---|
| CPU / memory | `/proc`, `lscpu` | `sysctl`, `vm_stat` | `sysctl`, `dmesg.boot`, `swapinfo` |
| Virtualization | `systemd-detect-virt`, DMI, containers | `kern.hv_vmm_present` | `kern.vm_guest`, jails |
| Network | `/sys/class/net`, `ip` / `ifconfig` | `ifconfig`, `route`, `scutil` | `ifconfig`, `route`, `tcp.cc` |
| Disks | `df -Pk`, `/proc/mounts`, `lsblk` / `/sys/block` | `df -Pk`, `mount`, `diskutil` (APFS-aware) | `df -Pk`, `mount`, `geom` (ZFS-aware) |
| dd flavour | GNU (`fdatasync`, `O_DIRECT`) / BusyBox (`fsync`) | BSD | BSD |
| Packages | apt, dnf, yum, apk, pacman, zypper, xbps, opkg, emerge | brew, port | pkg, pkg_add, pkgin |

It also detects WSL, Termux and BusyBox userlands, and finds a high-resolution clock through `$EPOCHREALTIME`, GNU `date`, perl or python.

## Tests

| ID | Mode | What it does |
|---|---|---|
| `sys` | quick | CPU model/cores/cache, AES-NI, VM-x, memory, swap, OS, virtualization, package manager, uptime, load |
| `net` | quick | Public IPv4/IPv6, ASN/location, TCP congestion control, DNS, default route, interfaces |
| `ipq` | full | IP quality (NodeQuality / IPQuality style): datacenter / mobile / proxy flags (ip-api), reverse DNS, BGP prefix and AS (RIPEstat), Google CAPTCHA check, 8 DNSBL blacklists, outbound mail ports 25/465/587 to Gmail, Outlook, Yahoo, QQ and 163 |
| `unlock` | full | Streaming and AI unlock: Netflix (full library vs originals), YouTube Premium, ChatGPT, Claude API, Gemini, Bilibili (mainland and HK/MO/TW), Steam region. Heuristic probes of public endpoints |
| `disk` | quick | Filesystem usage, local disk total, inodes, physical disks (SSD/HDD) with total bytes written/read and power-on hours (via `smartctl`, NVMe and SATA; needs root, not available on VMs) |
| `speed` | quick | Cloudflare multi-thread download/upload, TCP latency, jitter |
| `cpu` | full | `sysbench` if installed, otherwise a built-in prime test; OpenSSL AES-256-GCM / SHA-256 |
| `mem` | full | `sysbench memory`, tmpfs write/read (Linux), kernel memory copy |
| `io` | full | `fio` 4K/64K/512K/1M random R/W with IOPS, otherwise `dd` sequential ×3 |
| `multi` | full | bench.sh style single-connection download from 12 Vultr, Hetzner and OVH locations |
| `iperf` | full | YABS style iperf3 upload/download (`-P 4`, 5 s each way) against public servers in Europe, the US and Asia; needs `iperf3` |
| `latency` | full | TCP connect latency to Cloudflare, Google, HiNet and Vultr regions |
| `route` | full | ECS style China routes: ping loss/latency and traceroute to China Telecom, Unicom and Mobile in Beijing, Shanghai and Guangzhou, with the AS path (Team Cymru DNS) and line type detection (CN2 GIA/GT, 9929, 4837, CUG, CMIN2, CMI); needs `traceroute` |
| `ookla` | optional | Speedtest by Ookla: uses the installed `speedtest` / `speedtest-cli`, otherwise downloads the official CLI to a temp dir (nearest server, latency, jitter, download/upload, result URL) |
| `gb` | optional | Geekbench 6 (Linux only) |

## Options

```
-q, --quick         quick check
-f, --full          full benchmark
-t, --tests LIST    comma-separated test IDs, e.g. -t cpu,mem,io
-o, --html FILE     also write an HTML report
-j, --json FILE     also write the results as JSON
-m, --mask          mask public IPs (safe for sharing)
-d, --dir DIR       directory for the disk I/O test
-L, --lang LANG     en | zh-tw | zh-cn   (or KBENCH_LANG)
-i, --install-deps  permanently install curl / sysbench / fio / smartmontools / iperf3 / traceroute
-k, --keep-deps     keep tools KBench installed itself (default: removed on exit)
    --no-deps       never install missing tools automatically
-y, --yes           answer yes to install prompts (or KBENCH_YES=1)
-n, --no-pager      skip the paged result viewer
-l, --list          list tests
```

## Project layout

```
src/launcher.sh   POSIX sh launcher (finds or installs bash)
src/main.bash     main program (bash 3.2+), including the i18n catalog
build.sh          builds dist/kbench.sh = launcher + embedded main program
dist/kbench.sh    the single file to publish
docs/             GitHub Pages site (index.html + a copy of kbench.sh)
```

Run `sh build.sh` after editing anything in `src/`; it also refreshes `docs/kbench.sh`.

Example: `curl -fsSL https://kangjwme.github.io/kbench/kbench.sh | sh -s -- -t speed,ookla`

## Adding a language

All UI text is in the `CATALOG` block at the top of `src/main.bash`, one line per key: `key|English|繁體中文|简体中文`. To add a language, add a column, a `printf -v "_Mxx_$_k"` line and a case in `set_lang()`.

## Notes

- Missing `curl` / `sysbench` / `fio` / `smartmontools` / `iperf3` / `traceroute` are offered for **temporary** installation before a run (default answer: yes, `-y` skips the prompt). They are installed with the native package manager (apt, dnf/yum, apk, pacman, zypper, xbps, opkg, emerge, brew, port, pkg, pkg_add, pkgin) and removed again when KBench exits; use `-k` to keep them, `-i` to install permanently, `--no-deps` to disable. Dependencies pulled in by the package manager are left in place. `smartmontools` is only requested when a non-virtual disk is present.
- HTTP speed tests measure the path to Cloudflare's nearest PoP. The script warns when an HTTP(S) proxy is set.
- On macOS and the BSDs, the dd read test may include the page cache. The report says so when it applies.
- The disk I/O test writes temporary files (~512 MB) to the I/O directory and deletes them afterwards.
