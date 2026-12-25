/* SPDX-License-Identifier: GPL-3.0-or-later */
// The launcher and the Home Screen over a handful of installed apps made up for the test.

namespace LauncherTest {
    string root;

    void put (string path, string contents) {
        try {
            DirUtils.create_with_parents (Path.get_dirname (path), 0700);
            FileUtils.set_contents (path, contents);
        } catch (Error e) {
            error (e.message);
        }
    }

    void app (string id, string name, string categories, string extra = "") {
        put (root + "/data/applications/" + id,
             "[Desktop Entry]\nType=Application\nName=%s\nExec=true %s\nIcon=application-default-icon\nCategories=%s\n%s"
             .printf (name, id, categories, extra));
    }

    void spin_until (owned SourceFunc done) {
        var deadline = get_monotonic_time () + 30 * TimeSpan.SECOND;
        while (!done ()) {
            assert_true (get_monotonic_time () < deadline);
            MainContext.default ().iteration (false);
            Thread.usleep (1000);
        }
    }

    Gtk.Widget[] find (Gtk.Widget from, Type type) {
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

    bool shows (Gtk.Widget from, string text) {
        foreach (var label in find (from, typeof (Gtk.Label))) {
            if (((Gtk.Label) label).label == text) {
                return true;
            }
        }
        return false;
    }

    string names (Gee.List<string> list) {
        return string.joinv (",", list.to_array ());
    }

    void test_app_system () {
        var system = new Slingshot.Backend.AppSystem ();
        var by_name = new Gee.ArrayList<string> ();
        foreach (unowned var found in system.get_apps_by_name ()) {
            by_name.add (found.name);
        }
        // Sorted, and without the hidden app and the terminal program
        assert_cmpstr (names (by_name), CompareOperator.EQ, "Chess,Paint,Sketch,Writer");
        assert_cmpint (system.apps["Graphics"].size, CompareOperator.EQ, 2);
        assert_cmpstr (system.apps["Games"][0].desktop_id, CompareOperator.EQ, "chess.desktop");
        assert_cmpstr (system.apps["Office"][0].desktop_id, CompareOperator.EQ, "writer.desktop");
    }

    void test_arrangement () {
        var settings = new Settings ("io.elementary.desktop.wingpanel.applications-menu");
        settings.reset ("home-layout");
        settings.set_string ("home-sort", "custom");
        var arrangement = new Slingshot.Home.Arrangement (new Slingshot.Backend.AppSystem (), settings);
        assert_true (arrangement.editable);
        assert_cmpint (arrangement.entries ().size, CompareOperator.EQ, 4);

        // Two apps of one kind make a folder named after it, and it is saved
        arrangement.combine ("paint.desktop", "sketch.desktop");
        var saved = settings.get_value ("home-layout").print (false);
        assert_true ("'Graphics'" in saved);
        assert_cmpint (arrangement.entries ().size, CompareOperator.EQ, 3);

        // Apps with nothing in common get a plain folder
        arrangement.combine ("chess.desktop", "writer.desktop");
        assert_true ("'Folder'" in settings.get_value ("home-layout").print (false));
        var folder = "";
        foreach (var entry in arrangement.entries ()) {
            if (entry.is_folder && entry.name == "Folder") {
                folder = entry.ids[0];
            }
        }
        arrangement.rename (folder, "Desk");
        assert_true ("'Desk'" in settings.get_value ("home-layout").print (false));
        arrangement.dissolve (folder);
        assert_false ("'Desk'" in settings.get_value ("home-layout").print (false));
        assert_cmpint (arrangement.entries ().size, CompareOperator.EQ, 3);

        // Sorted by name there are no folders
        settings.set_string ("home-sort", "name");
        assert_false (arrangement.editable);
        assert_cmpint (arrangement.entries ().size, CompareOperator.EQ, 4);
        assert_cmpstr (arrangement.get_app ("chess.desktop").name, CompareOperator.EQ, "Chess");
    }

    void test_home_view () {
        var settings = new Settings ("io.elementary.desktop.wingpanel.applications-menu");
        settings.reset ("home-layout");
        settings.set_string ("home-sort", "custom");
        var arrangement = new Slingshot.Home.Arrangement (new Slingshot.Backend.AppSystem (), settings);
        var view = new Slingshot.Home.HomeView (arrangement);
        var window = new Gtk.Window () { child = view, default_width = 1280, default_height = 800 };
        window.present ();
        view.fit (1280, 800);
        spin_until (() => find (view, typeof (Slingshot.Widgets.AppButton)).length == 4);

        arrangement.combine ("paint.desktop", "sketch.desktop");
        spin_until (() => find (view, typeof (Slingshot.Home.FolderButton)).length == 1);
        var folder = (Gtk.Button) find (view, typeof (Slingshot.Home.FolderButton))[0];
        assert_true (shows (folder, "Graphics"));
        folder.clicked ();
        spin_until (() => shows (view, "Paint") && shows (view, "Sketch"));

        // Typing searches, and the sum is worked out
        var search = (Gtk.SearchEntry) find (view, typeof (Gtk.SearchEntry))[0];
        search.text = "6*7";
        var stack = (Gtk.Stack) find (view, typeof (Gtk.Stack))[0];
        spin_until (() => stack.visible_child_name == "search" && shows_containing (view, "42"));

        view.dismiss ();
        assert_cmpstr (search.text, CompareOperator.EQ, "");
        assert_cmpstr (stack.visible_child_name, CompareOperator.EQ, "grid");

        view.show_search = false;
        assert_false (search.can_target);
        window.destroy ();
    }

    bool shows_containing (Gtk.Widget from, string text) {
        foreach (var label in find (from, typeof (Gtk.Label))) {
            if (label.get_mapped () && text in ((Gtk.Label) label).label) {
                return true;
            }
        }
        return false;
    }

    void test_launcher () {
        var settings = new Settings ("io.elementary.desktop.wingpanel.applications-menu");
        settings.set_string ("view-mode", "grid");
        var view = new Slingshot.SlingshotView ();
        var window = new Gtk.Window () { child = view, default_width = 800, default_height = 600 };
        window.present ();
        spin_until (() => shows (view, "Writer") && shows (view, "Chess"));

        view.search_entry.text = "sketch";
        spin_until (() => view.stack.visible_child_name == "search" && shows_containing (view, "Sketch"));
        var results = find (view, typeof (Slingshot.Widgets.SearchView))[0];
        assert_false (shows_containing (results, "Chess"));

        view.search_entry.text = "12+30";
        spin_until (() => shows_containing (view, "42"));
        window.destroy ();
    }

    public static int main (string[] args) {
        try {
            root = DirUtils.make_tmp ("launcher-test-XXXXXX");
        } catch (Error e) {
            error (e.message);
        }
        // Before anything asks GLib for a folder or an app
        Environment.set_variable ("HOME", root, true);
        Environment.set_variable ("XDG_DATA_HOME", root + "/data", true);
        Environment.set_variable ("XDG_DATA_DIRS", root + "/system", true);
        Environment.set_variable ("XDG_CONFIG_HOME", root + "/config", true);
        Environment.set_variable ("XDG_CACHE_HOME", root + "/cache", true);
        app ("paint.desktop", "Paint", "Graphics;");
        app ("sketch.desktop", "Sketch", "Graphics;");
        app ("chess.desktop", "Chess", "Game;");
        app ("writer.desktop", "Writer", "Office;");
        app ("hidden.desktop", "Hidden", "Office;", "NoDisplay=true\n");
        app ("top.desktop", "Top", "System;", "Terminal=true\n");

        Test.init (ref args);
        // Criticals are not fatal here: the whole launcher runs, with most desktop services absent
        Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR);
        if (!Gtk.init_check ()) {
            return 77;
        }
        Granite.init ();

        Test.add_func ("/app-system", test_app_system);
        Test.add_func ("/arrangement", test_arrangement);
        Test.add_func ("/home-view", test_home_view);
        Test.add_func ("/launcher", test_launcher);
        return Test.run ();
    }
}
