# Ubuntu Famiglia

Ubuntu 26.04 LTS (GNOME 50) **semplice e bello, in stile macOS**, pensato per familiari anziani e
per chi usa il computer solo per le cose di tutti i giorni: navigare, WhatsApp, Facebook, YouTube,
foto, documenti.

- **Italiano** con formati svizzeri (`it_CH`), ora di Zurigo, tastiera svizzera (`ch` o `ch-fr`).
- **Quattro stili**, scelti dal pulsante **"Stile"** nel menu rapido e applicati subito, senza uscire dalla sessione:
  **Chiaro** (default), **Scuro**, **OLED** (nero puro per menu, calendario, widget, dock e app) e **Glass**
  (pannelli velati e sfocati stile macOS, solo sui PC che lo reggono). **Testi più grandi** e **puntatore grande**, font Inter.
- **Dock in basso** (Ubuntu Dock) con le app preferite e il cestino; ricompare appena il mouse tocca il bordo
  in basso (anche via Desktop remoto), resta nascosto nei video a schermo intero.
- **Notch** in alto con data, ora e meteo (Lugano); clic sulla notch = calendario. Quando suona qualcosa
  (Spotify, browser…) copertina e barrette, e nella notch aperta indietro / play-pausa / avanti. **Volume e
  luminosità** stanno nella notch (barra al cambio, cursori nella notch aperta, rotellina = volume) invece che
  nel menu rapido.
- **Widget sul desktop** stile macOS: orologio grande, meteo e calendario del mese, chiari o scuri
  con lo stile. Si spostano col mouse; doppio clic apre Orologi, Meteo o Calendario; col tasto destro "Ripristina posizione" e "Nascondi". Quelli
  nascosti si rimettono con "Mostra i widget" nel calendario che si apre dall'orologio in alto.
- **Anteprima rapida** in File con la barra spaziatrice; cursori WhiteSur anche nel login.
- Schermata di **blocco e di login** curate, **sfondi** propri e liberi.
- **App**: Google Chrome, Firefox, OnlyOffice (simile a Microsoft Office), Calendario, i giochi nella
  cartella "Giochi", e le app web
  **WhatsApp, Facebook, Instagram, YouTube, OneDrive, Foto OneDrive** con la loro icona, in una finestra senza
  barre del browser.
- **Aggiornamenti automatici e silenziosi** (sistema, snap, flatpak): nessuna richiesta, e nessun passaggio
  automatico alla versione successiva di Ubuntu (vedi sotto).
- **Assistenza remota**: Tailscale + Desktop remoto di GNOME, accessibile solo via Tailscale.
- **Programmi extra**, opzionali e nessuno di default: Spotify, Discord, Claude Desktop, Claude Code,
  Steam, VLC, Telegram, Signal, Bitwarden, VS Code, OBS Studio, GIMP. Si scelgono con una finestra a
  spunte alla fine del setup, e dopo dall'app **"Programmi extra"** nella griglia delle app.
- Niente funzioni da esperto: niente angolo attivo, menu rapido di GNOME. Scrivanie dinamiche come in GNOME
  (oppure una sola, con `WORKSPACES=single`).

## Installazione

**Da zero, con la chiavetta** (consigliato): vedi [REPORT.md](REPORT.md), sezione
*Installazione automatica*. Si copia `autoinstall/autoinstall.yaml` nella radice della
chiavetta di Ubuntu 26.04 Desktop; l'installer chiede solo nome utente, nome del PC, password e
conferma del disco. Al primo accesso la repo viene scaricata e `setup.sh` parte da solo.

**Su un Ubuntu 26.04 già installato**, dall'utente che userà il PC, nella sua sessione:

```bash
sudo apt install -y git
git clone https://github.com/MauroCoda/dotfiles-famiglia.git ~/dotfiles-famiglia
cd ~/dotfiles-famiglia && ./setup.sh
```

