// Tre stili: Chiaro, Scuro, OLED (chiave "style").
//
//   Chiaro  WhiteSur chiaro (color-scheme default)
//   Scuro   WhiteSur scuro  (color-scheme prefer-dark)
//   OLED    WhiteSur scuro + nero puro (#000) per menu, calendario, menu rapido,
//           widget, dock e app; testi chiari, accento blu. CSS con la classe
//           .famiglia-oled su Main.uiGroup (stylesheet.css), tema GTK3
//           WhiteSur-Dark-OLED e, per le app GTK4, ~/.config/gtk-4.0/gtk-dark.css
//           che punta a famiglia-oled.css (scritti da scripts/04-look.sh).
//
// Il selettore sta nel menu rapido al posto dell'interruttore "Stile scuro" di
// GNOME (nascosto, rimesso quando l'estensione si spegne). Lo stile e lo
// "Stile scuro" di GNOME restano allineati: scegliere Scuro/OLED mette
// prefer-dark; se un'altra app (Impostazioni) cambia lo stile scuro, si passa a
// Scuro o a Chiaro.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import {QuickMenuToggle, SystemIndicator} from 'resource:///org/gnome/shell/ui/quickSettings.js';

export const STYLES = [
    {id: 'light', name: 'Chiaro', icon: 'weather-clear-symbolic', scheme: 'default'},
    {id: 'dark', name: 'Scuro', icon: 'weather-clear-night-symbolic', scheme: 'prefer-dark'},
    {id: 'oled', name: 'OLED', icon: 'dark-mode-symbolic', scheme: 'prefer-dark'},
];
const byId = id => STYLES.find(s => s.id === id) ?? STYLES[0];

// Stile in uso (un valore sconosciuto, per esempio il vecchio "glass", vale Chiaro)
export function effectiveStyle(settings) {
    return byId(settings.get_string('style')).id;
}

// ---------- selettore nel menu rapido ----------
const StyleToggle = GObject.registerClass(
class StyleToggle extends QuickMenuToggle {
    _init(manager) {
        super._init({title: 'Stile', iconName: 'dark-mode-symbolic', toggleMode: false});
        this.menu.setHeader('dark-mode-symbolic', 'Stile');
        this._items = new Map();
        for (const s of STYLES) {
            const item = new PopupMenu.PopupImageMenuItem(s.name, s.icon);
            item.connect('activate', () => manager.choose(s.id));
            this._items.set(s.id, item);
            this.menu.addMenuItem(item);
        }
        // un clic sul pulsante apre le tre scelte
        this.connect('clicked', () => this.menu.open());
    }

    sync(current) {
        const s = byId(current);
        this.subtitle = s.name;
        this.iconName = s.icon;
        this.checked = current !== 'light';
        for (const [id, item] of this._items)
            item.setOrnament(id === current ? PopupMenu.Ornament.DOT : PopupMenu.Ornament.NO_DOT);
    }
});

const StyleIndicator = GObject.registerClass(
class StyleIndicator extends SystemIndicator {
    _init(manager) {
        super._init();
        this.toggle = new StyleToggle(manager);
        this.quickSettingsItems.push(this.toggle);
    }
});

export class StyleManager {
    constructor(settings, onChange) {
        this._settings = settings;
        this._onChange = onChange;   // ThemeFollow: temi, GTK e dock
    }

    enable() {
        this._iface = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'});
        this._iface.connectObject('changed::color-scheme', () => this._onScheme(), this);
        this._settings.connectObject('changed::style', () => this._onStyle(), this);
        this._setupToggle();
        this._onScheme();
    }

    disable() {
        if (this._toggleId)
            GLib.source_remove(this._toggleId);
        this._toggleId = 0;
        this._iface?.disconnectObject(this);
        this._iface = null;
        this._settings.disconnectObject(this);
        Main.uiGroup.remove_style_class_name('famiglia-oled');
        this._indicator?.quickSettingsItems.forEach(i => i.destroy());
        this._indicator?.destroy();
        this._indicator = null;
        if (this._darkToggle)
            this._darkToggle.visible = true;
        this._darkToggle = null;
    }

