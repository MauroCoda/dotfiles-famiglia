// Famiglia Tweaks — estensione locale per GNOME Shell 50 (Ubuntu Famiglia).
// Versione ridotta di un'estensione personale "macOS Tweaks": solo le funzioni
// semplici e sobrie. Ognuna è indipendente e si accende/spegne da gsettings
// (org.gnome.shell.extensions.famiglia-tweaks), così scripts/04-look.sh può
// attivare solo ciò che è stato scelto in setup.sh senza riavviare la sessione.
//   menu-animation     menu del pannello con zoom + dissolvenza dal punto del clic
//   window-animation   durata/curva uniforme per ingrandisci e schermo intero
//   islands-panel      barra in alto a isole con la notch (data, ora, meteo)
//   shell-animations   curve e durate uniformi per panoramica, griglia app, Alt+Tab
//   panel-battery      batteria con percentuale nella barra (solo portatili)
//   theme-follow       stili Chiaro/Scuro/OLED/Glass (selettore nel menu rapido, styles.js):
//                      tema della shell, tema GTK3, fondo del dock, nero e sfocature
//   desktop-widgets    widget sul desktop: orologio, meteo, calendario del mese

import Clutter from 'gi://Clutter';
import St from 'gi://St';

import {Extension, InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {BoxPointer, PopupAnimation} from 'resource:///org/gnome/shell/ui/boxpointer.js';
import {WindowManager} from 'resource:///org/gnome/shell/ui/windowManager.js';

import {IslandsPanel} from './islandsPanel.js';
import {CURVES, ShellAnimations, retune} from './animations.js';
import {PanelBattery} from './panelBattery.js';
import {ThemeFollow} from './themeFollow.js';
import {DesktopWidgets} from './desktopWidgets.js';

// ---------------------------------------------------------------------------
// 1. Animazione dei menu del pannello: zoom + dissolvenza con perno nel punto
//    della freccia (cioè sotto l'indicatore cliccato). La chiusura dura il 75%.
//    L'orologio, con la barra a isole, ha la sua animazione (islandsPanel.js:
//    il calendario esce dalla notch).
// ---------------------------------------------------------------------------
const MENU_START_SCALE = 0.88;

class MenuAnimation {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        const settings = this._settings;
        this._injections = new InjectionManager();

        const isPanelMenu = box => box._sourceActor && Main.panel.contains(box._sourceActor);
        const pivotFor = box => {
            const w = Math.max(box.width, 1);
            const h = Math.max(box.height, 1);
            const o = box._arrowOrigin ?? 0;
            switch (box.arrowSide) {
            case St.Side.TOP: return [Math.clamp(o / w, 0, 1), 0];
            case St.Side.BOTTOM: return [Math.clamp(o / w, 0, 1), 1];
            case St.Side.LEFT: return [0, Math.clamp(o / h, 0, 1)];
            case St.Side.RIGHT: return [1, Math.clamp(o / h, 0, 1)];
            default: return [0.5, 0];
            }
        };

        this._injections.overrideMethod(BoxPointer.prototype, 'open', original => {
            return function (animate, onComplete) {
                if (!(animate & PopupAnimation.FULL) || !isPanelMenu(this))
                    return original.call(this, animate, onComplete);

                this.opacity = 0;
                // input libero già durante l'apertura (come per il calendario,
                // islandsPanel.js): i clic dell'animazione non vanno persi
                this._muteInput = false;
                this._muteKeys = false;
                this.show();
                // Forza l'allocazione: così _arrowOrigin e la larghezza sono validi
                // già alla prima apertura.
                this.get_allocation_box();
                const [px, py] = pivotFor(this);
                this.set_pivot_point(px, py);
                this.translation_x = 0;
                this.translation_y = 0;
                this.scale_x = MENU_START_SCALE;
                this.scale_y = MENU_START_SCALE;

                this.ease({
                    opacity: 255,
                    scale_x: 1,
                    scale_y: 1,
                    duration: settings.get_int('menu-animation-time'),
                    mode: Clutter.AnimationMode.EASE_OUT_CUBIC,
                    onComplete: () => {
                        this._muteInput = false;
                        if (onComplete)
                            onComplete();
                    },
                });
                retune(this, ['opacity', 'scale-x', 'scale-y'], {curve: CURVES.out});
                return undefined;
            };
        });

        this._injections.overrideMethod(BoxPointer.prototype, 'close', original => {
            return function (animate, onComplete) {
                if (!(animate & PopupAnimation.FULL) || !isPanelMenu(this))
                    return original.call(this, animate, onComplete);
                if (!this.visible)
                    return undefined;

                const [px, py] = pivotFor(this);
                this.set_pivot_point(px, py);
                this._muteInput = true;
                this._muteKeys = true;
                this.remove_all_transitions();
                this.ease({
                    opacity: 0,
                    scale_x: MENU_START_SCALE,
                    scale_y: MENU_START_SCALE,
                    duration: Math.round(settings.get_int('menu-animation-time') * 0.75),
                    mode: Clutter.AnimationMode.EASE_IN_QUAD,
                    onComplete: () => {
                        this.hide();
                        this.opacity = 0;
                        this.translation_x = 0;
                        this.translation_y = 0;
                        this.scale_x = 1;
                        this.scale_y = 1;
                        if (onComplete)
                            onComplete();
                    },
                });
                retune(this, ['opacity', 'scale-x', 'scale-y'], {curve: CURVES.in});
                return undefined;
            };
        });
    }

    disable() {
        this._injections?.clear();
        this._injections = null;
    }
}

