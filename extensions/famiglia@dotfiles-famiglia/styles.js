// Quattro stili: Chiaro, Scuro, OLED, Glass (chiave "style").
//
//   Chiaro  WhiteSur chiaro (color-scheme default)
//   Scuro   WhiteSur scuro  (color-scheme prefer-dark)
//   OLED    WhiteSur scuro + nero puro (#000) per menu, calendario, menu rapido,
//           widget, dock e app; testi chiari, accento blu. CSS con la classe
//           .famiglia-oled su Main.uiGroup (stylesheet.css), tema GTK3
//           WhiteSur-Dark-OLED e, per le app GTK4, ~/.config/gtk-4.0/gtk-dark.css
//           che punta a famiglia-oled.css (scritti da scripts/04-look.sh).
//   Glass   WhiteSur chiaro + pannelli velati con sfocatura di ciò che sta
//           dietro (calendario, menu rapido, widget, dock): classe .famiglia-glass
//           e Shell.BlurEffect in modo BACKGROUND. Velo chiaro abbastanza
//           coprente da tenere il testo scuro leggibile su qualunque sfondo.
//
// Glass costa: la sfocatura si ricalcola a ogni fotogramma. Si offre solo se il
// PC lo regge, controllato all'avvio dell'estensione: grafica accelerata (no
// llvmpipe/software, tipico delle VM) e almeno 8 GB di RAM. Chiave glass-mode:
// auto (la regola) | force (sempre) | off (mai). Se Glass non è disponibile, lo
// stile Glass salvato vale come Chiaro e la voce non compare.
//
// Il selettore sta nel menu rapido al posto dell'interruttore "Stile scuro" di
// GNOME (nascosto, rimesso quando l'estensione si spegne). Lo stile e lo
// "Stile scuro" di GNOME restano allineati: scegliere Scuro/OLED mette
// prefer-dark; se un'altra app (Impostazioni) cambia lo stile scuro, si passa a
// Scuro o a Chiaro.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Clutter from 'gi://Clutter';
import GObject from 'gi://GObject';
import Shell from 'gi://Shell';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import {QuickMenuToggle, SystemIndicator} from 'resource:///org/gnome/shell/ui/quickSettings.js';

export const STYLES = [
    {id: 'light', name: 'Chiaro', icon: 'weather-clear-symbolic', scheme: 'default'},
    {id: 'dark', name: 'Scuro', icon: 'weather-clear-night-symbolic', scheme: 'prefer-dark'},
    {id: 'oled', name: 'OLED', icon: 'dark-mode-symbolic', scheme: 'prefer-dark'},
    {id: 'glass', name: 'Glass', icon: 'view-reveal-symbolic', scheme: 'default'},
];
const byId = id => STYLES.find(s => s.id === id) ?? STYLES[0];

const GLASS_MIN_RAM_GIB = 7.0;   // un PC da 8 GB ne mostra circa 7,6 in MemTotal
const BLUR_NAME = 'famiglia-glass-blur';
const BLUR_RADIUS = 36;

// ---------- Glass: il PC lo regge? (calcolato una volta per avvio) ----------
let _glass = null;

function readRamGiB() {
    try {
        const [, bytes] = GLib.file_get_contents('/proc/meminfo');
        const m = /MemTotal:\s+(\d+)\s+kB/.exec(new TextDecoder().decode(bytes));
        return m ? Number(m[1]) / 1024 / 1024 : 0;
    } catch {
        return 0;
    }
}

function hardwareAccelerated() {
    try {
        return global.stage.context.get_backend().get_cogl_context().get_driver().is_hardware_accelerated();
    } catch {
        return false;
    }
}

export function checkGlass(settings) {
    const mode = settings.get_string('glass-mode');
    const hw = hardwareAccelerated();
    const ram = readRamGiB();
    let ok, why;
    if (mode === 'force') {
        ok = true; why = 'forzato (glass-mode force)';
    } else if (mode === 'off') {
        ok = false; why = 'spento (glass-mode off)';
    } else {
        ok = hw && ram >= GLASS_MIN_RAM_GIB;
        why = `grafica ${hw ? 'accelerata' : 'software'}, RAM ${ram.toFixed(1)} GiB`;
    }
    _glass = {ok, why};
    console.log(`famiglia-tweaks: stile Glass ${ok ? 'disponibile' : 'nascosto'} (${why})`);
    return _glass;
}

export function glassAvailable(settings) {
    return (_glass ?? checkGlass(settings)).ok;
}

// Stile in uso: Glass vale Chiaro se il PC non lo regge
export function effectiveStyle(settings) {
    const id = byId(settings.get_string('style')).id;
    return id === 'glass' && !glassAvailable(settings) ? 'light' : id;
}

// Sfocatura di ciò che sta dietro a un attore (Glass)
export function setBlur(actor, on) {
    if (!actor)
        return;
    const have = actor.get_effect(BLUR_NAME);
    if (on && !have) {
        actor.add_effect_with_name(BLUR_NAME, new Shell.BlurEffect({
            mode: Shell.BlurMode.BACKGROUND, radius: BLUR_RADIUS, brightness: 1.0,
        }));
    } else if (!on && have) {
        actor.remove_effect(have);
    }
}

