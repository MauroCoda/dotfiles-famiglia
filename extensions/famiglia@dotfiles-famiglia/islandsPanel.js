// Barra in alto "a isole" con notch: il pannello diventa trasparente (lo
// sfondo sfocato di Blur my Shell sul pannello va spento da 04-look.sh);
// l'indicatore delle scrivanie a sinistra resta nudo (solo lineetta e
// puntini, nessuna isola né effetto hover), gli indicatori a destra sono
// un'isola nero pece arrotondata che al passaggio del mouse si ingrandisce
// un poco con una molla; l'orologio è una notch nero pece attaccata al bordo
// superiore (Dynamic Island).
// - passando il mouse sulla notch, un "widget" della stessa forma e colore si
//   apre sopra di lei con una molla (verso il basso e in larghezza): a
//   sinistra giorno della settimana / numero del giorno grande / mese, a
//   destra l'ora digitale grande; il contenuto compare in dissolvenza dopo
//   l'inizio dell'espansione e la notch si richiude al contrario quando il
//   mouse va via;
// - al clic (anche a widget aperto) il calendario "esce" dalla notch: parte
//   largo come la notch e alto quasi zero, si apre a misura con una molla
//   leggera, il contenuto compare con un piccolo ritardo; chiudendo rientra;
// - il pannello è alto quanto la notch, quindi le finestre ingrandite
//   restano sotto (lo strut del pannello riserva lo spazio).
// Il widget è un attore "chrome" proprio sopra la notch: nessun widget della
// shell viene spostato o riparentato; espansione, chiusura e apertura del
// calendario partono sempre da un timeout/idle, mai dentro un gestore di
// eventi.
//
// Funzioni in più della notch (ognuna si accende/spegne da gsettings, i dati
// arrivano da notchServices.js):
// - musica (MPRIS): nella notch compatta copertina rotonda a sinistra e
//   barrette dell'equalizzatore a destra (ferme in pausa); nel widget aperto
//   copertina grande, titolo, artista e indietro / play-pausa / avanti;
// - meteo (Open-Meteo): icona e temperatura accanto all'ora; nel widget aperto
//   anche minima/massima e descrizione;
// - avvisi: caricatore collegato, batteria scarica: la notch si apre da sola
//   per qualche secondo;
// - batteria in carica sotto la soglia: un "serpente" di luce verde gira lungo
//   il bordo della notch; a soglia raggiunta il bordo resta verde fisso.
// Tutte le animazioni nuove sono solo trasformazioni e opacità (le barrette
// e il serpente con Clutter.KeyframeTransition in loop): nessun relayout a
// ogni fotogramma.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import Shell from 'gi://Shell';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {PopupAnimation} from 'resource:///org/gnome/shell/ui/boxpointer.js';
import {formatDateWithCFormatString} from 'resource:///org/gnome/shell/misc/dateUtils.js';
import {InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';
import {OsdWindowManager} from 'resource:///org/gnome/shell/ui/osdWindow.js';
import {Slider} from 'resource:///org/gnome/shell/ui/slider.js';

import {CURVES, OPEN_MS, CLOSE_MS, easeCurve, retune} from './animations.js';
import {BatteryWatcher, MusicWatcher, NotchDBusService, WeatherWatcher} from './notchServices.js';
import {LevelControls} from './notchLevels.js';

const NOTCH_MIN_SCALE_Y = 0.06;  // altezza iniziale del calendario (frazione)
const CONTENT_DELAY = 110;       // ms prima che il contenuto del calendario compaia
const ISLAND_HOVER_SCALE = 1.05; // isola di destra al passaggio del mouse
const WIDGET_W = 330;            // misure del widget aperto
const WIDGET_H = 120;
const EXPAND_MS = 460;           // espansione della forma (molla con superamento)
const CONTENT_DELAY_MS = 130;    // il contenuto compare poco dopo l'inizio
const COLLAPSE_MS = 300;         // chiusura complessiva
// molla marcata: supera la misura finale (~8%) e si assesta
const ISLAND_SPRING = [0.32, 1.45, 0.45, 1];
const EXPAND_DELAY = 80;         // ms di mouse sulla notch prima di aprire il widget
const COLLAPSE_DELAY = 150;      // ms di mouse fuori prima di richiudere
const ALERT_MS = {battery: 3500, 'battery-low': 4000, 'battery-critical': 5000};   // durata degli avvisi
const NOTCH_RADIUS = 16;         // angoli in basso della notch (stylesheet.css)
const SNAKE_MS = 2600;           // un giro del serpente lungo il bordo
const SNAKE_DOTS = 8;
const HALO = 4;                  // px dell'alone attorno al bordo verde fisso
const DEMO_TIMEOUT_S = 20;       // lo stato finto della batteria scade se non viene rinnovato
const PULSE_MS = 500;            // batteria critica: mezza pulsazione (1 s andata e ritorno)
const PULSE_MIN_OPACITY = 60;
const OSD_MS = 1500;             // volume/luminosità nella notch: si richiude dopo l'ultimo cambio
const OSD_TRACK_W = 150;         // px, barra del livello
const EQ_FRAMES = [              // barrette: scala verticale nel tempo (loop)
    [0.35, 1.0, 0.55, 0.85, 0.35],
    [0.8, 0.4, 1.0, 0.5, 0.8],
    [0.5, 0.75, 0.35, 1.0, 0.5],
];
const EQ_MS = [820, 700, 940];

// GValue del tipo della proprietà animata (scale-* è double, translation-* float)
function gv(type, v) {
    const g = new GObject.Value();
    g.init(type);
    if (type === GObject.TYPE_FLOAT)
        g.set_float(v);
    else
        g.set_double(v);
    return g;
}

// Transizione a fotogrammi chiave in loop su una proprietà (scale-y,
// translation-x, ...): values[i] al tempo times[i] (0..1).
function loopKeyframes(actor, name, prop, values, times, duration, delay, mode) {
    const type = prop.startsWith('translation') ? GObject.TYPE_FLOAT : GObject.TYPE_DOUBLE;
    const t = new Clutter.KeyframeTransition({property_name: prop, duration, delay, repeat_count: -1});
    t.set_interval(Clutter.Interval.new_with_values(type, gv(type, values[0]), gv(type, values[values.length - 1])));
    // set_values crea gli intervalli dei fotogrammi: set_key_frame da solo
    // presuppone che esistano già (Clutter-CRITICAL)
    const inner = times.slice(1, -1);
    t.set_key_frames(inner);
    t.set_values(values.slice(1, -1).map(v => gv(type, v)));
    t.set_modes(inner.map(() => mode));
    actor.remove_transition(name);
    actor.add_transition(name, t);
}

function setCover(widget, path, size) {
    // background-image + border-radius: St ritaglia l'immagine sugli angoli
    widget.set_style(path
        ? `background-image: url("file://${path.replace(/"/g, '%22')}"); background-size: cover; width: ${size}px; height: ${size}px;`
        : `width: ${size}px; height: ${size}px;`);
}

// Il widget sopra la notch. Per le prestazioni (VM senza GPU) niente
// animazioni di larghezza/altezza: il contenitore ha già la misura finale e
// si anima solo con scala e opacità.
//  - _shape: la forma nero pece; a riposo è scalata alla misura della notch
//    (perno in alto al centro) e si espande a 1 con una molla che supera la
//    misura finale e si assesta. Gli angoli sono quelli della misura finale:
//    scalati, all'inizio sono piccoli e si arrotondano man mano che cresce;
//  - _small: l'orologio piccolo, nella zona della notch, sfuma all'inizio;
//  - _big: blocco data + ora grande, compare con dissolvenza e zoom.
const NotchWidget = GObject.registerClass(
class NotchWidget extends St.Widget {
    _init() {
        super._init({
            style_class: 'macos-notch-widget',
            reactive: true,
            track_hover: true,
            visible: false,
        });
        this._shape = new St.Widget({style_class: 'macos-notch-shape'});
        this.add_child(this._shape);
        this._small = new St.Label({style_class: 'macos-notch-small'});
        this.add_child(this._small);

        this._big = new St.BoxLayout({style_class: 'macos-notch-big', opacity: 0});
        const cal = new St.BoxLayout({style_class: 'macos-notch-cal', orientation: Clutter.Orientation.VERTICAL, y_align: Clutter.ActorAlign.CENTER});
        this._weekday = new St.Label({style_class: 'macos-notch-weekday'});
        this._day = new St.Label({style_class: 'macos-notch-day'});
        this._month = new St.Label({style_class: 'macos-notch-month'});
        cal.add_child(this._weekday);
        cal.add_child(this._day);
        cal.add_child(this._month);
        this._big.add_child(cal);
        this._big.add_child(new St.Widget({style_class: 'macos-notch-sep', y_align: Clutter.ActorAlign.CENTER}));
        this._time = new St.Label({style_class: 'macos-notch-time', y_align: Clutter.ActorAlign.CENTER});
        this._big.add_child(this._time);

        // meteo (a destra dell'ora)
        this._wxSep = new St.Widget({style_class: 'macos-notch-sep', y_align: Clutter.ActorAlign.CENTER, visible: false});
        this._big.add_child(this._wxSep);
        this._wx = new St.BoxLayout({style_class: 'macos-notch-wx', orientation: Clutter.Orientation.VERTICAL, y_align: Clutter.ActorAlign.CENTER, visible: false});
        const wxRow = new St.BoxLayout({style_class: 'macos-notch-wx-row'});
        this._wxIcon = new St.Icon({style_class: 'macos-notch-wx-icon'});
        this._wxTemp = new St.Label({style_class: 'macos-notch-wx-temp', y_align: Clutter.ActorAlign.CENTER});
        wxRow.add_child(this._wxIcon);
        wxRow.add_child(this._wxTemp);
        this._wxRange = new St.Label({style_class: 'macos-notch-wx-range'});
        this._wxDesc = new St.Label({style_class: 'macos-notch-wx-desc'});
        this._wx.add_child(wxRow);
        this._wx.add_child(this._wxRange);
        this._wx.add_child(this._wxDesc);
        this._big.add_child(this._wx);

        // musica (sotto data/ora): copertina, titolo, artista, comandi
        this._music = new St.BoxLayout({style_class: 'macos-notch-music', visible: false});
        this._mCover = new St.Widget({style_class: 'macos-notch-mcover', y_align: Clutter.ActorAlign.CENTER});
        const mText = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, x_expand: true, y_align: Clutter.ActorAlign.CENTER, style_class: 'macos-notch-mtext'});
        this._mTitle = new St.Label({style_class: 'macos-notch-mtitle'});
        this._mArtist = new St.Label({style_class: 'macos-notch-martist'});
        for (const l of [this._mTitle, this._mArtist])
            l.clutter_text.ellipsize = 3;   // Pango.EllipsizeMode.END
        const controls = new St.BoxLayout({style_class: 'macos-notch-mcontrols'});
        const button = icon => {
            const b = new St.Button({style_class: 'macos-notch-mbutton', can_focus: true, child: new St.Icon({icon_name: icon})});
            controls.add_child(b);
            return b;
        };
        this._mPrev = button('media-skip-backward-symbolic');
        this._mPlay = button('media-playback-pause-symbolic');
        this._mNext = button('media-skip-forward-symbolic');
        mText.add_child(this._mTitle);
        mText.add_child(this._mArtist);
        mText.add_child(controls);
        this._music.add_child(this._mCover);
        this._music.add_child(mText);

        // luminosità e volume (notch-osd), sotto data/ora/meteo
        this._levels = new St.BoxLayout({style_class: 'macos-notch-levels', orientation: Clutter.Orientation.VERTICAL, visible: false});
        const levelRow = icon => {
            const row = new St.BoxLayout({style_class: 'macos-notch-level'});
            row.add_child(new St.Icon({icon_name: icon, style_class: 'macos-notch-level-icon', y_align: Clutter.ActorAlign.CENTER}));
            const slider = new Slider(0);
            slider.x_expand = true;
            slider.y_align = Clutter.ActorAlign.CENTER;
            row.add_child(slider);
            this._levels.add_child(row);
            return {row, icon: row.get_first_child(), slider};
        };
        this._brightnessRow = levelRow('display-brightness-symbolic');
        this._volumeRow = levelRow('audio-volume-high-symbolic');

        this._info = new St.BoxLayout({style_class: 'macos-notch-info', orientation: Clutter.Orientation.VERTICAL, opacity: 0});
        this._big.opacity = 255;
        this._info.add_child(this._big);
        this._info.add_child(this._levels);
        this._info.add_child(this._music);

        // volume/luminosità cambiati (tasti, rotellina): icona + barra, al posto dell'OSD di GNOME
        this._osd = new St.BoxLayout({style_class: 'macos-notch-osd', opacity: 0, visible: false});
        this._oIcon = new St.Icon({style_class: 'macos-notch-osd-icon', y_align: Clutter.ActorAlign.CENTER});
        this._oTrack = new St.Widget({style_class: 'macos-notch-osd-track', width: OSD_TRACK_W, y_align: Clutter.ActorAlign.CENTER});
        this._oFill = new St.Widget({style_class: 'macos-notch-osd-fill'});
        this._oTrack.add_child(this._oFill);
        this._osd.add_child(this._oIcon);
        this._osd.add_child(this._oTrack);
        this.add_child(this._osd);
        this.add_child(this._info);

        // avviso (caricatore, batteria scarica)
        this._alert = new St.BoxLayout({style_class: 'macos-notch-alert', opacity: 0, visible: false});
        this._aIcon = new St.Icon({style_class: 'macos-notch-alert-icon', y_align: Clutter.ActorAlign.CENTER});
        const aText = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, y_align: Clutter.ActorAlign.CENTER});
        this._aTitle = new St.Label({style_class: 'macos-notch-alert-title'});
        this._aSub = new St.Label({style_class: 'macos-notch-alert-sub'});
        this._aSub.clutter_text.ellipsize = 3;
        aText.add_child(this._aTitle);
        aText.add_child(this._aSub);
        this._alert.add_child(this._aIcon);
        this._alert.add_child(aText);
        this.add_child(this._alert);
        this._mode = 'info';
    }

    setWeather(w) {
        const on = !!w;
        this._wx.visible = this._wxSep.visible = on;
        if (!on)
            return;
        this._wxIcon.icon_name = w.icon;
        this._wxTemp.text = `${w.temp}°`;
        this._wxRange.text = `${w.min}° / ${w.max}°`;
        this._wxDesc.text = w.desc;
    }

    setMusic(m) {
        this._music.visible = !!m;
        if (!m)
            return;
        setCover(this._mCover, m.cover, 56);
        this._mCover.style_class = m.cover ? 'macos-notch-mcover' : 'macos-notch-mcover macos-notch-mcover-empty';
        this._mTitle.text = m.title || 'Musica';
        this._mArtist.text = m.artist;
        this._mArtist.visible = !!m.artist;
        this._mPlay.child.icon_name = m.playing ? 'media-playback-pause-symbolic' : 'media-playback-start-symbolic';
        this._mPrev.reactive = m.canGoPrevious;
        this._mNext.reactive = m.canGoNext;
        this._mPrev.opacity = m.canGoPrevious ? 255 : 90;
        this._mNext.opacity = m.canGoNext ? 255 : 90;
    }

    setAlert(kind, title, sub, gicon) {
        this._alert.style_class = `macos-notch-alert macos-notch-alert-${kind}`;
        if (gicon)
            this._aIcon.gicon = gicon;
        this._aTitle.text = title;
        this._aSub.text = sub;
        this._aSub.visible = !!sub;
    }

    // over: volume amplificato oltre il 100% (barra rossa)
    setOsd(gicon, fraction, animate, over = false) {
        this._osd.style_class = `macos-notch-osd${over ? ' macos-notch-osd-over' : ''}`;
        this._oIcon.gicon = gicon;
        const w = Math.round(OSD_TRACK_W * Math.clamp(fraction, 0, 1));
        this._oFill.remove_transition('width');
        if (animate)
            this._oFill.ease({width: w, duration: 100, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        else
            this._oFill.width = w;
    }

    // il contenuto da mostrare: 'info' (data, ora, meteo, musica, livelli),
    // 'alert' o 'osd' (volume/luminosità)
    setMode(mode) {
        this._mode = mode;
        this._info.visible = mode === 'info';
        this._alert.visible = mode === 'alert';
        this._osd.visible = mode === 'osd';
    }

    get content() {
        return {alert: this._alert, osd: this._osd}[this._mode] ?? this._info;
    }

    update(smallText) {
        const now = new Date();
        this._small.text = smallText;
        this._weekday.text = formatDateWithCFormatString(now, '%A');
        this._day.text = formatDateWithCFormatString(now, '%-d');
        this._month.text = formatDateWithCFormatString(now, '%B');
        this._time.text = formatDateWithCFormatString(now, '%H:%M');
    }

    // misura naturale del contenuto attuale
    contentSize() {
        const c = this.content;
        // le etichette cambiate mentre il widget era nascosto tengono in cache
        // la misura vecchia: si invalida tutto il contenuto prima di misurare
        // e layoutFor ha fissato la misura dell'apertura precedente: via
        c.set_size(-1, -1);
        const invalidate = a => {
            a.queue_relayout();
            for (const ch of a.get_children())
                invalidate(ch);
        };
        invalidate(c);
        const [, cw] = c.get_preferred_width(-1);
        const [, ch] = c.get_preferred_height(cw);
        return [cw, ch];
    }

    // Misure fissate una volta per apertura (un solo layout, poi solo
    // trasformazioni): w×h finale, rest = misura della notch.
    layoutFor(w, h, rest) {
        this.set_size(w, h);
        this._shape.set_position(0, 0);
        this._shape.set_size(w, h);
        this._shape.set_pivot_point(0.5, 0);
        const [, sw] = this._small.get_preferred_width(-1);
        const [, sh] = this._small.get_preferred_height(sw);
        this._small.set_position(Math.round((w - sw) / 2), Math.round((rest.h - sh) / 2));
        const c = this.content;
        c.queue_relayout();
        const [, bw0] = c.get_preferred_width(-1);
        const bw = Math.min(w, bw0);
        const [, bh] = c.get_preferred_height(bw);
        c.set_size(bw, bh);
        c.set_position(Math.round((w - bw) / 2), Math.round((h - bh) / 2));
        c.set_pivot_point(0.5, 0.35);
        this._restScale = [Math.min(1, rest.w / w), Math.min(1, rest.h / h)];
    }
});

