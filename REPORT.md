# REPORT — Ubuntu Famiglia (Ubuntu 26.04 LTS, GNOME 50)

Sistema semplice in stile macOS per familiari anziani e utenti normali. Questo file descrive cosa fa
ogni step, come è stato provato, cosa non è stato possibile provare e i passi manuali.
Panoramica e opzioni: [README.md](README.md).

Provato il 2026-12-03 in una VM Ubuntu 26.04 (GNOME 50, Wayland, Hyper-V), con l'utente di prova.

## Principi

- **Idempotente.** Ogni step controlla prima lo stato e cambia solo ciò che manca. Un secondo
  `./setup.sh` completo non cambia nulla: provato, 16 secondi, nessuna modifica.
- **Step separati.** `./setup.sh` li esegue tutti; `./setup.sh 04 05` solo quelli indicati. Uno step
  fallito non ferma gli altri. In fondo ci sono il **RIEPILOGO** (OK/SKIP/FAIL per ogni voce) e il
  blocco **DA FARE**.
- **Opzioni controllate all'inizio** (`check_options`). Un valore sbagliato, come `THEME=blu` o
  `TEXT_SCALE=9`, ferma tutto prima di toccare il sistema.
- **Le estensioni non si attivano alla cieca.** Prima vengono caricate in una gnome-shell headless
  isolata (`scripts/preflight-shell.sh`), con clic e tasti simulati. Se la shell di prova va in crash,
  non si attiva nulla.
- **Repo pubblica: niente di personale.** Nessun account, email, token, chiave, avatar o
  configurazione privata. Le password (Tailscale, Desktop remoto) si inseriscono a mano alla
  consegna, con `famiglia-assistenza`.

## Cosa fa ogni step

### 01-base — sistema, lingua, tastiera

| Voce | Come |
|---|---|
| Aggiornamento | `apt full-upgrade`. Aspetta fino a 10 minuti il lock di apt: subito dopo l'installazione lo tiene unattended-upgrades |
| Strumenti | curl, wget, gpg, unzip, dconf-cli, git, imagemagick (per lo sfondo del login) |
| Lingua | `language-pack-it`, `language-pack-gnome-it`, `hunspell-it`, `hyphen-it`. Sistema: `update-locale LANG=it_CH.UTF-8 LANGUAGE=it_CH:it`. Utente: AccountsService `SetLanguage`. Formati: `org.gnome.system.locale region` |
| Cartelle | Scrivania, Documenti, Scaricati, Immagini, Video, Musica, Modelli, Pubblici (`xdg-user-dirs-update`). Il contenuto delle cartelle vecchie va in quelle italiane senza sovrascrivere nulla; le vecchie si tolgono quando sono vuote. Segnalibri di File aggiornati |
| Fuso orario | `Europe/Zurich`, orologio a 24 ore |
| Tastiera | `KEYBOARD=ch` (Svizzera tedesca, default) o `ch-fr` (Svizzera francese). Vale per la sessione (gsettings), il login e la console (`localectl`) |

### 02-apps — applicazioni

| App | Fonte |
|---|---|
| Google Chrome | .deb ufficiale di Google; aggiunge il suo repo apt e si aggiorna da solo. **Browser predefinito** (`DEFAULT_BROWSER=chrome`, oppure `firefox`). Per i profili nuovi: tema **Classico** e modalità colore **del sistema** (`/opt/google/chrome/initial_preferences`) |
| Firefox | snap ufficiale di Mozilla (quello di Ubuntu) |
| OnlyOffice | snap ufficiale. È **predefinito** per i documenti Word, Excel, PowerPoint e OpenDocument |
| Flatpak + Flathub | per installare altre app in futuro; si aggiornano da sole (step 06) |
| Giochi (`GAMES=yes`) | apt: AisleRiot (solitari, FreeCell), Mines, Mahjongg, Sudoku, Chess, Nibbles, SuperTux; Flathub: Space Cadet Pinball. Tutti nella cartella **"Giochi"** della griglia, non nel dock |

### 03-webapps — WhatsApp, Facebook, Instagram, YouTube, OneDrive, Foto OneDrive

Ogni app ha un `~/.local/share/applications/famiglia-<id>.desktop` e un'icona propria in
`~/.local/share/icons/hicolor/scalable/apps/`. Si apre con `google-chrome --app=URL`: è una finestra
**senza barre del browser** che usa il profilo normale di Chrome, quindi un accesso fatto in Chrome
vale anche nell'app.

Il dettaglio che fa funzionare il dock è `StartupWMClass`. Chrome su Wayland dà alla finestra l'id
`chrome-<host>_<percorso>-Default`, per esempio `chrome-web.whatsapp.com__-Default`. Se il valore non
coincide, la finestra si apre con l'icona di Chrome e nel dock compare un doppione.

