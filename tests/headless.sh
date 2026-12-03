#!/usr/bin/env bash
# tests/headless.sh OUTDIR STEPS : prova in una gnome-shell headless ISOLATA
# (come scripts/preflight-shell.sh) con le estensioni attive dell'utente, ma
# Famiglia Tweaks e la schermata di blocco presi dalla repo (non quelli
# installati). Nessuna app vera può partire: HOME e cartelle XDG proprie,
# preflight-helper che blocca ogni avvio.
#
# Passi (uno per riga): "sleep N", "shot NOME" (screenshot in OUTDIR/NOME.png),
# "host COMANDO" (sul computer, fuori dalla prova), "etichetta::js" (Eval nella
# shell di prova, con gli aiuti di PRE: F(chiave), move/click/key).
# Variabili: TW_KEYS="chiave=valore ..." (famiglia-tweaks), DCONF_SET="path=v;...",
# SIZE=1920x1080 (monitor virtuale), KEEP=1 (tiene la cartella temporanea).
# Uscita: OUTDIR/shell-errors.txt, blocked.txt, shell.log, *.png.
set -uo pipefail
OUT="$1"; STEPS="$2"
DOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER=preflight-helper@dotfiles-famiglia
TW=famiglia@dotfiles-famiglia
LOCK=lockscreen@dotfiles-famiglia
mkdir -p "$OUT"
T="$(mktemp -d -t famiglia-headless.XXXXXX)"
DATA="$T/data"; CONF="$T/config"; ADDR="$T/addr"; WD="wl-headless-$$"; FAKEHOME="$T/home"
mkdir -p "$DATA/gnome-shell/extensions" "$DATA/applications" "$CONF/dconf" "$T/cache" "$T/state" "$FAKEHOME"
for d in icons themes fonts backgrounds gnome-background-properties; do [[ -e "$HOME/.local/share/$d" ]] && ln -s "$HOME/.local/share/$d" "$DATA/$d"; done
for f in "$HOME"/.local/share/applications/*.desktop; do [[ -f "$f" ]] && ln -s "$f" "$DATA/applications/"; done
for d in .themes .icons; do [[ -e "$HOME/$d" ]] && ln -s "$HOME/$d" "$FAKEHOME/$d"; done
for d in "$HOME"/.local/share/gnome-shell/extensions/*/; do [[ -f "$d/metadata.json" ]] && ln -s "${d%/}" "$DATA/gnome-shell/extensions/"; done
for u in "$TW" "$LOCK"; do
  rm -f "$DATA/gnome-shell/extensions/$u"
  cp -r "$DOT/extensions/$u" "$DATA/gnome-shell/extensions/"
  glib-compile-schemas "$DATA/gnome-shell/extensions/$u/schemas"
done
ln -s "$DOT/extensions/$HELPER" "$DATA/gnome-shell/extensions/$HELPER"
[[ -f "$HOME/.config/dconf/user" ]] && cp "$HOME/.config/dconf/user" "$CONF/dconf/user"
echo "$T" > "$OUT/tmpdir"

list="$(gsettings get org.gnome.shell enabled-extensions | python3 -I -c "
import ast, sys
l = ast.literal_eval(sys.stdin.read().strip().removeprefix('@as '))
extra = [u for u in sys.argv[1:] if u not in l]
print([u for u in l if u != '$HELPER'] + extra + ['$HELPER'])" "$TW")"
setsid env HOME="$FAKEHOME" \
  XDG_DATA_HOME="$DATA" XDG_CONFIG_HOME="$CONF" XDG_CACHE_HOME="$T/cache" XDG_STATE_HOME="$T/state" \
  dbus-run-session -- bash -c '
  echo "$DBUS_SESSION_BUS_ADDRESS" > "$1"
  gsettings set org.gnome.shell enabled-extensions "$2"
  gsettings set org.gnome.shell disabled-extensions "[\"ubuntu-dock@ubuntu.com\"]"
  gsettings set org.gnome.shell disable-user-extensions false
  for kv in ${4:-}; do dconf write "/org/gnome/shell/extensions/famiglia-tweaks/${kv%%=*}" "${kv#*=}"; done
  IFS=";" read -ra sets <<< "${5:-}"; for kv in "${sets[@]}"; do [[ -n "$kv" ]] && dconf write "${kv%%=*}" "${kv#*=}"; done
  exec gnome-shell --headless --virtual-monitor "$6" --wayland-display "$3"
