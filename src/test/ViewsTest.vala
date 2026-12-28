/* SPDX-License-Identifier: GPL-3.0-or-later */
// The panel popover and the Home Screen under the keyboard, the pointer and the apps' badges.

namespace ViewsTest {
    const string SCHEMA = "io.elementary.desktop.wingpanel.applications-menu";

    class Host : Gtk.Window {
        public Host (Gtk.Widget view) {
            Object (default_width: 900, default_height: 700);
            child = view;
            present ();
        }
    }

    Gtk.Widget first (Gtk.Widget from, Type type) {
        var found = Fixtures.find (from, type);
        assert_cmpint (found.length, CompareOperator.GT, 0);
        return found[0];
    }

    Slingshot.Widgets.AppButton button_for (Gtk.Widget from, string id) {
        foreach (var widget in Fixtures.find (from, typeof (Slingshot.Widgets.AppButton))) {
            if (((Slingshot.Widgets.AppButton) widget).app.desktop_id == id) {
                return (Slingshot.Widgets.AppButton) widget;
            }
        }
        assert_not_reached ();
    }

    void test_keyboard () {
        var settings = new Settings (SCHEMA);
        settings.set_string ("view-mode", "grid");
        var view = new Slingshot.SlingshotView ();
        var window = new Host (view);
        view.show_slingshot ();
        var grid = (Slingshot.Widgets.Grid) first (view, typeof (Slingshot.Widgets.Grid));
        Fixtures.spin_until (() => grid.page_count == 2 && grid.get_width () > 0);

        // Gala's open windows sit above the apps, and choosing one jumps to it
        var open = first (view, typeof (Slingshot.Widgets.OpenWindows));
        Fixtures.spin_until (() => Fixtures.find (open, typeof (Gtk.Button)).length == 3);
        var windows = Fixtures.find (open, typeof (Gtk.Button));
        assert_cmpint (windows.length, CompareOperator.EQ, 3);
        assert_true (Fixtures.shows (windows[0], "Quarterly report"));
        assert_true (Fixtures.shows (windows[2], "Chess"));
        assert_cmpstr (windows[1].tooltip_text, CompareOperator.EQ, "Paint — Workspace 3");
        Fixtures.forget_calls ();
        ((Gtk.Button) windows[0]).clicked ();
        Fixtures.spin_until (() => Fixtures.called ("focus 11"));

        // Paging
        Fixtures.press (view, Gdk.Key.Page_Down);
        Fixtures.spin_until (() => grid.current_page == 1);
        Fixtures.press (view, Gdk.Key.Page_Up);
        Fixtures.spin_until (() => grid.current_page == 0);
        Fixtures.press (view, Gdk.Key.End);
        Fixtures.spin_until (() => grid.current_page == 1);
        assert_true (Fixtures.press (view, Gdk.Key.@1, Gdk.ModifierType.ALT_MASK));
        Fixtures.spin_until (() => grid.current_page == 0);
        assert_true (Fixtures.press (view, Gdk.Key.@9, Gdk.ModifierType.ALT_MASK));
        Fixtures.spin_until (() => grid.current_page == 1);
        assert_true (Fixtures.press (view, Gdk.Key.@0, Gdk.ModifierType.ALT_MASK));
        Fixtures.spin_until (() => grid.current_page == 0);

        // The dots under the grid turn pages too, and show which one is up
        var dots = Fixtures.find (grid, typeof (Slingshot.Widgets.PageChecker));
        assert_cmpint (dots.length, CompareOperator.EQ, 2);
        assert_cmpfloat (dots[0].opacity, CompareOperator.GT, dots[1].opacity);
        ((Gtk.Button) dots[1]).clicked ();
        Fixtures.spin_until (() => grid.current_page == 1 && dots[1].opacity > dots[0].opacity);
        grid.set_page (0);
        Fixtures.spin_until (() => grid.current_page == 0);

        // The arrows walk the icons, over onto the next page
        var tiles = Fixtures.find (grid, typeof (Slingshot.Widgets.AppButton));
        tiles[0].grab_focus ();
        grid.focused_row = 1;
        grid.focused_column = 1;
        Fixtures.press (tiles[0], Gdk.Key.Right);
        assert_cmpuint (grid.focused_column, CompareOperator.EQ, 2);
        assert_true (window.focus_widget == tiles[1]);
        Fixtures.press (tiles[1], Gdk.Key.Down);
        assert_cmpuint (grid.focused_row, CompareOperator.EQ, 2);
        Fixtures.press (tiles[1], Gdk.Key.Up);
        Fixtures.press (tiles[1], Gdk.Key.Left);
        assert_cmpuint (grid.focused_column, CompareOperator.EQ, 1);
        assert_cmpuint (grid.focused_row, CompareOperator.EQ, 1);
        Fixtures.press (tiles[0], Gdk.Key.Right, Gdk.ModifierType.SHIFT_MASK);
        Fixtures.spin_until (() => grid.current_page == 1);
        Fixtures.press (tiles[0], Gdk.Key.Left, Gdk.ModifierType.SHIFT_MASK);
        Fixtures.spin_until (() => grid.current_page == 0);
        Fixtures.press (tiles[0], Gdk.Key.Home);

        // Categories
        assert_true (Fixtures.press (view, Gdk.Key.@2, Gdk.ModifierType.CONTROL_MASK));
        Fixtures.spin_until (() => view.stack.visible_child_name == "category");
        var category = (Slingshot.Widgets.CategoryView) first (view, typeof (Slingshot.Widgets.CategoryView));
        var lists = Fixtures.find (category, typeof (Gtk.ListBox));
        var sidebar = (Gtk.ListBox) lists[0];
        var apps = (Gtk.ListBox) lists[1];
        // The list shows the apps of the category picked in the sidebar, the first one to begin with
        assert_cmpint (sidebar.get_selected_row ().get_index (), CompareOperator.EQ, 0);
        for (int i = 0; sidebar.get_row_at_index (i) != null; i++) {
            var picked = sidebar.get_row_at_index (i);
            sidebar.select_row (picked);
            var name = ((Gtk.Label) picked.child).label;
            var listed = 0;
            for (int j = 0; apps.get_row_at_index (j) != null; j++) {
                if (apps.get_row_at_index (j).get_child_visible ()) {
                    listed++;
                }
            }
            assert_cmpint (listed, CompareOperator.EQ, view.app_system.apps[name].size);
        }

        // Choosing from the list launches
        Fixtures.forget_calls ();
        for (int i = 0; sidebar.get_row_at_index (i) != null; i++) {
            if (((Gtk.Label) sidebar.get_row_at_index (i).child).label == "Office") {
                sidebar.select_row (sidebar.get_row_at_index (i));
            }
        }
        for (int j = 0; apps.get_row_at_index (j) != null; j++) {
            if (apps.get_row_at_index (j).get_child_visible ()) {
                apps.row_activated (apps.get_row_at_index (j));
            }
        }
        Fixtures.spin_until (() => Fixtures.ran ("writer.desktop"));

        assert_true (Fixtures.press (view, Gdk.Key.@1, Gdk.ModifierType.CONTROL_MASK));
        Fixtures.spin_until (() => view.stack.visible_child_name == "normal");

        // Enter opens the first result, and Escape clears the search
        Fixtures.forget_calls ();
        view.search_entry.text = "writer";
        // The results view is made when first wanted
        Fixtures.spin_until (() => Fixtures.find (view, typeof (Slingshot.Widgets.SearchView)).length > 0);
        var results = first (view, typeof (Slingshot.Widgets.SearchView));
        Fixtures.spin_until (() => view.stack.visible_child_name == "search" && Fixtures.shows (results, "Writer"));
        assert_true (Fixtures.shows (results, "Open Windows"));
        assert_true (Fixtures.shows (results, "Applications"));
        view.search_entry.activate ();
        Fixtures.spin_until (() => Fixtures.called ("focus 11"));

        view.search_entry.text = "sketch";
        Fixtures.spin_until (() => Fixtures.shows (results, "Sketch") && !Fixtures.shows (results, "Writer"));
        view.search_entry.activate ();
        Fixtures.spin_until (() => Fixtures.ran ("sketch.desktop"));
        assert_true (Fixtures.press (view.search_entry, Gdk.Key.Escape));
        assert_cmpstr (view.search_entry.text, CompareOperator.EQ, "");
        Fixtures.spin_until (() => view.stack.visible_child_name == "normal");
        assert_true (Fixtures.press (view.search_entry, Gdk.Key.Down));
    }

