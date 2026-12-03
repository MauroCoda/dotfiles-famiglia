#!/usr/bin/env bash
# App: Google Chrome, Firefox, OnlyOffice (documenti e fogli di calcolo con
# un'interfaccia simile a Microsoft Office), Flatpak con Flathub; browser e
# app per i documenti predefiniti; giochi (GAMES=yes) nella cartella "Giochi".
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

DEFAULT_BROWSER="${DEFAULT_BROWSER:-chrome}"
GAMES="${GAMES:-yes}"
ONLYOFFICE_DESKTOP=onlyoffice-desktopeditors_onlyoffice-desktopeditors.desktop

# Cartella leggibile da _apt: evita il warning "unsandboxed download" quando
# apt installa un .deb locale che sta in una home con permessi 750.
DEB_DIR="$(mktemp -d)"; chmod 755 "$DEB_DIR"
trap 'rm -rf "$DEB_DIR"' EXIT

# Google Chrome — .deb ufficiale da dl.google.com. Il postinst registra da solo
# il repo apt di Google (/etc/apt/sources.list.d/google-chrome.*) con la sua
# chiave: gli aggiornamenti arrivano poi con apt e quindi anche con gli
# aggiornamenti automatici (06-updates.sh). Chrome non esiste ufficialmente come snap/flatpak.
install_chrome() {
  if pkg_installed google-chrome-stable; then
    skip "Google Chrome già installato ($(dpkg-query -W -f='${Version}' google-chrome-stable))"
  else
    log "Scarico Google Chrome"
    download https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb "$DEB_DIR/chrome.deb"
    chmod 644 "$DEB_DIR/chrome.deb"
    apt_update
    sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y -qq "$DEB_DIR/chrome.deb"
    ok "Google Chrome installato"
  fi
  record OK "Google Chrome" ".deb ufficiale + repo apt Google ($(dpkg-query -W -f='${Version}' google-chrome-stable))"
}

# Aspetto di Chrome per ogni profilo nuovo (nuovi utenti, o primo avvio): tema
# "Classico" invece di GTK (extensions.theme.system_theme 0; 1 = GTK, 2 = Qt) e
# modalità colore che segue il sistema (browser.theme.color_scheme2 0; 1 = chiara,
# 2 = scura), così Chrome diventa scuro con lo stile Scuro/OLED. Chrome legge
# initial_preferences accanto al suo eseguibile solo quando crea un profilo: chi
# ha già usato Chrome tiene le sue scelte. Nessuna policy esiste per il tema, e
# una policy lo bloccherebbe; il file non è del pacchetto, gli aggiornamenti non
# lo toccano.
configure_chrome_defaults() {
  local dir
  dir="$(dirname "$(readlink -f "$(command -v google-chrome-stable || command -v google-chrome)")")"
  [[ -x "$dir/chrome" ]] || { record SKIP "Chrome: aspetto" "Chrome non trovato"; return 0; }
  if install_file_if_changed "$dir/initial_preferences" 0644 <<'J'
{
  "extensions": {"theme": {"system_theme": 0}},
  "browser": {"theme": {"color_scheme2": 0}}
}
J
  then ok "Chrome: tema Classico e colori del sistema per i profili nuovi"
  else skip "Chrome: preferenze iniziali già a posto"; fi
  record OK "Chrome: aspetto" "profili nuovi: tema Classico, modalità colore del sistema ($dir/initial_preferences)"
}

# Firefox — lo snap di Mozilla che Ubuntu installa già; qui solo garantito.
# Le traduzioni sono incluse nello snap e seguono la lingua del sistema.
install_firefox() {
  snap_install firefox
  record OK "Firefox" "snap ufficiale Mozilla ($(snap list firefox | awk 'NR==2{print $2}'))"
}

# OnlyOffice — snap ufficiale (publisher verificato Ascensio System SIA, lo
# sviluppatore): interfaccia a schede simile a Microsoft Office, apre e salva
# docx/xlsx/pptx. Si aggiorna da solo con gli snap.
install_onlyoffice() {
  snap_install onlyoffice-desktopeditors
  record OK "OnlyOffice" "snap ufficiale Ascensio ($(snap list onlyoffice-desktopeditors | awk 'NR==2{print $2}'))"
}

