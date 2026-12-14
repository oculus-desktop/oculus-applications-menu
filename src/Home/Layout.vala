/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * The order of the apps and folders on the Home Screen.
 *
 * It is one list, which the grid cuts into pages to suit the monitor. Until something is arranged it is just
 * the apps by name. An app that is missing for a while keeps its place.
 */
public class Slingshot.Home.Layout : Object {
    /** One place on the Home Screen: an app, or a folder of apps. */
    public class Entry {
        /** Empty for an app. */
        public string name = "";
        public Gee.ArrayList<string> ids = new Gee.ArrayList<string> ();

        public bool is_folder {
            get { return name != ""; }
        }

        public Entry.app (string id) {
            ids.add (id);
        }

        public Entry.folder (string name) {
            this.name = name;
        }
    }

    public const string FORMAT = "a(sas)";

    private Gee.ArrayList<Entry> entries = new Gee.ArrayList<Entry> ();
    private string[] available = {};
    private Gee.HashSet<string> installed = new Gee.HashSet<string> ();

    /** Whether the user has arranged anything, so there is something worth saving. */
    public bool customized { get; private set; default = false; }

    /** Takes what was saved. */
    public void load (Variant saved) {
        entries.clear ();
        var seen = new Gee.HashSet<string> ();

        var iter = saved.iterator ();
        Variant item;
        while ((item = iter.next_value ()) != null) {
            string name;
            string[] ids;
            item.get_child (0, "s", out name);
            ids = item.get_child_value (1).dup_strv ();

            var entry = new Entry.folder (name);
            foreach (unowned var id in ids) {
                if (seen.add (id)) {
                    entry.ids.add (id);
                }
            }

            if (!entry.ids.is_empty) {
                entries.add (entry);
            }
        }

        customized = !entries.is_empty;
        append_new ();
    }

    public Variant save () {
        var builder = new VariantBuilder (new VariantType (FORMAT));
        foreach (var entry in entries) {
            builder.open (new VariantType ("(sas)"));
            builder.add ("s", entry.name);
            builder.open (new VariantType ("as"));
            foreach (var id in entry.ids) {
                builder.add ("s", id);
            }

            builder.close ();
            builder.close ();
        }

        return builder.end ();
    }

    /**
     * Says which apps are installed, in name order.
     * Returns true if that added a place to an arranged layout, which should then be saved.
     */
    public bool set_available (string[] ids) {
        available = ids;
        installed.clear ();
        foreach (unowned var id in ids) {
            installed.add (id);
        }

        return append_new () && customized;
    }

    // Apps the layout doesn't know go to the end; before anything is arranged that means all of them, by name
    private bool append_new () {
        if (!customized) {
            entries.clear ();
        }

        var known = new Gee.HashSet<string> ();
        foreach (var entry in entries) {
            known.add_all (entry.ids);
        }

        var added = false;
        foreach (unowned var id in available) {
            if (!known.contains (id)) {
                entries.add (new Entry.app (id));
                added = true;
            }
        }

        return added;
    }

    /** The places to draw, leaving out what isn't installed. The entries returned are copies. */
    public Gee.ArrayList<Entry> visible () {
        var result = new Gee.ArrayList<Entry> ();
        foreach (var entry in entries) {
            var shown = new Entry.folder (entry.name);
            foreach (var id in entry.ids) {
                if (installed.contains (id)) {
                    shown.ids.add (id);
                }
            }

            if (!shown.ids.is_empty) {
                result.add (shown);
            }
        }

        return result;
    }

    // Places are named by the first app in them that is installed, which stays right however the list moves
    private int find (string id) {
        for (int i = 0; i < entries.size; i++) {
            if (id in entries[i].ids) {
                return i;
            }
        }

        return -1;
    }

    // Takes an app out of wherever it is, removing a place left empty
    private bool remove (string id) {
        var index = find (id);
        if (index < 0) {
            return false;
        }

        entries[index].ids.remove (id);
        if (entries[index].ids.is_empty) {
            entries.remove_at (index);
        }

        return true;
    }

    /**
     * Moves the place holding `source` to just before or after the place holding `target`.
     * A folder moves whole; an app dragged out of a folder by `from_folder` moves alone.
     */
    public bool move (string source, string target, bool after, bool from_folder = false) {
        var source_index = find (source);
        var target_index = find (target);
        if (source_index < 0 || target_index < 0 || source == target) {
            return false;
        }

        Entry moved;
        if (from_folder) {
            if (!remove (source)) {
                return false;
            }

            moved = new Entry.app (source);
        } else {
            if (source_index == target_index) {
                return false;
            }

            moved = entries.remove_at (source_index);
        }

        target_index = find (target);
        entries.insert (after ? target_index + 1 : target_index, moved);
        customized = true;
        return true;
    }

    /** Moves an app, or a whole folder, to the end. */
    public bool move_to_end (string source, bool from_folder = false) {
        var index = find (source);
        if (index < 0) {
            return false;
        }

        if (from_folder) {
            remove (source);
            entries.add (new Entry.app (source));
        } else {
            entries.add (entries.remove_at (index));
        }

        customized = true;
        return true;
    }

    /**
     * Puts an app in the folder holding `target`. If `target` is an app on its own, the two become a new
     * folder called `new_name`. The source is one app: folders don't go inside folders.
     */
    public bool combine (string source, string target, string new_name) {
        var target_index = find (target);
        if (target_index < 0 || find (source) < 0 || source in entries[target_index].ids) {
            return false;
        }

        var folder = entries[target_index];
        remove (source);
        if (!folder.is_folder) {
            folder.name = new_name;
        }

        folder.ids.add (source);
        customized = true;
        return true;
    }

    /** Reorders two apps inside one folder. */
    public bool move_in_folder (string source, string target, bool after) {
        var index = find (source);
        if (index < 0 || index != find (target) || source == target) {
            return false;
        }

        var ids = entries[index].ids;
        ids.remove (source);
        var position = ids.index_of (target);
        ids.insert (after ? position + 1 : position, source);
        customized = true;
        return true;
    }

    /** Takes an app out of its folder and puts it just after the folder. */
    public bool move_out (string id) {
        var index = find (id);
        if (index < 0 || !entries[index].is_folder) {
            return false;
        }

        var folder = entries[index];
        folder.ids.remove (id);
        if (folder.ids.is_empty) {
            entries[index] = new Entry.app (id);
        } else {
            entries.insert (index + 1, new Entry.app (id));
        }

        customized = true;
        return true;
    }

    /** Renames the folder holding `id`. An empty name is ignored. */
    public bool rename (string id, string name) {
        var index = find (id);
        var stripped = name.strip ();
        if (index < 0 || !entries[index].is_folder || stripped == "" || entries[index].name == stripped) {
            return false;
        }

        entries[index].name = stripped;
        customized = true;
        return true;
    }

    /** Replaces a folder with its apps. */
    public bool dissolve (string id) {
        var index = find (id);
        if (index < 0 || !entries[index].is_folder) {
            return false;
        }

        var folder = entries.remove_at (index);
        foreach (var app_id in folder.ids) {
            entries.insert (index++, new Entry.app (app_id));
        }

        customized = true;
        return true;
    }
}
