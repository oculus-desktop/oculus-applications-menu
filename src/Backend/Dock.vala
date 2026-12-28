/*
 * SPDX-License-Identifier: LGPL-3.0-or-later
 * SPDX-FileCopyrightText: 2023 elementary, Inc. (https://elementary.io)
 */

[DBus (name = "com.oculusdesktop.dock.items", timeout = 120000)]
public interface DockDBus : Object {
    public abstract async void add_launcher (string app_id) throws DBusError, IOError;
    public abstract async void remove_launcher (string app_id) throws DBusError, IOError;
    public abstract async string[] list_launchers () throws DBusError, IOError;
}

public class Slingshot.Backend.Dock : Object {
    public DockDBus? dbus { get; private set; default = null; }

    /** Which apps the dock keeps is not what was last heard. */
    public signal void pinned_changed ();

    private Gee.Set<string> pinned = new Gee.HashSet<string> ();
    // Counts the changes made here, so that an answer from before one is not believed
    private uint changes = 0;

    private const string DBUS_NAME = "com.oculusdesktop.dock";
    private const string DBUS_PATH = "/com/oculusdesktop/dock";
    private const uint RECONNECT_TIMEOUT = 5000U;

    private static Once<Dock> instance;
    public static unowned Dock get_default () {
        return instance.once (() => {
            return new Dock ();
        });
    }

    private Dock () { }

    construct {
        Bus.watch_name (
            BusType.SESSION, DBUS_NAME, BusNameWatcherFlags.AUTO_START,
            () => try_connect (), name_vanished_callback
        );
    }

    private void try_connect () {
        Bus.get_proxy.begin<DockDBus> (BusType.SESSION, DBUS_NAME, DBUS_PATH, 0, null, (obj, res) => {
            try {
                dbus = Bus.get_proxy.end (res);
                refresh.begin ();
            } catch (Error e) {
                warning (e.message);
                Timeout.add (RECONNECT_TIMEOUT, () => {
                    try_connect ();
                    return false;
                });
            }
        });
    }

    private void name_vanished_callback (DBusConnection connection, string name) {
        dbus = null;
    }

    public bool is_pinned (string app_id) {
        return app_id in pinned;
    }

    public async void refresh () {
        if (dbus == null) {
            return;
        }

        var asked_at = changes;
        try {
            var launchers = yield dbus.list_launchers ();
            if (asked_at != changes) {
                return;
            }

            var latest = new Gee.HashSet<string> ();
            latest.add_all_array (launchers);
            if (latest.size != pinned.size || !latest.contains_all (pinned)) {
                pinned = latest;
                pinned_changed ();
            }
        } catch (Error e) {
            critical (e.message);
        }
    }

    public async void set_pinned (string app_id, bool keep) {
        if (dbus == null) {
            return;
        }

        changes++;
        if (keep) {
            pinned.add (app_id);
        } else {
            pinned.remove (app_id);
        }

        try {
            if (keep) {
                yield dbus.add_launcher (app_id);
            } else {
                yield dbus.remove_launcher (app_id);
            }
        } catch (Error e) {
            critical (e.message);
            yield refresh ();
        }
    }
}
