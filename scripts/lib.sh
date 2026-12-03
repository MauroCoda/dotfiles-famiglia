# shellcheck shell=bash
# Funzioni comuni: caricato (source) da setup.sh e da ogni script in scripts/.
# Non eseguire direttamente.

if [[ -n "${__FAMIGLIA_LIB_LOADED:-}" ]]; then return 0; fi
__FAMIGLIA_LIB_LOADED=1

DOTFILES_DIR="${DOTFILES_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SCRIPT_TAG="${SCRIPT_TAG:-$(basename "${0%.sh}")}"
# Stato condiviso tra gli script (riepilogo finale, cache download).
STATE_DIR="${STATE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/famiglia-setup}"
SUMMARY_FILE="${SUMMARY_FILE:-$STATE_DIR/summary.tsv}"
mkdir -p "$STATE_DIR"

# ---------- log ----------
if [[ -t 1 ]]; then
  C_BLUE=$'\033[1;34m' C_GREEN=$'\033[1;32m' C_YELLOW=$'\033[1;33m' C_RED=$'\033[1;31m' C_DIM=$'\033[2m' C_OFF=$'\033[0m'
else
  C_BLUE='' C_GREEN='' C_YELLOW='' C_RED='' C_DIM='' C_OFF=''
fi
log()  { printf '%s[%s]%s %s\n'        "$C_BLUE"   "$SCRIPT_TAG" "$C_OFF" "$*"; }
ok()   { printf '%s[%s] ✔%s %s\n'      "$C_GREEN"  "$SCRIPT_TAG" "$C_OFF" "$*"; }
skip() { printf '%s[%s] ↷ %s (salto)%s\n' "$C_DIM" "$SCRIPT_TAG" "$*" "$C_OFF"; }
warn() { printf '%s[%s] ⚠%s %s\n'      "$C_YELLOW" "$SCRIPT_TAG" "$C_OFF" "$*" >&2; }
err()  { printf '%s[%s] ✘%s %s\n'      "$C_RED"    "$SCRIPT_TAG" "$C_OFF" "$*" >&2; }

# record <stato> <voce> <dettaglio>  -> riga nel riepilogo finale
record() { printf '%s\t%s\t%s\t%s\n' "$SCRIPT_TAG" "$1" "$2" "${3:-}" >> "$SUMMARY_FILE"; }

# notice <testo>  -> avviso subito e ripetuto in evidenza alla fine di setup.sh
# need_reboot <testo>  -> come notice, e setup.sh chiude chiedendo un riavvio
NOTICE_FILE="${NOTICE_FILE:-$STATE_DIR/notices.txt}"
REBOOT_FLAG="${REBOOT_FLAG:-$STATE_DIR/reboot-required}"
notice() { warn "$*"; printf '%s\n' "$*" >> "$NOTICE_FILE"; }
need_reboot() { notice "$*"; : > "$REBOOT_FLAG"; }

# step <nome> <funzione> [args...]
# Esegue la funzione in una subshell con errexit: se fallisce, l'errore viene
# registrato e lo script prosegue con lo step successivo (un download rotto di
# un'app non deve bloccare l'installazione delle altre).
step() {
  local name="$1"; shift
  log "── $name"
  set +e
  ( set -e; "$@" )
  local rc=$?
  set -e
  if (( rc != 0 )); then
    err "$name: fallito (exit $rc)"
    record FAIL "$name" "exit $rc"
    STEP_FAILURES=$(( ${STEP_FAILURES:-0} + 1 ))
  fi
  return 0
}

# ---------- prerequisiti ----------
require_user() {
  if [[ $EUID -eq 0 ]]; then
    err "Esegui come utente normale (non root): sudo viene chiamato quando serve."
    exit 1
  fi
}

have() { command -v "$1" >/dev/null 2>&1; }

# ---------- apt ----------
pkg_installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'; }

APT_UPDATED_FLAG="$STATE_DIR/.apt-updated"
apt_update() {
  # Un solo `apt-get update` per esecuzione di setup.sh, a meno che non venga
  # aggiunto un repo (apt_mark_stale).
  if [[ ! -f "$APT_UPDATED_FLAG" ]]; then
    log "apt-get update"
    sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
    touch "$APT_UPDATED_FLAG"
  fi
}
apt_mark_stale() { rm -f "$APT_UPDATED_FLAG"; }

