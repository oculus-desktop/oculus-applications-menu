/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2019-2025 elementary, Inc. (https://elementary.io)
 */

public class Slingshot.AppListRow : Gtk.ListBoxRow {
    public Backend.App app { get; construct; }
    public string app_id { get; construct; }
    public string desktop_path { get; construct; }

    public AppListRow (Backend.App app) {
        Object (
            app: app,
            app_id: app.desktop_id,
            desktop_path: app.desktop_path
        );
    }

    class construct {
        set_css_name ("modelbutton");
    }

    construct {
        var image = new Gtk.Image () {
            pixel_size = 32
        };
        Widgets.RasterIcon.show (image, app.icon);

        var name_label = new Gtk.Label (app.name) {
            ellipsize = END,
            xalign = 0
        };

        tooltip_text = app.comment;

        var box = new Gtk.Box (HORIZONTAL, 12);
        box.append (image);
        box.append (name_label);

        child = box;
    }

    public void launch () {
        try {
            app.app_info.launch (null, null);
        } catch (Error error) {
            critical (error.message);
        }
    }
}
