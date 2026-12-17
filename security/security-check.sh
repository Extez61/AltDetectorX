#!/usr/bin/env bash
# AltDetectorX Security Check (standalone, Linux)
# Yalnızca okur; hiçbir dosyayı ya da ayarı değiştirmez ve ağa bağlanmaz.
# Read-only: changes no file or setting and makes no network connection.
if [ -z "${BASH_VERSION:-}" ] || [ "${BASH_VERSINFO[0]:-0}" -lt 4 ]; then
    echo "AltDetectorX Security Check: bash 4+ required / bash 4+ gerekir" >&2
    exit 1
fi

ADX_ORIG_PATH="$PATH"
ADX_BASHENV="${BASH_ENV:-}"
ADX_PRELOAD="${LD_PRELOAD:-}"
unset LD_PRELOAD BASH_ENV ENV CDPATH GREP_OPTIONS GREP_COLOR GREP_COLORS
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
unalias -a 2>/dev/null
while IFS= read -r _f; do builtin unset -f "$_f"; done < <(builtin compgen -A function)

LANG_CODE=""; MODE=normal; EXPORT=""; NOELEVATE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --lang) LANG_CODE="${2^^}"; shift ;;
        --mode) MODE="${2,,}"; shift ;;
        --export) EXPORT="$2"; shift ;;
        --no-elevate) NOELEVATE=1 ;;
        -h|--help) printf 'Usage: security-check.sh [--lang EN|TR] [--mode quick|normal|deep] [--export FILE] [--no-elevate]\n'; exit 0 ;;
    esac
    shift
done
case "$MODE" in quick|normal|deep) ;; *) MODE=normal ;; esac
case "$LANG_CODE" in EN|TR) ;; *) case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in tr*) LANG_CODE=TR ;; *) LANG_CODE=EN ;; esac ;; esac

SELF=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then SELF=$(realpath -e "${BASH_SOURCE[0]}" 2>/dev/null); fi
IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1
if [ "$IS_ROOT" -eq 0 ] && [ "$NOELEVATE" -eq 0 ] && [ -t 0 ] && [ -t 1 ] && [ -n "$SELF" ] && command -v sudo >/dev/null 2>&1; then
    if [ "$LANG_CODE" = EN ]; then printf '\n  The security check is asking for root (needed for the journal and other users)...\n\n'; else printf '\n  Güvenlik kontrolü root izni istiyor (günlük ve diğer kullanıcılar için gerekli)...\n\n'; fi
    if sudo -v 2>/dev/null; then
        fwd=(--lang "$LANG_CODE" --mode "$MODE" --no-elevate); [ -n "$EXPORT" ] && fwd+=(--export "$EXPORT")
        exec sudo --preserve-env=TERM,COLORTERM bash "$SELF" "${fwd[@]}"
    fi
fi

START_S=$(date +%s)
HOMES=()
if [ "$IS_ROOT" -eq 1 ]; then
    while IFS=: read -r _n _ _uid _ _ _d _; do
        [[ "$_uid" =~ ^[0-9]+$ ]] && (( _uid >= 1000 && _uid < 60000 )) && [ -d "$_d" ] && HOMES+=("$_d")
    done < /etc/passwd
    [ -d /root ] && HOMES+=(/root)
else
    HOMES+=("$HOME")
fi
declare -A ALERT_SEEN
ALERTS=()
add_alert() {
    local key="$1|$2|${3-}"
    [ -n "${ALERT_SEEN[$key]:-}" ] && return
    ALERT_SEEN[$key]=1
    ALERTS+=("$1"$'\x1f'"$2"$'\x1f'"${3-}")
}
set_status() { [ -t 1 ] && printf '  \e[90m%s\e[0m\n' "$1"; return 0; }
AB_STANDALONE=1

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

if [ -t 1 ]; then C_CY=$'\e[96m'; C_RE=$'\e[91m'; C_YE=$'\e[93m'; C_DG=$'\e[90m'; C_WH=$'\e[97m'; C_GR=$'\e[92m'; C_0=$'\e[0m'; else C_CY=''; C_RE=''; C_YE=''; C_DG=''; C_WH=''; C_GR=''; C_0=''; fi
printf '\n  %sAltDetectorX Security Check%s\n' "$C_CY" "$C_0"
ab_run_all

REPORT=()
rep() { REPORT+=("$2"); printf '%s%s%s\n' "$1" "$2" "$C_0"; }
rep "$C_CY" "# AltDetectorX Security Check"
rep "$C_DG" "  $(abt 'Tarih    ' 'Date     '): $(date '+%Y-%m-%d %H:%M:%S')"
rep "$C_DG" "  Root     : $([ "$IS_ROOT" -eq 1 ] && abt 'evet' 'yes' || abt 'hayır' 'no')"
rep "" ""
rep "$C_CY" "$(abt '# UYARILAR' '# WARNINGS')"
hi=0; md=0
for lv in high med info; do
    for a in "${ALERTS[@]}"; do
        IFS=$'\x1f' read -r l t d <<< "$a"
        [ "$l" = "$lv" ] || continue
        case "$l" in high) col=$C_RE; nm=$(abt 'YÜKSEK' 'HIGH'); hi=$((hi + 1)) ;; med) col=$C_YE; nm=$(abt 'ORTA' 'MEDIUM'); md=$((md + 1)) ;; *) col=$C_DG; nm=$(abt 'BİLGİ' 'INFO') ;; esac
        rep "$col" "  [$nm]"
        rep "$C_WH" "    $t"
        if [ -n "$d" ]; then
            while IFS= read -r part; do [ -n "$part" ] && rep "$C_DG" "    $part"; done < <(printf '%s\n' "$d" | sed -E 's/[[:space:]]{2,}\(/\n(/g')
        fi
        rep "" ""
    done
done
[ ${#ALERTS[@]} -eq 0 ] && rep "$C_GR" "  $(abt 'Şüpheli bir bulgu yok.' 'Nothing suspicious was found.')"
rep "$C_CY" "$(abt '# ÖZET' '# SUMMARY')"
rep "$C_DG" "  $(abt 'Yüksek' 'High'): $hi   $(abt 'Orta' 'Medium'): $md   $(abt 'Toplam' 'Total'): ${#ALERTS[@]}   $(abt 'Süre' 'Time'): $(( $(date +%s) - START_S )) s"
rep "" ""
rep "$C_DG" "$(printf '%s' 'bWFkZSBieSB+ZXh0ZXo2MTA=' | base64 -d)"
if [ -n "$EXPORT" ]; then
    if printf '%s\n' "${REPORT[@]}" > "$EXPORT" 2>/dev/null; then
        [ "$IS_ROOT" -eq 1 ] && [ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER": "$EXPORT" 2>/dev/null
        printf '%s%s: %s%s\n' "$C_GR" "$(abt 'Rapor kaydedildi' 'Report saved')" "$EXPORT" "$C_0"
    else
        printf '%s%s: %s%s\n' "$C_RE" "$(abt 'Rapor kaydedilemedi' 'Report could not be saved')" "$EXPORT" "$C_0"
    fi
fi