    void send_count (DBusConnection sender, int64 count) {
        var properties = new VariantBuilder (new VariantType ("a{sv}"));
        properties.add ("{sv}", "count", new Variant.int64 (count));
        properties.add ("{sv}", "count-visible", new Variant.boolean (true));
        try {
            sender.emit_signal (
                null, "/test", "com.canonical.Unity.LauncherEntry", "Update",
                new Variant ("(sa{sv})", "application://chess.desktop", properties)
            );
            sender.flush_sync ();
        } catch (Error e) {
            error (e.message);
        }
    }

    string badge (Slingshot.Widgets.AppButton button) {
        foreach (var label in Fixtures.find (button, typeof (Gtk.Label))) {
            if (label.has_css_class (Granite.STYLE_CLASS_BADGE)) {
                return label.visible ? ((Gtk.Label) label).label : "";
            }
        }
        return "no badge";
    }

    void test_badges () {
        var view = new Slingshot.SlingshotView ();
        var window = new Host (view);
        Slingshot.Unity.get_default ().add_client (view);
        Fixtures.spin_until (() => Fixtures.find (view, typeof (Slingshot.Widgets.AppButton)).length > 0);
        var chess = button_for (view, "chess.desktop");
        assert_cmpstr (badge (chess), CompareOperator.EQ, "");

        var sender = Fixtures.connect_to (Fixtures.session_address);
        send_count (sender, 5);
        Fixtures.spin_until (() => badge (chess) == "5");

        // A burst is held back, and the last count still arrives
        for (int i = 1; i <= 20; i++) {
            send_count (sender, 1000 + i);
        }
        Fixtures.spin_until (() => badge (chess) == "999+" && chess.app.current_count == 1020);

        // The badge goes when the app leaves the bus
        sender.close.begin ();
        Fixtures.spin_until (() => badge (chess) == "");
        Slingshot.Unity.get_default ().remove_client (view);
    }

