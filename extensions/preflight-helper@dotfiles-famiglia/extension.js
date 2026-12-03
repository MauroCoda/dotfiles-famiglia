// Usata solo dalla shell headless di prova (scripts/preflight-shell.sh e
// tests/headless.sh), mai nella sessione vera:
//  - abilita unsafe-mode per permettere org.gnome.Shell.Eval dallo script;
//  - blocca ogni avvio di app e di processi che porterebbero fuori dalla
//    prova: la shell di prova clicca il dock e gli indicatori, e un'app vera
//    partita da qui girerebbe con le cartelle dati temporanee della prova.
//    Bloccati: Shell.App (activate, launch, nuove finestre, azioni),
//    GioUnix.DesktopAppInfo / Gio.AppInfo (launch, URI), e i processi (Gio.Subprocess,
//    GLib.spawn_*) il cui comando nomina un browser, OnlyOffice o un terminale.
//    Ogni tentativo finisce nel log della shell come "preflight: bloccato …"
//    (lo script lo conta e lo riporta).
import Gio from 'gi://Gio';
import GioUnix from 'gi://GioUnix';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

// comandi che non devono mai partire nella shell di prova
const DENY = /chrome|firefox|onlyoffice|ptyxis|gnome-terminal|kgx|xdg-open|gio\s+launch/i;

const blocked = what => console.log(`preflight: bloccato ${what}`);

export default class PreflightHelper extends Extension {
    enable() {
        global.context.unsafe_mode = true;
        this._saved = [];
        const patch = (obj, name, fn) => {
            if (typeof obj?.[name] !== 'function')
                return;
            this._saved.push([obj, name, obj[name], Object.hasOwn(obj, name)]);
            obj[name] = fn(obj[name]);
        };

        // app: nessuna parte, qualunque sia la strada (dock, griglia, scorciatoie, estensioni)
        for (const name of ['activate', 'activate_full', 'open_new_window', 'launch', 'launch_action']) {
            patch(Shell.App.prototype, name, () => function () {
                blocked(`app ${this.get_id?.() ?? '?'} (${name})`);
                return name === 'launch' ? true : undefined;
            });
        }
        for (const name of ['launch', 'launch_uris', 'launch_uris_async', 'launch_uris_as_manager', 'launch_uris_as_manager_with_fds', 'launch_action']) {
            patch(GioUnix.DesktopAppInfo.prototype, name, () => function () {
                blocked(`desktop ${this.get_id?.() ?? '?'} (${name})`);
                return true;
            });
        }
        for (const name of ['launch_default_for_uri', 'launch_default_for_uri_async'])
            patch(Gio.AppInfo, name, () => uri => {
                blocked(`apertura di ${uri}`);
                return true;
            });

        // processi: liberi (le estensioni ne hanno bisogno), tranne quelli in DENY;
        // PREFLIGHT_ALLOW: regex di comandi da lasciar passare comunque
        const allowSrc = GLib.getenv('PREFLIGHT_ALLOW');
        const allow = allowSrc ? new RegExp(allowSrc) : null;
        const check = argv => {
            const cmd = [].concat(argv ?? []).join(' ');
            if (allow?.test(cmd))
                return;
            if (DENY.test(cmd)) {
                blocked(`processo: ${cmd}`);
                throw new GLib.Error(Gio.IOErrorEnum, Gio.IOErrorEnum.PERMISSION_DENIED, 'bloccato dalla prova in headless');
            }
        };
        patch(Gio.Subprocess, 'new', orig => (argv, flags) => {
            check(argv);
            return orig.call(Gio.Subprocess, argv, flags);
        });
        patch(Gio.SubprocessLauncher.prototype, 'spawnv', orig => function (argv) {
            check(argv);
            return orig.call(this, argv);
        });
        patch(Gio.Subprocess.prototype, 'init', orig => function (...args) {
            check(this.argv);
            return orig.call(this, ...args);
        });
        for (const name of ['spawn_async', 'spawn_async_with_pipes', 'spawn_async_with_fds', 'spawn_async_with_pipes_and_fds', 'spawn_sync'])
            patch(GLib, name, orig => (...args) => {
                check(args[1]);
                return orig(...args);
            });
        for (const name of ['spawn_command_line_async', 'spawn_command_line_sync'])
            patch(GLib, name, orig => cmd => {
                check([cmd]);
                return orig(cmd);
            });
    }

    disable() {
        global.context.unsafe_mode = false;
        for (const [obj, name, orig, own] of (this._saved ?? []).reverse()) {
            if (own)
                obj[name] = orig;
            else
                delete obj[name];
        }
        this._saved = [];
    }
}
