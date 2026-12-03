// Fonti di dati per la notch (islandsPanel.js): musica (MPRIS), meteo
// (Open-Meteo, senza chiave API), batteria (UPower) e un servizio D-Bus solo
// per provare la batteria finta. Nessuna di queste classi tocca
// attori: avvisano con un callback e la notch si aggiorna da sola. Gli errori
// (rete assente, lettore che sparisce, nessuna batteria) non arrivano mai
// all'utente: la funzione resta semplicemente spenta o col dato precedente.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Soup from 'gi://Soup?version=3.0';

import {MprisSource} from 'resource:///org/gnome/shell/ui/mpris.js';

const CACHE_DIR = GLib.build_filenamev([GLib.get_user_cache_dir(), 'famiglia-notch']);

function httpSession() {
    return new Soup.Session({timeout: 15, user_agent: 'famiglia-tweaks (GNOME Shell)'});
}

// GET → Uint8Array (null se fallisce)
function httpGet(session, url, cancellable) {
    return new Promise(resolve => {
        const msg = Soup.Message.new('GET', url);
        if (!msg) {
            resolve(null);
            return;
        }
        session.send_and_read_async(msg, GLib.PRIORITY_DEFAULT, cancellable, (s, res) => {
            try {
                const bytes = s.send_and_read_finish(res);
                resolve(msg.get_status() === Soup.Status.OK ? bytes.get_data() : null);
            } catch {
                resolve(null);
            }
        });
    });
}

// ---------------------------------------------------------------------------
// Musica: il lettore da mostrare è il primo che suona, altrimenti il primo in
// pausa; lettori fermi (Stopped) o assenti = niente musica.
// ---------------------------------------------------------------------------
export class MusicWatcher {
    constructor(onChanged) {
        this._onChanged = onChanged;
        this._session = httpSession();
        this._cancellable = new Gio.Cancellable();
        this._art = new Map();   // url remoto -> percorso locale
        this._source = new MprisSource();
        this._source.connectObject(
            'player-added', (_s, p) => this._watch(p),
            'player-removed', () => this._emit(),
            this);
        for (const p of this._source.players)
            this._watch(p);
        this._emit();
    }

    destroy() {
        this._cancellable.cancel();
        for (const p of this._source.players)
            p.disconnectObject(this);
        this._source.disconnectObject(this);
        this._source = null;
        this._onChanged = null;
    }

    _watch(player) {
        player.connectObject('changed', () => this._emit(), this);
        this._emit();
    }

    get player() {
        const players = this._source?.players ?? [];
        return players.find(p => p.status === 'Playing') ??
            players.find(p => p.status === 'Paused') ?? null;
    }

    // stato da mostrare: null = niente musica
    get state() {
        const p = this.player;
        if (!p)
            return null;
        return {
            playing: p.status === 'Playing',
            title: p.trackTitle || '',
            artist: (p.trackArtists ?? []).join(', '),
            cover: this._localCover(p.trackCoverUrl),
            canGoNext: p.canGoNext,
            canGoPrevious: p.canGoPrevious,
        };
    }

    playPause() {
        this.player?.playPause();
    }

    next() {
        this.player?.next();
    }

    previous() {
        this.player?.previous();
    }

    _emit() {
        this._onChanged?.();
    }