    void test_visibility_service () {
        var view = new Slingshot.SlingshotView ();
        var listener = Fixtures.connect_to (Fixtures.session_address);
        var heard = new Gee.ArrayList<bool> ();
        var subscription = listener.signal_subscribe (
            null, "io.elementary.desktop.AppLauncherService", "VisibilityChanged",
            "/io/elementary/desktop/AppLauncherService", null, DBusSignalFlags.NONE,
            (connection, sender, path, iface, name, parameters) => {
                heard.add (parameters.get_child_value (0).get_boolean ());
            }
        );
        var service = new Slingshot.DBusService (view);
        // The state is announced as soon as the name is taken
        Fixtures.spin_until (() => heard.size > 0);

        var window = new Gtk.Window () { child = view };
        window.present ();
        view.hide ();
        Fixtures.spin_until (() => heard.size > 1 && !heard[heard.size - 1]);
        view.show ();
        Fixtures.spin_until (() => heard[heard.size - 1]);

        listener.signal_unsubscribe (subscription);
    }

    void test_indicator () {
        var settings = new Settings (SCHEMA);
        new Settings ("io.elementary.desktop.wm.keybindings").set_strv ("panel-main-menu", { "<Super>space" });
        var behavior = new Settings ("io.elementary.desktop.wm.behavior");

        var indicator = new Slingshot.Indicator ();
        assert_cmpstr (indicator.code_name, CompareOperator.EQ, Wingpanel.Indicator.APP_LAUNCHER);
        var button = indicator.get_display_widget ();
        assert_true (Fixtures.shows (button, "Applications"));
        assert_true ("Space" in button.tooltip_markup);
        assert_false ("⌘" in button.tooltip_markup);

        var before = button.tooltip_markup;
        behavior.set_string ("overlay-action", "wingpanel");
        Fixtures.spin_until (() => button.tooltip_markup != before);

        // Without a compositor that can draw on the desktop, the panel button stays whatever the style
        settings.set_string ("launcher-style", "home-screen");
        Fixtures.spin_for (100);
        assert_true (indicator.visible);
        assert_false (Slingshot.Home.HomeController.is_enabled (settings));
        settings.reset ("launcher-style");

        var view = (Slingshot.SlingshotView) indicator.get_widget ();
        assert_true (view == indicator.get_widget ());
        var window = new Gtk.Window () { child = view };
        window.present ();
        view.search_entry.text = "left over";
        indicator.opened ();
        assert_cmpstr (view.search_entry.text, CompareOperator.EQ, "");
        indicator.closed ();
    }

