#!/usr/bin/env bash
# Tranquillità: aggiornamenti automatici e silenziosi, senza richieste all'utente.
#  - apt: unattended-upgrades installa TUTTI gli aggiornamenti (sicurezza e
#    normali di Ubuntu, Google Chrome, Tailscale) ogni giorno, in silenzio, e
#    toglie i kernel vecchi; nessun riavvio automatico.
#  - snap: si aggiornano già da soli (snapd, 4 volte al giorno): niente da fare.
#  - flatpak: timer di sistema giornaliero (flatpak update), se flatpak c'è.
#  - nessuna finestra "Aggiornamenti software", nessun invito a passare alla
#    prossima versione di Ubuntu, nessuna finestra di "errore interno" (apport).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

AUTO_UPDATES="${AUTO_UPDATES:-yes}"
UU_CONF=/etc/apt/apt.conf.d/52famiglia-unattended-upgrades
PERIODIC_CONF=/etc/apt/apt.conf.d/21famiglia-auto-upgrades
FP_SERVICE=/etc/systemd/system/famiglia-flatpak-update.service
FP_TIMER=/etc/systemd/system/famiglia-flatpak-update.timer
AUTOSTART_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"

configure_apt_updates() {
  apt_install unattended-upgrades
  # Le liste di apt sono cumulative: questi Origins si aggiungono a quelli di
  # 50unattended-upgrades del pacchetto (che resta com'è).
  install_file_if_changed "$UU_CONF" 0644 <<'EOF' && ok "$UU_CONF scritto" || skip "$UU_CONF invariato"
// dotfiles-famiglia (scripts/06-updates.sh): aggiornamenti automatici completi e silenziosi.
Unattended-Upgrade::Allowed-Origins {
        "${distro_id}:${distro_codename}-updates";
};
Unattended-Upgrade::Origins-Pattern {
        "origin=Google LLC,archive=stable";
        "origin=Tailscale";
        // programmi extra con repo apt ufficiale (scripts/08-extra.sh), se installati
        "site=downloads.claude.ai";
        "site=updates.signal.org";
        "site=packages.microsoft.com";
};
// file di configurazione modificati a mano: si tengono (nessuna domanda)
Dpkg::Options {
        "--force-confdef";
        "--force-confold";
};
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-New-Unused-Dependencies "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
EOF
  install_file_if_changed "$PERIODIC_CONF" 0644 <<'EOF' && ok "$PERIODIC_CONF scritto" || skip "$PERIODIC_CONF invariato"
// dotfiles-famiglia (scripts/06-updates.sh): ogni giorno liste, download e installazione; pulizia settimanale.
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
  # verifica: la configurazione deve essere letta da apt e unattended-upgrades
  local cfg
  cfg="$(apt-config dump)"
  grep -q 'Unattended-Upgrade::Origins-Pattern:: "origin=Google LLC,archive=stable"' <<<"$cfg" ||
    { err "apt-config non vede $UU_CONF"; return 1; }
  grep -q 'APT::Periodic::Unattended-Upgrade "1"' <<<"$cfg" || { err "apt-config: Unattended-Upgrade non attivo"; return 1; }
  sudo unattended-upgrade --dry-run >/dev/null 2>&1 || { err "unattended-upgrade --dry-run fallito"; return 1; }
  local t
  for t in apt-daily.timer apt-daily-upgrade.timer; do
    systemctl is-enabled "$t" >/dev/null 2>&1 || { sudo systemctl enable --now "$t"; ok "$t attivato"; }
  done
  record OK "Aggiornamenti apt" "unattended-upgrades ogni giorno: sicurezza, aggiornamenti Ubuntu, Chrome, Tailscale, programmi extra con repo apt; nessun riavvio automatico"
}

configure_snap_updates() {
  # snapd aggiorna già da solo; qui solo un controllo che non sia stato fermato.
  local hold
  hold="$(sudo snap get system refresh.hold 2>/dev/null || true)"  # senza sudo: "access denied"
  if [[ -n "$hold" ]]; then
    sudo snap unset system refresh.hold
    ok "snap: tolto il blocco degli aggiornamenti (refresh.hold=$hold)"
  else
    skip "snap: aggiornamenti automatici già attivi"
  fi
  record OK "Aggiornamenti snap" "automatici (snapd); prossimo: $(snap refresh --time 2>/dev/null | awk -F': ' '/^next/{print $2}')"
}

configure_flatpak_updates() {
  if ! command -v flatpak >/dev/null; then record SKIP "Aggiornamenti flatpak" "flatpak non installato"; return 0; fi
  local changed=0
  install_file_if_changed "$FP_SERVICE" 0644 <<'EOF' && changed=1
# dotfiles-famiglia (scripts/06-updates.sh)
[Unit]
Description=Aggiorna le app Flatpak (silenzioso)
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/bin/flatpak update --system --noninteractive -y
ExecStart=/usr/bin/flatpak uninstall --system --unused --noninteractive -y
Nice=19
IOSchedulingClass=idle
EOF
  install_file_if_changed "$FP_TIMER" 0644 <<'EOF' && changed=1
# dotfiles-famiglia (scripts/06-updates.sh)
[Unit]
Description=Aggiorna le app Flatpak ogni giorno

[Timer]
OnBootSec=15min
OnUnitActiveSec=1d
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
  if (( changed )); then sudo systemctl daemon-reload; ok "timer flatpak scritto"; fi
  if systemctl is-enabled famiglia-flatpak-update.timer >/dev/null 2>&1 && systemctl is-active famiglia-flatpak-update.timer >/dev/null 2>&1; then
    skip "timer flatpak già attivo"
  else
    sudo systemctl enable --now famiglia-flatpak-update.timer
    ok "timer flatpak attivato"
  fi
  record OK "Aggiornamenti flatpak" "timer di sistema giornaliero (famiglia-flatpak-update.timer)"
}