// ---------- selettore nel menu rapido ----------
const StyleToggle = GObject.registerClass(
class StyleToggle extends QuickMenuToggle {
    _init(manager) {
        super._init({title: 'Stile', iconName: 'dark-mode-symbolic', toggleMode: false});
        this._manager = manager;
        this.menu.setHeader('dark-mode-symbolic', 'Stile');
        this._items = new Map();
        for (const s of STYLES) {
            const item = new PopupMenu.PopupImageMenuItem(s.name, s.icon);
            item.connect('activate', () => manager.choose(s.id));
            this._items.set(s.id, item);
            this.menu.addMenuItem(item);
        }
        // un clic sul pulsante apre le quattro scelte
        this.connect('clicked', () => this.menu.open());
    }

    sync(current, glassOk) {
        const s = byId(current);
        this.subtitle = s.name;
        this.iconName = s.icon;
        this.checked = current !== 'light';
        for (const [id, item] of this._items) {
            item.setOrnament(id === current ? PopupMenu.Ornament.DOT : PopupMenu.Ornament.NO_DOT);
            item.visible = id !== 'glass' || glassOk;
        }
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
        _glass = null;
        checkGlass(this._settings);
        this._iface = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'});
        this._iface.connectObject('changed::color-scheme', () => this._onScheme(), this);
        this._settings.connectObject(
            'changed::style', () => this._onStyle(),
            'changed::glass-mode', () => {
                checkGlass(this._settings);
                this._sync();
            },
            this);
        // blur sul dock: il suo contenitore può essere ricreato
        Main.uiGroup.connectObject('child-added', () => this._queueBlur(), this);
        this._setupToggle();
        this._onScheme();
    }

    disable() {
        if (this._toggleId)
            GLib.source_remove(this._toggleId);
        this._toggleId = 0;
        if (this._blurId)
            GLib.source_remove(this._blurId);
        this._blurId = 0;
        this._iface?.disconnectObject(this);
        this._iface = null;
        this._settings.disconnectObject(this);
        Main.uiGroup.disconnectObject(this);
        Main.uiGroup.remove_style_class_name('famiglia-oled');
        Main.uiGroup.remove_style_class_name('famiglia-glass');
        this._applyBlur(false);
        this._indicator?.quickSettingsItems.forEach(i => i.destroy());
        this._indicator?.destroy();
        this._indicator = null;
        if (this._darkToggle)
            this._darkToggle.visible = true;
        this._darkToggle = null;
    }

    choose(id) {
        if (id === 'glass' && !glassAvailable(this._settings))
            return;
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
        const ui = Main.uiGroup;
        if (cur === 'oled')
            ui.add_style_class_name('famiglia-oled');
        else
            ui.remove_style_class_name('famiglia-oled');
        if (cur === 'glass')
            ui.add_style_class_name('famiglia-glass');
        else
            ui.remove_style_class_name('famiglia-glass');
        this._applyBlur(cur === 'glass');
        this._indicator?.toggle.sync(cur, glassAvailable(this._settings));
        this._syncGtk4(cur);
        this._onChange?.(cur);
    }

    _queueBlur() {
        if (this._blurId)
            return;
        this._blurId = GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
            this._blurId = 0;
            this._applyBlur(effectiveStyle(this._settings) === 'glass');
            return GLib.SOURCE_REMOVE;
        });
    }

    // I menu di GNOME (BoxPointer) si disegnano sempre in un buffer a parte
    // (offscreen-redirect ALWAYS): lì dentro la sfocatura non vede cosa c'è dietro.
    // Con Glass il buffer serve solo durante le dissolvenze (AUTOMATIC_FOR_OPACITY);
    // fuori da Glass si rimette com'era.
    _applyBlur(on) {
        for (const a of this._blurTargets())
            setBlur(a, on);
        for (const m of this._menus()) {
            const bp = m._boxPointer;
            if (!bp)
                continue;
            bp.set_offscreen_redirect(on
                ? Clutter.OffscreenRedirect.AUTOMATIC_FOR_OPACITY
                : Clutter.OffscreenRedirect.ALWAYS);
        }
    }

    _menus() {
        return [Main.panel.statusArea.dateMenu?.menu, Main.panel.statusArea.quickSettings?.menu].filter(Boolean);
    }

    // calendario, menu rapido e fondo del dock (Ubuntu Dock)
    _blurTargets() {
        const out = this._menus().map(m => m.box).filter(Boolean);
        for (const c of Main.uiGroup.get_children()) {
            if (c.name !== 'dashtodockContainer')
                continue;
            const walk = a => {
                if (a.has_style_class_name?.('dash-background'))
                    out.push(a);
                else
                    a.get_children().forEach(walk);
            };
            walk(c);
        }
        return out;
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

