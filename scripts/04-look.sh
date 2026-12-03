#!/usr/bin/env bash
# Aspetto stile macOS ma semplice: temi WhiteSur (chiaro o scuro), font Inter,
# testi e puntatore più grandi, dock in basso con ingrandimento, notch con
# data/ora/meteo, animazioni morbide ma sobrie, sfondo, schermata di blocco.
# Nessuna funzione da esperto: niente scorciatoie nuove, niente terminale
# personalizzato, menu rapido di GNOME, scrivanie dinamiche (o una sola: WORKSPACES).
# Tutto per l'utente corrente (~/.themes, ~/.local/share), nulla in /usr
# tranne i pacchetti apt. Le opzioni sono in cima a setup.sh.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

THEME="${THEME:-light}"
NOTCH_MEDIA="${NOTCH_MEDIA:-yes}"
WORKSPACES="${WORKSPACES:-dynamic}"
NOTCH_SLIDERS="${NOTCH_SLIDERS:-yes}"
TEXT_SCALE="${TEXT_SCALE:-1.25}"
CURSOR_SIZE="${CURSOR_SIZE:-48}"
DOCK_ICON_SIZE="${DOCK_ICON_SIZE:-40}"
NOTCH="${NOTCH:-yes}"
DESKTOP_WIDGETS="${DESKTOP_WIDGETS:-yes}"
WEATHER_LOCATION="${WEATHER_LOCATION:-Lugano}"
WINDOW_ANIMATION_MS="${WINDOW_ANIMATION_MS:-250}"
MENU_ANIMATION_MS="${MENU_ANIMATION_MS:-200}"
LOGIN_STYLE="${LOGIN_STYLE:-famiglia}"
PREFLIGHT="${PREFLIGHT:-yes}"
DOCK_FAVORITES="${DOCK_FAVORITES-google-chrome.desktop firefox_firefox.desktop famiglia-whatsapp.desktop famiglia-youtube.desktop famiglia-onedrive.desktop org.gnome.Calendar.desktop onlyoffice-desktopeditors_onlyoffice-desktopeditors.desktop org.gnome.Nautilus.desktop org.gnome.Settings.desktop}"
WALLPAPER_DIR="$HOME/.local/share/backgrounds/famiglia"

SRC_DIR="$STATE_DIR/src"
EXT_DIR="$HOME/.local/share/gnome-shell/extensions"
DOCK_UUID=ubuntu-dock@ubuntu.com
DOCK_SCHEMA=org.gnome.shell.extensions.dash-to-dock
# Dash2Dock Animated, il dock di prima: tolto (crash di gnome-shell al logout)
OLD_DOCK_UUID=dash2dock-lite@icedman.github.com
TWEAKS_UUID=famiglia@dotfiles-famiglia
# Fondo del dock: bianco velato col chiaro (i puntini della griglia app restano
# leggibili), grafite velato con lo scuro. Colore e opacità come li vuole Ubuntu Dock.
DOCK_COLOR_LIGHT='#ffffff'; DOCK_OPACITY_LIGHT=0.45
DOCK_COLOR_DARK='#1c1c21'; DOCK_OPACITY_DARK=0.55
LOCK_UUID=lockscreen@dotfiles-famiglia
# Estensioni da attivare / da togliere in questo giro, e firma dell'ultimo
# insieme che ha superato la prova in headless (vedi activate_extensions).
WANTED_FILE="$STATE_DIR/extensions.wanted"
DROPPED_FILE="$STATE_DIR/extensions.dropped"
PREFLIGHT_STAMP="$STATE_DIR/extensions.preflight-ok"
: > "$WANTED_FILE"; : > "$DROPPED_FILE"
SHELL_MAJOR="$(gnome-shell --version | awk '{print $3}' | cut -d. -f1)"

# Stili (Famiglia Tweaks, styles.js): light = Chiaro, dark = Scuro, oled = Scuro
# con nero puro. GTK_THEME = tema della shell; GTK3_THEME = tema delle app GTK3.
case "$THEME" in
  light)      GTK_THEME=WhiteSur-Light; ICON_THEME=WhiteSur-light; COLOR_SCHEME=default;     WS_COLOR=light ;;
  dark|oled)   GTK_THEME=WhiteSur-Dark;  ICON_THEME=WhiteSur-dark;  COLOR_SCHEME=prefer-dark; WS_COLOR=dark ;;
  *) err "THEME deve essere light, dark o oled (è '$THEME')"; exit 1 ;;
esac
OLED_GTK3=WhiteSur-Dark-OLED
GTK3_THEME="$GTK_THEME"; [[ "$THEME" == oled ]] && GTK3_THEME="$OLED_GTK3"

if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
  err "Nessuna sessione utente D-Bus: lancia 04-look.sh dall'interno di una sessione GNOME."
  exit 1
fi

# ---------- helper ----------

# git_sync <repo> : clona o aggiorna github.com/vinceliuice/<repo> e stampa il commit
git_sync() {
  local repo="$1" dir="$SRC_DIR/$1"
  if [[ -d "$dir/.git" ]]; then
    git -C "$dir" fetch -q --depth 1 origin HEAD
    git -C "$dir" reset -q --hard FETCH_HEAD
  else
    mkdir -p "$SRC_DIR"
    git clone -q --depth 1 "https://github.com/vinceliuice/$repo.git" "$dir"
  fi
  git -C "$dir" rev-parse --short HEAD
}

# already_built <nome> <chiave> : vero se l'ultima installazione riuscita ha la
# stessa chiave (commit + opzioni). mark_built la registra.
already_built() { [[ -f "$STATE_DIR/$1.built" && "$(cat "$STATE_DIR/$1.built")" == "$2" ]]; }
mark_built()    { printf '%s' "$2" > "$STATE_DIR/$1.built"; }

# ---------- temi ----------

