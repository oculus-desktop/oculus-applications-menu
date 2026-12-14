/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Client bindings for oculus-desktop-shell-v1.
 */

namespace OculusDesktop {
    [CCode (cheader_filename = "oculus-desktop-shell-v1-client-protocol.h", cname = "struct oculus_desktop_shell_v1", cprefix = "oculus_desktop_shell_v1_", free_function = "oculus_desktop_shell_v1_destroy")]
    public class Shell : Wl.Proxy {
        [CCode (cheader_filename = "oculus-desktop-shell-v1-client-protocol.h", cname = "oculus_desktop_shell_v1_interface")]
        public static Wl.Interface iface;
        public void make_desktop (Wl.Surface surface, string connector);
        public void set_launcher_key (uint32 enabled);
    }
}