    Gtk.Widget[] home_tiles (Gtk.Widget view) {
        var grid = first (view, typeof (Slingshot.Widgets.Grid));
        Gtk.Widget[] tiles = {};
        foreach (var widget in Fixtures.find (grid, typeof (Gtk.Button))) {
            if (widget is Slingshot.Widgets.AppButton || widget is Slingshot.Home.FolderButton) {
                tiles += widget;
            }
        }
        return tiles;
    }

    string[] ids (Slingshot.Home.Arrangement arrangement) {
        string[] found = {};
        foreach (var entry in arrangement.entries ()) {
            found += entry.ids[0];
        }
        return found;
    }

    bool drop (Gtk.Widget tile, Slingshot.Home.DragItem item, double fraction) {
        var value = Value (typeof (Slingshot.Home.DragItem));
        value.set_object (item);
        var targets = Fixtures.controllers<Gtk.DropTarget> (tile);
        assert_cmpint (targets.length, CompareOperator.EQ, 1);
        return targets[0].drop (value, tile.get_width () * fraction, 1);
    }

    void test_home_screen () {
        var settings = new Settings (SCHEMA);
        settings.set_string ("home-sort", "custom");
        var arrangement = new Slingshot.Home.Arrangement (PerfTest.loaded_system (), settings);
        var view = new Slingshot.Home.HomeView (arrangement);
        var window = new Gtk.Window () { child = view, default_width = 1280, default_height = 800 };
        window.present ();
        view.fit (1280, 800);
        Fixtures.spin_until (() => home_tiles (view).length > 0 && home_tiles (view)[0].get_width () > 0);

        // Ctrl and an arrow move an icon
        var before = ids (arrangement);
        var tile = home_tiles (view)[0];
        assert_true (Fixtures.press (tile, Gdk.Key.Right, Gdk.ModifierType.CONTROL_MASK));
        assert_cmpstr (ids (arrangement)[1], CompareOperator.EQ, before[0]);
        Fixtures.spin_for (200);
        assert_true (Fixtures.press (home_tiles (view)[1], Gdk.Key.Left, Gdk.ModifierType.CONTROL_MASK));
        assert_cmpstr (ids (arrangement)[0], CompareOperator.EQ, before[0]);
        Fixtures.spin_for (200);

        // A drop on an icon's edge reorders
        var target = home_tiles (view)[0];
        Fixtures.spin_until (() => target.get_width () > 0);
        assert_true (drop (target, new Slingshot.Home.DragItem (before[2], false), 0.1));
        Fixtures.spin_until (() => ids (arrangement)[0] == before[2]);
        Fixtures.spin_for (200);

        // Dropped on itself nothing happens
        var own = home_tiles (view)[0];
        assert_false (drop (own, new Slingshot.Home.DragItem (before[2], false), 0.5));

        // A drop on the middle makes a folder
        var onto = button_for (view, "paint.desktop");
        var page = ids (arrangement);
        Fixtures.spin_until (() => onto.get_width () > 0);
        assert_true (drop (onto, new Slingshot.Home.DragItem ("sketch.desktop", false), 0.5));
        Fixtures.spin_until (() => ids (arrangement).length == page.length - 1);
        Fixtures.spin_until (() => Fixtures.find (view, typeof (Slingshot.Home.FolderButton)).length == 1);

        // Renaming it, taking an app out, and removing it
        var folder = (Gtk.Button) first (view, typeof (Slingshot.Home.FolderButton));
        folder.activate_action_variant ("tile.rename", null);
        var panel = (Slingshot.Home.FolderPanel) first (view, typeof (Slingshot.Home.FolderPanel));
        Fixtures.spin_until (() => panel.naming);
        var title = (Gtk.EditableLabel) first (panel, typeof (Gtk.EditableLabel));
        title.text = "Art";
        title.stop_editing (true);
        Fixtures.spin_until (() => "'Art'" in settings.get_value ("home-layout").print (false));
        Fixtures.spin_until (() => Fixtures.shows (view, "Art"));

        var inside = Fixtures.find (panel, typeof (Slingshot.Widgets.AppButton));
        assert_cmpint (inside.length, CompareOperator.EQ, 2);
        var moved = ((Slingshot.Widgets.AppButton) inside[1]).app.desktop_id;
        var kept = ((Slingshot.Widgets.AppButton) inside[0]).app.desktop_id;
        Fixtures.spin_until (() => inside[0].get_width () > 0);
        assert_true (drop (inside[0], new Slingshot.Home.DragItem (moved, false, true), 0.1));
        Fixtures.spin_until (() => panel.folder_id == moved);

        var again = Fixtures.find (panel, typeof (Slingshot.Widgets.AppButton));
        again[1].activate_action_variant ("tile.move-out", null);
        Fixtures.spin_until (() => Fixtures.find (panel, typeof (Slingshot.Widgets.AppButton)).length == 1);
        assert_true (kept in ids (arrangement));
        assert_cmpint (ids (arrangement).length, CompareOperator.EQ, page.length);
        assert_true (Fixtures.press (view, Gdk.Key.Escape));
        assert_false (panel.visible);
        ((Gtk.Button) first (view, typeof (Slingshot.Home.FolderButton))).activate_action_variant ("tile.remove", null);
        Fixtures.spin_until (() => Fixtures.find (view, typeof (Slingshot.Home.FolderButton)).length == 0);

        arrangement.combine ("chess.desktop", "writer.desktop");
        Fixtures.spin_until (() => Fixtures.find (view, typeof (Slingshot.Home.FolderButton)).length == 1);
        folder = (Gtk.Button) first (view, typeof (Slingshot.Home.FolderButton));
        var tile_freed = false;
        folder.weak_ref (() => tile_freed = true);
        folder.activate_action_variant ("tile.open", null);
        assert_true (panel.visible);
        assert_true (Fixtures.press (view, Gdk.Key.Escape));
        assert_false (panel.visible);
        folder.activate_action_variant ("tile.remove", null);
        assert_cmpint (ids (arrangement).length, CompareOperator.EQ, page.length);
        folder = null;
        Fixtures.spin_until (() => tile_freed);

        // Pages, and the empty space after the last icon
        var grid = (Slingshot.Widgets.Grid) first (view, typeof (Slingshot.Widgets.Grid));
        view.fit (640, 480);
        Fixtures.spin_until (() => grid.page_count > 2);
        Fixtures.spin_for (500);
        assert_true (Fixtures.press (view, Gdk.Key.Page_Down));
        Fixtures.spin_until (() => grid.current_page == 1);
        assert_true (Fixtures.press (view, Gdk.Key.Page_Up));
        Fixtures.spin_until (() => grid.current_page == 0);
        var mover = ids (arrangement)[0];
        grid.set_page (grid.page_count - 1);
        Fixtures.spin_until (() => grid.current_page == grid.page_count - 1);
        var value = Value (typeof (Slingshot.Home.DragItem));
        value.set_object (new Slingshot.Home.DragItem (mover, false));
        var targets = Fixtures.controllers<Gtk.DropTarget> (grid);
        assert_true (targets[0].drop (value, 1, 1));
        Fixtures.spin_until (() => ids (arrangement)[ids (arrangement).length - 1] == mover);

        // Holding a drag at the side turns the page
        grid.set_page (0);
        Fixtures.spin_until (() => grid.current_page == 0);
        var motion = Fixtures.controllers<Gtk.DropControllerMotion> (view)[0];
        motion.motion (view.get_width () - 1, 10);
        Fixtures.spin_until (() => grid.current_page == 1);
        motion.leave ();

        // The window covers the wallpaper, so it opens the wallpaper's settings
        Fixtures.forget_calls ();
        view.activate_action_variant ("home.open-uri", new Variant.string ("settings://display"));
        Fixtures.spin_until (() => Fixtures.ran ("settings:settings://display"));

        // Badges reach the Home Screen too, and launching from it clears the search
        view.show_search = true;
        var search = (Gtk.SearchEntry) first (view, typeof (Gtk.SearchEntry));
        search.text = "writer";
        var results = first (view, typeof (Slingshot.Widgets.SearchView));
        Fixtures.spin_until (() => Fixtures.shows (results, "Writer"));
        search.activate ();
        Fixtures.spin_until (() => Fixtures.called ("focus 11") && search.text == "");
    }