# hide_autostart <file .desktop di /etc/xdg/autostart> : non parte più per questo utente
hide_autostart() {
  local f="$AUTOSTART_DIR/$1"
  [[ -f "/etc/xdg/autostart/$1" ]] || return 0
  if [[ -f "$f" ]] && grep -qx 'Hidden=true' "$f"; then skip "avvio di $1 già disattivato"; return 0; fi
  mkdir -p "$AUTOSTART_DIR"
  printf '[Desktop Entry]\nType=Application\nName=%s\nHidden=true\n' "${1%.desktop}" > "$f"
  ok "avvio di $1 disattivato per $(id -un)"
}

configure_quiet() {
  # update-notifier: nessuna finestra né notifica (gli aggiornamenti li fa unattended-upgrades)
  local un=com.ubuntu.update-notifier
  gset $un no-show-notifications true
  gset $un regular-auto-launch-interval 3650
  gset $un hide-reboot-notification true
  gset $un show-apport-crashes false
  gset $un notify-ubuntu-advantage-available false
  hide_autostart update-notifier.desktop
  hide_autostart ubuntu-advantage-notification.desktop
  # apport: niente finestre "si è verificato un errore interno"
  if [[ -f /etc/default/apport ]]; then
    if grep -qx 'enabled=0' /etc/default/apport; then skip "apport già disattivato"
    else sudo sed -i 's/^enabled=.*/enabled=0/' /etc/default/apport; ok "apport disattivato"; fi
    systemctl is-active apport.service >/dev/null 2>&1 && sudo systemctl disable --now apport.service >/dev/null 2>&1 || true
  fi
  record OK "Nessuna richiesta" "update-notifier e avvisi Ubuntu Pro spenti, apport spento"
}

# Nessun passaggio alla versione successiva di Ubuntu (per esempio 26.04 -> 28.04):
# Prompt=never in /etc/update-manager/release-upgrades, così né update-manager né
# do-release-upgrade la propongono. Lo decide chi fa assistenza (README, "Passare
# alla LTS successiva"). Gli aggiornamenti della versione installata (sicurezza e
# correzioni, unattended-upgrades) non c'entrano e restano automatici.
# Vale anche con AUTO_UPDATES=no.
RELEASE_UPGRADES=/etc/update-manager/release-upgrades
block_release_upgrade() {
  if [[ -f $RELEASE_UPGRADES ]] && grep -qx 'Prompt=never' $RELEASE_UPGRADES; then
    skip "$RELEASE_UPGRADES già Prompt=never"
  elif [[ -f $RELEASE_UPGRADES ]] && grep -q '^Prompt=' $RELEASE_UPGRADES; then
    sudo sed -i 's/^Prompt=.*/Prompt=never/' $RELEASE_UPGRADES
    ok "$RELEASE_UPGRADES: Prompt=never"
  elif [[ -f $RELEASE_UPGRADES ]] && grep -q '^\[DEFAULT\]' $RELEASE_UPGRADES; then
    sudo sed -i '/^\[DEFAULT\]/a Prompt=never' $RELEASE_UPGRADES
    ok "$RELEASE_UPGRADES: aggiunto Prompt=never"
  else
    sudo install -d -m 0755 "$(dirname $RELEASE_UPGRADES)"
    printf '[DEFAULT]\nPrompt=never\n' | sudo tee -a $RELEASE_UPGRADES >/dev/null
    ok "$RELEASE_UPGRADES creato con Prompt=never"
  fi
  if ! grep -qx 'Prompt=never' $RELEASE_UPGRADES; then
    err "$RELEASE_UPGRADES non contiene Prompt=never"; return 1
  fi
  record OK "Nuova versione di Ubuntu" "mai proposta (Prompt=never); aggiornamenti della versione installata invariati"
}
step "Nessun passaggio alla versione successiva" block_release_upgrade

if [[ "$AUTO_UPDATES" != yes ]]; then
  skip "aggiornamenti automatici (AUTO_UPDATES=$AUTO_UPDATES)"
  record SKIP "Aggiornamenti automatici" "AUTO_UPDATES=no: configurazione di Ubuntu invariata"
  exit $(( ${STEP_FAILURES:-0} > 0 ))
fi
step "Aggiornamenti apt" configure_apt_updates
step "Aggiornamenti snap" configure_snap_updates
step "Aggiornamenti flatpak" configure_flatpak_updates
step "Nessuna richiesta all'utente" configure_quiet
exit $(( ${STEP_FAILURES:-0} > 0 ))