Le icone sono squircle sfumati in stile macOS, fatti qui, con il simbolo bianco di
[Simple Icons](https://simpleicons.org) (CC0). Foto OneDrive (`onedrive-foto`) ha una foto con
paesaggio su fondo indaco e il simbolo di OneDrive in un tondo bianco, per non confonderla con
OneDrive.

### 04-look — aspetto

| Voce | Valore |
|---|---|
| Tema | WhiteSur (GTK, shell, icone, cursori), scaricato da git e fissato al commit. Stile da `THEME` e poi dal pulsante "Stile" del menu rapido (al posto di "Stile scuro"): Chiaro, Scuro, OLED. Accento **blu**. Il cambio vale subito per calendario, notifiche, menu rapido, widget, app GTK3 e fondo del dock; le app GTK4 già aperte prendono il nero OLED alla riapertura |
| Font | Inter 11 (`fonts-inter` di Ubuntu) |
| Leggibilità | testo ×1.25 (`TEXT_SCALE`), puntatore 48 px (`CURSOR_SIZE`), icone grandi in File e sulla scrivania, doppio clic a 600 ms |
| Semplicità | niente angolo attivo, una sola scrivania fissa, si parte dal desktop e non dalla panoramica. Menu rapido: quello di GNOME, senza aggiunte. App da esperto installate come dipendenze (ImageMagick) nascoste dalla griglia |
| Dock | **Ubuntu Dock** (dal 2026-12-03, al posto di Dash2Dock Animated) in basso e staccato dai bordi, icone fisse da 40 px (`DOCK_ICON_SIZE=40`), senza ingrandimento, cestino, si nasconde quando una finestra lo copre. Fondo bianco velato col chiaro, grafite velato con lo scuro |
| Ordine del dock | Chrome, Firefox, WhatsApp, YouTube, OneDrive, Calendario, OnlyOffice, File, Impostazioni, poi cestino e griglia delle app. Facebook, Instagram e Foto OneDrive restano nella griglia delle app |
| Notch | estensione della repo **Famiglia Tweaks**: isola nera al centro della barra con meteo, data e ora. Al passaggio del mouse si allarga (giorno, ora grande, meteo di **Lugano** con minima, massima e descrizione). Clic = calendario |
| Animazioni | morbide e sobrie: finestre 250 ms, menu 200 ms (`WINDOW_ANIMATION_MS`, `MENU_ANIMATION_MS`) |
| Sfondo | `lago.jpg` col tema chiaro, `notte.jpg` con quello scuro; gli altri sono in Impostazioni ▸ Aspetto |
| Blocco | estensione della repo: sfondo sfocato, orologio grande, campo password a pillola. Schermo spento e blocco dopo 15 minuti. In File, tasto destro su un'immagine ▸ Script ▸ "Imposta come sfondo del blocco" (senza sudo) |

Estensioni attive (6): User Themes, Ubuntu Dock (di sistema), Blur my Shell, Just Perfection,
`famiglia@dotfiles-famiglia`, `lockscreen@dotfiles-famiglia`. Quelle di extensions.gnome.org sono
nella versione per GNOME 50.

### 05-login — schermata di login (GDM)

Usa la configurazione dconf di GDM, senza toccare né il tema di sistema né PAM:
`/etc/gdm3/famiglia-login.dconf`, collegato in `/usr/share/gdm/dconf/95-famiglia-login`.

- Imposta lo sfondo sfocato, Inter, il tema chiaro, testo ×1.25, puntatore 48 px e le 24 ore, e
  toglie il logo.
- Prima di applicarla compila la configurazione e la rilegge insieme ai file di sistema; se non
  compila, non si applica. Il backup va in `/var/backups/famiglia-gdm`.
- **Ripristino**, anche da una console di testo (Ctrl+Alt+F3): `scripts/restore-gdm.sh`.

### 06-updates — aggiornamenti silenziosi

| Cosa | Come |
|---|---|
| apt | unattended-upgrades **ogni giorno**: sicurezza, aggiornamenti di Ubuntu, Google Chrome, Tailscale. Toglie i kernel vecchi. **Nessun riavvio automatico** |
| snap | li aggiorna snapd da solo, 4 volte al giorno. Lo step toglie un eventuale `refresh.hold` |
| flatpak | timer di sistema giornaliero `famiglia-flatpak-update.timer` |
| Nessuna richiesta | update-notifier spento, niente avvisi di Ubuntu Pro, niente finestre di segnalazione crash (apport) |
| Versione successiva di Ubuntu | mai proposta: `Prompt=never` in `/etc/update-manager/release-upgrades`, step a sé che vale anche con `AUTO_UPDATES=no`. Come riattivarla: README, "Passare alla LTS successiva" |

Verifica: `apt-config dump` e `unattended-upgrade --dry-run` confermano le origini.

### 07-remote — assistenza remota

| Cosa | Come |
|---|---|
| Tailscale | repo apt ufficiale (1.106.3). **Nessun login e nessuna chiave nella repo** |
| Desktop remoto | GNOME Remote Desktop (RDP, porta 3389): condivisione dello schermo con controllo di mouse e tastiera. Certificato TLS creato sul PC. **Nessuna password impostata dallo script** |
| Firewall | ufw: tutto chiuso in entrata, aperto in uscita. RDP permesso **solo dall'interfaccia Tailscale** (`tailscale0`). `RDP_ALLOW_LAN=yes` lo apre anche alla rete locale |
| `famiglia-assistenza` | in `/usr/local/bin`: login a Tailscale come operatore utente, password del Desktop remoto, stato |

### 08-extra — programmi extra (opzionali)

Strumento `scripts/tools/famiglia-programmi-extra`, installato in `/usr/local/lib/famiglia/`, di
proprietà di root: così pkexec lo può lanciare senza che un utente lo possa modificare. Nella griglia
delle app c'è "Programmi extra" (`/usr/local/share/applications/famiglia-programmi-extra.desktop`).
Nessuna installazione può fermarsi a fare domande: parte di root senza terminale (`setsid`), stdin da
`/dev/null`, apt/dpkg/debconf non interattivi e 30 minuti al massimo per programma (vedi la modifica
"Programmi extra senza blocchi").

**La finestra.** `zenity --list --checklist` con nome, a cosa serve e stato.
- Quelli già installati, da qualunque fonte (snap, apt o flatpak), sono spuntati e marcati "Già
  installato". zenity non sa bloccare una riga: se si toglie la spunta non succede nulla, perché
  lo strumento non disinstalla mai.
- Dopo «Installa»: barra di avanzamento ("Installo Telegram (2 di 3)…") e messaggio finale in
  italiano con installati, già presenti e non riusciti, con il percorso del log
  `/var/log/famiglia-programmi-extra.log`.
- La parte di root gira con `sudo` se le credenziali sono già in cache (durante il setup),
  altrimenti con `pkexec`, che chiede la password di amministratore. Se la password non viene data,
  il messaggio lo dice. Claude Code si installa come utente, senza root.

**Fonti** (verificate il 2026-12-03 con `snap info` e i metadati di Flathub):

| Programma | Fonte | Aggiornamenti |
|---|---|---|
| Spotify | snap `spotify`, editore verificato Spotify (come nella repo di riferimento) | snap, da solo |
| Discord | `.deb` ufficiale di discord.com (come nella repo di riferimento): lo snap e il flatpak sono della community | vedi sotto |
| Claude Desktop | repo apt ufficiale di Anthropic `downloads.claude.ai` (come nella repo di riferimento) | unattended-upgrades |
| Claude Code | installer nativo ufficiale `claude.ai/install.sh`, in `~/.local/bin` (come nella repo di riferimento) | si aggiorna da solo |
| Steam | snap `steam`, editore verificato Canonical: include le librerie a 32 bit, niente i386 nel sistema | snap |
| VLC | snap `vlc`, editore verificato VideoLAN | snap |
| Telegram | snap `telegram-desktop`, editore verificato Telegram FZ-LLC | snap |
| Signal | repo apt ufficiale `updates.signal.org` (solo amd64): lo snap è della community | unattended-upgrades |
| Bitwarden | snap `bitwarden`, editore verificato Bitwarden (8bit Solutions) | snap |
| VS Code | repo apt ufficiale Microsoft `packages.microsoft.com/repos/code`; il pacchetto non aggiunge un secondo `vscode.list` (debconf `code/add-microsoft-repo false`) | unattended-upgrades |
| OBS Studio | Flathub `com.obsproject.Studio`, pubblicato da obsproject.com | flatpak, da solo |
| GIMP | Flathub `org.gimp.GIMP`, pubblicato da gimp.org | flatpak, da solo |

- `06-updates.sh` aggiunge agli Origins di unattended-upgrades i tre repo apt (`site=downloads.claude.ai`,
  `site=updates.signal.org`, `site=packages.microsoft.com`). Se il repo non c'è, la riga non conta.
- **Discord dal `.deb`** non ha un repo, quindi a ogni nuova versione chiederebbe di scaricare un
  altro `.deb` e non partirebbe. Lo strumento imposta `SKIP_HOST_UPDATE` in
  `~/.config/discord/settings.json`, così parte comunque. Per aggiornarlo davvero serve un
  intervento a mano: non è automatico.

**Setup.** `08-extra.sh` è l'ultimo step:
- `EXTRA_APPS=chiedi` (default) mostra la finestra, se c'è una sessione grafica;
- `EXTRA_APPS="spotify discord"` installa senza finestra, per le installazioni automatiche;
- `EXTRA_APPS=""` non installa nulla.
- Id controllati da `check_options`.

**Prove.**
- `--stato` sul PC: Claude Code risulta già installato, gli altri no.
- Installazione simulata (`FAMIGLIA_EXTRA_PROVA=1`, nessuna modifica al sistema), nel terminale: uno
  installato, uno già presente, uno in errore, Claude Code; messaggio finale e codice di uscita 1 per
  l'errore. Un id sconosciuto è rifiutato con l'elenco dei validi.
- Finestra nella shell isolata, con screenshot:
  - elenco con Claude Code e VLC spuntati "Già installato";
  - barra "Installo Telegram (2 di 3)…";
  - avviso finale "Installati: Spotify, Telegram … Non è stato possibile installare: GIMP …".
- Chiavi e installer delle fonti raggiungibili; OBS e GIMP presenti su Flathub.
- **Non provate qui**: le installazioni vere, perché servono root e la password. Vedi i comandi nel
  messaggio di consegna.

## Prove fatte in questa VM

1. **`./setup.sh` completo**, step per step. Tutti OK dopo le correzioni sotto. Secondo giro: nessuna
   modifica.
2. **Preflight headless delle estensioni**: 6 estensioni attive nella shell di prova, viva dopo 17
   interazioni simulate. Superato, poi attivate.
3. **Screenshot in gnome-shell headless** (`tests/headless.sh`):
   - desktop, dock con ingrandimento, notch chiusa e aperta, calendario, menu rapido, griglia app;
   - schermata di blocco, catturata dall'interno della shell perché con lo schermo bloccato la shell
     non accetta comandi da fuori.
4. **App web**: aperte con Chrome in una shell headless con le finestre vere.
   - id delle finestre: `chrome-web.whatsapp.com__-Default`, `chrome-www.facebook.com__-Default`,
     `chrome-onedrive.live.com__-Default`;
   - GNOME collega tutti e 5 gli id all'app giusta (`Shell.AppSystem.lookup_startup_wmclass`);
   - la finestra non ha barre del browser.
5. **Password del Desktop remoto da stdin**, come la passa `famiglia-assistenza`: provato con
   `grdctl --headless` (configurazione separata, poi cancellata). Le credenziali RDP della sessione
   della VM non sono state toccate.
6. **Firewall**:
   - acceso con `RDP_ALLOW_LAN=yes`, perché la VM era usata via RDP dalla rete locale;
   - la connessione RDP già aperta è rimasta attiva;
   - regole su `tailscale0` presenti per IPv4 e IPv6.
7. **autoinstall**: `autoinstall/check.sh` superato.
   - YAML valido, con `autoinstall:` come chiave in cima;
   - solo `identity` e `storage` interattivi; nessuna password, nessun login GitHub; clone https
     della repo pubblica;
   - `firstboot.sh` incorporato identico; late-commands eseguiti per prova su una cartella finta.

## Problemi trovati e corretti durante le prove

| Problema | Causa | Correzione |
|---|---|---|
| Step "Lingua" falliva | `localectl set-locale` rifiuta `LANGUAGE=it_CH:it` ("Locale … is not valid") | `update-locale`, che scrive lo stesso `/etc/default/locale` |
| Lingua dell'utente reimpostata a ogni giro | AccountsService la rilegge come `it`, non `it_CH.UTF-8` | il confronto accetta anche la forma breve |
| App web con l'icona di Chrome nel dock | `StartupWMClass` aveva un `_` invece di `__` | formula corretta e verificata con le finestre vere |
| Menu e calendario grigio scuro col tema chiaro | la sfocatura dei menu di Blur my Shell copriva il tema; "Nessuna notifica" era grigio su grigio | sfocatura dei menu spenta; accento blu invece dell'arancione |
| Blocco degli aggiornamenti snap mai visto | `snap get system` senza sudo dà "access denied" | lettura con sudo |
| Firewall e colore del dock riscritti a ogni giro | ufw risponde in italiano dopo il cambio di lingua; dconf rilegge `0.45` come `0.45000000000000001` | `LANGUAGE=C LC_ALL=C` per ufw; confronto numerico per le tuple |

## Modifica del 2026-12-03: dock più piccolo

Il dock era troppo grande. Icone e ingrandimento ridotti entrambi di circa il 22%:

| | Prima | Ora |
|---|---|---|
| `icon-size` (Dash2Dock) | `0.5` = icone da 72 px | `0.38` = icone da 56 px |
| `animation-magnify` | `0.35` | `0.27` |
| Sullo schermo, 1920×1080 (icona / icona sotto il mouse) | circa 100 / 160 px | circa 78 / 115 px |

Dash2Dock sceglie la dimensione da una tabella a passi di 4 px: `0.38` cade sul passo da 56 px.
Modificati: default di `DOCK_ICON_SIZE` in `setup.sh`, `scripts/04-look.sh` e `scripts/lib.sh`, il
valore di `animation-magnify` nello step "Dock" di `04-look.sh` e la tabella delle opzioni nel README.

Applicato subito alla sessione attiva con la funzione `configure_dock` dello step, che scrive solo
dconf dell'utente e non serve sudo. Un secondo giro non cambia nulla. Controllo con uno screenshot
headless.

## Modifica del 2026-12-03: menu della shell che seguono lo stile scuro

**Problema.** Con "Stile scuro" attivo (`color-scheme = prefer-dark`), calendario e notifiche e il
menu rapido restavano chiari. I loro colori arrivano dal tema della shell, caricato da User Themes,
che era sempre `WhiteSur-Light`; inoltre la variante scura non era nemmeno installata.

**Soluzione.**

| Dove | Cosa |
|---|---|
| `extensions/famiglia@dotfiles-famiglia/themeFollow.js` | nuova funzione `theme-follow` di Famiglia Tweaks: a ogni cambio di `color-scheme` scrive in User Themes `shell-theme-light` o `shell-theme-dark`. User Themes ricarica il foglio di stile **subito**, senza uscire dalla sessione. Se il tema indicato non è installato non cambia nulla |
| schema di Famiglia Tweaks | chiavi `theme-follow` (b), `shell-theme-light`, `shell-theme-dark` (s); versione 2 |
| `scripts/04-look.sh`, "Tema WhiteSur" | installa **entrambe** le varianti. Due passate: prima l'altra variante senza `-l`, poi quella scelta con `-l` |
| `scripts/04-look.sh`, "Famiglia Tweaks" | `shell-theme-light 'WhiteSur-Light'`, `shell-theme-dark 'WhiteSur-Dark'`, `theme-follow true` |

Il default resta chiaro. Lo scuro usa sfondi scuri, testi chiari e lo stesso accento blu.

Le due passate servono per libadwaita. L'installer di WhiteSur ordina i colori (Dark prima di Light) e
con `-l` collega in `~/.config/gtk-4.0` solo il primo. Con `-c light -c dark -l` le app GTK4 sarebbero
diventate scure anche col tema chiaro; l'ho visto succedere e l'ho ripristinato.

**Prove nella shell isolata** (`tests/headless.sh`, `TW_KEYS="theme-follow=true …"`): sequenza
chiaro → scuro → chiaro, con calendario e menu rapido aperti.

- User Themes ricarica `WhiteSur-Light`, poi `WhiteSur-Dark`, poi `WhiteSur-Light`, ogni volta entro
  2 secondi.
- Il menu rapido si ricolora anche mentre è aperto.
- Nessun errore di Famiglia Tweaks.

**Sessione attiva.** Una shell già avviata non ricarica il codice cambiato di un'estensione, e qui
Eval è bloccato. Quindi:

- l'estensione aggiornata e le sue impostazioni sono installate e partono **dal prossimo accesso**;
- per la sessione in corso fa lo stesso lavoro un servizio utente **temporaneo**,
  `famiglia-tema-temporaneo`, avviato con `systemd-run --user`: `gsettings monitor` su
  `color-scheme` e `dconf write` del nome del tema;
- provato il passaggio chiaro → scuro dal vivo: tema ricaricato ogni volta;
- il servizio non è nella repo, non si riavvia e finisce all'uscita dalla sessione. Fermarlo a mano:
  `systemctl --user stop famiglia-tema-temporaneo`.

Limiti di questa prima versione, risolti nella modifica successiva: il fondo del dock e le app GTK3
restavano chiari.

## Modifica del 2026-12-03: anche dock e app GTK3 seguono lo stile scuro

La stessa funzione `theme-follow` ora cambia **tre** cose a ogni cambio di `color-scheme`, subito al
clic:

| Cosa | Chiaro (default) | Scuro | Chiavi di Famiglia Tweaks |
|---|---|---|---|
| Tema della shell (calendario, notifiche, menu rapido) | `WhiteSur-Light` | `WhiteSur-Dark` | `shell-theme-light/-dark` |
| Tema GTK3 (`org.gnome.desktop.interface gtk-theme`) | `WhiteSur-Light` | `WhiteSur-Dark` | `gtk-theme-light/-dark` |
| Fondo del dock (Dash2Dock `background-color`, RGBA) | `(1.0, 1.0, 1.0, 0.45)` bianco velato | `(0.11, 0.11, 0.13, 0.55)` grafite velato | `dock-background-light/-dark` |

- `themeFollow.js` è riscritto in forma generica: un elenco di bersagli, ciascuno con la sua
  impostazione, la chiave chiara, quella scura e un controllo.
- Un tema non installato non viene applicato. Il colore del dock è scritto come testo GVariant e
  letto con `GLib.Variant.parse`. Una chiave vuota lascia stare quel bersaglio.
- Schema versione 3.
- In `scripts/04-look.sh` i colori del dock sono le costanti `DOCK_BG_LIGHT` e `DOCK_BG_DARK`, usate
  sia dallo step "Dock" (fondo secondo `THEME`) sia da "Famiglia Tweaks".
- Con `THEME=dark` il dock non torna più al grigio di Dash2Dock ma usa lo stesso grafite.
- Le app libadwaita (File, Impostazioni) seguivano già lo stile scuro da sole; le icone non cambiano.

**Prove nella shell isolata**, sequenza chiaro → scuro → chiaro:

- c'era una finestra **GTK3 vera** aperta, uno script Python con Gtk 3.0: etichetta, campo di
  testo, casella e pulsanti, collegata al D-Bus e al dconf della prova;
- `gtk-theme` vale `WhiteSur-Light`, poi `WhiteSur-Dark`, poi `WhiteSur-Light`;
- la finestra GTK3 si ricolora **senza essere riaperta**, e così il menu rapido aperto;
- il dock passa da bianco velato a grafite velato, e Dash2Dock schiarisce da solo i puntini della
  griglia app;
- nessun errore di Famiglia Tweaks.

**Sessione attiva.** Estensione e chiavi installate: partono dal prossimo accesso. Un secondo giro
non cambia nulla. Il servizio temporaneo `famiglia-tema-temporaneo` è stato aggiornato per fare
anche tema GTK3 e dock. Provato dal vivo chiaro → scuro: i tre valori cambiano entro un secondo.

**Notato, non toccato.** Nella sessione attiva Facebook non è più nei preferiti del dock (tolto dalla
sessione, non dagli script). Al prossimo `./setup.sh 04` lo step "Dock: preferiti" lo rimette.

## Modifica del 2026-12-03: orologio grande nel login, formati italiani nella sessione

### 1. Data e ora grandi nel login e nel blocco

**Login (GDM).** GNOME mostra solo l'orologio piccolo al centro della barra ("gio 3 dic 11:26": è il
`dateMenu` della modalità `gdm`). GDM non carica le estensioni degli utenti, ma carica quelle **di
sistema** che dichiarano `"session-modes": ["gdm"]` e sono attive nella sua configurazione.

