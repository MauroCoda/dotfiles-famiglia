#!/usr/bin/env bash
# Primo avvio dopo l'installazione automatica (autoinstall/autoinstall.yaml).
# Installa git e curl, clona la repo PUBBLICA MauroCoda/dotfiles-famiglia (niente
# login, niente chiavi) in ~/dotfiles-famiglia e lancia ./setup.sh completo
# (password chiesta una volta sola).
#
# L'installer lo copia in /usr/local/bin/famiglia-firstboot e crea
# /etc/xdg/autostart/famiglia-firstboot.desktop: al primo login di un utente
# normale si apre un terminale con questo script. Finito senza errori, l'avvio
# automatico si disattiva; con errori resta attivo e riparte al login successivo.
#
# Uso a mano (per esempio dopo un errore di rete):  famiglia-firstboot
# Opzioni da ambiente: FIRSTBOOT_REPO (default https://github.com/MauroCoda/dotfiles-famiglia.git),
# FIRSTBOOT_DEST (default ~/dotfiles-famiglia).
set -euo pipefail

REPO="${FIRSTBOOT_REPO:-https://github.com/MauroCoda/dotfiles-famiglia.git}"
DEST="${FIRSTBOOT_DEST:-$HOME/dotfiles-famiglia}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/famiglia"
DONE_FLAG="$STATE_DIR/firstboot.done"
LOCK_FILE="$STATE_DIR/firstboot.lock"
AUTOSTART_NAME=famiglia-firstboot.desktop
SYSTEM_AUTOSTART="/etc/xdg/autostart/$AUTOSTART_NAME"
USER_AUTOSTART="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/$AUTOSTART_NAME"
SELF="$(readlink -f "${BASH_SOURCE[0]}")"

if [[ -t 1 ]]; then
  C_BLUE=$'\033[1;34m' C_GREEN=$'\033[1;32m' C_YELLOW=$'\033[1;33m' C_RED=$'\033[1;31m' C_OFF=$'\033[0m'
else
  C_BLUE='' C_GREEN='' C_YELLOW='' C_RED='' C_OFF=''
fi
log()  { printf '%s[primo avvio]%s %s\n'   "$C_BLUE"   "$C_OFF" "$*"; }
ok()   { printf '%s[primo avvio] ✔%s %s\n' "$C_GREEN"  "$C_OFF" "$*"; }
warn() { printf '%s[primo avvio] ⚠%s %s\n' "$C_YELLOW" "$C_OFF" "$*" >&2; }
err()  { printf '%s[primo avvio] ✘%s %s\n' "$C_RED"    "$C_OFF" "$*" >&2; }

# Disattiva l'avvio automatico: override utente Hidden=true (standard XDG, basta
# da solo) e, se sudo è disponibile senza password, rimozione del file di sistema.
disable_autostart() {
  mkdir -p "$(dirname "$USER_AUTOSTART")" "$STATE_DIR"
  printf '[Desktop Entry]\nType=Application\nName=Ubuntu Famiglia: primo avvio\nHidden=true\n' > "$USER_AUTOSTART"
  date -Is > "$DONE_FLAG"
  if [[ -e "$SYSTEM_AUTOSTART" ]] && sudo -n true 2>/dev/null; then
    sudo -n rm -f "$SYSTEM_AUTOSTART"
  fi
}

# ---------- modalità di avvio ----------
mode="${1:-manual}"
case "$mode" in
  --autostart)
    # Lanciato da gnome-session al login: solo utenti normali, una volta sola.
    (( $(id -u) >= 1000 )) || exit 0
    if [[ -e "$DONE_FLAG" ]]; then disable_autostart; exit 0; fi
    # Apre un terminale con lo script; resta aperto alla fine (Invio per chiudere).
    if command -v ptyxis >/dev/null; then exec ptyxis --new-window -- "$SELF" --terminal
    elif command -v gnome-terminal >/dev/null; then exec gnome-terminal -- "$SELF" --terminal
    elif command -v kgx >/dev/null; then exec kgx -- "$SELF" --terminal
    else exec x-terminal-emulator -e "$SELF" --terminal
    fi
    ;;
  --terminal|manual) ;;
  -h|--help) sed -n '2,14p' "$SELF" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) err "opzione sconosciuta: $mode (vedi --help)"; exit 2 ;;
