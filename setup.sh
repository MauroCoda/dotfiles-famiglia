#!/usr/bin/env bash
# Ubuntu Famiglia: configura da zero un Ubuntu 26.04 LTS Desktop (GNOME 50) in modo
# semplice e bello, stile macOS, per familiari anziani e utenti normali.
# Uso:  ./setup.sh                 -> esegue tutti gli script in scripts/NN-*.sh
#       ./setup.sh 03 04           -> esegue solo gli script indicati (per prefisso)
#       THEME=dark TEXT_SCALE=1.5 ./setup.sh 04
# Va lanciato come utente normale dentro una sessione GNOME (04-look usa
# gsettings/dconf sulla sessione dell'utente); sudo viene chiesto una volta sola.
# Ogni step è idempotente: rilanciarlo non rifà ciò che è già a posto.
set -euo pipefail

# ======================= OPZIONI =======================
# ---- lingua e zona (scripts/01-base.sh) ----
# Lingua dell'interfaccia e formati (date, numeri, valuta): italiano svizzero.
LOCALE="${LOCALE:-it_CH.UTF-8}"
TIMEZONE="${TIMEZONE:-Europe/Zurich}"
# Tastiera svizzera: ch (Svizzera, tedesco: la più comune in Ticino) | ch-fr (Svizzera, francese).
KEYBOARD="${KEYBOARD:-ch}"

# ---- app (scripts/02-apps.sh, 03-webapps.sh) ----
# Browser predefinito (link, e-mail, documenti web): chrome | firefox.
DEFAULT_BROWSER="${DEFAULT_BROWSER:-chrome}"
# App web nella loro finestra (Chrome --app, senza barre del browser), con icona propria:
# voci "id" tra: whatsapp facebook instagram youtube onedrive onedrive-foto. Vuoto = nessuna.
WEBAPPS="${WEBAPPS:-whatsapp facebook instagram youtube onedrive onedrive-foto}"

# ---- aspetto (scripts/04-look.sh, 05-login.sh) ----
# Stile: light (Chiaro, più leggibile: default) | dark (Scuro) | oled (nero puro) |
# glass (pannelli velati e sfocati). Si cambia anche dopo, dal menu rapido ("Stile").
THEME="${THEME:-light}"
# Stile Glass: auto (offerto solo con grafica accelerata, non software/llvmpipe come
# nelle VM, e almeno 8 GB di RAM) | force (sempre) | no (mai).
GLASS="${GLASS:-auto}"
# Testi più grandi del normale: fattore di scala del testo (1.0 = normale, 1.25 = +25%, 1.5 = +50%).
TEXT_SCALE="${TEXT_SCALE:-1.25}"
# Dimensione del puntatore del mouse in px (24 = normale, 32, 48 = grande, 64 = molto grande).
CURSOR_SIZE="${CURSOR_SIZE:-48}"
# Dimensione delle icone del dock in px (Ubuntu Dock, fissa: 32 = piccole, 40, 48 = grandi, 64).
DOCK_ICON_SIZE="${DOCK_ICON_SIZE:-40}"
# Sfondo del desktop e della schermata di blocco/login: file in assets/wallpapers/
# (lago, alba, prato: chiari; notte: scuro). Vuoto = sfondo scelto in base al tema.
WALLPAPER="${WALLPAPER:-}"
LOCK_WALLPAPER="${LOCK_WALLPAPER:-}"
# Notch in alto al centro (data, ora e meteo; clic = calendario): yes | no (barra normale di GNOME).
NOTCH="${NOTCH:-yes}"
WEATHER_LOCATION="${WEATHER_LOCATION:-Lugano}"
# Notch: comandi della musica quando suona qualcosa (Spotify, browser, ...: copertina,
# barrette, indietro/play/avanti): yes | no.
NOTCH_MEDIA="${NOTCH_MEDIA:-yes}"
# Notch: volume e luminosità (cambi dai tasti mostrati nella notch, cursori nella notch
# aperta, rotellina sopra la notch = volume), al posto dei cursori del menu rapido: yes | no.
NOTCH_SLIDERS="${NOTCH_SLIDERS:-yes}"
# Widget sul desktop in alto a destra (orologio grande, meteo di WEATHER_LOCATION, calendario del mese): yes | no.
DESKTOP_WIDGETS="${DESKTOP_WIDGETS:-yes}"
# Animazioni morbide ma sobrie: durata in ms delle finestre (ingrandisci/schermo intero) e dei menu.
WINDOW_ANIMATION_MS="${WINDOW_ANIMATION_MS:-250}"
MENU_ANIMATION_MS="${MENU_ANIMATION_MS:-200}"
# Schermata di blocco e di login curate (sfondo sfocato, orologio grande, campo password a pillola):
# famiglia | default (quelle di Ubuntu).
LOGIN_STYLE="${LOGIN_STYLE:-famiglia}"
# Preferiti del dock, in ordine (nomi .desktop; le app non installate si saltano).
DOCK_FAVORITES="${DOCK_FAVORITES:-google-chrome.desktop firefox_firefox.desktop famiglia-whatsapp.desktop famiglia-facebook.desktop famiglia-instagram.desktop famiglia-youtube.desktop famiglia-onedrive.desktop famiglia-onedrive-foto.desktop org.gnome.Calendar.desktop onlyoffice-desktopeditors_onlyoffice-desktopeditors.desktop org.gnome.Nautilus.desktop org.gnome.Settings.desktop}"

