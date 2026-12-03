#!/usr/bin/env bash
# App: Google Chrome, Firefox, OnlyOffice (documenti e fogli di calcolo con
# un'interfaccia simile a Microsoft Office), Flatpak con Flathub; browser e
# app per i documenti predefiniti.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

DEFAULT_BROWSER="${DEFAULT_BROWSER:-chrome}"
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
step "Firefox" install_firefox
step "OnlyOffice" install_onlyoffice
step "OnlyOffice predefinito" configure_office_defaults
step "Flatpak e Flathub" install_flatpak
step "Browser predefinito" configure_browser
exit $(( ${STEP_FAILURES:-0} > 0 ))
