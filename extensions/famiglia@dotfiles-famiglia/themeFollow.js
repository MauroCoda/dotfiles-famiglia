// Tema della shell che segue "Stile scuro" (org.gnome.desktop.interface color-scheme).
//
// I menu della shell (calendario e notifiche, menu rapido) prendono i colori dal
// tema caricato da User Themes, che è uno solo: WhiteSur-Light resta chiaro
// anche quando l'utente sceglie lo stile scuro dal menu rapido. Qui, a ogni
// cambio di color-scheme, si scrive in User Themes il nome della variante giusta
// (shell-theme-light / shell-theme-dark): User Themes ricarica il foglio di stile
// subito, senza uscire dalla sessione.
// Se il tema scelto non è installato non si cambia nulla (meglio chiaro che rotto).

import GLib from 'gi://GLib';
import Gio from 'gi://Gio';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

const USER_THEME_UUID = 'user-theme@gnome-shell-extensions.gcampax.github.com';
const USER_THEME_SCHEMA = 'org.gnome.shell.extensions.user-theme';

// stesse cartelle in cui cerca User Themes
function shellThemeExists(name) {
    const dirs = [
        GLib.build_filenamev([GLib.get_home_dir(), '.themes']),
        GLib.build_filenamev([GLib.get_user_data_dir(), 'themes']),
        ...GLib.get_system_data_dirs().map(d => GLib.build_filenamev([d, 'themes'])),
    ];
    return dirs.some(d => GLib.file_test(
        GLib.build_filenamev([d, name, 'gnome-shell', 'gnome-shell.css']), GLib.FileTest.EXISTS));
}

export class ThemeFollow {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        this._iface = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'});
        this._iface.connectObject('changed::color-scheme', () => this._sync(), this);
        this._settings.connectObject(
            'changed::shell-theme-light', () => this._sync(),
            'changed::shell-theme-dark', () => this._sync(),
            this);
        this._sync();
    }

    disable() {
        this._iface?.disconnectObject(this);
        this._settings.disconnectObject(this);
        this._iface = null;
        this._userTheme = null;
    }

    // Le impostazioni di User Themes stanno nello schema della sua cartella:
    // si legge da lì (riprovando al cambio successivo se non è ancora caricata).
    _userThemeSettings() {
        if (this._userTheme)
            return this._userTheme;
        const ext = Main.extensionManager.lookup(USER_THEME_UUID);
        const dir = ext?.dir?.get_child('schemas');
        if (!dir?.query_exists(null))
            return null;
        const source = Gio.SettingsSchemaSource.new_from_directory(
            dir.get_path(), Gio.SettingsSchemaSource.get_default(), false);
        const schema = source.lookup(USER_THEME_SCHEMA, false);
        if (schema)
            this._userTheme = new Gio.Settings({settings_schema: schema});
        return this._userTheme ?? null;
    }

    _sync() {
        const dark = this._iface.get_string('color-scheme') === 'prefer-dark';
        const name = this._settings.get_string(dark ? 'shell-theme-dark' : 'shell-theme-light');
        if (!name)
            return;
        if (!shellThemeExists(name)) {
            console.warn(`famiglia-tweaks: tema della shell "${name}" non installato, lascio quello attuale`);
            return;
        }
        const userTheme = this._userThemeSettings();
        if (!userTheme) {
            console.warn('famiglia-tweaks: User Themes non trovato, il tema della shell non segue lo stile scuro');
            return;
        }
        if (userTheme.get_string('name') !== name)
            userTheme.set_string('name', name);
    }
}
