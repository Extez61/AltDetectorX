#!/usr/bin/env bash
if [ -z "${BASH_VERSION:-}" ] || [ "${BASH_VERSINFO[0]:-0}" -lt 4 ]; then
    echo "AltDetectorX: bash 4+ required / bash 4+ gerekir" >&2
    exit 1
fi

ADX_ORIG_PATH="$PATH"
ADX_INJECT=()
[ -n "${LD_PRELOAD:-}" ] && ADX_INJECT+=("LD_PRELOAD=$LD_PRELOAD")
[ -s /etc/ld.so.preload ] && ADX_INJECT+=("/etc/ld.so.preload")
ADX_BASHENV="${BASH_ENV:-}"
unset LD_PRELOAD BASH_ENV ENV CDPATH GREP_OPTIONS GREP_COLOR GREP_COLORS
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
unalias -a 2>/dev/null
ADX_WATCH=" grep find cat gzip zcat sed awk ps stat od sort date head tail wc tr cut sha256sum base64 lsattr readlink realpath xargs basename dirname printf echo read test type command builtin unset declare local "
ADX_FUNCS=()
while IFS= read -r _f; do
    case "$ADX_WATCH" in *" $_f "*) ADX_FUNCS+=("$_f") ;; esac
    builtin unset -f "$_f"
done < <(builtin compgen -A function)
ADX_PATHHIJACK=()
for _c in grep find cat gzip sed awk ps stat od sort date head tail wc tr cut sha256sum base64 lsattr readlink xargs; do
    _o=$(PATH="$ADX_ORIG_PATH" builtin type -P "$_c" 2>/dev/null)
    _s=$(builtin type -P "$_c" 2>/dev/null)
    if [ -n "$_o" ] && [ -n "$_s" ] && [ "$(readlink -f "$_o")" != "$(readlink -f "$_s")" ]; then ADX_PATHHIJACK+=("$_c=$_o"); fi
done
if locale -a 2>/dev/null | grep -qix 'c\.utf-\?8'; then export LC_ALL=C.UTF-8; fi

ARG_LANG=""; MODE=""; PATHS=0; EXPORT=""; HIDE=0; NOMENU=0; NOELEVATE=0; THREADS=0; NOWIN=0; PARAM_GIVEN=0
FWD=()
usage() {
    cat <<'EOF'
Usage: altdetectorx.sh [options]
  --lang EN|TR        Language (skips the language question)
  --mode quick|normal|deep
  --paths             Show file paths in the report
  --export FILE       Save the report to FILE
  --hide-user         Hide user names in paths
  --no-windows        Do not scan mounted Windows partitions
  --no-menu           Skip the menu
  --no-elevate        Do not ask for root (sudo)
  --threads N         Number of parallel workers
EOF
}
while [ $# -gt 0 ]; do
    case "$1" in
        --lang) ARG_LANG="${2^^}"; shift ;;
        --mode) MODE="${2,,}"; PARAM_GIVEN=1; FWD+=(--mode "$2"); shift ;;
        --paths) PATHS=1; PARAM_GIVEN=1; FWD+=(--paths) ;;
        --export) EXPORT="$2"; PARAM_GIVEN=1; FWD+=(--export "$2"); shift ;;
        --hide-user) HIDE=1; PARAM_GIVEN=1; FWD+=(--hide-user) ;;
        --no-windows) NOWIN=1; PARAM_GIVEN=1; FWD+=(--no-windows) ;;
        --no-menu) NOMENU=1; PARAM_GIVEN=1; FWD+=(--no-menu) ;;
        --no-elevate) NOELEVATE=1 ;;
        --threads) THREADS="$2"; PARAM_GIVEN=1; FWD+=(--threads "$2"); shift ;;
        -h|--help) usage; exit 0 ;;
    esac
    shift
done
case "$MODE" in quick|normal|deep) ;; *) MODE=normal ;; esac
case "$ARG_LANG" in EN|TR) ;; *) ARG_LANG="" ;; esac
[[ "$THREADS" =~ ^[0-9]+$ ]] || THREADS=0

SELF=""
_src="${BASH_SOURCE[0]:-}"
if [ -n "$_src" ] && [ -f "$_src" ]; then SELF=$(realpath -e "$_src" 2>/dev/null); fi

IS_TTY=0; [ -t 0 ] && [ -t 1 ] && IS_TTY=1
if [ -t 1 ]; then
    RS=$'\e[0;40;37m'; K_CY=$'\e[0;40;96m'; K_DC=$'\e[0;40;36m'; K_GR=$'\e[0;40;92m'; K_YE=$'\e[0;40;93m'
    K_RE=$'\e[0;40;91m'; K_MA=$'\e[0;40;95m'; K_DG=$'\e[0;40;90m'; K_WH=$'\e[0;40;97m'; K_GY=$'\e[0;40;37m'
    K_HL=$'\e[0;46;30m'; K_DY=$'\e[0;40;33m'
else
    RS=''; K_CY=''; K_DC=''; K_GR=''; K_YE=''; K_RE=''; K_MA=''; K_DG=''; K_WH=''; K_GY=''; K_HL=''; K_DY=''
fi

TMPD=$(mktemp -d "${TMPDIR:-/tmp}/adx.XXXXXX") || exit 1
ADX_STTY=""
cleanup() {
    if [ -t 1 ]; then printf '\e[0m\e[?25h'; fi
    [ -n "$ADX_STTY" ] && stty "$ADX_STTY" 2>/dev/null
    rm -rf "$TMPD" 2>/dev/null
}
trap cleanup EXIT
trap 'exit 130' INT TERM

ZQ1=(55 59 62 63)
ZQ3=(36 63 34 46)
ZQ2=(122 56 35 122)

codes_to_str() {
    local out="" c
    for c in "$@"; do out+=$(printf "\\$(printf '%03o' "$c")"); done
    printf '%s' "$out"
}
sha_of() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }

