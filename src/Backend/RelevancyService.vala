/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2011-2012 Slingshot Developers
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* Which apps were opened most, for the order in the menu */
public class Slingshot.Backend.RelevancyService : Object {
    private Synapse.ActivityLog? log;
    private Gee.Map<string, float?> app_popularity = new Gee.HashMap<string, float?> ();
    private uint reload_timeout = 0;

    public signal void update_complete ();

    construct {
        connect_log.begin ();
    }

    private async void connect_log () {
        log = yield Synapse.ActivityLog.connect_service ();
        if (log != null) {
            log.changed.connect (queue_reload);
            refresh_popularity ();
        }
    }

    private void queue_reload () {
        if (reload_timeout == 0) {
            reload_timeout = Timeout.add_seconds (5, () => {
                reload_timeout = 0;
                refresh_popularity ();
                return Source.REMOVE;
            });
        }
    }

    public void refresh_popularity () {
        load.begin ();
    }

    private async void load () {
        if (log == null) {
            return;
        }
        var popularity = new Gee.HashMap<string, float?> ();
        yield Synapse.ActivityLog.load_popularity (log, "application", popularity);
        app_popularity = popularity;
        update_complete ();
    }

    public float get_app_popularity (string desktop_id) {
        var id = "application://" + desktop_id;
        return app_popularity.has_key (id) ? app_popularity[id] : 0.0f;
    }
}
