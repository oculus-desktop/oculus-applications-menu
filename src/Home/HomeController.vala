/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** Opens and closes the Home Screen windows as the settings and monitors say. */
public class Slingshot.Home.HomeController : Object {
    private GLib.Settings settings;
    private Backend.AppSystem? app_system = null;
    private Arrangement? arrangement = null;
    private Gee.HashSet<Gdk.Monitor> waiting_for_name = new Gee.HashSet<Gdk.Monitor> ();
    private Gee.HashMap<string, HomeWindow> windows = new Gee.HashMap<string, HomeWindow> ();

    public HomeController (GLib.Settings settings) {
        this.settings = settings;
        settings.changed.connect ((key) => {
            // The arrangement redraws itself; the windows needn't be presented again
            if (key != "home-layout" && key != "home-sort") {
                update ();
            }
        });
        Gdk.Display.get_default ().get_monitors ().items_changed.connect (() => update ());
        update ();
    }

    /** Whether the Home Screen is turned on and the compositor can draw it. */
    public static bool is_enabled (GLib.Settings settings) {
        return settings.get_string ("launcher-style") == "home-screen" && DesktopShell.get_default () != null;
    }

    private void update () {
        var enabled = is_enabled (settings);

        unowned var shell = DesktopShell.get_default ();
        if (shell == null) {
            return;
        }

        string[] wanted = {};
        if (enabled) {
            if (settings.get_string ("home-monitors") == "all") {
                var monitors = Gdk.Display.get_default ().get_monitors ();
                for (uint i = 0; i < monitors.get_n_items (); i++) {
                    var monitor = (Gdk.Monitor) monitors.get_item (i);
                    if (monitor.connector != null) {
                        wanted += monitor.connector;
                    } else if (!waiting_for_name.contains (monitor)) {
                        // A monitor that was just plugged in can be listed before GTK knows its name
                        waiting_for_name.add (monitor);
                        monitor.notify["connector"].connect (() => update ());
                    }
                }
            } else {
                wanted += "";
            }
        }

        foreach (var connector in windows.keys.to_array ()) {
            if (!(connector in wanted)) {
                HomeWindow window;
                windows.unset (connector, out window);
                Unity.get_default ().remove_client (window.view);
                window.destroy ();
            }
        }

        if (enabled) {
            load_style ();

            if (app_system == null) {
                app_system = Backend.AppSystem.get_default ();
                arrangement = new Arrangement (app_system, settings);
            }

            foreach (unowned var connector in wanted) {
                if (!windows.has_key (connector)) {
                    var view = new HomeView (arrangement);
                    Unity.get_default ().add_client (view);
                    windows[connector] = new HomeWindow (view, connector);
                }
            }

            foreach (var window in windows.values) {
                window.view.icon_size = settings.get_int ("home-icon-size");
                window.view.show_search = settings.get_boolean ("home-show-search");

                if (settings.get_boolean ("home-dim-wallpaper")) {
                    window.add_css_class ("dim");
                } else {
                    window.remove_css_class ("dim");
                }

                window.present ();
            }
        }

        shell.set_launcher_key (enabled && settings.get_string ("home-super-action") == "home");
    }

    private static bool style_loaded = false;

    private static void load_style () {
        if (style_loaded) {
            return;
        }

        style_loaded = true;

        var provider = new Gtk.CssProvider ();
        provider.load_from_resource ("/io/elementary/desktop/wingpanel/applications-menu/Home.css");
        Gtk.StyleContext.add_provider_for_display (
            Gdk.Display.get_default (), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        );
    }
}
