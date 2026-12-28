/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** A folder on the Home Screen: a small picture of what's in it. */
public class Slingshot.Home.FolderButton : Gtk.Button {
    private Gee.ArrayList<Backend.App> apps;
    private Gtk.Label badge;

    public FolderButton (string name, Gee.ArrayList<Backend.App> apps, int icon_size) {
        has_frame = false;
        add_css_class ("home-app");
        add_css_class ("home-folder");
        this.apps = apps;

        var icons = new Gtk.Grid () {
            halign = CENTER,
            valign = CENTER,
            row_homogeneous = true,
            column_homogeneous = true,
            row_spacing = icon_size / 24,
            column_spacing = icon_size / 24
        };

        var small = icon_size / 4;
        for (int i = 0; i < 9; i++) {
            // Empty places too, so a few icons sit where the first few of many would
            var image = new Gtk.Image () {
                pixel_size = small
            };
            if (i < apps.size) {
                Widgets.RasterIcon.show (image, apps[i].icon);
            }

            icons.attach (image, i % 3, i / 3);
        }

        var tile = new Gtk.Box (VERTICAL, 0) {
            width_request = icon_size,
            height_request = icon_size
        };
        tile.add_css_class ("home-folder-tile");
        icons.hexpand = true;
        icons.vexpand = true;
        tile.append (icons);

        badge = new Gtk.Label ("") {
            halign = END,
            valign = START,
            visible = false
        };
        badge.add_css_class (Granite.STYLE_CLASS_BADGE);

        var overlay = new Gtk.Overlay () {
            child = tile,
            halign = CENTER,
            vexpand = false,
            margin_top = 9,
            margin_start = 6,
            margin_end = 6
        };
        overlay.add_overlay (badge);

        var label = new Gtk.Label (name) {
            halign = CENTER,
            ellipsize = END,
            justify = CENTER,
            max_width_chars = 16,
            width_chars = 16
        };

        var box = new Gtk.Box (VERTICAL, 6) {
            halign = CENTER,
            hexpand = true,
            vexpand = true
        };
        box.append (overlay);
        box.append (label);
        child = box;

        foreach (var app in apps) {
            app.notify["current-count"].connect (update_badge);
            app.notify["count-visible"].connect (update_badge);
        }

        update_badge ();
    }

    // The folder stands for everything waiting inside it
    private void update_badge () {
        int64 count = 0;
        foreach (var app in apps) {
            if (app.count_visible) {
                count += app.current_count;
            }
        }

        badge.label = count > 999 ? "999+" : count.to_string ();
        badge.visible = count > 0;
    }
}