Poi riavviare. Alla consegna, per l'assistenza remota: `famiglia-assistenza` (vedi REPORT.md).

## Opzioni

In cima a [`setup.sh`](setup.sh), tutte con un default sensato; si possono passare da ambiente:

```bash
KEYBOARD=ch-fr ./setup.sh 01          # tastiera Svizzera francese
THEME=dark ./setup.sh 04 05           # stile scuro (anche per il login); oled, glass come sopra
TEXT_SCALE=1.5 CURSOR_SIZE=64 ./setup.sh 04 05
```

| Opzione | Default | Valori |
|---|---|---|
| `KEYBOARD` | `ch` | `ch` (Svizzera tedesca) · `ch-fr` (Svizzera francese) |
| `THEME` | `light` | `light` (Chiaro) · `dark` (Scuro) · `oled` (nero puro) · `glass` (velato e sfocato) |
| `GLASS` | `auto` | `auto` · `force` · `no`: quando offrire lo stile Glass (vedi sotto) |
| `TEXT_SCALE` | `1.25` | da `0.5` a `3` (1.0 = normale) |
| `CURSOR_SIZE` | `48` | px (24 = normale) |
| `DOCK_ICON_SIZE` | `40` | px, da `16` a `128` (`48` = grandi, `64` = molto grandi) |
| `WALLPAPER`, `LOCK_WALLPAPER` | secondo il tema | `lago.jpg` `alba.jpg` `prato.jpg` `notte.jpg` |
| `NOTCH`, `WEATHER_LOCATION` | `yes`, `Lugano` | |
| `WORKSPACES` | `dynamic` | `dynamic` (come GNOME: una nuova quando serve, quelle vuote spariscono) · `single` (una sola scrivania) |
| `NOTCH_MEDIA` | `yes` | `yes` · `no`: musica nella notch quando suona qualcosa (copertina, barrette, indietro/play/avanti) |
| `NOTCH_SLIDERS` | `yes` | `yes` · `no`: volume e luminosità nella notch, tolti dal menu rapido |
| `DESKTOP_WIDGETS` | `yes` | `yes` · `no` (orologio, meteo e calendario sul desktop) |
| `DEFAULT_BROWSER` | `chrome` | `chrome` · `firefox` |
| `WEBAPPS` | tutte | `whatsapp facebook instagram youtube onedrive onedrive-foto` |
| `GAMES` | `yes` | `yes` · `no` (giochi nella cartella "Giochi") |
| `AUTO_UPDATES` | `yes` | `yes` · `no` |
| `REMOTE_ASSIST`, `RDP_ALLOW_LAN` | `yes`, `no` | |
| `LOGIN_STYLE` | `famiglia` | `famiglia` · `default` |
| `PREFLIGHT` | `yes` | `yes` · `always` · `no` |
| `EXTRA_APPS` | `chiedi` | `chiedi` (finestra a spunte alla fine) · vuoto (nessuno) · elenco di id senza finestra, es. `"spotify discord"`: `spotify discord claude-desktop claude-code steam vlc telegram signal bitwarden vscode obs gimp` |

## Stile Glass: quando c'è

La sfocatura di Glass si ricalcola a ogni fotogramma, quindi pesa sulla grafica. Famiglia
Tweaks lo controlla da sola ogni volta che parte, cioè a ogni accesso:

- **Glass compare nel selettore** solo se la grafica è **accelerata** e il PC ha **almeno 8 GB di
  RAM**. Per la RAM conta una memoria totale di almeno 7 GiB, perché un PC da 8 GB ne mostra
  circa 7,6.
- **Non compare** con la grafica **software** (llvmpipe, tipica delle macchine virtuali) o con
  meno di 8 GB. In quel caso uno stile Glass già scelto vale come Chiaro.
- Nel log della sessione c'è la riga `famiglia-tweaks: stile Glass disponibile|nascosto (...)` con
  il motivo.
