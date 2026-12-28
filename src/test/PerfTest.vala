/* SPDX-License-Identifier: GPL-3.0-or-later */
// Nothing the panel does may hold up its main loop, be done twice, or be kept once dropped.

namespace PerfTest {
    const string SCHEMA = "io.elementary.desktop.wingpanel.applications-menu";
    const uint DELAY_MS = 300;

    /* Holds back the replies to whatever is asked of an object, as a busy service would. It sleeps on GDBus's own
     * thread, so only a caller that waits for the reply on the main loop notices. */
    class Delay {
        private DBusConnection connection;
        private uint filter;

        public Delay (BusType type, string path, uint milliseconds = DELAY_MS) {
            try {
                connection = Bus.get_sync (type);
            } catch (IOError e) {
                error (e.message);
            }
            var serials = new GenericSet<uint> (direct_hash, direct_equal);
            filter = connection.add_filter ((conn, message, incoming) => {
                if (!incoming && message.get_path () != null && message.get_path ().has_prefix (path)) {
                    serials.add (message.get_serial ());
                } else if (incoming && serials.contains (message.get_reply_serial ())) {
                    Thread.usleep (milliseconds * 1000);
                }
                return (owned) message;
            });
        }

        ~Delay () {
            connection.remove_filter (filter);
        }
    }

    /* Longer than the delay, so a reply still to come is handled while the gaps are watched */
    int64 gap (Test.Stall stall) {
        return stall.finish (DELAY_MS * 3);
    }

    void assert_no_stall (Test.Stall stall) {
        assert_cmpint ((int) gap (stall), CompareOperator.LT, (int) Test.Stall.LIMIT_MS);
    }

    Slingshot.Backend.AppSystem loaded_system () {
        var system = new Slingshot.Backend.AppSystem ();
        Fixtures.spin_until (() => system.loaded);
        return system;
    }

    Slingshot.Backend.App paint () {
        return new Slingshot.Backend.App (new DesktopAppInfo ("paint.desktop"));
    }

    Gtk.Widget[] tiles (Gtk.Widget from) {
        return Fixtures.find (from, typeof (Slingshot.Widgets.AppButton));
    }

    // Services

    void test_dbus_service () {
        var delay = new Delay (BusType.SESSION, "/org/freedesktop/DBus");
        var stall = new Test.Stall ();
        var service = new Synapse.DBusService ();
        assert_no_stall (stall);
        Fixtures.spin_until (() => service.name_has_owner ("org.freedesktop.ScreenSaver"));
        delay = null;
    }

    void test_switcheroo () {
        var delay = new Delay (BusType.SYSTEM, "/net/hadess/SwitcherooControl");
        var stall = new Test.Stall ();
        var switcheroo = new Slingshot.Backend.SwitcherooControl ();
        var dual = switcheroo.has_dual_gpu;
        assert_no_stall (stall);
        Fixtures.spin_until (() => switcheroo.get_gpu_name (false) == "NVIDIA");
        delay = null;
    }

    void test_upower () {
        var delay = new Delay (BusType.SYSTEM, "/org/freedesktop/UPower");
        Fakes.set_on_battery (true);
        var stall = new Test.Stall ();
        var preference = new Slingshot.Backend.GpuPreference ();
        assert_no_stall (stall);
        Fixtures.spin_until (() => preference.on_battery);
        Fakes.set_on_battery (false);
        delay = null;
    }