install_deps() {
  # sassc/glib-compile-resources/xmllint servono all'installer WhiteSur: se
  # mancano, l'installer prova a gestirli da solo (anche cancellando le liste
  # apt), quindi li forniamo prima noi. fonts-inter: font Inter (archivio Ubuntu).
  apt_install git sassc libglib2.0-dev-bin libxml2-utils fonts-inter
  record OK "Font Inter" "apt Ubuntu (fonts-inter)"
}

install_gtk_theme() {
  # Entrambe le varianti: la shell passa da una all'altra quando l'utente sceglie
  # "Stile scuro" (Famiglia Tweaks, theme-follow). Due passate: l'installer
  # ordina i colori (Dark prima di Light) e -l (libadwaita, ~/.config/gtk-4.0)
  # userebbe sempre il primo; così l'altra variante va senza -l e quella scelta
  # per ultima, con -l.
  local other=dark; [[ "$WS_COLOR" == dark ]] && other=light
  local rev opts=(-c "$WS_COLOR" -o normal -l) opts_other=(-c "$other" -o normal)
  rev="$(git_sync WhiteSur-gtk-theme)"
  if already_built gtk-theme "$rev ${opts_other[*]} + ${opts[*]}" &&
     [[ -d "$HOME/.themes/WhiteSur-Light" && -d "$HOME/.themes/WhiteSur-Dark" ]]; then
    skip "WhiteSur GTK già installato (commit $rev)"
  else
    log "Installo WhiteSur GTK/shell ($other, poi $WS_COLOR con libadwaita; commit $rev)"
    (cd "$SRC_DIR/WhiteSur-gtk-theme" && ./install.sh "${opts_other[@]}" && ./install.sh "${opts[@]}")
    mark_built gtk-theme "$rev ${opts_other[*]} + ${opts[*]}"
    ok "WhiteSur GTK installato in ~/.themes (Light e Dark)"
  fi
  record OK "Tema WhiteSur GTK + shell" "git vinceliuice/WhiteSur-gtk-theme@$rev ($WS_COLOR, più $other per la shell)"
}

install_icon_theme() {
  local rev
  rev="$(git_sync WhiteSur-icon-theme)"
  if already_built icon-theme "$rev" && [[ -d "$HOME/.local/share/icons/$ICON_THEME" ]]; then
    skip "Icone WhiteSur già installate (commit $rev)"
  else
    log "Installo icone WhiteSur (commit $rev)"
    (cd "$SRC_DIR/WhiteSur-icon-theme" && ./install.sh)
    mark_built icon-theme "$rev"
    ok "Icone WhiteSur installate in ~/.local/share/icons"
  fi
  record OK "Icone WhiteSur" "git vinceliuice/WhiteSur-icon-theme@$rev"
}

install_cursor_theme() {
  local rev
  rev="$(git_sync WhiteSur-cursors)"
  if already_built cursors "$rev" && [[ -d "$HOME/.local/share/icons/WhiteSur-cursors" ]]; then
    skip "Cursori WhiteSur già installati (commit $rev)"
  else
    log "Installo cursori WhiteSur (commit $rev)"
    (cd "$SRC_DIR/WhiteSur-cursors" && ./install.sh)
    mark_built cursors "$rev"
    ok "Cursori WhiteSur installati in ~/.local/share/icons"
  fi
  record OK "Cursori WhiteSur" "git vinceliuice/WhiteSur-cursors@$rev"
}

# ---------- estensioni ----------

# want_extension <uuid> : da attivare. L'attivazione vera avviene nello step
# finale (activate_extensions) dopo la prova in una gnome-shell headless.
want_extension() {
  gsettings_list remove org.gnome.shell disabled-extensions "$1"
  grep -qxF "$1" "$WANTED_FILE" || echo "$1" >> "$WANTED_FILE"
}

# disable_extension <uuid> <nome> : la toglie da enabled-extensions (non la disinstalla)
disable_extension() {
  echo "$1" >> "$DROPPED_FILE"
  sed -i "\|^$1\$|d" "$WANTED_FILE"
  if gsettings get org.gnome.shell enabled-extensions | grep -qF "'$1'"; then
    gsettings_list remove org.gnome.shell enabled-extensions "$1"
    gnome-extensions disable "$1" 2>/dev/null || true
    ok "$2 disattivata"
  else
    skip "$2 non attiva"
  fi
}

# install_extension <uuid> <nome> <alternativa se incompatibile>
# Scarica da extensions.gnome.org la versione dichiarata compatibile con la
# shell in uso. Se non esiste, salta (non forza) e registra l'alternativa.
install_extension() {
  local uuid="$1" name="$2" alt="$3" info meta latest installed
  info="$(curl -fsSL "https://extensions.gnome.org/extension-info/?uuid=$uuid&shell_version=$SHELL_MAJOR")"
  meta="$(python3 -I -c '
import json, sys
d = json.loads(sys.argv[1]); m = d.get("shell_version_map", {}).get(sys.argv[2])
print(m["version"], m["pk"]) if m else print("")' "$info" "$SHELL_MAJOR")"
  if [[ -z "$meta" ]]; then
    warn "$name non dichiara compatibilità con GNOME $SHELL_MAJOR: non installata. Alternativa: $alt"
    record SKIP "$name" "incompatibile con GNOME $SHELL_MAJOR — alternativa: $alt"
    return 0
  fi
  latest="${meta% *}"
  installed="$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1])).get("version",""))' \
    "$EXT_DIR/$uuid/metadata.json" 2>/dev/null || true)"
  if [[ "$installed" == "$latest" ]]; then
    skip "$name già installata (v$installed)"
  else
    log "Installo $name v$latest${installed:+ (era v$installed)}"
    local zip; zip="$(mktemp --suffix=.zip)"
    download "https://extensions.gnome.org/download-extension/$uuid.shell-extension.zip?version_tag=${meta#* }" "$zip"
    gnome-extensions install --force "$zip"
    rm -f "$zip"
    if compgen -G "$EXT_DIR/$uuid/schemas/*.xml" >/dev/null && [[ ! -f "$EXT_DIR/$uuid/schemas/gschemas.compiled" ]]; then
      glib-compile-schemas "$EXT_DIR/$uuid/schemas"
    fi
    ok "$name v$latest installata"
  fi
  want_extension "$uuid"
  record OK "$name" "extensions.gnome.org v$latest (GNOME $SHELL_MAJOR)"
}