- **Estensione nuova** `extensions/login@dotfiles-famiglia/`, attiva solo nel login. Nasconde
  l'orologio della barra e mostra in alto al centro la data (22pt) sopra l'ora (88pt), in bianco con
  un'ombra leggera.
  - Formati del sistema (`it_CH`: "giovedì 3 dicembre"), 24 o 12 ore secondo `clock-format`.
  - Si aggiorna ogni minuto (`GnomeDesktop.WallClock`).
  - Disattivandola torna l'orologio di GNOME.
- **`scripts/05-login.sh`**:
  - copia l'estensione in `/usr/share/gnome-shell/extensions/login@dotfiles-famiglia`, solo se manca
    o è cambiata;
  - nella configurazione dconf di GDM aggiunge `[org/gnome/shell] enabled-extensions=['login@dotfiles-famiglia']`
    e `disable-user-extensions=false`;
  - `validate` controlla anche questa chiave prima di installare; la verifica finale la rilegge dal
    database vero di GDM.
- **`scripts/restore-gdm.sh`** toglie anche l'estensione.

**Blocco.** Aveva già data sopra e ora grande (estensione `lockscreen@dotfiles-famiglia`). La data
era a 17pt, in bianco all'88%, e sul cielo chiaro dello sfondo si leggeva poco. Ora è a 22pt, bianco
pieno, con un'ombra leggera anche sull'ora: stesse misure del login.

**Prove.**

- Login: shell headless isolata avviata con `--mode=gdm`, in italiano, con l'estensione dalla repo.
  GNOME vieta lo screenshot via D-Bus nel login, quindi l'ha scattato una piccola estensione di prova
  dall'interno (solo nello scratchpad, non nella repo).
- Prima: "gio 3 dic 11:31" piccolo nella barra. Dopo: "giovedì 3 dicembre" e "11:33" grandi, estensione
  nello stato attivo e orologio della barra nascosto. Nella prova mancano sfondo, font Inter e lista
  utenti: senza GDM vero non ci sono.
- Configurazione di GDM: `validate` compila quella di sistema più la nostra e la rilegge: valida.
  Con valori sbagliati la respinge (provato).
- Blocco: shell headless con formati italiani, screenshot con data e ora nuove. Nessun errore.

### 2. Calendario e notch in inglese nella sessione (causa e correzione)

**Sintomo.** Dopo il riavvio il login è in italiano, ma nella sessione calendario e notch dicono
"Thursday", "December", "Dec 3".

**Causa.** La sessione aveva `LANG=it_IT.UTF-8` (traduzioni italiane) ma tutti i formati in
`C.UTF-8`: `LC_TIME`, `LC_NUMERIC`, `LC_MONETARY`, ecc. `LC_TIME=C` dà nomi di giorni e mesi
inglesi. Venivano da `~/.pam_environment`, letto al login, che vince su `/etc/default/locale`.

- In Ubuntu quel file lo scrive AccountsService con gli helper di `/usr/share/language-tools`. I
  `LC_*` li prende dalla proprietà **`FormatsLocale`** dell'utente, che valeva `C.UTF-8`.
- Lo step 01 chiamava `SetLanguage`, che ha riscritto il file alle 10:13. Impostava anche
  `org.gnome.system.locale region`, ma quella chiave **non** cambia `FormatsLocale`.
- Impostazioni ▸ Regione chiama invece `SetFormatsLocale`.

**Correzione** in `scripts/01-base.sh`, step "Lingua", dopo `SetLanguage`:

- chiama `SetFormatsLocale it_CH.UTF-8` su AccountsService, senza sudo per il proprio utente, con sudo
  come ripiego;
- AccountsService riscrive i `LC_*` di `~/.pam_environment` con `it_CH.UTF-8`;
- idempotente: salta se `FormatsLocale` e `LC_TIME` sono già giusti;
- avviso "valgono dal prossimo accesso".

Gli utenti creati dall'autoinstall sono coperti: lo step gira al loro primo accesso, dentro
`setup.sh` avviato da `famiglia-firstboot`.

**Prove.**

- Riprodotto il guasto rimettendo `FormatsLocale` a `C.UTF-8`, cioè `LC_TIME=C.UTF-8` nel file: lo
  step lo ripara (`it_CH.UTF-8`). Al giro dopo salta.
- Con quei formati la data diventa "gio 3 dic" / "giovedì 3 dicembre".

### Applicato e no

- **Sessione dell'utente: applicato.**
  - formati in AccountsService e `~/.pam_environment` corretti; calendario e notch in italiano dal
    prossimo accesso;
  - schermata di blocco aggiornata, dal prossimo accesso.
- **Login (GDM): applicato**, con `./setup.sh 05` lanciato a mano (serve root):
  - estensione in `/usr/share/gnome-shell/extensions/login@dotfiles-famiglia`;
  - configurazione installata, GDM ricompilato, backup in `/var/backups/famiglia-gdm/`;
  - **visibile dal prossimo logout**.
