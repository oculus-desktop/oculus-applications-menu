/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** What goes where on the Home Screen, shared by every monitor's view and kept in the settings. */
public class Slingshot.Home.Arrangement : Object {
    public signal void changed ();

    public Backend.AppSystem app_system { get; construct; }
    public GLib.Settings settings { get; construct; }

    private Layout layout = new Layout ();
    private Gee.HashMap<string, Backend.App> apps = new Gee.HashMap<string, Backend.App> ();
    private string[] by_name = {};

    public Arrangement (Backend.AppSystem app_system, GLib.Settings settings) {
        Object (app_system: app_system, settings: settings);
    }

    construct {
        settings.changed["home-layout"].connect (reload);
        settings.changed["home-sort"].connect (on_sort_changed);
        app_system.changed.connect (reload);
        reload ();
    }

    private void on_sort_changed () {
        changed ();
    }

    /** Whether the user's own order is shown, and so can be changed. */
    public bool editable {
        get { return settings.get_string ("home-sort") == "custom"; }
    }

    private void reload () {
        // An arrangement of no apps would forget where the user put them
        if (!app_system.loaded) {
            return;
        }

        apps.clear ();
        by_name = {};
        foreach (var app in app_system.get_apps_by_name ()) {
            apps[app.desktop_id] = app;
            by_name += app.desktop_id;
        }

        layout.load (settings.get_value ("home-layout"));
        if (layout.set_available (by_name)) {
            save (); // Newly installed apps keep the place they were given
        }

        changed ();
    }

    private void save () {
        settings.set_value ("home-layout", layout.save ());
    }

    public Backend.App? get_app (string id) {
        return apps[id];
    }

    public Gee.ArrayList<Layout.Entry> entries () {
        if (editable) {
            return layout.visible ();
        }

        var result = new Gee.ArrayList<Layout.Entry> ();
        foreach (unowned var id in by_name) {
            result.add (new Layout.Entry.app (id));
        }

        return result;
    }

    // Each change saves, and the settings signal then redraws every view
    private void apply (bool did_change) {
        if (did_change) {
            save ();
        }
    }

    public void move (string source, string target, bool after, bool from_folder = false) {
        apply (layout.move (source, target, after, from_folder));
    }

    public void move_to_end (string source, bool from_folder = false) {
        apply (layout.move_to_end (source, from_folder));
    }

    public void combine (string source, string target) {
        apply (layout.combine (source, target, folder_name_for (source, target)));
    }

    public void move_in_folder (string source, string target, bool after) {
        apply (layout.move_in_folder (source, target, after));
    }

    public void move_out (string id) {
        apply (layout.move_out (id));
    }

    public void rename (string id, string name) {
        apply (layout.rename (id, name));
    }

    public void dissolve (string id) {
        apply (layout.dissolve (id));
    }

    // A category both apps are in makes a good first name
    private string folder_name_for (string a, string b) {
        var names = new Gee.ArrayList<string> ();
        names.add_all (app_system.apps.keys);
        names.sort ((first, second) => first.collate (second));

        foreach (var name in names) {
            if (name == _("Other")) {
                continue;
            }

            bool has_a = false, has_b = false;
            foreach (var app in app_system.apps[name]) {
                has_a = has_a || app.desktop_id == a;
                has_b = has_b || app.desktop_id == b;
            }

            if (has_a && has_b) {
                return name;
            }
        }

        return _("Folder");
    }
}
