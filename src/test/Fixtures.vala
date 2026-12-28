/* SPDX-License-Identifier: GPL-3.0-or-later */
// A world of the launcher's own: private session and "system" buses with fake services on them, a home folder,
// installed apps and programs that only write down that they were run.

namespace Fixtures {
    public string root;
    public string log_path;
    public string session_address;
    public string system_address;
    TestDBus session_bus;
    TestDBus system_bus;

    // What the fake services were asked to do, in order
    Mutex calls_mutex;
    Gee.ArrayList<string> calls_list;

    public void record (string call) {
        calls_mutex.lock ();
        calls_list.add (call);
        calls_mutex.unlock ();
    }

    public bool called (string call) {
        calls_mutex.lock ();
        var found = call in calls_list;
        calls_mutex.unlock ();
        return found;
    }

    public int count (string call) {
        calls_mutex.lock ();
        var found = 0;
        foreach (var made in calls_list) {
            if (made == call) {
                found++;
            }
        }
        calls_mutex.unlock ();
        return found;
    }

    public void forget_calls () {
        calls_mutex.lock ();
        calls_list.clear ();
        calls_mutex.unlock ();
        FileUtils.remove (log_path);
    }

    /** Whether one of the fake programs wrote that line. */
    public bool ran (string line) {
        try {
            string contents;
            FileUtils.get_contents (log_path, out contents);
            return line in contents.split ("\n");
        } catch (FileError e) {
            return false;
        }
    }

    public void put (string path, string contents, int mode = 0600) {
        try {
            DirUtils.create_with_parents (Path.get_dirname (path), 0700);
            FileUtils.set_contents (path, contents);
            FileUtils.chmod (path, mode);
        } catch (Error e) {
            error (e.message);
        }
    }

    public void program (string name, string script) {
        put (root + "/bin/" + name, "#!/bin/sh\n" + script + "\n", 0700);
    }

    public void app (string id, string name, string categories, string extra = "") {
        put (root + "/data/applications/" + id,
             "[Desktop Entry]\nType=Application\nName=%s\nExec=record %s\nIcon=application-default-icon\nCategories=%s\n%s"
             .printf (name, id, categories, extra));
    }

    public void spin_until (owned SourceFunc done) {
        var deadline = get_monotonic_time () + 30 * TimeSpan.SECOND;
        while (!done ()) {
            assert_true (get_monotonic_time () < deadline);
            MainContext.default ().iteration (false);
            Thread.usleep (1000);
        }
    }

    public void spin_for (uint milliseconds) {
        var deadline = get_monotonic_time () + milliseconds * TimeSpan.MILLISECOND;
        spin_until (() => get_monotonic_time () >= deadline);
    }

    public Gtk.Widget[] find (Gtk.Widget from, Type type) {
        Gtk.Widget[] found = {};
        if (from.get_type ().is_a (type)) {
            found += from;
        }
        for (var child = from.get_first_child (); child != null; child = child.get_next_sibling ()) {
            foreach (var widget in find (child, type)) {
                found += widget;
            }
        }
        return found;
    }

    public bool shows (Gtk.Widget from, string text) {
        foreach (var label in find (from, typeof (Gtk.Label))) {
            if (((Gtk.Label) label).get_text () == text) {
                return true;
            }
        }
        return false;
    }

    public T[] controllers<T> (Gtk.Widget widget) {
        T[] found = {};
        var list = widget.observe_controllers ();
        for (uint i = 0; i < list.get_n_items (); i++) {
            var item = list.get_item (i);
            if (item.get_type ().is_a (typeof (T))) {
                found += (T) item;
            }
        }
        return found;
    }

    /** Presses a key on the widget's own key handlers; true if one of them took it. */
    public bool press (Gtk.Widget widget, uint keyval, Gdk.ModifierType state = 0) {
        var taken = false;
        foreach (var keys in controllers<Gtk.EventControllerKey> (widget)) {
            taken = keys.key_pressed (keyval, 0, state) || taken;
        }
        return taken;
    }

