#!/usr/bin/env bash
# Base: aggiorna il sistema, strumenti usati dagli altri script, lingua italiana
# con formati svizzeri, fuso orario, tastiera svizzera.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

LOCALE="${LOCALE:-it_CH.UTF-8}"
TIMEZONE="${TIMEZONE:-Europe/Zurich}"
KEYBOARD="${KEYBOARD:-ch}"
# Subito dopo l'installazione unattended-upgrades può tenere il lock di apt: si aspetta.
APT_WAIT=(-o DPkg::Lock::Timeout=600)

upgrade_system() {
  apt_update
  log "apt: aggiorno i pacchetti installati (full-upgrade)"
  sudo DEBIAN_FRONTEND=noninteractive apt-get "${APT_WAIT[@]}" full-upgrade -y -qq \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold
  record OK "Aggiornamento sistema" "apt full-upgrade"
}

base_tools() {
  # download, chiavi dei repo, archivi zip delle estensioni GNOME, dconf per le
  # impostazioni, git per i temi, imagemagick per lo sfondo del login
  apt_install ca-certificates curl wget gpg unzip dconf-cli git imagemagick
  record OK "Strumenti base" "apt (ca-certificates curl wget gpg unzip dconf-cli git imagemagick)"
}

# ---------- lingua ----------
# Pacchetti di traduzione italiani (sistema, GNOME, dizionario per il controllo
# ortografico), locale generato, lingua di sistema (/etc/default/locale, vale
# anche per la schermata di login) e dell'utente (AccountsService: è quella che
# GNOME usa per la sessione; Impostazioni ▸ Sistema ▸ Regione e lingua la mostra)
# e formati dell'utente (AccountsService FormatsLocale, vedi sotto).
# LANGUAGE=it_CH:it: le traduzioni sono quasi tutte in "it", it_CH ricade lì.
ACCOUNTS=org.freedesktop.Accounts

user_object() {
  gdbus call --system --dest $ACCOUNTS --object-path /org/freedesktop/Accounts \
    --method $ACCOUNTS.FindUserByName "$(id -un)" | grep -o "'/[^']*'" | tr -d "'"
}
user_prop() {   # user_prop <oggetto> <proprietà>
  gdbus call --system --dest $ACCOUNTS --object-path "$1" --method org.freedesktop.DBus.Properties.Get \
    $ACCOUNTS.User "$2" 2>/dev/null | sed -n "s/^(<'\(.*\)'>,)$/\1/p"
}

configure_language() {
  local lang="${LOCALE%%.*}" short="${LOCALE%%_*}"
  apt_install "language-pack-$short" "language-pack-gnome-$short" "hunspell-$short" "hyphen-$short"
  # locale generato (language-pack-it genera già it_IT/it_CH, ma non si dà per scontato)
  local norm; norm="$(echo "$LOCALE" | sed 's/UTF-8/utf8/I')"
  if locale -a | grep -qix "$norm"; then
    skip "locale $LOCALE già generato"
  else
    sudo locale-gen "$LOCALE"
    ok "locale $LOCALE generato"
  fi
  # sistema: /etc/default/locale (login, servizi, console)
  local want_lang="LANG=$LOCALE" want_language="LANGUAGE=$lang:$short"
  if grep -qx "$want_lang" /etc/default/locale 2>/dev/null && grep -qx "$want_language" /etc/default/locale 2>/dev/null; then
    skip "lingua di sistema già $LOCALE"
  else
    # localectl rifiuta un elenco in LANGUAGE ("it_CH:it"): update-locale scrive lo stesso file
    sudo update-locale "$want_lang" "$want_language"
    ok "lingua di sistema: $LOCALE ($want_language)"
  fi
  # utente: AccountsService (lingua della sessione GNOME) e formati (gsettings)
  local obj cur
  obj="$(user_object)"
  [[ -n "$obj" ]] || { err "AccountsService non trova l'utente $(id -un)"; return 1; }
  cur="$(user_prop "$obj" Language)"
  # AccountsService può salvarla in forma breve ("it" invece di "it_CH.UTF-8")
  if [[ "$cur" == "$LOCALE" || "$cur" == "$lang" || "$cur" == "$short" ]]; then
    skip "lingua dell'utente già $LOCALE"
  else
    gdbus call --system --dest $ACCOUNTS --object-path "$obj" --method $ACCOUNTS.User.SetLanguage "$LOCALE" >/dev/null 2>&1 ||
      sudo gdbus call --system --dest $ACCOUNTS --object-path "$obj" --method $ACCOUNTS.User.SetLanguage "$LOCALE" >/dev/null
    ok "lingua dell'utente $(id -un): $LOCALE (vale dal prossimo accesso)"
    notice "Lingua italiana: vale dal prossimo accesso (esci e rientra, o riavvia)."
  fi
  # Formati (date, numeri, valuta) dell'utente: in Ubuntu li decide la proprietà
  # FormatsLocale di AccountsService, che li scrive come LC_* in ~/.pam_environment
  # (letto al login, vince su /etc/default/locale). Con FormatsLocale = C.UTF-8,
  # come dopo SetLanguage su un utente senza formati, la sessione ha LC_TIME=C.UTF-8
  # e calendario e notch escono in inglese ("Thursday", "Dec 3") anche con lingua
  # e login in italiano. Impostazioni ▸ Regione chiama SetFormatsLocale: qui lo stesso,
  # dopo SetLanguage. Vale anche per gli utenti creati dall'autoinstall (lo step gira
  # al primo accesso).
  local fmt
  fmt="$(user_prop "$obj" FormatsLocale)"
  if [[ "$fmt" == "$LOCALE" ]] && grep -qx "LC_TIME[[:space:]]*DEFAULT=$LOCALE" "$HOME/.pam_environment" 2>/dev/null; then
    skip "formati dell'utente già $LOCALE"
  else
    gdbus call --system --dest $ACCOUNTS --object-path "$obj" --method $ACCOUNTS.User.SetFormatsLocale "$LOCALE" >/dev/null 2>&1 ||
      sudo gdbus call --system --dest $ACCOUNTS --object-path "$obj" --method $ACCOUNTS.User.SetFormatsLocale "$LOCALE" >/dev/null
    ok "formati dell'utente $(id -un): $LOCALE (prima: ${fmt:-nessuno}; valgono dal prossimo accesso)"
    notice "Formati svizzeri (date in italiano): valgono dal prossimo accesso (esci e rientra, o riavvia)."
  fi
  gset org.gnome.system.locale region "$LOCALE"
  record OK "Lingua" "$LOCALE: traduzioni it (sistema, GNOME, ortografia), sistema e utente; formati svizzeri"
}