    // A button that is dropped is freed, although the app it shows lives on
    void test_freed () {
        var app = new Slingshot.Backend.App (new DesktopAppInfo ("paint.desktop"));
        var freed = false;
        var button = new Slingshot.Widgets.AppButton (app);
        button.weak_ref (() => freed = true);
        button = null;
        assert_true (freed);
    }

    public void register () {
        var suite = new TestSuite ("views");
        suite.add (new TestCase (
            "freed", Fixtures.case_up, (fixture) => test_freed (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "keyboard", Fixtures.case_up, (fixture) => test_keyboard (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "badges", Fixtures.case_up, (fixture) => test_badges (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "visibility-service", Fixtures.case_up, (fixture) => test_visibility_service (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "indicator", Fixtures.case_up, (fixture) => test_indicator (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "home-screen", Fixtures.case_up, (fixture) => test_home_screen (), Fixtures.case_down
        ));
        TestSuite.get_root ().add_suite ((owned) suite);
    }
}

public static int main (string[] args) {
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }
    Fixtures.set_up ();
    // Stopping the bus at the end closes GLib's shared connections to it, which must not end the program. Held, as a
    // connection made anew would be willing to again
    DBusConnection shared_session;
    DBusConnection shared_system;
    try {
        shared_session = Bus.get_sync (BusType.SESSION);
        shared_session.exit_on_close = false;
        shared_system = Bus.get_sync (BusType.SYSTEM);
        shared_system.exit_on_close = false;
    } catch (IOError e) {
        error ("%s", e.message);
    }
    GLib.Test.init (ref args);
    // Criticals are not fatal here: the whole launcher runs, with some desktop services absent
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR);
    if (!Gtk.init_check ()) {
        Fixtures.tear_down ();
        return 77;
    }
    Fakes.start ();
    Granite.init ();
    // Pages turn at once rather than gliding
    Gtk.Settings.get_default ().gtk_enable_animations = false;

    // First, while nothing has connected to anything yet
    PerfTest.register ();
    SystemTest.register ();
    SearchTest.register ();
    ViewsTest.register ();
    var status = GLib.Test.run ();
    Fixtures.tear_down ();
    return status;
}