- **Bug della verifica finale dello step, corretto.** Il primo giro è finito con FAIL anche se tutto
  era installato bene. `05-login.sh` cancellava il profilo temporaneo prima della seconda lettura
  (estensioni). dconf ripiegava su una configurazione vuota ("unable to open named profile") e la
  lettura dava `@as []`.
  - Ora le due letture avvengono prima della cancellazione.
  - Riletto il database vero di GDM (`/var/lib/gdm3/greeter-dconf-defaults`): sfondo
    `file:///usr/share/backgrounds/famiglia/login.jpg`, `enabled-extensions ['login@dotfiles-famiglia']`,
    `disable-user-extensions false`. Tutto giusto.
  - Un nuovo `./setup.sh 05` salta l'installazione (già identica) e passa la verifica.
  - Ripristino, anche da TTY: `sudo bash ~/dotfiles-famiglia/scripts/restore-gdm.sh`.

## Modifica del 2026-12-03: giochi e login senza "Non elencato?"

### 1. Giochi (step 02-apps, opzione `GAMES`, default `yes`)

- **Da apt** (archivio Ubuntu 26.04): `aisleriot` (solitari, FreeCell), `gnome-mines`,
  `gnome-mahjongg`, `gnome-sudoku`, `gnome-chess` (avversario `hoichess`, sua dipendenza),
  `gnome-nibbles`, `supertux`. Controllato nei pacchetti: tutti hanno la traduzione italiana
  (`/usr/share/locale/it/...`, SuperTux nei suoi dati) e seguono la lingua della sessione.
- **Space Cadet Pinball da Flathub**: ID ufficiale `com.github.k4zmu2a.spacecadetpinball` (minuscolo;
  la forma `SpaceCadetPinball` non esiste). Il pacchetto è il motore (MIT); i **dati del gioco
  originale** (`Pinball.zip` da archive.org, con checksum) sono "extra data": li scarica e scompatta
  flatpak durante l'installazione. **Nessun file da procurare a mano.** Lo step controlla che
  `files/extra/Pinball/PINBALL.DAT` ci sia. Menu solo in inglese: il gioco non ha traduzioni.
- **Cartella "Giochi"** nella griglia: `org.gnome.desktop.app-folders`, con gli 8 giochi più la
  categoria `Game` (un gioco installato in futuro ci finisce da solo). Il dock non cambia.
- Idempotente: secondo giro senza modifiche; Pinball reinstallato solo se manca.

Prove:
- Pinball installato in una cartella flatpak isolata e avviato nella shell di prova: parte, con il
  tavolo e i suoni del gioco originale.
- Shell di prova in italiano con i pacchetti apt estratti: la cartella "Giochi" contiene Solitario
  AisleRiot, Mine, Mahjongg, Sudoku, Scacchi, Nibbles, SuperTux 2, Space Cadet Pinball; nessun gioco
  nel dock.

### 2. Login senza "Non elencato?"

- GDM non ha un'impostazione solo per quel pulsante: `disable-user-list` toglierebbe tutta la lista
  utenti. Soluzione: l'estensione del login (`login@dotfiles-famiglia`, versione 2) lo rinasconde
  subito dopo che GNOME mostra la lista (`LoginDialog._showUserList`). Data, ora, utente e sfondo
  non cambiano. Disattivata o tolta l'estensione, il pulsante torna.
- `restore-gdm.sh` toglie già l'estensione: il ripristino rimette anche il pulsante.
- Nuova prova `tests/headless-login.sh`: shell in modalità login, isolata. Prima: "Non elencato?"
  visibile; dopo: nascosto, lista utenti visibile, orologio grande presente.

### Applicato e no

- **Cartella "Giochi": applicata** nella sessione (dconf utente).
- **Giochi e login nuovo: servono root.** Da lanciare a mano: `./setup.sh 02 05`. Lo step 02
  installa i giochi e Pinball (gli altri passi li salta); lo step 05 vede l'estensione cambiata e la
  reinstalla. Il login nuovo si vede dal prossimo logout.

## Modifica del 2026-12-03: crash al logout, rete di sicurezza, dock da 40 px e Calendario

### 1. Il dock sparito dopo un logout: causa

- **Cosa è successo.** Al logout delle 11:48 gnome-shell è caduto mentre si chiudeva
  (`GNOME Shell crashed with signal 11`, dopo "Shutting down GNOME Shell"). systemd ha lanciato
  `org.gnome.Shell-disable-extensions.service`, che in Ubuntu spegne tutte le estensioni dell'utente
  (`disable-user-extensions=true`): al nuovo accesso niente dock, notch e tema. L'elenco delle
  estensioni era intatto; rimesso `false`, tutto è ripartito subito.
- **Dove.** Subito prima del crash, nel journal, Dash2Dock Animated (versione 92, l'ultima su
  extensions.gnome.org, GNOME 45-50) scrive `Object Gjs_ui_dash_Dash ... has been already disposed`
  da `dock.js:986` (`layout()`), chiamato dal suo timer di animazione (`timer.js`, ogni 15 ms), e
  poi un centinaio di "callback during the sweeping phase of GC" sui `DashIcon` distrutti.
