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

# Cartelle dell'utente in italiano (Scrivania, Documenti, Scaricati, ...). Con
# l'installazione automatica in italiano lo sono già; su un sistema nato in
# un'altra lingua si creano quelle italiane e si tolgono le vecchie SOLO se
# vuote (rmdir), così non si perde nulla. user-dirs.locale aggiornato: GNOME
# non chiede più di rinominarle.
configure_user_dirs() {
  local conf="${XDG_CONFIG_HOME:-$HOME/.config}"
  if [[ "$(cat "$conf/user-dirs.locale" 2>/dev/null)" == "${LOCALE%%.*}" ]]; then
    skip "cartelle dell'utente già in ${LOCALE%%.*}"
    record OK "Cartelle in italiano" "già a posto"
    return 0
  fi
  local before=() d
  mapfile -t before < <(for k in DESKTOP DOWNLOAD TEMPLATES PUBLICSHARE DOCUMENTS MUSIC PICTURES VIDEOS; do xdg-user-dir "$k"; done)
  LC_ALL="$LOCALE" LANGUAGE="${LOCALE%%.*}:${LOCALE%%_*}" xdg-user-dirs-update --force
  echo "${LOCALE%%.*}" > "$conf/user-dirs.locale"
  local kept=()
  for d in "${before[@]}"; do
    [[ "$d" == "$HOME" || ! -d "$d" ]] && continue
    # ancora in uso (stessa cartella nella nuova lingua)? allora resta
    grep -qF "\"${d/#$HOME/\$HOME}\"" "$conf/user-dirs.dirs" && continue
    rmdir "$d" 2>/dev/null || kept+=("$(basename "$d")")
  done
  ok "cartelle dell'utente: $(for k in DESKTOP DOCUMENTS DOWNLOAD PICTURES; do basename "$(xdg-user-dir $k)"; done | paste -sd' ')"
  if (( ${#kept[@]} )); then
    notice "Cartelle con la lingua precedente NON vuote, lasciate dove sono: ${kept[*]} (spostane il contenuto a mano)."
  fi
  record OK "Cartelle in italiano" "xdg-user-dirs ($LOCALE); vecchie cartelle vuote tolte${kept:+, non vuote lasciate: ${kept[*]}}"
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