# Cartelle dell'utente in italiano (Scrivania, Documenti, Scaricati, Immagini,
# Video, Musica, Modelli, Pubblici), anche su un sistema nato in un'altra lingua
# (per esempio il primo accesso in inglese prima di questo step):
#   1. user-dirs.dirs con i nomi italiani (xdg-user-dirs-update nella lingua scelta)
#      e user-dirs.locale = lingua scelta: GNOME non chiede più di rinominarle;
#   2. il contenuto delle cartelle vecchie (nomi della lingua precedente o inglesi,
#      anche ricreate dopo da qualche app) spostato in quelle italiane SENZA
#      sovrascrivere: un nome già presente prende il suffisso " (da Documents)";
#      la cartella vecchia è tolta solo quando è vuota;
#   3. segnalibri di File (~/.config/gtk-3.0/bookmarks) che puntavano alle
#      cartelle vecchie riscritti su quelle italiane (xdg-user-dirs-update non li
#      tocca: per questo restavano "Documents" col triangolo giallo).
# Idempotente: al secondo giro non trova nulla da fare.
USER_DIR_KEYS=(DESKTOP DOWNLOAD TEMPLATES PUBLICSHARE DOCUMENTS MUSIC PICTURES VIDEOS)
declare -A USER_DIR_EN=([DESKTOP]=Desktop [DOWNLOAD]=Downloads [TEMPLATES]=Templates [PUBLICSHARE]=Public
  [DOCUMENTS]=Documents [MUSIC]=Music [PICTURES]=Pictures [VIDEOS]=Videos)