    choose(id) {
        Main.layoutManager.screenTransition?.run();
        this._settings.set_string('style', id);
    }

    // Il menu rapido si prepara in modo asincrono: si riprova finché c'è
    _setupToggle() {
        const qs = Main.panel.statusArea.quickSettings;
        const dark = qs?._darkMode?.quickSettingsItems?.[0];
        if (!qs?.menu || !dark) {
            this._toggleId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 500, () => {
                this._toggleId = 0;
                this._setupToggle();
                return GLib.SOURCE_REMOVE;
            });
            return;
        }
        this._indicator = new StyleIndicator(this);
        const toggle = this._indicator.toggle;
        if (qs.menu.insertItemBefore)
            qs.menu.insertItemBefore(toggle, dark, 1);
        else
            qs.menu.addItem(toggle, 1);
        this._darkToggle = dark;
        dark.visible = false;
        this._sync();
    }

    // Impostazioni (o altro) ha cambiato lo stile scuro di GNOME
    // (cambiare "style" richiama _onStyle, che rifà _sync)
    _onScheme() {
        const isDark = this._iface.get_string('color-scheme') === 'prefer-dark';
        const wantDark = byId(effectiveStyle(this._settings)).scheme === 'prefer-dark';
        if (isDark && !wantDark)
            this._settings.set_string('style', 'dark');
        else if (!isDark && wantDark)
            this._settings.set_string('style', 'light');
        else
            this._sync();
    }

    _onStyle() {
        const wantDark = byId(effectiveStyle(this._settings)).scheme === 'prefer-dark';
        if ((this._iface.get_string('color-scheme') === 'prefer-dark') !== wantDark)
            this._iface.set_string('color-scheme', wantDark ? 'prefer-dark' : 'default');
        this._sync();
    }

    _sync() {
        const cur = effectiveStyle(this._settings);
        if (cur === 'oled')
            Main.uiGroup.add_style_class_name('famiglia-oled');
        else
            Main.uiGroup.remove_style_class_name('famiglia-oled');
        this._indicator?.toggle.sync(cur);
        this._syncGtk4(cur);
        this._onChange?.(cur);
    }

    // App GTK4/libadwaita in OLED: ~/.config/gtk-4.0/gtk-dark.css punta a
    // famiglia-oled.css (WhiteSur scuro + nero) invece che a gtk-Dark.css. Si
    // tocca solo se è un collegamento a uno dei due (mai un file dell'utente).
    // Le app già aperte lo leggono alla riapertura.
    _syncGtk4(cur) {
        try {
            const dir = GLib.build_filenamev([GLib.get_user_config_dir(), 'gtk-4.0']);
            const link = Gio.File.new_for_path(GLib.build_filenamev([dir, 'gtk-dark.css']));
            const oled = GLib.build_filenamev([dir, 'famiglia-oled.css']);
            const normal = GLib.build_filenamev([dir, 'gtk-Dark.css']);
            if (!GLib.file_test(oled, GLib.FileTest.EXISTS) || !GLib.file_test(normal, GLib.FileTest.EXISTS))
                return;
            const info = link.query_info('standard::is-symlink,standard::symlink-target',
                Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null);
            if (!info.get_is_symlink())
                return;
            const target = info.get_symlink_target();
            const want = cur === 'oled' ? oled : normal;
            if (![oled, normal, 'famiglia-oled.css', 'gtk-Dark.css'].includes(target) || target === want)
                return;
            link.delete(null);
            link.make_symbolic_link(want, null);
        } catch (e) {
            if (!e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.NOT_FOUND))
                console.warn(`famiglia-tweaks: gtk-dark.css non aggiornato: ${e}`);
        }
    }
}

