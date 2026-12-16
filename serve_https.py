#!/usr/bin/env python3
"""Minimal https static server for testing the VR pages on a headset (used by start_vr.sh).

Standard library only. Serves one directory (docs/ by default) to the local network; nothing else is exposed.
"""
import argparse
import functools
import http.server
import ssl
import sys


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map,
                      ".js": "text/javascript", ".mjs": "text/javascript"}

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, fmt, *args):
        sys.stderr.write("   %s  %s\n" % (self.address_string(), fmt % args))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--root", required=True)
    ap.add_argument("--port", type=int, default=8443)
    ap.add_argument("--cert", required=True)
    ap.add_argument("--key", required=True)
    ap.add_argument("--ip", default="localhost", help="address to print in the headset URL")
    ap.add_argument("--page", default="izmir_vr.html")
    a = ap.parse_args()

    srv = http.server.ThreadingHTTPServer(("0.0.0.0", a.port), functools.partial(Handler, directory=a.root))
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(a.cert, a.key)
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)

    print(">> serving %s" % a.root)
    print(">> in the headset open:   https://%s:%d/%s" % (a.ip, a.port, a.page))
    print(">>   (accept the certificate warning once: the certificate is self-signed)")
    print(">> on this Mac:           https://localhost:%d/%s" % (a.port, a.page))
    print(">> stop with Ctrl-C", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print("\n>> stopped")


if __name__ == "__main__":
    main()
