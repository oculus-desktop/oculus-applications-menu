/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* Ranks search results by use. Recording is not this program's job: the window manager records apps as they open. */
namespace Synapse {
    private class ActivityRelevancyBackend: Object, RelevancyBackend {
        private ActivityLog? log;
        private Gee.Map<string, float?> application_popularity = new Gee.HashMap<string, float?> ();
        private Gee.Map<string, float?> uri_popularity = new Gee.HashMap<string, float?> ();
        private uint reload_timeout = 0;

        construct {
            connect_log.begin ();
        }

        private async void connect_log () {
            log = yield ActivityLog.connect_service ();
            if (log != null) {
                log.changed.connect (queue_reload);
                yield reload ();
            }
        }

        private void queue_reload () {
            if (reload_timeout == 0) {
                reload_timeout = Timeout.add_seconds (5, () => {
                    reload_timeout = 0;
                    reload.begin ();
                    return Source.REMOVE;
                });
            }
        }

        private async void reload () {
            if (log == null) {
                return;
            }

            var applications = new Gee.HashMap<string, float?> ();
            yield ActivityLog.load_popularity (log, "application", applications);
            application_popularity = applications;

            var uris = new Gee.HashMap<string, float?> ();
            string[] kinds = { "file", "folder", "webpage" };
            foreach (unowned string kind in kinds) {
                yield ActivityLog.load_popularity (log, kind, uris);
            }
            uri_popularity = uris;
        }

        public float get_application_popularity (string desktop_id) {
            return application_popularity.has_key (desktop_id) ? application_popularity[desktop_id] : 0.0f;
        }

        public float get_uri_popularity (string uri) {
            return uri_popularity.has_key (uri) ? uri_popularity[uri] : 0.0f;
        }

        public void application_launched (AppInfo app_info) {
            queue_reload ();
        }
    }
}
