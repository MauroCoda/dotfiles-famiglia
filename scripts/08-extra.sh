#!/usr/bin/env bash
# Programmi extra, opzionali: Spotify, Discord, Claude Desktop, Claude Code, Steam,
# VLC, Telegram, Signal, Bitwarden, VS Code, OBS Studio, GIMP. Nessuno di default.
#
# - Installa lo strumento famiglia-programmi-extra (scripts/tools/) in
#   /usr/local/lib/famiglia/ e l'app "Programmi extra" nella griglia delle app,
#   per sceglierli anche dopo, con una finestra a spunte.
# - Alla fine del setup (è l'ultimo step): EXTRA_APPS=chiedi mostra la finestra,
#   EXTRA_APPS="spotify discord" li installa senza finestra (installazioni
#   automatiche), EXTRA_APPS="" non installa nulla.
# Già installati = lasciati come sono: lo step si può rilanciare.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

EXTRA_APPS="${EXTRA_APPS-chiedi}"
TOOL_SRC="$DOTFILES_DIR/scripts/tools/famiglia-programmi-extra"
TOOL=/usr/local/lib/famiglia/famiglia-programmi-extra
DESKTOP=/usr/local/share/applications/famiglia-programmi-extra.desktop

install_tool() {
  local changed=0
  install_file_if_changed "$TOOL" 0755 < "$TOOL_SRC" && changed=1
  install_file_if_changed "$DESKTOP" 0644 <<D && changed=1
[Desktop Entry]
Type=Application
Name=Programmi extra
Comment=Aggiungi altri programmi: Spotify, VLC, Telegram, GIMP e altri
Exec=$TOOL
Icon=system-software-install
Terminal=false
Categories=System;PackageManager;
Keywords=programmi;app;installa;extra;
StartupNotify=true
D
  if (( changed )); then
    sudo update-desktop-database -q /usr/local/share/applications 2>/dev/null || true
    ok "Programmi extra: $TOOL e app nella griglia"
  else
    skip "Programmi extra già pronto"
  fi
  record OK "Programmi extra" "app nella griglia ($TOOL)"
}

choose_extra() {
  case "$EXTRA_APPS" in
    "")
      skip "EXTRA_APPS vuota: nessun programma extra"
      record SKIP "Programmi extra: scelta" "EXTRA_APPS vuota" ;;
    chiedi)
      if [[ -z "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]]; then
        skip "nessuna sessione grafica: la finestra si apre dall'app \"Programmi extra\""
        record SKIP "Programmi extra: scelta" "senza sessione grafica"
        return 0
      fi
      log "Finestra \"Programmi extra\": scegli e premi Installa (o Chiudi)"
      "$TOOL" || true
      record OK "Programmi extra: scelta" "finestra mostrata; installati ora: $("$TOOL" --stato | awk -F'\t' '$2 == "si" {printf "%s ", $3}')" ;;
    *)
      log "Programmi extra da EXTRA_APPS: $EXTRA_APPS"
      # shellcheck disable=SC2086
      if "$TOOL" --installa $EXTRA_APPS; then
        record OK "Programmi extra: scelta" "$EXTRA_APPS"
      else
        warn "qualche programma extra non installato (dettagli in /var/log/famiglia-programmi-extra.log)"
        return 1
      fi ;;
  esac
}

step "Programmi extra: app" install_tool
step "Programmi extra: scelta" choose_extra
exit $(( ${STEP_FAILURES:-0} > 0 ))