    public void release (Gtk.Widget widget, uint keyval, Gdk.ModifierType state = 0) {
        foreach (var keys in controllers<Gtk.EventControllerKey> (widget)) {
            keys.key_released (keyval, 0, state);
        }
    }

    TestDBus start_bus () {
        var bus = new TestDBus (TestDBusFlags.NONE);
        bus.add_service_dir (root + "/data/dbus-1/services");
        bus.up ();
        return bus;
    }

    const string SCHEMAS = """<schemalist>
  <schema id="io.elementary.settings-daemon.graphics" path="/io/elementary/settings-daemon/graphics/">
    <key name="app-gpu" type="a{s(ss)}"><default>{}</default></key>
  </schema>
  <schema id="io.elementary.desktop.wm.keybindings" path="/io/elementary/desktop/wm/keybindings/">
    <key name="panel-main-menu" type="as"><default>[]</default></key>
  </schema>
  <schema id="io.elementary.desktop.wm.behavior" path="/io/elementary/desktop/wm/behavior/">
    <key name="overlay-action" type="s"><default>''</default></key>
  </schema>
</schemalist>""";

    void compile_schemas () {
        try {
            var dir = root + "/schemas";
            string own;
            FileUtils.get_contents (Environment.get_variable ("LAUNCHER_SCHEMA"), out own);
            put (dir + "/launcher.gschema.xml", own);
            put (dir + "/test.gschema.xml", SCHEMAS);
            var compiler = new Subprocess (SubprocessFlags.NONE, "glib-compile-schemas", dir);
            compiler.wait_check ();
            Environment.set_variable ("GSETTINGS_SCHEMA_DIR", dir, true);
        } catch (Error e) {
            error (e.message);
        }
    }

    /** Must run before anything asks GLib for a folder, a setting, a bus or an app. */
    public void set_up () {
        calls_list = new Gee.ArrayList<string> ();
        try {
            root = DirUtils.make_tmp ("launcher-services-XXXXXX");
        } catch (Error e) {
            error (e.message);
        }
        log_path = root + "/ran.log";

        Environment.set_variable ("HOME", root + "/home", true);
        Environment.set_variable ("XDG_DATA_HOME", root + "/data", true);
        Environment.set_variable ("XDG_DATA_DIRS", root + "/system", true);
        Environment.set_variable ("XDG_CONFIG_HOME", root + "/config", true);
        Environment.set_variable ("XDG_CACHE_HOME", root + "/cache", true);
        Environment.set_variable ("PATH", root + "/bin:" + Environment.get_variable ("PATH"), true);
        DirUtils.create_with_parents (root + "/home", 0700);
        // Where the image loaders say what they read, without the system's apps coming along
        DirUtils.create_with_parents (root + "/system", 0700);
        if (FileUtils.symlink ("/usr/share/glycin-loaders", root + "/system/glycin-loaders") != 0) {
            warning ("No image loaders linked");
        }
        // Loaders are picked by the kind of file, which the system's type database tells
        if (FileUtils.symlink ("/usr/share/mime", root + "/system/mime") != 0) {
            warning ("No file types linked");
        }

        program ("record", "echo \"$1${FAKE_GPU:+ on $FAKE_GPU}\" >> " + log_path);
        program ("greet", "echo \"greet $*\" >> " + log_path);
        // Only there to be found on PATH: the launcher offers Dock and Software actions when they are installed
        program ("com.oculusdesktop.dock", "exit 0");
        program ("com.oculusdesktop.software", "exit 0");

        app ("paint.desktop", "Paint", "Graphics;",
             "Comment=Make pictures\nKeywords=canvas;\nActions=new;\n[Desktop Action new]\nName=New Drawing\nExec=record new-drawing\n");
        app ("sketch.desktop", "Sketch", "Graphics;");
        app ("chess.desktop", "Chess", "Game;", "GenericName=Board game\n");
        app ("writer.desktop", "Writer", "Office;");
        for (int i = 0; i < 16; i++) {
            app ("tool%02d.desktop".printf (i), "Tool %02d".printf (i), "Utility;");
        }

        handler ("browser", "Fake Browser", "x-scheme-handler/http;");
        handler ("store", "Fake Store", "x-scheme-handler/appstream;");
        handler ("com.oculusdesktop.files", "Fake Files", "inode/directory;");
        handler ("settings", "Fake Settings", "x-scheme-handler/settings;");
        put (root + "/config/mimeapps.list",
             "[Default Applications]\nx-scheme-handler/http=browser.desktop\n" +
             "x-scheme-handler/appstream=store.desktop\ninode/directory=com.oculusdesktop.files.desktop\n" +
             "x-scheme-handler/settings=settings.desktop\n");

        // Services the buses say they could start, which is how the launcher learns the computer has them
        put (root + "/data/dbus-1/services/org.freedesktop.login1.service",
             "[D-BUS Service]\nName=org.freedesktop.login1\nExec=/bin/false\n");

        compile_schemas ();
        // Starting a bus hides the display, which GTK still needs
        var display = Environment.get_variable ("DISPLAY");
        var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
        var runtime_dir = Environment.get_variable ("XDG_RUNTIME_DIR");
        system_bus = start_bus ();
        system_address = system_bus.get_bus_address ();
        session_bus = start_bus ();
        session_address = session_bus.get_bus_address ();
        if (display != null) {
            Environment.set_variable ("DISPLAY", display, true);
        }
        if (wayland != null) {
            Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
        }
        if (runtime_dir != null) {
            Environment.set_variable ("XDG_RUNTIME_DIR", runtime_dir, true);
        }
        Environment.set_variable ("DBUS_SESSION_BUS_ADDRESS", session_address, true);
        Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", system_address, true);
    }

