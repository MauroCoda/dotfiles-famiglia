// Aspetto che segue lo stile scelto (Chiaro, Scuro, OLED, Glass: styles.js, che
// tiene allineato anche "Stile scuro" di GNOME, color-scheme).
//
// Lo stile scuro di GNOME cambia da solo le app libadwaita (File, Impostazioni),
// ma non tre cose che in Ubuntu Famiglia hanno un valore fisso:
//   - tema della shell (User Themes): colori di calendario, notifiche, menu rapido;
//   - tema GTK3 (org.gnome.desktop.interface gtk-theme): app più vecchie;
//   - fondo del dock (Ubuntu Dock: background-color e background-opacity).
// A ogni cambio di stile qui si scrive il valore di ciascuna, preso dallo schema
// di Famiglia Tweaks (*-light / *-dark / *-oled / *-glass; vuoto = non toccare;
// una chiave che non c'è per OLED vale come scura, per Glass come chiara). Shell, app GTK3 e dock si aggiornano subito, senza uscire dalla sessione.
// Un tema che non è installato non viene impostato (meglio chiaro che rotto).

import GLib from 'gi://GLib';
import Gio from 'gi://Gio';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {StyleManager, effectiveStyle} from './styles.js';

const USER_THEME_UUID = 'user-theme@gnome-shell-extensions.gcampax.github.com';
const DOCK_SCHEMA = 'org.gnome.shell.extensions.dash-to-dock';

// stesse cartelle in cui cercano User Themes e GTK
function themeExists(name, file) {
    const dirs = [
        GLib.build_filenamev([GLib.get_home_dir(), '.themes']),
        GLib.build_filenamev([GLib.get_user_data_dir(), 'themes']),
        ...GLib.get_system_data_dirs().map(d => GLib.build_filenamev([d, 'themes'])),
    ];
    return dirs.some(d => GLib.file_test(GLib.build_filenamev([d, name, ...file]), GLib.FileTest.EXISTS));
}

// Cosa cambia con lo stile. settings: funzione che restituisce il Gio.Settings
// (null se l'estensione non c'è); key: chiave da scrivere; light/dark: chiavi di
// Famiglia Tweaks col valore; type: tipo GVariant della chiave ('s' = testo così
// com'è, altrimenti testo GVariant da leggere); valid: controllo.
const TARGETS = [
    {
        name: 'tema della shell',
        settings: self => self._extSettings(USER_THEME_UUID, 'org.gnome.shell.extensions.user-theme'),
        key: 'name', light: 'shell-theme-light', dark: 'shell-theme-dark', type: 's',
        valid: v => themeExists(v.unpack(), ['gnome-shell', 'gnome-shell.css']),
    },
    {
        name: 'tema GTK3',
        settings: self => self._iface,
        key: 'gtk-theme', light: 'gtk-theme-light', dark: 'gtk-theme-dark', oled: 'gtk-theme-oled', type: 's',
        valid: v => themeExists(v.unpack(), ['gtk-3.0', 'gtk.css']),
    },
    // Ubuntu Dock ricolora il fondo appena cambiano queste due chiavi (il suo
    // schema è installato nel sistema)
    {
        name: 'colore del dock',
        settings: self => self._systemSettings(DOCK_SCHEMA),
        key: 'background-color', light: 'dock-color-light', dark: 'dock-color-dark',
        oled: 'dock-color-oled', glass: 'dock-color-glass', type: 's',
        valid: v => /^#[0-9a-fA-F]{6}$/.test(v.unpack()),
    },
    {
        name: 'opacità del dock',
        settings: self => self._systemSettings(DOCK_SCHEMA),
        key: 'background-opacity', light: 'dock-opacity-light', dark: 'dock-opacity-dark',
        oled: 'dock-opacity-oled', glass: 'dock-opacity-glass', type: 'd',
        valid: v => v.unpack() >= 0 && v.unpack() <= 1,
    },
];

export class ThemeFollow {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        this._ext = new Map();
        this._iface = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'});
        for (const t of TARGETS) {
            for (const k of [t.light, t.dark, t.oled, t.glass].filter(Boolean))
                this._settings.connectObject(`changed::${k}`, () => this._sync(), this);
        }
        // lo stile: selettore nel menu rapido, classi CSS, sfocatura; a ogni
        // cambio richiama _sync
        this._styles = new StyleManager(this._settings, () => this._sync());
        this._styles.enable();
    }

    disable() {
        this._styles?.disable();
        this._styles = null;
        this._settings.disconnectObject(this);
        this._iface = null;
        this._ext = null;
    }

    // Le impostazioni delle altre estensioni stanno nello schema della loro
    // cartella: si leggono da lì (riprovando al cambio successivo se mancano).
    _extSettings(uuid, schemaId) {
        if (this._ext.has(uuid))
            return this._ext.get(uuid);
        const dir = Main.extensionManager.lookup(uuid)?.dir?.get_child('schemas');
        if (!dir?.query_exists(null))
            return null;
        const source = Gio.SettingsSchemaSource.new_from_directory(
            dir.get_path(), Gio.SettingsSchemaSource.get_default(), false);
        const schema = source.lookup(schemaId, false);
        if (!schema)
            return null;
        const settings = new Gio.Settings({settings_schema: schema});
        this._ext.set(uuid, settings);
        return settings;
    }

    // Schema installato nel sistema (null se manca, per esempio senza Ubuntu Dock)
    _systemSettings(schemaId) {
        if (this._ext.has(schemaId))
            return this._ext.get(schemaId);
        const schema = Gio.SettingsSchemaSource.get_default().lookup(schemaId, true);
        if (!schema)
            return null;
        const settings = new Gio.Settings({settings_schema: schema});
        this._ext.set(schemaId, settings);
        return settings;
    }

    _sync() {
        if (!this._ext)
            return;
        const style = effectiveStyle(this._settings);
        for (const t of TARGETS) {
            try {
                this._apply(t, style);
            } catch (e) {
                console.warn(`famiglia-tweaks: ${t.name} non aggiornato: ${e}`);
            }
        }
    }

    _apply(t, style) {
        // chiave dello stile; se manca o è vuota, quella scura (OLED) o chiara (Glass)
        const base = style === 'oled' || style === 'dark' ? t.dark : t.light;
        const text = (t[style] && this._settings.get_string(t[style])) || this._settings.get_string(base);
        if (!text)
            return;
        // stringhe semplici per temi e colore, testo GVariant per l'opacità
        const value = t.type === 's'
            ? new GLib.Variant('s', text)
            : GLib.Variant.parse(new GLib.VariantType(t.type), text, null, null);
        if (!t.valid(value)) {
            console.warn(`famiglia-tweaks: ${t.name} "${text}" non installato, lascio quello attuale`);
            return;
        }
        const settings = t.settings(this);
        if (!settings) {
            console.warn(`famiglia-tweaks: ${t.name}: estensione non trovata`);
            return;
        }
        if (!settings.get_value(t.key).equal(value))
            settings.set_value(t.key, value);
    }
}
