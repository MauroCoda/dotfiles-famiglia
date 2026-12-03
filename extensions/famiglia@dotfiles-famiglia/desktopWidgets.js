// Widget sul desktop stile macOS (Sonoma): in alto a destra, sopra lo sfondo e
// sotto finestre e icone del desktop (le icone di DING stanno in una finestra
// sopra lo sfondo: non vengono mai coperte; 04-look.sh le fa partire da sinistra).
//   - orologio grande con la data per esteso;
//   - meteo della località scelta (stessa fonte della notch: Open-Meteo, in italiano);
//   - calendario del mese con oggi evidenziato nel colore d'accento.
// Testi dalla lingua della sessione (GLib.DateTime), settimana dal lunedì come la
// impostazione del sistema (Shell.util_get_week_start). Chiari o scuri secondo
// "Stile scuro" (color-scheme), subito al clic. Non ricevono clic.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GnomeDesktop from 'gi://GnomeDesktop';
import Shell from 'gi://Shell';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {WeatherWatcher} from './notchServices.js';

const MARGIN = 28;      // dal bordo destro e dalla barra in alto, in px logici
const WIDTH = 330;

function card(name) {
    return new St.BoxLayout({
        style_class: `famiglia-widget famiglia-widget-${name}`,
        orientation: Clutter.Orientation.VERTICAL,
        x_expand: true,
    });
}

export class DesktopWidgets {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        this._iface = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'});
        this._box = new St.BoxLayout({
            style_class: 'famiglia-widgets',
            orientation: Clutter.Orientation.VERTICAL,
            reactive: false,
            width: WIDTH,
        });

        // orologio
        const clock = card('clock');
        this._time = new St.Label({style_class: 'famiglia-widget-time', x_align: Clutter.ActorAlign.CENTER});
        this._date = new St.Label({style_class: 'famiglia-widget-date', x_align: Clutter.ActorAlign.CENTER});
        clock.add_child(this._time);
        clock.add_child(this._date);

        // meteo
        const weather = card('weather');
        this._place = new St.Label({style_class: 'famiglia-widget-place'});
        const row = new St.BoxLayout({style_class: 'famiglia-widget-weather-row'});
        this._wIcon = new St.Icon({style_class: 'famiglia-widget-weather-icon', icon_size: 44,
            icon_name: 'weather-few-clouds-symbolic', y_align: Clutter.ActorAlign.CENTER});
        this._temp = new St.Label({style_class: 'famiglia-widget-temp', y_align: Clutter.ActorAlign.CENTER});
        row.add_child(this._wIcon);
        row.add_child(this._temp);
        this._desc = new St.Label({style_class: 'famiglia-widget-desc'});
        weather.add_child(this._place);
        weather.add_child(row);
        weather.add_child(this._desc);

        // calendario del mese
        const cal = card('calendar');
        this._month = new St.Label({style_class: 'famiglia-widget-month'});
        this._grid = new St.Widget({
            style_class: 'famiglia-widget-grid',
            layout_manager: new Clutter.GridLayout({column_homogeneous: true}),
            x_expand: true,
        });
        cal.add_child(this._month);
        cal.add_child(this._grid);

        for (const c of [clock, weather, cal])
            this._box.add_child(c);

        Main.layoutManager._backgroundGroup.add_child(this._box);
        Main.layoutManager.connectObject('monitors-changed', () => this._place_(), this);
        global.display.connectObject('workareas-changed', () => this._place_(), this);
        this._place_();

        this._wallClock = new GnomeDesktop.WallClock({time_only: true});
        this._wallClock.connectObject('notify::clock', () => this._tick(), this);
        this._iface.connectObject('changed::clock-format', () => this._tick(), this);
        this._iface.connectObject('changed::color-scheme', () => this._syncScheme(), this);
        this._settings.connectObject('changed::weather-location', () => this._startWeather(), this);
        this._day = null;
        this._tick();
        this._syncScheme();
        this._startWeather();
    }

    disable() {
        this._weather?.destroy();
        this._weather = null;
        this._wallClock?.disconnectObject(this);
        this._wallClock = null;
        this._iface?.disconnectObject(this);
        this._iface = null;
        this._settings.disconnectObject(this);
        Main.layoutManager.disconnectObject(this);
        global.display.disconnectObject(this);
        this._box?.destroy();
        this._box = null;
    }

    _place_() {
        const m = Main.layoutManager.primaryMonitor;
        if (!m || !this._box)
            return;
        const wa = Main.layoutManager.getWorkAreaForMonitor(Main.layoutManager.primaryIndex);
        const scale = St.ThemeContext.get_for_stage(global.stage).scale_factor;
        this._box.width = WIDTH * scale;
        this._box.set_position(wa.x + wa.width - (WIDTH + MARGIN) * scale, wa.y + MARGIN * scale);
    }

    _syncScheme() {
        const dark = this._iface.get_string('color-scheme') === 'prefer-dark';
        if (dark)
            this._box.add_style_class_name('famiglia-widgets-dark');
        else
            this._box.remove_style_class_name('famiglia-widgets-dark');
    }

    _tick() {
        const now = GLib.DateTime.new_now_local();
        const h24 = this._iface.get_string('clock-format') !== '12h';
        this._time.text = now.format(h24 ? '%H:%M' : '%-l:%M');
        const date = now.format('%A %-d %B');
        this._date.text = date.charAt(0).toUpperCase() + date.slice(1);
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
        if (!s || !this._box)
            return;
        this._place.text = s.place;
        this._wIcon.icon_name = s.icon;
        this._temp.text = `${s.temp}°`;
        this._desc.text = s.desc ? `${s.desc}  ·  min ${s.min}°  max ${s.max}°` : `min ${s.min}°  max ${s.max}°`;
    }
}
