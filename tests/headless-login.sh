#!/usr/bin/env bash
# tests/headless-login.sh OUTDIR [EXT_DIR...] : prova della schermata di LOGIN (GDM)
# in una gnome-shell headless ISOLATA avviata con --mode=gdm, in italiano.
# Carica le estensioni indicate (per esempio extensions/login@dotfiles-famiglia) più
# un'estensione di prova creata qui al volo che, dall'interno della shell (nel login
# GNOME vieta lo screenshot via D-Bus):
#   - dopo 5 s mostra la lista utenti (_showUserList), come fa GDM;
#   - dopo 7 s scrive nel log lo stato di estensioni e pulsanti e salva OUTDIR/login.png.
# Senza EXT_DIR: la schermata di GNOME com'è (per il confronto "prima").
# Limiti: senza il demone GDM mancano sfondo e configurazione dconf del login, e la
# lista utenti può restare vuota; per orologio e pulsanti basta.
# Uscita: OUTDIR/login.png, OUTDIR/shell.log, righe "PROVA:" stampate a schermo.
set -uo pipefail
OUT="$1"; shift
mkdir -p "$OUT"
T="$(mktemp -d -t famiglia-login.XXXXXX)"
mkdir -p "$T/data/gnome-shell/extensions" "$T/config" "$T/home" "$T/cache"
uuids=()
for e in "$@"; do
  cp -r "$e" "$T/data/gnome-shell/extensions/"
  uuids+=("$(basename "$e")")
done

F="$T/data/gnome-shell/extensions/prova-login@test"
mkdir -p "$F"
cat > "$F/metadata.json" <<'EOF'
{"uuid": "prova-login@test", "name": "prova del login", "description": "solo per tests/headless-login.sh", "shell-version": ["50"], "session-modes": ["gdm"], "version": 1}
EOF
cat > "$F/extension.js" <<'EOF'
import GLib from 'gi://GLib';
import Gio from 'gi://Gio';
import Shell from 'gi://Shell';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
export default class ProvaLogin {
    enable() {
        const later = (ms, fn) => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms, () => { fn(); return GLib.SOURCE_REMOVE; });
        later(5000, () => {
            try { Main.screenShield?._dialog?._showUserList(); } catch (e) { console.log(`PROVA: _showUserList: ${e}`); }
        });
        later(7000, () => {
            const d = Main.screenShield?._dialog;
            const st = Main.extensionManager.getUuids().filter(u => u !== 'prova-login@test')
                .map(u => `${u}=${Main.extensionManager.lookup(u)?.state}`).join(' ');
            console.log(`PROVA: estensioni ${st || 'nessuna'}; orologio della barra visibile=${Main.panel.statusArea.dateMenu?.container.visible}; lista utenti visibile=${d?._userSelectionBox?.visible}; "Non elencato?" visibile=${d?._notListedButton?.visible}`);
            const out = Gio.File.new_for_path(GLib.getenv('PROVA_OUT')).replace(null, false, 0, null);
            new Shell.Screenshot().screenshot(false, out, () => out.close(null));
        });
    }
    disable() {}
}
EOF
uuids+=("prova-login@test")
list="$(printf "'%s'," "${uuids[@]}")"; list="[${list%,}]"

WD="wl-login-$$"
setsid env HOME="$T/home" XDG_DATA_HOME="$T/data" XDG_CONFIG_HOME="$T/config" XDG_CACHE_HOME="$T/cache" \
  LANG=it_CH.UTF-8 LANGUAGE=it_CH:it LC_ALL= LC_TIME=it_CH.UTF-8 PROVA_OUT="$OUT/login.png" \
  dbus-run-session -- bash -c '
  echo "$DBUS_SESSION_BUS_ADDRESS" > "$1/addr"
  gsettings set org.gnome.shell enabled-extensions "$3"
  gsettings set org.gnome.shell disable-user-extensions false
  gsettings set org.gnome.desktop.interface text-scaling-factor 1.25
  gsettings set org.gnome.desktop.interface clock-format 24h
  exec gnome-shell --headless --mode=gdm --virtual-monitor 1920x1080 --wayland-display "$2"
' _ "$T" "$WD" "$list" > "$T/shell.log" 2>&1 &

sleep 14
if [[ -f "$T/addr" ]]; then
  a="$(cat "$T/addr")"
  for p in $(pgrep -u "$(id -u)"); do
    grep -qa "DBUS_SESSION_BUS_ADDRESS=$a" "/proc/$p/environ" 2>/dev/null && kill -KILL "$p" 2>/dev/null
  done
fi
sleep 0.5
grep -a "PROVA:" "$T/shell.log" | sed 's/.*PROVA:/PROVA:/'
grep -a "JS ERROR" "$T/shell.log" | grep -v "solo prima dell'accesso\|only be called before" | head -5
cp "$T/shell.log" "$OUT/shell.log"
rm -rf "$T"
