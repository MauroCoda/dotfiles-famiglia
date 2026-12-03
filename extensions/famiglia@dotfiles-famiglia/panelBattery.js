// Batteria sempre visibile nella barra in alto, stile macOS (chiave
// panel-battery, PANEL_BATTERY): icona con il riempimento proporzionale al
// livello + percentuale, all'inizio delle icone di stato dell'isola di destra.
//
// - Sta dentro il pulsante del menu rapido (box _indicators, prima delle
//   altre icone): il clic apre il menu rapido come sulle altre icone, senza
//   gestori propri.
// - Colori della notch e della card Batteria (stessa regola di
//   quickSettingsCards.js _batteryLevel): in carica verde col fulmine;
//   scollegata verde sopra la soglia bassa, rossa alla soglia bassa o sotto,
//   rossa che pulsa (ritmo del bordo della notch) alla soglia critica o sotto.
// - Senza batteria (PC fisso, VM: UPower senza DisplayDevice di tipo batteria)
//   l'indicatore non c'è.
// - L'icona della batteria di GNOME nello stesso pulsante (visibile a menu
//   rapido classico) diventa quella di spegnimento, come con le card: niente
//   doppioni.
// Dati da BatteryWatcher (UPower, a eventi): nessun timer.

import Clutter from 'gi://Clutter';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';

import {BatteryWatcher} from './notchServices.js';

const PULSE_MS = 500;                       // ritmo del bordo della notch e della card
const PULSE_MIN_OPACITY = 60;              // come la notch e la card
const LEVEL_CLASSES = ['ok', 'low', 'critical', 'charging'].map(l => `macos-panel-battery-${l}`);

// corpo arrotondato, punta a destra, riempimento proporzionale, fulmine in carica
function drawBattery(area) {
    const cr = area.get_context();
    const [w, h] = area.get_surface_size();
    const fg = area.get_theme_node().get_foreground_color();
    const frac = Math.clamp(area._fraction ?? 0, 0, 1);
    const nubW = 2, gap = 1, line = 1.2;
    const bw = w - nubW - gap, r = 3.5;
    const rect = (x, y, rw, rh, rad) => {
        cr.newSubPath();
        cr.arc(x + rw - rad, y + rad, rad, -Math.PI / 2, 0);
        cr.arc(x + rw - rad, y + rh - rad, rad, 0, Math.PI / 2);
        cr.arc(x + rad, y + rh - rad, rad, Math.PI / 2, Math.PI);
        cr.arc(x + rad, y + rad, rad, Math.PI, 1.5 * Math.PI);
        cr.closePath();
    };
    // contorno e punta
    cr.setSourceRGBA(1, 1, 1, 0.45);
    cr.setLineWidth(line);
    rect(line / 2, line / 2, bw - line, h - line, r);
    cr.stroke();
    rect(bw + gap, h * 0.33, nubW, h * 0.34, 0.8);
    cr.fill();
    // riempimento (almeno una lineetta visibile anche a pochi %)
    const pad = 2.2, inner = bw - 2 * pad;
    const fw = frac > 0 ? Math.max(2, inner * frac) : 0;
    if (fw > 0) {
        cr.setSourceRGBA(fg.red / 255, fg.green / 255, fg.blue / 255, 1);
        rect(pad, pad, fw, h - 2 * pad, Math.min(1.8, fw / 2));
        cr.fill();
    }
    // fulmine: bianco con il contorno nero, al centro del corpo
    if (area._charging) {
        const cx = bw / 2, cy = h / 2, s = h / 12;
        cr.moveTo(cx + 1.2 * s, cy - 5.6 * s);
        cr.lineTo(cx - 2.6 * s, cy + 0.8 * s);
        cr.lineTo(cx - 0.1 * s, cy + 0.8 * s);
        cr.lineTo(cx - 1.2 * s, cy + 5.6 * s);
        cr.lineTo(cx + 2.6 * s, cy - 0.8 * s);
        cr.lineTo(cx + 0.1 * s, cy - 0.8 * s);
        cr.closePath();
        cr.setSourceRGBA(0, 0, 0, 1);
        cr.setLineWidth(1.6);
        cr.strokePreserve();
        cr.setSourceRGBA(1, 1, 1, 1);
        cr.fill();
    }
    cr.$dispose();
}

