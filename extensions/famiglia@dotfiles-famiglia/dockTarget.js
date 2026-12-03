// Riduzione a icona verso l'icona del dock (Dash2Dock Animated).
//
// GNOME rimpicciolisce la finestra verso la "geometria dell'icona" che il dock
// imposta su ogni finestra (meta_window_set_icon_geometry); senza, la manda
// nell'angolo in alto a sinistra dello schermo. Dash to Dock e il dock di
// Ubuntu la impostano, Dash2Dock no (la calcola solo per Magic Lamp).
//
// Qui la si imposta al momento giusto: quando cambia lo stato "minimizzata"
// della finestra (notify::minimized), che arriva prima dell'animazione di
// riduzione e di ripristino. Non si può sostituire WindowManager._minimizeWindow:
// GNOME lo collega al segnale con bind() nel costruttore, prima delle estensioni.
// Il rettangolo è quello dell'icona dell'app così com'è disegnata nel dock
// (con l'ingrandimento); app non nel dock o Dash2Dock spento = comportamento di GNOME.

import Mtk from 'gi://Mtk';
import Shell from 'gi://Shell';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {ExtensionState} from 'resource:///org/gnome/shell/misc/extensionUtils.js';

const DASH2DOCK = 'dash2dock-lite@icedman.github.com';

function dockIconRect(window) {
    const ext = Main.extensionManager.lookup(DASH2DOCK);
    if (ext?.state !== ExtensionState.ACTIVE)
        return null;
    const docks = ext.stateObj?.docks ?? [];
    const app = Shell.WindowTracker.get_default().get_window_app(window);
    if (!app || !docks.length)
        return null;
    const dock = docks.find(d => d._monitorIndex === window.get_monitor()) ?? docks[0];
    const icons = dock._findIcons?.() ?? dock.dash?._box?.get_children() ?? [];
    for (const c of icons) {
        if ((c._appwell ?? c.child)?.app !== app)
            continue;
        const shown = c._renderer ?? c._icon ?? c;
        const [x, y] = shown.get_transformed_position();
        const [width, height] = shown.get_transformed_size();
        if (!(width > 0 && height > 0))
            continue;
        // Dock nascosto (autohide sopra una finestra massimizzata): l'icona è
        // fuori schermo; si resta sul bordo del monitor, dove il dock ricompare.
        const m = Main.layoutManager.monitors[window.get_monitor()] ?? Main.layoutManager.primaryMonitor;
        const clamp = (v, size, lo, len) => Math.min(Math.max(v, lo), lo + len - size);
        return new Mtk.Rectangle({
            x: Math.round(clamp(x, width, m.x, m.width)),
            y: Math.round(clamp(y, height, m.y, m.height)),
            width: Math.round(width),
            height: Math.round(height),
        });
    }
    return null;
}

export class DockMinimizeTarget {
    enable() {
        this._windows = new Set();
        this._touched = new WeakSet();
        for (const actor of global.get_window_actors())
            this._track(actor.meta_window);
        global.display.connectObject('window-created', (_d, w) => this._track(w), this);
    }

    disable() {
        global.display.disconnectObject(this);
        for (const w of this._windows) {
            w.disconnectObject(this);
            // via la geometria impostata da qui: torna quella di GNOME (nessuna)
            if (this._touched.has(w))
                w.set_icon_geometry(null);
        }
        this._windows = null;
        this._touched = null;
    }

    _track(window) {
        if (this._windows.has(window))
            return;
        this._windows.add(window);
        window.connectObject(
            'notify::minimized', () => this._update(window),
            'unmanaged', () => {
                window.disconnectObject(this);
                this._windows.delete(window);
            }, this);
    }

    _update(window) {
        let rect = null;
        try {
            rect = dockIconRect(window);
        } catch (e) {
            console.error(`famiglia-tweaks: icona del dock per "${window.get_title()}": ${e}`);
        }
        if (rect) {
            window.set_icon_geometry(rect);
            this._touched.add(window);
        } else if (this._touched.has(window)) {
            window.set_icon_geometry(null);
            this._touched.delete(window);
        }
    }
}