# merge_dir VECCHIA NUOVA : sposta il contenuto senza sovrascrivere, poi toglie VECCHIA se vuota
merge_dir() {
  local old="$1" new="$2" e base dest n
  mkdir -p "$new"
  shopt -s dotglob nullglob
  for e in "$old"/*; do
    base="$(basename "$e")"; dest="$new/$base"; n=1
    if [[ -e "$dest" || -L "$dest" ]]; then
      dest="$new/$base (da $(basename "$old"))"
      while [[ -e "$dest" || -L "$dest" ]]; do n=$((n + 1)); dest="$new/$base (da $(basename "$old") $n)"; done
    fi
    mv -n -- "$e" "$dest"
  done
  shopt -u dotglob nullglob
  rmdir -- "$old" 2>/dev/null
}

configure_user_dirs() {
  local conf="${XDG_CONFIG_HOME:-$HOME/.config}" k d target changed=0 kept=()
  local lang="${LOCALE%%.*}"
  declare -A before=()
  for k in "${USER_DIR_KEYS[@]}"; do before[$k]="$(xdg-user-dir "$k")"; done

  # 1. nomi italiani e lingua delle cartelle
  if [[ "$(cat "$conf/user-dirs.locale" 2>/dev/null)" != "$lang" ]] ||
     [[ "$(LC_ALL="$LOCALE" LANGUAGE="$lang:${LOCALE%%_*}" gettext -d xdg-user-dirs Documents)" != "$(basename "$(xdg-user-dir DOCUMENTS)")" ]]; then
    LC_ALL="$LOCALE" LANGUAGE="$lang:${LOCALE%%_*}" xdg-user-dirs-update --force
    echo "$lang" > "$conf/user-dirs.locale"
    ok "cartelle dell'utente: $(for k in DESKTOP DOCUMENTS DOWNLOAD PICTURES; do basename "$(xdg-user-dir $k)"; done | paste -sd' ')"
    changed=1
  fi

  # 2. contenuto delle cartelle vecchie in quelle nuove
  for k in "${USER_DIR_KEYS[@]}"; do
    target="$(xdg-user-dir "$k")"
    [[ "$target" == "$HOME" ]] && continue
    mkdir -p "$target"
    for d in "${before[$k]}" "$HOME/${USER_DIR_EN[$k]}"; do
      [[ "$d" != "$HOME" && "$d" != "$target" && -d "$d" && ! -L "$d" ]] || continue
      if [[ -n "$(ls -A "$d")" ]]; then
        merge_dir "$d" "$target"; ok "contenuto di $(basename "$d") spostato in $(basename "$target")"
      else
        rmdir -- "$d"; ok "tolta la cartella vuota $(basename "$d")"
      fi
      [[ -d "$d" ]] && kept+=("$(basename "$d")")
      changed=1
    done
  done

  # 3. segnalibri di File
  local bm="$conf/gtk-3.0/bookmarks"
  if [[ -f "$bm" ]]; then
    local map=() newbm
    for k in "${USER_DIR_KEYS[@]}"; do
      target="$(xdg-user-dir "$k")"
      for d in "${before[$k]}" "$HOME/${USER_DIR_EN[$k]}"; do
        [[ "$d" != "$HOME" && "$d" != "$target" ]] && map+=("$d" "$target")
      done
    done
    newbm="$(python3 -I - "$bm" "${map[@]}" <<'PY'
import sys, urllib.parse
path, pairs = sys.argv[1], sys.argv[2:]
mapping = {urllib.parse.quote(pairs[i]): urllib.parse.quote(pairs[i + 1]) for i in range(0, len(pairs), 2)}
out, seen = [], set()
for line in open(path, encoding="utf-8").read().splitlines():
    if not line.strip():
        continue
    uri, _, label = line.partition(" ")
    if uri.startswith("file://") and uri[7:] in mapping:
        uri = "file://" + mapping[uri[7:]]   # un'etichetta scelta a mano resta
    if uri in seen:
        continue
    seen.add(uri)
    out.append(uri + (" " + label if label else ""))
print("\n".join(out))
PY
)"
    if [[ "$newbm" != "$(grep -v '^[[:space:]]*$' "$bm")" ]]; then
      cp -p "$bm" "$bm.prima-famiglia"
      printf '%s\n' "$newbm" > "$bm"
      ok "segnalibri di File aggiornati alle cartelle italiane (copia: $bm.prima-famiglia)"
      changed=1
    fi
  fi

  (( changed )) || skip "cartelle dell'utente e segnalibri già in ${lang}"
  if (( ${#kept[@]} )); then
    notice "Cartelle vecchie non svuotate del tutto (controlla a mano): ${kept[*]}"
  fi
  record OK "Cartelle in italiano" "xdg-user-dirs ($LOCALE), contenuto spostato, segnalibri aggiornati${kept:+; da controllare: ${kept[*]}}"
}

configure_timezone() {
  if [[ "$(timedatectl show -p Timezone --value 2>/dev/null)" == "$TIMEZONE" ]]; then
    skip "fuso orario già $TIMEZONE"
  else
    sudo timedatectl set-timezone "$TIMEZONE"
    ok "fuso orario: $TIMEZONE"
  fi
  gset org.gnome.desktop.interface clock-format "'24h'"
  record OK "Fuso orario" "$TIMEZONE, orologio 24 ore"
}

# Tastiera svizzera (ch = Svizzera tedesca, ch-fr = Svizzera francese) per la
# sessione GNOME (gsettings), la schermata di login e la console (localectl).
configure_keyboard() {
  local layout=ch variant=""
  [[ "$KEYBOARD" == ch-fr ]] && variant=fr
  local xkb="$layout${variant:+"+$variant"}"
  local want="[('xkb', '$xkb')]" schema=org.gnome.desktop.input-sources
  if [[ "$(gsettings get $schema sources)" == "$want" ]]; then
    skip "gsettings $schema sources già = $want"
  else
    gsettings set $schema sources "$want"
    gsettings reset $schema mru-sources
    ok "gsettings $schema sources = $want"
  fi
  local cur_layout cur_variant
  cur_layout="$(localectl status 2>/dev/null | awk -F': ' '/X11 Layout/{print $2}')"
  cur_variant="$(localectl status 2>/dev/null | awk -F': ' '/X11 Variant/{print $2}')"
  if [[ "$cur_layout" == "$layout" && "$cur_variant" == "$variant" ]]; then
    skip "localectl: layout già $xkb"
  else
    sudo localectl set-x11-keymap "$layout" pc105 "$variant"
    ok "localectl set-x11-keymap $layout pc105 $variant (login, console)"
  fi
  record OK "Tastiera" "Svizzera $([[ -n $variant ]] && echo francese || echo tedesca) ($xkb): sessione, login e console"
}

step "Aggiornamento sistema" upgrade_system
step "Strumenti base" base_tools
step "Lingua italiana" configure_language
step "Cartelle in italiano" configure_user_dirs
step "Fuso orario" configure_timezone
step "Tastiera" configure_keyboard
exit $(( ${STEP_FAILURES:-0} > 0 ))
