/** What the launcher's widgets sit in when it isn't the panel popover. */
public interface Slingshot.LauncherHost : Gtk.Widget {
    /** Something was launched or chosen: clear up. */
    public abstract void dismiss ();
}

namespace Slingshot.Utils {
    /** Closes the launcher that the widget is part of. */
    public void dismiss_launcher (Gtk.Widget widget) {
        var popover = (Gtk.Popover?) widget.get_ancestor (typeof (Gtk.Popover));
        if (popover != null) {
            popover.popdown ();
            return;
        }

        var host = (LauncherHost?) widget.get_ancestor (typeof (LauncherHost));
        if (host != null) {
            host.dismiss ();
        }
    }

    /** What a dragged item offers: its address as text and, for an app, its launcher as a file, which the Dock takes. */
    public Gdk.ContentProvider[] drag_content (string uri) {
        Gdk.ContentProvider[] content = {};

        var path = File.new_for_uri (uri).get_path ();
        if (path != null && path.has_suffix (".desktop")) {
            content += new Gdk.ContentProvider.for_value (File.new_for_path (path));
        }

        content += new Gdk.ContentProvider.for_value (uri);
        return content;
    }

    public void menu_popup_on_keypress (Gtk.Popover popover) {
        popover.halign = END;
        popover.set_pointing_to (Gdk.Rectangle () {
            x = (int) popover.parent.get_width (),
            y = (int) popover.parent.get_height () / 2
        });
        popover.popup ();
    }

    /* For a popover's "closed": a closure holding the popover would keep it for good */
    public void unparent_once_closed (Gtk.Popover popover) {
        // Later: the item that closed it still has to run its action
        Idle.add (() => {
            popover.unparent ();
            return Source.REMOVE;
        });
    }

    public void menu_popup_at_pointer (Gtk.Popover popover, double x, double y) {
        var rect = Gdk.Rectangle () {
            x = (int) x,
            y = (int) y
        };
        popover.pointing_to = rect;
        popover.popup ();
    }
}
