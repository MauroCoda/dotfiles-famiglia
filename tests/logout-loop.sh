#!/usr/bin/env bash
# tests/logout-loop.sh N [ESCLUDI...] : ripete N volte "accesso e uscita" in una
# gnome-shell headless ISOLATA con le estensioni attive dell'utente, e conta come
# si chiude la shell. Serve a riprodurre i crash al logout (segnale 11) dovuti a
# un'estensione: confronta i risultati con e senza (ESCLUDI = uuid da non attivare).
# A ogni giro: avvio, 12 s di sessione (dock animato, overview aperta e chiusa),
# poi SIGTERM alla shell, che si chiude come al logout ("Shutting down GNOME Shell").
# Uscita a schermo, una riga per giro: codice di uscita, segnale, righe "already
# disposed" e "sweeping phase" nel log. Variabile: KEEP_LOGS=cartella (salva i log).
set -uo pipefail
N="${1:-5}"; shift || true
DOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
crash=0
for i in $(seq 1 "$N"); do
  T="$(mktemp -d -t famiglia-logout.XXXXXX)"
  DATA="$T/data"; CONF="$T/config"; FAKEHOME="$T/home"; WD="wl-logout-$$-$i"
  mkdir -p "$DATA/gnome-shell/extensions" "$CONF/dconf" "$T/cache" "$T/state" "$FAKEHOME"
  for d in icons themes fonts backgrounds; do [[ -e "$HOME/.local/share/$d" ]] && ln -s "$HOME/.local/share/$d" "$DATA/$d"; done
  for d in .themes .icons; do [[ -e "$HOME/$d" ]] && ln -s "$HOME/$d" "$FAKEHOME/$d"; done
  for d in "$HOME"/.local/share/gnome-shell/extensions/*/; do [[ -f "$d/metadata.json" ]] && ln -s "${d%/}" "$DATA/gnome-shell/extensions/"; done
  for u in famiglia@dotfiles-famiglia lockscreen@dotfiles-famiglia; do
    rm -f "$DATA/gnome-shell/extensions/$u"
    cp -r "$DOT/extensions/$u" "$DATA/gnome-shell/extensions/"
    [[ -d "$DATA/gnome-shell/extensions/$u/schemas" ]] && glib-compile-schemas "$DATA/gnome-shell/extensions/$u/schemas"
  done
  [[ -f "$HOME/.config/dconf/user" ]] && cp "$HOME/.config/dconf/user" "$CONF/dconf/user"
  list="$(gsettings get org.gnome.shell enabled-extensions | python3 -I -c "
import ast, sys
l = ast.literal_eval(sys.stdin.read().strip().removeprefix('@as '))
print([u for u in l if u not in sys.argv[1:]])" "$@")"
  setsid env HOME="$FAKEHOME" XDG_DATA_HOME="$DATA" XDG_CONFIG_HOME="$CONF" XDG_CACHE_HOME="$T/cache" XDG_STATE_HOME="$T/state" \
    dbus-run-session -- bash -c '
    echo "$DBUS_SESSION_BUS_ADDRESS" > "$1/addr"
    gsettings set org.gnome.shell enabled-extensions "$2"
    gsettings set org.gnome.shell disabled-extensions "[\"ubuntu-dock@ubuntu.com\"]"
    gsettings set org.gnome.shell disable-user-extensions false
    gnome-shell --headless --unsafe-mode --virtual-monitor 1920x1080 --wayland-display "$3" &
    sp=$!; echo $sp > "$1/pid"; wait $sp; echo "rc=$?" > "$1/rc"
  ' _ "$T" "$list" "$WD" > "$T/shell.log" 2>&1 &
  sleep 7
  if [[ -f "$T/addr" ]]; then
    a="$(cat "$T/addr")"
    for js in "Main.overview.show()" "Main.overview.hide()"; do
      DBUS_SESSION_BUS_ADDRESS="$a" gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell \
        --method org.gnome.Shell.Eval "$js" >/dev/null 2>&1; sleep 2.5
    done
  fi
  sleep 1
  sp="$(cat "$T/pid" 2>/dev/null)"
  # come al logout vero: prima si ferma Xwayland ("Connection to xwayland lost"),
  # subito dopo systemd manda SIGTERM alla shell
  if [[ -n "$sp" ]]; then
    xw="$(pgrep -P "$sp" Xwayland | head -1)"; [[ -n "$xw" ]] && kill -TERM "$xw" 2>/dev/null
    sleep 0.01; kill -TERM "$sp" 2>/dev/null
  fi
  for _ in $(seq 1 20); do [[ -f "$T/rc" ]] && break; sleep 0.5; done
  rc="$(cat "$T/rc" 2>/dev/null || echo 'rc=?')"
  sig="$(grep -ao 'crashed with signal [0-9]*' "$T/shell.log" | head -1)"
  [[ -n "$sig" ]] && crash=$((crash + 1))
  printf 'giro %2d: %-7s %-24s disposed=%-3s sweeping=%s\n' "$i" "$rc" "${sig:-chiusura pulita}" \
    "$(grep -ac 'already disposed' "$T/shell.log")" "$(grep -ac 'sweeping phase' "$T/shell.log")"
  [[ -n "${KEEP_LOGS:-}" ]] && mkdir -p "$KEEP_LOGS" && cp "$T/shell.log" "$KEEP_LOGS/giro-$i.log"
  if [[ -f "$T/addr" ]]; then
    a="$(cat "$T/addr")"
    for p in $(pgrep -u "$(id -u)"); do grep -qa "DBUS_SESSION_BUS_ADDRESS=$a" "/proc/$p/environ" 2>/dev/null && kill -KILL "$p" 2>/dev/null; done
  fi
  sleep 0.5; rm -rf "$T"
done
echo "crash: $crash su $N"
