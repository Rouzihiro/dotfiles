#!/usr/bin/env python3
import os
import sys
import time
import urllib.parse

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402


def uri_to_local_dir(uri: str) -> str | None:
    parsed = urllib.parse.urlparse(uri)
    if parsed.scheme != "file":
        return None
    path = urllib.parse.unquote(parsed.path)
    if path and os.path.isdir(path):
        return path
    return None


def pick_via_portal(initial_dir: str | None) -> tuple[bool, str | None]:
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        unique_name = bus.get_unique_name()
        if not unique_name:
            return (False, None)
        sender_clean = unique_name.lstrip(":").replace(".", "_")
        token = f"mango_wp_{os.getpid()}_{int(time.time() * 1000)}"
        req_path = f"/org/freedesktop/portal/desktop/request/{sender_clean}/{token}"

        loop = GLib.MainLoop()
        result: dict[str, str | None] = {"path": None}

        def on_response(_conn, _sender, _obj_path, _iface, _sig, params, *_extra):
            try:
                response, res_dict = params.unpack()
                if response == 0:
                    uris = res_dict.get("uris") or []
                    if uris:
                        result["path"] = uri_to_local_dir(uris[0])
            finally:
                if loop.is_running():
                    loop.quit()

        sub_id = bus.signal_subscribe(
            "org.freedesktop.portal.Desktop",
            "org.freedesktop.portal.Request",
            "Response",
            req_path,
            None,
            Gio.DBusSignalFlags.NO_MATCH_RULE,
            on_response,
            None,
        )

        options: dict[str, GLib.Variant] = {
            "handle_token": GLib.Variant("s", token),
            "directory": GLib.Variant("b", True),
            "modal": GLib.Variant("b", True),
            "accept_label": GLib.Variant("s", "Select"),
        }
        if initial_dir and os.path.isdir(initial_dir):
            options["current_folder"] = GLib.Variant.new_bytestring(os.fsencode(initial_dir))

        try:
            call_args = GLib.Variant(
                "(ssa{sv})",
                ("", "Choose Wallpaper Folder", options),
            )
            ret = bus.call_sync(
                "org.freedesktop.portal.Desktop",
                "/org/freedesktop/portal/desktop",
                "org.freedesktop.portal.FileChooser",
                "OpenFile",
                call_args,
                GLib.VariantType("(o)"),
                Gio.DBusCallFlags.NONE,
                10000,
                None,
            )
            returned_path = ret.unpack()[0]
            if returned_path != req_path:
                bus.signal_unsubscribe(sub_id)
                sub_id = bus.signal_subscribe(
                    "org.freedesktop.portal.Desktop",
                    "org.freedesktop.portal.Request",
                    "Response",
                    returned_path,
                    None,
                    Gio.DBusSignalFlags.NO_MATCH_RULE,
                    on_response,
                    None,
                )
            loop.run()
            return (True, result["path"])
        finally:
            bus.signal_unsubscribe(sub_id)
    except Exception:
        return (False, None)


def pick_via_gtk4(initial_dir: str | None) -> str | None:
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gtk  # noqa: E402

    picked: dict[str, str | None] = {"path": None}
    app = Gtk.Application(flags=Gio.ApplicationFlags.NON_UNIQUE)

    def on_activate(gtk_app):
        dlg = Gtk.FileDialog()
        dlg.set_title("Choose Wallpaper Folder")
        dlg.set_accept_label("Select")
        if initial_dir and os.path.isdir(initial_dir):
            dlg.set_initial_folder(Gio.File.new_for_path(initial_dir))

        def on_done(dialog, res):
            try:
                folder = dialog.select_folder_finish(res)
                if folder is not None:
                    p = folder.get_path()
                    if p and os.path.isdir(p):
                        picked["path"] = p
            except Exception:
                pass
            finally:
                gtk_app.quit()

        gtk_app.hold()
        dlg.select_folder(None, None, on_done)

    app.connect("activate", on_activate)
    app.run(None)
    return picked["path"]


def main() -> int:
    initial_dir = sys.argv[1] if len(sys.argv) > 1 else None
    ok, path = pick_via_portal(initial_dir)
    if not ok:
        path = pick_via_gtk4(initial_dir)
    if path:
        print(path)
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