' _ "$ADDR" "$list" "$WD" "${TW_KEYS:-}" "${DCONF_SET:-}" "${SIZE:-1920x1080}" > "$T/shell.log" 2>&1 &
BUS=$!
cleanup() {
  local sp a; sp="$(pgrep -P "$BUS" -x gnome-shell | head -1)"; [[ -n "$sp" ]] && kill -KILL "$sp"
  sleep 0.5; kill "$BUS" 2>/dev/null
  if [[ -f "$ADDR" ]]; then a="$(cat "$ADDR")"
    for p in $(pgrep -u "$(id -u)"); do grep -qa "DBUS_SESSION_BUS_ADDRESS=$a" /proc/$p/environ 2>/dev/null && kill -KILL "$p" 2>/dev/null; done
  fi
  grep -aE "JS ERROR|famiglia|lockscreen|Gjs-CRITICAL|CRITICAL|Gjs-WARNING|Extension .* error" "$T/shell.log" | grep -avE "already disposed|NM.Object|cannot open display" | cut -c1-240 | sort | uniq -c | head -40 > "$OUT/shell-errors.txt"
  grep -a "preflight: bloccato" "$T/shell.log" | sed 's/.*preflight: //' | sort | uniq -c > "$OUT/blocked.txt"
  cp "$T/shell.log" "$OUT/shell.log"
  [[ -n "${KEEP:-}" ]] || rm -rf "$T"
}
trap cleanup EXIT
call() { DBUS_SESSION_BUS_ADDRESS="$(cat "$ADDR")" gdbus call --session --dest org.gnome.Shell "$@"; }
ev() { call --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "$1" 2>&1; }
for _ in $(seq 60); do [[ -f "$ADDR" ]] && call --object-path /org/gnome/Shell --method org.freedesktop.DBus.Properties.Get org.gnome.Shell ShellVersion >/dev/null 2>&1 && break; sleep 1; done
sleep 6
echo "Famiglia Tweaks: stato $(ev "Main.extensionManager.lookup('$TW').state")  (1 = attiva)"
PRE='const GLib = imports.gi.GLib; const Shell = imports.gi.Shell; const St = imports.gi.St; const Clutter = imports.gi.Clutter;
const TWX = Main.extensionManager.lookup("famiglia@dotfiles-famiglia").stateObj;
const F = k => TWX?._features?.[k];
const seat = Clutter.get_default_backend().get_default_seat();
const P = globalThis.__ptr ??= seat.create_virtual_device(Clutter.InputDeviceType.POINTER_DEVICE);
const K = globalThis.__kb ??= seat.create_virtual_device(Clutter.InputDeviceType.KEYBOARD_DEVICE);
const now = () => GLib.get_monotonic_time();
const later = (ms, fn) => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms, () => { fn(); return GLib.SOURCE_REMOVE; });
const move = (x, y) => P.notify_absolute_motion(now(), x, y);
const click = (x, y) => { move(x, y); later(60, () => P.notify_button(now(), Clutter.BUTTON_PRIMARY, Clutter.ButtonState.PRESSED)); later(140, () => P.notify_button(now(), Clutter.BUTTON_PRIMARY, Clutter.ButtonState.RELEASED)); };
const center = a => { const [x, y] = a.get_transformed_position(); const [w, h] = a.get_transformed_size(); return [x + w / 2, y + h / 2]; };
const key = (...syms) => { const t = now(); syms.forEach((s, i) => K.notify_keyval(t + i * 10, s, Clutter.KeyState.PRESSED)); [...syms].reverse().forEach((s, i) => K.notify_keyval(t + 100 + i * 10, s, Clutter.KeyState.RELEASED)); };'
while IFS= read -r line; do
  [[ -z "$line" || "$line" == \#* ]] && continue
  case "$line" in
    sleep\ *) sleep "${line#sleep }" ;;
    host\ *) echo "host: $(OUT="$OUT" ADDR="$ADDR" WD="$WD" bash -c "${line#host }" 2>&1 | tail -3 | tr '\n' ' ')" ;;
    shot\ *) call --object-path /org/gnome/Shell/Screenshot --method org.gnome.Shell.Screenshot.Screenshot false false "$OUT/${line#shot }.png" >/dev/null 2>&1; echo "screenshot ${line#shot }" ;;
    *) label="${line%%::*}"; js="${line#*::}"; echo "$label: $(ev "$PRE $js" | sed "s/^(true, '//; s/')$//")" ;;
  esac
done < "$STEPS"
