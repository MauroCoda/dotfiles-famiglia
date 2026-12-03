// Orologio del login (Famiglia) — schermata di login (GDM) di GNOME Shell 50.
//
// Nel login GNOME mostra solo un orologio piccolo al centro della barra
// ("gio 3 dic 11:26"). Qui lo si nasconde e al suo posto, in alto al centro,
// compaiono data (sopra) e ora (grande), con le stesse misure della schermata di
// blocco. Formati: quelli del sistema (LC_TIME di /etc/default/locale, it_CH),
// 24 o 12 ore secondo org.gnome.desktop.interface clock-format.
//
// Nasconde anche il pulsante "Non elencato?" sotto la lista utenti (accesso
// scrivendo un nome utente a mano): per un PC di famiglia confonde e basta.
// GDM non ha un'impostazione solo per questo (disable-user-list toglierebbe
// tutta la lista): il pulsante viene mostrato solo da LoginDialog._showUserList(),
// e qui, subito dopo, lo si rinasconde. Il resto della schermata non cambia.
//
// Installata in /usr/share/gnome-shell/extensions da scripts/05-login.sh e attiva
// solo nella sessione "gdm" (session-modes): nella sessione dell'utente non fa nulla.
// Disattivandola torna l'orologio della barra di GNOME.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Gio from 'gi://Gio';
import GnomeDesktop from 'gi://GnomeDesktop';
import St from 'gi://St';

import {Extension, InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';
import {LoginDialog} from 'resource:///org/gnome/shell/gdm/loginDialog.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

export default class LoginClockExtension extends Extension {
    enable() {
        this._iface = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'});

        this._box = new St.BoxLayout({
            style_class: 'famiglia-login-clock',
            orientation: Clutter.Orientation.VERTICAL,
            reactive: false,
        });
        this._date = new St.Label({style_class: 'famiglia-login-clock-date', x_align: Clutter.ActorAlign.CENTER});
        this._time = new St.Label({style_class: 'famiglia-login-clock-time', x_align: Clutter.ActorAlign.CENTER});
        this._box.add_child(this._date);
        this._box.add_child(this._time);
        // sopra la finestra di login, come la barra
        Main.layoutManager.addTopChrome(this._box);

        // l'orologio piccolo della barra non serve più
        this._dateMenu = Main.panel.statusArea.dateMenu ?? null;
        this._dateMenu?.container.hide();

        this._wallClock = new GnomeDesktop.WallClock({time_only: true});
        this._wallClock.connectObject('notify::clock', () => this._update(), this);
        this._iface.connectObject('changed::clock-format', () => this._update(), this);
        Main.layoutManager.connectObject('monitors-changed', () => this._place(), this);
        Main.panel.connectObject('notify::height', () => this._place(), this);

        this._update();
        this._place();
        this._hideNotListed();
    }

    // "Non elencato?": rinascosto ogni volta che GNOME mostra la lista utenti
    _hideNotListed() {
        this._injections = new InjectionManager();
        this._injections.overrideMethod(LoginDialog.prototype, '_showUserList', original => {
            return function (...args) {
                original.apply(this, args);
                this._notListedButton?.hide();
            };
        });
        // la finestra di login può essere già aperta quando l'estensione parte
        Main.screenShield?._dialog?._notListedButton?.hide();
    }

    disable() {
        this._injections?.clear();
        this._injections = null;
        // GNOME lo rimette alla prossima volta che mostra la lista utenti
        const dialog = Main.screenShield?._dialog;
        if (dialog?._userSelectionBox?.visible)
            dialog._notListedButton?.show();
        this._wallClock?.disconnectObject(this);
        this._iface?.disconnectObject(this);
        Main.layoutManager.disconnectObject(this);
        Main.panel.disconnectObject(this);
        this._dateMenu?.container.show();
        if (this._box) {
            Main.layoutManager.removeChrome(this._box);
            this._box.destroy();
        }
        this._box = this._date = this._time = null;
        this._wallClock = this._iface = this._dateMenu = null;
    }

    // tutta la larghezza del monitor principale, sotto la barra
    _place() {
        const monitor = Main.layoutManager.primaryMonitor;
        if (!monitor || !this._box)
            return;
        this._box.set_position(monitor.x, monitor.y + Main.panel.height);
        this._box.width = monitor.width;
    }

    _update() {
        const now = GLib.DateTime.new_now_local();
        const h24 = this._iface.get_string('clock-format') !== '12h';
        // "giovedì 3 dicembre" / "11:26"
        this._date.text = now.format('%A %-d %B') ?? '';
        this._time.text = now.format(h24 ? '%H:%M' : '%-l:%M') ?? '';
    }
}
