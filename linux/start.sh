#!/usr/bin/env bash
repo='Extez61/AltDetectorX'
dir="${TMPDIR:-/tmp}/AltDetectorX"

fail() {
    printf '\n  \033[91mAltDetectorX: %s\033[0m\n' "$1"
    printf '  Run the command again. If the problem persists, check your internet connection.\n'
    printf '  Komutu tekrar calistirin. Sorun devam ederse internet baglantinizi kontrol edin.\n\n'
    exit 1
}

if command -v curl >/dev/null 2>&1; then
    fetch() { curl -q -fsSL --connect-timeout 10 --max-time 60 --retry 3 -o "$2" "$1"; }
    latest() { curl -q -fsS --max-time 15 -H 'Accept: application/vnd.github.sha' "$1"; }
    get() { curl -q -fsS --max-time 20 "$1"; }
elif command -v wget >/dev/null 2>&1; then
    fetch() { WGETRC=/dev/null wget -q --timeout=60 --tries=3 -O "$2" "$1"; }
    latest() { WGETRC=/dev/null wget -qO- --timeout=15 --header='Accept: application/vnd.github.sha' "$1"; }
    get() { WGETRC=/dev/null wget -qO- --timeout=20 "$1"; }
else
    fail 'curl or wget is required (e.g. sudo apt install curl) / curl ya da wget gerekli (ornek: sudo apt install curl)'
fi

blob_sha() { { printf 'blob %d\0' "$(wc -c < "$1")"; cat "$1"; } | sha1sum | cut -d' ' -f1; }

printf '  \033[96mAltDetectorX: downloading / indiriliyor...\033[0m\n'
sha=$(latest "https://api.github.com/repos/$repo/commits/main" 2>/dev/null)
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || sha='main'

want=""
if [ "$sha" != main ]; then
    want=$(get "https://api.github.com/repos/$repo/git/trees/$sha?recursive=1" 2>/dev/null | tr -d ' \n' | grep -o '"path":"linux/altdetectorx.sh","mode":"[0-9]*","type":"blob","sha":"[0-9a-f]\{40\}"' | grep -o '[0-9a-f]\{40\}' | head -1)
fi

mkdir -p "$dir" || fail "$dir could not be created / olusturulamadi."
f="$dir/altdetectorx.sh"
rm -f "$f"
fetch "https://raw.githubusercontent.com/$repo/$sha/linux/altdetectorx.sh" "$f" 2>/dev/null
[ -s "$f" ] || fail 'altdetectorx.sh could not be downloaded / indirilemedi.'
if [ -n "$want" ]; then
    if [ "$(blob_sha "$f")" != "$want" ]; then
        rm -f "$f"
        fail 'altdetectorx.sh failed the integrity check: the download was altered (proxy, hosts or curlrc) / butunluk dogrulamasi basarisiz: indirme degistirilmis (proxy, hosts ya da curlrc).'
    fi
else
    printf '  \033[93mAltDetectorX: integrity could not be verified (GitHub API unreachable) / butunluk dogrulanamadi (GitHub API erisilemedi).\033[0m\n'
    sleep 2
fi
chmod +x "$f" 2>/dev/null

exec bash "$f" "$@"
