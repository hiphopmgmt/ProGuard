"""Serve the pre-rendered demo without starting Next, the ERP or any provider."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from mimetypes import guess_type

BUILD = Path(__file__).resolve().parents[1] / ".next"
STATIC = BUILD / "static"


class Demo(BaseHTTPRequestHandler):
    def do_GET(self):
        url = self.path.split("?")[0]
        if url == "/demo":
            path = BUILD / "server/app/demo.html"
        elif url == "/manifest.webmanifest":
            path = BUILD / "server/app/manifest.webmanifest.body"
        elif url.startswith("/_next/static/"):
            path = (STATIC / url.removeprefix("/_next/static/")).resolve()
            if not path.is_relative_to(STATIC):
                return self.send_error(404)
        else:
            return self.send_error(404)
        if not path.is_file():
            return self.send_error(404)
        data = path.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", guess_type(url)[0] or
                         ("text/html" if url == "/demo" else "application/octet-stream"))
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; script-src 'self' 'unsafe-inline'; "
                         "style-src 'self' 'unsafe-inline'; connect-src 'self'; form-action 'none'")
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 3000), Demo).serve_forever()
