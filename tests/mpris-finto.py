#!/usr/bin/env python3
# tests/mpris-finto.py [COPERTINA.png] : lettore musicale finto (MPRIS) per le prove
# della notch nella gnome-shell headless (tests/headless.sh, comando "host").
# Si registra come org.mpris.MediaPlayer2.famigliaprova sul bus di sessione
# indicato da DBUS_SESSION_BUS_ADDRESS e dice di suonare una canzone di prova.
# PlayPause, Next e Previous funzionano (cambiano stato o brano) e si scrivono su
# stdout, così la prova vede se i pulsanti della notch arrivano al lettore.
import sys

from gi.repository import Gio, GLib

XML = '''
<node>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/><method name="Quit"/>
    <property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="PlayPause"/><method name="Play"/><method name="Pause"/><method name="Stop"/>
    <method name="Next"/><method name="Previous"/>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>'''

TRACKS = [('Canzone di prova', 'Orchestra Famiglia'), ('Seconda canzone', 'Coro di prova')]
state = {'status': 'Playing', 'track': 0}
cover = sys.argv[1] if len(sys.argv) > 1 else ''


def metadata():
    title, artist = TRACKS[state['track']]
    md = {
        'mpris:trackid': GLib.Variant('o', f"/famiglia/track/{state['track']}"),
        'xesam:title': GLib.Variant('s', title),
        'xesam:artist': GLib.Variant('as', [artist]),
        'mpris:length': GLib.Variant('x', 180_000_000),
    }
    if cover:
        md['mpris:artUrl'] = GLib.Variant('s', GLib.filename_to_uri(cover))
    return md


def props(iface):
    if iface == 'org.mpris.MediaPlayer2':
        return {
            'Identity': GLib.Variant('s', 'Lettore di prova'), 'DesktopEntry': GLib.Variant('s', ''),
            'CanQuit': GLib.Variant('b', False), 'CanRaise': GLib.Variant('b', False),
            'HasTrackList': GLib.Variant('b', False),
            'SupportedUriSchemes': GLib.Variant('as', []), 'SupportedMimeTypes': GLib.Variant('as', []),
        }
    return {
        'PlaybackStatus': GLib.Variant('s', state['status']),
        'Metadata': GLib.Variant('a{sv}', metadata()),
        'CanGoNext': GLib.Variant('b', True), 'CanGoPrevious': GLib.Variant('b', True),
        'CanPlay': GLib.Variant('b', True), 'CanPause': GLib.Variant('b', True),
        'CanControl': GLib.Variant('b', True),
    }


def changed(conn):
    conn.emit_signal(None, '/org/mpris/MediaPlayer2', 'org.freedesktop.DBus.Properties',
                     'PropertiesChanged',
                     GLib.Variant('(sa{sv}as)', ('org.mpris.MediaPlayer2.Player',
                                                 props('org.mpris.MediaPlayer2.Player'), [])))


def on_call(conn, sender, path, iface, method, params, inv):
    print(f'chiamata {method}', flush=True)
    if method == 'PlayPause':
        state['status'] = 'Paused' if state['status'] == 'Playing' else 'Playing'
    elif method == 'Next':
        state['track'] = (state['track'] + 1) % len(TRACKS)
    elif method == 'Previous':
        state['track'] = (state['track'] - 1) % len(TRACKS)
    inv.return_value(None)
    changed(conn)


def on_get(conn, sender, path, iface, name):
    return props(iface)[name]


def on_bus(conn, name):
    node = Gio.DBusNodeInfo.new_for_xml(XML)
    for info in node.interfaces:
        conn.register_object('/org/mpris/MediaPlayer2', info, on_call, on_get, None)


Gio.bus_own_name(Gio.BusType.SESSION, 'org.mpris.MediaPlayer2.famigliaprova',
                 Gio.BusNameOwnerFlags.NONE, on_bus, None, None)
print('lettore finto pronto', flush=True)
GLib.MainLoop().run()
