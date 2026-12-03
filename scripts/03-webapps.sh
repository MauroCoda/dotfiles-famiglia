#!/usr/bin/env bash
# App web con icona propria nel dock: WhatsApp Web, Facebook, Instagram,
# YouTube, OneDrive e Foto di OneDrive. Si aprono in una finestra di Chrome senza barre del
# browser (chrome --app), con il profilo normale di Chrome: un accesso fatto
# nel browser vale anche nell'app, e i link esterni si aprono in Chrome.
# Nessun permesso di root: file in ~/.local/share.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

WEBAPPS="${WEBAPPS:-whatsapp facebook instagram youtube onedrive onedrive-foto}"
APPS_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/hicolor/scalable/apps"

# id|Nome|URL|Commento|Categorie
CATALOG='whatsapp|WhatsApp|https://web.whatsapp.com/|Messaggi e chiamate con WhatsApp|Network;InstantMessaging;Chat;
facebook|Facebook|https://www.facebook.com/|Facebook in una finestra propria|Network;
instagram|Instagram|https://www.instagram.com/|Foto e video di Instagram|Network;
youtube|YouTube|https://www.youtube.com/|Video di YouTube|AudioVideo;Video;
onedrive|OneDrive|https://onedrive.live.com/|I tuoi file su Microsoft OneDrive|Network;FileTransfer;
onedrive-foto|Foto OneDrive|https://photos.onedrive.com/|Le tue foto su Microsoft OneDrive|Graphics;Photography;Network;'

# Chrome su Wayland dà alla finestra di un'app --app l'id "chrome-<host>_<percorso con / -> _>-<profilo>"
# (verificato: https://web.whatsapp.com/ -> chrome-web.whatsapp.com__-Default);
# serve come StartupWMClass, altrimenti il dock mostra l'icona di Chrome e non quella dell'app.
wm_class_for() {
  python3 -I -c '
import sys, urllib.parse
u = urllib.parse.urlsplit(sys.argv[1])
print("chrome-" + u.netloc + "_" + (u.path or "/").replace("/", "_") + "-Default")' "$1"
}

install_webapps() {
  if ! command -v google-chrome >/dev/null; then
    warn "App web: serve Google Chrome (./setup.sh 02)"
    record SKIP "App web" "Chrome non installato"
    return 0
  fi
  mkdir -p "$APPS_DIR" "$ICON_DIR"
  local line id name url comment cats d tmp changed=0 done_list=()
  while IFS='|' read -r id name url comment cats; do
    [[ -n "$id" ]] || continue
    d="$APPS_DIR/famiglia-$id.desktop"
    if [[ " $(echo $WEBAPPS) " != *" $id "* ]]; then
      if [[ -f "$d" ]]; then rm -f "$d" "$ICON_DIR/famiglia-$id.svg"; ok "$name tolta (non in WEBAPPS)"; changed=1; fi
      continue
    fi
    install_user_file "$DOTFILES_DIR/assets/webapps/$id.svg" "$ICON_DIR/famiglia-$id.svg" 0644 "icona $name"
    tmp="$(mktemp)"
    cat > "$tmp" <<D
[Desktop Entry]
Type=Application
Name=$name
Comment=$comment
Exec=google-chrome --no-first-run --no-default-browser-check --app=$url
Icon=famiglia-$id
Terminal=false
Categories=$cats
StartupNotify=true
StartupWMClass=$(wm_class_for "$url")
X-Famiglia-WebApp=$id
D
    if [[ -f "$d" ]] && cmp -s "$tmp" "$d"; then
      skip "$name già pronta"
      rm -f "$tmp"
    else
      install -m 0644 "$tmp" "$d"; rm -f "$tmp"
      ok "$name: $d"
      changed=1
    fi
    done_list+=("$name")
  done <<<"$CATALOG"
  if (( changed )); then
    update-desktop-database "$APPS_DIR" 2>/dev/null || true
    gtk-update-icon-cache -qf "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
  fi
  record OK "App web" "${done_list[*]:-nessuna} (Chrome --app, profilo di Chrome; primo avvio: accesso/QR)"
}

step "App web" install_webapps
exit $(( ${STEP_FAILURES:-0} > 0 ))