// Bordo luminoso della notch (batteria in carica). Attore chrome non
// reattivo, sovrapposto esattamente alla notch:
//  - 'snake': SNAKE_DOTS puntini verdi (con alone) che girano lungo il
//    perimetro, il primo pieno e gli altri sempre più piccoli e trasparenti,
//    in ritardo l'uno sull'altro: un serpente di luce. Solo translation-x/y
//    con fotogrammi chiave in loop, a velocità costante (tempi proporzionali
//    alla lunghezza del percorso);
//  - 'full': un anello verde fisso con alone;
//  - 'low': lo stesso anello, rosso (batteria scarica, caricatore scollegato);
//  - 'critical': anello rosso che pulsa (opacità, ~1 s per pulsazione);
//  - 'off': niente.
const NotchGlow = GObject.registerClass(
class NotchGlow extends St.Widget {
    _init() {
        super._init({style_class: 'macos-notch-glow', reactive: false, visible: false});
        // anello fisso + alone esterno (un box-shadow su un attore trasparente
        // in St riempirebbe anche l'interno: l'alone è un secondo anello)
        // anelli in un contenitore: la pulsazione anima la sua opacità, quella
        // del bordo intero resta libera per la dissolvenza col widget aperto
        this._rings = new St.Widget({visible: false});
        this._halo = new St.Widget({style_class: 'macos-notch-halo'});
        this._ring = new St.Widget({style_class: 'macos-notch-ring'});
        this._rings.add_child(this._halo);
        this._rings.add_child(this._ring);
        this.add_child(this._rings);
        this._dots = [];
        for (let i = 0; i < SNAKE_DOTS; i++) {
            const d = new St.Widget({style_class: 'macos-notch-snake', visible: false});
            const size = Math.max(3, 7 - i * 0.5);
            d.set_size(size, size);
            d.opacity = Math.round(255 * (1 - i / SNAKE_DOTS));
            this.add_child(d);
            this._dots.push(d);
        }
        this._mode = 'off';
        this._geom = null;
        this._applyId = 0;
        this.connect('destroy', () => {
            if (this._applyId)
                GLib.source_remove(this._applyId);
            this._applyId = 0;
        });
    }

    // I cambi (modo, posizione) si applicano al giro successivo del ciclo
    // principale e una volta sola: più cambi nello stesso istante (per esempio
    // caricatore collegato e subito staccato, o un avviso che parte insieme)
    // diventano solo lo stato finale. Avviare e fermare il serpente nello
    // stesso istante, con la dissolvenza del bordo in corso, faceva
    // rilasciare male a Clutter le transizioni (GLib-GObject-CRITICAL).
    _queueApply() {
        if (this._applyId)
            return;
        this._applyId = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            this._applyId = 0;
            this._apply();
            return GLib.SOURCE_REMOVE;
        });
    }

    setMode(mode) {
        if (mode === this._mode)
            return;
        this._mode = mode;
        this._queueApply();
    }

    relayout(geom) {
        const g = this._geom;
        if (g && g.x === geom.x && g.y === geom.y && g.w === geom.w && g.h === geom.h)
            return;
        this._geom = geom;
        this._queueApply();
    }

    _stopSnake() {
        for (const d of this._dots) {
            d.remove_transition('snake-x');
            d.remove_transition('snake-y');
            d.visible = false;
        }
    }

    // punti lungo il bordo (rettangolo con gli angoli in basso arrotondati),
    // in senso orario dall'angolo in alto a sinistra
    _path(w, h, inset) {
        const r = Math.min(NOTCH_RADIUS, h / 2, w / 2);
        const pts = [];
        const line = (x0, y0, x1, y1) => {
            const n = Math.max(1, Math.round(Math.hypot(x1 - x0, y1 - y0) / 6));
            for (let i = 0; i < n; i++)
                pts.push([x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n]);
        };
        const arc = (cx, cy, a0, a1) => {
            for (let i = 0; i < 6; i++) {
                const a = a0 + (a1 - a0) * i / 6;
                pts.push([cx + (r - inset) * Math.cos(a), cy + (r - inset) * Math.sin(a)]);
            }
        };
        line(inset, inset, w - inset, inset);
        line(w - inset, inset, w - inset, h - r);
        arc(w - r, h - r, 0, Math.PI / 2);
        line(w - r, h - inset, r, h - inset);
        arc(r, h - r, Math.PI / 2, Math.PI);
        line(inset, h - r, inset, inset);
        pts.push([inset, inset]);
        return pts;
    }

    _apply() {
        const g = this._geom;
        this._stopSnake();
        this._rings.remove_all_transitions();
        this._rings.opacity = 255;
        this._rings.visible = false;
        const red = this._mode === 'low' || this._mode === 'critical';
        if (red)
            this.add_style_class_name('macos-notch-red');
        else
            this.remove_style_class_name('macos-notch-red');
        this.visible = this._mode !== 'off' && !!g && g.w > 0;
        if (!this.visible)
            return;
        // l'attore è più grande della notch di HALO px a sinistra, destra e
        // sotto (l'alone sta fuori); in alto la notch tocca il bordo dello schermo
        this.set_position(g.x - HALO, g.y);
        this.set_size(g.w + 2 * HALO, g.h + HALO);
        if (this._mode !== 'snake') {
            this._rings.set_position(0, 0);
            this._rings.set_size(g.w + 2 * HALO, g.h + HALO);
            this._ring.set_position(HALO, 0);
            this._ring.set_size(g.w, g.h);
            this._halo.set_position(0, 0);
            this._halo.set_size(g.w + 2 * HALO, g.h + HALO);
            this._rings.visible = true;
            if (this._mode === 'critical') {
                this._rings.ease({
                    opacity: PULSE_MIN_OPACITY,
                    duration: PULSE_MS,
                    mode: Clutter.AnimationMode.EASE_IN_OUT_SINE,
                    repeatCount: -1,
                    autoReverse: true,
                });
            }
            return;
        }
        const pts = this._path(g.w, g.h, 1.5);
        const lens = [0];
        for (let i = 1; i < pts.length; i++)
            lens.push(lens[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]));
        const total = lens[lens.length - 1] || 1;
        const times = lens.map(l => l / total);
        this._dots.forEach((d, i) => {
            const half = d.width / 2;
            d.set_position(0, 0);
            d.visible = true;
            const delay = i * 38;
            loopKeyframes(d, 'snake-x', 'translation-x', pts.map(p => HALO + p[0] - half), times, SNAKE_MS, delay, Clutter.AnimationMode.LINEAR);
            loopKeyframes(d, 'snake-y', 'translation-y', pts.map(p => p[1] - half), times, SNAKE_MS, delay, Clutter.AnimationMode.LINEAR);
        });
    }
});