esac

if (( EUID == 0 )); then
  err "Esegui come utente normale (non root): sudo viene chiesto quando serve."
  exit 1
fi

mkdir -p "$STATE_DIR"
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  err "famiglia-firstboot è già in esecuzione in un altro terminale."
  [[ "$mode" == --terminal ]] && read -rp "Premi Invio per chiudere… " _
  exit 1
fi

SUDO_KEEPALIVE_PID=
on_exit() {
  local rc=$?
  [[ -n "$SUDO_KEEPALIVE_PID" ]] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null
  if (( rc != 0 )); then
    echo
    err "Primo avvio NON completato (exit $rc). L'avvio automatico resta attivo: riparte al prossimo accesso."
    err "Per riprovare subito, da un terminale:  famiglia-firstboot"
  fi
  if [[ "$mode" == --terminal ]]; then
    echo
    read -rp "Premi Invio per chiudere… " _ || true
  fi
}
trap on_exit EXIT

echo
log "Configurazione di Ubuntu Famiglia per l'utente $USER"
log "  1) rete  2) password (una volta)  3) git e curl  4) copia di $REPO in $DEST  5) ./setup.sh completo"
echo

# ---------- 1) rete ----------
# getent risolve github.com solo con DNS funzionante; nm-online aspetta NetworkManager.
wait_network() {
  local tries=0
  until getent ahosts github.com >/dev/null 2>&1; do
    if (( tries < 12 )); then
      (( tries == 0 )) && log "Attendo la rete…"
      nm-online -q -t 5 2>/dev/null || sleep 5
      tries=$(( tries + 1 ))
    else
      warn "Rete assente o github.com non raggiungibile."
      warn "Collega il Wi-Fi o il cavo (menu in alto a destra), poi premi Invio per riprovare (Ctrl+C per uscire)."
      read -r _
      tries=0
    fi
  done
  ok "Rete disponibile"
}
wait_network

# ---------- 2) sudo una volta sola ----------
# setup.sh trova le credenziali già in cache sullo stesso terminale e non chiede di nuovo.
log "Password di $USER (chiesta una volta sola per tutta la configurazione):"
sudo -v
# 9>&-: il processo in background non deve tenere il lock dopo la fine dello script.
( while true; do sudo -n true 2>/dev/null; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) 9>&- &
SUDO_KEEPALIVE_PID=$!

# ---------- 3) git, curl ----------
# Subito dopo l'installazione unattended-upgrades può tenere il lock di apt: si aspetta.
APT=(sudo apt-get -o DPkg::Lock::Timeout=600)
missing=()
for p in git curl; do
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q '^install ok installed$' || missing+=("$p")
done
if (( ${#missing[@]} )); then
  log "Installo ${missing[*]}"
  "${APT[@]}" update
  DEBIAN_FRONTEND=noninteractive "${APT[@]}" install -y "${missing[@]}"
  ok "Installati: ${missing[*]}"
else
  ok "git e curl già installati"
fi

# ---------- 4) copia della repo (pubblica: nessun login) ----------
if [[ -d "$DEST/.git" ]]; then
  log "$DEST esiste già: aggiorno"
  git -C "$DEST" pull --ff-only || warn "git pull non riuscito: uso la copia locale di $DEST"
elif [[ -e "$DEST" ]]; then
  err "$DEST esiste ma non è una repo git: spostalo e rilancia."
  exit 1
else
  git clone --depth 1 "$REPO" "$DEST"
  ok "Copiato $REPO in $DEST"
fi

# ---------- 5) setup completo ----------
log "Lancio $DEST/setup.sh (tutti gli step)"
cd "$DEST"
./setup.sh 9>&-

# ---------- fine ----------
disable_autostart
echo
ok "Primo avvio completato: avvio automatico disattivato."
if [[ -e "${XDG_CACHE_HOME:-$HOME/.cache}/famiglia-setup/reboot-required" ]]; then
  warn "Ora RIAVVIA il computer: vedi DA FARE qui sopra."
else
  ok "Ora RIAVVIA il computer (menu in alto a destra → Spegni → Riavvia): lingua, tema ed estensioni partono al prossimo accesso."
fi
