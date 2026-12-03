#!/usr/bin/env bash
# preflight-shell.sh [-t SECONDI] [-l FILE_LOG] UUID...
#
# Prova "in vitro" un insieme di estensioni prima di attivarlo nella sessione:
# avvia una seconda gnome-shell headless (bus D-Bus, XDG_DATA_HOME e
# XDG_CONFIG_HOME propri; stesse estensioni installate in ~/.local/share;
# copia del database dconf dell'utente) con le estensioni indicate abilitate,
# controlla che siano tutte ATTIVE, simula clic e tasti con dispositivi
# virtuali (clic su ogni indicatore del pannello, panoramica, scroll,
# trascinamento, dock) e verifica che la shell resti viva.
# La sessione vera non viene toccata.
#
# Isolamento: nella shell di prova non deve partire nulla di vero:
#  - HOME, XDG_DATA_HOME, XDG_CONFIG_HOME, XDG_CACHE_HOME, XDG_STATE_HOME
#    propri, nella cartella temporanea: dalla HOME vera solo temi, icone,
#    font e le estensioni installate (collegamenti);
#  - preflight-helper blocca ogni avvio di app e i processi di browser,
#    OnlyOffice e terminali; i tentativi sono contati nel risultato.
#
# Exit: 0 = ok | 1 = fallito (il motivo è su stdout) | 2 = prova non eseguibile.
set -uo pipefail