// Un menu del pannello che "esce" da un'isola (source: la notch per il
// calendario, l'isola di destra per il menu rapido): parte largo quanto
// source e quasi piatto, con il perno sotto il centro di source; si allarga e
// scende con la molla leggera (CURVES.spring), il contenuto compare dopo
// CONTENT_DELAY. In chiusura rientra nell'isola (CURVES.in). Solo le aperture
// animate (PopupAnimation.FULL); le altre passano al BoxPointer di GNOME.
// Clic con un bersaglio vecchio. Il menu si apre a molla sotto un puntatore
// fermo: Clutter ricalcola l'attore sotto il puntatore solo a certi momenti,
// e una pressione appena dopo l'apertura può arrivare col bersaglio di prima
// (lo sfondo, riprodotto nelle prove). Il PopupMenuManager di GNOME la prende
// per un clic fuori dal menu e lo chiude: "i pulsanti non rispondono". Qui il
// suo gestore captured-event su questo BoxPointer passa da un filtro: se ciò
// che sta DAVVERO sotto il puntatore è dentro il menu, la pressione non lo
// chiude e attiva il pulsante (St.Button) che c'è sotto; il resto va al
// gestore originale.
function attachStaleClickFix(bp) {
    const manager = Main.panel.menuManager;
    const menu = bp._delegate;
    if (!menu || !manager?._onCapturedEvent || !manager._menus?.includes(menu))
        return;
    bp.disconnectObject(manager);
    bp._dotfilesStaleFix = bp.connect('captured-event', (actor, event) => {
        const type = event.type();
        if (type === Clutter.EventType.BUTTON_PRESS || type === Clutter.EventType.BUTTON_RELEASE) {
            const target = global.stage.get_event_actor(event);
            const [x, y] = event.get_coords();
            const real = global.stage.get_actor_at_pos(Clutter.PickMode.REACTIVE, x, y);
            if (real && real !== target && actor.contains(real) && !actor.contains(target)) {
                if (type === Clutter.EventType.BUTTON_PRESS && event.get_button() === Clutter.BUTTON_PRIMARY) {
                    let b = real;
                    while (b && b !== actor && !(b instanceof St.Button))
                        b = b.get_parent();
                    if (b instanceof St.Button && b.reactive)
                        b.emit('clicked', Clutter.BUTTON_PRIMARY);
                }
                return Clutter.EVENT_STOP;
            }
        }
        return manager._onCapturedEvent(actor, event);
    });
}

