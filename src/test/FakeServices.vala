/* SPDX-License-Identifier: GPL-3.0-or-later */
// The services the launcher talks to, each only writing down what it was asked. They answer from a thread of their
// own, because the launcher calls some of them synchronously.

namespace Fakes {
    [DBus (name = "org.freedesktop.login1.Manager")]
    public class Logind : Object {
        public bool broken = false;
        public string reboot_answer = "no";

        private void act (string what) throws Error {
            if (broken) {
                throw new IOError.FAILED ("logind is broken");
            }
            Fixtures.record ("logind " + what);
        }

        public void reboot (bool interactive) throws Error { act ("reboot"); }
        public void suspend (bool interactive) throws Error { act ("suspend"); }
        public void hibernate (bool interactive) throws Error { act ("hibernate"); }
        public void power_off (bool interactive) throws Error { act ("power off"); }
        public string can_suspend () throws Error { return "yes"; }
        public string can_power_off () throws Error { return "yes"; }
        // Fails, so that UPower gets asked instead
        public string can_hibernate () throws Error { throw new IOError.FAILED ("unknown"); }
        public string can_reboot () throws Error {
            if (reboot_answer == "fail") {
                throw new IOError.FAILED ("unknown");
            }
            return reboot_answer;
        }
    }

    [DBus (name = "org.freedesktop.login1.User")]
    public class LogindUser : Object {
        public void terminate () throws Error { Fixtures.record ("log out"); }
    }

    [DBus (name = "org.freedesktop.UPower")]
    public class UPower : Object {
        public bool on_battery { get; set; default = false; }
        public bool suspend_allowed () throws Error { return true; }
        public bool hibernate_allowed () throws Error { return true; }
        public void about_to_sleep () throws Error { Fixtures.record ("upower about to sleep"); }
        public void suspend () throws Error { Fixtures.record ("upower suspend"); }
        public void hibernate () throws Error { Fixtures.record ("upower hibernate"); }
    }

    [DBus (name = "org.freedesktop.ConsoleKit.Manager")]
    public class ConsoleKit : Object {
        public bool can_restart () throws Error { return true; }
        public bool can_stop () throws Error { return true; }
        public void restart () throws Error { Fixtures.record ("consolekit restart"); }
        public void stop () throws Error { Fixtures.record ("consolekit stop"); }
    }

    [DBus (name = "net.hadess.SwitcherooControl")]
    public class Switcheroo : Object {
        public bool has_dual_gpu { get { return true; } }

        [DBus (name = "GPUs")]
        public HashTable<string, Variant>[] gpus {
            owned get {
                return { gpu ("Intel UHD", true, "integrated"), gpu ("NVIDIA GeForce", false, "discrete") };
            }
        }

        private static HashTable<string, Variant> gpu (string name, bool is_default, string kind) {
            var table = new HashTable<string, Variant> (str_hash, str_equal);
            table["Name"] = new Variant.string (name);
            table["Default"] = new Variant.boolean (is_default);
            table["Environment"] = new Variant.strv ({ "FAKE_GPU", kind });
            return table;
        }
    }

    [DBus (name = "org.freedesktop.ScreenSaver")]
    public class ScreenSaver : Object {
        public void lock () throws Error { Fixtures.record ("lock"); }
        public bool get_active () throws Error { return false; }
    }

    [DBus (name = "com.oculusdesktop.gala.DesktopIntegration")]
    public class Gala : Object {
        public Synapse.GalaWindow[] get_windows () throws Error {
            return {
                window (11, "Quarterly report", "writer", 0),
                window (12, "Holiday photo", "paint.desktop", 2),
                window (13, "", "chess", 0)
            };
        }

        public int get_active_workspace () throws Error { return 0; }
        public void focus_window (uint64 uid) throws Error { Fixtures.record ("focus %llu".printf (uid)); }

        private static Synapse.GalaWindow window (uint64 uid, string title, string app_id, int workspace) {
            var properties = new HashTable<string, Variant> (str_hash, str_equal);
            properties["title"] = new Variant.string (title);
            properties["app-id"] = new Variant.string (app_id);
            properties["workspace-index"] = new Variant.int32 (workspace);
            return Synapse.GalaWindow () { uid = uid, properties = properties };
        }
    }

    [DBus (name = "com.oculusdesktop.dock.items")]
    public class Dock : Object {
        private string[] launchers = {};

