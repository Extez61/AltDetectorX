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
    fetch() { curl -fsSL --connect-timeout 10 --max-time 60 --retry 3 -o "$2" "$1"; }
    latest() { curl -fsS --max-time 15 -H 'Accept: application/vnd.github.sha' "$1"; }
elif command -v wget >/dev/null 2>&1; then
    fetch() { wget -q --timeout=60 --tries=3 -O "$2" "$1"; }
    latest() { wget -qO- --timeout=15 --header='Accept: application/vnd.github.sha' "$1"; }
else
    fail 'curl or wget is required (e.g. sudo apt install curl) / curl ya da wget gerekli (ornek: sudo apt install curl)'
fi

printf '  \033[96mAltDetectorX: downloading / indiriliyor...\033[0m\n'
sha=$(latest "https://api.github.com/repos/$repo/commits/main" 2>/dev/null)
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || sha='main'

mkdir -p "$dir" || fail "$dir could not be created / olusturulamadi."
f="$dir/altdetectorx.sh"
rm -f "$f"
fetch "https://raw.githubusercontent.com/$repo/$sha/linux/altdetectorx.sh" "$f" 2>/dev/null
[ -s "$f" ] || fail 'altdetectorx.sh could not be downloaded / indirilemedi.'
chmod +x "$f" 2>/dev/null

exec bash "$f" "$@"
