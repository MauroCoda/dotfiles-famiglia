// Volume e luminosità per la notch (islandsPanel.js, chiave notch-osd): stato
// e comandi, come li usa GNOME 50.
//  - volume: uscita predefinita del mixer (status/volume.js, getMixerControl):
//    0..1 = 0..100%, sotto 1 unità si silenzia (come lo slider del menu);
//  - luminosità: Main.brightnessManager.globalScale (0..1), che può comparire,
//    sparire o cambiare (segnale 'changed'); null = nessuna retroilluminazione.
// onChange(kind) arriva a ogni variazione ('volume' | 'brightness').

import Gio from 'gi://Gio';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {getMixerControl} from 'resource:///org/gnome/shell/ui/status/volume.js';

const VOLUME_STEP = 0.05;   // rotellina: 5% a scatto

export class LevelControls {
    constructor(onChange) {
        this._onChange = onChange;
        this._control = getMixerControl();
        this._control.connectObject(
            'default-sink-changed', () => this._trackSink(),
            'state-changed', () => this._trackSink(), this);
        this._trackSink();
        Main.brightnessManager?.connectObject('changed', () => this._trackBrightness(), this);
        this._trackBrightness();
    }

    destroy() {
        this._control?.disconnectObject(this);
        this._sink?.disconnectObject(this);
        this._scale?.disconnectObject(this);
        Main.brightnessManager?.disconnectObject(this);
        this._control = this._sink = this._scale = null;
        this._onChange = null;
    }

    _trackSink() {
        const sink = this._control.get_default_sink?.() ?? null;
        if (sink === this._sink)
            return;
        this._sink?.disconnectObject(this);
        this._sink = sink;
        sink?.connectObject(
            'notify::volume', () => this._onChange?.('volume'),
            'notify::is-muted', () => this._onChange?.('volume'), this);
        this._onChange?.('volume');
    }

    _trackBrightness() {
        const scale = Main.brightnessManager?.globalScale ?? null;
        if (scale === this._scale)
            return;
        this._scale?.disconnectObject(this);
        this._scale = scale;
        scale?.connectObject('notify::value', () => this._onChange?.('brightness'), this);
        this._onChange?.('brightness');
    }

    // ---- volume
    get hasVolume() {
        return !!this._sink;
    }

    get volume() {
        if (!this._sink || this._sink.is_muted)
            return 0;
        return this._sink.volume / this._control.get_vol_max_norm();
    }

    setVolume(value) {
        const sink = this._sink;
        if (!sink)
            return;
        const volume = Math.clamp(value, 0, 1) * this._control.get_vol_max_norm();
        if (volume < 1) {
            sink.volume = 0;
            if (!sink.is_muted)
                sink.change_is_muted(true);
        } else {
            sink.volume = volume;
            if (sink.is_muted)
                sink.change_is_muted(false);
        }
        sink.push_volume();
    }

    stepVolume(steps) {
        this.setVolume(this.volume + steps * VOLUME_STEP);
    }

    volumeIcon() {
        const v = this.volume;
        const name = v <= 0 ? 'muted' : v < 1 / 3 ? 'low' : v < 2 / 3 ? 'medium' : 'high';
        return new Gio.ThemedIcon({name: `audio-volume-${name}-symbolic`});
    }

    // ---- luminosità
    get hasBrightness() {
        return !!this._scale;
    }

    get brightness() {
        return this._scale?.value ?? 0;
    }

    setBrightness(value) {
        if (this._scale)
            this._scale.value = Math.clamp(value, 0, 1);
    }

    brightnessIcon() {
        return new Gio.ThemedIcon({name: 'display-brightness-symbolic'});
    }
}