        public void add_launcher (string app_id) throws Error {
            launchers += app_id;
            Fixtures.record ("dock add " + app_id);
        }

        public void remove_launcher (string app_id) throws Error {
            string[] left = {};
            foreach (var id in launchers) {
                if (id != app_id) {
                    left += id;
                }
            }
            launchers = left;
            Fixtures.record ("dock remove " + app_id);
        }

        public string[] list_launchers () throws Error { return launchers; }
    }

    [DBus (name = "com.oculusdesktop.software")]
    public class Software : Object {
        public void install (string component_id) throws Error {}
        public void update (string component_id) throws Error {}
        public void uninstall (string component_id) throws Error { Fixtures.record ("uninstall " + component_id); }
        public string get_component_from_desktop_id (string desktop_id) throws Error {
            Fixtures.record ("component " + desktop_id);
            return "org.test." + desktop_id.replace (".desktop", "");
        }
        public string[] search_components (string query) throws Error { return {}; }
    }

    public Logind logind;
    public UPower upower;
    public DBusConnection system;
    public DBusConnection session;
    Tsparql.EndpointDBus endpoint;

    void own (DBusConnection connection, string name) throws Error {
        connection.call_sync (
            "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
            new Variant ("(su)", name, 0u), null, DBusCallFlags.NONE, -1
        );
    }

    // The file index is a real one, in memory, holding two files
    void serve_index (DBusConnection connection) throws Error {
        var index = Tsparql.SparqlConnection.new (
            Tsparql.SparqlConnectionFlags.NONE, null, Tsparql.sparql_get_ontology_nepomuk (), null
        );
        var files = new StringBuilder ("INSERT DATA {");
        foreach (var name in new string[] { "budget.txt", ".budget.swp" }) {
            var uri = "file://" + Fixtures.root + "/home/" + name;
            files.append ("<%s> a nfo:FileDataObject ; nie:url '%s' ; nfo:fileName '%s' .".printf (uri, uri, name));
        }
        files.append ("}");
        index.update (files.str, null);
        endpoint = new Tsparql.EndpointDBus (index, connection, null, null);
        own (connection, "org.freedesktop.Tracker3.Miner.Files");
    }

    /** Puts every fake on its bus and returns once they answer. */
    public void start () {
        var ready = new AsyncQueue<string> ();
        new Thread<void> ("fake-services", () => {
            var context = new MainContext ();
            context.push_thread_default ();
            try {
                system = Fixtures.connect_to (Fixtures.system_address);
                session = Fixtures.connect_to (Fixtures.session_address);

                logind = new Logind ();
                system.register_object ("/org/freedesktop/login1", logind);
                system.register_object ("/org/freedesktop/login1/user/self", new LogindUser ());
                own (system, "org.freedesktop.login1");
                upower = new UPower ();
                system.register_object ("/org/freedesktop/UPower", upower);
                own (system, "org.freedesktop.UPower");
                system.register_object ("/org/freedesktop/ConsoleKit/Manager", new ConsoleKit ());
                own (system, "org.freedesktop.ConsoleKit");
                system.register_object ("/net/hadess/SwitcherooControl", new Switcheroo ());
                own (system, "net.hadess.SwitcherooControl");

                session.register_object ("/org/freedesktop/ScreenSaver", new ScreenSaver ());
                own (session, "org.freedesktop.ScreenSaver");
                session.register_object ("/com/oculusdesktop/gala/DesktopIntegration", new Gala ());
                own (session, "com.oculusdesktop.gala.DesktopIntegration");
                session.register_object ("/com/oculusdesktop/dock", new Dock ());
                own (session, "com.oculusdesktop.dock");
                session.register_object ("/com/oculusdesktop/software", new Software ());
                own (session, "com.oculusdesktop.software");
                serve_index (session);
            } catch (Error e) {
                error (e.message);
            }
            ready.push ("ready");
            new MainLoop (context).run ();
        });
        ready.pop ();
    }

    public void set_on_battery (bool on_battery) {
        upower.on_battery = on_battery;
        var changed = new VariantBuilder (new VariantType ("a{sv}"));
        changed.add ("{sv}", "OnBattery", new Variant.boolean (on_battery));
        try {
            system.emit_signal (
                null, "/org/freedesktop/UPower", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                new Variant ("(sa{sv}as)", "org.freedesktop.UPower", changed, null)
            );
        } catch (Error e) {
            error (e.message);
        }
    }
}
