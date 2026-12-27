/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** An app or folder being dragged on the Home Screen. */
public class Slingshot.Home.DragItem : Object {
    /** The app, or the first app of the folder. */
    public string id { get; construct; }
    public bool is_folder { get; construct; }
    /** Dragged out of an open folder. */
    public bool from_folder { get; construct; }

    public DragItem (string id, bool is_folder, bool from_folder = false) {
        Object (id: id, is_folder: is_folder, from_folder: from_folder);
    }

    /** What a drop on a tile would do. */
    public enum Zone {
        BEFORE,
        INTO,
        AFTER
    }

    private const string[] ZONE_CLASSES = { "drop-before", "drop-into", "drop-after" };

    /**
     * Lets items be dropped on a tile. `zone_at` says what a drop at a point would do, or returns false to
     * refuse it; the tile is drawn to match.
     */
    public static void add_target (Gtk.Widget tile, owned ZoneFunc zone_at, owned DropFunc dropped) {
        var target = new Gtk.DropTarget (typeof (DragItem), COPY) {
            preload = true
        };

        // The closures belong to the tile through its target: holding either would keep both for good
        unowned var own = tile;
        unowned var own_target = target;

        Zone zone = INTO;
        bool accepted = false;

        own_target.motion.connect ((x, y) => {
            clear_zone (own);
            unowned var value = own_target.get_value ();
            accepted = value != null && zone_at ((DragItem) value.get_object (), x, out zone);
            if (!accepted) {
                return 0;
            }

            own.add_css_class (ZONE_CLASSES[zone]);
            return Gdk.DragAction.COPY;
        });
        own_target.leave.connect (() => clear_zone (own));
        own_target.drop.connect ((value, x, y) => {
            clear_zone (own);
            var item = (DragItem) value.get_object ();
            if (!zone_at (item, x, out zone)) {
                return false;
            }

            // The drop redraws the grid, which mustn't happen while GTK is still delivering it
            var chosen = zone;
            Idle.add (() => {
                dropped (item, chosen);
                return Source.REMOVE;
            });

            return true;
        });

        tile.add_controller (target);
    }

    public delegate bool ZoneFunc (DragItem item, double x, out Zone zone);
    public delegate void DropFunc (DragItem item, Zone zone);

    private static void clear_zone (Gtk.Widget tile) {
        foreach (unowned var name in ZONE_CLASSES) {
            tile.remove_css_class (name);
        }
    }

    /** The part of the tile the point is in: its edges reorder, and its middle, if allowed, combines. */
    public static Zone zone_for (Gtk.Widget tile, double x, bool can_combine) {
        var position = x / tile.get_width ();
        if (tile.get_direction () == RTL) {
            position = 1 - position;
        }

        if (can_combine && position > 0.25 && position < 0.75) {
            return INTO;
        }

        return position < 0.5 ? Zone.BEFORE : Zone.AFTER;
    }
}