    // copertina: file:// si usa così com'è; http(s) viene scaricata una volta
    // nella cache e poi si usa il file (St carica bene solo file locali)
    _localCover(url) {
        if (!url)
            return '';
        if (url.startsWith('file://'))
            return GLib.filename_from_uri(url)[0] ?? '';
        if (!/^https?:\/\//.test(url))
            return '';
        if (this._art.has(url))
            return this._art.get(url);
        this._art.set(url, '');
        this._download(url);
        return '';
    }

    async _download(url) {
        const data = await httpGet(this._session, url, this._cancellable);
        if (!data || !this._source)
            return;
        try {
            GLib.mkdir_with_parents(CACHE_DIR, 0o700);
            const name = GLib.compute_checksum_for_string(GLib.ChecksumType.SHA1, url, -1);
            const path = GLib.build_filenamev([CACHE_DIR, `cover-${name}`]);
            GLib.file_set_contents(path, data);
            if (this._art.size > 50)
                this._art.clear();
            this._art.set(url, path);
            this._emit();
        } catch {
            // cache non scrivibile: niente copertina
        }
    }
}

// ---------------------------------------------------------------------------
// Meteo da Open-Meteo (nessuna chiave API): la città viene geocodificata una
// volta, poi tempo attuale + minima/massima del giorno ogni 30 minuti.
// Senza rete si riprova dopo 5 minuti tenendo l'ultimo dato.
// ---------------------------------------------------------------------------
const WEATHER_REFRESH_S = 30 * 60;
const WEATHER_RETRY_S = 5 * 60;

// codici WMO -> [icona del giorno, icona della notte, descrizione breve]
const WMO = [
    [[0], 'weather-clear-symbolic', 'weather-clear-night-symbolic', 'Sereno'],
    [[1], 'weather-few-clouds-symbolic', 'weather-few-clouds-night-symbolic', 'Poco nuvoloso'],
    [[2], 'weather-few-clouds-symbolic', 'weather-few-clouds-night-symbolic', 'Parz. nuvoloso'],
    [[3], 'weather-overcast-symbolic', 'weather-overcast-symbolic', 'Coperto'],
    [[45, 48], 'weather-fog-symbolic', 'weather-fog-symbolic', 'Nebbia'],
    [[51, 53, 55, 56, 57], 'weather-showers-scattered-symbolic', 'weather-showers-scattered-symbolic', 'Pioviggine'],
    [[61, 63, 65, 66, 67, 80, 81, 82], 'weather-showers-symbolic', 'weather-showers-symbolic', 'Pioggia'],
    [[71, 73, 75, 77, 85, 86], 'weather-snow-symbolic', 'weather-snow-symbolic', 'Neve'],
    [[95, 96, 99], 'weather-storm-symbolic', 'weather-storm-symbolic', 'Temporale'],
];

function describe(code, isDay) {
    const e = WMO.find(([codes]) => codes.includes(code));
    if (!e)
        return ['weather-severe-alert-symbolic', ''];
    return [isDay ? e[1] : e[2], e[3]];
}

export class WeatherWatcher {
    constructor(location, onChanged) {
        this._location = location;
        this._onChanged = onChanged;
        this._session = httpSession();
        this._cancellable = new Gio.Cancellable();
        this._coords = null;
        this._timerId = 0;
        this.state = null;
        this._refresh();
    }

    destroy() {
        this._cancellable.cancel();
        if (this._timerId)
            GLib.source_remove(this._timerId);
        this._timerId = 0;
        this._onChanged = null;
    }

    _schedule(seconds) {
        if (this._timerId)
            GLib.source_remove(this._timerId);
        this._timerId = GLib.timeout_add_seconds(GLib.PRIORITY_LOW, seconds, () => {
            this._timerId = 0;
            this._refresh();
            return GLib.SOURCE_REMOVE;
        });
    }

    async _json(url) {
        const data = await httpGet(this._session, url, this._cancellable);
        if (!data)
            return null;
        try {
            return JSON.parse(new TextDecoder().decode(data));
        } catch {
            return null;
        }
    }

