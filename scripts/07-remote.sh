#!/usr/bin/env bash
# Assistenza remota: Tailscale (rete privata, senza aprire porte sul router) e
# Desktop remoto di GNOME (RDP, condivisione dello schermo dell'utente con
# controllo di mouse e tastiera), raggiungibile solo attraverso Tailscale.
#
# Niente chiavi né password nella repo: il login a Tailscale e la password del
# Desktop remoto si impostano a mano alla consegna con
#     famiglia-assistenza        (installato in /usr/local/bin da questo step)
# lanciato dall'utente di famiglia, nella sua sessione. Vedi REPORT.md.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_user

REMOTE_ASSIST="${REMOTE_ASSIST:-yes}"
# RDP anche dalla rete locale (oltre che da Tailscale): no (default, più sicuro) | yes.
RDP_ALLOW_LAN="${RDP_ALLOW_LAN:-no}"
RDP_PORT=3389
GRD_DIR="$HOME/.local/share/gnome-remote-desktop/certificates"

# Tailscale — repo apt ufficiale pkgs.tailscale.com. Nessun login: si fa con
# famiglia-assistenza (sudo tailscale up). Se il repo è già stato aggiunto
# dall'installer ufficiale (tailscale.list) non se ne crea un secondo.
install_tailscale() {
  local codename base=https://pkgs.tailscale.com/stable/ubuntu
  codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"
  if [[ -f /etc/apt/sources.list.d/tailscale.list ]]; then
    skip "repo apt Tailscale già presente (tailscale.list dell'installer ufficiale)"
  else
    # Il repo per una release Ubuntu nuova può non esistere ancora: ripiego sull'ultima LTS.
    if ! curl -fsI "$base/$codename.noarmor.gpg" >/dev/null 2>&1; then
      warn "pkgs.tailscale.com non ha ancora '$codename': uso 'noble'"
      codename=noble
    fi
    add_apt_repo tailscale "$base/$codename.noarmor.gpg" \
      "Types: deb
URIs: $base
Suites: $codename
Components: main"
  fi
  apt_install tailscale
  if systemctl is-enabled tailscaled >/dev/null 2>&1 && systemctl is-active tailscaled >/dev/null 2>&1; then
    skip "tailscaled già attivo"
  else
    sudo systemctl enable --now tailscaled
    ok "tailscaled attivato"
  fi
  local state
  state="$(tailscale status --json --peers=false 2>/dev/null | sed -n 's/^[[:space:]]*"BackendState": "\([A-Za-z]*\)".*/\1/p' | head -n1)"
  if [[ "$state" == Running ]]; then
    record OK "Tailscale" "repo apt ufficiale ($(dpkg-query -W -f='${Version}' tailscale)), collegato"
  else
    notice "Assistenza remota: alla consegna, dall'utente di famiglia, lancia  famiglia-assistenza  (login a Tailscale e password del Desktop remoto)."
    record OK "Tailscale" "repo apt ufficiale ($(dpkg-query -W -f='${Version}' tailscale)), login a mano con famiglia-assistenza"
  fi
}

# Desktop remoto di GNOME per l'utente (Impostazioni ▸ Sistema ▸ Desktop remoto ▸
# Condivisione desktop): RDP acceso, controllo remoto permesso, certificato TLS
# proprio (creato solo se manca: uno esistente non si tocca). Le credenziali
# NON si impostano qui: senza credenziali GNOME non accetta connessioni.
configure_remote_desktop() {
  apt_install gnome-remote-desktop openssl
  local crt="$GRD_DIR/rdp-tls.crt" key="$GRD_DIR/rdp-tls.key" st
  st="$(grdctl status 2>/dev/null || true)"
  local cur_crt cur_key
  cur_crt="$(awk -F': ' '/TLS certificate:/{print $2}' <<<"$st" | xargs)"
  cur_key="$(awk -F': ' '/TLS key:/{print $2}' <<<"$st" | xargs)"
  if [[ -n "$cur_crt" && -f "$cur_crt" && -n "$cur_key" && -f "$cur_key" ]]; then
    skip "certificato TLS del Desktop remoto già presente ($cur_crt)"
  else
    mkdir -p "$GRD_DIR"; chmod 700 "$GRD_DIR"
    openssl req -new -newkey rsa:4096 -days 3650 -nodes -x509 -subj "/CN=$(hostname)" \
      -keyout "$key" -out "$crt" >/dev/null 2>&1
    chmod 600 "$key"
    grdctl rdp set-tls-cert "$crt"
    grdctl rdp set-tls-key "$key"
    ok "certificato TLS del Desktop remoto creato ($crt, 10 anni)"
  fi
  grep -q 'Status: enabled' <<<"$(grdctl status 2>/dev/null | sed -n '/^RDP:/,$p')" && skip "RDP già acceso" || { grdctl rdp enable; ok "RDP acceso"; }
  grep -q 'View-only: no' <<<"$st" && skip "controllo remoto già permesso" || { grdctl rdp disable-view-only; ok "controllo remoto permesso (non solo visione)"; }
  if systemctl --user is-enabled gnome-remote-desktop.service >/dev/null 2>&1; then
    skip "servizio gnome-remote-desktop già abilitato"
  else
    systemctl --user enable gnome-remote-desktop.service
    ok "servizio gnome-remote-desktop abilitato"
  fi
  systemctl --user start gnome-remote-desktop.service 2>/dev/null || true
  local creds="no"
  grdctl status --show-credentials 2>/dev/null | grep -q 'Username: [^ (]' && creds="sì"
  [[ "$creds" == "sì" ]] || notice "Desktop remoto: password ancora da impostare con  famiglia-assistenza  (dall'utente di famiglia)."
  record OK "Desktop remoto (RDP)" "condivisione dello schermo con controllo, porta $RDP_PORT, certificato TLS proprio; credenziali impostate: $creds"
}

