/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** The oculus-desktop-shell-v1 global of the compositor. */
public class Slingshot.Home.DesktopShell : Object {
    private static OculusDesktop.Shell? shell = null;
    private static DesktopShell? instance = null;
    private static bool looked_up = false;

    /** Null when the compositor can't draw on the desktop. */
    public static unowned DesktopShell? get_default () {
        if (!looked_up) {
            looked_up = true;

            var display = Gdk.Display.get_default () as Gdk.Wayland.Display;
            if (display != null) {
                lookup_global (display.get_wl_display ());
            }

            if (shell != null) {
                instance = new DesktopShell ();
            }
        }

        return instance;
    }

    // Vala gives libwayland a temporary copy of the listener, so the registry must not outlive this call:
    // a later monitor being added or removed would otherwise crash the panel
    private static void lookup_global (Wl.Display wl_display) {
        var registry = wl_display.get_registry ();
        Wl.RegistryListener listener = { handle_global, handle_global_remove };
        registry.add_listener (listener, null);
        wl_display.roundtrip ();
    }

    private static void handle_global (void* data, Wl.Registry registry, uint32 name, string @interface, uint32 version) {
        if (@interface == "oculus_desktop_shell_v1") {
            shell = registry.bind<OculusDesktop.Shell> (name, ref OculusDesktop.Shell.iface, uint32.min (version, 2));
        }
    }

    private static void handle_global_remove (void* data, Wl.Registry registry, uint32 name) {
        // libwayland calls every member of the listener, so there has to be one
    }

    /** Tells the shell that a mapped layer-shell window is the desktop of its monitor. */
    public void make_desktop (Gtk.Window window) {
        var surface = window.get_surface () as Gdk.Wayland.Surface;
        if (surface != null && shell.get_version () >= 2) {
            shell.get_surface_extras (surface.get_wl_surface ()).make_desktop ();
        }
    }

    public void set_launcher_key (bool enabled) {
        shell.set_launcher_key (enabled ? 1 : 0);
        ((Gdk.Wayland.Display) Gdk.Display.get_default ()).get_wl_display ().flush ();
    }
}