    async _refresh() {
        if (!this._coords) {
            const q = encodeURIComponent(this._location);
            const g = await this._json(`https://geocoding-api.open-meteo.com/v1/search?name=${q}&count=1&language=it&format=json`);
            const r = g?.results?.[0];
            if (this._cancellable.is_cancelled())
                return;
            if (!r) {
                this._schedule(WEATHER_RETRY_S);
                return;
            }
            this._coords = {lat: r.latitude, lon: r.longitude, name: r.name};
        }
        const {lat, lon} = this._coords;
        const w = await this._json('https://api.open-meteo.com/v1/forecast' +
            `?latitude=${lat}&longitude=${lon}` +
            '&current=temperature_2m,weather_code,is_day' +
            '&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1');
        if (this._cancellable.is_cancelled())
            return;
        const cur = w?.current;
        if (!cur || typeof cur.temperature_2m !== 'number') {
            this._schedule(WEATHER_RETRY_S);
            return;
        }
        const [icon, desc] = describe(cur.weather_code, cur.is_day === 1);
        this.state = {
            place: this._coords.name,
            temp: Math.round(cur.temperature_2m),
            min: Math.round(w.daily?.temperature_2m_min?.[0] ?? cur.temperature_2m),
            max: Math.round(w.daily?.temperature_2m_max?.[0] ?? cur.temperature_2m),
            icon,
            desc,
        };
        this._onChanged?.();
        this._schedule(WEATHER_REFRESH_S);
    }
}

// ---------------------------------------------------------------------------
// Batteria da UPower (DisplayDevice). Senza batteria (PC fisso, VM) state è
// sempre null e non succede altro.
// ---------------------------------------------------------------------------
const UPOWER_STATE = {CHARGING: 1, DISCHARGING: 2, EMPTY: 3, FULL: 4, PENDING_CHARGE: 5, PENDING_DISCHARGE: 6};

export class BatteryWatcher {
    constructor(onChanged) {
        this._onChanged = onChanged;
        this._cancellable = new Gio.Cancellable();
        this.state = null;
        Gio.DBusProxy.new_for_bus(Gio.BusType.SYSTEM, Gio.DBusProxyFlags.NONE, null,
            'org.freedesktop.UPower', '/org/freedesktop/UPower/devices/DisplayDevice',
            'org.freedesktop.UPower.Device', this._cancellable, (_o, res) => {
                try {
                    this._proxy = Gio.DBusProxy.new_for_bus_finish(res);
                } catch {
                    return;   // UPower assente: funzione spenta
                }
                this._proxy.connectObject('g-properties-changed', () => this._update(), this);
                this._update();
            });
    }

    destroy() {
        this._cancellable.cancel();
        this._proxy?.disconnectObject(this);
        this._proxy = null;
        this._onChanged = null;
    }

    _prop(name) {
        return this._proxy?.get_cached_property(name)?.unpack();
    }

    _update() {
        const present = this._prop('IsPresent') && this._prop('Type') === 2;   // 2 = batteria
        if (!present) {
            this.state = null;
        } else {
            const s = this._prop('State');
            this.state = {
                plugged: [UPOWER_STATE.CHARGING, UPOWER_STATE.FULL, UPOWER_STATE.PENDING_CHARGE].includes(s),
                percentage: Math.round(this._prop('Percentage') ?? 0),
            };
        }
        this._onChanged?.();
    }

    // solo per le prove headless (la VM non ha batteria)
    _setFake(state) {
        this.state = state;
        this._onChanged?.();
    }
}

// ---------------------------------------------------------------------------
// Interfaccia D-Bus della notch: oggetto sulla connessione di sessione della
// shell (destinazione org.gnome.Shell, quindi raggiungibile solo dai processi
// dell'utente). Solo per prova (tests/): DemoBattery / DemoEnd danno uno stato
// della batteria finto, sovrapposto a quello di UPower, che non tocca
// impostazioni e scade da solo (vedi islandsPanel.js).
// ---------------------------------------------------------------------------
export const NOTCH_DBUS_PATH = '/org/famiglia/Tweaks/Notch';
const NOTCH_IFACE = `
<node>
  <interface name="org.famiglia.Tweaks.Notch">
    <method name="DemoBattery">
      <arg type="b" direction="in" name="plugged"/>
      <arg type="i" direction="in" name="percentage"/>
    </method>
    <method name="DemoEnd"/>
  </interface>
</node>`;

export class NotchDBusService {
    // handlers: {demoBattery(state | null)}
    constructor(handlers) {
        this._handlers = handlers;
        this._impl = Gio.DBusExportedObject.wrapJSObject(NOTCH_IFACE, this);
        this._impl.export(Gio.DBus.session, NOTCH_DBUS_PATH);
    }

    destroy() {
        this._impl?.unexport();
        this._impl = null;
        this._handlers = null;
    }

    // la notch cambia attori: sempre fuori dal gestore D-Bus
    _later(fn) {
        GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            fn();
            return GLib.SOURCE_REMOVE;
        });
    }

    DemoBattery(plugged, percentage) {
        const pct = Math.max(0, Math.min(100, Math.round(percentage)));
        this._later(() => this._handlers?.demoBattery({plugged: !!plugged, percentage: pct}));
    }

    DemoEnd() {
        this._later(() => this._handlers?.demoBattery(null));
    }
}
