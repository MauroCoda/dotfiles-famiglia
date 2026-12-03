// Widget sul desktop stile macOS (Sonoma):
//   - orologio grande (solo l'ora: la data è già nel calendario);
//   - meteo della località scelta (stessa fonte della notch: Open-Meteo, in italiano);
//   - calendario del mese con oggi evidenziato nel colore d'accento.
// Testi dalla lingua della sessione (GLib.DateTime), settimana dal giorno indicato
// dal sistema (Shell.util_get_week_start). Chiari o scuri secondo "Stile scuro"
// (color-scheme), subito al clic.
//
// Posizione: per default in alto a destra, A SINISTRA della colonna delle icone
// del desktop (DING parte dall'angolo in alto a destra), uno sotto l'altro.
// Ogni widget si trascina col mouse; al rilascio si aggancia a una griglia
// invisibile di GRID px e la posizione resta salvata (chiave desktop-widgets-layout,
// JSON {"clock": {"x": .., "y": .., "hidden": false}, ...} in px logici rispetto
// all'area di lavoro del monitor principale). Doppio clic: apre l'app del widget
// (Orologi, Meteo, Calendario), senza disturbare il trascinamento. Tasto destro: "Ripristina posizione",
// "Nascondi" e, se qualcuno è nascosto, "Mostra i widget nascosti".
//
// Livello: sopra la finestra delle icone di DING (tipo DESKTOP) e sotto tutte le
// altre finestre, così riceve il mouse ma non copre mai le app.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GnomeDesktop from 'gi://GnomeDesktop';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

import {WeatherWatcher} from './notchServices.js';
import {effectiveStyle, setBlur} from './styles.js';

const MARGIN = 24;      // dai bordi dell'area di lavoro, px logici
const SPACING = 16;     // tra un widget e l'altro nella colonna predefinita
const WIDTH = 330;
const GRID = 24;        // passo della griglia invisibile per l'aggancio
const DRAG_THRESHOLD = 4;
const ORDER = ['clock', 'weather', 'calendar'];
// doppio clic su un widget: la sua app
const APPS = {
    clock: ['org.gnome.clocks.desktop', 'Orologi'],
    weather: ['org.gnome.Weather.desktop', 'Meteo'],
    calendar: ['org.gnome.Calendar.desktop', 'Calendario'],
};
// larghezza di una colonna di icone di DING (app/enums.js ICON_WIDTH + spaziatura)
const DING_ICON_WIDTH = {tiny: 70, small: 90, standard: 120, large: 130};
const DING_SCHEMA = 'org.gnome.shell.extensions.ding';

function card(name) {
    return new St.BoxLayout({
        style_class: `famiglia-widget famiglia-widget-${name}`,
        orientation: Clutter.Orientation.VERTICAL,
        reactive: true,
        width: WIDTH,
    });
}

export class DesktopWidgets {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        this._iface = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'});
        const dingSchema = Gio.SettingsSchemaSource.get_default().lookup(DING_SCHEMA, true);
        this._ding = dingSchema ? new Gio.Settings({settings_schema: dingSchema}) : null;

        // livello che contiene i widget, nel gruppo delle finestre
        this._layer = new Clutter.Actor({name: 'famiglia-widgets', reactive: false});
        global.window_group.add_child(this._layer);

        this._cards = {
            clock: this._buildClock(),
            weather: this._buildWeather(),
            calendar: this._buildCalendar(),
        };
        for (const name of ORDER) {
            const c = this._cards[name];
            c._famigliaName = name;
            this._layer.add_child(c);
            c.connectObject('button-press-event', (a, e) => this._onPress(a, e), this);
            c.connectObject('motion-event', (a, e) => this._onMotion(a, e), this);
            c.connectObject('button-release-event', (a, e) => this._onRelease(a, e), this);
        }

