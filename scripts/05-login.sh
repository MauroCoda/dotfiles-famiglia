#!/usr/bin/env bash
# Schermata di login (GDM) curata, SOLO tramite la configurazione dconf di GDM:
# nessun file di sistema di GNOME viene sostituito.
#
# Ubuntu compila in /var/lib/gdm3/greeter-dconf-defaults (generate-config,
# all'avvio di GDM e con `systemctl reload gdm3`) i file di /usr/share/gdm/dconf/.
# Qui si aggiunge:
#   /etc/gdm3/famiglia-login.dconf                    (le impostazioni)
#   /usr/share/gdm/dconf/95-famiglia-login -> quello  (il link letto da generate-config)
#   /usr/share/backgrounds/famiglia/login.jpg         (sfondo già sfocato e scurito:
#                                                      GDM lo mostra via CSS, che non sfoca)
#   (l'estensione nasconde anche "Non elencato?": GDM non ha un'impostazione solo
#    per quel pulsante, disable-user-list toglierebbe tutta la lista utenti)
#   /usr/share/gnome-shell/extensions/login@dotfiles-famiglia  (estensione di
#                                                      sistema, solo nel login: data e
#                                                      ora grandi al posto di quelle
#                                                      piccole della barra)
# Chiavi: com.ubuntu.login-screen (patch di Ubuntu: sfondo del login), font
# Inter, tema chiaro o scuro come la sessione, testo e puntatore grandi come
# nella sessione, orologio 24h, niente logo Ubuntu in basso, estensione
# dell'orologio attiva (org.gnome.shell enabled-extensions del solo utente gdm).
#
# Sicurezza: un file dconf non valido farebbe fallire generate-config e quindi
# l'avvio di GDM. Prima di installare, la configurazione completa (quella di
# sistema + la nostra) viene compilata e riletta in una cartella temporanea;
# prima di cambiare qualcosa si salva un backup in /var/backups/famiglia-gdm/.
# Ripristino: scripts/restore-gdm.sh (anche da TTY, vedi REPORT.md).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

LOGIN_STYLE="${LOGIN_STYLE:-famiglia}"
THEME="${THEME:-light}"
TEXT_SCALE="${TEXT_SCALE:-1.25}"
CURSOR_SIZE="${CURSOR_SIZE:-48}"
LOCK_WALLPAPER="$(default_lock_wallpaper)"

GDM_DCONF_DIR=/usr/share/gdm/dconf
CONF=/etc/gdm3/famiglia-login.dconf
LINK=$GDM_DCONF_DIR/95-famiglia-login
BG_DIR=/usr/share/backgrounds/famiglia
BG=$BG_DIR/login.jpg
COMPILED=/var/lib/gdm3/greeter-dconf-defaults
LOGIN_EXT_UUID=login@dotfiles-famiglia
LOGIN_EXT_DIR=/usr/share/gnome-shell/extensions/$LOGIN_EXT_UUID
# cursori WhiteSur anche nel login: GDM non legge ~/.local/share/icons, quindi
# una copia per tutto il sistema (la installa 04-look.sh per l'utente)
CURSOR_THEME=WhiteSur-cursors
CURSOR_SRC="$HOME/.local/share/icons/$CURSOR_THEME"
CURSOR_DIR=/usr/share/icons/$CURSOR_THEME
BACKUP_ROOT=/var/backups/famiglia-gdm
# sfocatura e luminosità come la schermata di blocco (lockscreen@dotfiles-famiglia)
BLUR='0x28'
BRIGHTNESS=80

gdm_present() { [[ -x /usr/share/gdm/generate-config && -d $GDM_DCONF_DIR ]]; }

# backup <motivo> : copia di ciò che stiamo per cambiare
backup() {
  local d; d="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"
  sudo install -d -m 0755 "$d"
  [[ -f $COMPILED ]] && sudo cp -a "$COMPILED" "$d/"
  [[ -f $CONF ]] && sudo cp -a "$CONF" "$d/"
  [[ -f $BG ]] && sudo cp -a "$BG" "$d/"
  ls -la "$GDM_DCONF_DIR" | sudo tee "$d/dconf-dir.txt" >/dev/null
  echo "$1" | sudo tee "$d/MOTIVO" >/dev/null
  ok "backup in $d"
}