# install_local_extension <uuid> <nome> : copia extensions/<uuid> della repo in
# ~/.local/share/gnome-shell/extensions (solo se diversa) e compila gli schemi.
install_local_extension() {
  local uuid="$1" name="$2" src="$DOTFILES_DIR/extensions/$1" dest="$EXT_DIR/$1"
  [[ -f "$src/metadata.json" ]] || { err "manca $src/metadata.json"; return 1; }
  if ! python3 -I -c 'import json,sys; sys.exit(0 if sys.argv[2] in json.load(open(sys.argv[1]))["shell-version"] else 1)' \
      "$src/metadata.json" "$SHELL_MAJOR"; then
    warn "$name non dichiara GNOME $SHELL_MAJOR (vedi $src/metadata.json): non installata"
    record SKIP "$name" "non dichiara GNOME $SHELL_MAJOR"
    return 1
  fi
  if [[ -d "$dest" ]] && diff -rq --exclude=gschemas.compiled "$src" "$dest" >/dev/null 2>&1; then
    skip "$name già installata e identica alla repo"
  else
    mkdir -p "$EXT_DIR"
    rm -rf "$dest"
    cp -r "$src" "$dest"
    ok "$name copiata in $dest"
  fi
  if compgen -G "$dest/schemas/*.xml" >/dev/null && [[ ! -f "$dest/schemas/gschemas.compiled" ]]; then
    glib-compile-schemas "$dest/schemas"
  fi
  want_extension "$uuid"
}

prepare_extensions() {
  if [[ "$(gsettings get org.gnome.shell disable-user-extensions)" == true ]]; then
    warn "La shell ha disattivato tutte le estensioni (di solito dopo un crash): le riattivo solo dopo la prova in headless"
  fi
  skip "nulla da preparare"
}

# Dock: Ubuntu Dock, quello di Ubuntu (pacchetto gnome-shell-ubuntu-extensions,
# provato con la versione di GNOME della release, aggiornato con apt). Fino al
# 2026-12-03 c'era Dash2Dock Animated: faceva cadere gnome-shell al logout (vedi
# REPORT.md); qui lo si toglie dove c'è ancora.
use_ubuntu_dock() {
  if [[ ! -f "/usr/share/gnome-shell/extensions/$DOCK_UUID/metadata.json" ]]; then
    apt_install gnome-shell-ubuntu-extensions
  fi
  # via Dash2Dock: spento, tolto dalla lista e cancellato con le sue impostazioni
  if [[ -d "$EXT_DIR/$OLD_DOCK_UUID" ]] || gsettings get org.gnome.shell enabled-extensions | grep -q "'$OLD_DOCK_UUID'"; then
    gnome-extensions disable "$OLD_DOCK_UUID" 2>/dev/null || true
    gsettings_list remove org.gnome.shell enabled-extensions "$OLD_DOCK_UUID"
    gsettings_list remove org.gnome.shell disabled-extensions "$OLD_DOCK_UUID"
    rm -rf "${EXT_DIR:?}/$OLD_DOCK_UUID"
    dconf reset -f /org/gnome/shell/extensions/dash2dock-lite/
    echo "$OLD_DOCK_UUID" >> "$DROPPED_FILE"
    ok "Dash2Dock Animated disinstallato"
  else
    skip "Dash2Dock Animated non c'è"
  fi
  # Ubuntu Dock attivo: fuori da disabled-extensions (dove lo metteva la versione
  # di prima), dentro enabled-extensions (così lo prova anche la shell headless)
  if gsettings get org.gnome.shell disabled-extensions | grep -q "'$DOCK_UUID'"; then
    gsettings_list remove org.gnome.shell disabled-extensions "$DOCK_UUID"
    ok "Ubuntu Dock riattivato"
  fi
  gsettings_list add org.gnome.shell enabled-extensions "$DOCK_UUID"
  record OK "Ubuntu Dock" "dock di sistema attivo; Dash2Dock Animated tolto"
}