        // menu col tasto destro, con la freccia dove si è cliccato
        this._menuManager = new PopupMenu.PopupMenuManager(this._layer);
        this._menu = new PopupMenu.PopupMenu(Main.layoutManager.dummyCursor, 0, St.Side.TOP);
        this._menuManager.addMenu(this._menu);
        Main.uiGroup.add_child(this._menu.actor);
        this._menu.actor.hide();
        this._menu.addAction('Ripristina posizione', () => this._resetPosition(this._menuCard));
        this._menu.addAction('Nascondi', () => this._setHidden(this._menuCard, true));
        this._showAllItem = this._menu.addAction('Mostra i widget nascosti', () => this._showAll());

        // "Mostra i widget" anche nel calendario della barra in alto (la notch),
        // sotto meteo e orologi: l'unica strada se sono nascosti tutti e tre.
        // Visibile solo se almeno un widget è nascosto.
        const dateMenu = Main.panel.statusArea.dateMenu;
        const displays = dateMenu?._weatherItem?.get_parent();
        if (displays) {
            this._dateMenu = dateMenu;
            this._showButton = new St.Button({
                style_class: 'world-clocks-button famiglia-show-widgets',
                label: 'Mostra i widget',
                can_focus: true,
                x_expand: true,
                visible: false,
            });
            this._showButton.connectObject('clicked', () => {
                dateMenu.menu.close();
                this._showAll();
            }, this);
            displays.add_child(this._showButton);
        }

        Main.layoutManager.connectObject('monitors-changed', () => this._layout(), this);
        global.display.connectObject(
            'workareas-changed', () => this._layout(),
            'restacked', () => this._restack(),
            this);
        this._settings.connectObject(
            'changed::style', () => this._syncScheme(),
            'changed::glass-mode', () => this._syncScheme(),
            'changed::desktop-widgets-layout', () => this._layout(),
            'changed::weather-location', () => this._startWeather(),
            this);
        this._ding?.connectObject('changed::icon-size', () => this._layout(), this);