    // An activity log that takes its time to start
    void test_activity_log () {
        var file = Fixtures.root + "/data/dbus-1/services/com.oculusdesktop.Activity1.service";
        Fixtures.program ("slow-activity", "sleep 1; exit 1");
        Fixtures.put (file, "[D-BUS Service]\nName=com.oculusdesktop.Activity1\nExec=%s/bin/slow-activity\n"
                      .printf (Fixtures.root));
        try {
            var bus = Bus.get_sync (BusType.SESSION);
            bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ReloadConfig",
                           null, null, DBusCallFlags.NONE, -1);
        } catch (Error e) {
            error (e.message);
        }
        var stall = new Test.Stall ();
        var relevancy = new Slingshot.Backend.RelevancyService ();
        assert_cmpint ((int) stall.finish (1500), CompareOperator.LT, (int) Test.Stall.LIMIT_MS);
        assert_cmpfloat (relevancy.get_app_popularity ("paint.desktop"), CompareOperator.EQ, 0);
        FileUtils.remove (file);
    }

    void run (Synapse.SystemManagementPlugin plugin, string query, string expected) {
        Synapse.Match? match = null;
        Fixtures.spin_until (() => (match = SystemTest.action (plugin, query)) != null);
        Fixtures.forget_calls ();
        var stall = new Test.Stall ();
        match.execute (null);
        assert_no_stall (stall);
        Fixtures.spin_until (() => Fixtures.called (expected));
    }

    void test_system_actions () {
        var login = new Delay (BusType.SYSTEM, "/org/freedesktop/login1");
        var saver = new Delay (BusType.SESSION, "/org/freedesktop/ScreenSaver");
        var stall = new Test.Stall ();
        var plugin = new Synapse.SystemManagementPlugin ();
        assert_no_stall (stall);
        run (plugin, "lock", "lock");
        run (plugin, "logout", "log out");
        run (plugin, "suspend", "logind suspend");
        run (plugin, "hibernate", "logind hibernate");
        run (plugin, "shutdown", "logind power off");
        Fakes.logind.reboot_answer = "yes";
        var second = new Synapse.SystemManagementPlugin ();
        run (second, "reboot", "logind reboot");
        login = null;
        saver = null;
    }

    void test_notification () {
        var delay = new Delay (BusType.SESSION, "/org/freedesktop/Notifications");
        var stall = new Test.Stall ();
        Synapse.SystemManagementPlugin.notify_user.begin ("Title", "Body");
        assert_no_stall (stall);
        delay = null;
    }

    // The launcher's model

    void test_launcher_entries () {
        var system = loaded_system ();
        var sorts = system.sorts;
        for (int i = 0; i < 100; i++) {
            system.remove_launcher_entry (":1.%d".printf (i));
        }
        var properties = new VariantBuilder (new VariantType ("a{sv}"));
        properties.add ("{sv}", "count", new Variant.int64 (7));
        for (int i = 0; i < 100; i++) {
            system.update_launcher_entry (":1.5", new Variant (
                "(sa{sv})", "application://chess.desktop", properties));
            properties = new VariantBuilder (new VariantType ("a{sv}"));
            properties.add ("{sv}", "count", new Variant.int64 (7));
        }
        Slingshot.Backend.App? chess = null;
        Fixtures.spin_for (100);
        foreach (var app in system.apps["Games"]) {
            chess = app;
        }
        assert_cmpint ((int) chess.current_count, CompareOperator.EQ, 7);
        assert_cmpuint (system.sorts - sorts, CompareOperator.LE, 1);
        system.remove_launcher_entry (":1.5");
        assert_cmpint ((int) chess.current_count, CompareOperator.EQ, 0);
    }

    Variant entry (string id, string key, Variant value) {
        var properties = new VariantBuilder (new VariantType ("a{sv}"));
        properties.add ("{sv}", key, value);
        return new Variant ("(sa{sv})", "application://" + id, properties);
    }

    // Badges sent before the apps have been read are shown once they are
    void test_early_launcher_entries () {
        var system = new Slingshot.Backend.AppSystem ();
        assert_false (system.loaded);
        system.update_launcher_entry (":1.7", entry ("chess.desktop", "count", new Variant.int64 (3)));
        system.update_launcher_entry (":1.7", entry ("chess.desktop", "count", new Variant.int64 (5)));
        system.update_launcher_entry (":1.7", entry ("chess.desktop", "count-visible", new Variant.boolean (true)));
        // This one is gone again before there is anything to show it on
        system.update_launcher_entry (":1.8", entry ("paint.desktop", "count", new Variant.int64 (9)));
        system.remove_launcher_entry (":1.8");
        Fixtures.spin_until (() => system.loaded);
        Fixtures.spin_for (100);

        Slingshot.Backend.App? chess = null;
        Slingshot.Backend.App? paint = null;
        foreach (var app in system.get_apps_by_name ()) {
            if (app.desktop_id == "chess.desktop") {
                chess = app;
            } else if (app.desktop_id == "paint.desktop") {
                paint = app;
            }
        }
        assert_cmpint ((int) chess.current_count, CompareOperator.EQ, 5);
        assert_true (chess.count_visible);
        assert_cmpint ((int) paint.current_count, CompareOperator.EQ, 0);
        system.remove_launcher_entry (":1.7");
        assert_cmpint ((int) chess.current_count, CompareOperator.EQ, 0);
    }

    // The graphics choice for the battery counts from the first launch on
    void test_gpu_primed () {
        Fakes.set_on_battery (true);
        // The apps are made well before one of them can be launched
        var app = new Slingshot.Backend.App (new DesktopAppInfo.from_filename (
            Fixtures.root + "/data/applications/chess.desktop"));
        assert_nonnull (app);
        Fixtures.spin_for (500);
        // As a launch does: asked once, and answered there and then
        assert_true (Slingshot.Backend.GpuPreference.get_default ().on_battery);
        Fakes.set_on_battery (false);
        Fixtures.spin_until (() => !Slingshot.Backend.GpuPreference.get_default ().on_battery);
    }

    void test_model_loads_off_the_main_loop () {
        Fixtures.spin_for (100);
        Slingshot.Backend.AppIndex.get_default ().invalidate ();
        var system = new Slingshot.Backend.AppSystem ();
        assert_false (system.loaded);
        Fixtures.spin_until (() => system.loaded);
        assert_false (system.get_apps_by_name ().size == 0);
    }

    void test_one_model () {
        Slingshot.Backend.AppIndex.get_default ().invalidate ();
        var before = Slingshot.Backend.AppIndex.get_default ().load_count;
        var view = new Slingshot.SlingshotView ();
        var home = Slingshot.Backend.AppSystem.get_default ();
        var files = Synapse.DesktopFileService.get_default ();
        Fixtures.spin_until (() => home.loaded && files.get_desktop_files ().size > 0 && tiles (view).length > 0);
        assert_true (view.app_system == home);
        assert_cmpuint (Slingshot.Backend.AppIndex.get_default ().load_count - before, CompareOperator.EQ, 1);
    }

    void test_unchanged_apps () {
        var system = loaded_system ();
        var changes = 0;
        var handler = system.changed.connect (() => changes++);
        var done = false;
        system.reload.begin (() => done = true);
        Fixtures.spin_until (() => done);
        assert_cmpint (changes, CompareOperator.EQ, 0);
        system.disconnect (handler);
    }

    void reload (Slingshot.Backend.AppSystem system) {
        Slingshot.Backend.AppIndex.get_default ().invalidate ();
        var done = false;
        system.reload.begin (() => done = true);
        Fixtures.spin_until (() => done);
    }

    void test_closed_launcher () {
        var view = new Slingshot.SlingshotView ();
        var window = new Gtk.Window () { child = view, default_width = 800, default_height = 600 };
        window.present ();
        Fixtures.spin_until (() => tiles (view).length > 0);
        window.visible = false;
        var first = tiles (view)[0];
        Fixtures.app ("aaa.desktop", "Aaa", "Office;");
        // GLib takes a moment to see a new file
        Fixtures.spin_for (500);
        reload (view.app_system);
        assert_true (tiles (view)[0] == first);
        window.present ();
        Fixtures.spin_until (() => ((Slingshot.Widgets.AppButton) tiles (view)[0]).app.name == "Aaa");
        FileUtils.remove (Fixtures.root + "/data/applications/aaa.desktop");
        Fixtures.spin_for (500);
        reload (view.app_system);
    }

    void test_views_on_demand () {
        var settings = new Settings (SCHEMA);
        settings.set_string ("view-mode", "grid");
        var view = new Slingshot.SlingshotView ();
        var window = new Gtk.Window () { child = view };
        window.present ();
        view.show_slingshot ();
        Fixtures.spin_for (100);
        assert_cmpint (Fixtures.find (view, typeof (Slingshot.Widgets.CategoryView)).length, CompareOperator.EQ, 0);
        assert_cmpint (Fixtures.find (view, typeof (Slingshot.Widgets.SearchView)).length, CompareOperator.EQ, 0);
    }

    // Widgets

    void test_pages_built_in_turn () {
        var grid = new Slingshot.Widgets.Grid ();
        var made = 0;
        grid.populate_tiles (100, (index) => {
            made++;
            return new Gtk.Button ();
        });
        assert_cmpint (made, CompareOperator.EQ, 15);
        assert_cmpint (grid.page_count, CompareOperator.EQ, 7);
        Fixtures.spin_until (() => made == 100);
        var other = 0;
        grid.populate_tiles (100, (index) => {
            other++;
            return new Gtk.Button ();
        }, 3);
        assert_cmpint (other, CompareOperator.EQ, 15);
        grid.set_page (6);
        assert_cmpint (other, CompareOperator.EQ, 25);
        Fixtures.spin_until (() => other == 100);
    }

    void test_page_dots () {
        var carousel = new Adw.Carousel ();
        var switcher = new Slingshot.Widgets.Switcher ();
        carousel.append (new Gtk.Label ("1"));
        carousel.append (new Gtk.Label ("2"));
        switcher.carousel = carousel;
        var first = switcher.get_first_child ();
        carousel.append (new Gtk.Label ("3"));
        assert_true (switcher.get_first_child () == first);
        assert_cmpint (Fixtures.find (switcher, typeof (Slingshot.Widgets.PageChecker)).length, CompareOperator.EQ, 3);

        var last = switcher.get_last_child ();
        var freed = false;
        last.weak_ref (() => freed = true);
        last = null;
        carousel.remove (carousel.get_nth_page (2));
        Fixtures.spin_for (100);
        assert_true (freed);
    }

    void test_row_from_model () {
        Fixtures.app ("gone.desktop", "Gone", "Office;");
        // Read by its path: GLib hears of a new file in its own time
        var path = Fixtures.root + "/data/applications/gone.desktop";
        var app = new Slingshot.Backend.App (new DesktopAppInfo.from_filename (path));
        FileUtils.remove (path);
        var row = new Slingshot.AppListRow (app);
        assert_true (Fixtures.shows (row, "Gone"));
    }

    void test_category_menus () {
        var settings = new Settings (SCHEMA);
        settings.set_string ("view-mode", "category");
        var view = new Slingshot.SlingshotView ();
        var window = new Gtk.Window () { child = view, default_width = 800, default_height = 600 };
        window.present ();
        view.show_slingshot ();
        Fixtures.spin_until (() => Fixtures.find (view, typeof (Slingshot.AppListRow)).length > 0);
        var row = (Gtk.ListBoxRow) Fixtures.find (view, typeof (Slingshot.AppListRow))[0];
        var list = (Gtk.ListBox) row.parent;
        list.select_row (row);
        Fixtures.release (list, Gdk.Key.Menu);
        var menus = Fixtures.find (view, typeof (Gtk.PopoverMenu));
        assert_cmpint (menus.length, CompareOperator.EQ, 1);
        var freed = false;
        menus[0].weak_ref (() => freed = true);
        ((Gtk.Popover) menus[0]).popdown ();
        menus = null;
        Fixtures.spin_until (() => freed);
    }

    // What a closed view leaves behind

    void test_search_view_freed () {
        var view = new Slingshot.Widgets.SearchView ();
        var matches = new Gee.ArrayList<Synapse.Match> ();
        matches.add (new Named ("Thing", "system-run"));
        view.set_results (matches, "thing");
        var freed = false;
        view.weak_ref (() => freed = true);
        view = null;
        assert_true (freed);
    }

    void test_launcher_freed () {
        var settings = new Settings (SCHEMA);
        settings.set_string ("view-mode", "category");
        var view = new Slingshot.SlingshotView ();
        var window = new Gtk.Window () { child = view };
        window.present ();
        view.show_slingshot ();
        view.search_entry.text = "paint";
        Fixtures.spin_for (600);
        var freed = false;
        view.weak_ref (() => freed = true);
        view = null;
        window.destroy ();
        window = null;
        Fixtures.spin_until (() => freed);
    }

    // As when its monitor is unplugged
    void test_home_view_freed () {
        var settings = new Settings (SCHEMA);
        settings.set_string ("home-sort", "custom");
        var arrangement = new Slingshot.Home.Arrangement (loaded_system (), settings);
        arrangement.combine ("paint.desktop", "sketch.desktop");
        var view = new Slingshot.Home.HomeView (arrangement);
        var window = new Gtk.Window () { child = view, default_width = 1280, default_height = 800 };
        window.present ();
        view.fit (1280, 800);
        Fixtures.spin_until (() => Fixtures.find (view, typeof (Slingshot.Home.FolderButton)).length == 1);
        var folder = (Gtk.Button) Fixtures.find (view, typeof (Slingshot.Home.FolderButton))[0];
        folder.clicked ();
        folder = null;
        var search = (Gtk.SearchEntry) Fixtures.find (view, typeof (Gtk.SearchEntry))[0];
        search.text = "writer";
        Fixtures.spin_for (800);
        var freed = false;
        view.weak_ref (() => freed = true);
        view = null;
        search = null;
        window.destroy ();
        window = null;
        Fixtures.spin_until (() => freed);
    }

    void test_home_window_freed () {
        var arrangement = new Slingshot.Home.Arrangement (loaded_system (), new Settings (SCHEMA));
        var window = new Slingshot.Home.HomeWindow (new Slingshot.Home.HomeView (arrangement), "");
        var freed = false;
        window.weak_ref (() => freed = true);
        window.destroy ();
        window = null;
        Fixtures.spin_until (() => freed);
    }

    // Context menus

    void open_menu (Slingshot.Backend.App app, Gtk.Widget parent) {
        var menu = app.get_context_menu (parent);
        menu.unparent ();
    }

    void test_dock_menu () {
        var dock = Slingshot.Backend.Dock.get_default ();
        Fixtures.spin_until (() => dock.dbus != null);
        var button = new Gtk.Button ();
        var window = new Gtk.Window () { child = button };
        var app = paint ();
        var delay = new Delay (BusType.SESSION, "/com/oculusdesktop/dock");
        Fixtures.forget_calls ();
        var stall = new Test.Stall ();
        var menu = app.get_context_menu (button);
        assert_no_stall (stall);
        // Opening a menu only looks
        assert_false (Fixtures.called ("dock remove paint.desktop"));
        assert_false (Fixtures.called ("dock add paint.desktop"));

        stall = new Test.Stall ();
        menu.activate_action_variant ("app-actions.pinned", null);
        assert_no_stall (stall);
        Fixtures.spin_until (() => Fixtures.called ("dock add paint.desktop"));
        menu.unparent ();
        menu = null;
        delay = null;

        // The next menu knows it is pinned, and unpins
        menu = app.get_context_menu (button);
        Fixtures.spin_for (200);
        menu.activate_action_variant ("app-actions.pinned", null);
        Fixtures.spin_until (() => Fixtures.called ("dock remove paint.desktop"));
        menu.unparent ();
    }

    void test_menu_connects_once () {
        var software = Slingshot.Backend.AppCenter.get_default ();
        Fixtures.spin_until (() => software.dbus != null);
        var button = new Gtk.Button ();
        var window = new Gtk.Window () { child = button };
        // An app of its own: others still about, from earlier cases, ask after theirs
        Fixtures.app ("once.desktop", "Once", "Office;");
        var path = Fixtures.root + "/data/applications/once.desktop";
        var app = new Slingshot.Backend.App (new DesktopAppInfo.from_filename (path));
        for (int i = 0; i < 3; i++) {
            open_menu (app, button);
        }
        // Each opening asked, as Software had nothing on this app: wait for those to have been heard
        Fixtures.spin_until (() => Fixtures.count ("component once.desktop") == 3);
        Fixtures.forget_calls ();
        software.notify_property ("dbus");
        Fixtures.spin_until (() => Fixtures.called ("component once.desktop"));
        Fixtures.spin_for (200);
        assert_cmpint (Fixtures.count ("component once.desktop"), CompareOperator.EQ, 1);
        FileUtils.remove (path);
    }

    // Search

    class Named : Synapse.Match {
        public Named (string title, string icon_name) {
            Object (title: title, description: "", icon_name: icon_name, match_type: Synapse.MatchType.ACTION);
        }

        public override void execute (Synapse.Match? match) {}
    }

    // An icon on a disk that is slow to answer
    void test_slow_icon () {
        var fifo = Fixtures.root + "/slow-icon.png";
        assert_cmpint (Posix.mkfifo (fifo, 0600), CompareOperator.EQ, 0);
        var writer = new Thread<void> ("slow-disk", () => {
            Thread.usleep (500 * 1000);
            var pixbuf = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, 4, 4);
            pixbuf.fill ((uint32) 0xff0000ffu);
            try {
                uint8[] png;
                pixbuf.save_to_buffer (out png, "png");
                var out_stream = FileStream.open (fifo, "w");
                out_stream.write (png);
            } catch (Error e) {
                error (e.message);
            }
        });
        var app = new Slingshot.Backend.App.from_synapse_match (new Named ("Slow", fifo));
        var stall = new Test.Stall ();
        var item = new Slingshot.Widgets.SearchItem (app, "slow", Slingshot.Widgets.ResultType.ACTION);
        assert_cmpint ((int) stall.finish (1000), CompareOperator.LT, (int) Test.Stall.LIMIT_MS);
        Fixtures.spin_until (() => item.image.storage_type == Gtk.ImageType.PAINTABLE);
        writer.join ();
        FileUtils.remove (fifo);
    }

    // What typing matches against was read once, not from each file at each letter
    void test_search_reads_no_files () {
        var synapse = new Slingshot.Backend.SynapseSearch ();
        SearchTest.synapse = synapse;
        Fixtures.spin_until (() => SearchTest.titled (SearchTest.search ("paint"), "Paint") != null);
        /* The desktop file becomes a link to one elsewhere, which can then be taken away without anything hearing of
         * it: what is still found was not read again */
        var file = Fixtures.root + "/data/applications/paint.desktop";
        var target = Fixtures.root + "/paint.desktop";
        assert_cmpint (FileUtils.rename (file, target), CompareOperator.EQ, 0);
        assert_cmpint (FileUtils.symlink (target, file), CompareOperator.EQ, 0);
        var index = Slingshot.Backend.AppIndex.get_default ();
        index.invalidate ();
        var reads = index.load_count;
        Fixtures.spin_until (() => SearchTest.titled (SearchTest.search ("paint"), "Paint") != null
            && index.load_count > reads);
        // Late word of the renaming above would otherwise have it all read again below
        var settled = false;
        Timeout.add (1000, () => {
            settled = true;
            return Source.REMOVE;
        });
        Fixtures.spin_until (() => settled);
        SearchTest.search ("paint");
        assert_cmpint (FileUtils.rename (target, target + ".away"), CompareOperator.EQ, 0);
        var found = SearchTest.search ("canvas");
        var action = SearchTest.search ("drawing");
        assert_cmpint (FileUtils.rename (target + ".away", file), CompareOperator.EQ, 0);
        assert_nonnull (SearchTest.titled (found, "Paint"));
        assert_nonnull (SearchTest.titled (action, "New Drawing"));
    }

    // Naming the app of each open window reads no files either
    void test_windows_search_reads_no_files () {
        var synapse = new Slingshot.Backend.SynapseSearch ();
        SearchTest.synapse = synapse;
        var file = Fixtures.root + "/data/applications/writer.desktop";
        var target = Fixtures.root + "/writer.desktop";
        assert_cmpint (FileUtils.rename (file, target), CompareOperator.EQ, 0);
        assert_cmpint (FileUtils.symlink (target, file), CompareOperator.EQ, 0);
        var index = Slingshot.Backend.AppIndex.get_default ();
        index.invalidate ();
        var reads = index.load_count;
        index.load.begin ();
        Fixtures.spin_until (() => index.load_count > reads);
        var settled = false;
        Timeout.add (1000, () => {
            settled = true;
            return Source.REMOVE;
        });
        Fixtures.spin_until (() => settled);
        SearchTest.search ("quarterly");
        assert_cmpint (FileUtils.rename (target, target + ".away"), CompareOperator.EQ, 0);
        // The window is found by its app, whose icon it is shown with
        var found = SearchTest.search ("writer");
        assert_cmpint (FileUtils.rename (target + ".away", file), CompareOperator.EQ, 0);
        var window = SearchTest.titled (found, "Quarterly report");
        assert_nonnull (window);
        assert_cmpstr (window.icon_name, CompareOperator.NE, "application-x-executable");
    }

    // The menu of a search result goes once it is closed
    void test_search_menus () {
        var synapse = new Slingshot.Backend.SynapseSearch ();
        SearchTest.synapse = synapse;
        Fixtures.spin_until (() => SearchTest.titled (SearchTest.search ("sketch"), "Sketch") != null);
        var matches = new Gee.ArrayList<Synapse.Match> ();
        matches.add (SearchTest.titled (SearchTest.search ("sketch"), "Sketch"));
        var view = new Slingshot.Widgets.SearchView ();
        var window = new Gtk.Window () { child = view, default_width = 800, default_height = 600 };
        window.present ();
        view.set_results (matches, "sketch");
        var list = (Gtk.ListBox) Fixtures.find (view, typeof (Gtk.ListBox))[0];
        Fixtures.release (list, Gdk.Key.Menu);
        var menus = Fixtures.find (view, typeof (Gtk.PopoverMenu));
        assert_cmpint (menus.length, CompareOperator.EQ, 1);
        var freed = false;
        menus[0].weak_ref (() => freed = true);
        ((Gtk.Popover) menus[0]).popdown ();
        menus = null;
        Fixtures.spin_until (() => freed);
    }

    /* App icons drawn as vector pictures have gradients in them, and the first gradient a graphics driver meets costs
     * it seconds of shader building, on the main loop, as the menu opens. They are to reach the screen as pixels. */
    const string GRADIENT_SVG = "<svg xmlns='http://www.w3.org/2000/svg' width='64' height='64'>"
        + "<linearGradient id='g'><stop offset='0' stop-color='red'/><stop offset='1' stop-color='blue'/></linearGradient>"
        + "<rect width='64' height='64' fill='url(#g)'/></svg>";

    Slingshot.Backend.App app_with_icon (string name, string icon) {
        var path = Fixtures.root + "/data/applications/" + name + ".desktop";
        Fixtures.put (path, "[Desktop Entry]\nType=Application\nName=%s\nExec=true\nIcon=%s\n".printf (name, icon));
        var app = new Slingshot.Backend.App (new DesktopAppInfo.from_filename (path));
        FileUtils.remove (path);
        return app;
    }

    bool draws_gradients (Gtk.Widget widget) {
        var snapshot = new Gtk.Snapshot ();
        new Gtk.WidgetPaintable (widget).snapshot (snapshot, widget.get_width (), widget.get_height ());
        var node = snapshot.free_to_node ();
        assert_nonnull (node);
        unowned uint8[] data = node.serialize ().get_data ();
        var text = new StringBuilder.sized (data.length);
        text.append_len ((string) data, data.length);
        return "gradient" in text.str;
    }

    bool has_texture (Gtk.Widget widget) {
        foreach (var found in Fixtures.find (widget, typeof (Gtk.Image))) {
            var image = (Gtk.Image) found;
            if (image.paintable is Gdk.Texture) {
                // Alpha multiplied in already: otherwise the driver has one more shader to build for them
                var format = ((Gdk.Texture) image.paintable).get_format ();
                assert_true (format == Gdk.MemoryFormat.R8G8B8A8_PREMULTIPLIED
                    || format == Gdk.MemoryFormat.R8G8B8);
                return true;
            }
        }

        return false;
    }

    void test_icons_as_pixels () {
        var svg = Fixtures.root + "/gradient.svg";
        Fixtures.put (svg, GRADIENT_SVG);
        var app = app_with_icon ("gradient", svg);
        var apps = new Gee.ArrayList<Slingshot.Backend.App> ();
        apps.add (app);

        var box = new Gtk.Box (VERTICAL, 0);
        Gtk.Widget[] shown = {
            new Slingshot.Widgets.AppButton (app),
            new Slingshot.AppListRow (app),
            new Slingshot.Home.FolderButton ("Folder", apps, 96)
        };
        foreach (var widget in shown) {
            box.append (widget);
        }

        var window = new Gtk.Window () { child = box, default_width = 600, default_height = 600 };
        window.present ();
        Fixtures.spin_for (500);
        foreach (var widget in shown) {
            assert_true (has_texture (widget));
            assert_false (draws_gradients (widget));
        }

        window.destroy ();
    }

    // Reading and drawing an icon's file is not the main loop's work
    void test_slow_app_icon () {
        var fifo = Fixtures.root + "/slow-app.svg";
        assert_cmpint (Posix.mkfifo (fifo, 0600), CompareOperator.EQ, 0);
        var writer = new Thread<void> ("slow-disk", () => {
            Thread.usleep (500 * 1000);
            var out_stream = FileStream.open (fifo, "w");
            out_stream.puts (GRADIENT_SVG);
        });
        var app = app_with_icon ("slow", fifo);
        var stall = new Test.Stall ();
        var button = new Slingshot.Widgets.AppButton (app);
        assert_cmpint ((int) stall.finish (1000), CompareOperator.LT, (int) Test.Stall.LIMIT_MS);
        Fixtures.spin_until (() => has_texture (button));
        writer.join ();
        FileUtils.remove (fifo);
    }

    // A bookmarked folder is described by what was already asked of it, not asked again on the spot
    void test_bookmark_from_info () {
        var info = new FileInfo ();
        info.set_content_type ("x-scheme-handler/http");
        var place = File.new_for_path (Fixtures.root + "/nowhere");
        var result = new Synapse.FileBookmarkPlugin.Result (place, null, info);
        assert_cmpstr (result.title, CompareOperator.EQ, "Open nowhere in Fake Browser");
    }

    // What the search holds is read again after an app is installed
    void test_search_sees_new_apps () {
        var synapse = new Slingshot.Backend.SynapseSearch ();
        SearchTest.synapse = synapse;
        Fixtures.spin_until (() => SearchTest.titled (SearchTest.search ("paint"), "Paint") != null);
        Fixtures.app ("kiln.desktop", "Kiln", "Graphics;");
        Fixtures.spin_until (() => SearchTest.titled (SearchTest.search ("kiln"), "Kiln") != null);
        FileUtils.remove (Fixtures.root + "/data/applications/kiln.desktop");
        Fixtures.spin_until (() => SearchTest.titled (SearchTest.search ("kiln"), "Kiln") == null);
    }

    // Before the apps are known, the saved order is left alone
    void test_arrangement_waits () {
        var settings = new Settings (SCHEMA);
        settings.set_string ("home-sort", "custom");
        // One of its own, as the shared one has long been read
        var system = new Slingshot.Backend.AppSystem ();
        assert_false (system.loaded);
        var saved = new Variant.parsed ("[('Desk', ['paint.desktop', 'sketch.desktop'])]");
        settings.set_value ("home-layout", saved);
        var arrangement = new Slingshot.Home.Arrangement (system, settings);
        assert_cmpint (arrangement.entries ().size, CompareOperator.EQ, 0);
        assert_true (settings.get_value ("home-layout").equal (saved));
        Fixtures.spin_until (() => arrangement.entries ().size > 0);
        assert_true ("'Desk'" in settings.get_value ("home-layout").print (false));
        settings.reset ("home-layout");
    }

    void test_windows_kept () {
        var open = new Slingshot.Widgets.OpenWindows ();
        open.refresh ();
        Fixtures.spin_until (() => Fixtures.find (open, typeof (Gtk.Button)).length == 3);
        var first = Fixtures.find (open, typeof (Gtk.Button))[0];
        open.refresh ();
        Fixtures.spin_for (300);
        assert_true (Fixtures.find (open, typeof (Gtk.Button))[0] == first);
        var freed = false;
        open.weak_ref (() => freed = true);
        first = null;
        open = null;
        assert_true (freed);
    }

    void add (TestSuite suite, string name, owned TestFixtureFunc test) {
        suite.add (new TestCase (name, Fixtures.case_up, (owned) test, Fixtures.case_down));
    }

    public void register () {
        var suite = new TestSuite ("perf");
        // First: the graphics choice is kept from the first time anything asks
        add (suite, "gpu-primed", (f) => test_gpu_primed ());
        add (suite, "dbus-service", (f) => test_dbus_service ());
        add (suite, "switcheroo", (f) => test_switcheroo ());
        add (suite, "upower", (f) => test_upower ());
        add (suite, "activity-log", (f) => test_activity_log ());
        add (suite, "system-actions", (f) => test_system_actions ());
        add (suite, "notification", (f) => test_notification ());
        add (suite, "launcher-entries", (f) => test_launcher_entries ());
        add (suite, "early-launcher-entries", (f) => test_early_launcher_entries ());
        add (suite, "model-off-the-main-loop", (f) => test_model_loads_off_the_main_loop ());
        add (suite, "one-model", (f) => test_one_model ());
        add (suite, "unchanged-apps", (f) => test_unchanged_apps ());
        add (suite, "closed-launcher", (f) => test_closed_launcher ());
        add (suite, "views-on-demand", (f) => test_views_on_demand ());
        add (suite, "pages-in-turn", (f) => test_pages_built_in_turn ());
        add (suite, "page-dots", (f) => test_page_dots ());
        add (suite, "row-from-model", (f) => test_row_from_model ());
        add (suite, "category-menus", (f) => test_category_menus ());
        add (suite, "search-view-freed", (f) => test_search_view_freed ());
        add (suite, "launcher-freed", (f) => test_launcher_freed ());
        add (suite, "home-view-freed", (f) => test_home_view_freed ());
        add (suite, "home-window-freed", (f) => test_home_window_freed ());
        add (suite, "dock-menu", (f) => test_dock_menu ());
        add (suite, "menu-connects-once", (f) => test_menu_connects_once ());
        add (suite, "slow-icon", (f) => test_slow_icon ());
        add (suite, "search-reads-no-files", (f) => test_search_reads_no_files ());
        add (suite, "bookmark-from-info", (f) => test_bookmark_from_info ());
        add (suite, "search-sees-new-apps", (f) => test_search_sees_new_apps ());
        add (suite, "arrangement-waits", (f) => test_arrangement_waits ());
        add (suite, "windows-search-reads-no-files", (f) => test_windows_search_reads_no_files ());
        add (suite, "search-menus", (f) => test_search_menus ());
        add (suite, "icons-as-pixels", (f) => test_icons_as_pixels ());
        add (suite, "slow-app-icon", (f) => test_slow_app_icon ());
        add (suite, "windows-kept", (f) => test_windows_kept ());
        TestSuite.get_root ().add_suite ((owned) suite);
    }
}