# ---------- nero OLED per le app ----------
# Per lo stile OLED, senza toccare i file di WhiteSur (CSS ripresi dalla repo
# personale di riferimento, themes/oled/):
#   - app GTK3: tema ~/.themes/WhiteSur-Dark-OLED = WhiteSur-Dark + nero; il
#     selettore lo mette in gtk-theme, e le app aperte cambiano subito;
#   - app GTK4/libadwaita: ~/.config/gtk-4.0/famiglia-oled.css = gtk-Dark.css di
#     WhiteSur + nero; con OLED Famiglia Tweaks fa puntare lì gtk-dark.css (le
#     app lo leggono all'apertura).
install_oled_theme() {
  local src="$DOTFILES_DIR/themes/oled" t3="$HOME/.themes/$OLED_GTK3" g4="$HOME/.config/gtk-4.0" tmp
  if [[ ! -f "$HOME/.themes/WhiteSur-Dark/gtk-3.0/gtk.css" ]]; then
    warn "manca WhiteSur-Dark: niente nero OLED per le app"; record SKIP "Nero OLED per le app" "manca WhiteSur-Dark"; return 0
  fi
  tmp="$(mktemp)"
  { echo '/* Ubuntu Famiglia: WhiteSur-Dark + nero OLED (scripts/04-look.sh, da themes/oled/gtk-3.0.css) */'
    echo '@import url("../../WhiteSur-Dark/gtk-3.0/gtk.css");'; echo; cat "$src/gtk-3.0.css"; } > "$tmp"
  install_user_file "$tmp" "$t3/gtk-3.0/gtk.css" 0644 "tema GTK3 $OLED_GTK3"
  printf '[Desktop Entry]\nType=X-GNOME-Metatheme\nName=%s\nComment=WhiteSur-Dark con nero OLED (Ubuntu Famiglia)\n\n[X-GNOME-Metatheme]\nGtkTheme=%s\n' \
    "$OLED_GTK3" "$OLED_GTK3" > "$tmp"
  install_user_file "$tmp" "$t3/index.theme" 0644 "$OLED_GTK3/index.theme"
  if [[ -f "$g4/gtk-Dark.css" ]]; then
    { echo '/* Ubuntu Famiglia: gtk-Dark.css di WhiteSur + nero OLED (scripts/04-look.sh, da themes/oled/gtk-4.0.css) */'
      echo '@import url("gtk-Dark.css");'; echo; cat "$src/gtk-4.0.css"; } > "$tmp"
    install_user_file "$tmp" "$g4/famiglia-oled.css" 0644 "$g4/famiglia-oled.css"
    # con THEME=oled già da ora (poi lo tiene allineato Famiglia Tweaks); mai al
    # posto di un file vero dell'utente
    if [[ -L "$g4/gtk-dark.css" ]]; then
      local want="$g4/gtk-Dark.css"; [[ "$THEME" == oled ]] && want="$g4/famiglia-oled.css"
      if [[ "$(readlink "$g4/gtk-dark.css")" != "$want" ]]; then ln -sfn "$want" "$g4/gtk-dark.css"; ok "gtk-dark.css -> $(basename "$want")"; fi
    fi
  else
    warn "manca $g4/gtk-Dark.css (WhiteSur per libadwaita): app GTK4 senza nero OLED"
  fi
  rm -f "$tmp"
  record OK "Nero OLED per le app" "GTK3 $OLED_GTK3, GTK4 famiglia-oled.css"
}

# ---------- impostazioni ----------

apply_settings() {
  local iface=org.gnome.desktop.interface
  gset $iface color-scheme "$COLOR_SCHEME"
  if [[ -f "$HOME/.themes/$GTK3_THEME/gtk-3.0/gtk.css" ]]; then gset $iface gtk-theme "$GTK3_THEME"
  else gset $iface gtk-theme "$GTK_THEME"; fi
  gset $iface icon-theme "$ICON_THEME"
  gset $iface cursor-theme WhiteSur-cursors
  gset $iface font-name 'Inter 11'
  gset $iface document-font-name 'Inter 11'
  gset org.gnome.desktop.wm.preferences titlebar-font 'Inter Bold 11'
  # pulsanti delle finestre a sinistra come su macOS
  gset org.gnome.desktop.wm.preferences button-layout 'close,minimize,maximize:appmenu'
  # accento blu come macOS (Ubuntu usa l'arancione, che con WhiteSur stona)
  gset $iface accent-color "'blue'"
  # tema della shell (letto da User Themes)
  dset /org/gnome/shell/extensions/user-theme/name "'$GTK_THEME'"
  # Blur my Shell sui menu (calendario, menu rapido) li scurisce con un velo grigio
  # che copre il tema chiaro: "Nessuna notifica" diventa grigio su grigio. Spento.
  dset /org/gnome/shell/extensions/blur-my-shell/popup/blur false
  record OK "Tema" "$THEME: WhiteSur ($GTK_THEME, icone $ICON_THEME, cursori WhiteSur), Inter 11, pulsanti a sinistra"
}

# Testi più grandi (fattore di scala del testo: vale per tutte le app e la
# shell, senza sfocare come la scala dello schermo), puntatore grande, icone di
# File e della scrivania grandi, doppio clic più tollerante.
configure_readability() {
  gset org.gnome.desktop.interface text-scaling-factor "$TEXT_SCALE"
  gset org.gnome.desktop.interface cursor-size "$CURSOR_SIZE"
  gset org.gnome.nautilus.icon-view default-zoom-level "'large'"
  if gsettings list-schemas | grep -qx org.gnome.shell.extensions.ding; then
    gset org.gnome.shell.extensions.ding icon-size "'large'"
  fi
  # 600 ms invece di 400: il doppio clic riesce anche con una mano più lenta
  gset org.gnome.desktop.peripherals.mouse double-click 600
  record OK "Leggibilità" "testo x$TEXT_SCALE, puntatore ${CURSOR_SIZE} px, icone grandi in File e sulla scrivania, doppio clic 600 ms"
}

# Niente sorprese: niente angolo attivo (la panoramica che si apre da sola
# toccando l'angolo in alto a sinistra), all'avvio il desktop e non la panoramica.
# Scrivanie (WORKSPACES):
#   dynamic  come GNOME: se ne aggiunge una quando l'ultima si riempie, quelle
#            vuote spariscono; al cambio di scrivania il popup di GNOME
#   single   una sola scrivania (niente finestre "perse" su un'altra), nessun popup
configure_simple() {
  gset org.gnome.desktop.interface enable-hot-corners false
  local jp=/org/gnome/shell/extensions/just-perfection what
  if [[ "$WORKSPACES" == single ]]; then
    gset org.gnome.mutter dynamic-workspaces false
    gset org.gnome.desktop.wm.preferences num-workspaces 1
    dset $jp/workspace-popup false
    what="una sola scrivania"
  else
    gset org.gnome.mutter dynamic-workspaces true
    # con le scrivanie dinamiche num-workspaces non conta: torna al valore di GNOME
    dreset /org/gnome/desktop/wm/preferences/num-workspaces
    dreset $jp/workspace-popup
    what="scrivanie dinamiche"
  fi
  # Just Perfection: al login il desktop (non la panoramica)
  dset $jp/startup-status 0
  record OK "Semplicità" "niente angolo attivo, $what, desktop all'avvio"
}