        this._wallClock = new GnomeDesktop.WallClock({time_only: true});
        this._wallClock.connectObject('notify::clock', () => this._tick(), this);
        this._iface.connectObject(
            'changed::clock-format', () => this._tick(),
            'changed::color-scheme', () => this._syncScheme(),
            this);
        this._day = null;
        this._tick();
        this._syncScheme();
        this._startWeather();
        this._restack();
        // le altezze si conoscono dopo il primo disegno: posizione allora
        this._laterId = GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
            this._laterId = 0;
            this._layout();
            return GLib.SOURCE_REMOVE;
        });
        this._layout();
    }

    disable() {
        if (this._laterId)
            GLib.source_remove(this._laterId);
        this._laterId = 0;
        this._endDrag(false);
        this._weather?.destroy();
        this._weather = null;
        this._wallClock?.disconnectObject(this);
        this._wallClock = null;
        this._iface?.disconnectObject(this);
        this._iface = null;
        this._ding?.disconnectObject(this);
        this._ding = null;
        this._settings.disconnectObject(this);
        Main.layoutManager.disconnectObject(this);
        global.display.disconnectObject(this);
        this._showButton?.destroy();
        this._showButton = null;
        this._dateMenu = null;
        this._menu?.destroy();
        this._menu = null;
        this._menuManager = null;
        this._layer?.destroy();
        this._layer = null;
        this._cards = null;
    }

    // ---------- costruzione ----------
    _buildClock() {
        const c = card('clock');
        this._time = new St.Label({style_class: 'famiglia-widget-time', x_align: Clutter.ActorAlign.CENTER});
        c.add_child(this._time);
        return c;
    }

    _buildWeather() {
        const c = card('weather');
        this._place = new St.Label({style_class: 'famiglia-widget-place'});
        const row = new St.BoxLayout({style_class: 'famiglia-widget-weather-row'});
        this._wIcon = new St.Icon({style_class: 'famiglia-widget-weather-icon', icon_size: 44,
            icon_name: 'weather-few-clouds-symbolic', y_align: Clutter.ActorAlign.CENTER});
        this._temp = new St.Label({style_class: 'famiglia-widget-temp', y_align: Clutter.ActorAlign.CENTER});
        row.add_child(this._wIcon);
        row.add_child(this._temp);
        this._desc = new St.Label({style_class: 'famiglia-widget-desc'});
        c.add_child(this._place);
        c.add_child(row);
        c.add_child(this._desc);
        return c;
    }

    _buildCalendar() {
        const c = card('calendar');
        this._month = new St.Label({style_class: 'famiglia-widget-month'});
        this._grid = new St.Widget({
            style_class: 'famiglia-widget-grid',
            layout_manager: new Clutter.GridLayout({column_homogeneous: true}),
            x_expand: true,
        });
        c.add_child(this._month);
        c.add_child(this._grid);
        return c;
    }

    // ---------- posizione ----------
    _scale() {
        return St.ThemeContext.get_for_stage(global.stage).scale_factor;
    }

    _workArea() {
        return Main.layoutManager.getWorkAreaForMonitor(Main.layoutManager.primaryIndex);
    }

    _saved() {
        try {
            const v = JSON.parse(this._settings.get_string('desktop-widgets-layout') || '{}');
            return v && typeof v === 'object' ? v : {};
        } catch {
            return {};
        }
    }

    _save(name, entry) {
        const all = this._saved();
        if (entry)
            all[name] = entry;
        else
            delete all[name];
        this._settings.set_string('desktop-widgets-layout', JSON.stringify(all));
    }

    // Colonna predefinita: in alto a destra, a sinistra della colonna di icone di DING
    _defaults() {
        const s = this._scale();
        const wa = this._workArea();
        const size = this._ding?.get_string('icon-size') ?? 'standard';
        const dingColumn = this._ding ? (DING_ICON_WIDTH[size] ?? 120) + 16 : 0;
        const x = (wa.width / s) - dingColumn - MARGIN - WIDTH;
        const out = {};
        let y = MARGIN;
        for (const name of ORDER) {
            out[name] = {x: Math.max(0, x), y};
            const [, h] = this._cards[name].get_preferred_height(WIDTH * s);
            y += h / s + SPACING;
        }
        return out;
    }

    _layout() {
        if (!this._layer || this._drag)
            return;
        const s = this._scale();
        const wa = this._workArea();
        const saved = this._saved();
        const defs = this._defaults();
        let anyHidden = false;
        for (const name of ORDER) {
            const c = this._cards[name];
            const e = saved[name] ?? {};
            c.visible = !e.hidden;
            anyHidden ||= !!e.hidden;
            const pos = typeof e.x === 'number' && typeof e.y === 'number' ? e : defs[name];
            const [x, y] = this._clamp(c, wa.x + pos.x * s, wa.y + pos.y * s);
            c.set_position(x, y);
        }
        this._anyHidden = anyHidden;
        if (this._showButton)
            this._showButton.visible = anyHidden;
    }

    // dentro l'area di lavoro (anche dopo un cambio di risoluzione)
    _clamp(c, x, y) {
        const wa = this._workArea();
        const w = c.width || WIDTH * this._scale();
        const h = c.height || 100;
        return [
            Math.round(Math.min(Math.max(x, wa.x), wa.x + wa.width - w)),
            Math.round(Math.min(Math.max(y, wa.y), wa.y + wa.height - h)),
        ];
    }

    // sopra la finestra delle icone, sotto tutte le altre. DING su Wayland non
    // ha il tipo DESKTOP: la riconosce dal segno che mette sulle sue finestre
    // (customJS_ding con _keepAtBottom, emulateX11WindowType.js di DING). DING
    // toglie le sue finestre da global.get_window_actors(): si guardano i figli
    // del gruppo delle finestre.
    _restack() {
        if (!this._layer)
            return;
        const isDesktop = w => w && (w.get_window_type() === Meta.WindowType.DESKTOP || w.customJS_ding?._keepAtBottom);
        const desktops = global.window_group.get_children().filter(a =>
            a instanceof Meta.WindowActor && isDesktop(a.meta_window));
        const below = desktops.length ? desktops[desktops.length - 1] : Main.layoutManager._backgroundGroup;
        if (below.get_parent() === global.window_group)
            global.window_group.set_child_above_sibling(this._layer, below);
    }

    // ---------- mouse ----------
    _onPress(actor, event) {
        const button = event.get_button();
        const [sx, sy] = event.get_coords();
        if (button === Clutter.BUTTON_SECONDARY) {
            this._openMenu(actor, sx, sy);
            return Clutter.EVENT_STOP;
        }
        if (button !== Clutter.BUTTON_PRIMARY)
            return Clutter.EVENT_PROPAGATE;
        // doppio clic: secondo clic entro il tempo del doppio clic di GNOME, nello
        // stesso punto, dopo un primo clic senza trascinamento. Apre l'app del
        // widget e non inizia nessun trascinamento.
        const last = this._lastClick;
        const now = event.get_time();
        const dbl = Clutter.Settings.get_default().double_click_time;
        if (last && last.actor === actor && now - last.time <= dbl &&
            Math.hypot(sx - last.x, sy - last.y) <= DRAG_THRESHOLD * 2) {
            this._lastClick = null;
            this._openApp(actor._famigliaName);
            return Clutter.EVENT_STOP;
        }
        this._drag = {actor, startX: sx, startY: sy, dx: sx - actor.x, dy: sy - actor.y, moved: false};
        this._grab = global.stage.grab(actor);
        return Clutter.EVENT_STOP;
    }

    _onMotion(actor, event) {
        const d = this._drag;
        if (!d || d.actor !== actor)
            return Clutter.EVENT_PROPAGATE;
        const [sx, sy] = event.get_coords();
        if (!d.moved && Math.hypot(sx - d.startX, sy - d.startY) < DRAG_THRESHOLD)
            return Clutter.EVENT_STOP;
        if (!d.moved) {
            d.moved = true;
            actor.add_style_pseudo_class('dragging');
        }
        const [x, y] = this._clamp(actor, sx - d.dx, sy - d.dy);
        actor.set_position(x, y);
        return Clutter.EVENT_STOP;
    }

    _onRelease(actor, event) {
        const d = this._drag;
        if (!d || d.actor !== actor || event.get_button() !== Clutter.BUTTON_PRIMARY)
            return Clutter.EVENT_PROPAGATE;
        // un clic senza trascinamento può essere il primo di un doppio clic
        const [sx, sy] = event.get_coords();
        this._lastClick = d.moved ? null : {actor, time: event.get_time(), x: sx, y: sy};
        this._endDrag(d.moved);
        return Clutter.EVENT_STOP;
    }

    // fine del trascinamento: aggancio alla griglia e salvataggio
    _endDrag(save) {
        const d = this._drag;
        this._grab?.dismiss();
        this._grab = null;
        this._drag = null;
        if (!d)
            return;
        d.actor.remove_style_pseudo_class('dragging');
        if (!save)
            return;
        const s = this._scale();
        const wa = this._workArea();
        const gx = Math.round((d.actor.x - wa.x) / s / GRID) * GRID;
        const gy = Math.round((d.actor.y - wa.y) / s / GRID) * GRID;
        const [x, y] = this._clamp(d.actor, wa.x + gx * s, wa.y + gy * s);
        d.actor.ease({x, y, duration: 120, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        this._save(d.actor._famigliaName, {x: Math.round((x - wa.x) / s), y: Math.round((y - wa.y) / s)});
    }

    // doppio clic: l'app del widget (se manca, un avviso al posto del nulla)
    _openApp(name) {
        const [id, label] = APPS[name] ?? [];
        if (!id)
            return;
        const app = Shell.AppSystem.get_default().lookup_app(id);
        if (app)
            app.activate();
        else
            Main.notify(`${label} non è installato`, 'Si installa con lo step delle app di Ubuntu Famiglia (./setup.sh 02).');
    }

    _openMenu(actor, x, y) {
        this._menuCard = actor;
        this._showAllItem.visible = !!this._anyHidden;
        Main.layoutManager.setDummyCursorGeometry(x, y, 0, 0);
        this._menu.open(true);
    }

    _resetPosition(actor) {
        if (actor)
            this._save(actor._famigliaName, null);
    }

    _setHidden(actor, hidden) {
        if (!actor)
            return;
        const e = this._saved()[actor._famigliaName] ?? {};
        e.hidden = hidden;
        this._save(actor._famigliaName, e);
    }

    _showAll() {
        const all = this._saved();
        for (const name of Object.keys(all)) {
            delete all[name].hidden;
            if (!Object.keys(all[name]).length)
                delete all[name];
        }
        this._settings.set_string('desktop-widgets-layout', JSON.stringify(all));
    }

    // ---------- contenuti ----------
    // scuri con lo stile scuro di GNOME; in più neri con OLED, velati e
    // sfocati con Glass (styles.js)
    _syncScheme() {
        const dark = this._iface.get_string('color-scheme') === 'prefer-dark';
        const style = effectiveStyle(this._settings);
        const set = (c, cls, on) => on ? c.add_style_class_name(cls) : c.remove_style_class_name(cls);
        for (const c of Object.values(this._cards)) {
            set(c, 'famiglia-widget-dark', dark);
            set(c, 'famiglia-widget-oled', style === 'oled');
            set(c, 'famiglia-widget-glass', style === 'glass');
            setBlur(c, style === 'glass');
        }
    }

    _tick() {
        const now = GLib.DateTime.new_now_local();
        const h24 = this._iface.get_string('clock-format') !== '12h';
        this._time.text = now.format(h24 ? '%H:%M' : '%-l:%M');
        const day = now.format('%F');
        if (day !== this._day) {
            this._day = day;
            this._buildMonth(now);
        }
    }

    _buildMonth(now) {
        const layout = this._grid.layout_manager;
        this._grid.destroy_all_children();
        const month = now.format('%B %Y');
        this._month.text = month.charAt(0).toUpperCase() + month.slice(1);

        const weekStart = Shell.util_get_week_start();   // 0 = domenica, 1 = lunedì
        // intestazione: iniziale del giorno nella lingua della sessione (L M M G V S D)
        const ref = GLib.DateTime.new_local(2024, 1, 7, 12, 0, 0);   // una domenica
        for (let i = 0; i < 7; i++) {
            const d = ref.add_days((weekStart + i) % 7);
            const label = new St.Label({text: d.format('%a').charAt(0).toUpperCase(),
                style_class: 'famiglia-widget-weekday', x_align: Clutter.ActorAlign.CENTER});
            layout.attach(label, i, 0, 1, 1);
        }
        const first = GLib.DateTime.new_local(now.get_year(), now.get_month(), 1, 12, 0, 0);
        const offset = (first.get_day_of_week() % 7 - weekStart + 7) % 7;   // get_day_of_week: 1 = lunedì … 7 = domenica
        const days = GLib.Date.get_days_in_month(now.get_month(), now.get_year());
        for (let d = 1; d <= days; d++) {
            const pos = offset + d - 1;
            // cerchio di dimensione fissa con il numero al centro (oggi: pieno)
            const cell = new St.Bin({style_class: 'famiglia-widget-day', x_align: Clutter.ActorAlign.CENTER,
                child: new St.Label({text: `${d}`, x_align: Clutter.ActorAlign.CENTER,
                    y_align: Clutter.ActorAlign.CENTER})});
            if (d === now.get_day_of_month())
                cell.add_style_class_name('famiglia-widget-today');
            const dow = (weekStart + pos) % 7;
            if (dow === 0 || dow === 6)
                cell.add_style_class_name('famiglia-widget-weekend');
            layout.attach(cell, pos % 7, 1 + Math.floor(pos / 7), 1, 1);
        }
    }

    _startWeather() {
        this._weather?.destroy();
        const location = this._settings.get_string('weather-location') || 'Lugano';
        this._place.text = location;
        this._temp.text = '–';
        this._desc.text = '';
        this._weather = new WeatherWatcher(location, () => this._showWeather());
    }

    _showWeather() {
        const s = this._weather?.state;
        if (!s || !this._layer)
            return;
        this._place.text = s.place;
        this._wIcon.icon_name = s.icon;
        this._temp.text = `${s.temp}°`;
        this._desc.text = s.desc ? `${s.desc}  ·  min ${s.min}°  max ${s.max}°` : `min ${s.min}°  max ${s.max}°`;
    }
}
