#!/usr/bin/env python3
"""The HTTP builtins' TLS options, against a TLS server of our own.

Until 2026-12-23 a request with a wrong pin_sha256 went through (an #ifdef on a
curl enum had compiled the option out), HttpRequest ignored the TLS versions
and ciphers too, and a tls_max undid the tls_min.
Every option is tried through all four request builtins, and a refused request
must not reach the server.

Usage: run.py [pascal binary]     needs the openssl command
"""
import base64
import hashlib
import os
import ssl
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PASCAL = sys.argv[1] if len(sys.argv) > 1 else str(ROOT / "build/bin/pascal")
served = []


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        served.append(self.path)
        body = f"{self.connection.version()} {self.connection.selected_alpn_protocol()}".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        pass  # a refused handshake is what most cases are about


def serve(cert, key, newest=None):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)
    context.set_alpn_protocols(["http/1.1"])
    if newest:
        context.maximum_version = newest
    server = Server(("127.0.0.1", 0), Handler)
    # The handshake runs in the connection's thread, at its first read.
    server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server.server_address[1]


PROGRAM = """program HttpTls;
var s, code, i, eq, number, bad: integer; key, value, way, body: string; out: mstream; t: task; f: text;
begin
  way := ParamStr(1);
  s := HttpSession();
  HttpSetOption(s, 'timeout_ms', 10000);
  HttpSetOption(s, 'verify_peer', 0);
  HttpSetOption(s, 'verify_host', 0);
  out := MStreamCreate();
  for i := 3 to ParamCount do
  begin
    if ParamStr(i) = 'GO' then
      { a first request on the same connection, without the options that follow }
      code := HttpRequest(s, 'GET', ParamStr(2) + 'first', nil, out)
    else
    begin
      eq := Pos('=', ParamStr(i));
      key := Copy(ParamStr(i), 1, eq - 1);
      value := Copy(ParamStr(i), eq + 1, Length(ParamStr(i)));
      if (key = 'tls_min') or (key = 'tls_max') or (key = 'alpn') or (key = 'http2') then
      begin
        Val(value, number, bad);
        HttpSetOption(s, key, number);
      end
      else
        HttpSetOption(s, key, value);
    end;
  end;
  body := '';
  if way = 'request' then
    code := HttpRequest(s, 'GET', ParamStr(2) + way, nil, out)
  else if way = 'tofile' then
    code := HttpRequestToFile(s, 'GET', ParamStr(2) + way, nil, 'body.txt')
  else if way = 'async' then
  begin
    t := HttpRequestAsync(s, 'GET', ParamStr(2) + way, nil);
    code := HttpAwait(t, out);
  end
  else
  begin
    t := HttpRequestAsyncToFile(s, 'GET', ParamStr(2) + way, nil, 'body.txt');
    code := HttpAwait(t, out);
  end;
  if (code = 200) and (Pos('tofile', way) > 0) then
  begin
    assign(f, 'body.txt'); reset(f); readln(f, body); close(f);
  end
  else if code = 200 then
    body := MStreamBuffer(out);
  if code = 200 then writeln('ok ', body)
  else if way[1] = 'a' then writeln('refused')
  else writeln('refused ', HttpErrorCode(s), ' ', HttpLastError(s));
end.
"""
WAYS = ("request", "tofile", "async", "async_tofile")


def main():
    if not ssl.HAS_TLSv1_3:
        print("SKIP http_tls: this Python cannot serve TLS 1.3")
        return 77
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        cert, key, program = f"{tmp}/cert.pem", f"{tmp}/key.pem", f"{tmp}/http_tls.pas"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
                        "-subj", "/CN=localhost", "-keyout", key, "-out", cert],
                       check=True, capture_output=True)
        pem = subprocess.run(["openssl", "x509", "-in", cert, "-pubkey", "-noout"],
                             check=True, capture_output=True, text=True).stdout
        der = base64.b64decode("".join(pem.strip().splitlines()[1:-1]))
        good = "pin_sha256=sha256//" + base64.b64encode(hashlib.sha256(der).digest()).decode()
        wrong = "pin_sha256=sha256//" + base64.b64encode(bytes(32)).decode()
        Path(program).write_text(PROGRAM)
        port, old = serve(cert, key), serve(cert, key, ssl.TLSVersion.TLSv1_2)
        named = f"resolve_add=pinned.test:{port}:127.0.0.1"

        # name, port, options, what the answer starts with
        cases = [
            ("no options", port, [], "ok TLSv1.3 http/1.1"),
            ("right pin", port, [good], "ok TLSv1.3"),
            ("wrong pin", port, [wrong], "refused"),
            ("pin that is not one", port, ["pin_sha256=nonsense"], "refused"),
            ("wrong pin after a request without one", port, ["GO", wrong], "refused"),
            ("tls_max 1.2", port, ["tls_max=12"], "ok TLSv1.2"),
            ("tls_min 1.2", port, ["tls_min=12"], "ok TLSv1.3"),
            ("tls_min and tls_max 1.2", port, ["tls_min=12", "tls_max=12"], "ok TLSv1.2"),
            ("tls_min 1.3, server at 1.2", old, ["tls_min=13"], "refused"),
            ("tls_min 1.3 with a tls_max", old, ["tls_min=13", "tls_max=13"], "refused"),
            ("cipher that does not exist", old, ["ciphers=NO-SUCH-CIPHER"], "refused"),
            ("cipher", old, ["ciphers=ECDHE-RSA-AES256-GCM-SHA384"], "ok TLSv1.2"),
            ("alpn off", port, ["alpn=0"], "ok TLSv1.3 None"),
            ("resolve_add", None, [named, good], "ok TLSv1.3"),
        ]
        for name, to, options, expected in cases:
            url = f"https://pinned.test:{port}/" if to is None else f"https://127.0.0.1:{to}/"
            for way in WAYS:
                served.clear()
                run = subprocess.run([PASCAL, "--no-cache", program, way, url, *options], cwd=tmp,
                                     capture_output=True, text=True, timeout=60)
                got = (run.stdout + run.stderr).strip()
                good_answer = got.startswith(expected)
                if expected == "refused" and not way.startswith("async"):
                    good_answer = got.startswith("refused 4 ")
                if expected == "refused" and f"/{way}" in served:
                    good_answer, got = False, got + " (but the server got the request)"
                if not good_answer:
                    failures += 1
                print(f"{'PASS' if good_answer else 'FAIL'} {name}, {way}" +
                      ("" if good_answer else f": expected {expected!r}, got {got!r}"))
        run = subprocess.run([PASCAL, "--no-cache", program, "request", f"https://127.0.0.1:{port}/", "tls_min=9"],
                             cwd=tmp, capture_output=True, text=True, timeout=60)
        refused = run.returncode != 0 and "tls_min is 10, 11, 12 or 13" in run.stderr + run.stdout
        failures += not refused
        print(f"{'PASS' if refused else 'FAIL'} a tls_min that is no version" + ("" if refused else f": {run}"))
    print(f"http_tls: {failures} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
