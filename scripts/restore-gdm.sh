#!/usr/bin/env bash
# restore-gdm.sh — rimette la schermata di login (GDM) com'è di default,
# togliendo tutto ciò che ha aggiunto scripts/05-login.sh: configurazione, sfondo,
# estensione login@dotfiles-famiglia (orologio grande e pulsante "Non elencato?"
# nascosto: tolta l'estensione, il pulsante torna) e cursori WhiteSur di sistema.
#
# Funziona anche da TTY (Ctrl+Alt+F3), senza sessione grafica:
#   sudo bash ~/dotfiles-famiglia/scripts/restore-gdm.sh            (oppure da utente: chiede sudo)
#   sudo bash ~/dotfiles-famiglia/scripts/restore-gdm.sh --restart  (e riavvia GDM subito)
# Non dipende da lib.sh né da altro: solo coreutils e i comandi di GDM.
set -uo pipefail

LINK=/usr/share/gdm/dconf/95-famiglia-login
CONF=/etc/gdm3/famiglia-login.dconf
BG_DIR=/usr/share/backgrounds/famiglia
LOGIN_EXT_DIR=/usr/share/gnome-shell/extensions/login@dotfiles-famiglia
CURSOR_DIR=/usr/share/icons/WhiteSur-cursors
RESTART=no
[[ "${1:-}" == --restart ]] && RESTART=yes

SUDO=""
(( EUID == 0 )) || SUDO=sudo

removed=0
for f in "$LINK" "$CONF" "$BG_DIR/login.jpg"; do
  if [[ -e "$f" || -L "$f" ]]; then
    $SUDO rm -f "$f" && echo "tolto $f" && removed=1
  fi
done
for d in "$LOGIN_EXT_DIR" "$CURSOR_DIR"; do
  if [[ -d "$d" ]]; then
    $SUDO rm -rf "$d" && echo "tolto $d" && removed=1
  fi
done
[[ -d "$BG_DIR" ]] && $SUDO rmdir --ignore-fail-on-non-empty "$BG_DIR" 2>/dev/null

# ricompila la configurazione di GDM senza i nostri file (come fa GDM all'avvio)
if [[ -x /usr/share/gdm/generate-config ]]; then
  if $SUDO /usr/share/gdm/generate-config; then
    echo "configurazione di GDM ricompilata: quella predefinita"
  else
    echo "ATTENZIONE: generate-config è fallito. Controlla i file in /usr/share/gdm/dconf/"
    echo "(devono esserci solo 00-upstream-settings, 90-debian-settings e locks)."
    exit 1
  fi
fi
(( removed )) || echo "niente da togliere: GDM era già quello predefinito"

if [[ $RESTART == yes ]]; then
  echo "riavvio GDM (chiude le sessioni grafiche aperte)"
  $SUDO systemctl restart gdm3
else
  echo "vale dal prossimo logout; per applicarlo subito da TTY: sudo systemctl restart gdm3"
fi
echo "I backup delle modifiche precedenti sono in /var/backups/famiglia-gdm/."
