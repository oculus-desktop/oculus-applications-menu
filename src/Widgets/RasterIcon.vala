/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * Shows an app's icon in a Gtk.Image as pixels.
 *
 * GTK draws an SVG icon as a vector picture, gradients and all, and the first time a graphics driver meets those it
 * builds shaders for them on the main loop: seconds, as the menu opens, on some cards. So the file is read and drawn
 * away from the main loop and what reaches the screen is a plain texture. Symbolic icons stay with GTK, which
 * recolours them.
 */
public class Slingshot.Widgets.RasterIcon : Object {
    // How many files are decoded at once: each may start a sandboxed loader
    private const int DECODERS = 4;

    private static Gee.HashMap<string, Gdk.Texture>? textures = null;
    private static int decoding = 0;
    private static Gee.LinkedList<Waiting>? queue = null;

    private class Waiting {
        public SourceFunc resume;
    }

    // The image keeps this; a load still under way keeps it a little longer, so it must notice the image going
    private WeakRef target;
    private Icon icon;
    // What is wanted now: an answer for anything else came too late
    private string wanted = "";

    public static void show (Gtk.Image image, Icon icon) {
        var shown = image.get_data<RasterIcon> ("raster-icon");
        if (shown == null) {
            var made = new RasterIcon (image);
            shown = made;
            image.set_data<RasterIcon> ("raster-icon", (owned) made);
        }

        shown.icon = icon;
        shown.update ();
    }

    /** The icon the image was last asked to show. */
    public static Icon? of (Gtk.Image image) {
        var shown = image.get_data<RasterIcon> ("raster-icon");
        return shown != null ? shown.icon : image.gicon;
    }

    private RasterIcon (Gtk.Image image) {
        target = WeakRef (image);
        // Methods, so that the connections go when this does
        image.notify["scale-factor"].connect (update);
        Gtk.IconTheme.get_for_display (image.get_display ()).changed.connect (on_theme_changed);
    }

    private void on_theme_changed () {
        if (textures != null) {
            textures.clear ();
        }

        update ();
    }

    private void update () {
        var image = (Gtk.Image?) target.get ();
        if (image == null) {
            return;
        }

        var found = Gtk.IconTheme.get_for_display (image.get_display ()).lookup_by_gicon (
            icon, image.pixel_size, image.scale_factor, image.get_direction (), 0
        );
        var file = found != null ? found.file : null;
        var name = file != null ? file.get_basename () : "";
        if (!name.has_suffix (".svg") || name.has_suffix ("-symbolic.svg")) {
            wanted = "";
            image.gicon = icon;
            return;
        }

        var pixels = image.pixel_size * image.scale_factor;
        wanted = "%s@%d".printf (file.get_uri (), pixels);
        if (textures != null && textures.has_key (wanted)) {
            image.paintable = textures[wanted];
            return;
        }

        load.begin (file, pixels, wanted);
    }

    private async void load (File file, int pixels, string key) {
        if (textures == null) {
            textures = new Gee.HashMap<string, Gdk.Texture> ();
            queue = new Gee.LinkedList<Waiting> ();
        }

        while (decoding >= DECODERS) {
            var waiting = new Waiting ();
            waiting.resume = load.callback;
            queue.offer (waiting);
            yield;
        }

        decoding++;
        var texture = textures[key];
        if (texture == null) {
            try {
                // All of it first: decoders want the whole picture, and a slow disk hands it over in pieces
                uint8[] contents;
                yield file.load_contents_async (null, out contents, null);
                var pixbuf = yield new Gdk.Pixbuf.from_stream_at_scale_async (
                    new MemoryInputStream.from_data (contents), pixels, pixels, true
                );
                texture = to_texture (pixbuf);
                textures[key] = texture;
            } catch (Error e) {
                warning ("Couldn't read the icon %s: %s", file.get_uri (), e.message);
            }
        }

        decoding--;
        var next = queue.poll ();
        if (next != null) {
            Idle.add ((owned) next.resume);
        }

        // The image may be gone, or want something else by now
        var image = (Gtk.Image?) target.get ();
        if (image != null && key == wanted) {
            if (texture != null) {
                image.paintable = texture;
            } else {
                image.gicon = icon;
            }
        }
    }

    // With the alpha multiplied in here, the graphics driver needs no shader of its own for doing so
    private static Gdk.Texture to_texture (Gdk.Pixbuf pixbuf) {
        if (!pixbuf.has_alpha) {
            return Gdk.Texture.for_pixbuf (pixbuf);
        }

        var width = pixbuf.width;
        var height = pixbuf.height;
        var from_stride = pixbuf.rowstride;
        unowned uint8[] from = pixbuf.get_pixels ();
        var to = new uint8[width * height * 4];
        for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
                var i = y * from_stride + x * 4;
                var o = (y * width + x) * 4;
                uint alpha = from[i + 3];
                for (var c = 0; c < 3; c++) {
                    to[o + c] = (uint8) ((from[i + c] * alpha + 127) / 255);
                }
                to[o + 3] = (uint8) alpha;
            }
        }

        return new Gdk.MemoryTexture (
            width, height, Gdk.MemoryFormat.R8G8B8A8_PREMULTIPLIED, new Bytes.take ((owned) to), width * 4
        );
    }
}