    void handler (string id, string name, string types) {
        put (root + "/data/applications/" + id + ".desktop",
             "[Desktop Entry]\nType=Application\nName=%s\nExec=record %s:%%u\nIcon=application-default-icon\nNoDisplay=true\nMimeType=%s\n"
             .printf (name, id, types));
    }

    public void tear_down () {
        // Not down (): the launcher keeps connections to both for as long as the program runs
        session_bus.stop ();
        system_bus.stop ();
    }

    bool case_is_up = false;

    /** Each case starts with nothing recorded, the settings as they come and the services willing. */
    public void case_up (void* fixture) {
        forget_calls ();
        Fakes.logind.broken = false;
        Fakes.logind.reboot_answer = "no";
        reset_settings ();
        case_is_up = true;
    }

    /** And leaves no window or setting of its own behind. */
    public void case_down (void* fixture) {
        // GLib also calls this for a case that a filtered run leaves out, which was never set up
        if (!case_is_up) {
            return;
        }
        case_is_up = false;
        var toplevels = Gtk.Window.get_toplevels ();
        Gtk.Window[] open = {};
        for (uint i = 0; i < toplevels.get_n_items (); i++) {
            open += (Gtk.Window) toplevels.get_item (i);
        }
        foreach (unowned var window in open) {
            window.destroy ();
        }
        reset_settings ();
    }

    void reset_settings () {
        foreach (unowned var id in new string[] {
            "io.elementary.desktop.wingpanel.applications-menu", "io.elementary.settings-daemon.graphics",
            "io.elementary.desktop.wm.keybindings", "io.elementary.desktop.wm.behavior"
        }) {
            var settings = new Settings (id);
            foreach (unowned var key in settings.settings_schema.list_keys ()) {
                settings.reset (key);
            }
        }
    }

    public DBusConnection connect_to (string address) {
        try {
            return new DBusConnection.for_address_sync (
                address,
                DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
            );
        } catch (Error e) {
            error (e.message);
        }
    }
}
