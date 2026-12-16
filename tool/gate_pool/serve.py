#!/usr/bin/env python3
"""Static file server for the Gate download host.

Release assets live under ``/files/`` and carry the version in their names, so a
given URL can never change content. Those are served as immutable and public so
the CDN in front of this origin can answer them without touching the VPS, which
is the only way a phone on a slow line can pull a 20 MB APK.

The VPN Gate pool configurations under ``/vpngate/pool/configs/`` are content
addressed -- the file name *is* the SHA-256 of the bytes -- so they are
immutable in the same way and get the same treatment. Everything else --
``latest.json``, ``servers.json``, ``countries.json``, notes, health -- stays
``no-store``: those names are stable while their content changes, and a stale
copy is worse than a slow one.
"""
import http.server
import os
import socketserver
import sys

ROOT = "/srv/gate-dist"
PORT = 8766

IMMUTABLE_PREFIXES = ("/files/", "/vpngate/pool/configs/")
IMMUTABLE_CACHE = "public, max-age=31536000, immutable"


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def end_headers(self):
        if self._is_immutable_asset():
            self.send_header("Cache-Control", IMMUTABLE_CACHE)
        else:
            self.send_header("Cache-Control", "no-store, max-age=0, must-revalidate")
            self.send_header("Pragma", "no-cache")
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()

    def _is_immutable_asset(self):
        path = self.path.split("?", 1)[0]
        for prefix in IMMUTABLE_PREFIXES:
            if not path.startswith(prefix):
                continue
            # Only a real file directly inside the tree may be cached for a year.
            relative = path[len(prefix):]
            if not relative or "/" in relative or ".." in relative:
                return False
            return os.path.isfile(os.path.join(ROOT, prefix.strip("/"), relative))
        return self._is_pinned_pool_config(path)

    def _is_pinned_pool_config(self, path):
        """``/vpngate/<commit>/pool/configs/<sha>.json`` is content addressed too.

        A client that pinned a commit asks for the same bytes forever, so the
        copy can be cached for a year even though it does not sit under the
        live ``/vpngate/pool/configs/`` tree.
        """
        parts = path.strip("/").split("/")
        if len(parts) != 5 or parts[0] != "vpngate":
            return False
        commit, pool, configs, name = parts[1], parts[2], parts[3], parts[4]
        if len(commit) != 40 or any(ch not in "0123456789abcdef" for ch in commit):
            return False
        if (pool, configs) != ("pool", "configs"):
            return False
        if not name or ".." in name:
            return False
        return os.path.isfile(os.path.join(ROOT, "vpngate", commit, pool, configs, name))

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (self.address_string(), fmt % args))


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    with Server(("127.0.0.1", PORT), Handler) as httpd:
        print("serving %s on 127.0.0.1:%d" % (ROOT, PORT), flush=True)
        httpd.serve_forever()