SIG_CACHE=""
get_sig_uncached() {
    local cands=() s c x
    s=""; for c in "${ZQ1[@]}" "${ZQ2[@]}" "${ZQ3[@]}" "${ZQ4[@]}"; do x=$(( c ^ 0x5A )); s+=$(codes_to_str "$x"); done
    cands+=("$s")
    cands+=("$(printf '%s' "$ZQB" | base64 -d 2>/dev/null)")
    cands+=("$(codes_to_str "${ZQD[@]}")")
    for s in "${cands[@]}"; do
        [ -n "$s" ] && [ "$(sha_of "$s")" = "$ZQH" ] && { printf '%s' "$s"; return; }
    done
    printf '%s' 'bWFkZSBieSB+ZXh0ZXo2MTA=' | base64 -d
}
get_sig() { [ -z "$SIG_CACHE" ] && SIG_CACHE=$(get_sig_uncached); printf '%s' "$SIG_CACHE"; }
sig_padded() {
    local w=$1 s; s=$(get_sig)
    if (( w < ${#s} + 3 )); then printf '  %s' "$s"; else printf '%*s' "$((w - 1))" "$s"; fi
}

runtime_exit() {
    local m; m=$(codes_to_str 115 101 110 105 32 103 105 100 105 32 115 101 110 105)
    if [ -t 1 ]; then printf '\e[0;40;91m\n  %s\n\e[0m\n' "$m"; else printf '\n  %s\n\n' "$m"; fi
    if [ -n "$SELF" ] && [[ "$SELF" == *.sh ]] && [ -f "$SELF" ]; then rm -f -- "$SELF" 2>/dev/null; fi
    exit 1
}

initialize_runtime() {
    local exp i r=() c1="" c2 c3 c4 x
    for (( i=${#ZQR[@]}-1; i>=0; i-- )); do r+=("${ZQR[$i]}"); done
    exp=$(codes_to_str "${r[@]}")
    for x in "${ZQ1[@]}" "${ZQ2[@]}" "${ZQ3[@]}" "${ZQ4[@]}"; do c1+=$(codes_to_str $(( x ^ 0x5A ))); done
    c2=$(printf '%s' "$ZQB" | base64 -d 2>/dev/null)
    c3=$(codes_to_str "${ZQD[@]}")
    c4=$(sig_padded 60); c4="${c4#"${c4%%[![:space:]]*}"}"
    for x in "$c1" "$c2" "$c3" "$(get_sig)" "$(get_sig_uncached)" "$c4"; do [ "$x" == "$exp" ] || runtime_exit; done
    [ "${#exp}" -eq 17 ] || runtime_exit
    [ "$(sha_of "$exp")" == "$ZQH" ] || runtime_exit
}

declare -A T
set_lang() {
    LANG_CODE="$1"
    if [ "$1" = "EN" ]; then
        T=(
        [m_quick]="Quick Scan" [m_normal]="Normal Scan" [m_deep]="Full Scan"
        [o_paths]="Show file paths" [o_win]="Scan Windows partitions" [o_export]="Save report to desktop" [o_hide]="Hide username" [exit]="Exit"
        [hint]="%s/%s - SELECT     ENTER - CONFIRM     SPACE - TOGGLE     1-2-3 - QUICK PICK     ESC - EXIT"
        [p_system]="# SYSTEM" [p_os]="System" [p_device]="Device" [p_cpu]="CPU" [p_ram]="RAM" [p_gpu]="GPU" [p_boot]="Last boot" [p_disk]="Disk"
        [p_other]="# WINDOWS / VM" [p_wsl]="WSL" [p_win]="Windows" [p_vm]="VM software" [p_scan]="# SCAN SETTINGS"
        [p_par]="Parallelism" [p_prio]="Priority" [p_limit]="File limit" [p_reason]="Reason" [p_root]="Root"
        [v_cores]="%s cores / %s threads" [v_ghz]="%s GHz, load %s%%" [v_free]="%s GB free" [v_ago]="%s days %s hours ago" [v_low]="low"
        [v_threads]="%s threads" [v_mb]="%s MB" [v_yes]="yes" [v_no]="no" [v_skip]="some checks will be skipped" [v_none]="none"
        [v_unknown]="unknown" [v_wsl]="running inside WSL (Windows)" [v_mounted]="mounted: %s" [v_unmounted]="not mounted: %s" [v_diskfree]="%s: %s free of %s"
        [v_nvme]="NVMe SSD" [v_ssd]="SSD" [v_hdd]="HDD" [v_usb]="USB disk" [v_virt]="virtual disk" [v_sys]="[system]"
        [r_nvme]="NVMe SSD: high parallelism" [r_ssd]="SSD: medium-high parallelism" [r_hdd]="HDD: low parallelism (avoids constant disk head seeking)"
        [r_virt]="virtual disk: balanced setting" [r_unknown]="unknown disk type: balanced setting" [r_lowram]="low free RAM" [r_limram]="limited free RAM"
        [r_busy]="CPU is currently busy" [r_manual]="set manually (--threads)"
        [f_stage]="Stage %s/%s: %s" [f_found]="Accounts found : %s" [f_warn]="Warnings       : %s" [f_dirs]="Folders / logs : %s / %s"
        [f_speed]="Speed          : %s folders/s, %s threads" [f_recent]="Recently scanned locations:"
        [ph1]="Environment check" [ph2]="Deleted files" [ph3]="Scanning folders" [ph4]="Windows / other systems" [ph5]="Reading log files"
        [ph6]="Account files" [ph7]="Final checks" [done]="Done"
        [st_trash]="Checking the Trash..." [st_snap]="Looking for snapshots (Timeshift / Snapper / btrfs)..." [st_hist]="Checking shell history..."
        [st_loc]="Location %s/%s:  %s" [st_files]="%s / %s files" [st_win]="Scanning Windows partition: %s"
        [el_ask]="AltDetectorX is requesting root permission (required for a full scan)..." [el_no]="Root permission was not granted. Continuing in limited mode..."
        [starting]="AltDetectorX: starting %s." [closed]="AltDetectorX closed." [press]="Press any key to close..." [reading]="AltDetectorX: reading system information..."
        [saved]="Report saved: %s" [savefail]="Report could not be saved: %s"
        [r_started]="Started   : %s" [r_finished]="Finished  : %s" [r_scan]="Scan      : %s" [r_root]="Root      : %s" [r_user]="User      : %s" [r_sys]="System    : %s"
        [acc_h]="# ACCOUNTS" [acc_n]="%s different accounts found" [acc_none]="No accounts found." [last]="last: %s" [more]="... and %s more files"
        [warn_h]="# WARNINGS" [nowarn]="No warnings." [sum_h]="# SUMMARY"
        [s_dirs]="Folders scanned : %s" [s_logs]="Logs read       : %s" [s_acc]="Account files   : %s" [s_denied]="Inaccessible    : %s" [s_dur]="Duration        : %s s"
        [lv_high]="HIGH" [lv_med]="MEDIUM" [lv_info]="INFO"
        [src_logs]="%s log(s)" [src_acc]="account file" [src_ias]="IAS switch" [src_iasrec]="IAS record" [src_game]="running game"
        [src_meteor]="Meteor Client alt manager" [src_lb]="LiquidBounce alt manager" [src_x]="%s x%s"
        [unknown_loc]="Unknown location" [tag_trash]="[From Trash]" [tag_snap]="[Snapshot %s]" [tag_luser]="[Linux user: %s]" [tag_win]="[Windows: %s]" [tag_wuser]="[Windows user: %s]"
        [offline]="offline"
        [a_notroot]="Not run as root" [d_notroot]="Other users' home folders, snapshots and some checks may not be readable. Run with sudo for a full scan."
        [a_inject]="Library injection is active (LD_PRELOAD)" [d_inject]="%s: code may be injected into every program. Run the scan in a clean session."
        [a_bashenv]="BASH_ENV is set" [d_bashenv]="%s runs before scripts and may try to tamper with the output. This script ignored it."
        [a_func]="Shell command overridden: %s (function)" [d_func]="A function in this session tried to replace the command. This script removed it before scanning."
        [a_pathhj]="Command replaced through PATH: %s" [d_pathhj]="%s comes before the system version; this script uses the system version."
        [a_rc]="Shell startup file changes history or commands" [d_rc]="%s  (%s)"
        [a_trash]="Deleted Minecraft file in the Trash" [d_trash]="%s  (deleted: %s)" [a_trashmany]="The Trash contains %s related deleted items in total" [d_first40]="Only the first 40 are listed."
        [a_snapnone]="No snapshots (Timeshift / Snapper / btrfs)" [d_snapnone]="Older file versions could not be checked."
        [a_snaptool]="Snapshot tool installed but no snapshots found: %s" [d_snaptool]="Snapshots may have been deleted."
        [a_snapdone]="Snapshots scanned: %s" [a_snapdel]="Present in an older snapshot, deleted now" [d_snapdel]="%s  (%s, contains: %s)"
        [a_snapdelmany]="%s files in total present in older snapshots but deleted now"
        [a_histdel]="Shell history: Minecraft files deleted with a command" [d_histdel]="%s  (%s)"
        [a_histclr]="Shell history cleared or disabled" [d_histclr]="%s  (%s)"
        [a_histnull]="Shell history file points to /dev/null" [d_histnull]="%s  (commands are not being recorded)"
        [a_histnone]="No shell history" [d_histnone]="%s  (no history file; it may have been deleted)"
        [a_wipe]="Cleaning / trace removal tool installed: %s" [d_wipe]="Last used: %s" [d_wipeinst]="Installed"
        [a_linklogs]="The logs folder is a link (symlink)" [d_linklogs]="%s -> %s  (logs may have been redirected elsewhere or hidden)"
        [a_linkother]="A Minecraft-related folder is a link (symlink)" [d_link]="%s -> %s"
        [a_iasunread]="IAS account file could not be read" [d_iasunread]="%s  (may be corrupted or modified)"
        [a_iaspart]="IAS account file could not be fully read" [d_iaspart]="%s  (unknown account type: '%s'; %s accounts read, the rest were skipped. This may be a newer IAS version.)"
        [a_iasempty]="IAS account file is empty" [a_iasdir]="IAS folder exists but the account file is missing" [d_iasdir]="%s  (IAS was used, the account file may have been deleted)"
        [a_mod]="Account switcher mod installed" [d_mod]="%s  [%s]  (allows switching accounts from inside the game)"
        [a_meteor]="Cheat client alt manager: Meteor Client" [d_meteor]="%s  [%s]  (%s account names read)"
        [a_wurst]="Cheat client alt manager: Wurst Client" [a_keychain]="Account switcher records: Keychain (account switcher mod)"
        [d_enc]="%s  [%s]  (file is encrypted, account names cannot be read; last modified: %s)"
        [a_nologs]="No logs folder in the game folder" [d_nologs]="%s  (the game was played but there are no logs: they may have been deleted)"
        [a_ro]="The logs folder is read-only" [d_ro]="%s  (%s)" [a_immut]="The logs folder is locked (chattr +i)" [d_immut]="%s  (the game cannot write logs; this is done on purpose)"
        [a_append]="The logs folder is append-only (chattr +a)" [a_empty]="The logs folder is empty"
        [a_latest0]="latest.log is empty (0 bytes)" [d_latest0]="%s  (the game may be starting right now or the log may have been wiped)"
        [a_old]="Logs are older than the last game use" [d_old]="%s  (last log: %s, last game activity: %s); logs may have been deleted or logging may have been disabled"
        [a_logcfg]="Minecraft log configuration has been modified" [d_logcfg]="%s  (writing to latest.log may have been disabled or redirected)"
        [a_cfg4j]="Custom log4j parameter in launcher settings" [d_cfg4j]="%s  (game logging may have been disabled with JVM arguments)"
        [a_proccfg]="Non-standard log4j configuration in the running game" [d_pid]="PID %s: %s" [a_procoff]="Logging is disabled in the running game"
        [a_wsl]="Running inside WSL" [d_wsl]="Windows drive scanned: %s. For a full Windows check, run the Windows version."
        [a_winmnt]="Windows partition mounted (dual boot)" [a_winunm]="Unmounted Windows partition (dual boot)" [d_winunm]="%s (%s): cannot be scanned unless mounted; other accounts may exist there."
        [a_efi]="The UEFI boot menu has a Windows entry"
        [a_vmsoft]="Virtual machine software installed" [a_vmdisk]="Virtual machine disk found" [d_vmdisk]="%s  (%s GB): may contain Minecraft, cannot be scanned"
        [a_wslwin]="Windows partition scanned"
        )
    else
        T=(
        [m_quick]="Hızlı Tarama" [m_normal]="Normal Tarama" [m_deep]="Tam Tarama"
        [o_paths]="Dosya yollarını göster" [o_win]="Windows bölümlerini tara" [o_export]="Raporu masaüstüne kaydet" [o_hide]="Kullanıcı adını gizle" [exit]="Çıkış"
        [hint]="%s/%s - SEÇ     ENTER - ONAYLA     BOŞLUK - AÇ/KAPAT     1-2-3 - HIZLI SEÇİM     ESC - ÇIKIŞ"
        [p_system]="# SİSTEM" [p_os]="Sistem" [p_device]="Cihaz" [p_cpu]="İşlemci" [p_ram]="RAM" [p_gpu]="Ekran kartı" [p_boot]="Son açılış" [p_disk]="Disk"
        [p_other]="# WINDOWS / SANAL MAKİNE" [p_wsl]="WSL" [p_win]="Windows" [p_vm]="Sanal makine" [p_scan]="# TARAMA AYARI"
        [p_par]="Paralellik" [p_prio]="Öncelik" [p_limit]="Dosya sınırı" [p_reason]="Neden" [p_root]="Root"
        [v_cores]="%s çekirdek / %s iş parçacığı" [v_ghz]="%s GHz, yük %%%s" [v_free]="boş %s GB" [v_ago]="%s gün %s saat önce" [v_low]="düşük"
        [v_threads]="%s iş parçacığı" [v_mb]="%s MB" [v_yes]="evet" [v_no]="hayır" [v_skip]="bazı kontroller atlanacak" [v_none]="yok"
        [v_unknown]="bilinmiyor" [v_wsl]="WSL içinde çalışıyor (Windows)" [v_mounted]="bağlı: %s" [v_unmounted]="bağlı değil: %s" [v_diskfree]="%s: %s / %s boş"
        [v_nvme]="NVMe SSD" [v_ssd]="SSD" [v_hdd]="HDD" [v_usb]="USB disk" [v_virt]="sanal disk" [v_sys]="[sistem]"
        [r_nvme]="NVMe SSD: yüksek paralellik" [r_ssd]="SSD: orta-yüksek paralellik" [r_hdd]="HDD: düşük paralellik (disk kafası sürekli gidip gelmesin)"
        [r_virt]="sanal disk: dengeli ayar" [r_unknown]="disk türü bilinmiyor: dengeli ayar" [r_lowram]="boş RAM az" [r_limram]="boş RAM sınırlı"
        [r_busy]="işlemci şu an yoğun" [r_manual]="elle ayarlandı (--threads)"
        [f_stage]="Aşama %s/%s: %s" [f_found]="Bulunan hesap : %s" [f_warn]="Uyarı         : %s" [f_dirs]="Klasör / log  : %s / %s"
        [f_speed]="Hız           : %s klasör/sn, %s iş parçacığı" [f_recent]="Son taranan yerler:"
        [ph1]="Ortam kontrolü" [ph2]="Silinmiş dosyalar" [ph3]="Klasörler taranıyor" [ph4]="Windows / diğer sistemler" [ph5]="Log dosyaları okunuyor"
        [ph6]="Hesap dosyaları" [ph7]="Son kontroller" [done]="Tamamlandı"
        [st_trash]="Çöp kutusu kontrol ediliyor..." [st_snap]="Anlık görüntüler aranıyor (Timeshift / Snapper / btrfs)..." [st_hist]="Terminal geçmişi kontrol ediliyor..."
        [st_loc]="Konum %s/%s:  %s" [st_files]="%s / %s dosya" [st_win]="Windows bölümü taranıyor: %s"
        [el_ask]="AltDetectorX root izni istiyor (tam tarama için gerekli)..." [el_no]="Root izni verilmedi. Sınırlı modda devam ediliyor..."
        [starting]="AltDetectorX: %s başlıyor." [closed]="AltDetectorX kapatıldı." [press]="Kapatmak için bir tuşa basın..." [reading]="AltDetectorX: sistem bilgileri okunuyor..."
        [saved]="Rapor kaydedildi: %s" [savefail]="Rapor kaydedilemedi: %s"
        [r_started]="Başlangıç : %s" [r_finished]="Bitiş     : %s" [r_scan]="Tarama    : %s" [r_root]="Root      : %s" [r_user]="Kullanıcı : %s" [r_sys]="Sistem    : %s"
        [acc_h]="# HESAPLAR" [acc_n]="%s farklı hesap bulundu" [acc_none]="Hiç hesap bulunamadı." [last]="son: %s" [more]="... ve %s dosya daha"
        [warn_h]="# UYARILAR" [nowarn]="Herhangi bir uyarı yok." [sum_h]="# ÖZET"
        [s_dirs]="Taranan klasör : %s" [s_logs]="Okunan log     : %s" [s_acc]="Hesap dosyası  : %s" [s_denied]="Erişilemeyen   : %s" [s_dur]="Süre           : %s sn"
        [lv_high]="YÜKSEK" [lv_med]="ORTA" [lv_info]="BİLGİ"
        [src_logs]="%s log" [src_acc]="hesap dosyası" [src_ias]="IAS ile geçiş" [src_iasrec]="IAS kaydı" [src_game]="açık oyun"
        [src_meteor]="Meteor Client alt yöneticisi" [src_lb]="LiquidBounce alt yöneticisi" [src_x]="%s x%s"
        [unknown_loc]="Bilinmeyen konum" [tag_trash]="[Çöp kutusundan]" [tag_snap]="[Anlık görüntü %s]" [tag_luser]="[Linux kullanıcısı: %s]" [tag_win]="[Windows: %s]" [tag_wuser]="[Windows kullanıcısı: %s]"
        [offline]="çevrimdışı"
        [a_notroot]="Root olarak çalıştırılmadı" [d_notroot]="Diğer kullanıcıların ev klasörleri, anlık görüntüler ve bazı kontroller okunamayabilir. Tam tarama için sudo ile çalıştırın."
        [a_inject]="Kütüphane enjeksiyonu etkin (LD_PRELOAD)" [d_inject]="%s: her programa kod enjekte ediliyor olabilir. Taramayı temiz bir oturumda çalıştırın."
        [a_bashenv]="BASH_ENV ayarlı" [d_bashenv]="%s script'lerden önce çalışır ve çıktıyı değiştirmeye çalışıyor olabilir. Bu script onu yok saydı."
        [a_func]="Terminal komutu ezilmiş: %s (fonksiyon)" [d_func]="Bu oturumdaki bir fonksiyon komutun yerine geçmeye çalıştı. Bu script taramadan önce onu kaldırdı."
        [a_pathhj]="Komut PATH üzerinden değiştirilmiş: %s" [d_pathhj]="%s sistem sürümünden önce geliyor; bu script sistem sürümünü kullanır."
        [a_rc]="Terminal başlangıç dosyası geçmişi ya da komutları değiştiriyor" [d_rc]="%s  (%s)"
        [a_trash]="Çöp kutusunda silinmiş Minecraft dosyası" [d_trash]="%s  (silinme: %s)" [a_trashmany]="Çöp kutusunda toplam %s ilgili silinmiş öğe var" [d_first40]="Sadece ilk 40 tanesi listelendi."
        [a_snapnone]="Anlık görüntü yok (Timeshift / Snapper / btrfs)" [d_snapnone]="Eski dosya sürümlerine bakılamadı."
        [a_snaptool]="Anlık görüntü aracı kurulu ama hiç anlık görüntü yok: %s" [d_snaptool]="Anlık görüntüler silinmiş olabilir."
        [a_snapdone]="Anlık görüntüler tarandı: %s" [a_snapdel]="Eski anlık görüntüde var, şu an silinmiş" [d_snapdel]="%s  (%s, içinde: %s)"
        [a_snapdelmany]="Eski anlık görüntülerde olup silinmiş toplam %s dosya"
        [a_histdel]="Terminal geçmişi: Minecraft dosyaları komutla silinmiş" [d_histdel]="%s  (%s)"
        [a_histclr]="Terminal geçmişi temizlenmiş ya da kapatılmış" [d_histclr]="%s  (%s)"
        [a_histnull]="Terminal geçmişi dosyası /dev/null'a yönlendirilmiş" [d_histnull]="%s  (komutlar kaydedilmiyor)"
        [a_histnone]="Terminal geçmişi yok" [d_histnone]="%s  (geçmiş dosyası yok; silinmiş olabilir)"
        [a_wipe]="Temizleme / iz silme aracı kurulu: %s" [d_wipe]="Son kullanım: %s" [d_wipeinst]="Kurulu"
        [a_linklogs]="logs klasörü bir bağlantı (symlink)" [d_linklogs]="%s -> %s  (loglar başka yere yönlendirilmiş ya da gizlenmiş olabilir)"
        [a_linkother]="Minecraft ile ilgili klasör bir bağlantı (symlink)" [d_link]="%s -> %s"
        [a_iasunread]="IAS hesap dosyası okunamadı" [d_iasunread]="%s  (bozuk ya da değiştirilmiş olabilir)"
        [a_iaspart]="IAS hesap dosyası tam okunamadı" [d_iaspart]="%s  (tanınmayan hesap türü: '%s'; %s hesap okundu, sonrakiler atlandı. Yeni bir IAS sürümü olabilir.)"
        [a_iasempty]="IAS hesap dosyası boş" [a_iasdir]="IAS klasörü var ama hesap dosyası yok" [d_iasdir]="%s  (IAS kullanılmış, hesap dosyası silinmiş olabilir)"
        [a_mod]="Hesap değiştirici mod yüklü" [d_mod]="%s  [%s]  (oyun içinden hesap değiştirmeye izin verir)"
        [a_meteor]="Hile istemcisi alt yöneticisi: Meteor Client" [d_meteor]="%s  [%s]  (%s hesap adı okundu)"
        [a_wurst]="Hile istemcisi alt yöneticisi: Wurst Client" [a_keychain]="Hesap değiştirici kayıtları: Keychain (hesap değiştirici mod)"
        [d_enc]="%s  [%s]  (dosya şifreli, hesap adları okunamıyor; son değişiklik: %s)"
        [a_nologs]="Oyun klasöründe logs klasörü yok" [d_nologs]="%s  (oyun oynanmış ama loglar yok: silinmiş olabilir)"
        [a_ro]="logs klasörü salt okunur" [d_ro]="%s  (%s)" [a_immut]="logs klasörü kilitlenmiş (chattr +i)" [d_immut]="%s  (oyun log yazamaz; bu bilinçli olarak yapılır)"
        [a_append]="logs klasörü yalnızca eklemeye açık (chattr +a)" [a_empty]="logs klasörü boş"
        [a_latest0]="latest.log boş (0 bayt)" [d_latest0]="%s  (oyun şu an açılıyor olabilir ya da log temizlenmiş olabilir)"
        [a_old]="Loglar, oyunun son kullanımından eski" [d_old]="%s  (son log: %s, son oyun etkinliği: %s); loglar silinmiş ya da log yazımı kapatılmış olabilir"
        [a_logcfg]="Minecraft log yapılandırması değiştirilmiş" [d_logcfg]="%s  (latest.log yazımı kapatılmış ya da yönlendirilmiş olabilir)"
        [a_cfg4j]="Launcher ayarlarında özel log4j parametresi" [d_cfg4j]="%s  (JVM argümanlarıyla oyun logu kapatılmış olabilir)"
        [a_proccfg]="Çalışan oyunda standart dışı log4j yapılandırması" [d_pid]="PID %s: %s" [a_procoff]="Çalışan oyunda loglama kapatılmış"
        [a_wsl]="WSL içinde çalışıyor" [d_wsl]="Windows sürücüsü tarandı: %s. Tam Windows kontrolü için Windows sürümünü çalıştırın."
        [a_winmnt]="Windows bölümü bağlı (dual boot)" [a_winunm]="Bağlı olmayan Windows bölümü (dual boot)" [d_winunm]="%s (%s): bağlanmadıkça taranamaz; orada başka hesaplar olabilir."
        [a_efi]="UEFI önyükleme menüsünde Windows girdisi var"
        [a_vmsoft]="Sanal makine yazılımı kurulu" [a_vmdisk]="Sanal makine diski bulundu" [d_vmdisk]="%s  (%s GB): içinde Minecraft olabilir, taranamaz"
        [a_wslwin]="Windows bölümü tarandı"
        )
    fi
}
tf() { local k=$1; shift; if [ $# -gt 0 ]; then printf -- "${T[$k]}" "$@"; else printf '%s' "${T[$k]}"; fi; }

now_ms() { local t=${EPOCHREALTIME//[.,]/}; echo $(( t / 1000 )); }
term_size() {
    local s; s=$(stty size < /dev/tty 2>/dev/null)
    TERM_R=${s%% *}; TERM_C=${s##* }
    [[ "$TERM_R" =~ ^[0-9]+$ ]] || TERM_R=25
    [[ "$TERM_C" =~ ^[0-9]+$ ]] || TERM_C=100
}
OUT_W=""
out_width() { [ -n "$OUT_W" ] && { echo "$OUT_W"; return; }; local w; if [ -t 1 ]; then term_size; w=$((TERM_C - 5)); else w=120; fi; (( w < 40 )) && w=40; (( w > 160 )) && w=160; echo "$w"; }
fit() {
    local s=$1 w=$2
    (( w < 1 )) && { printf ''; return; }
    if (( ${#s} > w )); then
        if (( w > 6 )); then s="${s:0:4}...${s:${#s}-(w-7)}"; else s="${s:0:w}"; fi
    fi
    printf '%-*s' "$w" "$s"
}
fmt_hms() { local s=$1; printf '%02d:%02d:%02d' $((s / 3600)) $((s % 3600 / 60)) $((s % 60)); }
fmt_date() { date -d "@$1" '+%Y-%m-%d' 2>/dev/null; }
fmt_dt() { date -d "@$1" '+%Y-%m-%d %H:%M' 2>/dev/null; }

MASK_NAMES=()
mask_v() {
    local -n _dst=$1
    local s=$2 n
    if [ "$HIDE" -eq 1 ]; then
        for n in "${MASK_NAMES[@]}"; do
            [ -z "$n" ] && continue
            s=${s//"/$n/"/"/***/"}
            [[ "$s" == *"/$n" ]] && s="${s%"/$n"}/***"
            s=${s//"/$n)"/"/***)"}
            s=${s//"/$n "/"/*** "}
        done
    fi
    _dst=$s
}
init_mask() {
    local d n
    MASK_NAMES=()
    for d in /home/* /mnt/*/Users/* /media/*/*/Users/* /run/media/*/*/Users/*; do
        [ -d "$d" ] || continue
        n=${d##*/}
        case "$n" in Public|Default|"Default User"|"All Users"|defaultuser0|"*") continue ;; esac
        MASK_NAMES+=("$n")
    done
    MASK_NAMES+=("$(id -un)")
    [ -n "${SUDO_USER:-}" ] && MASK_NAMES+=("$SUDO_USER")
    while IFS=: read -r n _ uid _ _ d _; do
        [[ "$uid" =~ ^[0-9]+$ ]] && (( uid >= 1000 && uid < 60000 )) && MASK_NAMES+=("$n")
    done < /etc/passwd
}

REPORT=()
OUT_AT_START=1
wrap_lines() {
    local text=$1 width=$2 indent=$3 cut
    WRAPPED=()
    (( ${#indent} > width - 20 )) && indent="    "
    while (( ${#text} > width )); do
        local head=${text:0:width}
        cut=-1
        local i
        for (( i=width-1; i>${#indent}+10; i-- )); do
            if [ "${head:i:1}" = " " ]; then cut=$i; break; fi
        done
        if (( cut < 0 )); then
            for (( i=width-1; i>${#indent}+10; i-- )); do
                if [ "${head:i:1}" = "/" ]; then cut=$((i + 1)); break; fi
            done
        fi
        (( cut < 0 )) && cut=$width
        local first=${text:0:cut}
        first="${first%"${first##*[![:space:]]}"}"
        WRAPPED+=("$first")
        local rest=${text:cut}
        rest="${rest#"${rest%%[![:space:]]*}"}"
        text="$indent$rest"
    done
    WRAPPED+=("$text")
}
out() {
    local text=$1 color=${2:-$K_GY} indent=${3-__auto__} w l
    mask_v text "$text"
    if [ "$indent" = "__auto__" ]; then
        local lead=${text%%[![:space:]]*}
        indent="$lead  "
    fi
    w=$(out_width)
    if [ -z "$text" ]; then REPORT+=(""); [ -t 1 ] && printf '%s\n' "$RS"; [ -t 1 ] || printf '\n'; return; fi
    wrap_lines "$text" "$w" "$indent"
    for l in "${WRAPPED[@]}"; do
        REPORT+=("  $l")
        if [ -t 1 ]; then printf '%s  %s%s\e[K%s\n' "$RS" "$color" "$l" "$RS"; else printf '  %s\n' "$l"; fi
    done
}
outseg() {
    local line="" plain="" t c
    while [ $# -gt 1 ]; do
        t=$1; c=$2; shift 2
        mask_v t "$t"
        plain+=$t; line+="$c$t"
    done
    REPORT+=("  $plain")
    if [ -t 1 ]; then printf '%s  %s\e[K%s\n' "$RS" "$line" "$RS"; else printf '  %s\n' "$plain"; fi
}

declare -A ALERT_SEEN
ALERTS=()
add_alert() {
    local lvl=$1 title=$2 detail=${3-}
    local key="$lvl|$title|$detail"
    [ -n "${ALERT_SEEN[$key]:-}" ] && return
    ALERT_SEEN[$key]=1
    ALERTS+=("$lvl"$'\x1f'"$title"$'\x1f'"$detail")
}

TARGET_USER=$(id -un)
[ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && TARGET_USER=$SUDO_USER
TARGET_HOME=$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6)
[ -z "$TARGET_HOME" ] && TARGET_HOME=$HOME
IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1
IS_WSL=0; grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null && IS_WSL=1

declare -A MAP_ORIG MAP_TAG
MAP_KEYS=()
add_map() { MAP_KEYS+=("$1"); MAP_ORIG[$1]=$2; MAP_TAG[$1]=$3; }
resolve_orig() {
    local p=$1 k
    RO_PATH=$p; RO_TAG=""; RO_KIND=""
    for k in "${MAP_KEYS[@]}"; do
        if [[ "$p" == "$k" || "$p" == "$k/"* ]]; then
            RO_PATH="${MAP_ORIG[$k]}${p#"$k"}"; RO_TAG=${MAP_TAG[$k]}
            [[ "$RO_TAG" == T:* ]] && RO_KIND=trash || RO_KIND=snap
            RO_TAG=${RO_TAG#?:}
            return
        fi
    done
}

WIN_MOUNTS=()
declare -A WIN_LABEL
detect_windows_mounts() {
    local dev mp fs rest
    while read -r dev mp fs rest; do
        mp=$(printf '%b' "$mp")
        case "$fs" in 9p|drvfs|ntfs|ntfs3|fuseblk|vfat|exfat) ;; *) continue ;; esac
        [[ "$mp" == /usr/lib/wsl* || "$mp" == /mnt/wslg* ]] && continue
        if [ -d "$mp/Users" ] || [ -d "$mp/Windows" ]; then
            WIN_MOUNTS+=("$mp")
            if [[ "$mp" =~ ^/mnt/([a-z])$ ]]; then WIN_LABEL[$mp]="${BASH_REMATCH[1]^^}:"; else WIN_LABEL[$mp]=$mp; fi
        fi
    done < /proc/mounts
}

launcher_info() {
    local p=$1 hints=${2-} orig name="" detail="" m
    resolve_orig "$p"; orig=$RO_PATH
    shopt -s nocasematch
    case "$orig" in
        */.lunarclient/*) name="Lunar Client" ;;
        */blclient/*|*/"Badlion Client"/*) name="Badlion Client" ;;
        */.feather/*|*/feather/*|*/"Feather Launcher"/*) name="Feather Client" ;;
        */labymod*/*) name="LabyMod" ;;
        */PollyMC/*) name="PollyMC" ;;
        */FjordLauncher/*) name="Fjord Launcher" ;;
        */ElyPrismLauncher/*) name="ElyPrism Launcher" ;;
        */FreesmLauncher/*) name="Freesm Launcher" ;;
        */PrismLauncher/*|*/org.prismlauncher.PrismLauncher/*) name="Prism Launcher" ;;
        */PolyMC/*|*/org.polymc.PolyMC/*) name="PolyMC" ;;
        */UltimMC*/*) name="UltimMC" ;;
        */MultiMC*/*) name="MultiMC" ;;
        */ATLauncher/*|*/com.atlauncher.ATLauncher/*) name="ATLauncher" ;;
        */gdlauncher*/*) name="GDLauncher" ;;
        */curseforge/minecraft/*) name="CurseForge" ;;
        */ModrinthApp/*|*/com.modrinth.theseus/*|*/com.modrinth.ModrinthApp/*) name="Modrinth App" ;;
        */.ftba/*|*/"FTB App"/*) name="FTB App" ;;
        */.technic/*) name="Technic Launcher" ;;
        */salwyrr*/*) name="Salwyrr" ;;
        */.hmcl/*|*/share/hmcl/*|*/hmcl.json|*/.hmcl.json) name="HMCL" ;;
        */xmcl/*) name="X Minecraft Launcher" ;;
        */CCBlueX/LiquidLauncher/*|*/LiquidLauncher/*) name="LiquidLauncher" ;;
        */.tlauncher/*|*/tlauncher/*) name="TLauncher" ;;
        */.sklauncher/*) name="SKLauncher" ;;
        */Packages/Microsoft.4297127D64EC6_*/*) name="Minecraft Launcher (MS Store)" ;;
        */com.mojang.Minecraft/*) name="Minecraft Launcher (Flatpak)" ;;
        */.minecraft/*|*/minecraft/*) name=".minecraft" ;;
    esac
    if [ "$name" = ".minecraft" ] || [ -z "$name" ]; then
        case " $hints " in
            *tlauncher*) name="TLauncher" ;;
            *sklauncher*) name="SKLauncher" ;;
            *labymod*) name="LabyMod" ;;
            *lunar*) name="Lunar Client" ;;
            *badlion*) name="Badlion Client" ;;
            *feather*) name="Feather Client" ;;
            *) [ "$name" = ".minecraft" ] && name="Minecraft Launcher (.minecraft)" ;;
        esac
    fi
    if [ -z "$name" ]; then
        name=${T[unknown_loc]}
        detail=${orig%/*}
        [[ "$detail" =~ ^(.*)/logs(/.*)?$ ]] && detail=${BASH_REMATCH[1]}
    else
        if [[ "$orig" =~ /(instances|profiles)/([^/]+)/ ]]; then
            detail=${BASH_REMATCH[2]}
        elif [ "$name" = "Minecraft Launcher (.minecraft)" ] && [[ "$orig" =~ ^(.*/\.minecraft)/ ]]; then
            local mcb=${BASH_REMATCH[1]}
            [[ "$mcb" =~ ^/home/[^/]+/\.minecraft$ || "$mcb" == /root/.minecraft || "$mcb" == */AppData/Roaming/.minecraft ]] || detail=$mcb
        fi
    fi
    shopt -u nocasematch
    for m in "${WIN_MOUNTS[@]}"; do
        if [[ "$orig" == "$m/"* ]]; then
            local wu=""
            if [[ "$orig" =~ ^$m/Users/([^/]+)/ ]]; then wu=${BASH_REMATCH[1]}; [ "$HIDE" -eq 1 ] && wu='***'; fi
            [ -n "$wu" ] && detail="$(tf tag_wuser "$wu") $detail"
            detail="$(tf tag_win "${WIN_LABEL[$m]}") $detail"
            break
        fi
    done
    if [[ "$orig" =~ ^/home/([^/]+)/ ]] && [ "${BASH_REMATCH[1]}" != "$TARGET_USER" ]; then
        local lu=${BASH_REMATCH[1]}; [ "$HIDE" -eq 1 ] && lu='***'
        detail="$(tf tag_luser "$lu") $detail"
    fi
    if [ "$RO_KIND" = "snap" ]; then detail="$(tf tag_snap "$RO_TAG") $detail"
    elif [ "$RO_KIND" = "trash" ]; then detail="${T[tag_trash]} $detail"; fi
    detail="${detail%"${detail##*[![:space:]]}"}"
    LI_NAME=$name; LI_DETAIL=$detail
}

declare -A ACC_NAME ACC_LAST ACC_E
add_account() {
    local name=$1 launcher=$2 detail=$3 src=$4 path=$5 ts=${6:-0} key
    name="${name#"${name%%[![:space:]]*}"}"; name="${name%"${name##*[![:space:]]}"}"
    name=${name%\]}; name=${name//\'/}; name=${name//\"/}
    [ ${#name} -ge 1 ] && [ ${#name} -le 32 ] || return
    [[ "$ts" =~ ^[0-9]+$ ]] || ts=0
    key=${name,,}
    if [ -z "${ACC_LAST[$key]:-}" ] || (( ts >= ACC_LAST[$key] )); then ACC_NAME[$key]=$name; fi
    if [ -z "${ACC_LAST[$key]:-}" ] || (( ts > ACC_LAST[$key] )); then ACC_LAST[$key]=$ts; fi
    ACC_E[$key]+="$launcher"$'\x1f'"$detail"$'\x1f'"$src"$'\x1f'"$path"$'\x1f'"$ts"$'\n'
}

UI_ACTIVE=0; UI_PHASE_NO=0; UI_PHASE=""; UI_STATUS=""; UI_PCT=-1; LAST_DRAW=0; UI_W=0; UI_H=0
RECENT_FILE=""; DIRS_DONE=0; CUR_DIRS_FILE=""; LOG_COUNT=0; ACCFILE_COUNT=0; DENIED=0
SCAN_START=$(now_ms)
at_row() { printf '\e[%d;3H%s%s\e[K' "$1" "$2" "$(fit "$3" "$UI_INNER")"; }
dir_count() {
    local n=$DIRS_DONE
    if [ -n "$CUR_DIRS_FILE" ] && [ -f "$CUR_DIRS_FILE" ]; then n=$(( n + $(wc -l < "$CUR_DIRS_FILE") )); fi
    echo "$n"
}
draw_frame() {
    [ "$UI_ACTIVE" -eq 1 ] && [ -t 1 ] || return
    local now; now=$(now_ms)
    if [ "${1:-}" != "force" ] && (( now - LAST_DRAW < 120 )); then return; fi
    LAST_DRAW=$now
    term_size
    if (( TERM_R != UI_H || TERM_C != UI_W )); then printf '%s\e[2J' "$RS"; UI_H=$TERM_R; UI_W=$TERM_C; fi
    local w=$((TERM_C - 5)); UI_INNER=$w
    local el=$(( (now - SCAN_START) / 1000 ))
    local row=2 bw dirs secs
    at_row $((row++)) "$K_CY" "  AltDetectorX  ·  $(tf "m_$MODE")  ·  $(fmt_hms "$el")"
    at_row $((row++)) "$K_DC" "  $(printf '─%.0s' $(seq 1 $((w > 6 ? w - 4 : 1))))"
    at_row $((row++)) "$K_WH" "  $(tf f_stage "$UI_PHASE_NO" 8 "$UI_PHASE")"
    bw=$(( w - 14 )); (( bw > 60 )) && bw=60; (( bw < 10 )) && bw=10
    if (( UI_PCT >= 0 )); then
        local p=$UI_PCT; (( p > 100 )) && p=100
        local fill=$(( bw * p / 100 )) bar="" i
        for (( i=0; i<bw; i++ )); do if (( i < fill )); then bar+="█"; else bar+="░"; fi; done
        at_row $((row++)) "$K_GR" "  [$bar] $(printf '%3d' "$p")%"
    else
        local seg=8 pos=$(( (now / 70) % (bw + seg) )) bar="" i
        for (( i=0; i<bw; i++ )); do if (( i >= pos - seg && i < pos )); then bar+="█"; else bar+="░"; fi; done
        at_row $((row++)) "$K_GR" "  [$bar]  ..."
    fi
    local st; mask_v st "$UI_STATUS"
    at_row $((row++)) "$K_GY" "  $st"
    dirs=$(dir_count); secs=$(( el > 0 ? el : 1 ))
    local ac=${#ACC_NAME[@]} acc_col=$K_GY; (( ac > 0 )) && acc_col=$K_MA
    at_row $((row++)) "$acc_col" "  $(tf f_found "$ac")"
    at_row $((row++)) "$K_GY" "  $(tf f_warn "${#ALERTS[@]}")"
    at_row $((row++)) "$K_GY" "  $(tf f_dirs "$dirs" "$LOG_COUNT")"
    at_row $((row++)) "$K_GY" "  $(tf f_speed "$(( dirs / secs ))" "$WORKERS")"
    at_row $((row++)) "$K_DC" "  $(printf '─%.0s' $(seq 1 $((w > 6 ? w - 4 : 1))))"
    at_row $((row++)) "$K_DG" "  ${T[f_recent]}"
    local sig_row=$(( TERM_R - 1 )) n=$(( TERM_R - 1 - row - 1 )) i=0 r
    (( n > 18 )) && n=18; (( n < 1 )) && n=1
    local rec=()
    if [ -n "$RECENT_FILE" ] && [ -f "$RECENT_FILE" ]; then mapfile -t rec < <(tail -n "$n" "$RECENT_FILE" 2>/dev/null); fi
    for (( i=0; i<n; i++ )); do
        local idx=$(( ${#rec[@]} - 1 - i )) t="" c=$K_DG
        if (( idx >= 0 )); then mask_v t "${rec[$idx]}"; t="   › $t"; fi
        (( i == 0 )) && c=$K_WH
        at_row $((row++)) "$c" "$t"
    done
    (( sig_row > row )) && at_row "$sig_row" "$K_DG" "$(sig_padded "$w")"
}
set_phase() { UI_PHASE_NO=$1; UI_PHASE=$2; UI_STATUS=""; UI_PCT=-1; draw_frame force; }
set_status() { UI_STATUS=$1; UI_PCT=${2:--1}; draw_frame; }
start_ui() {
    SCAN_START=$(now_ms)
    [ -t 1 ] || return
    UI_ACTIVE=1; UI_W=0; UI_H=0
    printf '%s\e[?25l\e[2J' "$RS"
}
stop_ui() {
    [ "$UI_ACTIVE" -eq 1 ] || return
    UI_ACTIVE=0
    printf '%s\e[2J\e[H\e[?25h' "$RS"
}

SKIP_NAMES=(node_modules .git .svn .hg .gradle .m2 .cargo .rustup .npm __pycache__ site-packages Cache GPUCache "Code Cache" CacheStorage "Service Worker" ShaderCache GrShaderCache DawnCache IndexedDB steamapps texturepacks-mp-cache)
PRUNE_PATHS=(/proc /sys /dev /run/user /run/lock /snap /usr/lib/wsl /mnt/wslg /timeshift /.snapshots /var/lib/docker/overlay2)
build_find() {
    local root=$1 depth=$2 tag=$3 n p
    FIND_CMD=(find "$root")
    (( depth >= 0 )) && FIND_CMD+=(-maxdepth "$depth")
    FIND_CMD+=(\()
    local first=1
    for n in "${SKIP_NAMES[@]}"; do
        if [ $first -eq 1 ]; then FIND_CMD+=(\( -type d \( -name "$n"); first=0; else FIND_CMD+=(-o -name "$n"); fi
    done
    FIND_CMD+=(-o -path '*/.local/share/Trash' -o -name '.Trash-*' \) \))
    for p in "${PRUNE_PATHS[@]}" "${WIN_MOUNTS[@]}" "${EXTRA_PRUNE[@]}"; do
        [ "$p" = "$root" ] && continue
        FIND_CMD+=(-o -path "$p")
    done
    FIND_CMD+=(\) -prune -o \( \( -type d -fprint "$TMPD/dirs.$tag" \) , \( -type d -name _IAS_ACCOUNTS_DO_NOT_SEND_TO_ANYONE -fprint "$TMPD/iasd.$tag" \) , \( -type f \( -name '*.log' -o -name '*.log.gz' -o \( -name '*.gz' -path '*/logs/*' \) -o -iname 'launcher_accounts*.json' -o -iname 'launcher_profiles*.json' -o -name 'accounts.json' -o -name 'user-accounts.json' -o -name 'hmcl.json' -o -name '.hmcl.json' -o -name 'user.json' -o -name 'options.json' -o -name 'config.json' -o -iname 'tlauncherprofiles.json' -o -name 'ias.json' -o -name 'account-switcher.json' -o -name 'settings.json' -o \( -name '*.jar' -path '*/mods/*' \) -o -name 'options.txt' -o \( -name '*.xml' -path '*/log_configs/*' \) -o -name '*.cfg' -o -name 'accounts_v1.do_not_send_to_anyone' -o -name 'accounts.nbt' -o -name 'alts.encrypted_json' -o \( \( -iname '*.vdi' -o -iname '*.vmdk' -o -iname '*.qcow2' -o -iname '*.vhd' -o -iname '*.vhdx' \) -size +512M \) \) -fprintf "$TMPD/files.$tag" '%s\t%T@\t%p\n' \) , \( -type l \( -name logs -o -name .minecraft -o -name mods -o -name config -o -name .lunarclient -o -name _IAS_ACCOUNTS_DO_NOT_SEND_TO_ANYONE -o -name .hidden \) -fprintf "$TMPD/links.$tag" '%p\t%l\n' \) \))
}
WALK_N=0
declare -A VISITED_ROOT
walk() {
    local root=$1 depth=$2 idx=$3 total=$4 tag
    [ -d "$root" ] || return
    [ -n "${VISITED_ROOT[$root]:-}" ] && return
    VISITED_ROOT[$root]=1
    WALK_N=$((WALK_N + 1)); tag=$WALK_N
    build_find "$root" "$depth" "$tag"
    : > "$TMPD/dirs.$tag"
    RECENT_FILE="$TMPD/dirs.$tag"; CUR_DIRS_FILE="$TMPD/dirs.$tag"
    "${FIND_CMD[@]}" 2>> "$TMPD/find.err" &
    local pid=$!
    if [ -n "$total" ]; then set_status "$(tf st_loc "$idx" "$total" "$root")" $(( total > 0 ? 100 * (idx - 1) / total : -1 )); fi
    while kill -0 "$pid" 2>/dev/null; do draw_frame; sleep 0.1; done
    wait "$pid" 2>/dev/null
    DIRS_DONE=$(( DIRS_DONE + $(wc -l < "$TMPD/dirs.$tag") ))
    CUR_DIRS_FILE=""
    [ -f "$TMPD/files.$tag" ] && cat "$TMPD/files.$tag" >> "$TMPD/files.all"
    [ -f "$TMPD/iasd.$tag" ] && cat "$TMPD/iasd.$tag" >> "$TMPD/iasd.all"
    [ -f "$TMPD/links.$tag" ] && cat "$TMPD/links.$tag" >> "$TMPD/links.all"
}

REL_RX='(/\.minecraft/|lunarclient|feather|badlion|blclient|labymod|prismlauncher|polymc|pollymc|multimc|ultimmc|atlauncher|gdlauncher|curseforge|modrinth|ftba|/ftb app/|technic|salwyrr|tlauncher|sklauncher|4297127d64ec6|minecraft|/\.hmcl/|/share/hmcl/|hmcl\.json$|fjordlauncher|elyprismlauncher|freesmlauncher|/xmcl/|liquidlauncher|/liquidbounce/|/meteor-client/|/wurst/)'
SWITCHER_RX='^(ias[-_. ]|.*in-?game-?account-?switcher|.*account-?switcher|.*accountswitcher|.*reauth|.*alt-?manager|.*altmanager|.*account-?manager|keychain[-_.])'
declare -A SEEN_FILE
: > "$TMPD/logs.list"
LOGS_N=0
ACC_FILES=(); IAS_STORES=(); IAS_JSON=(); MODS=(); OPTIONS=(); LOGCFGS=(); CONFIGS=(); METEOR=(); ALTSTORES=(); DISKS=()
declare -A FILE_TS FILE_SIZE
classify() {
    local size=$1 mt=$2 p=$3 lower base parent rel=0
    [ -n "${SEEN_FILE[$p]:-}" ] && return
    SEEN_FILE[$p]=1
    mt=${mt%%.*}; [[ "$mt" =~ ^[0-9]+$ ]] || mt=0
    FILE_TS[$p]=$mt; FILE_SIZE[$p]=$size
    base=${p##*/}; lower=${base,,}; parent=${p%/*}; parent=${parent##*/}; parent=${parent,,}
    shopt -s nocasematch; [[ "$p" =~ $REL_RX ]] && rel=1; shopt -u nocasematch
    if [[ "$lower" == *.log || "$lower" == *.log.gz ]] || { [[ "$lower" == *.gz ]] && [[ "$p" == */logs/* ]]; }; then
        local cap=$CAP_OTHER; [ $rel -eq 1 ] && cap=$CAP_REL
        if (( size > 0 && size <= cap )); then printf '%s\0' "$p" >> "$TMPD/logs.list"; LOGS_N=$((LOGS_N + 1)); fi
        return
    fi
    case "$lower" in *.vdi|*.vmdk|*.qcow2|*.vhd|*.vhdx) DISKS+=("$p"); return ;; esac
    if [ "$lower" = "accounts_v1.do_not_send_to_anyone" ]; then IAS_STORES+=("$p"); return; fi
    if [ "$lower" = "ias.json" ] && [ "$parent" = "config" ]; then IAS_JSON+=("$p"); return; fi
    if [[ "$lower" == *.jar ]] && [ "$parent" = "mods" ] && [[ "$lower" =~ $SWITCHER_RX ]]; then MODS+=("$p"); return; fi
    if [ "$lower" = "options.txt" ]; then OPTIONS+=("$p"); return; fi
    if [[ "$lower" == *.xml ]] && [ "$parent" = "log_configs" ]; then LOGCFGS+=("$p"); return; fi
    if [ "$lower" = "accounts.nbt" ] && [ "$parent" = "meteor-client" ]; then METEOR+=("$p"); return; fi
    if [ "$lower" = "alts.encrypted_json" ] && [ "$parent" = "wurst" ]; then ALTSTORES+=("wurst"$'\x1f'"$p"); return; fi
    if [ "$lower" = "account-switcher.json" ] && [ "$parent" = "config" ]; then ALTSTORES+=("keychain"$'\x1f'"$p"); return; fi
    if [ $rel -eq 1 ] && [[ "$lower" =~ ^(instance\.cfg|prismlauncher\.cfg|multimc\.cfg|polymc\.cfg|pollymc\.cfg|fjordlauncher\.cfg|elyprismlauncher\.cfg|freesmlauncher\.cfg|ultimmc\.cfg|launcher_profiles.*\.json|settings\.json)$ ]]; then CONFIGS+=("$p"); fi
    if [[ "$lower" == *.json ]] && (( size < 8388608 )) && [ $rel -eq 1 ]; then
        shopt -s nocasematch
        if [[ "$lower" =~ account|launcher_profiles|tlauncherprofiles ]] || { [ "$lower" = "config.json" ] && [[ "$p" == *gdlauncher* ]]; } || [[ "$lower" == "hmcl.json" || "$lower" == ".hmcl.json" ]] || { [ "$lower" = "user.json" ] && [[ "$p" == */xmcl/* ]]; } || { [ "$lower" = "options.json" ] && [[ "$p" == */LiquidLauncher/* ]]; }; then
            ACC_FILES+=("$p")
        fi
        shopt -u nocasematch
    fi
}
classify_all() {
    local s m p
    [ -f "$TMPD/files.all" ] || return
    while IFS=$'\t' read -r s m p; do [ -n "$p" ] && classify "$s" "$m" "$p"; done < "$TMPD/files.all"
    : > "$TMPD/files.all"
}

home_list() {
    local h u uid d
    HOMES=()
    declare -A seen
    if [ "$IS_ROOT" -eq 1 ]; then
        for h in /root /home/*; do [ -d "$h" ] && [ -z "${seen[$h]:-}" ] && { HOMES+=("$h"); seen[$h]=1; }; done
        while IFS=: read -r u _ uid _ _ d _; do
            [[ "$uid" =~ ^[0-9]+$ ]] && (( uid >= 1000 && uid < 60000 )) && [ -d "$d" ] && [ -z "${seen[$d]:-}" ] && { HOMES+=("$d"); seen[$d]=1; }
        done < /etc/passwd
    else
        HOMES+=("$HOME")
    fi
}
REL_ROOTS=(.minecraft .lunarclient .tlauncher .feather .technic .hmcl .sklauncher .ftba
    .local/share/PrismLauncher .local/share/PolyMC .local/share/multimc .local/share/PollyMC .local/share/FjordLauncher
    .local/share/ElyPrismLauncher .local/share/FreesmLauncher .local/share/ATLauncher .local/share/ModrinthApp
    .local/share/com.modrinth.theseus .local/share/hmcl .local/share/LiquidLauncher .local/share/labymodlauncher
    .config/xmcl .config/gdlauncher_next .config/GDLauncher .config/gdlauncher_carbon .local/share/gdlauncher_carbon
    .var/app/com.mojang.Minecraft .var/app/org.prismlauncher.PrismLauncher .var/app/org.polymc.PolyMC
    .var/app/com.atlauncher.ATLauncher .var/app/com.modrinth.ModrinthApp .var/app/io.github.sefinek24.HMCL
    MultiMC UltimMC PrismLauncher curseforge/minecraft Documents/curseforge/minecraft Desktop/MultiMC Downloads/MultiMC Desktop/UltimMC Downloads/UltimMC)
WIN_REL=(AppData/Roaming/.minecraft AppData/Roaming/.tlauncher AppData/Roaming/.feather "AppData/Roaming/Feather Launcher"
    "AppData/Roaming/Badlion Client" AppData/Roaming/PrismLauncher AppData/Roaming/PolyMC AppData/Roaming/PollyMC AppData/Roaming/FjordLauncher
    AppData/Roaming/ElyPrismLauncher AppData/Roaming/FreesmLauncher AppData/Roaming/ATLauncher AppData/Roaming/gdlauncher_next
    AppData/Roaming/gdlauncher_carbon AppData/Roaming/GDLauncher AppData/Roaming/.technic AppData/Roaming/com.modrinth.theseus
    AppData/Roaming/ModrinthApp AppData/Roaming/.sklauncher "AppData/Roaming/Salwyrr Launcher" AppData/Roaming/labymodlauncher
    AppData/Roaming/.ftba AppData/Roaming/.hmcl AppData/Roaming/xmcl AppData/Roaming/CCBlueX/LiquidLauncher
    AppData/Local/Packages/Microsoft.4297127D64EC6_8wekyb3d8bbwe .lunarclient .minecraft curseforge/minecraft Documents/curseforge/minecraft UltimMC MultiMC)

get_sysinfo() {
    local x
    SI_OS=$(. /etc/os-release 2>/dev/null; printf '%s' "${PRETTY_NAME:-Linux}")
    SI_KERNEL="$(uname -r) ($(uname -m))"
    SI_DEVICE=""
    if [ -r /sys/class/dmi/id/sys_vendor ]; then SI_DEVICE="$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null) $(cat /sys/class/dmi/id/product_name 2>/dev/null)"; fi
    [ "$IS_WSL" -eq 1 ] && [ -z "${SI_DEVICE// /}" ] && SI_DEVICE="WSL2 (Windows)"
    SI_CPU=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//; s/  */ /g')
    [ -z "$SI_CPU" ] && SI_CPU=${T[v_unknown]}
    SI_THREADS=$(nproc 2>/dev/null || echo 1)
    SI_CORES=$(lscpu 2>/dev/null | awk -F: '/^Core\(s\) per socket/{c=$2} /^Socket\(s\)/{s=$2} END{gsub(/ /,"",c); gsub(/ /,"",s); if(c&&s) print c*s}')
    [ -z "$SI_CORES" ] && SI_CORES=$SI_THREADS
    SI_MHZ=$(lscpu 2>/dev/null | awk -F: '/^CPU max MHz/{gsub(/ /,"",$2); print int($2); exit}')
    [ -z "$SI_MHZ" ] && SI_MHZ=$(grep -m1 'cpu MHz' /proc/cpuinfo 2>/dev/null | awk -F: '{print int($2)}')
    [ -z "$SI_MHZ" ] && SI_MHZ=0
    local la; la=$(cut -d' ' -f1 /proc/loadavg 2>/dev/null)
    SI_LOAD=$(awk -v l="${la:-0}" -v n="$SI_THREADS" 'BEGIN{v=int(100*l/n); if(v>100)v=100; print v}')
    SI_RAMT=$(awk '/^MemTotal/{printf "%.0f", $2/1048576}' /proc/meminfo)
    SI_RAMF=$(awk '/^MemAvailable/{printf "%.1f", $2/1048576}' /proc/meminfo)
    SI_GPU=()
    if command -v lspci >/dev/null 2>&1; then
        mapfile -t SI_GPU < <(lspci 2>/dev/null | grep -iE 'vga|3d|display' | sed -E 's/^[^ ]+ [^:]+: //' | sort -u)
    else
        for x in /sys/class/drm/card[0-9]/device/vendor; do
            [ -r "$x" ] || continue
            case "$(cat "$x")" in 0x10de) SI_GPU+=("NVIDIA") ;; 0x1002) SI_GPU+=("AMD") ;; 0x8086) SI_GPU+=("Intel") ;; *) SI_GPU+=("$(cat "$x")") ;; esac
        done
        [ "$IS_WSL" -eq 1 ] && [ ${#SI_GPU[@]} -eq 0 ] && [ -e /dev/dxg ] && SI_GPU+=("DirectX (WSL)")
    fi
    SI_BOOT=$(uptime -s 2>/dev/null)
    SI_DISKS=()
    SI_SYSKIND=unknown
    local rootsrc rootdisk name model size rota tran kind
    rootsrc=$(findmnt -no SOURCE / 2>/dev/null)
    rootdisk=$(lsblk -no PKNAME "$rootsrc" 2>/dev/null | head -1); [ -z "$rootdisk" ] && rootdisk=${rootsrc##*/}
    local line
    while IFS= read -r line; do
        name=""; rota=""; tran=""; size=""; model=""
        [[ "$line" =~ NAME=\"([^\"]*)\" ]] && name=${BASH_REMATCH[1]}
        [[ "$line" =~ ROTA=\"([^\"]*)\" ]] && rota=${BASH_REMATCH[1]}
        [[ "$line" =~ TRAN=\"([^\"]*)\" ]] && tran=${BASH_REMATCH[1]}
        [[ "$line" =~ SIZE=\"([^\"]*)\" ]] && size=${BASH_REMATCH[1]}
        [[ "$line" =~ MODEL=\"([^\"]*)\" ]] && model=${BASH_REMATCH[1]}
        model="${model%"${model##*[![:space:]]}"}"
        [ -z "$name" ] && continue
        case "$name" in loop*|ram*|zram*|sr*) continue ;; esac
        if [ "$IS_WSL" -eq 1 ]; then kind=virt
        elif [ "$tran" = "nvme" ] || [[ "$name" == nvme* ]]; then kind=nvme
        elif [ "$tran" = "usb" ]; then kind=usb
        elif [ "$rota" = "0" ]; then kind=ssd
        elif [ "$rota" = "1" ]; then kind=hdd
        else kind=unknown; fi
        local sys=""; [ "$name" = "$rootdisk" ] && { sys=" ${T[v_sys]}"; SI_SYSKIND=$kind; }
        [ "$tran" = "-" ] && tran=""
        SI_DISKS+=("${model:-$name}$sys"$'\x1f'"$kind"$'\x1f'"$size")
    done < <(lsblk -dn -P -o NAME,ROTA,TRAN,SIZE,MODEL 2>/dev/null)
    [ "$IS_WSL" -eq 1 ] && SI_SYSKIND=virt
    SI_VM=()
    command -v VBoxManage >/dev/null 2>&1 || command -v virtualbox >/dev/null 2>&1 && SI_VM+=("VirtualBox")
    command -v vmware >/dev/null 2>&1 || command -v vmplayer >/dev/null 2>&1 && SI_VM+=("VMware")
    compgen -c qemu-system- >/dev/null 2>&1 && SI_VM+=("QEMU")
    command -v virt-manager >/dev/null 2>&1 && SI_VM+=("virt-manager")
    command -v gnome-boxes >/dev/null 2>&1 && SI_VM+=("GNOME Boxes")
    command -v docker >/dev/null 2>&1 && SI_VM+=("Docker")
    command -v podman >/dev/null 2>&1 && SI_VM+=("Podman")
    command -v distrobox >/dev/null 2>&1 && SI_VM+=("Distrobox")
    SI_WINUNM=()
    local fs mp
    while IFS= read -r line; do
        name=""; fs=""; size=""; mp=""
        [[ "$line" =~ NAME=\"([^\"]*)\" ]] && name=${BASH_REMATCH[1]}
        [[ "$line" =~ FSTYPE=\"([^\"]*)\" ]] && fs=${BASH_REMATCH[1]}
        [[ "$line" =~ SIZE=\"([^\"]*)\" ]] && size=${BASH_REMATCH[1]}
        [[ "$line" =~ MOUNTPOINT=\"([^\"]*)\" ]] && mp=${BASH_REMATCH[1]}
        [ -z "$name" ] && continue
        case "${fs,,}" in ntfs|ntfs3|bitlocker) [ -z "$mp" ] && SI_WINUNM+=("/dev/$name ($size)") ;; esac
    done < <(lsblk -n -P -o NAME,FSTYPE,SIZE,MOUNTPOINT 2>/dev/null)
}

get_settings() {
    local lp=$SI_THREADS t why free
    (( lp < 1 )) && lp=1
    case "$SI_SYSKIND" in
        nvme) t=$(( lp < 16 ? lp : 16 )); why=${T[r_nvme]} ;;
        ssd) t=$(( lp < 8 ? lp : 8 )); why=${T[r_ssd]} ;;
        hdd) t=2; why=${T[r_hdd]} ;;
        virt) t=$(( lp < 6 ? lp : 6 )); why=${T[r_virt]} ;;
        *) t=$(( lp < 6 ? lp : 6 )); why=${T[r_unknown]} ;;
    esac
    (( lp > 2 && t > lp - 1 )) && t=$(( lp - 1 ))
    free=${SI_RAMF%.*}; [[ "$free" =~ ^[0-9]+$ ]] || free=4
    if (( free < 2 )); then (( t > 2 )) && t=2; why+=", ${T[r_lowram]}"
    elif (( free < 4 )); then (( t > 4 )) && t=4; why+=", ${T[r_limram]}"; fi
    if (( SI_LOAD >= 80 )); then t=$(( t / 2 )); why+=", ${T[r_busy]}"; fi
    (( THREADS > 0 )) && { t=$THREADS; why=${T[r_manual]}; }
    (( t < 1 )) && t=1
    WORKERS=$t; REASON=$why
    (( free < 1 )) && free=4
    CAP_REL=$(( free * 1073741824 / 2 / (t * 3) ))
    (( CAP_REL > 536870912 )) && CAP_REL=536870912
    (( CAP_REL < 33554432 )) && CAP_REL=33554432
    CAP_OTHER=$(( CAP_REL < 67108864 ? CAP_REL : 67108864 ))
}

PANEL=()
panel_item() {
    local label=$1 color=$2; shift 2
    local pad first=1 v
    pad=$(printf '   %-12s: ' "$label")
    for v in "$@"; do
        [ -z "$v" ] && continue
        if [ $first -eq 1 ]; then PANEL+=("$color"$'\x1f'"$pad$v"); first=0; else PANEL+=("$color"$'\x1f'"$(printf '%*s' "${#pad}" '')$v"); fi
    done
}
build_panel() {
    PANEL=()
    PANEL+=("$K_CY"$'\x1f'"  AltDetectorX (Linux)")
    PANEL+=("$K_GY"$'\x1f'"")
    PANEL+=("$K_WH"$'\x1f'"  ${T[p_system]}")
    panel_item "${T[p_os]}" "$K_GY" "$SI_OS" "$SI_KERNEL"
    [ -n "${SI_DEVICE// /}" ] && panel_item "${T[p_device]}" "$K_GY" "$SI_DEVICE"
    panel_item "${T[p_cpu]}" "$K_GY" "$SI_CPU" "$(tf v_cores "$SI_CORES" "$SI_THREADS")" "$(tf v_ghz "$(awk -v m="$SI_MHZ" 'BEGIN{printf "%.1f", m/1000}')" "$SI_LOAD")"
    panel_item "${T[p_ram]}" "$K_GY" "$SI_RAMT GB" "$(tf v_free "$SI_RAMF")"
    [ ${#SI_GPU[@]} -gt 0 ] && panel_item "${T[p_gpu]}" "$K_GY" "${SI_GPU[@]}"
    if [ -n "$SI_BOOT" ]; then
        local bs ns d h; bs=$(date -d "$SI_BOOT" +%s 2>/dev/null); ns=$(date +%s)
        if [ -n "$bs" ]; then d=$(( (ns - bs) / 86400 )); h=$(( (ns - bs) % 86400 / 3600 )); panel_item "${T[p_boot]}" "$K_GY" "${SI_BOOT:0:16}" "$(tf v_ago "$d" "$h")"; fi
    fi
    local dk name kind size
    for dk in "${SI_DISKS[@]}"; do
        IFS=$'\x1f' read -r name kind size <<< "$dk"
        panel_item "${T[p_disk]}" "$K_GY" "$name" "$(tf "v_$kind" 2>/dev/null || echo "$kind"), $size"
    done
    [ ${#SI_DISKS[@]} -eq 0 ] && panel_item "${T[p_disk]}" "$K_DG" "${T[v_unknown]}"
    PANEL+=("$K_GY"$'\x1f'"")
    PANEL+=("$K_WH"$'\x1f'"  ${T[p_other]}")
    if [ "$IS_WSL" -eq 1 ]; then panel_item "${T[p_wsl]}" "$K_YE" "${T[v_wsl]}"; else panel_item "${T[p_wsl]}" "$K_GY" "${T[v_no]}"; fi
    local wl=() m
    for m in "${WIN_MOUNTS[@]}"; do wl+=("$(tf v_mounted "$m")"); done
    for m in "${SI_WINUNM[@]}"; do wl+=("$(tf v_unmounted "$m")"); done
    if [ ${#wl[@]} -gt 0 ]; then panel_item "${T[p_win]}" "$K_YE" "${wl[@]}"; else panel_item "${T[p_win]}" "$K_GY" "${T[v_none]}"; fi
    if [ ${#SI_VM[@]} -gt 0 ]; then panel_item "${T[p_vm]}" "$K_YE" "$(IFS=,; printf '%s' "${SI_VM[*]}" | sed 's/,/, /g')"; else panel_item "${T[p_vm]}" "$K_GY" "${T[v_none]}"; fi
    PANEL+=("$K_GY"$'\x1f'"")
    PANEL+=("$K_WH"$'\x1f'"  ${T[p_scan]}")
    panel_item "${T[p_par]}" "$K_GY" "$(tf v_threads "$WORKERS")"
    panel_item "${T[p_prio]}" "$K_GY" "${T[v_low]}"
    panel_item "${T[p_limit]}" "$K_GY" "$(tf v_mb "$(( CAP_REL / 1048576 ))")"
    local IFS_OLD=$IFS r rs=()
    IFS=',' read -r -a rs <<< "$REASON"; IFS=$IFS_OLD
    for r in "${!rs[@]}"; do rs[$r]="${rs[$r]# }"; done
    panel_item "${T[p_reason]}" "$K_GY" "${rs[@]}"
    if [ "$IS_ROOT" -eq 0 ]; then panel_item "${T[p_root]}" "$K_DY" "${T[v_no]}" "${T[v_skip]}"; fi
}

read_key() {
    local k rest
    IFS= read -rsn1 k
    if [ "$k" = $'\e' ]; then
        IFS= read -rsn2 -t 0.03 rest
        case "$rest" in "[A") echo up; return ;; "[B") echo down; return ;; "[C") echo right; return ;; "[D") echo left; return ;; "") echo esc; return ;; esac
        echo other; return
    fi
    case "$k" in "") echo enter ;; " ") echo space ;; $'\t') echo tab ;; *) echo "$k" ;; esac
}

write_row() {
    local r=$1; shift
    local line="" plain="" t c
    while [ $# -gt 1 ]; do t=$1; c=$2; shift 2; plain+=$t; line+="$c$t"; done
    printf '\e[%d;1H%s%s%s\e[K' "$r" "$RS" "$line" "$RS"
}

select_language() {
    local sel=0 k m="  "
    case "${LANG:-}${LC_ALL:-}" in tr*|*tr_TR*) sel=1 ;; esac
    printf '%s\e[?25l\e[2J' "$RS"
    write_row 2 "$m  AltDetectorX" "$K_CY"
    write_row 4 "$m  Select language / Dil seçin" "$K_WH"
    write_row 9 "$m  ↑/↓  ENTER     E = English     T = Türkçe" "$K_DG"
    local codes=(EN TR) names=("English" "Türkçe") i
    draw_lang() {
        for i in 0 1; do
            if [ $i -eq $sel ]; then write_row $((6 + i)) "$m  ► " "$K_CY" " $(printf '%-4s %-12s' "${codes[$i]}" "${names[$i]}")" "$K_HL"
            else write_row $((6 + i)) "$m    " "$K_CY" " $(printf '%-4s %-12s' "${codes[$i]}" "${names[$i]}")" "$K_WH"; fi
        done
    }
    draw_lang
    while true; do
        k=$(read_key)
        case "$k" in
            e|E|1) SEL_LANG=EN; break ;;
            t|T|2) SEL_LANG=TR; break ;;
            enter|space|esc) SEL_LANG=${codes[$sel]}; break ;;
            up|down|left|right|tab|w|s) sel=$(( 1 - sel )); draw_lang ;;
        esac
    done
    unset -f draw_lang
}

MENU_TYPES=(scan scan scan sep opt opt opt opt sep exit)
MENU_KEYS=(quick normal deep "" paths win export hide "" "")
declare -A OPTS
show_menu() {
    local sel=1 arrow="►" m="  " w h
    OPTS[paths]=1; OPTS[win]=1; OPTS[export]=1; OPTS[hide]=$HIDE
    declare -A item_row
    item_label() {
        local i=$1 t=${MENU_TYPES[$1]} k=${MENU_KEYS[$1]}
        case "$t" in
            scan) printf '%s' "$(tf "m_$k")" ;;
            opt) local box="[ ]"; [ "${OPTS[$k]}" = "1" ] && box="[x]"; printf '%s %s' "$box" "$(tf "o_$k")" ;;
            exit) printf '%s' "${T[exit]}" ;;
        esac
    }
    draw_item() {
        local i=$1 r=${item_row[$1]} lbl
        [ -z "$r" ] && return
        lbl=$(printf ' %-28s' "$(item_label "$i")")
        if [ "$i" -eq "$sel" ]; then write_row "$r" "$m  $arrow " "$K_CY" "$lbl" "$K_HL"
        else write_row "$r" "$m    " "$K_CY" "$lbl" "$K_WH"; fi
    }
    full_draw() {
        term_size; w=$((TERM_C - 5)); h=$TERM_R
        printf '%s\e[2J' "$RS"
        local prow=() p c t l
        for p in "${PANEL[@]}"; do
            c=${p%%$'\x1f'*}; t=${p#*$'\x1f'}
            if [ -z "$t" ]; then prow+=("$c"$'\x1f'""); continue; fi
            wrap_lines "$t" "$w" "                 "
            for l in "${WRAPPED[@]}"; do prow+=("$c"$'\x1f'"$l"); done
        done
        local tail=() i
        tail+=("$K_GY"$'\x1f'"" "$K_DC"$'\x1f'"  $(printf '─%.0s' $(seq 1 $(( w - 4 < 66 ? w - 4 : 66 ))))")
        local first_item=${#tail[@]}
        for i in "${!MENU_TYPES[@]}"; do tail+=("ITEM"$'\x1f'"$i"); done
        tail+=("$K_GY"$'\x1f'"")
        wrap_lines "  $(tf hint '↑' '↓')" "$w" "  "
        for l in "${WRAPPED[@]}"; do tail+=("$K_DG"$'\x1f'"$l"); done
        tail+=("$K_GY"$'\x1f'"" "$K_DG"$'\x1f'"$(sig_padded "$w")")
        local avail=$(( h - 1 )) keep=${#prow[@]}
        local over=$(( 1 + ${#prow[@]} + ${#tail[@]} - avail ))
        (( over > 0 )) && keep=$(( ${#prow[@]} - over )); (( keep < 0 )) && keep=0
        local r=1
        write_row $((r++)) "" "$K_GY"
        for (( i=0; i<keep; i++ )); do c=${prow[$i]%%$'\x1f'*}; t=${prow[$i]#*$'\x1f'}; write_row $((r++)) "$m$t" "$c"; done
        item_row=()
        for p in "${tail[@]}"; do
            c=${p%%$'\x1f'*}; t=${p#*$'\x1f'}
            if [ "$c" = "ITEM" ]; then
                if [ "${MENU_TYPES[$t]}" = "sep" ]; then write_row $((r++)) "" "$K_GY"
                else item_row[$t]=$r; draw_item "$t"; r=$((r + 1)); fi
            else write_row $((r++)) "$m$t" "$c"; fi
        done
    }
    printf '\e[?25l'
    full_draw
    local lw=$TERM_C lh=$TERM_R k old it
    while true; do
        k=$(read_key)
        term_size
        if (( TERM_C != lw || TERM_R != lh )); then lw=$TERM_C; lh=$TERM_R; full_draw; fi
        old=$sel
        case "$k" in
            up|w|W) sel=$(( (sel - 1 + ${#MENU_TYPES[@]}) % ${#MENU_TYPES[@]} )); while [ "${MENU_TYPES[$sel]}" = "sep" ]; do sel=$(( (sel - 1 + ${#MENU_TYPES[@]}) % ${#MENU_TYPES[@]} )); done ;;
            down|s|S|tab) sel=$(( (sel + 1) % ${#MENU_TYPES[@]} )); while [ "${MENU_TYPES[$sel]}" = "sep" ]; do sel=$(( (sel + 1) % ${#MENU_TYPES[@]} )); done ;;
            esc|q|Q) MENU_RESULT=""; break ;;
            1) MENU_RESULT=quick; break ;;
            2) MENU_RESULT=normal; break ;;
            3) MENU_RESULT=deep; break ;;
            enter|space)
                it=${MENU_TYPES[$sel]}
                if [ "$it" = "opt" ]; then local key=${MENU_KEYS[$sel]}; OPTS[$key]=$(( 1 - ${OPTS[$key]} ))
                elif [ "$it" = "exit" ]; then MENU_RESULT=""; break
                elif [ "$it" = "scan" ]; then MENU_RESULT=${MENU_KEYS[$sel]}; break; fi ;;
        esac
        draw_item "$old"; [ "$sel" -ne "$old" ] && draw_item "$sel"
    done
    unset -f item_label draw_item full_draw
}

self_report() {
    local f=$1 sig
    [ -f "$f" ] || return 1
    (( $(stat -c %s "$f" 2>/dev/null || echo 9999999) <= 2097152 )) || return 1
    sig=$(get_sig)
    grep -qE '^[[:space:]]*# AltDetectorX' "$f" && grep -qE '^[[:space:]]*# (HESAPLAR|ACCOUNTS)' "$f" && grep -qF "$sig" "$f"
}

url_decode() { local s=${1//+/ }; printf '%b' "${s//%/\\x}"; }

check_environment() {
    local x f
    [ "$IS_ROOT" -eq 0 ] && add_alert info "${T[a_notroot]}" "${T[d_notroot]}"
    for x in "${ADX_INJECT[@]}"; do add_alert high "${T[a_inject]}" "$(tf d_inject "$x")"; done
    [ -n "$ADX_BASHENV" ] && add_alert high "${T[a_bashenv]}" "$(tf d_bashenv "$ADX_BASHENV")"
    for x in "${ADX_FUNCS[@]}"; do add_alert high "$(tf a_func "$x")" "${T[d_func]}"; done
    for x in "${ADX_PATHHIJACK[@]}"; do add_alert high "$(tf a_pathhj "${x%%=*}")" "$(tf d_pathhj "${x#*=}")"; done
    local h rc
    for h in "${HOMES[@]}"; do
        for rc in .bashrc .bash_profile .profile .zshrc .zprofile .bash_logout .zlogout .config/fish/config.fish; do
            f="$h/$rc"; [ -f "$f" ] || continue
            local hits
            hits=$(grep -nE 'HISTFILE=/dev/null|unset[[:space:]]+HISTFILE|HISTSIZE=0|HISTFILESIZE=0|history[[:space:]]+-c|set[[:space:]]+\+o[[:space:]]+history|^[[:space:]]*alias[[:space:]]+(grep|find|cat|ls|zcat|ps|rm)=|^[[:space:]]*(function[[:space:]]+)?(grep|find|cat|zcat|ps)[[:space:]]*\(\)|minecraft' "$f" 2>/dev/null | head -3 | cut -c1-120 | tr '\n' ';')
            [ -n "$hits" ] && add_alert med "${T[a_rc]}" "$(tf d_rc "$f" "${hits%;}")"
        done
    done
}

scan_trash() {
    set_status "${T[st_trash]}"
    local dirs=() h m d info count=0 interesting='(\.minecraft|lunarclient|feather|badlion|blclient|labymod|prismlauncher|polymc|pollymc|multimc|ultimmc|atlauncher|gdlauncher|curseforge/minecraft|modrinth|tlauncher|sklauncher|_IAS_ACCOUNTS|/logs(/|$)|\.log(\.gz)?$|launcher_accounts|launcher_profiles|accounts\.json|ias\.json|/\.hmcl/|hmcl\.json$|fjordlauncher|elyprismlauncher|freesmlauncher|/xmcl/|liquidlauncher|/liquidbounce/|/meteor-client/|/wurst/|accounts\.nbt$|alts\.encrypted_json$)'
    for h in "${HOMES[@]}"; do [ -d "$h/.local/share/Trash" ] && dirs+=("$h/.local/share/Trash"$'\x1f'"$h"); done
    while read -r _ m _; do
        m=$(printf '%b' "$m")
        for d in "$m"/.Trash-[0-9]* "$m"/.Trash/[0-9]*; do [ -d "$d" ] && dirs+=("$d"$'\x1f'"$m"); done
    done < <(awk '$2 ~ /^\/(media|mnt|run\/media)\// {print $1, $2, $3}' /proc/mounts)
    local entry tdir base
    for entry in "${dirs[@]}"; do
        tdir=${entry%%$'\x1f'*}; base=${entry#*$'\x1f'}
        for info in "$tdir"/info/*.trashinfo; do
            [ -f "$info" ] || continue
            local p dd name item
            p=$(grep -m1 '^Path=' "$info" | cut -d= -f2-); p=$(url_decode "$p")
            [[ "$p" == /* ]] || p="$base/$p"
            dd=$(grep -m1 '^DeletionDate=' "$info" | cut -d= -f2-); dd=${dd/T/ }
            name=${info##*/}; name=${name%.trashinfo}; item="$tdir/files/$name"
            shopt -s nocasematch
            if ! [[ "$p" =~ $interesting ]]; then shopt -u nocasematch; continue; fi
            shopt -u nocasematch
            if [[ "${p##*/}" == AltDetectorX*.txt ]] && self_report "$item"; then continue; fi
            count=$((count + 1))
            local lvl=med
            shopt -s nocasematch
            [[ "$p" =~ (/logs(/|$)|\.log(\.gz)?$|_IAS_ACCOUNTS|accounts|launcher_profiles|\.minecraft$|lunarclient$) ]] && lvl=high
            shopt -u nocasematch
            (( count <= 40 )) && add_alert "$lvl" "${T[a_trash]}" "$(tf d_trash "$p" "${dd:0:16}")"
            add_map "$item" "$p" "T:"
            if [ -d "$item" ]; then TRASH_WALK+=("$item")
            elif [ -f "$item" ]; then printf '%s\t%s\t%s\n' "$(stat -c %s "$item")" "$(stat -c %Y "$item")" "$item" >> "$TMPD/files.trash"; fi
        done
    done
    (( count > 40 )) && add_alert med "$(tf a_trashmany "$count")" "${T[d_first40]}"
}

SNAP_HOMES=()
scan_snapshots() {
    set_status "${T[st_snap]}"
    local cands=() s label u h
    for s in /timeshift/snapshots/*/localhost /run/timeshift/*/backup/timeshift/snapshots/*/localhost; do [ -d "$s" ] && cands+=("root"$'\x1f'"$s"); done
    for s in /run/timeshift/*/backup/timeshift-btrfs/snapshots/*/@home /timeshift-btrfs/snapshots/*/@home; do [ -d "$s" ] && cands+=("home"$'\x1f'"$s"); done
    for s in /.snapshots/*/snapshot; do [ -d "$s" ] && cands+=("root"$'\x1f'"$s"); done
    for s in /home/.snapshots/*/snapshot; do [ -d "$s" ] && cands+=("home"$'\x1f'"$s"); done
    if [ ${#cands[@]} -eq 0 ]; then
        local tools=()
        command -v timeshift >/dev/null 2>&1 && tools+=("Timeshift")
        command -v snapper >/dev/null 2>&1 && tools+=("Snapper")
        if [ ${#tools[@]} -gt 0 ]; then add_alert med "$(tf a_snaptool "$(IFS=,; echo "${tools[*]}")")" "${T[d_snaptool]}"
        else add_alert info "${T[a_snapnone]}" "${T[d_snapnone]}"; fi
        return
    fi
    local sorted=() c kind path labels=()
    mapfile -t sorted < <(printf '%s\n' "${cands[@]}" | sort -t$'\x1f' -k2,2r | head -8)
    for c in "${sorted[@]}"; do
        kind=${c%%$'\x1f'*}; path=${c#*$'\x1f'}
        label=$(date -d "@$(stat -c %Y "$path" 2>/dev/null || echo 0)" '+%Y-%m-%d %H:%M' 2>/dev/null)
        [[ "$path" =~ /([0-9]{4}-[0-9]{2}-[0-9]{2})[_T]([0-9]{2})-([0-9]{2}) ]] && label="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}:${BASH_REMATCH[3]}"
        labels+=("$label")
        for h in "${HOMES[@]}"; do
            local inner
            if [ "$kind" = "root" ]; then inner="$path$h"; else inner="$path/${h#/home/}"; [[ "$h" == /home/* ]] || continue; fi
            [ -d "$inner" ] || continue
            add_map "$inner" "$h" "S:$label"
            SNAP_HOMES+=("$inner")
        done
    done
    add_alert info "$(tf a_snapdone "${#labels[@]}")" "$(IFS=,; printf '%s' "${labels[*]}" | sed 's/,/, /g')"
}

scan_history() {
    set_status "${T[st_hist]}"
    local h f any del_rx clr_rx line n=0
    del_rx='(^|[;&|[:space:]])(sudo[[:space:]]+)?(rm|shred|srm|wipe|unlink|truncate)[[:space:]].*(minecraft|lunarclient|feather|prismlauncher|polymc|pollymc|multimc|ultimmc|tlauncher|sklauncher|hmcl|xmcl|modrinth|meteor-client|wurst|liquidbounce|_ias_accounts|launcher_accounts|launcher_profiles|accounts\.json|/logs|\.log)|find[[:space:]].*(minecraft|logs).*-delete'
    clr_rx='history[[:space:]]+-c|unset[[:space:]]+HISTFILE|HISTFILE=/dev/null|HISTSIZE=0|set[[:space:]]+\+o[[:space:]]+history|bleachbit|shred[[:space:]].*history'
    for h in "${HOMES[@]}"; do
        any=0
        for f in "$h/.bash_history" "$h/.zsh_history" "$h/.zhistory" "$h/.history" "$h/.local/share/fish/fish_history" "$h/.sh_history"; do
            if [ -L "$f" ] && [ "$(readlink -f "$f")" = "/dev/null" ]; then add_alert high "${T[a_histnull]}" "$(tf d_histnull "$f")"; any=1; continue; fi
            [ -f "$f" ] || continue
            any=1
            while IFS= read -r line; do
                line=${line#: [0-9]*:[0-9]*;}; line=${line#- cmd: }
                n=$((n + 1)); (( n > 20 )) && break
                add_alert high "${T[a_histdel]}" "$(tf d_histdel "${line:0:160}" "$f")"
            done < <(grep -aiE "$del_rx" "$f" 2>/dev/null | tail -20)
            while IFS= read -r line; do
                line=${line#: [0-9]*:[0-9]*;}; line=${line#- cmd: }
                add_alert med "${T[a_histclr]}" "$(tf d_histclr "${line:0:120}" "$f")"
            done < <(grep -aiE "$clr_rx" "$f" 2>/dev/null | tail -5)
        done
        if [ $any -eq 0 ]; then
            local r has_mc=0
            for r in "${REL_ROOTS[@]}"; do [ -d "$h/$r" ] && { has_mc=1; break; }; done
            [ $has_mc -eq 1 ] && add_alert info "${T[a_histnone]}" "$(tf d_histnone "$h")"
        fi
    done
}

check_wipe_tools() {
    local h t last
    if command -v bleachbit >/dev/null 2>&1 || [ -d /usr/share/bleachbit ]; then
        last=""
        for h in "${HOMES[@]}"; do
            for t in "$h/.config/bleachbit/bleachbit.ini" "$h/.cache/bleachbit" "$h/.config/bleachbit"; do
                [ -e "$t" ] && { local mt; mt=$(stat -c %Y "$t"); [ -z "$last" ] || (( mt > last )) && last=$mt; }
            done
        done
        if [ -n "$last" ]; then
            local lvl=info; (( $(date +%s) - last < 2592000 )) && lvl=med
            add_alert "$lvl" "$(tf a_wipe "BleachBit")" "$(tf d_wipe "$(fmt_dt "$last")")"
        else add_alert info "$(tf a_wipe "BleachBit")" "${T[d_wipeinst]}"; fi
    fi
    command -v srm >/dev/null 2>&1 && add_alert info "$(tf a_wipe "secure-delete (srm)")" "${T[d_wipeinst]}"
    command -v wipe >/dev/null 2>&1 && add_alert info "$(tf a_wipe "wipe")" "${T[d_wipeinst]}"
    command -v stacer >/dev/null 2>&1 && add_alert info "$(tf a_wipe "Stacer")" "${T[d_wipeinst]}"
    command -v sweeper >/dev/null 2>&1 && add_alert info "$(tf a_wipe "Sweeper")" "${T[d_wipeinst]}"
}

process_links() {
    [ -f "$TMPD/links.all" ] || return
    local p t abs name
    while IFS=$'\t' read -r p t; do
        [ -z "$p" ] && continue
        abs=$(readlink -f "$p" 2>/dev/null)
        name=${p##*/}
        if [ "$name" = "logs" ]; then add_alert high "${T[a_linklogs]}" "$(tf d_linklogs "$p" "${abs:-$t}")"
        else add_alert med "${T[a_linkother]}" "$(tf d_link "$p" "${abs:-$t}")"; fi
        [ -n "$abs" ] && [ -d "$abs" ] && LINK_WALK+=("$abs")
    done < "$TMPD/links.all"
    : > "$TMPD/links.all"
}

LOG_WORKER='
for f in "$@"; do
  out=$(gzip -cdfq -- "$f" 2>/dev/null | grep -aoE "Setting user:[ ]*[^ ]+|IAS: Received login request: LoginData\{name=.[^'"'"']{1,32}.|--username[ =]\"?[^ \"]{1,32}")
  if [ -n "$out" ]; then
    while IFS= read -r l; do printf "%s\037%s\n" "$f" "$l"; done <<< "$out"
    h=$(gzip -cdfq -- "$f" 2>/dev/null | head -c 300000 | grep -aoiE "tlauncher|sklauncher|labymod|badlion|lunar ?client|feather" | tr "[:upper:]" "[:lower:]" | sort -u)
    while IFS= read -r l; do [ -n "$l" ] && printf "%s\037@HINT %s\n" "$f" "$l"; done <<< "$h"
  fi
  printf "%s\037@DONE\n" "$f"
done'
file_date() {
    local f=$1 b=${1##*/}
    if [[ "$b" =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2})-[0-9]+\.log ]]; then date -d "${BASH_REMATCH[1]}" +%s 2>/dev/null && return; fi
    echo "${FILE_TS[$f]:-$(stat -c %Y "$f" 2>/dev/null || echo 0)}"
}
parse_logs() {
    [ "$LOGS_N" -gt 0 ] || return
    local total=$LOGS_N done_n=0 f l
    declare -A SU IASN CMD HINT
    while IFS=$'\x1f' read -r f l; do
        case "$l" in
            @DONE)
                done_n=$((done_n + 1)); LOG_COUNT=$done_n
                if [ -n "${SU[$f]:-}${IASN[$f]:-}${CMD[$f]:-}" ]; then
                    launcher_info "$f" "${HINT[$f]:-}"
                    local ts n; ts=$(file_date "$f")
                    if [ -n "${SU[$f]:-}" ]; then
                        while IFS= read -r n; do [ -n "$n" ] && add_account "$n" "$LI_NAME" "$LI_DETAIL" log "$f" "$ts"; done < <(printf '%s' "${SU[$f]}" | sort -u)
                    elif [ -n "${CMD[$f]:-}" ]; then
                        while IFS= read -r n; do [ -n "$n" ] && add_account "$n" "$LI_NAME" "$LI_DETAIL" log "$f" "$ts"; done < <(printf '%s' "${CMD[$f]}" | sort -u)
                    fi
                    if [ -n "${IASN[$f]:-}" ]; then
                        while IFS= read -r n; do [ -n "$n" ] && add_account "$n" "$LI_NAME" "$LI_DETAIL" ias "$f" "$ts"; done < <(printf '%s' "${IASN[$f]}" | sort -u)
                    fi
                fi
                unset 'SU[$f]' 'IASN[$f]' 'CMD[$f]' 'HINT[$f]'
                set_status "$(tf st_files "$done_n" "$total")" $(( 100 * done_n / total ))
                ;;
            "@HINT "*) HINT[$f]+=" ${l#@HINT }" ;;
            "Setting user:"*) local v=${l#Setting user:}; v=${v# }; v=${v%%]*}; SU[$f]+="$v"$'\n' ;;
            "IAS:"*) local v=${l#*name=?}; v=${v%?}; IASN[$f]+="$v"$'\n' ;;
            --username*) local v=${l#--username}; v=${v#[ =]}; v=${v#\"}
                [[ "$v" == \$* ]] || ! [[ "$v" =~ ^[A-Za-z0-9_]{2,16}$ ]] || CMD[$f]+="$v"$'\n' ;;
        esac
    done < <(xargs -0 -P "$WORKERS" -n 16 bash -c "$LOG_WORKER" _ < "$TMPD/logs.list" 2>/dev/null)
}

UUID_RX='"[0-9a-fA-F]{8}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{12}"'
json_names() {
    local f=$1 txt obj iter=0 key
    txt=$(tr -d '\r\n' < "$f" 2>/dev/null) || return
    while [[ "$txt" == *"{"* ]] && (( iter < 40 )); do
        iter=$((iter + 1))
        while IFS= read -r obj; do
            key=""
            [[ "$obj" =~ ^(\"[^\"]*\")[[:space:]]*: ]] && key=${BASH_REMATCH[1]}
            local body=${obj#*\{}
            local idlike=0
            [[ "$key" =~ ^$UUID_RX$ ]] && idlike=1
            [[ "$body" =~ \"(id|uuid|profileId|minecraftUuid|remoteId)\"[[:space:]]*:[[:space:]]*$UUID_RX ]] && idlike=1
            [ $idlike -eq 1 ] || continue
            [[ "$body" =~ \"(lastVersionId|gameDir|javaArgs|resolution|javaDir|icon)\" ]] && continue
            grep -oE '"(minecraftUsername|displayName|name|playerName|profileName|username)"[[:space:]]*:[[:space:]]*"[A-Za-z0-9_]{2,16}"' <<< "$body" | sed -E 's/.*"([A-Za-z0-9_]+)"$/\1/'
        done < <(grep -oE '("[^"]*"[[:space:]]*:[[:space:]]*)?\{[^{}]*\}' <<< "$txt")
        txt=$(sed -E 's/\{[^{}]*\}/0/g' <<< "$txt")
    done
}
json_fallback() {
    local f=$1 rx v out=() stop=" accounts account value values name type offline cracked microsoft mojang legacy default profile profiles settings config true false null "
    for rx in '"(displayName|minecraftUsername|username|playerName)"[[:space:]]*:[[:space:]]*"[A-Za-z0-9_]{2,16}"' '"name"[[:space:]]*:[[:space:]]*"[A-Za-z0-9_]{2,16}"'; do
        while IFS= read -r v; do
            [ -z "$v" ] && continue
            case "$stop" in *" ${v,,} "*) continue ;; esac
            out+=("$v")
        done < <(grep -aoE "$rx" "$f" 2>/dev/null | sed -E 's/.*"([A-Za-z0-9_]+)"$/\1/')
        [ ${#out[@]} -gt 0 ] && break
    done
    [ ${#out[@]} -gt 0 ] && printf '%s\n' "${out[@]}"
}
parse_account_files() {
    local total=${#ACC_FILES[@]} i=0 f names b src isacc
    for f in "${ACC_FILES[@]}"; do
        i=$((i + 1)); ACCFILE_COUNT=$i
        RECENT_FILE=""; echo "$f" >> "$TMPD/recent.acc"; RECENT_FILE="$TMPD/recent.acc"
        set_status "$(tf st_files "$i" "$total")" $(( 100 * i / total ))
        b=${f##*/}
        mapfile -t names < <(json_names "$f" | sort -u)
        isacc=0
        shopt -s nocasematch
        [[ "$b" =~ account|^\.?hmcl\.json$ ]] && isacc=1
        [[ "$b" == "user.json" && "$f" == */xmcl/* ]] && isacc=1
        [[ "$f" == */LiquidBounce/* ]] && isacc=1
        shopt -u nocasematch
        if [ ${#names[@]} -eq 0 ] && [ $isacc -eq 1 ]; then mapfile -t names < <(json_fallback "$f" | sort -u); fi
        [ ${#names[@]} -eq 0 ] && continue
        local hint=""; shopt -s nocasematch; [[ "$b" == *tlauncher* ]] && hint=tlauncher; shopt -u nocasematch
        launcher_info "$f" "$hint"
        src="acc:$b"; [[ "$f" == */LiquidBounce/* ]] && src="lb"
        local n; for n in "${names[@]}"; do [ -n "$n" ] && add_account "$n" "$LI_NAME" "$LI_DETAIL" "$src" "$f" "${FILE_TS[$f]:-0}"; done
    done
}

bytes_of() { od -An -v -tu1 "$1" 2>/dev/null | tr -s ' \n' '\n\n' | sed '/^$/d'; }
read_ias_store() {
    local f=$1 B=() p=0 count i len s type n
    IAS_NAMES=(); IAS_UNKNOWN=""
    { printf '\x1f\x8b\x08\x00\x00\x00\x00\x00\x00\xff'; tail -c +3 "$f"; } | gzip -dc 2>/dev/null > "$TMPD/ias.bin"
    [ -s "$TMPD/ias.bin" ] || return 1
    mapfile -t B < <(bytes_of "$TMPD/ias.bin")
    (( ${#B[@]} >= 2 )) || return 1
    count=$(( B[0] * 256 + B[1] )); p=2
    jutf() {
        (( p + 2 <= ${#B[@]} )) || return 1
        len=$(( B[p] * 256 + B[p+1] )); p=$((p + 2))
        (( p + len <= ${#B[@]} )) || return 1
        s=""; local k; for (( k=0; k<len; k++ )); do s+=$(printf "\\x$(printf '%02x' "${B[p+k]}")"); done
        p=$((p + len))
    }
    for (( i=0; i<count; i++ )); do
        jutf || break; type=$s
        case "$type" in
            ias:offline_v1) jutf || break; IAS_NAMES+=("$s"$'\x1f'"${T[offline]}") ;;
            ias:offline_v2) jutf || break; n=$s; (( p < ${#B[@]} )) || break; if (( B[p] != 0 )); then p=$((p + 17)); else p=$((p + 1)); fi; IAS_NAMES+=("$n"$'\x1f'"${T[offline]}") ;;
            ias:microsoft_v1) p=$((p + 17)); jutf || break; n=$s; jutf || break; IAS_NAMES+=("$n"$'\x1f'"Microsoft") ;;
            *) IAS_UNKNOWN=$type; break ;;
        esac
    done
    unset -f jutf
    return 0
}
nbt_strings() {
    local f=$1 B=() i j k n len vlen s ok kb
    mapfile -t B < <(bytes_of "$f")
    if (( ${#B[@]} >= 2 )) && (( B[0] == 31 && B[1] == 139 )); then mapfile -t B < <(gzip -dc "$f" 2>/dev/null | od -An -v -tu1 | tr -s ' \n' '\n\n' | sed '/^$/d'); fi
    local keys=("username" "name")
    for (( i=0; i<${#B[@]}-5; i++ )); do
        (( B[i] == 8 )) || continue
        len=$(( B[i+1] * 256 + B[i+2] ))
        for k in "${keys[@]}"; do
            (( len == ${#k} )) || continue
            ok=1
            for (( j=0; j<len; j++ )); do printf -v kb '%d' "'${k:j:1}"; (( B[i+3+j] == kb )) || { ok=0; break; }; done
            (( ok )) || continue
            n=$(( i + 3 + len ))
            (( n + 2 <= ${#B[@]} )) || continue
            vlen=$(( B[n] * 256 + B[n+1] ))
            (( vlen > 0 && vlen <= 32 && n + 2 + vlen <= ${#B[@]} )) || continue
            s=""; for (( j=0; j<vlen; j++ )); do s+=$(printf "\\x$(printf '%02x' "${B[n+2+j]}")"); done
            printf '%s\n' "$s"
        done
    done
}
check_ias_and_alts() {
    local f x n kind
    for f in "${IAS_STORES[@]}"; do
        launcher_info "$f"
        if ! read_ias_store "$f"; then add_alert med "${T[a_iasunread]}" "$(tf d_iasunread "$f")"; continue; fi
        for x in "${IAS_NAMES[@]}"; do add_account "${x%%$'\x1f'*}" "$LI_NAME" "$LI_DETAIL" "iasrec:${x#*$'\x1f'}" "$f" "${FILE_TS[$f]:-0}"; done
        if [ -n "$IAS_UNKNOWN" ]; then add_alert med "${T[a_iaspart]}" "$(tf d_iaspart "$f" "$IAS_UNKNOWN" "${#IAS_NAMES[@]}")"
        elif [ ${#IAS_NAMES[@]} -eq 0 ]; then add_alert info "${T[a_iasempty]}" "$f"; fi
    done
    for f in "${IAS_JSON[@]}"; do
        launcher_info "$f"
        while IFS= read -r n; do [ -n "$n" ] && add_account "$n" "$LI_NAME" "$LI_DETAIL" "iasrec:old" "$f" "${FILE_TS[$f]:-0}"; done < <(grep -oE '"(name|username|alias)"[[:space:]]*:[[:space:]]*"[A-Za-z0-9_]{2,16}"' "$f" 2>/dev/null | sed -E 's/.*"([A-Za-z0-9_]+)"$/\1/' | sort -u)
    done
    if [ -f "$TMPD/iasd.all" ]; then
        while IFS= read -r f; do
            [ -n "$f" ] && [ ! -f "$f/.hidden/accounts_v1.do_not_send_to_anyone" ] && add_alert med "${T[a_iasdir]}" "$(tf d_iasdir "$f")"
        done < "$TMPD/iasd.all"
    fi
    for f in "${MODS[@]}"; do
        launcher_info "$f"; local where=$LI_NAME; [ -n "$LI_DETAIL" ] && where+=" › $LI_DETAIL"
        add_alert med "${T[a_mod]}" "$(tf d_mod "${f##*/}" "$where")"
    done
    for f in "${METEOR[@]}"; do
        launcher_info "$f"; local where=$LI_NAME; [ -n "$LI_DETAIL" ] && where+=" › $LI_DETAIL"
        local names=(); mapfile -t names < <(nbt_strings "$f" | grep -E '^[A-Za-z0-9_]{2,16}$' | sort -u)
        for n in "${names[@]}"; do add_account "$n" "$LI_NAME" "$LI_DETAIL" meteor "$f" "${FILE_TS[$f]:-0}"; done
        add_alert high "${T[a_meteor]}" "$(tf d_meteor "$f" "$where" "${#names[@]}")"
    done
    for x in "${ALTSTORES[@]}"; do
        kind=${x%%$'\x1f'*}; f=${x#*$'\x1f'}
        launcher_info "$f"; local where=$LI_NAME; [ -n "$LI_DETAIL" ] && where+=" › $LI_DETAIL"
        if [ "$kind" = "wurst" ]; then add_alert high "${T[a_wurst]}" "$(tf d_enc "$f" "$where" "$(fmt_dt "${FILE_TS[$f]:-0}")")"
        else add_alert med "${T[a_keychain]}" "$(tf d_enc "$f" "$where" "$(fmt_dt "${FILE_TS[$f]:-0}")")"; fi
    done
}

is_mapped() { resolve_orig "$1"; [ -n "$RO_KIND" ]; }
check_log_integrity() {
    local o game logs files newest last mt latest perm attr
    for o in "${OPTIONS[@]}"; do
        is_mapped "$o" && continue
        game=${o%/*}
        [ -f "$game/servers.dat" ] || [ -d "$game/saves" ] || [ -d "$game/resourcepacks" ] || [ -e "$game/logs" ] || continue
        logs="$game/logs"
        if [ ! -e "$logs" ]; then add_alert med "${T[a_nologs]}" "$(tf d_nologs "$game")"; continue; fi
        [ -L "$logs" ] && continue
        [ -d "$logs" ] || continue
        attr=$(lsattr -d "$logs" 2>/dev/null | cut -d' ' -f1)
        if [[ "$attr" == *i* ]]; then add_alert high "${T[a_immut]}" "$(tf d_immut "$logs")"
        elif [[ "$attr" == *a* ]]; then add_alert med "${T[a_append]}" "$logs"; fi
        perm=$(stat -c '%A' "$logs" 2>/dev/null)
        [ "${perm:2:1}" = "-" ] && add_alert med "${T[a_ro]}" "$(tf d_ro "$logs" "$perm")"
        files=$(find "$logs" -maxdepth 1 -type f 2>/dev/null | wc -l)
        if [ "$files" -eq 0 ]; then add_alert med "${T[a_empty]}" "$logs"; continue; fi
        latest="$logs/latest.log"
        [ -f "$latest" ] && [ ! -s "$latest" ] && add_alert med "${T[a_latest0]}" "$(tf d_latest0 "$latest")"
        newest=$(find "$logs" -maxdepth 1 -type f -printf '%T@\n' 2>/dev/null | sort -rn | head -1); newest=${newest%%.*}
        last=$(stat -c %Y "$o" 2>/dev/null || echo 0)
        for mt in "$game/servers.dat" "$game/usercache.json"; do [ -f "$mt" ] && (( $(stat -c %Y "$mt") > last )) && last=$(stat -c %Y "$mt"); done
        if [ -n "$newest" ] && (( last - newest > 86400 )); then add_alert med "${T[a_old]}" "$(tf d_old "$game" "$(fmt_dt "$newest")" "$(fmt_dt "$last")")"; fi
    done
    local f
    for f in "${LOGCFGS[@]}"; do
        is_mapped "$f" && continue
        if grep -qiE 'level[[:space:]]*=[[:space:]]*"off"' "$f" 2>/dev/null || ! grep -qi 'logs/latest\.log' "$f" 2>/dev/null; then add_alert high "${T[a_logcfg]}" "$(tf d_logcfg "$f")"; fi
    done
    for f in "${CONFIGS[@]}"; do
        is_mapped "$f" && continue
        grep -qiE -- '-Dlog4j2?\.(configurationFile|level|rootLogger[A-Za-z]*)|log4j2?\.configurationFile' "$f" 2>/dev/null && add_alert high "${T[a_cfg4j]}" "$(tf d_cfg4j "$f")"
    done
}

check_processes() {
    local pid args user gd cfg
    while read -r pid args; do
        [[ "$args" == *java* ]] || continue
        [[ "$args" =~ (minecraft|--username|lunar|net\.fabricmc|cpw\.mods|forge) ]] || continue
        user=""; gd=""
        [[ "$args" =~ --username[\ =]\"?([^\ \"]+) ]] && user=${BASH_REMATCH[1]}
        [[ "$args" =~ --gameDir[\ =]([^\ ]+) ]] && gd=${BASH_REMATCH[1]}
        if [ -n "$user" ]; then
            launcher_info "${gd:-/proc/$pid}/x"
            add_account "$user" "$LI_NAME" "$LI_DETAIL" "game:$pid" "$gd" "$(date +%s)"
        fi
        if [[ "$args" =~ -Dlog4j2?\.configurationFile=\"?([^\ \"]+) ]]; then
            cfg=${BASH_REMATCH[1]}
            [[ "$cfg" =~ /log_configs/client-1\.[0-9]+\.xml$ ]] || add_alert med "${T[a_proccfg]}" "$(tf d_pid "$pid" "$cfg")"
        fi
        [[ "$args" =~ -Dlog4j2?\.(level|rootLogger[A-Za-z]*)=off ]] && add_alert high "${T[a_procoff]}" "PID $pid"
    done < <(ps -eo pid=,args= 2>/dev/null)
}

check_other_systems() {
    local m f size
    if [ "$NOWIN" -eq 0 ]; then
        local i=0 total=${#WIN_MOUNTS[@]}
        for m in "${WIN_MOUNTS[@]}"; do
            i=$((i + 1))
            if [ "$IS_WSL" -eq 1 ]; then add_alert info "${T[a_wsl]}" "$(tf d_wsl "${WIN_LABEL[$m]}")"
            else add_alert med "${T[a_winmnt]}" "$m"; fi
            local u roots=()
            for u in "$m"/Users/*/; do
                u=${u%/}
                case "${u##*/}" in Public|Default|"Default User"|"All Users"|defaultuser0) continue ;; esac
                local r; for r in "${WIN_REL[@]}"; do [ -d "$u/$r" ] && roots+=("$u/$r"$'\x1f'"-1"); done
                for r in Desktop Downloads Documents; do [ -d "$u/$r" ] && roots+=("$u/$r"$'\x1f'"3"); done
            done
            local j=0 e
            for e in "${roots[@]}"; do
                j=$((j + 1))
                UI_STATUS="$(tf st_win "${WIN_LABEL[$m]}")  ${e%%$'\x1f'*}"
                walk "${e%%$'\x1f'*}" "${e#*$'\x1f'}" "$j" "${#roots[@]}"
            done
        done
    fi
    for m in "${SI_WINUNM[@]}"; do add_alert med "${T[a_winunm]}" "$(tf d_winunm "${m%% *}" "${m#* }")"; done
    if [ "$IS_ROOT" -eq 1 ] && command -v efibootmgr >/dev/null 2>&1; then
        local e; e=$(efibootmgr 2>/dev/null | grep -i 'windows boot manager' | head -1 | sed 's/^Boot[0-9A-F]*\*\? *//')
        [ -n "$e" ] && add_alert info "${T[a_efi]}" "$e"
    fi
    [ ${#SI_VM[@]} -gt 0 ] && add_alert info "${T[a_vmsoft]}" "$(IFS=,; printf '%s' "${SI_VM[*]}" | sed 's/,/, /g')"
}
check_vm_disks() {
    local f
    for f in "${DISKS[@]}"; do
        add_alert info "${T[a_vmdisk]}" "$(tf d_vmdisk "$f" "$(awk -v s="${FILE_SIZE[$f]:-0}" 'BEGIN{printf "%.1f", s/1073741824}')")"
    done
}
check_snapshot_deleted() {
    local key line launcher detail src path ts count=0
    declare -A seen
    for key in "${!ACC_E[@]}"; do
        while IFS=$'\x1f' read -r launcher detail src path ts; do
            [ -z "$path" ] && continue
            resolve_orig "$path"
            [ "$RO_KIND" = "snap" ] || continue
            [ -n "${seen[$path]:-}" ] && continue; seen[$path]=1
            [ -e "$RO_PATH" ] && continue
            count=$((count + 1))
            (( count <= 40 )) && add_alert high "${T[a_snapdel]}" "$(tf d_snapdel "$RO_PATH" "$RO_TAG" "${ACC_NAME[$key]}")"
        done <<< "${ACC_E[$key]}"
    done
    (( count > 40 )) && add_alert high "$(tf a_snapdelmany "$count")" "${T[d_first40]}"
}

short_source() {
    case "$1" in
        log) printf 'log' ;;
        ias) printf '%s' "${T[src_ias]}" ;;
        acc:*) printf '%s' "${T[src_acc]}" ;;
        iasrec:*) printf '%s' "${T[src_iasrec]}" ;;
        game:*) printf '%s' "${T[src_game]}" ;;
        meteor) printf '%s' "${T[src_meteor]}" ;;
        lb) printf '%s' "${T[src_lb]}" ;;
        *) printf '%s' "$1" ;;
    esac
}
# region ADX-SECURITY
AB_TAG=''
AB_COUNT=0
AB_EP_RX='(-ExecutionPolicy|-ep|-exec[a-z]*|Set-ExecutionPolicy)[[:space:]]+Bypass'
AB_CTX_RX='(^|[^a-z])ss([^a-z]|$)|screen ?share|alt ?detect|ss ?tool|prefetch|journal|minecraft|anti ?cheat|log ?clean|hwid|recycle|string ?clean|self ?destruct|inject|ghost ?client|vape|doomsday|whiteout|cleaner|history'
AB_MITM_RX='mitmproxy|fiddler|DO_NOT_TRUST|charles|portswigger|burp|http ?toolkit|proxyman|sslsplit|bettercap'
abt() { if [ "${LANG_CODE:-TR}" = "EN" ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
ab_alert() { AB_COUNT=$((AB_COUNT + 1)); [ -z "$AB_TAG" ] && AB_TAG="$(abt '[Güvenlik] ' '[Security] ')"; add_alert "$1" "$AB_TAG$2" "${3-}"; }
ab_status() { if declare -F set_status >/dev/null 2>&1; then set_status "$1"; fi; }
ab_dt() { date -d "@$1" '+%Y-%m-%d %H:%M' 2>/dev/null; }
ab_cut() { printf '%s' "$(( ${START_S:-$(date +%s)} - 1800 ))"; }
ab_trim() { local s=${1//$'\r'/} n=${2:-150}; s=${s//$'\n'/ }; (( ${#s} > n )) && s="${s:0:n}..."; printf '%s' "$s"; }
ab_birth() { local b; b=$(stat -c %W "$1" 2>/dev/null); [[ "$b" =~ ^[0-9]+$ ]] || b=0; printf '%s' "$b"; }
ab_urldec() { local s=${1//+/ }; s=${s//\\/\\\\}; printf '%b' "${s//%/\\x}" 2>/dev/null; }

ab_ancestors() {
    local pid=$$ n=0 pp
    while [ -n "$pid" ] && [ "$pid" -gt 1 ] && (( n < 40 )); do
        printf '%s\n' "$pid"
        pp=$(awk '/^PPid:/{print $2}' "/proc/$pid/status" 2>/dev/null)
        [ "$pp" = "$pid" ] && break
        pid=$pp; n=$((n + 1))
    done
}

ab_env_values() {
    local name=$1 pid
    for pid in $(ab_ancestors); do
        tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | grep -a "^$name=" | head -1 | cut -d= -f2-
    done | awk 'NF && !s[$0]++'
}

ab_prior_use() {
    ab_status "$(abt 'Önceki kullanım izleri aranıyor...' 'Looking for traces of earlier use...')"
    local cut t d b h f mt base n=0 depth=3 lvl note
    cut=$(ab_cut)
    [ "$MODE" = quick ] && depth=2
    for t in "${TMPDIR:-/tmp}" /tmp /var/tmp; do
        d="$t/AltDetectorX"; [ -d "$d" ] || continue
        b=$(ab_birth "$d")
        if (( b > 0 && b < cut )); then
            ab_alert med "$(abt 'AltDetectorX bu bilgisayarda daha önce çalıştırılmış' 'AltDetectorX was run on this computer before')" "$d  ($(abt 'ilk indirme' 'first download'): $(ab_dt "$b"))  ($(abt 'önceki bir SS ya da SS öncesi deneme olabilir' 'may be an earlier SS or a test run before the SS'))"
        fi
    done
    for h in "${HOMES[@]}"; do
        while IFS= read -r -d '' f; do
            (( n >= 25 )) && break
            [ -n "$SELF" ] && [ "$f" = "$SELF" ] && continue
            case "$f" in "${TMPDIR:-/tmp}/AltDetectorX"|"${TMPDIR:-/tmp}/AltDetectorX/"*|/tmp/AltDetectorX|/tmp/AltDetectorX/*) continue ;; esac
            [ -n "${EXPORT:-}" ] && [ "$f" = "$EXPORT" ] && continue
            mt=$(stat -c %Y "$f" 2>/dev/null || echo 0)
            base=${f##*/}
            if [[ "$base" =~ ^AltDetectorX_[0-9]{8}_[0-9]{4}\.txt$ ]] && (( mt >= cut )); then continue; fi
            n=$((n + 1))
            if [ -f "$f" ] && [[ "${base,,}" == *.txt ]] && head -c 65536 "$f" 2>/dev/null | LC_ALL=C grep -aq '^[[:space:]]*#[[:space:]]*AltDetectorX'; then
                ab_alert med "$(abt 'Önceki AltDetectorX tarama raporu bulundu' 'Earlier AltDetectorX scan report found')" "$f  ($(abt 'tarih' 'date'): $(ab_dt "$mt"))  ($(abt 'bilgisayar daha önce taranmış ya da SS öncesi denenmiş' 'the computer was scanned before or tested before the SS'))"
            elif [ -f "$f" ] && [[ "${base,,}" =~ \.(sh|ps1|bat|cmd)$ ]]; then
                lvl=med; note=""
                if LC_ALL=C grep -aqE '(add_alert|ab_alert|ab_run_all)[[:space:]]*\(\)[[:space:]]*\{[[:space:]]*(:|return[[:space:]]*[0-9]*)?[[:space:]]*;?[[:space:]]*\}|function[[:space:]]+(Add-Alert|Add-AbAlert|Invoke-SecurityChecks)[[:space:]]*\{[[:space:]]*\}' "$f" 2>/dev/null; then
                    lvl=high; note="  ($(abt 'uyarı fonksiyonu etkisizleştirilmiş: değiştirilmiş kopya' 'alert function neutralised: modified copy'))"
                fi
                ab_alert "$lvl" "$(abt 'AltDetectorX script kopyası bulundu' 'AltDetectorX script copy found')" "$f  ($(abt 'son değişiklik' 'last modified'): $(ab_dt "$mt"))$note"
            else
                ab_alert med "$(abt 'AltDetectorX daha önce indirilmiş' 'AltDetectorX was downloaded before')" "$f  ($(ab_dt "$mt"))"
            fi
        done < <(
            for d in "$h/Downloads" "$h/Desktop" "$h/Documents" "$h/İndirilenler" "$h/Masaüstü" "$h/Belgeler"; do
                [ -d "$d" ] && find "$d" -maxdepth "$depth" \( -iname '*alt*detector*' -print0 -prune \) 2>/dev/null
            done
            find "$h" -mindepth 1 -maxdepth 1 -iname '*alt*detector*' -print0 2>/dev/null
        )

        f="$h/.local/share/recently-used.xbel"
        if [ -f "$f" ]; then
            local c
            c=$(LC_ALL=C grep -aoiE 'href="[^"]*alt-?detector[^"]*"' "$f" 2>/dev/null | head -3 | sed 's/^href="//;s/"$//' | tr '\n' ' ')
            [ -n "$c" ] && ab_alert med "$(abt 'AltDetectorX dosyası daha önce açılmış (son kullanılanlar)' 'An AltDetectorX file was opened before (recent files)')" "$(ab_trim "$(ab_urldec "$c")" 220)  ($f)"
            c=$(LC_ALL=C grep -aoiE 'href="[^"]*(bypas|baypas)[^"]*"' "$f" 2>/dev/null | head -3 | sed 's/^href="//;s/"$//' | tr '\n' ' ')
            [ -n "$c" ] && ab_alert high "$(abt 'Adında "bypass" geçen dosya açılmış (son kullanılanlar)' 'A file named "bypass" was opened (recent files)')" "$(ab_trim "$(ab_urldec "$c")" 220)  ($f)"
        fi

        if command -v getfattr >/dev/null 2>&1; then
            local cur line v
            declare -A seenx=()
            for d in "$h/Downloads" "$h/İndirilenler" "$h/Desktop" "$h/Masaüstü"; do
                [ -d "$d" ] || continue
                cur=""
                while IFS= read -r line; do
                    case "$line" in
                        "# file: "*) cur=${line#"# file: "} ;;
                        user.xdg.origin.url=*|user.xdg.referrer.url=*)
                            v=${line#*=}; v=${v#\"}; v=${v%\"}
                            [ -n "${seenx[$cur]:-}" ] && continue
                            if [[ "${v,,}" == *altdetector* ]]; then
                                seenx[$cur]=1
                                if [[ "${cur,,}" == *altdetector* ]]; then
                                    ab_alert med "$(abt 'AltDetectorX sitesinden indirilmiş dosya' 'File downloaded from AltDetectorX')" "$cur  ($(abt 'kaynak' 'source'): $(ab_trim "$v" 140))"
                                else
                                    ab_alert high "$(abt 'AltDetectorX dosyası indirilmiş ve adı değiştirilmiş' 'AltDetectorX file downloaded and renamed')" "$cur  ($(abt 'kaynak' 'source'): $(ab_trim "$v" 140))"
                                fi
                            elif [[ "${v,,}" =~ bypas|baypas|anti-?ss|self-?destruct ]] || [[ "${cur,,}" =~ bypas|baypas ]]; then
                                seenx[$cur]=1
                                ab_alert high "$(abt 'Bypass aracı olabilecek indirilmiş dosya' 'Downloaded file that may be a bypass tool')" "$cur  ($(abt 'kaynak' 'source'): $(ab_trim "$v" 140))"
                            fi
                            ;;
                    esac
                done < <(timeout 20 getfattr -R -d -m '^user\.xdg\.' --absolute-names "$d" 2>/dev/null)
            done
            unset seenx
        fi
    done
}

AB_RULES=(
    'journalctl.*--(vacuum|rotate)|rm[[:space:]].*(/var/log|/journal)|truncate.*/var/log|>[[:space:]]*/var/log/'$'\x1f''high'$'\x1f''Sistem günlüğü silme komutu'$'\x1f''System log delete command'
    'chattr[[:space:]].*(minecraft|logs)|chmod[[:space:]].*(minecraft|/logs)|setfacl.*(minecraft|logs)'$'\x1f''high'$'\x1f''Oyun klasörünün izin/özniteliği değiştirilmiş'$'\x1f''Game folder permission/attribute changed'
    'date[[:space:]]+(-s|--set)|timedatectl[[:space:]]+set-(time|ntp[[:space:]]+(false|0|no))|hwclock[[:space:]]+--set|faketime'$'\x1f''med'$'\x1f''Sistem saati değiştirme komutu'$'\x1f''System time change command'
    'LD_PRELOAD=|BASH_ENV=|ld\.so\.preload|alias[[:space:]]+(grep|find|cat|ps|stat|ls|zcat)='$'\x1f''high'$'\x1f''Komut ezme/kanca (hook) girişimi'$'\x1f''Command override/hook attempt'
    '/etc/hosts|curlrc|wgetrc|mitmproxy|mitmdump|sslsplit|bettercap|SSLKEYLOGFILE|iptables.*(github|443)|proxychains'$'\x1f''med'$'\x1f''İndirmeyi yönlendirme denemesi (hosts/proxy/curlrc)'$'\x1f''Attempt to redirect the download (hosts/proxy/curlrc)'
    '(pkill|killall|kill)[[:space:]].*(altdetector|bash)|inotifywait.*(minecraft|altdetector|/tmp)'$'\x1f''high'$'\x1f''AltDetectorX/kabuk kapatma ya da izleme komutu'$'\x1f''Command killing or watching AltDetectorX/the shell'
    '(nano|vim?|nvim|gedit|kate|code|less|more|sed|mousepad|xed|micro)[[:space:]].*altdetector[^[:space:]]*\.(sh|ps1)'$'\x1f''high'$'\x1f''AltDetectorX script içeriği açılmış/düzenlenmiş'$'\x1f''AltDetectorX script content opened/edited'
    'mount[[:space:]].*(--bind|-o[[:space:]]*[^[:space:]]*bind|tmpfs).*(minecraft|logs)'$'\x1f''high'$'\x1f''Oyun klasörü üzerine bağlama (mount) komutu'$'\x1f''Mount command over the game folder'
    'bypas|baypas'$'\x1f''high'$'\x1f''Komut geçmişinde "bypass" geçiyor'$'\x1f''Command history contains "bypass"'
)
AB_RULES_SOLO=(
    '(^|[;&|[:space:]])(sudo[[:space:]]+)?(rm|shred|srm|wipe|unlink|truncate)[[:space:]].*(minecraft|lunarclient|feather|prismlauncher|polymc|multimc|tlauncher|sklauncher|/logs|\.log)'$'\x1f''high'$'\x1f''Minecraft dosyası/logu silme komutu'$'\x1f''Command deleting Minecraft files/logs'
    'history[[:space:]]+-c|unset[[:space:]]+HISTFILE|HISTFILE=/dev/null|HISTSIZE=0|set[[:space:]]+\+o[[:space:]]+history'$'\x1f''med'$'\x1f''Komut geçmişi temizleme/kapatma'$'\x1f''Command history cleared/disabled'
)

ab_history() {
    ab_status "$(abt 'Komut geçmişi inceleniyor...' 'Checking command history...')"
    local h f total prior first r rx lvl tr en line budget=30 k
    local rules=("${AB_RULES[@]}")
    [ -n "${AB_STANDALONE:-}" ] && rules+=("${AB_RULES_SOLO[@]}")
    for h in "${HOMES[@]}"; do
        for f in "$h/.bash_history" "$h/.zsh_history" "$h/.zhistory" "$h/.history" "$h/.local/share/fish/fish_history" "$h/.sh_history"; do
            [ -f "$f" ] || continue
            total=$(wc -l < "$f" 2>/dev/null || echo 0)
            prior=$(LC_ALL=C grep -anI 'alt-\?detector' "$f" 2>/dev/null | awk -F: -v t="$total" '$1 <= t - 6' | wc -l)
            if (( prior > 0 )); then
                first=$(LC_ALL=C grep -aiI 'alt-\?detector' "$f" 2>/dev/null | head -1); first=${first#: [0-9]*:[0-9]*;}; first=${first#- cmd: }
                ab_alert med "$(abt 'Komut geçmişinde daha önceki AltDetectorX komutları var' 'Command history contains earlier AltDetectorX commands')" "$(abt "$prior komut, ilki" "$prior commands, first"): $(ab_trim "$first" 140)  ($f)"
            fi
            for r in "${rules[@]}"; do
                IFS=$'\x1f' read -r rx lvl tr en <<< "$r"
                k=0
                while IFS= read -r line; do
                    (( budget <= 0 )) && break
                    line=${line#: [0-9]*:[0-9]*;}; line=${line#- cmd: }
                    if [ "$rx" = 'bypas|baypas' ]; then
                        local rest; rest=$(printf '%s' "$line" | LC_ALL=C sed -E "s/$AB_EP_RX//Ig")
                        printf '%s' "$rest" | LC_ALL=C grep -qiE 'bypas|baypas' || continue
                    fi
                    k=$((k + 1)); (( k > 3 )) && break
                    budget=$((budget - 1))
                    ab_alert "$lvl" "$(abt "Komut geçmişi: $tr" "Command history: $en")" "$(ab_trim "$line" 160)  ($f)"
                done < <(LC_ALL=C grep -aiE "$rx" "$f" 2>/dev/null | tail -20)
            done
        done
    done
}

ab_browser_dirs() {
    local h rel name base d cache
    local chromium=(
        ".config/google-chrome|Chrome" ".config/google-chrome-beta|Chrome Beta" ".config/google-chrome-unstable|Chrome Dev" ".config/chromium|Chromium"
        ".config/BraveSoftware/Brave-Browser|Brave" ".config/microsoft-edge|Edge" ".config/microsoft-edge-beta|Edge Beta" ".config/vivaldi|Vivaldi"
        ".config/opera|Opera" ".config/opera-beta|Opera Beta" ".config/yandex-browser|Yandex" ".config/thorium|Thorium"
        ".var/app/com.google.Chrome/config/google-chrome|Chrome (Flatpak)" ".var/app/org.chromium.Chromium/config/chromium|Chromium (Flatpak)"
        ".var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser|Brave (Flatpak)" ".var/app/com.microsoft.Edge/config/microsoft-edge|Edge (Flatpak)"
        ".var/app/com.vivaldi.Vivaldi/config/vivaldi|Vivaldi (Flatpak)" ".var/app/com.opera.Opera/config/opera|Opera (Flatpak)"
        "snap/chromium/common/chromium|Chromium (Snap)"
    )
    local gecko=(
        ".mozilla/firefox|Firefox" "snap/firefox/common/.mozilla/firefox|Firefox (Snap)" ".var/app/org.mozilla.firefox/.mozilla/firefox|Firefox (Flatpak)"
        ".librewolf|LibreWolf" ".var/app/io.gitlab.librewolf-community/.librewolf|LibreWolf (Flatpak)" ".floorp|Floorp" ".waterfox|Waterfox" ".zen|Zen"
    )
    for h in "${HOMES[@]}"; do
        for rel in "${chromium[@]}"; do
            name=${rel#*|}; rel=${rel%%|*}; base="$h/$rel"
            [ -d "$base" ] || continue
            for d in "$base" "$base/Default" "$base"/Profile\ * "$base/Guest Profile"; do
                [ -f "$d/History" ] || [ -f "$d/Preferences" ] || continue
                cache=""
                case "$rel" in
                    .config/*) cache="$h/.cache/${rel#.config/}"; [ "$d" != "$base" ] && cache+="/${d##*/}"; cache+="/Cache/Cache_Data" ;;
                    .var/app/*/config/*) cache="$h/${rel/\/config\///cache/}"; [ "$d" != "$base" ] && cache+="/${d##*/}"; cache+="/Cache/Cache_Data" ;;
                esac
                printf 'chromium\x1f%s\x1f%s\x1f%s\n' "$name" "$d" "$cache"
            done
        done
        for rel in "${gecko[@]}"; do
            name=${rel#*|}; rel=${rel%%|*}
            for d in "$h/$rel"/*/; do
                d=${d%/}
                [ -f "$d/places.sqlite" ] && printf 'gecko\x1f%s\x1f%s\x1f\n' "$name" "$d"
            done
        done
    done
}

ab_url_cat() {
    local u=${1,,}
    if [[ "$u" =~ raw\.githubusercontent\.com/extez61/altdetectorx|/blob/|/raw/|\.ps1|\.sh([^a-z]|$)|\.bat ]]; then AB_LVL=med; AB_TITLE=$(abt 'AltDetectorX kaynak kodu tarayıcıda açılmış' 'AltDetectorX source code was opened in the browser')
    elif [[ "$u" =~ /archive/|\.zip|/zipball|/tarball|/releases ]]; then AB_LVL=med; AB_TITLE=$(abt 'AltDetectorX tarayıcıdan indirilmiş' 'AltDetectorX was downloaded with the browser')
    elif [[ "$u" =~ /fork|/issues|/pulls|/commits?/|/compare|/network|/blame|/tree/ ]]; then AB_LVL=med; AB_TITLE=$(abt 'AltDetectorX deposu ayrıntılı incelenmiş' 'The AltDetectorX repository was examined in detail')
    elif [[ "$u" =~ github\.com/extez61/altdetectorx ]]; then AB_LVL=info; AB_TITLE=$(abt 'AltDetectorX GitHub sayfası ziyaret edilmiş' 'The AltDetectorX GitHub page was visited')
    else AB_LVL=med; AB_TITLE=$(abt 'AltDetectorX ile ilgili arama/sayfa' 'Search or page about AltDetectorX'); fi
}

ab_browsers() {
    ab_status "$(abt 'Tarayıcı geçmişi inceleniyor...' 'Checking browser history...')"
    local kind name dir cache f files s low pre tmp label hist now hb db key
    now=$(date +%s)
    while IFS=$'\x1f' read -r kind name dir cache; do
        [ -n "$dir" ] || continue
        label="$name: $dir"
        files=()
        if [ "$kind" = chromium ]; then
            for f in History History-journal Favicons "Top Sites" Shortcuts "Network Action Predictor" "Current Session" "Last Session" "Current Tabs" "Last Tabs"; do [ -f "$dir/$f" ] && files+=("$dir/$f"); done
            for f in "$dir"/Sessions/*; do [ -f "$f" ] && files+=("$f"); done
            hist="$dir/History"
        else
            for f in places.sqlite places.sqlite-wal favicons.sqlite favicons.sqlite-wal formhistory.sqlite formhistory.sqlite-wal; do [ -f "$dir/$f" ] && files+=("$dir/$f"); done
            hist="$dir/places.sqlite"
        fi
        db=$(ab_birth "$dir")
        if [ -f "$hist" ]; then
            hb=$(ab_birth "$hist")
            if (( db > 0 && hb > 0 && now - db > 14 * 86400 && now - hb < 3 * 86400 )); then
                ab_alert med "$(abt 'Tarayıcı geçmiş dosyası yakın zamanda yeniden oluşturulmuş' 'Browser history file was recreated recently')" "$label  ($(abt 'geçmiş dosyası' 'history file'): $(ab_dt "$hb"), $(abt 'profil' 'profile'): $(ab_dt "$db"))  ($(abt 'geçmiş silinmiş olabilir' 'history may have been deleted'))"
            fi
        elif [ "$kind" = chromium ] && [ -f "$dir/Preferences" ] && (( db > 0 && now - db > 14 * 86400 )); then
            ab_alert med "$(abt 'Tarayıcı profilinde geçmiş dosyası yok' 'Browser profile has no history file')" "$label  ($(abt 'geçmiş dosyası silinmiş olabilir' 'the history file may have been deleted'))"
        fi

        declare -A cats=() catn=()
        local byp=()
        local urls=()
        for f in "${files[@]}"; do
            mapfile -t -O "${#urls[@]}" urls < <(LC_ALL=C grep -aoiE '[[:graph:]]{0,200}alt-?detector[[:graph:]]{0,200}' "$f" 2>/dev/null | head -60)
            while IFS= read -r s; do
                s=$(ab_urldec "$s")
                [[ "$(printf '%s' "$s" | LC_ALL=C sed -E "s/$AB_EP_RX//Ig")" =~ [Bb][Yy][Pp][Aa][Ss]|[Bb][Aa][Yy][Pp][Aa][Ss] ]] || continue
                byp+=("$(ab_trim "$s" 140)")
            done < <(LC_ALL=C grep -aoiE '[[:print:]]{0,120}(bypas|baypas)[[:print:]]{0,120}' "$f" 2>/dev/null | head -80 | LC_ALL=C grep -iE "$AB_CTX_RX")
        done
        if [ -n "$cache" ] && [ -d "$cache" ] && [ "$MODE" != quick ]; then
            mapfile -t -O "${#urls[@]}" urls < <(timeout 30 env LC_ALL=C grep -rhoaiE -m 2 'https?://[^[:space:][:cntrl:]"]{0,40}extez61/altdetectorx[^[:space:][:cntrl:]"]{0,120}' "$cache" 2>/dev/null | head -30)
        fi
        for s in "${urls[@]}"; do
            low=${s,,}
            pre=${low%%alt*detector*}
            tmp=${pre%http*}
            [ "$tmp" != "$pre" ] && s=${s:${#tmp}}
            s=$(ab_trim "$(ab_urldec "$s")" 160)
            [[ "${s,,}" =~ ^[a-z0-9_.-]*/?alt-?detectorx?$ ]] && continue
            ab_url_cat "$s"
            key="$AB_LVL"$'\x1f'"$AB_TITLE"
            if [ -z "${catn[$key]:-}" ]; then catn[$key]=0; cats[$key]=""; fi
            [[ "${cats[$key]}" == *"$s"* ]] && continue
            if (( catn[$key] < 3 )); then
                [ -n "${cats[$key]}" ] && cats[$key]+="  |  "
                cats[$key]+="$s"; catn[$key]=$((catn[$key] + 1))
            fi
        done
        for key in "${!cats[@]}"; do ab_alert "${key%%$'\x1f'*}" "${key#*$'\x1f'}" "${cats[$key]}  ($label)"; done
        if (( ${#byp[@]} > 0 )); then
            local smp; smp=$(printf '%s\n' "${byp[@]}" | awk '!s[tolower($0)]++' | head -5 | paste -sd'|' | sed 's/|/  |  /g')
            ab_alert high "$(abt 'Tarayıcıda SS/bypass ile ilgili arama veya sayfa' 'SS/bypass related search or page in the browser')" "$smp  ($label)"
        fi
        unset cats catn
    done < <(ab_browser_dirs)
}

ab_network() {
    ab_status "$(abt 'İndirme yolu (hosts, proxy, curl) kontrol ediliyor...' 'Checking the download path (hosts, proxy, curl)...')"
    local l f h v n c lvl
    if [ -f /etc/hosts ]; then
        while IFS= read -r l; do
            l=${l%%#*}
            [[ "$l" =~ (^|[[:space:]])([^[:space:]]*\.)?(github\.com|githubusercontent\.com|github\.io|githubassets\.com)([[:space:]]|$) ]] && ab_alert high "$(abt 'hosts dosyasında GitHub yönlendirmesi' 'GitHub redirection in the hosts file')" "$(ab_trim "$l" 120)  (/etc/hosts)"
        done < /etc/hosts
    fi
    local rcs=()
    for h in "${HOMES[@]}"; do rcs+=("$h/.curlrc" "$h/.config/curlrc" "$h/.config/.curlrc"); done
    while IFS= read -r v; do rcs+=("$v/.curlrc"); done < <(ab_env_values CURL_HOME; [ -n "${CURL_HOME:-}" ] && printf '%s\n' "$CURL_HOME")
    for f in "${rcs[@]}"; do
        [ -f "$f" ] || continue
        lvl=med
        LC_ALL=C grep -qiE '^[[:space:]]*-{0,2}(proxy|x|resolve|connect-to|output|o|url|config|K|insecure|k|cacert|capath|preproxy|socks[a-z0-9]*|doh-url|dns-servers)([[:space:]=:]|$)' "$f" 2>/dev/null && lvl=high
        c=$(grep -vE '^[[:space:]]*(#|$)' "$f" 2>/dev/null | head -3 | paste -sd';')
        ab_alert "$lvl" "$(abt 'curl yapılandırma dosyası (curlrc) bulundu' 'curl configuration file (curlrc) found')" "$f  ($(abt 'içerik' 'content'): $(ab_trim "$c" 120))  ($(abt 'AltDetectorX indirmesi başka yere yönlendirilmiş olabilir' 'the AltDetectorX download may have been redirected'))"
    done
    for f in /etc/wgetrc "${HOMES[@]/%//.wgetrc}"; do
        [ -f "$f" ] || continue
        c=$(grep -iE '^[[:space:]]*(https?_proxy|use_proxy[[:space:]]*=[[:space:]]*on|check_certificate[[:space:]]*=[[:space:]]*off|output_document|input)' "$f" 2>/dev/null | head -3 | paste -sd';')
        [ -n "$c" ] && ab_alert med "$(abt 'wget yapılandırmasında proxy/sertifika ayarı' 'Proxy/certificate setting in the wget configuration')" "$f  ($(ab_trim "$c" 120))"
    done
    for n in http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY CURL_HOME CURL_CA_BUNDLE SSL_CERT_FILE SSL_CERT_DIR SSLKEYLOGFILE WGETRC; do
        while IFS= read -r v; do
            [ -n "$v" ] || continue
            lvl=med; case "$n" in SSLKEYLOGFILE|CURL_*|WGETRC) lvl=high ;; esac
            ab_alert "$lvl" "$(abt "Ağ trafiğini etkileyen ortam değişkeni: $n" "Environment variable affecting network traffic: $n")" "$n=$(ab_trim "$v" 120)"
        done < <({ ab_env_values "$n"; [ -n "${!n:-}" ] && printf '%s\n' "${!n}"; } | awk 'NF && !s[$0]++')
    done

    local d
    for d in /usr/local/share/ca-certificates /etc/ca-certificates/trust-source/anchors /etc/pki/ca-trust/source/anchors /usr/share/pki/trust/anchors /etc/pki/trust/anchors; do
        [ -d "$d" ] || continue
        while IFS= read -r -d '' f; do
            c=""
            if command -v openssl >/dev/null 2>&1; then c=$(openssl x509 -in "$f" -noout -subject -issuer 2>/dev/null | LC_ALL=C grep -iE "$AB_MITM_RX" | head -1); fi
            [ -z "$c" ] && [[ "${f,,}" =~ $AB_MITM_RX ]] && c=${f##*/}
            [ -n "$c" ] && ab_alert high "$(abt 'Trafiği çözmeye yarayan (MITM) kök sertifika kurulu' 'Root certificate used to intercept traffic (MITM) is installed')" "$(ab_trim "$c" 140)  ($f)"
        done < <(find "$d" -maxdepth 2 -type f -print0 2>/dev/null)
    done
    for h in "${HOMES[@]}"; do
        for f in "$h/.pki/nssdb/cert9.db" "$h"/.mozilla/firefox/*/cert9.db "$h"/snap/firefox/common/.mozilla/firefox/*/cert9.db; do
            [ -f "$f" ] || continue
            c=$(LC_ALL=C grep -aoiE "($AB_MITM_RX)[[:print:]]{0,40}" "$f" 2>/dev/null | head -1)
            [ -n "$c" ] && ab_alert high "$(abt 'Tarayıcı sertifika deposunda MITM sertifikası' 'MITM certificate in the browser certificate store')" "$(ab_trim "$c" 80)  ($f)"
        done
        [ -d "$h/.mitmproxy" ] && ab_alert med "$(abt 'mitmproxy daha önce kullanılmış' 'mitmproxy was used before')" "$h/.mitmproxy  ($(ab_dt "$(stat -c %Y "$h/.mitmproxy" 2>/dev/null)"))"
    done

    local paths=("$ADX_ORIG_PATH") p b
    while IFS= read -r p; do paths+=("$p"); done < <(ab_env_values PATH)
    for b in curl wget bash; do
        for p in "${paths[@]}"; do
            [ -n "$p" ] || continue
            f=$(PATH="$p" builtin type -P "$b" 2>/dev/null)
            [ -n "$f" ] || continue
            case "$(dirname "$(readlink -f "$f")")" in
                /usr/bin|/bin|/usr/sbin|/sbin|/usr/local/bin|/nix/store/*|/run/current-system/*|/snap/*|/home/linuxbrew/*) ;;
                *) ab_alert high "$(abt "Sahte $b: PATH içinde beklenmeyen konumda" "Fake $b: in an unexpected PATH location")" "$f  ($(readlink -f "$f"))"; continue ;;
            esac
            if [ "$(head -c 2 "$f" 2>/dev/null)" = "#!" ]; then
                ab_alert high "$(abt "Sahte $b: ikili dosya yerine script" "Fake $b: a script instead of a binary")" "$f"
            fi
        done
    done
    [ -n "${ADX_PRELOAD:-}" ] && [ -n "${AB_STANDALONE:-}" ] && ab_alert high "$(abt 'LD_PRELOAD ile kütüphane enjeksiyonu' 'Library injection via LD_PRELOAD')" "LD_PRELOAD=$ADX_PRELOAD"
    [ -n "${AB_STANDALONE:-}" ] && [ -s /etc/ld.so.preload ] && ab_alert high "$(abt 'LD_PRELOAD ile kütüphane enjeksiyonu' 'Library injection via LD_PRELOAD')" "/etc/ld.so.preload: $(ab_trim "$(paste -sd' ' /etc/ld.so.preload)" 120)"
    [ -n "${ADX_BASHENV:-}" ] && [ -n "${AB_STANDALONE:-}" ] && ab_alert high "$(abt 'BASH_ENV ayarlı (her script başında kod çalışır)' 'BASH_ENV is set (code runs before every script)')" "BASH_ENV=$ADX_BASHENV"
    return 0
}

ab_process() {
    ab_status "$(abt 'Süreç ve kanca (hook) kontrolleri...' 'Checking processes and hooks...')"
    local pid tp tn anc=" " line ppid comm args
    for pid in $(ab_ancestors); do
        anc+="$pid "
        tp=$(awk '/^TracerPid:/{print $2}' "/proc/$pid/status" 2>/dev/null)
        if [ -n "$tp" ] && [ "$tp" != 0 ]; then
            tn=$(cat "/proc/$tp/comm" 2>/dev/null)
            ab_alert high "$(abt 'Sürece hata ayıklayıcı/izleyici bağlı' 'A debugger/tracer is attached to the process')" "PID $pid  ($(abt 'izleyen' 'tracer'): $tp $tn)"
        fi
    done
    declare -A PP=()
    while read -r pid ppid _; do PP[$pid]=$ppid; done < <(ps -eo pid=,ppid=,comm= 2>/dev/null)
    ab_in_tree() {
        local p=$1 n=0
        while [ -n "$p" ] && [ "$p" != 0 ] && (( n < 60 )); do
            [ "$p" = "$$" ] && return 0
            p=${PP[$p]:-}; n=$((n + 1))
        done
        return 1
    }
    declare -A seen=()
    while read -r pid ppid comm args; do
        [ -n "$pid" ] || continue
        local lc=${comm,,} la=${args,,} t=""
        case "$lc" in
            mitmproxy|mitmdump|mitmweb|charles|burpsuite*|httptoolkit|fiddler*|sslsplit|bettercap|proxychains*) t="high|$(abt 'trafik yakalama/yönlendirme aracı' 'traffic interception/redirect tool')" ;;
            gdb|strace|ltrace|frida*|scanmem|gameconqueror|pince|cheatengine*) t="high|$(abt 'hata ayıklayıcı/bellek düzenleyici' 'debugger/memory editor')" ;;
            wireshark|tshark|tcpdump) t="info|$(abt 'ağ izleme aracı' 'network monitoring tool')" ;;
            java) [[ "$la" =~ burpsuite|charles|mitmproxy|httptoolkit ]] && t="high|$(abt 'trafik yakalama aracı (Java)' 'traffic interception tool (Java)')" ;;
        esac
        if [ -n "$t" ] && [ -z "${seen[$lc]:-}" ]; then
            seen[$lc]=1
            ab_alert "${t%%|*}" "$(abt "Çalışan ${t#*|}: $comm" "Running ${t#*|}: $comm")" "PID $pid  $(ab_trim "$args" 120)"
        fi
        [[ "$anc" == *" $pid "* ]] && continue
        ab_in_tree "$pid" && continue
        case "$lc" in
            bash|sh|dash|zsh|fish|ksh|python*|perl|node|ruby)
                [[ "$la" =~ altdetectorx\.sh|security-check\.sh|altdetectorx/main/linux/start\.sh ]] && continue
                if [[ "$la" == *altdetector* ]]; then ab_alert high "$(abt 'Arka planda AltDetectorX''i hedef alan script' 'Background script targeting AltDetectorX')" "PID $pid $comm: $(ab_trim "$args" 160)"
                elif [[ "$la" =~ (rm|shred|truncate)[[:space:]].*(minecraft|/logs|lunarclient|tlauncher) ]]; then ab_alert high "$(abt 'Arka planda Minecraft dosyalarını silen script' 'Background script deleting Minecraft files')" "PID $pid $comm: $(ab_trim "$args" 160)"; fi
                ;;
            inotifywait|fswatch|entr|incrond|watchexec)
                [[ "$la" =~ minecraft|altdetector|/tmp|logs|lunarclient|prismlauncher ]] && ab_alert high "$(abt 'Dosya değişikliklerini izleyen süreç (tetikleyici)' 'Process watching file changes (trigger)')" "PID $pid $comm: $(ab_trim "$args" 160)"
                ;;
            firejail)
                [[ "$la" =~ java|minecraft|launcher|lunar|prism|tlauncher ]] && ab_alert med "$(abt 'Oyun yalıtılmış ortamda (firejail) çalışıyor' 'The game is running in a sandbox (firejail)')" "PID $pid: $(ab_trim "$args" 160)"
                ;;
        esac
    done < <(ps -eo pid=,ppid=,comm=,args= 2>/dev/null)
    unset -f ab_in_tree

    local src tgt fs _r
    while read -r src tgt fs _r; do
        tgt=$(printf '%b' "$tgt")
        [[ "${tgt,,}" =~ (\.minecraft|lunarclient|prismlauncher|polymc|pollymc|multimc|tlauncher|sklauncher|\.hmcl|feather|/logs)(/|$) ]] || continue
        if [ "$fs" = tmpfs ]; then
            ab_alert high "$(abt 'Oyun klasörüne tmpfs bağlanmış (dosyalar kapanışta silinir)' 'tmpfs mounted on a game folder (files vanish on shutdown)')" "$tgt  ($fs)"
        else
            ab_alert high "$(abt 'Oyun klasörü üzerine bağlama (mount) yapılmış' 'Something is mounted over a game folder')" "$tgt  ($(abt 'kaynak' 'source'): $src, $fs)  ($(abt 'gerçek dosyalar altında gizlenmiş olabilir' 'the real files may be hidden underneath'))"
        fi
    done < /proc/mounts
    return 0
}

ab_system() {
    ab_status "$(abt 'Günlük, saat ve diskler kontrol ediliyor...' 'Checking journal, clock and disks...')"
    local c now oldest inst lines ntp
    now=$(date +%s)
    c=$(grep -hE '^[[:space:]]*Storage[[:space:]]*=[[:space:]]*(none|volatile)' /etc/systemd/journald.conf /etc/systemd/journald.conf.d/*.conf 2>/dev/null | head -1)
    [ -n "$c" ] && ab_alert med "$(abt 'Sistem günlüğü kalıcı değil' 'The system journal is not persistent')" "journald: $(ab_trim "$c" 60)  ($(abt 'yeniden başlatınca kayıtlar silinir' 'records are lost on reboot'))"
    if command -v journalctl >/dev/null 2>&1; then
        if [ -d /var/log/journal ] && [ "$IS_ROOT" -eq 1 ]; then
            local use
            use=$(journalctl --disk-usage 2>/dev/null | grep -oE '[0-9.]+[KMGT]' | head -1 | awk '{ v=$1+0; u=substr($1,length($1)); if (u=="K") v/=1024; else if (u=="G") v*=1024; else if (u=="T") v*=1048576; printf "%d", v }')
            oldest=$(timeout 15 journalctl -q --no-pager -o short-unix 2>/dev/null | head -1 | cut -d' ' -f1 | cut -d. -f1)
            inst=$(stat -c %Y /etc/machine-id 2>/dev/null)
            local rb; rb=$(ab_birth /); (( rb > 0 )) && { [ -z "$inst" ] || (( rb < inst )); } && inst=$rb
            if [[ "$oldest" =~ ^[0-9]+$ ]] && [[ "$inst" =~ ^[0-9]+$ ]] && [[ "$use" =~ ^[0-9]+$ ]] && (( use < 256 )) && (( now - inst > 14 * 86400 && now - oldest < 2 * 86400 )); then
                ab_alert high "$(abt 'Sistem günlüğü yakın zamanda temizlenmiş' 'The system journal was cleared recently')" "$(abt 'en eski kayıt' 'oldest entry'): $(ab_dt "$oldest"), $(abt 'kurulum' 'install'): $(ab_dt "$inst")"
            fi
        fi
        lines=$(timeout 15 journalctl -q --no-pager --since '14 days ago' -o short-iso 2>/dev/null | LC_ALL=C grep -aiE 'Time has been changed|clock (jumped|change)' | tail -3)
        if [ -n "$lines" ]; then
            ntp=$(timedatectl show -p NTP --value 2>/dev/null)
            local lv=info; [ "$ntp" = no ] && lv=med
            ab_alert "$lv" "$(abt 'Son 14 günde sistem saati değişmiş' 'The system clock changed in the last 14 days')" "$(ab_trim "$(printf '%s' "$lines" | cut -c1-25 | paste -sd',')" 120)  (NTP: ${ntp:-?})  ($(abt 'saat geri alınırsa dosya tarihleri yanıltıcı olur' 'if the clock is set back, file dates are misleading'))"
        fi
    fi
    if command -v lsblk >/dev/null 2>&1; then
        local name fst size mp typ
        while read -r name fst size mp typ; do
            [ "$typ" = part ] || [ "$typ" = lvm ] || continue
            [ -z "$mp" ] || [ "$mp" = '-' ] || continue
            [[ "$size" =~ ^[0-9]+$ ]] && (( size >= 8 * 1073741824 )) || continue
            case "$fst" in
                ext2|ext3|ext4|btrfs|xfs|f2fs|exfat|vfat|zfs_member|reiserfs)
                    ab_alert med "$(abt 'Bağlı olmayan bölüm (gizlenmiş olabilir)' 'Partition that is not mounted (may be hidden)')" "/dev/$name  ($fst, $(awk -v s="$size" 'BEGIN{printf "%.1f", s/1073741824}') GB)  ($(abt 'içinde Minecraft dosyaları olabilir, taranmadı' 'may contain Minecraft files, not scanned'))" ;;
                crypto_LUKS)
                    if [ -z "$(ls -A "/sys/class/block/$name/holders" 2>/dev/null)" ]; then
                        ab_alert med "$(abt 'Açılmamış şifreli bölüm' 'Encrypted partition that is not unlocked')" "/dev/$name  (LUKS, $(awk -v s="$size" 'BEGIN{printf "%.1f", s/1073741824}') GB)  ($(abt 'içeriği okunamaz' 'its contents cannot be read'))"
                    fi ;;
            esac
        done < <(lsblk -rnbo NAME,FSTYPE,SIZE,MOUNTPOINT,TYPE 2>/dev/null | awk '{ if (NF == 4) print $1, $2, $3, "-", $4; else if (NF == 5) print; }')
    fi
    return 0
}

ab_run_all() {
    AB_COUNT=0
    local step
    for step in ab_prior_use ab_history ab_browsers ab_network ab_process ab_system; do
        "$step" 2>/dev/null
    done
    return 0
}
# endregion ADX-SECURITY

write_report() {
    local end; end=$(date +%s)
    OUT_W=""; OUT_W=$(out_width)
    out ""
    out "# AltDetectorX (Linux)" "$K_CY"
    out "  $(tf r_started "$(date -d "@$START_S" '+%Y-%m-%d %H:%M:%S')")" "$K_DG"
    out "  $(tf r_finished "$(date -d "@$end" '+%Y-%m-%d %H:%M:%S')")" "$K_DG"
    out "  $(tf r_scan "$(tf "m_$MODE")")" "$K_DG"
    out "  $(tf r_root "$([ "$IS_ROOT" -eq 1 ] && echo "${T[v_yes]^}" || echo "${T[v_no]^}")")" "$K_DG"
    local uname; uname=$TARGET_USER; [ "$HIDE" -eq 1 ] && uname='***'
    out "  $(tf r_user "$uname")" "$K_DG"
    out "  $(tf r_sys "$SI_OS")" "$K_DG"
    out ""
    out "${T[acc_h]}" "$K_CY"
    if [ ${#ACC_NAME[@]} -eq 0 ]; then
        out "  ${T[acc_none]}" "$K_YE"; out ""
    else
        out "  $(tf acc_n "${#ACC_NAME[@]}")" "$K_WH"; out ""
        local keys=() key
        mapfile -t keys < <(for key in "${!ACC_NAME[@]}"; do printf '%s\t%s\n' "${ACC_LAST[$key]}" "$key"; done | sort -t$'\t' -k1,1nr | cut -f2)
        for key in "${keys[@]}"; do
            outseg "  ${ACC_NAME[$key]}" "$K_MA" "   $(tf last "$(fmt_date "${ACC_LAST[$key]}")")" "$K_DG"
            local groups=() g
            mapfile -t groups < <(printf '%s' "${ACC_E[$key]}" | awk -F$'\x1f' -v S=$'\x1f' 'NF>=5 {k=$1 S $2; if (!(k in mx) || $5+0 > mx[k]+0) mx[k]=$5} END {for (k in mx) print mx[k] "\t" k}' | sort -t$'\t' -k1,1nr | cut -f2-)
            local gi=0
            for g in "${groups[@]}"; do
                gi=$((gi + 1))
                local launcher=${g%%$'\x1f'*} detail=${g#*$'\x1f'} isLast=0 branch cont
                (( gi == ${#groups[@]} )) && isLast=1
                if (( isLast )); then branch="└─ "; cont="   "; else branch="├─ "; cont="│  "; fi
                local pre="    $cont  " entries=() e srcs=() mn=99999999999 mx=0 paths=() red=0 yellow=0
                mapfile -t entries < <(printf '%s' "${ACC_E[$key]}" | awk -F$'\x1f' -v L="$launcher" -v D="$detail" '$1==L && $2==D')
                declare -A scount=() spaths=()
                for e in "${entries[@]}"; do
                    local l d s p t; IFS=$'\x1f' read -r l d s p t <<< "$e"
                    local ss; ss=$(short_source "$s")
                    [ -z "${spaths[$ss$'\x1f'$p]:-}" ] && { spaths[$ss$'\x1f'$p]=1; scount[$ss]=$(( ${scount[$ss]:-0} + 1 )); }
                    case "$s" in ias|iasrec:*|meteor|lb) red=1 ;; esac
                    [[ "$p" == */.local/share/Trash/* || "$p" == */.Trash* ]] && yellow=1
                    is_mapped "$p" && yellow=1
                    (( t > 0 && t < mn )) && mn=$t; (( t > mx )) && mx=$t
                    [ -n "$p" ] && paths+=("$t"$'\t'"$p")
                done
                local parts=() ss
                for ss in "${!scount[@]}"; do
                    if [ "$ss" = "log" ]; then parts+=("$(tf src_logs "${scount[$ss]}")")
                    elif (( scount[$ss] > 1 )); then parts+=("$(tf src_x "$ss" "${scount[$ss]}")")
                    else parts+=("$ss"); fi
                done
                unset scount spaths
                local color=$K_GR
                if (( red )); then color=$K_RE; elif [ "$launcher" = "${T[unknown_loc]}" ] || (( yellow )); then color=$K_YE; fi
                outseg "    $branch" "$K_DG" "$launcher" "$color"
                [ -n "$detail" ] && out "$pre$detail" "$K_GY" "$pre"
                out "$pre$(printf '%s\n' "${parts[@]}" | sort | paste -sd, - | sed 's/,/, /g')" "$K_DG" "$pre"
                (( mx == 0 )) && mn=0
                local range; range=$(fmt_date "$mx"); [ "$(fmt_date "$mn")" != "$range" ] && (( mn > 0 )) && range="$(fmt_date "$mn") - $range"
                out "$pre$range" "$K_DG"
                if [ "$PATHS" -eq 1 ]; then
                    local plist=() pp k2=0
                    mapfile -t plist < <(printf '%s\n' "${paths[@]}" | sort -t$'\t' -k1,1nr | cut -f2- | awk '!seen[$0]++')
                    for pp in "${plist[@]}"; do
                        k2=$((k2 + 1)); (( k2 > 5 )) && break
                        resolve_orig "$pp"; out "$pre$RO_PATH" "$K_DG" "$pre  "
                    done
                    (( ${#plist[@]} > 5 )) && out "$pre$(tf more $(( ${#plist[@]} - 5 )))" "$K_DG"
                fi
            done
            out ""
        done
    fi
    out "${T[warn_h]}" "$K_CY"
    if [ ${#ALERTS[@]} -eq 0 ]; then
        out "  ${T[nowarn]}" "$K_GR"
    else
        local a lvl title detail rank sorted=()
        mapfile -t sorted < <(for a in "${ALERTS[@]}"; do
            lvl=${a%%$'\x1f'*}; case "$lvl" in high) rank=0 ;; med) rank=1 ;; *) rank=2 ;; esac
            printf '%s\x1e%s\n' "$rank" "$a"
        done | sort -t$'\x1e' -k1,1n -k2,2 | cut -d$'\x1e' -f2-)
        for a in "${sorted[@]}"; do
            IFS=$'\x1f' read -r lvl title detail <<< "$a"
            local col lt
            case "$lvl" in high) col=$K_RE; lt=${T[lv_high]} ;; med) col=$K_YE; lt=${T[lv_med]} ;; *) col=$K_DG; lt=${T[lv_info]} ;; esac
            out "  [$lt]" "$col"
            out "    $title" "$K_WH" "    "
            if [ -n "$detail" ]; then
                local rest=$detail part
                while [[ "$rest" == *"  ("* ]]; do
                    part=${rest%%"  ("*}; out "    $part" "$K_DG" "      "
                    rest="(${rest#*"  ("}"
                done
                out "    $rest" "$K_DG" "      "
            fi
            out ""
        done
    fi
    local denied=0; [ -f "$TMPD/find.err" ] && denied=$(grep -c . "$TMPD/find.err")
    out ""
    out "${T[sum_h]}" "$K_CY"
    out "  $(tf s_dirs "$(dir_count)")" "$K_DG"
    out "  $(tf s_logs "$LOG_COUNT")" "$K_DG"
    out "  $(tf s_acc "$ACCFILE_COUNT")" "$K_DG"
    out "  $(tf s_denied "$denied")" "$K_DG"
    out "  $(abt "Güvenlik       : $AB_COUNT uyarı" "Security        : $AB_COUNT warnings")" "$K_DG"
    out "  $(tf s_dur "$(( end - START_S ))")" "$K_DG"
    out ""
    out "$(sig_padded "$(out_width)")" "$K_DG" ""
    out ""
}

desktop_dir() {
    local h=$TARGET_HOME d=""
    if [ -f "$h/.config/user-dirs.dirs" ]; then
        d=$(grep -m1 '^XDG_DESKTOP_DIR=' "$h/.config/user-dirs.dirs" | cut -d= -f2- | tr -d '"')
        d=${d//\$HOME/$h}
    fi
    [ -n "$d" ] && [ -d "$d" ] && { echo "$d"; return; }
    for d in "$h/Desktop" "$h/Masaüstü"; do [ -d "$d" ] && { echo "$d"; return; }; done
    echo "$h"
}

ZQ4=(63 32 108 107 106)
ZQB='bWFkZSBieSB+ZXh0ZXo2MTA='
ZQD=(109 97 100 101 32 98 121 32 126 101 120 116 101 122 54 49 48)
ZQH='6d3e9e83339678bd4ea883c06f55ecd9516b68c5f4bac996e008503dd78ef159'
ZQR=(48 49 54 122 101 116 120 101 126 32 121 98 32 101 100 97 109)

initialize_runtime

LANG_CODE=$ARG_LANG
if [ -z "$LANG_CODE" ]; then
    if [ "$IS_TTY" -eq 1 ] && [ "$PARAM_GIVEN" -eq 0 ]; then select_language; LANG_CODE=$SEL_LANG; else LANG_CODE=TR; fi
fi
set_lang "$LANG_CODE"
[ -t 1 ] && printf '%s\e[2J\e[H' "$RS"

if [ "$IS_ROOT" -eq 0 ] && [ "$NOELEVATE" -eq 0 ] && [ "$IS_TTY" -eq 1 ] && [ -n "$SELF" ] && command -v sudo >/dev/null 2>&1; then
    printf '\n  %s%s%s\n\n' "$K_CY" "${T[el_ask]}" "$RS"
    if sudo -v 2>/dev/null; then
        cleanup; trap - EXIT
        exec sudo --preserve-env=TERM,COLORTERM bash "$SELF" "${FWD[@]}" --lang "$LANG_CODE" --no-elevate
    fi
    printf '  %s%s%s\n' "$K_YE" "${T[el_no]}" "$RS"
    sleep 2
fi

if [ -t 1 ]; then printf '%s\e[2J\e[H\n  %s%s%s\n' "$RS" "$K_CY" "${T[reading]}" "$RS"; fi
home_list
detect_windows_mounts
get_sysinfo
get_settings

MENU_SHOWN=0
if [ "$IS_TTY" -eq 1 ] && [ "$NOMENU" -eq 0 ] && [ "$PARAM_GIVEN" -eq 0 ]; then
    MENU_SHOWN=1
    build_panel
    show_menu
    if [ -z "$MENU_RESULT" ]; then printf '%s\e[2J\e[H\e[?25h  %s%s%s\n' "$RS" "$K_DG" "${T[closed]}" "$RS"; exit 0; fi
    MODE=$MENU_RESULT; PATHS=${OPTS[paths]}; HIDE=${OPTS[hide]}
    [ "${OPTS[win]}" = "1" ] && NOWIN=0 || NOWIN=1
    if [ "${OPTS[export]}" = "1" ] && [ -z "$EXPORT" ]; then EXPORT="$(desktop_dir)/AltDetectorX_$(date +%Y%m%d_%H%M).txt"; fi
elif [ ! -t 1 ]; then
    printf '\n  %s\n' "$(tf starting "$(tf "m_$MODE")")"
fi
[ "$HIDE" -eq 1 ] && init_mask

renice -n 10 -p $$ >/dev/null 2>&1
command -v ionice >/dev/null 2>&1 && ionice -c 3 -p $$ >/dev/null 2>&1

START_S=$(date +%s)
start_ui
TRASH_WALK=(); LINK_WALK=(); EXTRA_PRUNE=()

set_phase 1 "${T[ph1]}"
check_environment

set_phase 2 "${T[ph2]}"
scan_trash
scan_snapshots
scan_history
check_wipe_tools
for d in "${TRASH_WALK[@]}"; do walk "$d" -1 "" ""; done
for d in "${SNAP_HOMES[@]}"; do
    for r in "${REL_ROOTS[@]}"; do walk "$d/$r" -1 "" ""; done
done
[ -f "$TMPD/files.trash" ] && cat "$TMPD/files.trash" >> "$TMPD/files.all"
classify_all

set_phase 3 "${T[ph3]}"
PLAN=()
for h in "${HOMES[@]}"; do for r in "${REL_ROOTS[@]}"; do [ -d "$h/$r" ] && PLAN+=("$h/$r"$'\x1f'"-1"); done; done
case "$MODE" in
    quick)
        for h in "${HOMES[@]}"; do for r in Desktop Downloads Documents Games .local/share .config .var/app; do [ -d "$h/$r" ] && PLAN+=("$h/$r"$'\x1f'"4"); done; done
        for r in /tmp /opt; do [ -d "$r" ] && PLAN+=("$r"$'\x1f'"3"); done
        ;;
    normal)
        PLAN=()
        for h in "${HOMES[@]}"; do PLAN+=("$h"$'\x1f'"-1"); done
        for r in /opt /srv /tmp /var/tmp /usr/local /usr/games /media /mnt /run/media; do [ -d "$r" ] && PLAN+=("$r"$'\x1f'"6"); done
        ;;
    deep)
        PLAN=("/"$'\x1f'"-1")
        ;;
esac
pi=0
for e in "${PLAN[@]}"; do pi=$((pi + 1)); walk "${e%%$'\x1f'*}" "${e#*$'\x1f'}" "$pi" "${#PLAN[@]}"; done
process_links
for d in "${LINK_WALK[@]}"; do walk "$d" -1 "" ""; done
process_links
classify_all

set_phase 4 "${T[ph4]}"
check_other_systems
process_links
classify_all

set_phase 5 "${T[ph5]}"
RECENT_FILE=""
parse_logs

set_phase 6 "${T[ph6]}"
parse_account_files

set_phase 7 "${T[ph7]}"
check_ias_and_alts
check_log_integrity
check_processes
check_vm_disks
check_snapshot_deleted

set_phase 8 "$(abt 'Güvenlik kontrolleri' 'Security checks')"
ab_run_all
UI_STATUS=${T[done]}; UI_PCT=100; draw_frame force

stop_ui
write_report
REPORT_TEXT=$(printf '%s\n' "${REPORT[@]}")
[[ "$REPORT_TEXT" == *"$(get_sig)"* ]] || runtime_exit

if [ -n "$EXPORT" ]; then
    if printf '%s\n' "${REPORT[@]}" > "$EXPORT" 2>/dev/null; then
        [ "$IS_ROOT" -eq 1 ] && [ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER": "$EXPORT" 2>/dev/null
        local_e=$EXPORT; mask_v local_e "$local_e"
        printf '%s  %s%s%s\n' "$RS" "$K_GR" "$(tf saved "$local_e")" "$RS"
    else
        printf '%s  %s%s%s\n' "$RS" "$K_RE" "$(tf savefail "$EXPORT")" "$RS"
    fi
fi
if [ "$MENU_SHOWN" -eq 1 ]; then
    printf '%s  %s%s%s\n\n' "$RS" "$K_DG" "${T[press]}" "$RS"
    read -rsn1 _ 2>/dev/null
fi
