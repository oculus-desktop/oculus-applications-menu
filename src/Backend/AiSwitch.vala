/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * The global per-user AI switch (Settings, AI). While it is off, launchers whose desktop file says
 * X-Oculus-RequiresAI=true are left out, so the menu shows no trace of them. A missing schema counts as on.
 */
namespace AiSwitch {
    private GLib.Settings? settings = null;
    private bool looked = false;

    public bool enabled () {
        if (!looked) {
            looked = true;
            var source = SettingsSchemaSource.get_default ();
            if (source != null && source.lookup ("com.oculusdesktop.ai", true) != null) {
                settings = new GLib.Settings ("com.oculusdesktop.ai");
            }
        }
        return settings == null || settings.get_boolean ("enabled");
    }

    public bool hides (GLib.DesktopAppInfo app) {
        return app.has_key ("X-Oculus-RequiresAI") && app.get_boolean ("X-Oculus-RequiresAI") && !enabled ();
    }
}