# Scrivanie: dynamic (come GNOME: una nuova quando serve, quelle vuote spariscono) |
# single (una sola: nessuna finestra "persa" su un'altra scrivania).
WORKSPACES="${WORKSPACES:-dynamic}"

# ---- tranquillità (scripts/06-updates.sh, 07-remote.sh) ----
# Aggiornamenti automatici e silenziosi di sistema (apt), snap e flatpak, senza richieste: yes | no.
# Giochi (02-apps): solitari, prato fiorito, mahjongg, sudoku, scacchi, snake,
# SuperTux da apt e Space Cadet Pinball da Flathub, nella cartella "Giochi"
GAMES="${GAMES:-yes}"
AUTO_UPDATES="${AUTO_UPDATES:-yes}"
# Assistenza remota: Tailscale installato (login a mano alla consegna: sudo famiglia-assistenza)
# e Desktop remoto di GNOME (RDP) pronto, raggiungibile solo attraverso Tailscale: yes | no.
REMOTE_ASSIST="${REMOTE_ASSIST:-yes}"
# Desktop remoto anche dalla rete di casa, oltre che da Tailscale: no (più sicuro) | yes.
RDP_ALLOW_LAN="${RDP_ALLOW_LAN:-no}"

# ---- programmi extra (scripts/08-extra.sh, alla fine) ----
# Programmi opzionali, nessuno di default. chiedi = finestra a spunte alla fine del setup;
# elenco di id = installati senza finestra (installazioni automatiche); vuoto = nessuno.
# id: spotify discord claude-desktop claude-code steam vlc telegram signal bitwarden vscode obs gimp
# Dopo si scelgono dall'app "Programmi extra" nella griglia delle app.
EXTRA_APPS="${EXTRA_APPS-chiedi}"

# ---- prove ----
# Prova ogni nuovo insieme di estensioni in una gnome-shell headless (scripts/preflight-shell.sh)
# prima di attivarlo nella sessione: yes (solo se qualcosa è cambiato) | always | no.
PREFLIGHT="${PREFLIGHT:-yes}"
# =======================================================

export LOCALE TIMEZONE KEYBOARD DEFAULT_BROWSER WEBAPPS THEME GLASS TEXT_SCALE CURSOR_SIZE DOCK_ICON_SIZE
export WALLPAPER LOCK_WALLPAPER WORKSPACES NOTCH NOTCH_MEDIA NOTCH_SLIDERS DESKTOP_WIDGETS WEATHER_LOCATION WINDOW_ANIMATION_MS MENU_ANIMATION_MS LOGIN_STYLE
export DOCK_FAVORITES GAMES AUTO_UPDATES REMOTE_ASSIST RDP_ALLOW_LAN PREFLIGHT EXTRA_APPS
export DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_TAG=setup
# shellcheck source=scripts/lib.sh
source "$DOTFILES_DIR/scripts/lib.sh"
require_user
check_options

# Riepilogo e avvisi puliti a ogni esecuzione; apt-get update di nuovo alla prima richiesta.
: > "$SUMMARY_FILE"
: > "$NOTICE_FILE"
rm -f "$APT_UPDATED_FLAG" "$REBOOT_FLAG"
export STATE_DIR SUMMARY_FILE NOTICE_FILE REBOOT_FLAG

# sudo: chiede la password una volta e la tiene viva finché setup.sh gira.
log "Richiedo i privilegi sudo"
sudo -n true 2>/dev/null || sudo -v
( while true; do sudo -n true 2>/dev/null; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) &
SUDO_KEEPALIVE_PID=$!
trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true' EXIT

mapfile -t scripts < <(find "$DOTFILES_DIR/scripts" -maxdepth 1 -name '[0-9][0-9]-*.sh' | sort)
if (( $# )); then
  selected=()
  for s in "${scripts[@]}"; do
    for want in "$@"; do [[ "$(basename "$s")" == "$want"* ]] && selected+=("$s"); done
  done
  scripts=("${selected[@]}")
fi

failed_scripts=()
for s in "${scripts[@]}"; do
  name="$(basename "$s")"
  log "════════ $name ════════"
  if ! bash "$s"; then
    err "$name terminato con errori"
    failed_scripts+=("$name")
  fi
done

# ---------- griglia app ----------
# Alla fine, con tutte le app installate: la griglia "Mostra applicazioni"
# torna al layout automatico (pagine piene, ordine alfabetico).
if [[ "$(gsettings get org.gnome.shell app-picker-layout)" == "@aa{sv} []" ]]; then
  skip "griglia app già in ordine automatico"
else
  gsettings set org.gnome.shell app-picker-layout "[]"
  ok "griglia app: layout automatico (alfabetico, pagine compatte)"
fi
record OK "Griglia app" "ordine alfabetico, pagine piene"

# ---------- riepilogo ----------
echo
log "════════ RIEPILOGO ════════"
if [[ -s "$SUMMARY_FILE" ]]; then
  column -t -s $'\t' "$SUMMARY_FILE"
fi
if [[ -s "$NOTICE_FILE" ]]; then
  echo
  log "════════ DA FARE ════════"
  while IFS= read -r line; do warn "$line"; done < "$NOTICE_FILE"
fi
if (( ${#failed_scripts[@]} )); then
  err "Script con errori: ${failed_scripts[*]} (vedi log sopra)"
  exit 1
fi
if [[ -e "$REBOOT_FLAG" ]]; then
  ok "Setup completato. RIAVVIA il computer (vedi DA FARE sopra)."
else
  ok "Setup completato. Per attivare lingua, tema ed estensioni: esci e rientra (o riavvia)."
fi