# Firewall (ufw): in entrata tutto chiuso, tranne il Desktop remoto su
# Tailscale (interfaccia tailscale0). RDP_ALLOW_LAN=yes lo apre anche alla
# rete locale. Le regole si aggiungono PRIMA di accendere il firewall; le
# connessioni già aperte non vengono interrotte (ufw lascia passare le stabilite).
configure_firewall() {
  apt_install ufw
  local rules
  rules="$(sudo ufw show added 2>/dev/null || true)"
  add_rule() {   # add_rule <regola come la stampa "ufw show added", senza "ufw ">
    if grep -qxF "ufw $*" <<<"$rules"; then skip "ufw: $* già presente"
    else sudo ufw "$@" >/dev/null; ok "ufw $*"; fi
  }
  if sudo LANGUAGE=C LC_ALL=C ufw status verbose | grep -q 'Default: deny (incoming), allow (outgoing)'; then
    skip "ufw: entrata chiusa, uscita aperta (già)"
  else
    sudo ufw default deny incoming >/dev/null
    sudo ufw default allow outgoing >/dev/null
    ok "ufw: entrata chiusa, uscita aperta"
  fi
  add_rule allow in on tailscale0 to any port $RDP_PORT proto tcp
  add_rule allow in on tailscale0 to any port $RDP_PORT proto udp
  if [[ "$RDP_ALLOW_LAN" == yes ]]; then
    add_rule allow $RDP_PORT/tcp
    add_rule allow $RDP_PORT/udp
  else
    local r
    for r in "allow $RDP_PORT/tcp" "allow $RDP_PORT/udp"; do
      grep -qxF "ufw $r" <<<"$rules" && { sudo ufw delete $r >/dev/null; ok "ufw: tolta $r (RDP_ALLOW_LAN=no)"; }
    done
  fi
  if sudo LANGUAGE=C LC_ALL=C ufw status | grep -q '^Status: active'; then
    skip "firewall già acceso"
  else
    sudo ufw --force enable >/dev/null
    ok "firewall acceso"
  fi
  record OK "Firewall" "ufw: entrata chiusa; Desktop remoto solo da Tailscale$([[ $RDP_ALLOW_LAN == yes ]] && echo " e dalla rete locale (RDP_ALLOW_LAN=yes)")"
}

install_helper() {
  local dest=/usr/local/bin/famiglia-assistenza
  install_file_if_changed "$dest" 0755 < "$DOTFILES_DIR/scripts/tools/famiglia-assistenza" \
    && ok "$dest installato" || skip "$dest invariato"
  record OK "famiglia-assistenza" "$dest: login Tailscale, password del Desktop remoto, stato (vedi REPORT.md)"
}

if [[ "$REMOTE_ASSIST" != yes ]]; then
  skip "assistenza remota (REMOTE_ASSIST=$REMOTE_ASSIST)"
  record SKIP "Assistenza remota" "REMOTE_ASSIST=no"
  exit 0
fi
case "$RDP_ALLOW_LAN" in yes|no) ;; *) err "RDP_ALLOW_LAN deve essere yes o no (è '$RDP_ALLOW_LAN')"; exit 1 ;; esac
step "Tailscale" install_tailscale
step "Desktop remoto di GNOME" configure_remote_desktop
step "Firewall" configure_firewall
step "famiglia-assistenza" install_helper
exit $(( ${STEP_FAILURES:-0} > 0 ))
