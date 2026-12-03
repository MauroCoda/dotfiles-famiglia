// Schermata di blocco (Famiglia) — schermata di blocco stile macOS per GNOME Shell 50.
//
// Resta attiva anche a schermo bloccato (session-modes: user, unlock-dialog),
// ma non costruisce niente: modifica solo alcuni metodi di UnlockDialog e
// ScreenShield con InjectionManager. Ogni modifica è dentro un try/catch che,
// in caso di errore, ripiega sul comportamento originale di GNOME: un errore
// qui non deve mai impedire lo sblocco.
//
// - Sfondo: l'immagine `background-file` (non quella del desktop), con la
//   stessa sfocatura di GNOME e una luminosità un po' più bassa.
// - Orologio: data sopra l'ora (come su iPhone/macOS), in alto al centro; resta
//   visibile anche quando compaiono avatar e campo password.
// - Comparsa e sblocco: dissolvenza con un leggero zoom invece della "tenda"
//   che scende e risale. La transizione originale resta (è lei a chiamare
//   _lockScreenShown/_completeDeactivate alla fine), ma senza spostamento.

import Clutter from 'gi://Clutter';
import GDesktopEnums from 'gi://GDesktopEnums';
import Gio from 'gi://Gio';
import GObject from 'gi://GObject';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {Extension, InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {UnlockDialog} from 'resource:///org/gnome/shell/ui/unlockDialog.js';
import {ScreenShield} from 'resource:///org/gnome/shell/ui/screenShield.js';

const SHOW_MS = 420;     // comparsa
const HIDE_MS = 360;     // sblocco
const ZOOM = 1.04;       // scala di partenza (comparsa) e di arrivo (sblocco)
const BLUR_RADIUS = 60;  // GNOME: 90 (qui l'immagine resta riconoscibile)

function warn(where, e) {
    console.error(`lockscreen@dotfiles-famiglia: ${where}: ${e}\n${e?.stack ?? ''}`);
}

// La transizione translation-y avviata da GNOME resta in vita (con la sua
// durata e il suo onComplete) ma non sposta più nulla: da `y` a `y`.
function freezeTranslation(actor, y, duration) {
    const t = actor.get_transition('translation-y');
    if (!t)
        return false;
    const v = new GObject.Value();
    v.init(GObject.TYPE_FLOAT);
    v.set_float(y);
    t.set_from(v);
    t.set_to(v);
    t.set_duration(duration);
    // niente actor.translation_y = y: assegnare la proprietà fermerebbe la
    // transizione e il suo onComplete non verrebbe più chiamato
    return true;
}

function resetGroup(group) {
    group.remove_transition('opacity');
    group.remove_transition('scale-x');
    group.remove_transition('scale-y');
    group.opacity = 255;
    group.set_scale(1, 1);
}

export default class LockScreenExtension extends Extension {
    enable() {
        const settings = this._settings = this.getSettings();
        const inj = this._injections = new InjectionManager();

        // ---- sfondo ----
        inj.overrideMethod(UnlockDialog.prototype, '_createBackground', original => {
            return function (monitorIndex) {
                const path = settings.get_string('background-file');
                const file = path ? Gio.File.new_for_path(path) : null;
                if (!file?.query_exists(null))
                    return original.call(this, monitorIndex);
                try {
                    const monitor = Main.layoutManager.monitors[monitorIndex];
                    const widget = new St.Widget({
                        style_class: 'screen-shield-background',
                        x: monitor.x,
                        y: monitor.y,
                        width: monitor.width,
                        height: monitor.height,
                        effect: new Shell.BlurEffect({name: 'blur'}),
                    });
                    const background = new Meta.Background({meta_display: global.display});
                    background.set_file(file, GDesktopEnums.BackgroundStyle.ZOOM);
                    const actor = new Meta.BackgroundActor({
                        meta_display: global.display,
                        monitor: monitorIndex,
                        request_mode: Clutter.RequestMode.CONTENT_SIZE,
                    });
                    actor.content.set({background, vignette: false});
                    widget.add_child(actor);
                    // _updateBackgrounds/_onDestroy chiamano destroy() su
                    // ogni elemento; il widget lo distrugge già il gruppo
                    this._bgManagers.push({destroy() {}});
                    this._backgroundGroup.add_child(widget);
                } catch (e) {
                    warn('sfondo', e);
                    original.call(this, monitorIndex);
                }
                return undefined;
            };
        });

        inj.overrideMethod(UnlockDialog.prototype, '_updateBackgroundEffects', original => {
            return function (...args) {
                original.call(this, ...args);
                try {
                    const {scaleFactor} = St.ThemeContext.get_for_stage(global.stage);
                    for (const widget of this._backgroundGroup) {
                        widget.get_effect('blur')?.set({
                            brightness: settings.get_double('brightness'),
                            radius: BLUR_RADIUS * scaleFactor,
                        });
                    }
                } catch (e) {
                    warn('luminosità', e);
                }
            };
        });

        // ---- orologio sempre visibile in alto ----
        // GNOME mette orologio e richiesta password nella stessa pila, a un
        // terzo dell'altezza, e li alterna con una dissolvenza. Qui l'orologio
        // viene spostato in cima allo schermo (traslazione = -y della pila,
        // aggiornata a ogni allocazione) e resta visibile; avatar e password
        // compaiono dove GNOME li mette, sotto.
        // (_showClock gira già alla creazione del dialogo; _setTransitionProgress
        // a ogni passaggio orologio ↔ password)
        const toTop = (dialog, clock) => {
            clock.translation_y = -dialog._stack.get_allocation_box().y1;
        };
        const clockLayout = (dialog, progress) => {
            try {
                const clock = dialog._clock;
                if (!clock)
                    return;
                if (!clock._dotfilesLayout) {
                    clock._dotfilesLayout = true;
                    clock.y_align = Clutter.ActorAlign.START;
                    clock.add_style_class_name('dotfiles-lock-clock');
                    clock.set_child_below_sibling(clock._date, clock._time);
                    dialog._stack.connectObject('notify::allocation', () => toTop(dialog, clock), clock);
                }
                if (progress === undefined)
                    return;
                clock.visible = true;
                clock.set({opacity: 255, scale_x: 1, scale_y: 1});
                toTop(dialog, clock);
                clock._hint.visible = progress < 0.01;
            } catch (e) {
                warn('orologio', e);
            }
        };
        inj.overrideMethod(UnlockDialog.prototype, '_showClock', original => {
            return function (...args) {
                clockLayout(this);
                return original.call(this, ...args);
            };
        });
        inj.overrideMethod(UnlockDialog.prototype, '_setTransitionProgress', original => {
            return function (progress) {
                original.call(this, progress);
                clockLayout(this, progress);
            };
        });

        // ---- comparsa: dissolvenza + zoom invece della tenda dall'alto ----
        inj.overrideMethod(ScreenShield.prototype, '_resetLockScreen', original => {
            return function (params) {
                const group = this._lockDialogGroup;
                try {
                    resetGroup(group);
                } catch (e) {
                    warn('comparsa (prima)', e);
                }
                original.call(this, params);
                try {
                    if (params?.animateLockScreen && freezeTranslation(group, 0, SHOW_MS)) {
                        group.set_pivot_point(0.5, 0.5);
                        group.opacity = 0;
                        group.set_scale(ZOOM, ZOOM);
                        group.ease({
                            opacity: 255,
                            scale_x: 1,
                            scale_y: 1,
                            duration: SHOW_MS,
                            mode: Clutter.AnimationMode.EASE_OUT_CUBIC,
                        });
                    }
                } catch (e) {
                    warn('comparsa', e);
                    resetGroup(group);
                }
            };
        });

        // ---- sblocco: dissolvenza + zoom invece della tenda verso l'alto ----
        inj.overrideMethod(ScreenShield.prototype, '_continueDeactivate', original => {
            return function (animate) {
                original.call(this, animate);
                const group = this._lockDialogGroup;
                try {
                    if (animate && !this._isGreeter && freezeTranslation(group, group.translation_y, HIDE_MS)) {
                        group.set_pivot_point(0.5, 0.5);
                        group.ease({
                            opacity: 0,
                            scale_x: ZOOM,
                            scale_y: ZOOM,
                            duration: HIDE_MS,
                            mode: Clutter.AnimationMode.EASE_OUT_CUBIC,
                        });
                    }
                } catch (e) {
                    warn('sblocco', e);
                    resetGroup(group);
                }
            };
        });

        // a sblocco finito il gruppo torna opaco e a scala 1 (è nascosto):
        // la prossima comparsa senza animazione deve essere subito visibile
        inj.overrideMethod(ScreenShield.prototype, '_completeDeactivate', original => {
            return function (...args) {
                original.call(this, ...args);
                try {
                    resetGroup(this._lockDialogGroup);
                } catch (e) {
                    warn('fine sblocco', e);
                }
            };
        });
    }

    disable() {
        this._injections?.clear();
        this._injections = null;
        try {
            resetGroup(Main.screenShield._lockDialogGroup);
        } catch {
            // nessuno schermo di blocco (modalità senza screenShield)
        }
        this._settings = null;
    }
}
