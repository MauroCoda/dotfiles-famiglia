// Famiglia unica di curve e durate per le animazioni della shell (stile macOS)
// e override delle animazioni di sistema di GNOME 50.
//
// Come funziona: le animazioni di GNOME sono chiamate a `actor.ease({...})`
// o `adjustment.ease(...)` con durata e curva fissate nel codice della shell.
// Invece di copiare quelle funzioni, qui si lascia partire l'animazione
// originale e subito dopo si "riaccorda" la transizione appena creata
// (Clutter.PropertyTransition, recuperata con get_transition): durata e curva
// cubic-bezier. Niente viene copiato dalla shell, quindi la logica (callback,
// stati, grab) resta quella originale; disattivando la funzione tutto torna
// com'era (InjectionManager).

import Clutter from 'gi://Clutter';
import Graphene from 'gi://Graphene';

import {InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {adjustAnimationTime} from 'resource:///org/gnome/shell/misc/animationUtils.js';
import {ControlsManager} from 'resource:///org/gnome/shell/ui/overviewControls.js';
import {MessageTray} from 'resource:///org/gnome/shell/ui/messageTray.js';
import {SwitcherPopup} from 'resource:///org/gnome/shell/ui/switcherPopup.js';
import {WindowManager} from 'resource:///org/gnome/shell/ui/windowManager.js';
import {WorkspaceAnimationController} from 'resource:///org/gnome/shell/ui/workspaceAnimation.js';
import {WorkspacesDisplay, WorkspacesView} from 'resource:///org/gnome/shell/ui/workspacesView.js';

// Curve cubic-bezier (come in CSS: x1, y1, x2, y2)
export const CURVES = {
    out: [0.22, 1, 0.36, 1],          // uscita morbida, senza rimbalzo
    spring: [0.3, 1.25, 0.4, 1],      // molla leggera: supera il bersaglio di ~2% e rientra
    springSoft: [0.3, 1.12, 0.45, 1], // molla appena accennata (~1%)
    bounce: [0.34, 1.56, 0.64, 1],    // molla evidente (easeOutBack)
    in: [0.5, 0, 0.75, 0.2],          // entrata, per le chiusure
};

export const OPEN_MS = 300;    // aperture (panoramica, menu, banner, Alt+Tab)
export const CLOSE_MS = 240;   // chiusure
export const SWITCH_MS = 300;  // cambio scrivania, anteprima tiling

function bezier(curve) {
    const [x1, y1, x2, y2] = curve;
    return [new Graphene.Point({x: x1, y: y1}), new Graphene.Point({x: x2, y: y2})];
}

// Riaccorda le transizioni `props` (nomi Clutter, con _ o -) di un attore o
// di un St.Adjustment appena avviate con ease(): nuova durata e/o curva.
// Se l'animazione non è partita (animazioni disattivate, attore non mappato)
// non c'è transizione e non succede nulla.
export function retune(animatable, props, {duration, curve} = {}) {
    if (!animatable)
        return;
    const [c1, c2] = curve ? bezier(curve) : [null, null];
    for (const p of props) {
        const t = animatable.get_transition(p.replaceAll('_', '-'));
        if (!t)
            continue;
        if (duration !== undefined)
            t.set_duration(adjustAnimationTime(duration));
        if (c1)
            t.set_cubic_bezier_progress(c1, c2);
    }
}

// Curva per il cambio di scrivania (proprietà "progress" di un MonitorGroup di
// workspaceAnimation.js): la molla solo se oltre l'arrivo c'è un'altra
// scrivania preparata. Oltre la prima/l'ultima GNOME legge un indice che non
// esiste (workspaceIndices[Math.ceil(progress)] → NaN nel valore
// dell'aggiustamento delle scrivanie) e si vedrebbe lo sfondo grigio del
// contenitore. Da tastiera GNOME prepara solo partenza e arrivo: lì è sempre
// "out"; nel gesto ci sono tutte le scrivanie e la molla vale verso quelle interne.
export function retuneWorkspaceSwitch(group, target, params = {}) {
    const snaps = group.getSnapPoints?.() ?? [];
    const edge = !snaps.length ||
        target <= Math.min(...snaps) + 1e-6 || target >= Math.max(...snaps) - 1e-6;
    retune(group, ['progress'], {...params, curve: edge ? CURVES.out : CURVES.springSoft});
}

// ease() con curva bezier della famiglia: stessi parametri di actor.ease()
export function easeCurve(actor, params, curve) {
    actor.ease(params);
    const props = Object.keys(params).filter(k =>
        !['duration', 'mode', 'delay', 'onComplete', 'onStopped', 'repeatCount', 'autoReverse'].includes(k));
    retune(actor, props, {curve});
}

// ---------------------------------------------------------------------------
// Animazioni di sistema. Ogni voce: cosa fa GNOME 50 → cosa facciamo.
// ---------------------------------------------------------------------------
export class ShellAnimations {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        const inj = this._injections = new InjectionManager();

        // 1. Cambio scrivania (scorrimento delle scrivanie, tastiera/gesto)
        //    GNOME: 250 ms EASE_OUT_CUBIC → 300 ms, molla appena accennata
        //    (oltre l'ultima scrivania si vedrebbe lo sfondo grigio del
        //    contenitore, per questo la molla è minima).
        inj.overrideMethod(WorkspaceAnimationController.prototype, 'animateSwitch', original => {
            return function (from, to, ...rest) {
                original.call(this, from, to, ...rest);
                const toWs = global.workspace_manager.get_workspace_by_index(to);
                for (const group of this._switchData?.monitors ?? [])
                    retuneWorkspaceSwitch(group, group.getWorkspaceProgress(toWs), {duration: SWITCH_MS});
            };
        });

        // 2. Panoramica: apertura (250 ms EASE_OUT_SINE), chiusura (250 ms
        //    EASE_OUT_QUAD), passaggio finestre ↔ griglia app (250 ms
        //    EASE_OUT_SINE) → 300/240/300 ms, curva "out" morbida.
        const retuneState = (method, duration) => {
            inj.overrideMethod(ControlsManager.prototype, method, original => {
                return function (...args) {
                    const r = original.call(this, ...args);
                    retune(this._stateAdjustment, ['value'], {duration, curve: CURVES.out});
                    return r;
                };
            });
        };
        retuneState('animateToOverview', OPEN_MS);
        retuneState('animateFromOverview', CLOSE_MS);
        retuneState('_onShowAppsButtonToggled', OPEN_MS);

        // 3. Cambio scrivania dentro la panoramica (250 ms EASE_OUT_CUBIC)
        //    → 300 ms con molla leggera (qui oltre il bersaglio si vedono le
        //    scrivanie vicine, nessuno sfondo vuoto).
        for (const [proto, method] of [[WorkspacesView.prototype, '_scrollToActive'], [WorkspacesDisplay.prototype, '_activeWorkspaceChanged']]) {
            inj.overrideMethod(proto, method, original => {
                return function (...args) {
                    original.call(this, ...args);
                    retune(this._scrollAdjustment, ['value'], {duration: SWITCH_MS, curve: CURVES.spring});
                };
            });
        }

        // 4. Banner delle notifiche: comparsa (200 ms, zoom 0.9→1
        //    EASE_OUT_BACK) → 300 ms molla leggera; scomparsa (200 ms
        //    EASE_OUT_BACK) → 240 ms curva "in".
        inj.overrideMethod(MessageTray.prototype, '_updateShowingNotification', original => {
            return function (...args) {
                original.call(this, ...args);
                retune(this._bannerBin, ['opacity'], {duration: OPEN_MS, curve: CURVES.out});
                retune(this._bannerBin, ['y', 'scale-x', 'scale-y'], {duration: OPEN_MS, curve: CURVES.spring});
            };
        });
        inj.overrideMethod(MessageTray.prototype, '_hideNotification', original => {
            return function (animate, ...args) {
                original.call(this, animate, ...args);
                if (animate)
                    retune(this._bannerBin, ['opacity', 'y'], {duration: CLOSE_MS, curve: CURVES.in});
            };
        });

        // 5. Alt+Tab (e Super+Tab, cambio tastiera…): GNOME lo fa apparire di
        //    colpo dopo 150 ms e lo dissolve in 100 ms → comparsa con
        //    dissolvenza + zoom 0.96→1 (250 ms), dissolvenza di uscita 200 ms.
        inj.overrideMethod(SwitcherPopup.prototype, '_showImmediately', original => {
            return function (...args) {
                const wasPending = this._initialDelayTimeoutId !== 0;
                original.call(this, ...args);
                if (!wasPending || this.opacity !== 255)
                    return;
                this.set_pivot_point(0.5, 0.5);
                this.opacity = 0;
                this.scale_x = 0.96;
                this.scale_y = 0.96;
                easeCurve(this, {opacity: 255, scale_x: 1, scale_y: 1, duration: 250}, CURVES.out);
            };
        });
        inj.overrideMethod(SwitcherPopup.prototype, 'fadeAndDestroy', original => {
            return function (...args) {
                // Popup mai comparso (Alt+Tab rilasciato prima dei 150 ms):
                // l'originale lo distrugge subito e non c'è dissolvenza da riaccordare.
                const shown = this.opacity > 0;
                this.remove_transition('scale-x');
                this.remove_transition('scale-y');
                original.call(this, ...args);
                if (shown)
                    retune(this, ['opacity'], {duration: 200, curve: CURVES.out});
            };
        });

        // 6. Anteprima di tiling (trascinando una finestra al bordo / Super+←→):
        //    250 ms EASE_OUT_QUAD → 300 ms molla leggera; scomparsa 240 ms.
        inj.overrideMethod(WindowManager.prototype, '_showTilePreview', original => {
            return function (...args) {
                original.call(this, ...args);
                retune(this._tilePreview, ['opacity'], {duration: SWITCH_MS, curve: CURVES.out});
                retune(this._tilePreview, ['x', 'y', 'width', 'height'], {duration: SWITCH_MS, curve: CURVES.spring});
            };
        });
        inj.overrideMethod(WindowManager.prototype, '_hideTilePreview', original => {
            return function (...args) {
                original.call(this, ...args);
                retune(this._tilePreview, ['opacity'], {duration: CLOSE_MS, curve: CURVES.out});
            };
        });
    }

    disable() {
        this._injections?.clear();
        this._injections = null;
        // Alt+Tab eventualmente aperto con la nostra scala
        Main.uiGroup.get_children().forEach(c => {
            if (c instanceof SwitcherPopup) {
                c.scale_x = 1;
                c.scale_y = 1;
            }
        });
    }
}
