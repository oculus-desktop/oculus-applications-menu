/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** The window of the Home Screen on one monitor. */
public class Slingshot.Home.HomeWindow : Gtk.Window {
    public HomeView view { get; construct; }
    /** Empty for the primary monitor. */
    public string connector { get; construct; }

    public HomeWindow (HomeView view, string connector) {
        Object (view: view, connector: connector);
    }

    construct {
        title = _("Home Screen");
        decorated = false;
        child = view;

        remove_css_class (Granite.STYLE_CLASS_BACKGROUND);
        add_css_class ("home-screen");

        view.capture_keys (this);

        // The Home Screen is a layer-shell surface on the background layer, over the whole monitor, whatever panels or
        // docks are there (an exclusive zone of -1), and takes the keyboard when the user types into it
        GtkLayerShell.init_for_window (this);
        GtkLayerShell.set_namespace (this, "home-screen");
        GtkLayerShell.set_layer (this, BACKGROUND);
        GtkLayerShell.set_anchor (this, TOP, true);
        GtkLayerShell.set_anchor (this, BOTTOM, true);
        GtkLayerShell.set_anchor (this, LEFT, true);
        GtkLayerShell.set_anchor (this, RIGHT, true);
        GtkLayerShell.set_exclusive_zone (this, -1);
        GtkLayerShell.set_keyboard_mode (this, ON_DEMAND);

        // An empty connector is the primary monitor, which the compositor picks without being told
        if (connector != "") {
            var monitors = Gdk.Display.get_default ().get_monitors ();
            for (uint i = 0; i < monitors.get_n_items (); i++) {
                var candidate = (Gdk.Monitor) monitors.get_item (i);
                if (candidate.connector == connector) {
                    GtkLayerShell.set_monitor (this, candidate);
                    break;
                }
            }
        }

        map.connect (() => DesktopShell.get_default ().make_desktop (this));
    }

    // The grid follows the size of the window
    public override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        view.fit (width, height);
    }
}