# OnlyOffice predefinito per documenti, fogli di calcolo e presentazioni (doppio clic in File).
OFFICE_MIMES=(
  application/vnd.openxmlformats-officedocument.wordprocessingml.document
  application/msword application/vnd.oasis.opendocument.text application/rtf text/rtf
  application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
  application/vnd.ms-excel application/vnd.oasis.opendocument.spreadsheet text/csv
  application/vnd.openxmlformats-officedocument.presentationml.presentation
  application/vnd.ms-powerpoint application/vnd.oasis.opendocument.presentation
)
configure_office_defaults() {
  if [[ ! -f "/var/lib/snapd/desktop/applications/$ONLYOFFICE_DESKTOP" ]]; then
    record SKIP "OnlyOffice predefinito" "OnlyOffice non installato"; return 0
  fi
  local m changed=0
  for m in "${OFFICE_MIMES[@]}"; do
    if [[ "$(xdg-mime query default "$m" 2>/dev/null)" != "$ONLYOFFICE_DESKTOP" ]]; then
      xdg-mime default "$ONLYOFFICE_DESKTOP" "$m"; changed=1
    fi
  done
  (( changed )) && ok "OnlyOffice predefinito per i documenti" || skip "OnlyOffice già predefinito per i documenti"
  record OK "OnlyOffice predefinito" "Word, Excel, PowerPoint, OpenDocument, CSV, RTF"
}

# Flatpak con Flathub: nessuna app installata da qui, ma pronto (e aggiornato in
# automatico da 06-updates.sh) se un giorno serve un'app che c'è solo lì.
install_flatpak() {
  apt_install flatpak
  if flatpak remotes --system --columns=name 2>/dev/null | grep -qx flathub; then
    skip "Flathub già configurato"
  else
    sudo flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    ok "Flathub aggiunto (sistema)"
  fi
  record OK "Flatpak" "apt flatpak + remote Flathub (sistema)"
}

# ---------- giochi ----------
# Da apt (archivio Ubuntu): AisleRiot (solitari, FreeCell), GNOME Mines (prato
# fiorito), GNOME Mahjongg, GNOME Sudoku, GNOME Chess (avversario: hoichess, sua
# dipendenza), GNOME Nibbles (snake), SuperTux (platform 2D). Tutti con la
# traduzione italiana nel pacchetto: seguono la lingua della sessione.
GAMES_APT=(aisleriot gnome-mines gnome-mahjongg gnome-sudoku gnome-chess gnome-nibbles supertux)
# Space Cadet Pinball da Flathub (ID ufficiale, minuscolo). Il pacchetto è il
# motore (MIT); i dati del gioco originale (Pinball.zip da archive.org, con
# checksum) li scarica e scompatta flatpak da solo all'installazione ("extra data"):
# non serve nessun file a mano. Menu solo in inglese (il gioco non ha traduzioni).
PINBALL_ID=com.github.k4zmu2a.spacecadetpinball
# cartella "Giochi" della griglia app: questi più tutto ciò che ha la categoria Game
GAMES_FOLDER=Giochi
GAMES_DESKTOP=(sol.desktop org.gnome.Mines.desktop org.gnome.Mahjongg.desktop org.gnome.Sudoku.desktop
  org.gnome.Chess.desktop org.gnome.Nibbles.desktop supertux2.desktop "$PINBALL_ID.desktop")

install_games() {
  if [[ "$GAMES" != yes ]]; then record SKIP "Giochi" "GAMES=no"; return 0; fi
  apt_install "${GAMES_APT[@]}"
  record OK "Giochi" "apt: AisleRiot, Mines, Mahjongg, Sudoku, Chess, Nibbles, SuperTux (in italiano)"
}

install_pinball() {
  if [[ "$GAMES" != yes ]]; then record SKIP "Space Cadet Pinball" "GAMES=no"; return 0; fi
  if ! flatpak remotes --system --columns=name 2>/dev/null | grep -qx flathub; then
    err "Flathub non configurato (step \"Flatpak e Flathub\")"; return 1
  fi
  if flatpak info --system "$PINBALL_ID" >/dev/null 2>&1; then
    skip "Space Cadet Pinball già installato"
  else
    log "Installo Space Cadet Pinball da Flathub (con i dati del gioco)"
    sudo flatpak install --system -y --noninteractive flathub "$PINBALL_ID"
    ok "Space Cadet Pinball installato"
  fi
  # i dati scaricati all'installazione devono esserci, altrimenti il gioco non parte
  local loc; loc="$(flatpak info --system --show-location "$PINBALL_ID")"
  if [[ ! -f "$loc/files/extra/Pinball/PINBALL.DAT" ]]; then
    err "Space Cadet Pinball: mancano i dati del gioco ($loc/files/extra/Pinball/PINBALL.DAT)"; return 1
  fi
  record OK "Space Cadet Pinball" "Flathub $PINBALL_ID $(flatpak info --system "$PINBALL_ID" | awk -F': *' '/Versione|Version/{print $2; exit}'), dati del gioco inclusi"
}