// ---------------------------------------------------------------------------
// 2. Ingrandimento / ripristino / schermo intero: stessa animazione nativa di
//    GNOME (zoom con dissolvenza del vecchio frame) ma con durata scelta in
//    setup.sh e curva morbida.
//    È una copia di WindowManager._sizeChangedWindow di GNOME 50 con le due
//    costanti sostituite.
// ---------------------------------------------------------------------------
class WindowAnimation {
    constructor(settings) {
        this._settings = settings;
    }

    enable() {
        const settings = this._settings;
        this._injections = new InjectionManager();
        this._injections.overrideMethod(WindowManager.prototype, '_sizeChangedWindow', () => {
            return function (shellwm, actor) {
                if (!actor.__animationInfo)
                    return;
                if (this._resizing.has(actor))
                    return;

                const duration = settings.get_int('window-animation-time');
                const mode = Clutter.AnimationMode.EASE_OUT_CUBIC;   // poi riaccordata sulla curva "out" della famiglia

                const actorClone = actor.__animationInfo.clone;
                const targetRect = actor.meta_window.get_frame_rect();
                const sourceRect = actor.__animationInfo.oldRect;

                const scaleX = targetRect.width / sourceRect.width;
                const scaleY = targetRect.height / sourceRect.height;

                this._resizePending.delete(actor);
                this._resizing.add(actor);

                Main.uiGroup.add_child(actorClone);

                actorClone.ease({
                    x: targetRect.x,
                    y: targetRect.y,
                    scale_x: scaleX,
                    scale_y: scaleY,
                    opacity: 0,
                    duration,
                    mode,
                });

                actor.translation_x = -targetRect.x + sourceRect.x;
                actor.translation_y = -targetRect.y + sourceRect.y;
                actor.scale_x = 1 / scaleX;
                actor.scale_y = 1 / scaleY;

                actor.ease({
                    scale_x: 1,
                    scale_y: 1,
                    translation_x: 0,
                    translation_y: 0,
                    duration,
                    mode,
                    onStopped: () => this._sizeChangeWindowDone(shellwm, actor),
                });
                retune(actorClone, ['x', 'y', 'scale-x', 'scale-y', 'opacity'], {curve: CURVES.out});
                retune(actor, ['scale-x', 'scale-y', 'translation-x', 'translation-y'], {curve: CURVES.out});

                if (!actor.__animationInfo)
                    return;

                actor.thaw();
                actor.__animationInfo.frozen = false;
            };
        });
    }

    disable() {
        this._injections?.clear();
        this._injections = null;
    }
}

// ---------------------------------------------------------------------------
export default class FamigliaTweaksExtension extends Extension {
    enable() {
        this._settings = this.getSettings();
        this._features = {
            'menu-animation': new MenuAnimation(this._settings),
            'window-animation': new WindowAnimation(this._settings),
            'islands-panel': new IslandsPanel(this._settings),
            'shell-animations': new ShellAnimations(this._settings),
            'panel-battery': new PanelBattery(this._settings),
            'theme-follow': new ThemeFollow(this._settings),
            'desktop-widgets': new DesktopWidgets(this._settings),
        };
        this._active = new Set();
        for (const key of Object.keys(this._features)) {
            this._settings.connectObject(`changed::${key}`, () => this._syncFeature(key), this);
            this._syncFeature(key);
        }
    }

    disable() {
        this._settings?.disconnectObject(this);
        for (const key of [...this._active])
            this._setActive(key, false);
        this._features = null;
        this._active = null;
        this._settings = null;
    }

    _syncFeature(key) {
        this._setActive(key, this._settings.get_boolean(key));
    }

    _setActive(key, want) {
        const feature = this._features[key];
        const isActive = this._active.has(key);
        if (want === isActive)
            return;
        try {
            if (want)
                feature.enable();
            else
                feature.disable();
        } catch (e) {
            console.error(`famiglia-tweaks: errore in ${key} (${want ? 'enable' : 'disable'}): ${e}\n${e.stack}`);
            if (want)
                return;
        }
        if (want)
            this._active.add(key);
        else
            this._active.delete(key);
    }
}