# validate <file conf> : compila (in una cartella temporanea) i file di sistema
# + il nostro, e rilegge le chiavi. Ritorna 1 se qualcosa non va.
validate() {
  local tmp f rc=0
  tmp="$(mktemp -d)"
  mkdir "$tmp/d"
  for f in "$GDM_DCONF_DIR"/*; do
    [[ -f "$f" && "$(basename "$f")" != 95-famiglia-login ]] && cp -L "$f" "$tmp/d/"
  done
  cp "$1" "$tmp/d/95-famiglia-login"
  if ! dconf compile "$tmp/db" "$tmp/d" 2>"$tmp/err"; then
    err "dconf compile fallito: $(cat "$tmp/err")"; rc=1
  else
    printf 'file-db:%s\n' "$tmp/db" > "$tmp/profile"
    local got
    got="$(DCONF_PROFILE="$tmp/profile" gsettings get com.ubuntu.login-screen background-picture-uri 2>&1)"
    if [[ "$got" != "'file://$BG'" ]]; then
      err "rilettura della configurazione: atteso 'file://$BG', letto $got"; rc=1
    fi
    got="$(DCONF_PROFILE="$tmp/profile" gsettings get org.gnome.shell enabled-extensions 2>&1)"
    if [[ "$got" != "['$LOGIN_EXT_UUID']" ]]; then
      err "rilettura della configurazione: estensioni attese ['$LOGIN_EXT_UUID'], lette $got"; rc=1
    fi
  fi
  rm -rf "$tmp"
  return $rc
}

apply_famiglia() {
  apt_install imagemagick
  local tmp scheme=default; tmp="$(mktemp -d)"
  [[ "$THEME" == dark || "$THEME" == oled ]] && scheme=prefer-dark
  # 1. sfondo sfocato e scurito, leggibile da GDM
  magick "$DOTFILES_DIR/assets/wallpapers/$LOCK_WALLPAPER" -resize 2560x -blur "$BLUR" \
    -modulate "$BRIGHTNESS" -quality 90 -strip "$tmp/login.jpg"
  # 2. configurazione (tema dei cursori solo se c'è: 04-look.sh lo installa)
  local cursor_line=""
  if [[ -f "$CURSOR_SRC/index.theme" || -f "$CURSOR_DIR/index.theme" ]]; then
    cursor_line="cursor-theme='$CURSOR_THEME'"
  else
    warn "cursori $CURSOR_THEME non installati (step 04): il login usa i cursori di sistema"
  fi
  cat > "$tmp/conf" <<EOF
# dotfiles-famiglia (scripts/05-login.sh): schermata di login curata.
# Ripristino: scripts/restore-gdm.sh (o: sudo rm $LINK $CONF && sudo /usr/share/gdm/generate-config)
[com/ubuntu/login-screen]
background-picture-uri='file://$BG'
background-size='cover'
background-repeat='no-repeat'
background-color='#1f3f7d'

[org/gnome/login-screen]
logo=''

[org/gnome/desktop/interface]
font-name='Inter 11'
color-scheme='$scheme'
clock-format='24h'
text-scaling-factor=$TEXT_SCALE
cursor-size=$CURSOR_SIZE
${cursor_line}

[org/gnome/shell]
enabled-extensions=['$LOGIN_EXT_UUID']
disable-user-extensions=false
EOF
  if ! validate "$tmp/conf"; then
    rm -rf "$tmp"
    err "configurazione GDM non valida: niente installato, GDM invariato"
    return 1
  fi
  ok "configurazione GDM validata (compilata e riletta con i file di sistema)"

  local changed=0
  # 3. estensione dell'orologio grande, per tutto il sistema (GDM non legge le
  #    estensioni degli utenti). Se manca o è cambiata, si ricopia.
  local src="$DOTFILES_DIR/extensions/$LOGIN_EXT_UUID"
  if [[ -d $LOGIN_EXT_DIR ]] && diff -rq "$src" "$LOGIN_EXT_DIR" >/dev/null 2>&1; then
    skip "estensione $LOGIN_EXT_UUID già installata e identica alla repo"
  else
    sudo rm -rf "$LOGIN_EXT_DIR"
    sudo install -d -m 0755 "$LOGIN_EXT_DIR"
    sudo install -m 0644 "$src"/* "$LOGIN_EXT_DIR/"
    ok "estensione $LOGIN_EXT_UUID installata in $LOGIN_EXT_DIR"
  fi
  # 3b. cursori per tutto il sistema
  if [[ -f "$CURSOR_SRC/index.theme" ]]; then
    if [[ -d $CURSOR_DIR ]] && diff -rq "$CURSOR_SRC" "$CURSOR_DIR" >/dev/null 2>&1; then
      skip "cursori $CURSOR_THEME già in $CURSOR_DIR"
    else
      sudo rm -rf "$CURSOR_DIR"
      sudo cp -r --no-preserve=ownership "$CURSOR_SRC" "$CURSOR_DIR"
      sudo chmod -R u=rwX,go=rX "$CURSOR_DIR"
      ok "cursori $CURSOR_THEME copiati in $CURSOR_DIR (per il login)"
    fi
  fi
  if [[ -L $LINK && "$(readlink "$LINK")" == "$CONF" ]] && sudo cmp -s "$tmp/conf" "$CONF" && sudo cmp -s "$tmp/login.jpg" "$BG"; then
    skip "login GDM già configurato"
  else
    backup "prima di applicare LOGIN_STYLE=famiglia"
    sudo install -d -m 0755 "$BG_DIR"
    sudo install -m 0644 "$tmp/login.jpg" "$BG"
    sudo install -m 0644 "$tmp/conf" "$CONF"
    sudo ln -sfn "$CONF" "$LINK"
    changed=1
    ok "installati $CONF, $LINK, $BG"
  fi
  rm -rf "$tmp"

  if (( changed )) || [[ ! -f $COMPILED ]] || [[ $COMPILED -ot $CONF ]]; then
    sudo /usr/share/gdm/generate-config
    ok "configurazione di GDM ricompilata (vale dal prossimo login/logout)"
  fi
  # verifica sul database vero di GDM
  local prof got; prof="$(mktemp)"
  printf 'file-db:%s\n' "$COMPILED" > "$prof"
  local ext
  got="$(DCONF_PROFILE="$prof" gsettings get com.ubuntu.login-screen background-picture-uri 2>&1 || true)"
  ext="$(DCONF_PROFILE="$prof" gsettings get org.gnome.shell enabled-extensions 2>&1 || true)"
  rm -f "$prof"
  if [[ "$got" == "'file://$BG'" && "$ext" == "['$LOGIN_EXT_UUID']" ]]; then
    ok "GDM legge lo sfondo: $got; estensioni: $ext"
  else
    err "GDM non legge la configurazione attesa (sfondo: $got, estensioni: $ext). Ripristino: scripts/restore-gdm.sh"
    return 1
  fi
  record OK "Login GDM" "$LOCK_WALLPAPER sfocato, Inter, tema $THEME, testo x$TEXT_SCALE, puntatore $CURSOR_THEME $CURSOR_SIZE px, data e ora grandi in alto, senza logo; ripristino: scripts/restore-gdm.sh"
}

configure_gdm() {
  if ! gdm_present; then
    record SKIP "Login GDM" "GDM (gdm3) non trovato"
    return 0
  fi
  if [[ "$LOGIN_STYLE" == famiglia ]]; then
    apply_famiglia
  elif [[ -e $LINK || -e $CONF || -e $BG || -e $LOGIN_EXT_DIR || -e $CURSOR_DIR ]]; then
    bash "$DOTFILES_DIR/scripts/restore-gdm.sh"
    record OK "Login GDM" "LOGIN_STYLE=default: configurazione tolta (restore-gdm.sh)"
  else
    skip "login GDM già quello predefinito"
    record SKIP "Login GDM" "LOGIN_STYLE=default"
  fi
}

step "Schermata di login (GDM)" configure_gdm
exit $(( ${STEP_FAILURES:-0} > 0 ))
