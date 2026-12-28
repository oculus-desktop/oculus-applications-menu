/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * The installed apps, read once, off the main loop, for everything that lists them: the menu, the Home Screen and
 * the search. They are read again only after something changed and somebody asks.
 */
public class Slingshot.Backend.AppIndex : Object {
    /** What is installed may have changed. */
    public signal void changed ();
    private signal void read ();

    /** How often the desktop files were read. */
    public uint load_count { get; private set; default = 0; }

    private static AppIndex? instance = null;
    public static unowned AppIndex get_default () {
        if (instance == null) {
            instance = new AppIndex ();
        }

        return instance;
    }

    private Gee.List<DesktopAppInfo> apps = new Gee.ArrayList<DesktopAppInfo> ();
    private Gee.Map<string, DesktopAppInfo> by_id = new Gee.HashMap<string, DesktopAppInfo> ();
    private bool stale = true;
    private bool reading = false;
    private AppInfoMonitor monitor;

    private AppIndex () {}

    construct {
        monitor = AppInfoMonitor.@get ();
        monitor.changed.connect (invalidate);
    }

    public void invalidate () {
        stale = true;
        changed ();
    }

    public async Gee.List<DesktopAppInfo> load () {
        while (stale || reading) {
            if (reading) {
                var handler = read.connect (() => load.callback ());
                yield;
                disconnect (handler);
                continue;
            }

            reading = true;
            stale = false;

            var found = new Gee.ArrayList<DesktopAppInfo> ();
            SourceFunc resume = load.callback;
            var thread = new Thread<void> ("installed-apps", () => {
                foreach (var app in AppInfo.get_all ()) {
                    unowned var desktop_app = app as DesktopAppInfo;
                    if (desktop_app != null) {
                        found.add (desktop_app);
                    }
                }

                Idle.add ((owned) resume);
            });
            yield;
            thread.join ();

            var ids = new Gee.HashMap<string, DesktopAppInfo> ();
            foreach (var app in found) {
                ids[app.get_id ()] = app;
            }

            apps = found;
            by_id = ids;
            reading = false;
            load_count++;
            read ();
        }

        return apps;
    }

    /** As last read; null when there is no such app, or nothing has been read yet. */
    public DesktopAppInfo? lookup (string id) {
        return by_id[id];
    }
}