- Per forzarlo: `GLASS=force ./setup.sh 04` (sempre disponibile) o `GLASS=no ./setup.sh 04` (mai).
  Senza rilanciare il setup:
  `gsettings --schemadir ~/.local/share/gnome-shell/extensions/famiglia@dotfiles-famiglia/schemas set org.gnome.shell.extensions.famiglia-tweaks glass-mode force`
  (oppure `auto` / `off`), poi uscire e rientrare.

## Passare alla LTS successiva

Il PC **non propone mai** il passaggio alla versione successiva di Ubuntu (per esempio da 26.04 a
28.04). Lo step `06-updates` scrive `Prompt=never` in `/etc/update-manager/release-upgrades`.
Gli aggiornamenti della versione installata, cioè sicurezza e correzioni, restano automatici.

Quando decidi di passare alla LTS successiva, di solito dopo il primo rilascio di correzioni
(`.1`, per esempio 28.04.1):

```bash
sudo sed -i 's/^Prompt=.*/Prompt=lts/' /etc/update-manager/release-upgrades
sudo do-release-upgrade          # oppure: Aggiornamenti software, che ora la propone
```

Dopo l'aggiornamento:
1. rilancia `./setup.sh` per riapplicare la configurazione alla nuova versione;
2. lo step 06 rimette `Prompt=never`, così la volta successiva non verrà proposta da sola.

Per vedere lo stato: `grep Prompt /etc/update-manager/release-upgrades`.

## Struttura

```
setup.sh                 opzioni + esecuzione degli step in ordine, riepilogo finale
scripts/lib.sh           funzioni comuni (log, step, apt, snap, gsettings/dconf, controllo opzioni)
scripts/01-base.sh       aggiornamento, lingua italiana, cartelle in italiano, fuso, tastiera
scripts/02-apps.sh       Chrome, Firefox, OnlyOffice (+ predefinito per i documenti), Flatpak/Flathub, Calendario, Orologi, Meteo, giochi
scripts/03-webapps.sh    app web con icona propria (Chrome --app)
scripts/04-look.sh       tema WhiteSur, leggibilità, dock, notch, sfondo, blocco, estensioni (con prova e
                         protezione dai crash al logout)
scripts/05-login.sh      schermata di login (GDM) via dconf, con verifica e backup
scripts/06-updates.sh    aggiornamenti automatici e silenziosi
scripts/07-remote.sh     Tailscale, Desktop remoto di GNOME, firewall, famiglia-assistenza
scripts/08-extra.sh      programmi extra opzionali: app "Programmi extra" e scelta alla fine del setup
scripts/preflight-shell.sh  prova delle estensioni in una gnome-shell headless prima di attivarle
scripts/restore-gdm.sh   ripristino del login di Ubuntu (anche da TTY)
scripts/tools/           famiglia-assistenza, famiglia-programmi-extra, generatore degli sfondi
extensions/              Famiglia Tweaks (notch, animazioni), schermata di blocco, orologio del login, helper delle prove
assets/                  sfondi e icone delle app web
autoinstall/             autoinstall.yaml, firstboot.sh, check.sh
tests/headless.sh        prove e screenshot in una gnome-shell headless isolata
REPORT.md                cosa fa ogni step, prove fatte, passi manuali
```

## Crediti

- Temi, icone e cursori [WhiteSur](https://github.com/vinceliuice) di Vince Liuice (scaricati da
  GitHub durante il setup, non inclusi qui).
- Estensioni da extensions.gnome.org: User Themes, Blur my Shell, Just Perfection. Dock: Ubuntu Dock,
  quello di sistema.
- Simboli delle app web da [Simple Icons](https://simpleicons.org) (CC0 1.0); i marchi appartengono
  ai rispettivi proprietari e sono usati solo per riconoscere le app.
- Sfondi generati da `scripts/tools/genera-sfondi.py` (nessuna immagine di terzi).
