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

        map.connect (() => DesktopShell.get_default ().make_desktop (this, connector));

        // GTK keeps a window no bigger than the screen minus the panel unless that's its minimum size,
        // so take the size of whichever monitor Gala has put it on
        ((Gtk.Widget) this).realize.connect (() => get_surface ().enter_monitor.connect (fill_monitor));
    }

    private Gdk.Monitor? monitor = null;
    private ulong geometry_id = 0;

    private void fill_monitor (Gdk.Monitor new_monitor) {
        if (connector != "" && new_monitor.connector != connector) {
            return;
        }

        if (geometry_id != 0) {
            monitor.disconnect (geometry_id);
        }

        monitor = new_monitor;
        geometry_id = monitor.notify["geometry"].connect (() => fill_monitor (monitor));
        set_size_request (monitor.geometry.width, monitor.geometry.height);
    }

    // The grid follows the size of the window
    public override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        view.fit (width, height);
    }
}