# apt_install pkg... : installa solo i pacchetti mancanti
apt_install() {
  local missing=() p
  for p in "$@"; do
    if pkg_installed "$p"; then skip "apt: $p già installato"; else missing+=("$p"); fi
  done
  (( ${#missing[@]} )) || return 0
  apt_update
  log "apt: installo ${missing[*]}"
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${missing[@]}"
  ok "apt: installati ${missing[*]}"
}

# install_file_if_changed <dest> <mode> : legge il contenuto da stdin e lo
# scrive (con sudo) solo se diverso. Ritorna 0 se ha scritto, 1 se invariato.
install_file_if_changed() {
  local dest="$1" mode="$2" tmp
  tmp="$(mktemp)"
  cat > "$tmp"
  if sudo test -f "$dest" && sudo cmp -s "$tmp" "$dest"; then
    rm -f "$tmp"; return 1
  fi
  sudo install -D -m "$mode" "$tmp" "$dest"
  rm -f "$tmp"
  return 0
}

# add_apt_repo <nome> <url-chiave> <righe deb822 senza Signed-By>
# Scarica la chiave in /etc/apt/keyrings/<nome>.gpg (de-armorizzata se serve)
# e crea /etc/apt/sources.list.d/<nome>.sources. Idempotente.
add_apt_repo() {
  local name="$1" key_url="$2" body="$3"
  local keyring="/etc/apt/keyrings/$name.gpg" tmp changed=0
  tmp="$(mktemp)"
  curl -fsSL "$key_url" -o "$tmp"
  if grep -q -- '-----BEGIN PGP' "$tmp"; then
    gpg --batch --yes --dearmor -o "$tmp.gpg" "$tmp" && mv "$tmp.gpg" "$tmp"
  fi
  install_file_if_changed "$keyring" 0644 < "$tmp" && changed=1
  rm -f "$tmp"
  printf '%s\nSigned-By: %s\n' "$body" "$keyring" \
    | install_file_if_changed "/etc/apt/sources.list.d/$name.sources" 0644 && changed=1
  if (( changed )); then ok "repo apt $name configurato"; apt_mark_stale
  else skip "repo apt $name già configurato"; fi
}

# ---------- snap ----------
snap_installed() { snap list "$1" >/dev/null 2>&1; }
snap_install() {
  local name="$1"; shift
  if snap_installed "$name"; then skip "snap: $name già installato"; return 0; fi
  log "snap: installo $name"
  sudo snap install "$name" "$@"
  ok "snap: $name installato"
}

# ---------- download ----------
# download <url> <dest> : scarica in modo atomico
download() {
  local url="$1" dest="$2"
  curl -fL --retry 3 --retry-delay 2 -sS -o "$dest.part" "$url"
  mv "$dest.part" "$dest"
}

# apt_install_latest pkg... : come apt_install, ma aggiorna anche un pacchetto
# già installato se il repo (es. appena aggiunto) offre una versione più nuova.
apt_install_latest() {
  local todo=() p inst cand
  apt_update
  for p in "$@"; do
    inst="$(dpkg-query -W -f='${Version}' "$p" 2>/dev/null || true)"
    cand="$(apt-cache policy "$p" | awk '/Candidate:/{print $2}')"
    if pkg_installed "$p" && [[ "$inst" == "$cand" ]]; then
      skip "apt: $p già installato e aggiornato ($inst)"
    else
      todo+=("$p")
    fi
  done
  (( ${#todo[@]} )) || return 0
  log "apt: installo/aggiorno ${todo[*]}"
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${todo[@]}"
  ok "apt: ${todo[*]} pronti"
}

# ---------- impostazioni (gsettings / dconf) ----------

# gsettings_list <add|remove> <schema> <key> <valore> : modifica una lista "as"
gsettings_list() {
  local new
  new="$(python3 -I - "$1" "$4" "$(gsettings get "$2" "$3")" <<'PY2'
import ast, sys
op, val, cur = sys.argv[1:]
items = ast.literal_eval(cur.removeprefix("@as ").strip())
new = items + [val] if op == "add" and val not in items else [i for i in items if not (op == "remove" and i == val)]
if new != items: print(str(new))
PY2
)"
  [[ -z "$new" ]] || gsettings set "$2" "$3" "$new"
}

# gset <schema> <key> <valore> : imposta solo se diverso, con log
gset() {
  local cur; cur="$(gsettings get "$1" "$2")"
  if [[ "$cur" == "$3" || "$cur" == "'$3'" ]] || { [[ "$cur" =~ ^-?[0-9.]+$ && "$3" =~ ^-?[0-9.]+$ ]] && same_number "$cur" "$3"; }; then
    skip "$1 $2 già = $3"
  else
    gsettings set "$1" "$2" "$3"
    ok "$1 $2 = $3"
  fi
}

# same_number a b : vero se i due numeri coincidono (i double tornano come 1.2500000000000002)
same_number() { python3 -I -c 'import sys; sys.exit(0 if abs(float(sys.argv[1]) - float(sys.argv[2])) < 1e-9 else 1)' "$1" "$2"; }

# dset <percorso dconf> <valore GVariant> : come gset ma via dconf, per le
# estensioni (i loro schemi non sono nel percorso standard di gsettings).
# same_tuple "(1.0, 0.45000000000000001)" "(1.0, 0.45)" : tuple di numeri uguali
# a meno degli arrotondamenti con cui dconf rilegge i double
same_tuple() {
  python3 -I -c '
import ast, sys
try:
    a, b = (ast.literal_eval(x) for x in sys.argv[1:3])
    ok = len(a) == len(b) and all(abs(float(x) - float(y)) < 1e-9 for x, y in zip(a, b))
except Exception:
    ok = False
sys.exit(0 if ok else 1)' "$1" "$2"
}

dset() {
  local cur; cur="$(dconf read "$1")"
  if [[ "$cur" == "$2" ]] || { [[ "$cur" =~ ^-?[0-9.]+$ && "$2" =~ ^-?[0-9.]+$ ]] && same_number "$cur" "$2"; } ||
     { [[ "$cur" == \(* && "$2" == \(* ]] && same_tuple "$cur" "$2"; }; then
    skip "dconf $1 già = $2"
  else
    dconf write "$1" "$2"
    ok "dconf $1 = $2"
  fi
}

# dreset <percorso dconf> : riporta la chiave al default dello schema
dreset() {
  if [[ -n "$(dconf read "$1")" ]]; then
    dconf reset "$1"
    ok "dconf $1 riportato al default"
  else
    skip "dconf $1 già al default"
  fi
}

# gv_bool yes|no -> true|false (per dconf)
gv_bool() { [[ "$1" == yes ]] && echo true || echo false; }

# install_user_file <sorgente> <dest> <mode> <etichetta> : copia solo se diverso (senza sudo)
install_user_file() {
  if [[ -f "$2" ]] && cmp -s "$1" "$2"; then
    skip "$4 invariato"
  else
    install -D -m "$3" "$1" "$2"
    ok "$4 scritto"
  fi
}

# ---------- opzioni ----------
# check_options : controlla le opzioni di setup.sh prima di toccare qualcosa.
check_options() {
  local bad=0 v
  _opt() { err "$1"; bad=1; }
  case "${KEYBOARD:-ch}" in ch|ch-fr) ;; *) _opt "KEYBOARD deve essere ch o ch-fr (è '$KEYBOARD')" ;; esac
  case "${THEME:-light}" in light|dark|oled|glass) ;; *) _opt "THEME deve essere light, dark, oled o glass (è '$THEME')" ;; esac
  case "${WORKSPACES:-dynamic}" in dynamic|single) ;; *) _opt "WORKSPACES deve essere dynamic o single (è '$WORKSPACES')" ;; esac
  case "${GLASS:-auto}" in auto|force|no) ;; *) _opt "GLASS deve essere auto, force o no (è '$GLASS')" ;; esac
  case "${DEFAULT_BROWSER:-chrome}" in chrome|firefox) ;; *) _opt "DEFAULT_BROWSER deve essere chrome o firefox (è '$DEFAULT_BROWSER')" ;; esac
  case "${LOGIN_STYLE:-famiglia}" in famiglia|default) ;; *) _opt "LOGIN_STYLE deve essere famiglia o default (è '$LOGIN_STYLE')" ;; esac
  case "${PREFLIGHT:-yes}" in yes|always|no) ;; *) _opt "PREFLIGHT deve essere yes, always o no (è '$PREFLIGHT')" ;; esac
  for v in NOTCH NOTCH_MEDIA NOTCH_SLIDERS DESKTOP_WIDGETS GAMES AUTO_UPDATES REMOTE_ASSIST RDP_ALLOW_LAN; do
    [[ "${!v:-no}" == yes || "${!v:-no}" == no ]] || _opt "$v deve essere yes o no (è '${!v}')"
  done
  [[ "${TEXT_SCALE:-1.25}" =~ ^[0-9]+(\.[0-9]+)?$ ]] && python3 -I -c 'import sys; sys.exit(0 if 0.5 <= float(sys.argv[1]) <= 3 else 1)' "${TEXT_SCALE:-1.25}" \
    || _opt "TEXT_SCALE deve essere un numero tra 0.5 e 3 (è '$TEXT_SCALE')"
  [[ "${DOCK_ICON_SIZE:-40}" =~ ^[0-9]+$ ]] && (( ${DOCK_ICON_SIZE:-40} >= 16 && ${DOCK_ICON_SIZE:-40} <= 128 )) \
    || _opt "DOCK_ICON_SIZE deve essere un numero di px tra 16 e 128 (è '$DOCK_ICON_SIZE')"
  [[ "${CURSOR_SIZE:-48}" =~ ^[0-9]+$ ]] && (( ${CURSOR_SIZE:-48} >= 16 && ${CURSOR_SIZE:-48} <= 128 )) \
    || _opt "CURSOR_SIZE deve essere un numero di px tra 16 e 128 (è '$CURSOR_SIZE')"
  for v in WINDOW_ANIMATION_MS MENU_ANIMATION_MS; do
    [[ "${!v:-0}" =~ ^[0-9]+$ ]] || _opt "$v deve essere un numero di millisecondi (è '${!v}')"
  done
  local w
  for v in WALLPAPER LOCK_WALLPAPER; do
    w="${!v:-}"
    [[ -z "$w" || -f "$DOTFILES_DIR/assets/wallpapers/$w" ]] || _opt "$v: manca assets/wallpapers/$w"
  done
  local id
  for id in ${WEBAPPS:-}; do
    case "$id" in whatsapp|facebook|instagram|youtube|onedrive|onedrive-foto) ;; *) _opt "WEBAPPS: '$id' sconosciuta (whatsapp facebook instagram youtube onedrive onedrive-foto)" ;; esac
  done
  if [[ "${EXTRA_APPS-chiedi}" != chiedi ]]; then
    for id in ${EXTRA_APPS:-}; do
      case "$id" in spotify|discord|claude-desktop|claude-code|steam|vlc|telegram|signal|bitwarden|vscode|obs|gimp) ;;
        *) _opt "EXTRA_APPS: '$id' sconosciuto (chiedi, vuoto, o id tra: spotify discord claude-desktop claude-code steam vlc telegram signal bitwarden vscode obs gimp)" ;; esac
    done
  fi
  unset -f _opt
  (( bad == 0 )) || exit 1
}

# ---------- sfondi predefiniti ----------
# default_wallpaper : lo sfondo del desktop scelto (WALLPAPER) o quello del tema
default_wallpaper() {
  if [[ -n "${WALLPAPER:-}" ]]; then echo "$WALLPAPER"
  elif [[ "${THEME:-light}" == dark || "${THEME:-light}" == oled ]]; then echo notte.jpg
  else echo lago.jpg; fi
}
# default_lock_wallpaper : sfondo di blocco e login (LOCK_WALLPAPER o lo sfondo del desktop)
default_lock_wallpaper() {
  if [[ -n "${LOCK_WALLPAPER:-}" ]]; then echo "$LOCK_WALLPAPER"; else default_wallpaper; fi
}