DOTFILES_DIR="${DOTFILES_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
HELPER=preflight-helper@dotfiles-famiglia     # abilita unsafe-mode nella shell di prova (per Eval)
SETTLE=8
KEEP_LOG=""        # -l FILE: copia del log della shell di prova (per capire un fallimento)
while getopts "t:l:" opt; do case "$opt" in t) SETTLE="$OPTARG" ;; l) KEEP_LOG="$OPTARG" ;; *) exit 2 ;; esac; done
shift $((OPTIND - 1))
(( $# )) || { echo "uso: $0 [-t secondi] [-l log] UUID..."; exit 2; }
WANTED=("$@")

for c in gnome-shell dbus-run-session gdbus gsettings python3; do
  command -v "$c" >/dev/null || { echo "manca $c"; exit 2; }
done
[[ -f "$DOTFILES_DIR/extensions/$HELPER/metadata.json" ]] || { echo "manca extensions/$HELPER"; exit 2; }

T="$(mktemp -d -t preflight-shell.XXXXXX)"
DATA="$T/data"; CONF="$T/config"; LOG="$T/shell.log"; ADDR="$T/addr"
FAKEHOME="$T/home"
WD="wl-preflight-$$"
EXT_DIR="$HOME/.local/share/gnome-shell/extensions"
mkdir -p "$DATA/gnome-shell/extensions" "$DATA/applications" "$CONF/dconf" "$T/cache" "$T/state" "$FAKEHOME"
for d in icons themes fonts backgrounds; do
  [[ -e "$HOME/.local/share/$d" ]] && ln -s "$HOME/.local/share/$d" "$DATA/$d"
done
# app dell'utente (le app web, per le icone del dock)
for f in "$HOME"/.local/share/applications/*.desktop; do
  [[ -f "$f" ]] && ln -s "$f" "$DATA/applications/"
done
# HOME finta: temi e icone dell'utente (User Themes, cursori), nient'altro
for d in .themes .icons; do
  [[ -e "$HOME/$d" ]] && ln -s "$HOME/$d" "$FAKEHOME/$d"
done
for d in "$EXT_DIR"/*/; do
  [[ -f "$d/metadata.json" ]] && ln -s "${d%/}" "$DATA/gnome-shell/extensions/"
done
ln -s "$DOTFILES_DIR/extensions/$HELPER" "$DATA/gnome-shell/extensions/$HELPER"
[[ -f "$HOME/.config/dconf/user" ]] && cp "$HOME/.config/dconf/user" "$CONF/dconf/user"
MODE="$(pgrep -a -x gnome-shell | grep -o -- '--mode=[a-z]*' | head -1 || true)"

enabled_list="$(printf "'%s', " "${WANTED[@]}" "$HELPER")"; enabled_list="[${enabled_list%, }]"

BUS_PID=
cleanup() {
  local addr="" shell_pid
  [[ -f "$ADDR" ]] && addr="$(cat "$ADDR")"
  # Prima la shell di prova, con SIGKILL, poi il bus. Non SIGTERM: lo
  # smontaggio ordinato di una shell con estensioni può abortire (asserzioni
  # Clutter in disable()), e se invece sparisse prima il bus la shell
  # abortirebbe per la connessione persa; in entrambi i casi apport
  # registrerebbe un falso crash. SIGKILL non produce rapporti.
  if [[ -n "$BUS_PID" ]]; then
    shell_pid="$(pgrep -P "$BUS_PID" -x gnome-shell 2>/dev/null | head -1)"
    [[ -n "$shell_pid" ]] && kill -KILL "$shell_pid" 2>/dev/null
    sleep 0.5
    kill "$BUS_PID" 2>/dev/null
  fi
  # chiude anche i servizi che il bus di prova ha avviato (gvfsd, portali, goa…)
  if [[ -n "$addr" ]]; then
    python3 -I - "$addr" <<'PY'
import os, signal, sys, time
addr = sys.argv[1].encode()
uid = os.getuid()
me = {os.getpid(), os.getppid()}
def victims():
    out = []
    for pid in os.listdir('/proc'):
        if not pid.isdigit() or int(pid) in me:
            continue
        try:
            if os.stat(f'/proc/{pid}').st_uid != uid:
                continue
            env = open(f'/proc/{pid}/environ', 'rb').read()
        except OSError:
            continue
        if b'DBUS_SESSION_BUS_ADDRESS=' + addr in env:
            out.append(int(pid))
    return out
for sig in (signal.SIGTERM, signal.SIGKILL):
    v = victims()
    if not v:
        break
    for p in v:
        try:
            os.kill(p, sig)
        except OSError:
            pass
    time.sleep(1.5)
PY
  fi
  [[ -n "$KEEP_LOG" && -f "$LOG" ]] && cp "$LOG" "$KEEP_LOG"
  rm -rf "$T"
}
trap cleanup EXIT

# Dentro il bus di prova: imposta le estensioni e avvia la shell.
# (gnome-extensions disable mette l'uuid in disabled-extensions, che vince su
#  enabled-extensions: nella copia lo si toglie per le estensioni da provare)
setsid env HOME="$FAKEHOME" \
  XDG_DATA_HOME="$DATA" XDG_CONFIG_HOME="$CONF" XDG_CACHE_HOME="$T/cache" XDG_STATE_HOME="$T/state" \
  dbus-run-session -- bash -c '
  echo "$DBUS_SESSION_BUS_ADDRESS" > "$1"
  gsettings set org.gnome.shell enabled-extensions "$2"
  gsettings set org.gnome.shell disabled-extensions "$(gsettings get org.gnome.shell disabled-extensions | python3 -I -c "
import ast, sys
cur = ast.literal_eval(sys.stdin.read().strip().removeprefix(\"@as \"))
keep = ast.literal_eval(sys.argv[1])
print([u for u in cur if u not in keep])" "$2")"
  gsettings set org.gnome.shell disable-user-extensions false
  exec gnome-shell --headless --virtual-monitor 1600x900 --wayland-display "$3" $4
' _ "$ADDR" "$enabled_list" "$WD" "$MODE" > "$LOG" 2>&1 &
BUS_PID=$!

shell_call() { DBUS_SESSION_BUS_ADDRESS="$(cat "$ADDR")" gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell "$@"; }
alive() {
  kill -0 "$BUS_PID" 2>/dev/null && [[ -f "$ADDR" ]] &&
    shell_call --method org.freedesktop.DBus.Properties.Get org.gnome.Shell ShellVersion >/dev/null 2>&1
}
log_tail() { grep -a -E "Bail out|assertion|crashed|JS ERROR|Extension .* error" "$LOG" | tail -n 4 | cut -c1-220; }

for _ in $(seq 1 60); do
  alive && break
  kill -0 "$BUS_PID" 2>/dev/null || break
  sleep 1
done
if ! alive; then echo "la shell di prova non è partita"; tail -n 8 "$LOG"; exit 1; fi
sleep "$SETTLE"
if ! alive; then echo "la shell di prova è morta entro $SETTLE s dall'avvio"; log_tail; exit 1; fi

ext_state() { shell_call --method org.gnome.Shell.Extensions.GetExtensionInfo "$1" 2>/dev/null | grep -o "'state': <[0-9.]*>" | grep -o '[0-9]*' | head -1; }
ext_error() { shell_call --method org.gnome.Shell.Extensions.GetExtensionInfo "$1" 2>/dev/null | grep -o "'error': <'[^']*'>" | sed "s/'error': <'//; s/'>$//"; }
check_states() {
  local u st fail=0
  for u in "${WANTED[@]}"; do
    st="$(ext_state "$u")"
    if [[ "$st" != 1 ]]; then
      echo "estensione $u: stato ${st:-sconosciuto} (1=attiva, 3=errore, 4=non compatibile, 6=non abilitata); errore: $(ext_error "$u")"
      fail=1
    fi
  done
  return $fail
}
check_states || exit 1

if [[ "$(ext_state "$HELPER")" != 1 ]]; then
  echo "avviso: $HELPER non attivo, salto la simulazione di clic e tasti"
  echo "ok: ${#WANTED[@]} estensioni attive nella shell di prova (senza interazioni)"
  exit 0
fi

# ---- interazioni con dispositivi virtuali ----
DEV='const Clutter = imports.gi.Clutter; const GLib = imports.gi.GLib;
const seat = Clutter.get_default_backend().get_default_seat();
const P = globalThis.__ptr ??= seat.create_virtual_device(Clutter.InputDeviceType.POINTER_DEVICE);
const K = globalThis.__kbd ??= seat.create_virtual_device(Clutter.InputDeviceType.KEYBOARD_DEVICE);
const now = () => GLib.get_monotonic_time();
const later = (ms, fn) => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms, () => { fn(); return GLib.SOURCE_REMOVE; });
const move = (x, y) => P.notify_absolute_motion(now(), x, y);
const click = (x, y, b = Clutter.BUTTON_PRIMARY) => { move(x, y); later(60, () => P.notify_button(now(), b, Clutter.ButtonState.PRESSED)); later(140, () => P.notify_button(now(), b, Clutter.ButtonState.RELEASED)); };
const center = a => { const [x, y] = a.get_transformed_position(); const [w, h] = a.get_transformed_size(); return [x + w / 2, y + h / 2]; };
const key = kv => { K.notify_keyval(now(), kv, Clutter.KeyState.PRESSED); K.notify_keyval(now(), kv, Clutter.KeyState.RELEASED); };
const indicators = () => [...Main.panel._leftBox.get_children(), ...Main.panel._centerBox.get_children(), ...Main.panel._rightBox.get_children()].filter(a => a.visible && a.get_transformed_size()[0] > 0);'
ev() {  # ev <etichetta> <js>
  local label="$1"; shift
  shell_call --method org.gnome.Shell.Eval "$DEV $*" >/dev/null 2>&1
  sleep 1.2
  if ! alive; then echo "la shell di prova è morta dopo: $label"; log_tail; return 1; fi
}
ev "movimenti del puntatore" 'for (let i = 0; i < 20; i++) later(i * 30, () => move(100 + i * 60, 50 + i * 35));' || exit 1
ev "clic sul desktop" 'click(800, 500);' || exit 1
n="$(shell_call --method org.gnome.Shell.Eval "$DEV indicators().length" 2>/dev/null | grep -o "'[0-9]*'" | tr -d "'")"
for i in $(seq 0 $(( ${n:-0} - 1 ))); do
  ev "clic sull'indicatore $((i + 1))/$n del pannello" "const a = indicators()[$i]; if (a) click(...center(a));" || exit 1
  ev "Esc e clic sul desktop" 'key(Clutter.KEY_Escape); later(300, () => click(800, 500));' || exit 1
done
ev "tasto Super (panoramica) e Esc" 'key(Clutter.KEY_Super_L); later(900, () => key(Clutter.KEY_Escape));' || exit 1
ev "Super+A (griglia app) e Esc" 'K.notify_keyval(now(), Clutter.KEY_Super_L, Clutter.KeyState.PRESSED); K.notify_keyval(now(), Clutter.KEY_a, Clutter.KeyState.PRESSED); K.notify_keyval(now(), Clutter.KEY_a, Clutter.KeyState.RELEASED); K.notify_keyval(now(), Clutter.KEY_Super_L, Clutter.KeyState.RELEASED); later(1200, () => key(Clutter.KEY_Escape));' || exit 1
ev "cambio scrivania (Ctrl+Alt+Giù, poi Su)" 'const chord = kv => { K.notify_keyval(now(), Clutter.KEY_Control_L, Clutter.KeyState.PRESSED); K.notify_keyval(now(), Clutter.KEY_Alt_L, Clutter.KeyState.PRESSED); K.notify_keyval(now(), kv, Clutter.KeyState.PRESSED); K.notify_keyval(now(), kv, Clutter.KeyState.RELEASED); K.notify_keyval(now(), Clutter.KEY_Alt_L, Clutter.KeyState.RELEASED); K.notify_keyval(now(), Clutter.KEY_Control_L, Clutter.KeyState.RELEASED); }; chord(Clutter.KEY_Down); later(800, () => chord(Clutter.KEY_Up));' || exit 1
ev "banner di notifica" 'Main.notify("dotfiles", "prova del banner");' || exit 1
ev "mouse sull'orologio (notch) e via" 'const dm = Main.panel.statusArea.dateMenu; move(...center(dm)); later(700, () => move(800, 500));' || exit 1
ev "mouse sulla notch (widget aperto), clic, Esc" 'const dm = Main.panel.statusArea.dateMenu; move(...center(dm)); later(700, () => click(...center(dm))); later(1600, () => key(Clutter.KEY_Escape));' || exit 1
ev "mouse sull'isola di destra e via" 'move(...center(Main.panel._rightBox)); later(600, () => move(800, 500));' || exit 1
ev "campanella sul bordo destro, apri la barra notifiche, Esc" 'const m = Main.layoutManager.primaryMonitor; move(m.x + m.width - 30, m.y + m.height / 2); later(100, () => move(m.x + m.width - 1, m.y + m.height / 2)); later(900, () => click(m.x + m.width - 20, m.y + m.height / 2)); later(1700, () => key(Clutter.KEY_Escape));' || exit 1
ev "scroll sul desktop e sul pannello" 'move(800, 500); for (let i = 0; i < 6; i++) later(i * 50, () => P.notify_discrete_scroll(now(), i % 2 ? Clutter.ScrollDirection.UP : Clutter.ScrollDirection.DOWN, Clutter.ScrollSource.WHEEL)); later(400, () => move(800, 10)); for (let i = 0; i < 4; i++) later(450 + i * 50, () => P.notify_discrete_scroll(now(), Clutter.ScrollDirection.DOWN, Clutter.ScrollSource.WHEEL));' || exit 1
ev "pressione e trascinamento sul pannello" 'move(600, 12); later(50, () => P.notify_button(now(), Clutter.BUTTON_PRIMARY, Clutter.ButtonState.PRESSED)); for (let i = 1; i <= 8; i++) later(50 + i * 30, () => move(600 + i * 20, 12 + i * 15)); later(400, () => P.notify_button(now(), Clutter.BUTTON_PRIMARY, Clutter.ButtonState.RELEASED));' || exit 1
ev "clic destro sul desktop ed Esc" 'click(700, 600, Clutter.BUTTON_SECONDARY); later(600, () => key(Clutter.KEY_Escape));' || exit 1
ev "clic sulla prima icona del dock" 'const d2d = Main.extensionManager.lookup("dash-to-dock@micxgx.gmail.com")?.stateObj?.dockManager?.mainDock; const d2dl = Main.extensionManager.lookup("dash2dock-lite@icedman.github.com")?.stateObj?.docks?.[0]; let icon = d2d?.dash?._box?.get_first_child?.() ?? null; if (!icon && d2dl) { const box = d2dl.dash?._box ?? d2dl.dash?._dashContainer; icon = box?.get_first_child?.() ?? null; } if (icon && icon.mapped) click(...center(icon));' || exit 1
ev "Esc" 'key(Clutter.KEY_Escape);' || exit 1
sleep 4
alive || { echo "la shell di prova è morta durante l'attesa finale"; log_tail; exit 1; }
check_states || exit 1
blocked="$(grep -ac "preflight: bloccato" "$LOG")"
echo "ok: ${#WANTED[@]} estensioni attive nella shell di prova, viva dopo $(( n + 13 )) interazioni simulate${blocked:+ ($blocked avvii di app bloccati)}"
exit 0