- **Perché.** Allo spegnimento GNOME Shell non disattiva le estensioni. Per salvare la cronologia
  del tempo di utilizzo fa girare un ciclo di attesa (`main.js:281-292`, `loop.run()` sul contesto
  principale): lì scattano ancora i timer del dock, che toccano la Dash già distrutta. L'errore JS
  compare **a ogni chiusura** (anche nel riavvio delle 11:36); il segnale 11 è arrivato una volta
  su 2 chiusure con il dock attivo. Core dump non disponibile (nessun `systemd-coredump`, apport
  non l'ha salvato), quindi la riga esatta in C non è nota.
- **Bug noto, non corretto a monte.** PR aperta
  [icedman/dash2dock-lite#383](https://github.com/icedman/dash2dock-lite/pull/383) "guard against
  null/disposed dash" (ottobre 2026, non unita): aggiunge controlli e try/catch ma non ferma i
  timer prima della chiusura.
- **Correggibile in modo pulito?** No, da qui:
  - le estensioni non hanno un segnale che arrivi prima della distruzione della Dash; quello di
    GNOME (`global 'shutdown'`) arriva dopo, nello stesso ciclo che fa partire i timer;
  - correggere il codice di Dash2Dock vorrebbe dire una copia modificata nella repo, da tenere
    allineata a mano e sovrascritta dagli aggiornamenti automatici di extensions.gnome.org.
- **Riprodotto?** No in prova: `tests/logout-loop.sh` (shell isolata con le estensioni vere, poi
  Xwayland fermato e SIGTERM, come al logout) ha dato 9 chiusure pulite su 9, senza nemmeno
  l'errore JS. Nella prova manca la sessione vera (gnome-session, servizi, 10 minuti d'uso); i
  logout veri vanno provati nella VM.

### 2. Rete di sicurezza (step 04-look, "Protezione estensioni")

- `scripts/tools/famiglia-estensioni-guardia`, installato in
  `~/.local/lib/famiglia/`, prende il posto del comando del servizio di Ubuntu con un drop-in utente
  (`~/.config/systemd/user/org.gnome.Shell-disable-extensions.service.d/famiglia.conf`).
- Decide dal journal: se lo **stesso processo** gnome-shell (stesso avvio e pid) ha scritto
  "Shutting down GNOME Shell" prima di "crashed with signal", il crash è in chiusura e le estensioni
  restano attive (riga "famiglia: ... estensioni lasciate attive" nel journal). Altrimenti, anche se
  il journal non dice nulla, fa come Ubuntu e le spegne: un'estensione che rompe l'avvio resta
  bloccata.
- Lo step riaccende le estensioni se le trova spente, e controlla che systemd veda il drop-in.
- Prove della decisione: journal vero di questo avvio -> "chiusura 3838"; lo stesso senza la riga
  di chiusura -> "altro" (spente); crash di un altro processo o di un pid riusato dopo un riavvio
  -> "altro"; nessun crash -> spente. Applicato nella sessione; secondo giro senza modifiche.

### 3. Dock da 40 px e Calendario

| | Prima | Ora |
|---|---|---|
| `icon-size` (`DOCK_ICON_SIZE`) | `0.38` = 56 px | `0.25` = 40 px |
| `animation-magnify` | `0.27` | `0.19` (stessa proporzione: 0.27 × 40/56) |

- **Calendario**: `gnome-calendar` da apt (step 02-apps), in italiano dal language pack;
  `org.gnome.Calendar.desktop` in `DOCK_FAVORITES` dopo OneDrive.
- Corretto anche un difetto dello step "Dock": riscriveva il fondo chiaro anche con "Stile scuro"
  attivo. Ora il fondo segue lo stile in uso.
- Prova nella shell isolata: icone più piccole, ingrandimento al passaggio del mouse, Calendario
  dopo OneDrive.
- Nella sessione: dimensione, ingrandimento e fondo scuro applicati; Calendario inserito nei
  preferiti dopo OneDrive senza toccare il resto (Facebook resta fuori come l'avevi lasciato).
  **Serve root per installarlo**: `./setup.sh 02`. Compare nel dock appena installato.

## Modifica del 2026-12-03: Ubuntu Dock al posto di Dash2Dock

Dash2Dock Animated faceva cadere gnome-shell al logout e non si può correggere in modo pulito (vedi
la sezione precedente). Al suo posto ora c'è un altro dock.

### Quale dock e perché

**Ubuntu Dock** (`ubuntu-dock@ubuntu.com`, versione 105, pacchetto `gnome-shell-ubuntu-extensions`)
invece di Dash to Dock da extensions.gnome.org. È la stessa base, ma Ubuntu Dock:
- è già installato in Ubuntu 26.04;
- è provato da Canonical con GNOME 50 per questa release;
- si aggiorna con apt insieme alla shell.

### Impostazioni (step 04-look)

| | Dash2Dock (prima) | Ubuntu Dock (ora) |
|---|---|---|
| Posizione | in basso, staccato dai bordi | `dock-position BOTTOM`, `extend-height false` |
| Icone | 40 px con ingrandimento | `dash-max-icon-size 40`, `icon-size-fixed true`: **niente ingrandimento** |
| Nascondere | quando una finestra lo copre | `autohide`, `intellihide` con `ALL_WINDOWS` |
| Cestino | no | `show-trash true` (dischi no) |
| Fondo chiaro / scuro | `(1,1,1,0.45)` / `(0.11,0.11,0.13,0.55)` | `#ffffff` 0.45 / `#1c1c21` 0.55 (`transparency-mode FIXED`, `custom-background-color`) |
| App aperte | puntini | `running-indicator-style DOTS` |

- `DOCK_ICON_SIZE` ora è in px (default `40`, da 16 a 128).
- **Forma e ombre** sono nel CSS di Famiglia Tweaks (`stylesheet.css`), sopra lo stile che WhiteSur
  ha già per il dock: fondo con angoli da 22 px e ombra morbida, ombra sotto le icone.
- **Cambio chiaro/scuro immediato**: `theme-follow` scrive `background-color` e
  `background-opacity` di Ubuntu Dock. Le nuove chiavi `dock-color-*` e `dock-opacity-*` prendono il
  posto di `dock-background-*`.
- **Tolto anche `dockTarget.js`** (riduzione a icona verso il dock): Ubuntu Dock lo fa da sé.
  Sono state ripulite le chiavi vecchie (`dock-minimize-target`, `dock-background-*`).
- **Dash2Dock disinstallato**: lo step lo spegne, lo toglie dalle liste, cancella
  `~/.local/share/gnome-shell/extensions/dash2dock-lite@icedman.github.com` e le sue impostazioni
  dconf. Ubuntu Dock esce da `disabled-extensions`, dove lo metteva la versione di prima.
- Prova di `preflight-shell.sh` e test: clic sulla prima icona di Ubuntu Dock. Ubuntu Dock non è
  più disattivato nelle shell di prova.
- **Rete di sicurezza** dei crash al logout: invariata.

### Prove

- Shell isolata, screenshot:
  - dock in basso, 40 px, Calendario dopo OneDrive, cestino e griglia app in fondo, angoli
    arrotondati;
  - "Stile scuro" attivato: fondo grafite subito (`#1c1c21` 0.55); tornando al chiaro, di nuovo
    `#ffffff` 0.45.
- Prova completa delle estensioni dello step: 8 estensioni, shell di prova viva dopo 16 interazioni.
- `tests/logout-loop.sh` con Ubuntu Dock: 6 chiusure su 6 pulite, senza errori "already disposed".
- Secondo giro degli step: nessuna modifica.

### Applicato nella sessione

- Dash2Dock tolto, Ubuntu Dock attivo con le impostazioni sopra, fondo scuro perché "Stile scuro" è
  attivo.
- **Dal prossimo accesso**:
  - il CSS di angoli e ombre;
  - il nuovo `theme-follow`, perché la shell in esecuzione non ricarica il codice delle estensioni.
- Fino ad allora il colore del dock con "Stile scuro" lo cambia un servizio temporaneo
  (`famiglia-dock-temporaneo`, solo per questa sessione, non nella repo).

## Modifica del 2026-12-03: segnalibri di File e cartelle in italiano

**Sintomo.** In File, i segnalibri Documents, Music, Pictures, Videos e Downloads avevano il
triangolo giallo ("Impossibile trovare ~/Documents").

**Stato reale trovato:**
- `~/.config/user-dirs.dirs` era già giusto: Scrivania, Scaricati, Modelli, Pubblici, Documenti,
  Musica, Immagini, Video.
- Le cartelle italiane esistevano, tutte vuote; le inglesi non c'erano più.
- `user-dirs.locale` era `it_CH`.
- Solo `~/.config/gtk-3.0/bookmarks` puntava ancora ai nomi inglesi.

**Causa.** Al primo accesso la sessione era in inglese, e GNOME (`xdg-user-dirs-gtk`) ha creato i
segnalibri con le cartelle inglesi. Poi lo step 01 ha rinominato le cartelle con
`xdg-user-dirs-update`, che **non aggiorna i segnalibri**. Lo fa solo la finestra di GNOME
"Rinominare le cartelle?", che lo step evita apposta.

**Correzione nello step "Cartelle in italiano" (`configure_user_dirs`, step 01).** Non si ferma più
solo perché `user-dirs.locale` è già italiano. A ogni giro:
1. nomi italiani in `user-dirs.dirs`, se mancano, e `user-dirs.locale` = lingua scelta, così GNOME
   non chiede più di rinominare;
2. per ogni cartella, quella vecchia (nome precedente o nome inglese standard, anche se un'app
   l'ha ricreata dopo):
   - il contenuto, file nascosti compresi, va in quella italiana con `mv -n`;
   - un nome già presente prende il suffisso " (da Documents)";
   - la cartella vecchia si toglie solo se è rimasta vuota, altrimenti l'avviso finale la nomina;
3. segnalibri che puntano alle cartelle vecchie riscritti su quelle italiane:
   - le etichette scelte a mano restano;
   - i doppioni si tolgono;
   - copia del file precedente in `bookmarks.prima-famiglia`.

Vale per gli utenti dell'autoinstall: lo step gira per l'utente che lancia `setup.sh`, qualunque
sia la lingua del suo primo accesso.

**Prove** in una home finta con le cartelle inglesi piene:
- file normali, nascosti e sottocartelle spostati;
- conflitto risolto con "conflitto.txt (da Documents)", senza perdere nessuna delle due versioni;
- cartelle inglesi tolte;
- segnalibri italiani, con l'etichetta "Le mie foto" conservata;
- secondo giro: nessuna modifica.

**Nella sessione:** segnalibri aggiornati, con copia in
`~/.config/gtk-3.0/bookmarks.prima-famiglia`. Non c'era contenuto da spostare. Secondo giro: nulla
da fare.

## Modifica del 2026-12-03: widget sul desktop, anteprima rapida, cursori nel login, niente 28.04

### 1. Widget sul desktop (Famiglia Tweaks, `desktop-widgets`, opzione `DESKTOP_WIDGETS=yes`)

**Scelta dell'estensione.** Valutate su extensions.gnome.org e nei loro repository:

| | GNOME 50 | Manutenzione | Problema |
|---|---|---|---|
| Azclock / Desktop Widgets (`azclock@azclock.gitlab.com`) | sì (v21), anche 51 | ultimo commit 9 novembre 2026, 257 mila download | niente calendario del mese; segnalazione aperta del 4 novembre "il widget meteo chiude la sessione", con la correzione nel codice ma non ancora nella versione pubblicata |
| Glass Widgets | sì | progetto piccolo (7 stelle) | poco provato |
| Desktop Widgets (NiffirgkcaJ) | sì | fermo da aprile 2026 | 10 segnalazioni aperte |

Dopo il crash del dock, **scelto con te** di non aggiungere un'estensione esterna. I widget sono
scritti nell'estensione della repo (`desktopWidgets.js`).

**Cosa fanno**, in alto a destra, in tre schede velate e arrotondate:
- orologio grande (24 h, come il resto) con la data per esteso;
- meteo di `WEATHER_LOCATION`, con la stessa fonte e le stesse descrizioni italiane della notch
  (Open-Meteo);
- calendario del mese, con oggi in un cerchio blu e il fine settimana più chiaro.

Dettagli:
- Testi dalla lingua della sessione. La settimana parte dal giorno indicato dal sistema (lunedì).
- **Chiari o scuri** secondo "Stile scuro": classe CSS cambiata al volo su `color-scheme`.
- Stanno sopra lo sfondo e sotto finestre e icone del desktop: non ricevono clic e non coprono le
  icone, che stanno in una finestra sopra. Con i widget, le icone del desktop (DING) partono
  dall'angolo in alto a sinistra (`start-corner 'top-left'`; prima era in alto a destra).
  *Superato dalla modifica successiva (widget spostabili, sopra le icone, a sinistra della loro
  colonna).*

**Prova** nella shell isolata in italiano, screenshot in chiaro e in scuro:
- "13:57", "Giovedì 3 dicembre";
- Lugano 9°, "Sereno · min 0° max 10°";
- "Dicembre 2026" con L M M G V S D e il 3 evidenziato;
- passando a "Stile scuro" le schede diventano grafite subito.

**Prova completa** delle 8 estensioni superata; secondo giro senza modifiche.

### 2. Anteprima rapida in File

`gnome-sushi` da apt (step 02): barra spaziatrice su un file in File.

### 3. Cursori WhiteSur anche nel login

- Nella sessione c'erano già (step 04, `~/.local/share/icons`). GDM però non legge la home
  dell'utente.
- Lo step 05 ne copia una versione per tutto il sistema in `/usr/share/icons/WhiteSur-cursors`
  (solo se manca o è diversa) e aggiunge `cursor-theme='WhiteSur-cursors'` alla configurazione di
  GDM. Se i cursori non sono installati, la riga non c'è e il login usa quelli di sistema.
- `restore-gdm.sh` toglie anche la copia di sistema. Controllato: la configurazione con la riga
  nuova compila e GDM legge `'WhiteSur-cursors'`.

### 4. Nessun passaggio a Ubuntu 28.04

Lo step 06 aveva già `Prompt=never`, e sul PC era già attivo, ma con due lacune:
- non faceva nulla se il file mancava o non aveva la riga `Prompt`;
- con `AUTO_UPDATES=no` lo saltava.

Ora è uno step a sé ("Nessun passaggio alla versione successiva"):
- corregge la riga, la aggiunge sotto `[DEFAULT]` o crea il file;
- poi verifica.

Provato su 4 file finti (giusto, `Prompt=lts`, senza riga, mancante): sempre `Prompt=never`, e al
secondo giro nessuna modifica. Gli aggiornamenti di sicurezza e le correzioni (unattended-upgrades)
non cambiano. Come riattivare il passaggio: README.

### Applicato e no

- **Applicato, senza sudo:** impostazioni dei widget e icone del desktop a sinistra (subito).
- **I widget compaiono dal prossimo accesso**: la shell in esecuzione non ricarica il codice delle
  estensioni.
- `Prompt=never`: già attivo.
- **Servono root:** `./setup.sh 02 05`, per `gnome-sushi` (e il Calendario, se non era ancora
  installato) e per i cursori del login.

## Modifica del 2026-12-03: widget spostabili, menu col tasto destro, posto accanto alle icone

**Cosa fanno ora i widget** (`desktopWidgets.js`, Famiglia Tweaks versione 6):
- **Si spostano col mouse:** si trascinano con il tasto sinistro e al rilascio si agganciano a una
  griglia invisibile di 24 px.
- **La posizione di ciascuno è salvata** nella nuova chiave `desktop-widgets-layout` (JSON, px
  logici dall'area di lavoro del monitor principale) e resta dopo logout e riavvio. Se la
  risoluzione cambia, i widget restano dentro lo schermo.
- **Tasto destro su un widget:**
  - "Ripristina posizione": torna al posto predefinito;
  - "Nascondi";
  - "Mostra i widget nascosti", che compare solo se ce n'è uno nascosto.
  - Se si nascondono tutti: `gsettings reset org.gnome.shell.extensions.famiglia-tweaks
    desktop-widgets-layout` con lo schema dell'estensione, oppure ripristinarli da un altro widget
    prima di nasconderlo.
- **Posto predefinito:** in alto a destra, uno sotto l'altro, **a sinistra della colonna di icone
  del desktop**. La larghezza della colonna dipende dalla dimensione delle icone di DING.
  - DING torna a partire dall'angolo in alto a destra (`start-corner 'top-right'`, impostato
    esplicitamente: il default di DING è in basso a destra).
  - Annullata la scelta di prima, che spostava le icone a sinistra.

**Livello.** Prima i widget stavano nel gruppo dello sfondo, sotto la finestra trasparente delle
icone di DING, che si prendeva tutti i clic (anche il tasto destro apriva il menu del desktop).
- Ora stanno nel gruppo delle finestre, **subito sopra la finestra di DING e sotto tutte le altre
  finestre**. Ricevono il mouse e non coprono mai le app.
- DING su Wayland non dà il tipo "desktop" alla sua finestra e la toglie da
  `global.get_window_actors()`. La si riconosce dal segno `customJS_ding._keepAtBottom` tra i
  figli di `global.window_group`; il livello si rimette al suo posto a ogni `restacked`.

**Prove** nella shell isolata in italiano, con DING attivo e mouse virtuale:
- **posizione predefinita**: i tre widget a sinistra dell'icona Home, senza coprirla; livello
  sopra DING;
- **trascinamento** dell'orologio: posizione salvata `{"clock":{"x":912,"y":336}}`, multipli
  di 24;
- **tasto destro** sul meteo: menu "Ripristina posizione / Nascondi"; "Nascondi" salva
  `hidden: true`;
- **nuova shell con quelle impostazioni** (come dopo un riavvio):
  - orologio dove era stato lasciato e meteo nascosto;
  - "Mostra i widget nascosti" lo rimette;
  - "Ripristina posizione" riporta l'orologio in colonna;
- **"Stile scuro"**: schede scure subito;
- **prova completa delle estensioni**: superata. Secondo giro dello step: nessuna modifica.

**Nella sessione:** impostazioni applicate e icone del desktop di nuovo dall'alto a destra. I
widget nuovi, spostabili, **si vedono dal prossimo accesso**, perché la shell in esecuzione non
ricarica il codice delle estensioni.

## Modifica del 2026-12-03: "Mostra i widget", Foto OneDrive, niente 28.04

**1. "Mostra i widget".** La richiesta era di metterlo nel menu del tasto destro sullo sfondo, ma quel
menu è di DING, un programma separato (GTK) senza un modo per aggiungere voci. Le alternative erano
modificare i file di DING installati da apt, che ogni aggiornamento sovrascrive, o aprire un menu
nostro al posto del suo. **Scelta concordata:** pulsante nel calendario che si apre dall'orologio in
alto (la notch).
- Il pulsante "Mostra i widget" sta sotto "Oggi" e "Orologi mondiali", con lo stesso aspetto
  (classe del tema `world-clocks-button`), in chiaro e in scuro. È visibile **solo se almeno un
  widget è nascosto**.
- Il clic chiude il calendario e rimostra tutti i widget, ognuno **nella posizione salvata**.
- È nel menu dell'orologio di GNOME, quindi c'è anche con `NOTCH=no`.
- Prove nella shell isolata, con i tre widget nascosti e il calendario salvato in (600, 300):
  pulsante visibile, clic, i tre widget di nuovo visibili, il calendario al suo posto e
  `desktop-widgets-layout` = `{"calendar":{"x":600,"y":300}}`. Riaperto il calendario, il pulsante non
  c'è più.
- Famiglia Tweaks versione 7.

**2. Foto OneDrive** (`https://photos.onedrive.com/`), app web come le altre (step 03, id
`onedrive-foto`, `StartupWMClass=chrome-photos.onedrive.com__-Default`).
- Icona nuova `assets/webapps/onedrive-foto.svg`.
- Nel dock subito dopo OneDrive (`DOCK_FAVORITES`), in `WEBAPPS` e tra i valori accettati.
- Corretto un difetto che sarebbe comparso con questo id: lo step decideva se un'app era scelta con
  `grep -w`, che considera il trattino un separatore. Così `onedrive` risultava presente anche con la
  sola `onedrive-foto`, e togliere OneDrive da `WEBAPPS` non l'avrebbe tolta. Ora il confronto è
  esatto, parola per parola.
- Step 03 eseguito due volte: il secondo giro non cambia nulla. Nella sessione: app e dock
  applicati.

**3. Nessun passaggio a 28.04.** Era già fatto (modifica precedente, step "Nessun passaggio alla
versione successiva" in `06-updates.sh`, sezione "Passare alla LTS successiva" nel README).
Ricontrollato: `/etc/update-manager/release-upgrades` sul PC ha `Prompt=never`. Nessun comando sudo
da lanciare.

**Prova completa delle 8 estensioni** superata; secondo giro degli step senza modifiche.

## Modifica del 2026-12-03: stili Chiaro, Scuro, OLED, Glass

**Selettore.** Nel menu rapido il pulsante "Stile" prende il posto di "Stile scuro", che resta
nascosto e torna se l'estensione si spegne. Ha quattro voci, con il pallino su quella attiva e
icona e sottotitolo dello stile; il cambio è immediato.
- Lo stile è nella chiave `style` di Famiglia Tweaks (`styles.js`, funzione `theme-follow`, versione 8).
- Resta allineato con lo "Stile scuro" di GNOME: Scuro e OLED mettono `prefer-dark`. Se
  Impostazioni cambia lo stile scuro, si passa a Scuro o a Chiaro.

**OLED**, con le regole della variante OLED della repo personale di riferimento:
- **Shell:** classe `.famiglia-oled` su `Main.uiGroup`, sopra WhiteSur-Dark. Nero puro per menu,
  calendario, notifiche, menu rapido, finestre di dialogo e panoramica; bordi sottili bianchi;
  testo bianco, secondario `#b4b4b4`; accento blu `#0a84ff` per oggi e per i pulsanti attivi.
- **Widget** neri con bordo sottile.
- **Dock** `#000000` opacità 1, con bordo bianco al 24%: su uno sfondo nero il fondo del dock non
  si distingue, il bordo sì.
- **App GTK3:** tema `~/.themes/WhiteSur-Dark-OLED` (WhiteSur-Dark più `themes/oled/gtk-3.0.css`),
  messo in `gtk-theme`. Cambiano subito.
- **App GTK4/libadwaita:** `~/.config/gtk-4.0/famiglia-oled.css` (gtk-Dark.css di WhiteSur più
  `themes/oled/gtk-4.0.css`). Con OLED l'estensione fa puntare lì il collegamento `gtk-dark.css`,
  e lo rimette su `gtk-Dark.css` con gli altri stili; non tocca mai un file vero dell'utente. Le
  app già aperte lo leggono alla riapertura.
- I due file li scrive il nuovo step di 04 "Nero OLED per le app".

**Glass**, sopra WhiteSur-Light: calendario, menu rapido, widget e dock velati di bianco al 55-62%
sopra la sfocatura di ciò che sta dietro (`Shell.BlurEffect`, modo BACKGROUND, raggio 36).
- Testo scuro: anche sopra uno sfondo nero il fondo risultante resta grigio chiaro.
- **Sfocatura nei menu.** GNOME disegna i menu sempre in un buffer a parte
  (`set_offscreen_redirect(ALWAYS)` in `boxpointer.js`), dove la sfocatura non vede cosa c'è dietro.
  Nella prima prova il calendario era velato ma non sfocato (stelle nitide). Con Glass il buffer
  serve solo durante le dissolvenze (`AUTOMATIC_FOR_OPACITY`); fuori da Glass si rimette
  `ALWAYS`. Verificato con gli screenshot.
- **Quando è offerto:** sezione "Stile Glass: quando c'è" del README. Si controlla all'avvio
  dell'estensione:
  - grafica accelerata: `CoglDriver.is_hardware_accelerated()`, false con llvmpipe;
  - RAM: `MemTotal` di almeno 7 GiB.
  - `glass-mode`: `auto` / `force` / `off`, da `GLASS=auto|force|no` nel setup.
  - Questa VM (hyperv_drm, llvmpipe, 7,2 GiB): Glass nascosto, riga nel log
    `stile Glass nascosto (grafica software, RAM 7.2 GiB)`.

**Setup.** `THEME=light|dark|oled|glass`, default `light`; `GLASS=auto|force|no`.
- `oled` fa partire anche il login scuro e lo sfondo notte.
- Il dock è impostato secondo lo stile.

**Prove nella shell isolata,** con screenshot di calendario, widget e dock aperti e del menu rapido
per ogni stile:
- **Glass in automatico:** nel selettore Chiaro, Scuro e OLED, "Stile scuro" di GNOME nascosto.
- **Chiaro → Scuro da Impostazioni** (color-scheme): `style=dark`, GTK WhiteSur-Dark, dock
  `#1c1c21`/0.55.
- **→ OLED dal selettore:** `prefer-dark`, GTK `WhiteSur-Dark-OLED`, dock `#000000`/1, classe
  `famiglia-oled`.
- **→ Glass dal selettore,** con `glass-mode force`: `default`, WhiteSur-Light, dock `#ffffff`/0.38,
  sfocatura su menu, widget e dock.
- **Ritorno a Chiaro:** sfocatura tolta e buffer dei menu di nuovo `ALWAYS`.
- **Prova completa delle 8 estensioni:** superata; secondo giro degli step senza modifiche.

**Nella sessione:** applicato con lo stile attuale (Scuro). Selettore e stili nuovi si vedono dal
prossimo accesso.

## Modifica del 2026-12-03: orologio con la sola ora, doppio clic sui widget

**Orologio.** Mostra solo l'ora, perché la data c'è già nel calendario. La scheda è più bassa: 100 px
invece di 138.

**Doppio clic su un widget** (Famiglia Tweaks versione 9):
- calendario → GNOME Calendar (`org.gnome.Calendar`);
- orologio → GNOME Orologi (`org.gnome.clocks`);
- meteo → GNOME Meteo (`org.gnome.Weather`).
- Se l'app manca, compare un avviso "… non è installato", invece di non succedere niente.

**Come non disturba il trascinamento.** Vale come doppio clic solo un secondo clic:
- entro il tempo del doppio clic di GNOME (`double-click-time`, qui 600 ms);
- nello stesso punto (8 px);
- dopo un primo clic **senza trascinamento**.

Il secondo clic non avvia nessun trascinamento.

**Step 02 "Orologi e Meteo":**
- installa `gnome-clocks` e `gnome-weather` da apt (Orologi c'era già);
- in Meteo scrive la località di `WEATHER_LOCATION` (Lugano), cercata nel database di GWeather e
  serializzata come fa Meteo:
  `[<(uint32 2, <('Lugano', 'LSZA', true, [(0.8028…, 0.1564…)], …)>)>]`, verificato come `av`
  valido;
- la scrive solo se Meteo non ha ancora località: quelle aggiunte a mano restano.

**Prove nella shell isolata,** con mouse virtuale e screenshot:
- doppio clic su orologio, meteo e calendario: aperte le tre app giuste;
- trascinamento dell'orologio seguito subito da un clic: nessuna app aperta, posizione salvata e
  agganciata alla griglia;
- due clic a 1,3 s di distanza: nessuna app;
- screenshot: orologio con la sola ora, più basso;
- prova completa delle 8 estensioni: superata.

**Nella sessione:** estensione aggiornata, visibile dal prossimo accesso. Meteo si installa con
`./setup.sh 02` (sudo).

## Modifica del 2026-12-03: il dock ricompare toccando il bordo (anche via RDP)

**Problema.** Con una finestra massimizzata o a schermo intero, portando il mouse in basso il dock
non ricompariva (provato via RDP).

**Causa** (codice di Ubuntu Dock, `docking.js`):
- con `require-pressure-to-show true` (il valore di Ubuntu) il dock nascosto esce solo quando il
  mouse spinge contro una barriera di pressione;
- la barriera conta il movimento *relativo* del puntatore oltre il bordo;
- via RDP o in una VM il puntatore arriva in posizione *assoluta*: si ferma sul bordo e la
  pressione non si accumula, quindi il dock non esce.

**Correzione** (step "Dock" di 04):
- `require-pressure-to-show false`: Ubuntu Dock usa allora il controllo del bordo (dwell). Il dock
  esce appena il mouse tocca l'ultima riga in basso, dopo `show-delay` 0,15 s.
- `autohide-in-fullscreen false`, esplicito: con il dwell, nelle finestre davvero a schermo intero
  (F11, video) il dock non esce (`_dockDwellTimeout` lo controlla).

**Prova nella shell isolata**, puntatore virtuale in posizione assoluta come via RDP, finestra
ridimensionabile massimizzata (dock nascosto da intellihide):

| | mouse al bordo, finestra massimizzata | mouse al bordo, schermo intero |
|---|---|---|
| prima (pressione) | dock **nascosto** (problema riprodotto) | nascosto |
| ora (senza pressione) | dock **mostrato** (screenshot) | **nascosto** |

**Nella sessione:** applicato subito. Ubuntu Dock legge le chiavi al volo; il secondo giro dello
step non cambia nulla.

## Modifica del 2026-12-03: musica, volume e luminosità nella notch

**Cosa è acceso** (codice già presente in Famiglia Tweaks, prima spento da 04):
- **`NOTCH_MEDIA=yes`** (chiave `notch-music`): quando un lettore MPRIS suona o è in pausa (Spotify,
  Chrome, Firefox…), nella notch chiusa compaiono a sinistra la copertina tonda e a destra le
  barrette dell'equalizzatore. Nella notch aperta: copertina grande, titolo, artista e indietro /
  play-pausa / avanti.
- **`NOTCH_SLIDERS=yes`** (chiave `notch-osd`): i cambi di volume e luminosità dai tasti si vedono
  nella notch (icona più barra) al posto dell'OSD di GNOME. Nella notch aperta ci sono i cursori,
  e la rotellina sopra la notch regola il volume.
- Entrambe attive di default e controllate da `check_options`.

**Tolti dal menu rapido** (`islandsPanel.js`, versione 10): con `notch-osd` attiva, i cursori del
volume in uscita e della luminosità non compaiono più nel menu rapido.
- GNOME li rimette visibili da solo (cambio dell'uscita audio, sensore della luminosità), quindi a
  ogni `notify::visible` si rinascondono.
- Spegnendo la funzione tornano com'erano: quello che GNOME aveva nascosto resta nascosto.
- Resta il cursore del **microfono**, che GNOME mostra solo mentre un'app registra.

**Prova nella shell isolata** con un lettore finto (`tests/mpris-finto.py`, MPRIS sul bus della
prova, copertina generata) e screenshot:
- **musica:** "Canzone di prova – Orchestra Famiglia" in riproduzione, con copertina; notch chiusa
  con copertina e barrette verdi;
- **notch aperta:** data, ora e meteo, cursore del volume, poi titolo, artista e i tre comandi;
- **clic su "avanti":** il lettore riceve `Next` e la notch passa a "Seconda canzone – Coro di
  prova";
- **volume che cambia** (`osdWindowManager.showAll`, come fanno i tasti): la notch si apre in modo
  `osd` con icona e barra al 60%;
- **menu rapido:** cursore del volume (`OutputStreamSlider`) e della luminosità (`BrightnessItem`)
  nascosti. Spegnendo `notch-osd` il volume torna; la luminosità resta nascosta, perché nella shell
  di prova non c'è uno schermo con luminosità regolabile e GNOME l'aveva già nascosta;
- **prova completa delle 8 estensioni:** superata; secondo giro dello step senza modifiche.

**Nella sessione:** chiavi accese. La versione in esecuzione le legge al volo, quindi musica e
volume nella notch sono attivi da subito. I cursori spariscono dal menu rapido dal prossimo accesso.

## Modifica del 2026-12-03: scrivanie dinamiche (WORKSPACES)

Lo step "Semplicità" di 04 limitava a una sola scrivania. Ora dipende dalla nuova opzione
`WORKSPACES`:
- **`dynamic`** (default), come GNOME:
  - `org.gnome.mutter dynamic-workspaces true`: una scrivania nuova si aggiunge quando l'ultima si
    riempie, e quelle vuote spariscono;
  - `num-workspaces` torna al default, perché con le scrivanie dinamiche non conta;
  - il popup di GNOME al cambio di scrivania torna visibile (`workspace-popup` di Just Perfection
    al default), così si vede su quale scrivania si è;
- **`single`**, come prima: una sola scrivania, nessun popup.

L'opzione è controllata da `check_options` (un valore sbagliato ferma il setup) e documentata nel
README.

**Nella sessione:** applicato. `dynamic-workspaces` era già `true`, mentre `num-workspaces` (1) e
`workspace-popup` (false) sono tornati al default; mutter li legge al volo. Il secondo giro dello
step non cambia nulla.

## Modifica del 2026-12-03: via Glass, dock più corto, Chrome Classico, Programmi extra senza blocchi, sfondo del blocco da File

### 1. Stile Glass tolto

Restano **Chiaro, Scuro, OLED**.

- `styles.js` riscritto senza Glass: niente controllo di grafica e RAM, niente sfocature, niente
  cambio dell'offscreen redirect dei menu. Selettore, nero OLED, `gtk-dark.css` per GTK4 e legame
  con lo "Stile scuro" di GNOME restano come prima.
- Tolti: classe `.famiglia-glass` e regole CSS, classe e sfocatura dei widget, chiavi `glass-mode`,
  `dock-color-glass`, `dock-opacity-glass`, scelta `glass` di `style`, opzione `GLASS` del setup,
  `THEME=glass`, sezione "Stile Glass" del README. Famiglia Tweaks versione 11.
- **Chi aveva Glass:** un valore `glass` rimasto in dconf vale Chiaro (o Scuro, se lo stile scuro di
  GNOME è attivo). Lo step 04 cancella le tre chiavi vecchie.

### 2. Dock

Preferiti: Chrome, Firefox, WhatsApp, YouTube, OneDrive, Calendario, OnlyOffice, File, Impostazioni.
Facebook, Instagram e Foto OneDrive escono dal dock (`DOCK_FAVORITES` in `setup.sh` e 04) ma restano
installate e si trovano nella griglia delle app (`WEBAPPS` non cambia).

### 3. Chrome: tema Classico e colori del sistema

Nuovo step "Chrome: aspetto" in 02.
- **Dove:** `initial_preferences` accanto all'eseguibile di Chrome (`/opt/google/chrome/`).
  Chrome lo legge quando crea un profilo: vale per ogni utente nuovo e per chi apre Chrome la prima
  volta. Chi l'ha già usato tiene le sue scelte.
- **Cosa:** `extensions.theme.system_theme` 0 = Classico (1 = GTK, 2 = Qt) e
  `browser.theme.color_scheme2` 0 = segue il sistema. Nomi presi dal binario di Chrome 158.
- **Perché non una policy:** non esiste una policy per il tema, e una policy bloccherebbe la scelta.
- Il file non appartiene al pacchetto (`dpkg -S` non lo trova): gli aggiornamenti di Chrome non lo
  toccano.

**Prove** (copia di Chrome nello scratchpad con il file accanto, shell headless in stile scuro):
- profilo nuovo creato con `system_theme 0` e `color_scheme2 0`;
- finestra con schede e barra di Chrome (Classico, non GTK), scura perché il sistema è scuro;
- la finestra "Termini di servizio aggiuntivi" del primo avvio compare anche senza il file: è di
  Chrome, non di questa modifica.

### 4. Programmi extra: l'installazione di Discord si sospendeva

**Causa.** La parte di root ereditava il terminale. apt/dpkg (domanda sui conffile, apt-listchanges,
debconf) possono leggere da lì; se il processo non è nel gruppo in primo piano del terminale, il
kernel lo ferma (SIGTTIN, stato `T`) e resta fermo per sempre.

**Correzione** in `famiglia-programmi-extra`:
- la parte di root si rilancia con `setsid` (sessione propria, nessun terminale) e stdin da
  `/dev/null`: una lettura dal terminale fallisce subito invece di fermare il processo;
- `DEBIAN_FRONTEND=noninteractive`, `DEBCONF_NONINTERACTIVE_SEEN=true`,
  `APT_LISTCHANGES_FRONTEND=none`, `NEEDRESTART_MODE=a`, `UCF_FORCE_CONFFOLD=1`;
- apt con `--force-confdef --force-confold` (conffile: si tiene quello presente) e
  `DPkg::Lock::Timeout=600` (aspetta gli aggiornamenti automatici invece di fallire);
- snap e flatpak (`--noninteractive`) con stdin da `/dev/null`;
- ogni programma gira in un processo a parte (`--root-uno`) con `timeout` di 30 minuti
  (`FAMIGLIA_EXTRA_TIMEOUT`): oltre, è "NON installato" con la riga nel log, non un'attesa infinita;
- Claude Code: l'installer si scarica e gira con `setsid`, stdin vuoto e lo stesso tempo massimo
  (prima era `curl | bash`).

**Prove** (senza root):
- lettura da `/dev/tty` in una sessione `setsid`: errore immediato, nessun blocco;
- stdin `/dev/null`: `read` finisce subito;
- `timeout`: esce con 124;
- `apt-get -s install` accetta tutte le opzioni;
- `--root-uno` senza root: rifiutato (uscita 2);
- simulazione completa (`FAMIGLIA_EXTRA_PROVA`) con un errore: riepilogo corretto.
- **Non provato:** un'installazione vera (serve root).

### 5. "Imposta come sfondo del blocco" in File

Script di Nautilus `scripts/tools/imposta-sfondo-blocco`, installato dallo step "Schermata di blocco"
come `~/.local/share/nautilus/scripts/Imposta come sfondo del blocco`.
- **Uso:** tasto destro su un'immagine ▸ **Script** ▸ "Imposta come sfondo del blocco". Nautilus
  mette gli script in quel sottomenu.
- **Cosa fa, senza sudo:**
  - copia l'immagine in `~/.local/share/backgrounds/famiglia/blocco/` con un nome nuovo ogni volta,
    perché la shell tiene in memoria le immagini per percorso; le copie precedenti si cancellano;
  - scrive `background-file` dell'estensione del blocco;
  - mostra una notifica.
- **Quando si vede:** dal blocco successivo (Super+L), senza uscire dalla sessione.
- **Errori:** file che non è un'immagine (jpg, png, webp, bmp, tiff, gif) o non locale: messaggio
  in italiano, niente cambia.
- **Rilanciando lo step 04:** un'immagine scelta così resta; vince solo `LOCK_WALLPAPER` data
  esplicitamente. Con `LOGIN_STYLE=default` la voce viene tolta.
- **Login (GDM):** non cambia, perché è di sistema e serve root (`05-login.sh`).

**Prove** (shell headless, dati in una cartella temporanea):
- un file di testo è rifiutato (uscita 1);
- `alba.jpg`, poi blocco: sfondo alba;
- `notte.jpg`, poi un nuovo blocco nella stessa sessione: sfondo notte, rimasta una sola copia.
- Per lo scatto a schermo bloccato serve togliere nella prova la dissolvenza al nero di GNOME
  (`_shortLightbox`); D-Bus ed Eval non funzionano a schermo bloccato.

### Applicato in questa sessione

- Step 04 "Famiglia Tweaks", "Schermata di blocco" e "Dock: preferiti" (con `THEME=oled`, lo stile in
  uso): chiave `glass-mode` cancellata, preferiti nel nuovo ordine, voce di File installata. Il
  secondo giro non cambia nulla.
- Lo step ha messo lo sfondo di default per OLED (notte) al posto di `lago.jpg`: rimesso a mano
  `lago.jpg`.
- Famiglia Tweaks 11 è installata e parte al prossimo accesso.
- Chrome e Programmi extra richiedono root: `./setup.sh 02 08`.

## Cosa non è stato provato

- **La sessione reale dopo logout/login.** La VM era usata via RDP, quindi lingua, tema ed
  estensioni sono stati visti solo nella shell headless. Dopo il riavvio i menu saranno in italiano:
  nella prova erano in inglese perché la sessione era partita prima del cambio di lingua.
- **La schermata di login vera.** La configurazione GDM è validata (compilata e riletta), ma non vista.
- **Login a Tailscale** e un collegamento RDP attraverso Tailscale: servono un account e un secondo
  dispositivo. Va fatto alla consegna.
- **Un'installazione reale con la chiavetta.** Il comportamento dell'installer è ricavato da quello
  del sistema personale, già usato con lo stesso schema (identity + storage interattivi).

## Installazione automatica (chiavetta)

| File | Cosa fa |
|---|---|
| `autoinstall/autoinstall.yaml` | risposte per l'installer di Ubuntu Desktop. **È l'unico file da copiare sulla chiavetta** |
| `autoinstall/firstboot.sh` | primo avvio: git e curl, clone della repo pubblica, `./setup.sh`. Incorporato nello yaml |
| `autoinstall/check.sh` | verifica dello yaml; `--sync` ricopia `firstboot.sh` dentro lo yaml |

**Dopo ogni modifica a `firstboot.sh`** lancia `autoinstall/check.sh --sync`: sulla chiavetta c'è
solo lo yaml.

### Cosa decide il file e cosa chiede l'installer

| Voce | Valore |
|---|---|
| Lingua e formati | `it_CH.UTF-8` |
| Fuso orario | `Europe/Zurich` |
| Tastiera | `ch`, Svizzera tedesca. Per la francese: `variant: fr` nello yaml e `KEYBOARD=ch-fr` in `setup.sh` |
| Aggiornamenti, driver | tutti gli aggiornamenti; driver aggiuntivi (NVIDIA, Wi-Fi) |
| **Chiesti** | **nome, nome del PC, nome utente, password** (identity) e **disco** (storage) |

Quando `storage` è interattivo, l'installer ignora qualsiasi configurazione del disco nel file.

1. La pagina dei dischi propone "Cancella il disco e installa Ubuntu".
2. Con più dischi interni chiede quale usare. È preselezionato il primo dell'elenco: controlla nome e
   dimensione.
3. Prima di scrivere c'è sempre il riepilogo con il pulsante **Installa**: è la conferma.

**Rete**: con il cavo va da sé. Con il Wi-Fi, collegati dal menu in alto a destra della sessione live
**prima di Installa**.

### Primo avvio

L'installer scrive `/usr/local/bin/famiglia-firstboot` e `/etc/xdg/autostart/famiglia-firstboot.desktop`.
Al primo login dell'utente si apre un terminale che fa questi passi:

1. Aspetta la rete. Dopo circa un minuto chiede di collegare il Wi-Fi e premere Invio.
2. Chiede **una volta** la password (sudo).
3. Installa git e curl e clona `https://github.com/MauroCoda/dotfiles-famiglia.git` in
   `~/dotfiles-famiglia`. Non serve **nessun login**: la repo è pubblica.
4. Lancia `./setup.sh` (tutti gli step).
5. Se tutto va bene, spegne l'avvio automatico e dice di **riavviare**. Se qualcosa va storto,
   l'avvio automatico resta attivo e riparte al login successivo. Si può anche rilanciare subito a
   mano con `famiglia-firstboot`.

### Preparare la chiavetta (da Windows)

1. Scarica la ISO **Ubuntu 26.04 Desktop** (amd64) da ubuntu.com.
2. **Rufus**: Device = la chiavetta, che verrà cancellata; Boot selection = la ISO; GPT, UEFI, FAT32.
   Premi START.
3. Alla domanda "ISOHybrid image detected" scegli **"Write in ISO Image mode (Recommended)"**, non DD.
4. Copia `autoinstall.yaml` **nella radice** della chiavetta, accanto a `boot`, `casper` ed `EFI`.
   Controlla che Windows non l'abbia rinominato `autoinstall.yaml.txt`.
5. **Non usare Ventoy**: il file non verrebbe trovato.
6. Avvia il PC dalla chiavetta (F12, F2 o Esc, secondo il modello) e scegli "Try or Install Ubuntu".

Se compare la pagina "Come vuoi installare Ubuntu?", il file non è stato letto. In quel caso:

1. Scegli **"Automatizzata con file autoinstall"**.
2. Seleziona il file dalla chiavetta (`/cdrom/autoinstall.yaml`).

Non scegliere "Installazione interattiva": ignorerebbe il file.

## Passi manuali alla consegna

1. **Riavvia** dopo il primo `setup.sh`: lingua, tema ed estensioni partono dal login successivo.
2. Nella sessione dell'utente di famiglia, apri un terminale e lancia **`famiglia-assistenza`**:
   - `sudo tailscale up` mostra un link per il login a Tailscale: aprilo e accedi con l'account che
     userai per l'assistenza;
   - chiede utente e password per il Desktop remoto (almeno 12 caratteri, diversi da quelli del PC);
   - per controllare tutto dopo: `famiglia-assistenza stato`.
3. Dal tuo PC, con Tailscale attivo, collegati con un client RDP all'indirizzo Tailscale del PC,
   porta 3389:
   - client: Remmina, Connessione Desktop remoto di Windows o Windows App;
   - il primo collegamento mostra l'impronta del certificato: confrontala con quella di
     `famiglia-assistenza stato`.
4. Apri una volta ciascuna app web per accedere:
   - WhatsApp: con il QR dal telefono;
   - Facebook, Instagram, OneDrive: con le credenziali dell'utente;
   - in Chrome, conviene accedere prima al profilo Google se si vuole la sincronizzazione.
5. **Sessione remota a schermo bloccato.** Con il Desktop remoto per utente, ci si collega alla
   sessione già aperta. Se il PC è sulla schermata di login, prima serve che qualcuno entri.

## Pulizia fatta dopo le prove nella VM

- La regola sudo temporanea `/etc/sudoers.d/90-prova-famiglia` è stata **rimossa**.
- Nella VM il firewall è acceso con `RDP_ALLOW_LAN=yes`, perché la VM è usata via RDP dalla rete
  locale. Su un PC di famiglia il default è `no`: il Desktop remoto passa solo da Tailscale.
