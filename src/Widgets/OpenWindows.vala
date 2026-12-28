/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * A row of the windows that are open, shown above the apps when nothing has been typed yet, so the launcher can
 * also be used to jump to a window. Hidden when Gala can't list windows or there are none.
 */
public class Slingshot.Widgets.OpenWindows : Gtk.Box {
    private const int MAX_WINDOWS = 12;

    /** Emitted after a window was chosen, so the launcher can close. */
    public signal void window_chosen ();

    /** Whether the row is showing. */
    public bool reveal_child {
        get { return revealer.reveal_child; }
        set {
            wanted = value;
            revealer.reveal_child = value;
        }
    }

    /* Whether the row is to be seen once Gala has answered */
    private bool wanted = true;

    private Gtk.Revealer revealer;
    private Gtk.Box box;
    // What the row was last made from
    private string shown_state = "";

    private class WindowButton : Gtk.Button {
        public uint64 uid;
    }

    construct {
        revealer = new Gtk.Revealer () {
            transition_type = SLIDE_DOWN
        };

        box = new Gtk.Box (HORIZONTAL, 6) {
            margin_start = 12,
            margin_end = 12,
            margin_bottom = 6
        };

        var scrolled = new Gtk.ScrolledWindow () {
            child = box,
            hscrollbar_policy = AUTOMATIC,
            vscrollbar_policy = NEVER,
            propagate_natural_height = true,
            hexpand = true
        };

        revealer.child = scrolled;
        append (revealer);
    }

    /** Asks Gala which windows are open and rebuilds the row. */
    public void refresh () {
        wanted = true;
        update.begin ();
    }

    private async void update () {
        Synapse.GalaWindow[] windows;
        int active_workspace = -1;
        try {
            var gala = yield Synapse.WindowsPlugin.gala ();
            windows = yield gala.get_windows ();
            active_workspace = yield gala.get_active_workspace ();
        } catch (Error e) {
            debug ("No window list from Gala: %s", e.message);
            revealer.reveal_child = false;
            return;
        }

        var installed = Slingshot.Backend.AppIndex.get_default ();
        yield installed.load ();

        var state = new StringBuilder (active_workspace.to_string ());
        foreach (var window in windows) {
            var properties = new VariantDict ();
            foreach (var key in new string[] { "title", "app-id", "on-all-workspaces", "workspace-index" }) {
                if (window.properties.contains (key)) {
                    properties.insert_value (key, window.properties[key]);
                }
            }

            state.append_printf ("|%llu %s", window.uid, properties.end ().print (false));
        }

        if (state.str == shown_state) {
            revealer.reveal_child = wanted && box.get_first_child () != null;
            return;
        }

        shown_state = state.str;

        var child = box.get_first_child ();
        while (child != null) {
            var next = child.get_next_sibling ();
            box.remove (child);
            child = next;
        }

        int shown = 0;
        foreach (var window in windows) {
            if (shown >= MAX_WINDOWS) {
                break;
            }

            var properties = window.properties;
            string title = properties.contains ("title") ? properties["title"].get_string () : "";
            string app_id = properties.contains ("app-id") ? properties["app-id"].get_string () : "";

            string app_name = app_id;
            GLib.Icon icon = new ThemedIcon ("application-x-executable");
            var info = installed.lookup (app_id.has_suffix (".desktop") ? app_id : app_id + ".desktop");
            if (info != null) {
                app_name = info.get_display_name ();
                if (info.get_icon () != null) {
                    icon = info.get_icon ();
                }
            }

            string label = title != "" ? title : app_name;
            string tooltip = app_name;
            bool all_workspaces = properties.contains ("on-all-workspaces") && properties["on-all-workspaces"].get_boolean ();
            if (!all_workspaces && properties.contains ("workspace-index")) {
                int index = properties["workspace-index"].get_int32 ();
                if (index != active_workspace) {
                    tooltip = _("%s — Workspace %d").printf (app_name, index + 1);
                }
            }

            var name_label = new Gtk.Label (label) {
                ellipsize = END,
                max_width_chars = 22
            };

            var content = new Gtk.Box (HORIZONTAL, 6);
            var image = new Gtk.Image () { pixel_size = 24 };
                RasterIcon.show (image, icon);
                content.append (image);
            content.append (name_label);

            var button = new WindowButton () {
                child = content,
                tooltip_text = tooltip,
                uid = window.uid
            };
            button.clicked.connect (on_window_clicked);

            box.append (button);
            shown++;
        }

        revealer.reveal_child = wanted && shown > 0;
    }

    private void on_window_clicked (Gtk.Button button) {
        focus.begin (((WindowButton) button).uid);
        window_chosen ();
    }

    /** Shows the row again, after a search, if there is anything in it. */
    public void show_if_any () {
        wanted = true;
        revealer.reveal_child = box.get_first_child () != null;
    }

    private async void focus (uint64 uid) {
        try {
            var gala = yield Synapse.WindowsPlugin.gala ();
            yield gala.focus_window (uid);
        } catch (Error e) {
            warning ("Couldn't focus window: %s", e.message);
        }
    }
}