export class PanelBattery {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        const qs = Main.panel.statusArea.quickSettings;
        this._box = qs?._indicators;
        if (!this._box)
            return;
        this._level = null;

        this.actor = new St.BoxLayout({
            style_class: 'macos-panel-battery',
            y_align: Clutter.ActorAlign.CENTER,
            visible: false,
        });
        this._icon = new St.DrawingArea({style_class: 'macos-panel-battery-icon', y_align: Clutter.ActorAlign.CENTER});
        this._icon.connect('repaint', drawBattery);
        this._label = new St.Label({style_class: 'macos-panel-battery-pct', y_align: Clutter.ActorAlign.CENTER});
        this.actor.add_child(this._icon);
        this.actor.add_child(this._label);
        this._box.insert_child_at_index(this.actor, 0);
        // resta la prima icona anche se altre vengono aggiunte dopo
        this._box.connectObject('child-added', () => {
            if (this.actor && this._box.get_child_at_index(0) !== this.actor)
                this._box.set_child_at_index(this.actor, 0);
        }, this);
        this.actor.connectObject('notify::mapped', () => this._syncPulse(), this);

        // icona batteria di GNOME nello stesso pulsante → spegnimento
        this._system = qs._system;
        this._injections = new InjectionManager();
        const self = this;
        if (this._system?._sync) {
            this._injections.overrideMethod(this._system, '_sync', original => function () {
                original.call(this);
                if (self.actor?.visible) {
                    this._indicator.icon_name = 'system-shutdown-symbolic';
                    this._percentageLabel.hide();
                }
            });
        }

        this._settings.connectObject(
            'changed::battery-low-threshold', () => this._sync(),
            'changed::battery-critical-threshold', () => this._sync(), this);
        this._watcher = new BatteryWatcher(() => this._sync());
        this._sync();
    }

    disable() {
        if (!this._box)
            return;
        this._settings.disconnectObject(this);
        this._watcher?.destroy();
        this._watcher = null;
        this._box.disconnectObject(this);
        this._injections?.clear();
        this._injections = null;
        this.actor.destroy();
        this.actor = this._icon = this._label = null;
        this._system?._sync?.();
        this._system = null;
        this._box = null;
    }

    // stessa regola di quickSettingsCards.js _batteryLevel
    _levelOf(state) {
        if (state.plugged)
            return 'charging';
        const low = this._settings.get_int('battery-low-threshold');
        const critical = Math.min(this._settings.get_int('battery-critical-threshold'), low);
        if (state.percentage <= critical)
            return 'critical';
        return state.percentage <= low ? 'low' : 'ok';
    }

    _sync() {
        if (!this.actor)
            return;
        const state = this._watcher?.state ?? null;
        const wasVisible = this.actor.visible;
        this.actor.visible = !!state;
        if (state) {
            this._label.text = `${state.percentage}%`;
            this._icon._fraction = state.percentage / 100;
            this._icon._charging = state.plugged;
            this._icon.queue_repaint();
            const level = this._levelOf(state);
            if (level !== this._level) {
                for (const c of LEVEL_CLASSES)
                    this.actor.remove_style_class_name(c);
                this.actor.add_style_class_name(`macos-panel-battery-${level}`);
                this._level = level;
            }
        }
        if (wasVisible !== this.actor.visible)
            this._system?._sync?.();
        this._syncPulse();
    }

    // pulsazione sotto la soglia critica; Clutter non anima attori non mappati
    _syncPulse() {
        const a = this.actor;
        if (!a)
            return;
        if (a.visible && this._level === 'critical' && a.mapped) {
            if (!a.get_transition('opacity')) {
                a.ease({
                    opacity: PULSE_MIN_OPACITY,
                    duration: PULSE_MS,
                    mode: Clutter.AnimationMode.EASE_IN_OUT_SINE,
                    repeatCount: -1,
                    autoReverse: true,
                });
            }
        } else if (a.get_transition('opacity') || a.opacity !== 255) {
            a.remove_transition('opacity');
            a.opacity = 255;
        }
    }
}