# Ubuntu Dock: in basso, staccato dai bordi, icone da DOCK_ICON_SIZE px fisse
# (senza ingrandimento), si nasconde solo quando una finestra lo copre, puntini
# sotto le app aperte, cestino in fondo, niente dischi. Forma e ombre: CSS di
# Famiglia Tweaks (stylesheet.css); colore del fondo: qui e in theme-follow.
# Ricomparsa: appena il mouse tocca il bordo in basso (0,15 s), senza "pressione".
# Con require-pressure-to-show il dock esce solo spingendo il mouse contro una
# barriera, che conta il movimento relativo: via RDP o in una VM il puntatore
# arriva in posizione assoluta, la pressione non si accumula e il dock sopra una
# finestra massimizzata non tornava più. Senza pressione Ubuntu Dock controlla
# il bordo (dwell) e, con autohide-in-fullscreen false, non esce sopra le
# finestre a schermo intero (F11, video).
configure_dock() {
  local d=/org/gnome/shell/extensions/dash-to-dock kv
  while read -r kv; do
    [[ -n "$kv" ]] && dset "$d/${kv%% *}" "${kv#* }"
  done <<UDOCK
dock-position 'BOTTOM'
extend-height false
dock-fixed false
autohide true
intellihide true
intellihide-mode 'ALL_WINDOWS'
require-pressure-to-show false
show-delay 0.15
autohide-in-fullscreen false
dash-max-icon-size $DOCK_ICON_SIZE
icon-size-fixed true
show-trash true
show-mounts false
show-show-apps-button true
show-apps-at-top false
running-indicator-style 'DOTS'
apply-custom-theme false
custom-theme-shrink true
transparency-mode 'FIXED'
custom-background-color true
multi-monitor false
disable-overview-on-startup true
UDOCK
  # fondo secondo lo stile scelto (THEME)
  case "$THEME" in
    dark) dset $d/background-color "'$DOCK_COLOR_DARK'"; dset $d/background-opacity "$DOCK_OPACITY_DARK" ;;
    oled) dset $d/background-color "'#000000'"; dset $d/background-opacity 1.0 ;;
    *)    dset $d/background-color "'$DOCK_COLOR_LIGHT'"; dset $d/background-opacity "$DOCK_OPACITY_LIGHT" ;;
  esac
  # Blur my Shell: niente sfocatura sul dock (il fondo velato basta e resta del
  # colore scelto); col notch il pannello resta trasparente.
  dset /org/gnome/shell/extensions/blur-my-shell/dash-to-dock/blur false
  if [[ "$NOTCH" == yes ]]; then dset /org/gnome/shell/extensions/blur-my-shell/panel/blur false
  else dreset /org/gnome/shell/extensions/blur-my-shell/panel/blur; fi
  record OK "Dock" "Ubuntu Dock in basso, icone $DOCK_ICON_SIZE px, cestino, senza ingrandimento"
}