# Cartella "Giochi" nella griglia delle app (non nel dock). App elencate più
# categoria Game, così ci finisce anche un gioco installato in futuro.
configure_games_folder() {
  local f=/org/gnome/desktop/app-folders/folders/$GAMES_FOLDER/ apps
  if [[ "$GAMES" != yes ]]; then record SKIP "Cartella Giochi" "GAMES=no"; return 0; fi
  apps="$(printf "'%s', " "${GAMES_DESKTOP[@]}")"; apps="[${apps%, }]"
  dset "${f}name" "'$GAMES_FOLDER'"
  dset "${f}translate" false
  dset "${f}apps" "$apps"
  dset "${f}categories" "['Game']"
  if gsettings get org.gnome.desktop.app-folders folder-children | grep -q "'$GAMES_FOLDER'"; then
    skip "cartella $GAMES_FOLDER già nella griglia"
  else
    gsettings_list add org.gnome.desktop.app-folders folder-children "$GAMES_FOLDER"
    ok "cartella $GAMES_FOLDER aggiunta alla griglia delle app"
  fi
  record OK "Cartella Giochi" "${#GAMES_DESKTOP[@]} giochi + categoria Game, nella griglia (non nel dock)"
}

# GNOME Calendar (app "Calendario"), nel dock dopo OneDrive (DOCK_FAVORITES).
# Italiano dal language pack di Ubuntu (language-pack-gnome-it, già con la lingua).
install_calendar() {
  apt_install gnome-calendar
  record OK "Calendario" "apt gnome-calendar ($(dpkg-query -W -f='${Version}' gnome-calendar))"
}

# Orologi e Meteo di GNOME: si aprono col doppio clic sui widget del desktop
# (Famiglia Tweaks). In Meteo la località di WEATHER_LOCATION (la stessa della
# notch e del widget), cercata nel database di GWeather e scritta solo se Meteo
# non ha ancora nessuna località: quelle aggiunte a mano restano.
install_clocks_weather() {
  apt_install gnome-clocks gnome-weather
  local loc="${WEATHER_LOCATION:-Lugano}" cur v
  cur="$(gsettings get org.gnome.Weather locations 2>/dev/null || echo '?')"
  if [[ "$cur" == '?' ]]; then
    warn "Meteo: schema org.gnome.Weather assente, località non impostata"
  elif [[ "$cur" != "@av []" && "$cur" != "[]" ]]; then
    skip "Meteo: località già impostata"
  elif v="$(python3 -I - "$loc" <<'PY'
import sys
import gi
gi.require_version('GWeather', '4.0')
from gi.repository import GWeather
want = sys.argv[1].casefold()
def walk(loc):
    child = loc.next_child(None)
    while child:
        if child.get_level() == GWeather.LocationLevel.CITY and child.get_name().casefold() == want:
            return child
        hit = walk(child)
        if hit:
            return hit
        child = loc.next_child(child)
    return None
hit = walk(GWeather.Location.get_world())
if not hit:
    sys.exit(1)
print('[<' + hit.serialize().print_(True) + '>]')
PY
)"; then
    gsettings set org.gnome.Weather locations "$v"
    ok "Meteo: località $loc"
  else
    warn "Meteo: '$loc' non trovata nel database di GWeather, località da scegliere in Meteo"
  fi
  record OK "Orologi e Meteo" "apt gnome-clocks, gnome-weather (località $loc); doppio clic sui widget"
}

# Anteprima rapida in File: barra spaziatrice su un file (come Quick Look di macOS).
install_quick_look() {
  apt_install gnome-sushi
  record OK "Anteprima rapida" "apt gnome-sushi: barra spaziatrice in File"
}

configure_browser() {
  local id
  case "$DEFAULT_BROWSER" in
    chrome)  id=google-chrome.desktop ;;
    firefox) id=firefox_firefox.desktop ;;
  esac
  if [[ "$(xdg-settings get default-web-browser 2>/dev/null)" == "$id" ]]; then
    skip "browser predefinito già $id"
  else
    xdg-settings set default-web-browser "$id"   # http/https/text/html via xdg-mime
    ok "browser predefinito: $id"
  fi
  record OK "Browser predefinito" "$DEFAULT_BROWSER ($id)"
}

step "Google Chrome" install_chrome
step "Chrome: aspetto" configure_chrome_defaults
step "Firefox" install_firefox
step "OnlyOffice" install_onlyoffice
step "OnlyOffice predefinito" configure_office_defaults
step "Flatpak e Flathub" install_flatpak
step "Calendario" install_calendar
step "Orologi e Meteo" install_clocks_weather
step "Anteprima rapida (gnome-sushi)" install_quick_look
step "Giochi" install_games
step "Space Cadet Pinball" install_pinball
step "Cartella Giochi" configure_games_folder
step "Browser predefinito" configure_browser
exit $(( ${STEP_FAILURES:-0} > 0 ))