function detachStaleClickFix(bp) {
    if (!bp?._dotfilesStaleFix)
        return;
    bp.disconnect(bp._dotfilesStaleFix);
    delete bp._dotfilesStaleFix;
    const manager = Main.panel.menuManager;
    bp.connectObject('captured-event', manager._onCapturedEvent.bind(manager), manager);
}

// offsetY(): spostamento verticale finale in px (0 = sotto la notch)
function attachIslandAnimation(bp, source, offsetY = () => 0) {
    attachStaleClickFix(bp);
    const from = () => {
        const box = bp.get_allocation_box();
        const w = Math.max(box.x2 - box.x1, 1);
        const [sx] = source.get_transformed_position();
        const [sw] = source.get_transformed_size();
        return {
            pivotX: Math.clamp((sx + sw / 2 - box.x1) / w, 0, 1),
            scaleX: Math.clamp(sw / w, 0.05, 1),
        };
    };
    bp.open = function (animate, onComplete) {
        if (!(animate & PopupAnimation.FULL))
            return Object.getPrototypeOf(this).open.call(this, animate, onComplete);
        this.remove_all_transitions();
        this.bin.remove_all_transitions();
        this.opacity = 0;
        // input libero già durante l'apertura: GNOME lo sblocca solo a fine
        // animazione e i clic dei primi ~300-400 ms (molla) andavano persi
        this._muteInput = false;
        this._muteKeys = false;
        this.show();
        this.get_allocation_box();
        const f = from();
        this.set_pivot_point(f.pivotX, 0);
        this.translation_x = 0;
        this.translation_y = 0;
        this.scale_x = 1;
        this.scale_y = 1;
        const dy = offsetY();
        this.scale_x = f.scaleX;
        this.scale_y = NOTCH_MIN_SCALE_Y;
        // 1/255 invece di 0: a vista è uguale, ma Clutter non dà i clic agli
        // attori trasparenti del tutto (i primi ~110 ms andavano persi)
        this.bin.opacity = 1;
        this.ease({
            opacity: 255,
            scale_x: 1,
            scale_y: 1,
            translation_y: dy,
            duration: OPEN_MS + 40,
            mode: Clutter.AnimationMode.EASE_OUT_CUBIC,
            onComplete: () => {
                this._muteInput = false;
                if (onComplete)
                    onComplete();
            },
        });
        retune(this, ['opacity'], {curve: CURVES.out});
        retune(this, dy ? ['scale-x', 'scale-y', 'translation-y'] : ['scale-x', 'scale-y'], {curve: CURVES.spring});
        this.bin.ease({
            opacity: 255,
            delay: CONTENT_DELAY,
            duration: 220,
            mode: Clutter.AnimationMode.EASE_OUT_QUAD,
        });
        return undefined;
    };
    bp.close = function (animate, onComplete) {
        if (!(animate & PopupAnimation.FULL))
            return Object.getPrototypeOf(this).close.call(this, animate, onComplete);
        if (!this.visible)
            return undefined;
        const f = from();
        this.set_pivot_point(f.pivotX, 0);
        this._muteInput = true;
        this._muteKeys = true;
        this.remove_all_transitions();
        this.bin.remove_all_transitions();
        this.bin.ease({opacity: 0, duration: 100, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        this.ease({
            opacity: 0,
            scale_x: f.scaleX,
            scale_y: NOTCH_MIN_SCALE_Y,
            translation_y: 0,
            duration: CLOSE_MS,
            mode: Clutter.AnimationMode.EASE_IN_CUBIC,
            onComplete: () => {
                this.hide();
                this.opacity = 0;
                this.scale_x = 1;
                this.scale_y = 1;
                this.translation_y = 0;
                this.bin.opacity = 255;
                if (onComplete)
                    onComplete();
            },
        });
        retune(this, ['opacity', 'scale-x', 'scale-y', 'translation-y'], {curve: CURVES.in});
        return undefined;
    };
    return bp;
}

function detachIslandAnimation(bp) {
    if (!bp)
        return;
    detachStaleClickFix(bp);
    delete bp.open;
    delete bp.close;
    bp.remove_all_transitions();
    bp.bin.remove_all_transitions();
    bp.bin.opacity = 255;
    if (bp.visible) {
        bp.opacity = 255;
        bp.scale_x = 1;
        bp.scale_y = 1;
    }
}

export class IslandsPanel {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        const dateMenu = Main.panel.statusArea.dateMenu;
        this._dateMenu = dateMenu;
        this._expandId = 0;
        this._collapseId = 0;
        this._clickId = 0;
        this._expanded = false;
        Main.panel.add_style_class_name('macos-islands');
        dateMenu.add_style_class_name('macos-notch');
        dateMenu.menu.actor.add_style_class_name('macos-notch-menu');

        // isola di destra: molla al passaggio del mouse. Gli enter/leave
        // arrivano ai pulsanti figli e non al contenitore, quindi l'ingresso
        // si vede con captured-event (che passa dagli antenati) e l'uscita
        // con un controllo periodico della posizione del puntatore.
        const right = this._rightBox = Main.panel._rightBox;
        this._islandHovered = false;
        this._islandPollId = 0;
        this._rightWasReactive = right.reactive;
        right.reactive = true;   // i captured-event arrivano solo agli attori reattivi
        right.set_pivot_point(0.5, 0.5);
        right.connectObject('captured-event', (_a, event) => {
            const t = event.type();
            if (t === Clutter.EventType.ENTER || t === Clutter.EventType.MOTION)
                this._setIslandHover(true);
            return Clutter.EVENT_PROPAGATE;
        }, this);

        // bordo luminoso (sotto il widget: aggiunto prima)
        this._glow = new NotchGlow();
        Main.layoutManager.addTopChrome(this._glow, {trackFullscreen: false});

        // widget sopra la notch
        this._widget = new NotchWidget();
        Main.layoutManager.addTopChrome(this._widget, {trackFullscreen: false});
        this._widget.connectObject('destroy', () => this._widgetLost(), this);
        this._mode = 'info';
        this._alertId = 0;
        this._alertClick = null;
        this._buildCompact();
        this._widget._mPrev.connectObject('clicked', () => this._music?.previous(), this);
        this._widget._mPlay.connectObject('clicked', () => this._music?.playPause(), this);
        this._widget._mNext.connectObject('clicked', () => this._music?.next(), this);
        dateMenu.connectObject('notify::allocation', () => this._queueGeometry(), this);
        this._widget.connectObject(
            'notify::hover', () => this._onWidgetHover(),
            'button-release-event', (_a, event) => {
                if (event.get_button() !== Clutter.BUTTON_PRIMARY)
                    return Clutter.EVENT_STOP;
                if (this._mode === 'alert')
                    this._alertClickedDeferred();
                else if (!this._fromMusicButton(event))
                    this._notchClicked();
                return Clutter.EVENT_STOP;
            },
            this);
        dateMenu.connectObject('notify::hover', () => this._onNotchHover(), this);
        dateMenu.menu.connectObject('open-state-changed', (_m, isOpen) => {
            if (isOpen)
                this._collapse(false);
        }, this);
        dateMenu._clock?.connectObject('notify::clock', () => {
            if (this._widget?.visible)
                this._widget.update(dateMenu._clockDisplay.text);
        }, this);
        Main.overview.connectObject('showing', () => this._collapse(false), this);
        Main.layoutManager.connectObject('monitors-changed', () => this._collapse(false), this);

        // funzioni in più (musica, meteo, batteria): seguono gsettings
        for (const k of ['notch-music', 'notch-weather', 'weather-location', 'notch-battery',
            'battery-full-threshold', 'battery-low-threshold', 'battery-critical-threshold'])
            this._settings.connectObject(`changed::${k}`, () => this._syncServices(), this);
        this._syncServices();
        // volume e luminosità nella notch (OSD, slider, rotellina)
        this._settings.connectObject('changed::notch-osd', () => this._syncOsd(), this);
        this._syncOsd();

        // il calendario esce dalla notch e il menu rapido dall'isola di destra:
        // stessa animazione (attachIslandAnimation), override sull'istanza del
        // BoxPointer di questi due soli menu (vince su quello di MenuAnimation)
        this._boxPointer = attachIslandAnimation(dateMenu.menu._boxPointer, dateMenu);
        const qsMenu = Main.panel.statusArea.quickSettings?.menu;
        if (qsMenu) {
            qsMenu.actor.add_style_class_name('macos-island-menu');
            this._qsBoxPointer = attachIslandAnimation(qsMenu._boxPointer, right);
        }
    }

    disable() {
        const dateMenu = this._dateMenu;
        if (!dateMenu)
            return;
        this._cancelTimers();
        this._settings.disconnectObject(this);
        this._stopOsd();
        this._stopServices();
        this._destroyCompact();
        if (this._glow) {
            Main.layoutManager.removeChrome(this._glow);
            this._glow.destroy();
            this._glow = null;
        }
        dateMenu.disconnectObject(this);
        dateMenu.menu.disconnectObject(this);
        dateMenu._clock?.disconnectObject(this);
        Main.overview.disconnectObject(this);
        Main.layoutManager.disconnectObject(this);
        if (this._widget) {
            const widget = this._widget;
            this._widget = null;   // la distruzione qui sotto è nostra: niente _widgetLost
            Main.layoutManager.removeChrome(widget);
            widget.destroy();
        }
        dateMenu._clockDisplay.opacity = 255;
        const right = this._rightBox;
        if (right) {
            right.disconnectObject(this);
            right.remove_all_transitions();
            right.scale_x = 1;
            right.scale_y = 1;
            right.reactive = this._rightWasReactive;
        }
        if (this._islandPollId)
            GLib.source_remove(this._islandPollId);
        this._islandPollId = 0;
        this._rightBox = null;
        Main.panel.remove_style_class_name('macos-islands');
        dateMenu.remove_style_class_name('macos-notch');
        dateMenu.menu.actor.remove_style_class_name('macos-notch-menu');
        detachIslandAnimation(this._boxPointer);
        detachIslandAnimation(this._qsBoxPointer);
        Main.panel.statusArea.quickSettings?.menu.actor.remove_style_class_name('macos-island-menu');
        this._boxPointer = null;
        this._qsBoxPointer = null;
        this._dateMenu = null;
    }

    // Widget della notch distrutto da fuori (non da disable): volume,
    // luminosità e servizi non devono più aggiornarlo.
    _widgetLost() {
        if (!this._widget)
            return;
        this._widget = null;
        this._cancelTimers();
        if (this._levelControls) {
            this._dateMenu?.disconnectObject(this._levelControls);
            this._levelControls.destroy();
            this._levelControls = null;
        }
        this._stopServices();
    }

    _cancelTimers() {
        for (const k of ['_expandId', '_collapseId', '_clickId', '_alertId', '_geomId', '_alertClickId']) {
            if (this[k])
                GLib.source_remove(this[k]);
            this[k] = 0;
        }
    }

    // ---- isola di destra ----
    _pointerInside(actor) {
        const [px, py] = global.get_pointer();
        const [x, y] = actor.get_transformed_position();
        const [w, h] = actor.get_transformed_size();
        return px >= x && px < x + w && py >= y && py < y + h;
    }

    _setIslandHover(hovered) {
        if (hovered === this._islandHovered)
            return;
        this._islandHovered = hovered;
        const right = this._rightBox;
        right.remove_all_transitions();
        easeCurve(right, {
            scale_x: hovered ? ISLAND_HOVER_SCALE : 1,
            scale_y: hovered ? ISLAND_HOVER_SCALE : 1,
            duration: hovered ? OPEN_MS + 60 : CLOSE_MS,
        }, hovered ? CURVES.bounce : CURVES.out);
        if (hovered && !this._islandPollId) {
            this._islandPollId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 120, () => {
                if (this._rightBox && this._pointerInside(this._rightBox))
                    return GLib.SOURCE_CONTINUE;
                this._islandPollId = 0;
                this._setIslandHover(false);
                return GLib.SOURCE_REMOVE;
            });
        }
    }

    // ---- widget sopra la notch ----
    _pointerOverNotch() {
        const [px, py] = global.get_pointer();
        for (const a of [this._widget, this._dateMenu]) {
            if (!a?.visible)
                continue;
            const [x, y] = a.get_transformed_position();
            const [w, h] = a.get_transformed_size();
            if (px >= x && px < x + w && py >= y && py < y + h)
                return true;
        }
        return false;
    }

    _onNotchHover() {
        if (this._dateMenu.hover) {
            if (this._collapseId)
                GLib.source_remove(this._collapseId);
            this._collapseId = 0;
            if (this._expanded || this._expandId || this._dateMenu.menu.isOpen || Main.overview.visible)
                return;
            // (_expanded è vero anche durante un avviso: lì non si apre l'info)
            this._expandId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, EXPAND_DELAY, () => {
                this._expandId = 0;
                if (this._dateMenu.hover && !this._dateMenu.menu.isOpen)
                    this._expand();
                return GLib.SOURCE_REMOVE;
            });
        } else {
            if (this._expandId)
                GLib.source_remove(this._expandId);
            this._expandId = 0;
            this._scheduleCollapse();
        }
    }

    _onWidgetHover() {
        if (this._widget.hover) {
            if (this._collapseId)
                GLib.source_remove(this._collapseId);
            this._collapseId = 0;
        } else {
            this._scheduleCollapse();
        }
    }

    _scheduleCollapse() {
        // avviso e OSD si chiudono col loro timer, non quando il mouse esce;
        // mentre si trascina uno slider il widget resta aperto
        if (!this._expanded || this._collapseId || this._mode !== 'info' || this._sliderDragging)
            return;
        this._collapseId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, COLLAPSE_DELAY, () => {
            this._collapseId = 0;
            if (this._expanded && !this._pointerOverNotch())
                this._collapse(true);
            return GLib.SOURCE_REMOVE;
        });
    }

    _restGeometry() {
        const [x, y] = this._dateMenu.get_transformed_position();
        const [w, h] = this._dateMenu.get_transformed_size();
        return {x: Math.round(x), y: Math.round(y), w: Math.round(w), h: Math.round(h)};
    }

    // mode: 'info' (passaggio del mouse) o 'alert' (avviso, contenuto già impostato)
    _expand(mode = 'info') {
        const widget = this._widget;
        const rest = this._restGeometry();
        const shape = widget._shape;
        this._mode = mode;
        widget.setMode(mode);
        const content = widget.content;
        for (const a of [widget, shape, widget._small, widget._info, widget._alert, widget._osd])
            a.remove_all_transitions();
        widget.update(this._dateMenu._clockDisplay.text);
        if (mode === 'info') {
            widget.setWeather(this._weatherState());
            widget.setMusic(this._musicState());
        }
        // mostrato (trasparente) PRIMA di misurare: da nascosto Clutter tiene
        // in cache misure vecchie delle etichette appena cambiate
        widget.opacity = 0;
        widget.show();
        const [cw, ch] = widget.contentSize();
        const w = mode !== 'info'
            ? Math.max(rest.w + 60, cw + 48)
            : Math.max(WIDGET_W, rest.w + 40, cw + 44);
        const h = mode !== 'info'
            ? Math.max(rest.h + 22, ch + 26)
            : Math.max(WIDGET_H, rest.h, ch + 26);
        widget.layoutFor(w, h, rest);
        this._glow.ease({opacity: 0, duration: 120, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        widget.set_position(Math.round(rest.x + rest.w / 2 - w / 2), rest.y);
        const [rsx, rsy] = widget._restScale;
        shape.scale_x = rsx;
        shape.scale_y = rsy;
        widget._small.opacity = 255;
        content.opacity = 0;
        content.scale_x = content.scale_y = 0.78;
        widget.opacity = 255;
        this._dateMenu._clockDisplay.opacity = 0;   // il widget copre la notch: niente testo che traspare
        this._expanded = true;

        // forma: larghezza un filo più rapida dell'altezza ("si allarga e scende")
        easeCurve(shape, {scale_x: 1, duration: EXPAND_MS - 40}, ISLAND_SPRING);
        easeCurve(shape, {scale_y: 1, duration: EXPAND_MS}, ISLAND_SPRING);
        widget._small.ease({opacity: 0, duration: 110, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        // contenuto: dissolvenza + zoom da piccolo a normale, poco dopo l'inizio
        content.ease({opacity: 255, delay: CONTENT_DELAY_MS, duration: 240, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        easeCurve(content, {scale_x: 1, scale_y: 1, delay: CONTENT_DELAY_MS, duration: EXPAND_MS - CONTENT_DELAY_MS}, CURVES.springSoft);
    }

    // animate=false: scompare subito (apertura del calendario, panoramica)
    _collapse(animate) {
        if (!this._expanded)
            return;
        this._expanded = false;
        if (this._collapseId)
            GLib.source_remove(this._collapseId);
        this._collapseId = 0;
        if (this._alertId)
            GLib.source_remove(this._alertId);
        this._alertId = 0;
        this._alertClick = null;
        const widget = this._widget;
        const shape = widget._shape;
        const content = widget.content;
        for (const a of [widget, shape, widget._small, widget._info, widget._alert, widget._osd])
            a.remove_all_transitions();
        const clock = this._dateMenu._clockDisplay;
        const glow = this._glow;
        const done = () => {
            widget.hide();
            this._mode = 'info';
            clock.opacity = 255;
            glow.remove_all_transitions();
            glow.ease({opacity: 255, duration: 160, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        };
        if (!animate) {
            done();
            return;
        }
        const [rsx, rsy] = widget._restScale;
        // prima svanisce il contenuto...
        content.ease({opacity: 0, duration: 90, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        easeCurve(content, {scale_x: 0.85, scale_y: 0.85, duration: 120}, CURVES.in);
        // ...poi la forma rientra nella notch con un piccolo rimbalzo
        // (la molla va un poco sotto la misura della notch e torna)
        const shrink = COLLAPSE_MS - 70;
        easeCurve(shape, {scale_x: rsx, delay: 70, duration: shrink}, CURVES.spring);
        easeCurve(shape, {
            scale_y: rsy, delay: 70, duration: shrink,
            onComplete: done,
        }, CURVES.spring);
        widget._small.ease({opacity: 255, delay: COLLAPSE_MS - 120, duration: 110, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
    }

    // clic sul widget: via il widget, poi si apre il calendario (dalla notch)
    // Clic sulla notch (anche a widget aperto): il calendario esce dalla notch.
    _notchClicked() {
        this._openCalendarDeferred();
    }

    _openCalendarDeferred() {
        if (this._clickId)
            return;
        this._clickId = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            this._clickId = 0;
            this._collapse(false);
            const menu = this._dateMenu.menu;
            if (!menu.isOpen && !Main.overview.visible)
                menu.open(PopupAnimation.FULL);
            return GLib.SOURCE_REMOVE;
        });
    }

    // clic sui comandi della musica o sui livelli: non apre il calendario
    _fromMusicButton(event) {
        const w = this._widget;
        for (let a = event.get_source(); a && a !== w; a = a.get_parent()) {
            if (a === w._mPrev || a === w._mPlay || a === w._mNext || a === w._levels)
                return true;
        }
        return false;
    }

    // ---- elementi della notch compatta ----
    // Nella scatola dell'orologio di GNOME (clock-display-box), che resta
    // quella: [copertina] [indicatore] [meteo] ora [indicatore] [barrette].
    _buildCompact() {
        const box = this._dateMenu._clockDisplay.get_parent();
        this._compactBox = box;
        this._cCover = new St.Widget({style_class: 'macos-notch-ccover', y_align: Clutter.ActorAlign.CENTER, visible: false});
        this._cWeather = new St.BoxLayout({style_class: 'macos-notch-cwx', y_align: Clutter.ActorAlign.CENTER, visible: false});
        this._cWxIcon = new St.Icon({style_class: 'macos-notch-cwx-icon', y_align: Clutter.ActorAlign.CENTER});
        this._cWxTemp = new St.Label({style_class: 'macos-notch-cwx-temp', y_align: Clutter.ActorAlign.CENTER});
        this._cWeather.add_child(this._cWxIcon);
        this._cWeather.add_child(this._cWxTemp);
        this._cEq = new St.BoxLayout({style_class: 'macos-notch-eq', y_align: Clutter.ActorAlign.CENTER, visible: false});
        this._eqBars = EQ_FRAMES.map(() => {
            const b = new St.Widget({style_class: 'macos-notch-eqbar', y_align: Clutter.ActorAlign.END});
            b.set_pivot_point(0.5, 1);
            b.scale_y = 0.35;
            this._cEq.add_child(b);
            return b;
        });
        box.insert_child_at_index(this._cCover, 0);
        box.insert_child_below(this._cWeather, this._dateMenu._clockDisplay);
        box.add_child(this._cEq);
        this._eqRunning = false;
    }

    _destroyCompact() {
        for (const a of [this._cCover, this._cWeather, this._cEq])
            a?.destroy();
        this._cCover = this._cWeather = this._cEq = null;
        this._eqBars = [];
        this._dateMenu?.remove_style_class_name('macos-notch-rich');
    }

    _setEq(running) {
        if (running === this._eqRunning)
            return;
        this._eqRunning = running;
        this._eqBars.forEach((b, i) => {
            if (running) {
                const f = EQ_FRAMES[i];
                loopKeyframes(b, 'eq', 'scale-y', f, f.map((_, k) => k / (f.length - 1)), EQ_MS[i], 0,
                    Clutter.AnimationMode.EASE_IN_OUT_SINE);
            } else {
                b.remove_transition('eq');
                b.ease({scale_y: 0.35, duration: 220, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
            }
        });
    }

    _musicState() {
        return this._music?.state ?? null;
    }

    _weatherState() {
        return this._weather?.state ?? null;
    }

    _refreshCompact() {
        if (!this._cCover)
            return;
        const m = this._musicState();
        const w = this._weatherState();
        this._cCover.visible = !!m;
        if (m) {
            setCover(this._cCover, m.cover, 20);
            this._cCover.style_class = m.cover ? 'macos-notch-ccover' : 'macos-notch-ccover macos-notch-ccover-empty';
        }
        this._cEq.visible = !!m;
        this._setEq(!!m && m.playing);
        this._cWeather.visible = !!w;
        if (w) {
            this._cWxIcon.icon_name = w.icon;
            this._cWxTemp.text = `${w.temp}°`;
        }
        // con musica la notch si stringe un po' ai lati (resta compatta)
        if (m)
            this._dateMenu.add_style_class_name('macos-notch-rich');
        else
            this._dateMenu.remove_style_class_name('macos-notch-rich');
        // a widget aperto in modalità info, aggiorna anche lì
        if (this._expanded && this._mode === 'info') {
            this._widget.setWeather(w);
            this._widget.setMusic(m);
        }
    }

    // ---- servizi ----
    _syncServices() {
        const s = this._settings;
        const want = {
            music: s.get_boolean('notch-music'),
            weather: s.get_boolean('notch-weather'),
            battery: s.get_boolean('notch-battery'),
        };
        const location = s.get_string('weather-location') || 'Lugano';
        if (want.music && !this._music)
            this._music = new MusicWatcher(() => this._refreshCompact());
        else if (!want.music && this._music)
            this._music = this._music.destroy() ?? null;
        if (this._weather && (!want.weather || this._weatherLocation !== location))
            this._weather = this._weather.destroy() ?? null;
        if (want.weather && !this._weather) {
            this._weatherLocation = location;
            this._weather = new WeatherWatcher(location, () => this._refreshCompact());
        }
        // interfaccia D-Bus solo per la prova della batteria (VM senza batteria)
        this._dbus ??= new NotchDBusService({
            demoBattery: state => this._setBatteryDemo(state),
        });
        if (want.battery && !this._battery)
            this._battery = new BatteryWatcher(() => this._onBattery());
        else if (!want.battery && this._battery)
            this._battery = this._battery.destroy() ?? null;
        this._onBattery();
        this._refreshCompact();
    }

    _stopServices() {
        for (const k of ['_music', '_weather', '_dbus', '_battery']) {
            this[k]?.destroy();
            this[k] = null;
        }
        if (this._demoId)
            GLib.source_remove(this._demoId);
        this._demoId = 0;
        this._batteryDemo = undefined;
        this._plugged = undefined;
    }

    // ---- posizione del bordo luminoso: segue la notch ----
    _queueGeometry() {
        if (this._geomId)
            return;
        this._geomId = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            this._geomId = 0;
            if (this._glow && this._dateMenu)
                this._glow.relayout(this._restGeometry());
            return GLib.SOURCE_REMOVE;
        });
    }

    // ---- batteria ----
    // Stato finto per la demo (DemoBattery via D-Bus): sostituisce quello di
    // UPower finché non arriva DemoEnd o per DEMO_TIMEOUT_S secondi
    // dall'ultimo aggiornamento; nessuna impostazione viene toccata.
    _setBatteryDemo(state) {
        if (this._demoId)
            GLib.source_remove(this._demoId);
        this._demoId = 0;
        if (state) {
            // all'inizio della demo si mettono da parte gli avvisi già dati
            // dalla batteria vera: alla fine si ripristinano
            if (this._batteryDemo === undefined)
                this._demoSaved = {plugged: this._plugged, low: this._lowNotified, critical: this._criticalNotified};
            this._batteryDemo = state;
            this._demoId = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, DEMO_TIMEOUT_S, () => {
                this._demoId = 0;
                this._setBatteryDemo(null);
                return GLib.SOURCE_REMOVE;
            });
        } else {
            if (this._batteryDemo === undefined)
                return;
            this._batteryDemo = undefined;
            // fine demo: niente avvisi nel tornare allo stato vero
            const saved = this._demoSaved ?? {};
            this._demoSaved = null;
            this._plugged = undefined;
            this._lowNotified = saved.low ?? false;
            this._criticalNotified = saved.critical ?? false;
        }
        this._onBattery();
    }

    _onBattery() {
        const b = this._batteryDemo !== undefined ? this._batteryDemo : (this._battery?.state ?? null);
        const threshold = this._settings.get_int('battery-full-threshold');
        const low = this._settings.get_int('battery-low-threshold');
        const critical = Math.min(this._settings.get_int('battery-critical-threshold'), low);
        let mode = 'off';
        if (b?.plugged)
            mode = b.percentage >= threshold ? 'full' : 'snake';
        else if (b && b.percentage <= critical)
            mode = 'critical';
        else if (b && b.percentage <= low)
            mode = 'low';
        this._glow?.setMode(mode);
        this._queueGeometry();
        const plugged = !!b?.plugged;
        if (b)
            this._lowBatteryAlerts(b, low, critical);
        // breve espansione al collegamento del caricatore (non all'avvio)
        if (this._plugged === false && plugged) {
            this._showAlert('battery', 'In carica', `${b.percentage}%`,
                new Gio.ThemedIcon({name: 'battery-full-charging-symbolic'}), null);
        }
        this._plugged = b ? plugged : undefined;
    }

    // Avvisi di batteria scarica, solo nella notch (niente notifiche di
    // sistema): una volta per scarica. Si riarmano solo quando la percentuale
    // risale sopra la soglia (cioè dopo una ricarica).
    _lowBatteryAlerts(b, low, critical) {
        if (b.percentage > low)
            this._lowNotified = false;
        if (b.percentage > critical)
            this._criticalNotified = false;
        if (b.plugged)
            return;
        if (b.percentage <= critical && !this._criticalNotified) {
            this._criticalNotified = this._lowNotified = true;
            this._showAlert('battery-critical', `Batteria ${b.percentage}%`, 'Collega il caricatore',
                new Gio.ThemedIcon({name: 'battery-level-0-symbolic'}), null);
        } else if (b.percentage <= low && !this._lowNotified) {
            this._lowNotified = true;
            this._showAlert('battery-low', `Batteria ${b.percentage}%`, 'Batteria scarica',
                new Gio.ThemedIcon({name: 'battery-level-20-symbolic'}), null);
        }
    }

    // ---- volume e luminosità (notch-osd) ----
    // L'OSD di GNOME (tasti di volume/luminosità, rotellina sull'icona del
    // volume) passa da OsdWindowManager.show/showOne/showAll, chiamati per
    // nome: per le icone di volume e luminosità lo mostra la notch (icona +
    // barra, si richiude dopo OSD_MS); il resto (Bloc Maiusc, ...) e i casi in
    // cui la notch non può (calendario aperto, panoramica, schermo intero)
    // restano all'OSD di GNOME.
    _syncOsd() {
        const want = this._settings.get_boolean('notch-osd');
        if (want && !this._levelControls)
            this._startOsd();
        else if (!want && this._levelControls)
            this._stopOsd();
    }

    _startOsd() {
        const widget = this._widget;
        this._levelControls = new LevelControls(kind => this._onLevel(kind));
        this._sliderDragging = false;
        this._scrollAcc = 0;
        widget._levels.visible = true;
        for (const [row, set] of [[widget._brightnessRow, v => this._levelControls?.setBrightness(v)],
            [widget._volumeRow, v => this._levelControls?.setVolume(v)]]) {
            row.slider.connectObject(
                'notify::value', () => {
                    if (!row.slider._dotfilesSync)
                        set(row.slider.value);
                },
                'drag-begin', () => {
                    this._sliderDragging = true;
                },
                'drag-end', () => {
                    this._sliderDragging = false;
                    if (!this._pointerOverNotch())
                        this._scheduleCollapse();
                }, this);
        }
        this._onLevel('volume');
        this._onLevel('brightness');
        this._hideQsSliders();

        const self = this;
        const kindOf = icon => {
            const name = icon?.to_string?.() ?? '';
            if (/display-brightness/.test(name))
                return 'brightness';
            return /audio-volume/.test(name) ? 'volume' : null;
        };
        this._osdInjections = new InjectionManager();
        this._osdInjections.overrideMethod(OsdWindowManager.prototype, 'show', original => {
            return function (icon, label, levels) {
                const lv = levels?.[Main.layoutManager.primaryIndex] ?? Object.values(levels ?? {})[0];
                if (lv && self._showOsd(kindOf(icon), icon, lv.level, lv.maxLevel))
                    return;
                original.call(this, icon, label, levels);
            };
        });
        this._osdInjections.overrideMethod(OsdWindowManager.prototype, 'showAll', original => {
            return function (icon, label, level, maxLevel) {
                if (self._showOsd(kindOf(icon), icon, level, maxLevel))
                    return;
                original.call(this, icon, label, level, maxLevel);
            };
        });

        // rotellina sopra la notch (o sul widget aperto): volume
        for (const a of [this._dateMenu, widget])
            a.connectObject('scroll-event', (_a, event) => this._onScroll(event), this._levelControls);
    }

    // Volume e luminosità stanno nella notch: i due cursori del menu rapido
    // spariscono. GNOME li rimette visibili da solo (uscita audio, sensore
    // della luminosità): finché la funzione è accesa si rinascondono a ogni
    // notify::visible; spegnendola tornano com'erano. Il menu rapido si prepara
    // in modo asincrono: se non c'è ancora si riprova.
    _hideQsSliders() {
        const qs = Main.panel.statusArea.quickSettings;
        const items = [qs?._volumeOutput, qs?._brightness]
            .flatMap(ind => ind?.quickSettingsItems ?? []);
        if (items.length < 2) {
            this._qsSliderRetry = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 500, () => {
                this._qsSliderRetry = 0;
                if (this._levelControls)
                    this._hideQsSliders();
                return GLib.SOURCE_REMOVE;
            });
            return;
        }
        this._qsSliders = items;
        for (const item of items) {
            item._dotfilesWasVisible = item.visible;
            item.visible = false;
            item.connectObject('notify::visible', () => {
                if (item.visible) {
                    item._dotfilesWasVisible = true;
                    item.visible = false;
                }
            }, this);
        }
    }

    _showQsSliders() {
        if (this._qsSliderRetry)
            GLib.source_remove(this._qsSliderRetry);
        this._qsSliderRetry = 0;
        for (const item of this._qsSliders ?? []) {
            item.disconnectObject(this);
            if (item._dotfilesWasVisible)
                item.visible = true;
            delete item._dotfilesWasVisible;
        }
        this._qsSliders = null;
    }

    _stopOsd() {
        this._showQsSliders();
        this._osdInjections?.clear();
        this._osdInjections = null;
        const widget = this._widget;
        if (widget) {
            for (const row of [widget._brightnessRow, widget._volumeRow])
                row.slider.disconnectObject(this);
            widget._levels.visible = false;
        }
        if (this._levelControls) {
            this._dateMenu?.disconnectObject(this._levelControls);
            widget?.disconnectObject(this._levelControls);
            this._levelControls.destroy();
            this._levelControls = null;
        }
        this._sliderDragging = false;
        if (this._mode === 'osd')
            this._collapse(false);
    }

    _onLevel(kind) {
        const lc = this._levelControls;
        const widget = this._widget;
        if (!lc || !widget)
            return;
        const row = kind === 'volume' ? widget._volumeRow : widget._brightnessRow;
        const available = kind === 'volume' ? lc.hasVolume : lc.hasBrightness;
        row.row.visible = available;
        if (!available)
            return;
        row.slider._dotfilesSync = true;
        row.slider.value = kind === 'volume' ? lc.volume : lc.brightness;
        row.slider._dotfilesSync = false;
        if (kind === 'volume')
            row.icon.gicon = lc.volumeIcon();
        // OSD aperto sullo stesso livello: la barra segue
        if (this._expanded && this._mode === 'osd' && this._osdKind === kind)
            widget.setOsd(kind === 'volume' ? lc.volumeIcon() : lc.brightnessIcon(), row.slider.value, true, lc.volume > 1);
    }

    _onScroll(event) {
        const lc = this._levelControls;
        if (!lc?.hasVolume)
            return Clutter.EVENT_PROPAGATE;
        let steps = 0;
        switch (event.get_scroll_direction()) {
        case Clutter.ScrollDirection.UP: steps = 1; break;
        case Clutter.ScrollDirection.DOWN: steps = -1; break;
        case Clutter.ScrollDirection.SMOOTH: {
            const [, dy] = event.get_scroll_delta();
            this._scrollAcc -= dy;
            steps = Math.trunc(this._scrollAcc);
            this._scrollAcc -= steps;
            break;
        }
        default: return Clutter.EVENT_PROPAGATE;
        }
        if (steps) {
            lc.stepVolume(steps);
            this._showOsd('volume', lc.volumeIcon(), lc.volume, 1);
        }
        return Clutter.EVENT_STOP;
    }

    // true = mostrato dalla notch (GNOME non deve mostrare il suo)
    _showOsd(kind, gicon, level, maxLevel) {
        const widget = this._widget;
        if (!kind || !widget || this._dateMenu.menu.isOpen || Main.overview.visible ||
            Main.layoutManager.primaryMonitor?.inFullscreen)
            return false;
        // widget aperto col mouse: gli slider mostrano già il livello
        if (this._expanded && this._mode === 'info')
            return true;
        const fraction = level / (maxLevel > 0 ? maxLevel : 1);
        const over = kind === 'volume' && level > 1;
        const restart = () => {
            if (this._alertId)
                GLib.source_remove(this._alertId);
            const close = () => {
                if (this._pointerOverNotch()) {
                    this._alertId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 400, () => {
                        this._alertId = 0;
                        close();
                        return GLib.SOURCE_REMOVE;
                    });
                    return;
                }
                this._alertId = 0;
                this._collapse(true);
            };
            this._alertId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, OSD_MS, () => {
                this._alertId = 0;
                close();
                return GLib.SOURCE_REMOVE;
            });
        };
        if (this._expanded && this._mode === 'osd' && this._osdKind === kind) {
            widget.setOsd(gicon, fraction, true, over);
            restart();
            return true;
        }
        if (this._expandId)
            GLib.source_remove(this._expandId);
        this._expandId = 0;
        if (this._expanded)
            this._collapse(false);
        this._osdKind = kind;
        widget.setOsd(gicon, fraction, false, over);
        this._expand('osd');
        this._alertClick = null;
        restart();
        return true;
    }

    _extPath() {
        return GLib.path_get_dirname(GLib.filename_from_uri(import.meta.url)[0]);
    }

    _showAlert(kind, title, sub, gicon, onClick) {
        if (!this._widget || this._dateMenu.menu.isOpen || Main.overview.visible ||
            Main.layoutManager.primaryMonitor?.inFullscreen)
            return;
        if (this._expandId)
            GLib.source_remove(this._expandId);
        this._expandId = 0;
        if (this._expanded)
            this._collapse(false);
        this._widget.setAlert(kind, title, sub, gicon);
        this._expand('alert');
        this._alertClick = onClick;
        const close = () => {
            // se il mouse è sopra, aspetta che vada via
            if (this._pointerOverNotch()) {
                this._alertId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 600, () => {
                    this._alertId = 0;
                    close();
                    return GLib.SOURCE_REMOVE;
                });
                return;
            }
            this._collapse(true);
        };
        this._alertId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, ALERT_MS[kind] ?? 4000, () => {
            this._alertId = 0;
            close();
            return GLib.SOURCE_REMOVE;
        });
    }

    _alertClickedDeferred() {
        if (this._alertClickId)
            return;
        const onClick = this._alertClick;
        this._alertClickId = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            this._alertClickId = 0;
            this._collapse(true);
            onClick?.();
            return GLib.SOURCE_REMOVE;
        });
    }
}