# Preferiti del dock: esattamente DOCK_FAVORITES, nell'ordine dato, saltando le
# app non installate (una .desktop che manca lascerebbe un'icona vuota).
configure_favorites() {
  if [[ -z "$DOCK_FAVORITES" ]]; then record SKIP "Dock: preferiti" "DOCK_FAVORITES vuota"; return 0; fi
  local want=() missing=() id d found
  for id in $DOCK_FAVORITES; do
    found=0
    for d in "$HOME/.local/share/applications" /usr/local/share/applications /usr/share/applications /var/lib/snapd/desktop/applications; do
      [[ -f "$d/$id" ]] && { found=1; break; }
    done
    if (( found )); then want+=("$id"); else missing+=("$id"); fi
  done
  local list
  list="$(python3 -I -c 'import sys; print(str(sys.argv[1:]))' "${want[@]}")"
  if [[ "$(gsettings get org.gnome.shell favorite-apps)" == "$list" ]]; then
    skip "preferiti del dock già in ordine"
  else
    gsettings set org.gnome.shell favorite-apps "$list"
    ok "preferiti del dock: ${want[*]}"
  fi
  (( ${#missing[@]} )) && warn "non installate, fuori dal dock: ${missing[*]}"
  record OK "Dock: preferiti" "${#want[@]} app${missing:+; mancano: ${missing[*]}}"
}

# App da esperto arrivate come dipendenze (es. "ImageMagick", il visualizzatore
# di imagemagick): restano installate ma non compaiono nella griglia delle app.
# Copia utente della .desktop con NoDisplay=true (la versione di sistema non si tocca).
EXPERT_APPS="display-im7.q16.desktop display-im6.q16.desktop"
# Rete di sicurezza: dopo un crash di gnome-shell Ubuntu spegne tutte le estensioni
# (org.gnome.Shell-disable-extensions.service). Un drop-in utente sostituisce il
# suo comando con famiglia-estensioni-guardia, che le lascia attive solo se il
# crash è avvenuto mentre la shell si stava già chiudendo (logout, spegnimento).
GUARD_SRC="$DOTFILES_DIR/scripts/tools/famiglia-estensioni-guardia"
GUARD_BIN="$HOME/.local/lib/famiglia/famiglia-estensioni-guardia"
GUARD_DROPIN="$HOME/.config/systemd/user/org.gnome.Shell-disable-extensions.service.d/famiglia.conf"
configure_extensions_guard() {
  local want changed=0
  want="# Ubuntu Famiglia: niente estensioni spente se gnome-shell cade mentre si chiude
[Service]
ExecStart=
ExecStart=$GUARD_BIN"
  if ! cmp -s "$GUARD_SRC" "$GUARD_BIN"; then
    install -D -m 0755 "$GUARD_SRC" "$GUARD_BIN"; changed=1
  fi
  if [[ "$(cat "$GUARD_DROPIN" 2>/dev/null)" != "$want" ]]; then
    mkdir -p "$(dirname "$GUARD_DROPIN")"; printf '%s\n' "$want" > "$GUARD_DROPIN"; changed=1
  fi
  if (( changed )); then
    systemctl --user daemon-reload
    ok "estensioni protette dai crash al logout ($GUARD_DROPIN)"
  else
    skip "protezione delle estensioni già installata"
  fi
  if ! systemctl --user cat org.gnome.Shell-disable-extensions.service 2>/dev/null | grep -qx "ExecStart=$GUARD_BIN"; then
    err "systemd non vede il drop-in di org.gnome.Shell-disable-extensions.service"; return 1
  fi
  # se un crash al logout le ha già spente, si riaccendono
  if [[ "$(gsettings get org.gnome.shell disable-user-extensions)" == true ]]; then
    gsettings set org.gnome.shell disable-user-extensions false
    ok "estensioni riattivate (erano state spente dopo un crash)"
  fi
  record OK "Protezione estensioni" "crash in chiusura: estensioni restano attive; altri crash: spente come Ubuntu"
}

hide_expert_apps() {
  local id src dest hidden=()
  for id in $EXPERT_APPS; do
    src="/usr/share/applications/$id"; dest="$HOME/.local/share/applications/$id"
    [[ -f "$src" ]] || continue
    if [[ -f "$dest" ]] && grep -qx 'NoDisplay=true' "$dest"; then skip "$id già nascosta"
    else
      mkdir -p "$(dirname "$dest")"
      sed '/^NoDisplay=/d; s/^\[Desktop Entry\]$/[Desktop Entry]\nNoDisplay=true/' "$src" > "$dest"
      ok "$id nascosta dalla griglia"
    fi
    hidden+=("$id")
  done
  record OK "Griglia app" "nascoste: ${hidden[*]:-nessuna}"
}

# ---------- estensione della repo: Famiglia Tweaks ----------
configure_tweaks() {
  local p=/org/gnome/shell/extensions/famiglia-tweaks
  install_local_extension "$TWEAKS_UUID" "Famiglia Tweaks" || return 0
  dset $p/menu-animation true
  dset $p/menu-animation-time "$MENU_ANIMATION_MS"
  if (( WINDOW_ANIMATION_MS > 0 )); then
    dset $p/window-animation true
    dset $p/window-animation-time "$WINDOW_ANIMATION_MS"
  else
    dset $p/window-animation false
  fi
  dset $p/shell-animations true
  dset $p/islands-panel "$(gv_bool "$NOTCH")"
  # widget sul desktop in alto a destra, a sinistra della colonna di icone del
  # desktop: le icone (DING) partono dall'angolo in alto a destra
  dset $p/desktop-widgets "$(gv_bool "$DESKTOP_WIDGETS")"
  dset /org/gnome/shell/extensions/ding/start-corner "'top-right'"
  dset $p/notch-weather true
  dset $p/weather-location "'${WEATHER_LOCATION//\'/}'"
  # musica nella notch quando suona qualcosa (copertina, barrette, comandi) e
  # volume/luminosità nella notch al posto dei cursori del menu rapido
  dset $p/notch-music "$(gv_bool "$NOTCH_MEDIA")"
  dset $p/notch-osd "$(gv_bool "$NOTCH_SLIDERS")"
  dset $p/notch-battery true
  dset $p/panel-battery true
  # "Stile scuro" dal menu rapido o da Impostazioni: anche calendario, notifiche,
  # menu rapido, app GTK3 e fondo del dock diventano scuri, subito al clic
  dset $p/shell-theme-light "'WhiteSur-Light'"
  dset $p/shell-theme-dark "'WhiteSur-Dark'"
  dset $p/gtk-theme-light "'WhiteSur-Light'"
  dset $p/gtk-theme-dark "'WhiteSur-Dark'"
  dset $p/dock-color-light "'$DOCK_COLOR_LIGHT'"
  dset $p/dock-color-dark "'$DOCK_COLOR_DARK'"
  dset $p/dock-opacity-light "'$DOCK_OPACITY_LIGHT'"
  dset $p/dock-opacity-dark "'$DOCK_OPACITY_DARK'"
  # stile scelto (selettore nel menu rapido: Chiaro, Scuro, OLED)
  dset $p/style "'$THEME'"
  if [[ -f "$HOME/.themes/$OLED_GTK3/gtk-3.0/gtk.css" ]]; then dset $p/gtk-theme-oled "'$OLED_GTK3'"; fi
  dset $p/theme-follow true
  # chiavi di prima (Dash2Dock, stile Glass), non più nello schema
  local old; for old in dock-minimize-target dock-background-light dock-background-dark glass-mode dock-color-glass dock-opacity-glass; do
    [[ -n "$(dconf read "$p/$old")" ]] && dconf reset "$p/$old"
  done
  record OK "Famiglia Tweaks" "notch=$NOTCH (data, ora, meteo $WEATHER_LOCATION, musica=$NOTCH_MEDIA, volume/luminosità=$NOTCH_SLIDERS, clic = calendario), menu ${MENU_ANIMATION_MS} ms, finestre ${WINDOW_ANIMATION_MS} ms, batteria nella barra, widget sul desktop=$DESKTOP_WIDGETS, stile $THEME (selettore Chiaro/Scuro/OLED nel menu rapido)"
}

# ---------- sfondi e schermata di blocco ----------
install_wallpaper() {   # install_wallpaper <file in assets/wallpapers> -> stampa il percorso installato
  local src="$DOTFILES_DIR/assets/wallpapers/$1" dest="$WALLPAPER_DIR/$1"
  install_user_file "$src" "$dest" 0644 "sfondo $1" >&2
  printf '%s' "$dest"
}

configure_wallpaper() {
  local name file uri b=org.gnome.desktop.background
  name="$(default_wallpaper)"
  file="$(install_wallpaper "$name")"
  uri="file://$file"
  gset $b picture-uri "'$uri'"
  gset $b picture-uri-dark "'$uri'"
  gset $b picture-options "'zoom'"
  # gli altri sfondi della repo, scelti a mano da Impostazioni ▸ Aspetto
  local f
  for f in "$DOTFILES_DIR"/assets/wallpapers/*.jpg; do install_wallpaper "$(basename "$f")" >/dev/null; done
  install_wallpaper_list
  record OK "Sfondo" "$name (gli altri in Impostazioni ▸ Aspetto)"
}

# Elenco per Impostazioni ▸ Aspetto: gli sfondi della repo compaiono tra quelli da scegliere.
install_wallpaper_list() {
  local xml="$HOME/.local/share/gnome-background-properties/famiglia.xml" tmp f n
  tmp="$(mktemp)"
  {
    echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo '<!DOCTYPE wallpapers SYSTEM "gnome-wp-list.dtd">'
    echo '<wallpapers>'
    for f in "$WALLPAPER_DIR"/*.jpg; do
      n="$(basename "$f" .jpg)"
      printf '  <wallpaper deleted="false">\n    <name>Famiglia: %s</name>\n    <filename>%s</filename>\n    <filename-dark>%s</filename-dark>\n    <options>zoom</options>\n  </wallpaper>\n' "${n^}" "$f" "$f"
    done
    echo '</wallpapers>'
  } > "$tmp"
  install_user_file "$tmp" "$xml" 0644 "elenco sfondi per Impostazioni" >&2
  rm -f "$tmp"
}

# Schermata di blocco: estensione della repo lockscreen@dotfiles-famiglia (sfondo
# sfocato e scurito, orologio grande in alto, campo password a pillola).
# In File, tasto destro su un'immagine ▸ Script ▸ "Imposta come sfondo del blocco"
# (scripts/tools/imposta-sfondo-blocco) la cambia senza sudo; l'immagine scelta
# così (in $WALLPAPER_DIR/blocco/) resta anche rilanciando lo step, a meno che
# LOCK_WALLPAPER non sia data esplicitamente.
LOCK_SCRIPT="$HOME/.local/share/nautilus/scripts/Imposta come sfondo del blocco"
configure_lockscreen() {
  local p=/org/gnome/shell/extensions/lockscreen-famiglia
  local bms=/org/gnome/shell/extensions/blur-my-shell/lockscreen/blur
  if [[ "$LOGIN_STYLE" != famiglia ]]; then
    disable_extension "$LOCK_UUID" "Schermata di blocco (Famiglia)"
    [[ -e "$LOCK_SCRIPT" ]] && rm -f "$LOCK_SCRIPT" && ok "tolta la voce \"Imposta come sfondo del blocco\" da File"
    dreset $bms
    record SKIP "Schermata di blocco" "LOGIN_STYLE=$LOGIN_STYLE: quella di Ubuntu"
    return 0
  fi
  install_local_extension "$LOCK_UUID" "Schermata di blocco (Famiglia)" || return 0
  local file cur what
  cur="$(dconf read $p/background-file)"; cur="${cur#\'}"; cur="${cur%\'}"
  if [[ -z "${LOCK_WALLPAPER:-}" && "$cur" == "$WALLPAPER_DIR/blocco/"* && -f "$cur" ]]; then
    skip "sfondo del blocco scelto da File: lasciato ($(basename "$cur"))"
    what="immagine scelta da File"
  else
    file="$(install_wallpaper "$(default_lock_wallpaper)")"
    dset $p/background-file "'$file'"
    what="$(default_lock_wallpaper)"
  fi
  install_user_file "$DOTFILES_DIR/scripts/tools/imposta-sfondo-blocco" "$LOCK_SCRIPT" 0755 \
    "voce di File \"Imposta come sfondo del blocco\""
  # lo sfondo sfocato lo fa l'estensione: il componente di Blur my Shell va spento
  dset $bms false
  # blocco dopo 15 minuti di inattività (non 5: meno sblocchi per chi legge piano)
  gset org.gnome.desktop.session idle-delay "uint32 900"
  record OK "Schermata di blocco" "$what sfocato (in File: tasto destro ▸ Script ▸ Imposta come sfondo del blocco), orologio grande, password a pillola; schermo spento e blocco dopo 15 min"
}

# ---------- attivazione, dopo la prova in headless ----------
# Gli step precedenti installano e "chiedono" (want_extension); qui si calcola
# l'insieme voluto = (già attive − tolte in questo giro) + richieste. Se è
# cambiato, o se la shell ha spento le estensioni dopo un crash, lo si prova in
# una gnome-shell headless (scripts/preflight-shell.sh). Si attiva solo ciò che
# supera la prova; il resto resta installato ma disattivato, e viene segnalato.

# ext_signature <uuid...> : uuid + versione (per le estensioni della repo anche
# l'impronta dei file, così una modifica al codice fa ripetere la prova), ordinate
ext_signature() {
  local u ver
  for u in "$@"; do
    ver="$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1])).get("version","?"))' "$EXT_DIR/$u/metadata.json" 2>/dev/null || echo '?')"
    if [[ -d "$DOTFILES_DIR/extensions/$u" ]]; then
      ver="$ver+$(find "$DOTFILES_DIR/extensions/$u" -type f ! -name gschemas.compiled -print0 | sort -z | xargs -0 md5sum | md5sum | cut -c1-10)"
    fi
    printf '%s=%s\n' "$u" "$ver"
  done | sort
}

# apply_enabled <uuid...> : scrive enabled-extensions e riaccende le estensioni utente
apply_enabled() {
  local list
  list="$(python3 -I -c 'import sys; print(str(sys.argv[1:]))' "$@")"
  gset org.gnome.shell enabled-extensions "$list"
  gset org.gnome.shell disable-user-extensions false
  local u; for u in "$@"; do gnome-extensions enable "$u" 2>/dev/null || true; done
}

# run_preflight <uuid...> : 0 se l'insieme supera la prova; 2 (non eseguibile) vale come superata, con avviso
run_preflight() {
  local out rc
  out="$(bash "$DOTFILES_DIR/scripts/preflight-shell.sh" -l "$STATE_DIR/preflight-shell.log" "$@" 2>&1)"; rc=$?
  printf '%s\n' "$out" | sed 's/^/      /'
  if (( rc == 2 )); then warn "prova in headless non eseguibile: procedo senza"; return 0; fi
  return $rc
}

in_list() { local x="$1"; shift; printf '%s\n' "$@" | grep -qxF -- "$x"; }

activate_extensions() {
  local current=() wanted=() known_good=() u
  mapfile -t current < <(gsettings get org.gnome.shell enabled-extensions | python3 -I -c 'import ast,sys; s=sys.stdin.read().strip(); print("\n".join(ast.literal_eval(s.removeprefix("@as "))))')
  for u in "${current[@]}"; do [[ -n "$u" ]] || continue; grep -qxF -- "$u" "$DROPPED_FILE" || wanted+=("$u"); done
  while read -r u; do
    [[ -n "$u" && -f "$EXT_DIR/$u/metadata.json" ]] || continue
    in_list "$u" "${wanted[@]}" || wanted+=("$u")
  done < "$WANTED_FILE"
  if (( ${#wanted[@]} == 0 )); then skip "nessuna estensione da attivare"; return 0; fi
  [[ -f "$PREFLIGHT_STAMP" ]] && mapfile -t known_good < <(cut -d= -f1 "$PREFLIGHT_STAMP")

  local sig changed=0
  sig="$(ext_signature "${wanted[@]}")"
  [[ "$(printf '%s\n' "${current[@]}")" == "$(printf '%s\n' "${wanted[@]}")" ]] || changed=1
  [[ "$(gsettings get org.gnome.shell disable-user-extensions)" == false ]] || changed=1
  [[ -f "$PREFLIGHT_STAMP" && "$(cat "$PREFLIGHT_STAMP")" == "$sig" ]] || changed=1

  if [[ "$PREFLIGHT" == no ]]; then
    apply_enabled "${wanted[@]}"
    record OK "Estensioni attive" "${#wanted[@]}, senza prova (PREFLIGHT=no)"
    return 0
  fi
  if (( ! changed )) && [[ "$PREFLIGHT" != always ]]; then
    skip "estensioni invariate e già provate (${#wanted[@]} attive)"
    record OK "Estensioni attive" "${#wanted[@]}, invariate"
    return 0
  fi

  log "Provo ${#wanted[@]} estensioni in una gnome-shell headless (circa un minuto)"
  if run_preflight "${wanted[@]}"; then
    apply_enabled "${wanted[@]}"
    ext_signature "${wanted[@]}" > "$PREFLIGHT_STAMP"
    ok "prova superata: ${#wanted[@]} estensioni attive"
    record OK "Estensioni attive" "${#wanted[@]}, prova in gnome-shell headless superata"
    return 0
  fi

  warn "La prova è fallita: provo le estensioni nuove una alla volta per trovare la responsabile"
  local base=() candidates=() good=() bad=() final=() last_ok=0
  for u in "${wanted[@]}"; do
    if (( ${#known_good[@]} )) && in_list "$u" "${known_good[@]}"; then base+=("$u"); else candidates+=("$u"); fi
  done
  if (( ${#candidates[@]} == 0 )); then candidates=("${wanted[@]}"); base=(); fi
  for u in "${candidates[@]}"; do
    log "── prova: $u"
    if run_preflight "${base[@]}" "${good[@]}" "$u"; then
      good+=("$u"); last_ok=1; ok "$u supera la prova"
    else
      bad+=("$u"); last_ok=0; err "$u fa morire la gnome-shell headless"
      record FAIL "Estensione $u" "fa fallire la prova in headless: lasciata installata ma disattivata (log: $STATE_DIR/preflight-shell.log)"
    fi
  done
  final=("${base[@]}" "${good[@]}")
  if (( ! last_ok )) && (( ${#good[@]} )) && ! run_preflight "${final[@]}"; then
    err "l'insieme delle estensioni buone non supera la prova finale: attivo solo quelle già note come buone"
    final=("${base[@]}")
  fi
  if (( ${#final[@]} )); then
    apply_enabled "${final[@]}"
    ext_signature "${final[@]}" > "$PREFLIGHT_STAMP"
  else
    warn "nessuna estensione supera la prova: lascio tutto disattivato"
  fi
  record OK "Estensioni attive" "${#final[@]} (escluse perché fanno fallire la prova: ${bad[*]})"
  return 1
}

step "Dipendenze temi e font Inter" install_deps
step "Tema WhiteSur GTK" install_gtk_theme
step "Nero OLED per le app" install_oled_theme
step "Icone WhiteSur" install_icon_theme
step "Cursori WhiteSur" install_cursor_theme
step "Preparazione estensioni" prepare_extensions
# User Themes: necessaria per applicare il tema WhiteSur alla shell (pannello, menu).
step "User Themes" install_extension user-theme@gnome-shell-extensions.gcampax.github.com "User Themes" \
  "nessuna: senza, il tema WhiteSur vale solo per le finestre e non per la shell"
step "Ubuntu Dock (al posto di Dash2Dock)" use_ubuntu_dock
step "Blur my Shell" install_extension blur-my-shell@aunetx "Blur my Shell" \
  "nessuna: il tema WhiteSur ha già pannello e menu semitrasparenti"
step "Just Perfection" install_extension just-perfection-desktop@just-perfection "Just Perfection" \
  "nessuna: all'accesso si vedrebbe la panoramica invece del desktop"
step "Tema e font" apply_settings
step "Leggibilità" configure_readability
step "Semplicità" configure_simple
step "Dock" configure_dock
step "Famiglia Tweaks (notch, animazioni)" configure_tweaks
step "Sfondo" configure_wallpaper
step "Schermata di blocco" configure_lockscreen
step "Dock: preferiti" configure_favorites
step "Protezione estensioni (crash al logout)" configure_extensions_guard
step "Griglia app senza strumenti da esperto" hide_expert_apps
step "Attivazione estensioni (prova in gnome-shell headless)" activate_extensions
exit $(( ${STEP_FAILURES:-0} > 0 ))
