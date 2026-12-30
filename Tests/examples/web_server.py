"""Starts one of the example web servers and asks it things.

    python3 Tests/examples/web_server.py PROGRAM [ARGUMENT...]

PROGRAM ARGUMENT... is the command that starts the server; "port folder" is put
behind it. It says what was wrong, and nothing when all is well.
"""
import http.client
import os
import re
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

PATIENCE = float(os.environ.get("EXAMPLES_PATIENCE", "30"))
CLONE = Path(__file__).resolve().parents[2]
SITE = CLONE / "lib/misc/simple_web_server/htdocs"


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Server:
    """The program, with a home and a folder for temporary files that must stay empty."""

    def __init__(self, command, arguments, home, **more):
        env = {name: value for name, value in os.environ.items()
               if name not in ("PSCALI_DOC_ROOT", "PSCALI_WORKSPACE_ROOT", "PSCAL_INSTALL_ROOT")}
        env.update(HOME=str(home), TMPDIR=str(home), TMP=str(home), TEMP=str(home))
        env.setdefault("PASCAL_LIB_DIR", str(CLONE / "lib/pascal"))
        self.process = subprocess.Popen([*command, *map(str, arguments)], stdin=subprocess.DEVNULL,
                                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env,
                                        start_new_session=True, **more)
        self.said = b""
        self.reader = threading.Thread(target=self.read, daemon=True)
        self.reader.start()

    def read(self):
        for line in self.process.stdout:
            self.said += line

    def listens(self, port):
        until = time.monotonic() + PATIENCE
        while time.monotonic() < until and self.process.poll() is None:
            try:
                socket.create_connection(("127.0.0.1", port), 5).close()
                return True
            except OSError:
                time.sleep(0.05)
        return False

    def ends(self):
        """Its exit status, once it ended by itself."""
        try:
            status = self.process.wait(PATIENCE)
        except subprocess.TimeoutExpired:
            self.stop()
            return "it went on"
        self.reader.join(PATIENCE)
        return status

    def stop(self):
        if self.process.poll() is None:
            self.process.send_signal(signal.SIGTERM)
            try:
                self.process.wait(PATIENCE)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()
        self.reader.join(PATIENCE)


def ask(port, method, path):
    """(status, headers, body) of the answer."""
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=PATIENCE)
    try:
        connection.request(method, path)
        answer = connection.getresponse()
        return answer.status, dict(answer.getheaders()), answer.read()
    finally:
        connection.close()


def send(port, data):
    """All that comes back for DATA."""
    with socket.create_connection(("127.0.0.1", port), PATIENCE) as s:
        s.sendall(data)
        got = b""
        while True:
            part = s.recv(65536)
            if not part:
                return got
            got += part


def tree(folder):
    return sorted((str(p.relative_to(folder)), p.read_bytes() if p.is_file() and os.access(p, os.R_OK) else None)
                  for p in folder.rglob("*"))


def check_answers(port, root, wrong):
    def want(what, got, wanted):
        if got != wanted:
            wrong.append(f"{what}: {got!r} instead of {wanted!r}")

    index = (root / "index.html").read_bytes()
    for path in ("/", "/index.html", "/?x=1", "//", "/sub/../index.html", "/%69ndex.html", "/../../index.html"):
        status, headers, body = ask(port, "GET", path)
        want(f"GET {path}", (status, headers.get("Content-Type"), body), (200, "text/html", index))
    status, headers, body = ask(port, "HEAD", "/")
    want("HEAD /", (status, headers.get("Content-Length"), body), (200, str(len(index)), b""))
    for name, path, kind in (("bin.dat", "/bin.dat", "application/octet-stream"), ("empty.txt", "/empty.txt", "text/plain"),
                             ("one page.TXT", "/one%20page.TXT", "text/plain")):
        status, headers, body = ask(port, "GET", path)
        want(f"GET {path}", (status, headers.get("Content-Type"), body), (200, kind, (root / name).read_bytes()))

    status, headers, body = ask(port, "GET", "/sub")
    want("GET /sub", (status, headers.get("Location")), (301, "/sub/"))
    status, headers, body = ask(port, "GET", "/sub/")
    links = re.findall(r'<a href="([^"]*)">([^<]*)</a>', body.decode())
    want("the names in /sub/", [text for _, text in links], ["../", "a&amp;b&lt;c&gt;.txt", "deeper/", "z.txt", "ä.txt"])
    for link, text in links:
        got = ask(port, "GET", "/sub/" + link)[0]
        want(f"the link to {text} in /sub/", got, 200)

    for path in ("/none", "/none/", "/index.html/", "/../../../../../../../../etc/passwd",
                 "/%2e%2e/%2e%2e/%2e%2e/%2e%2e/%2e%2e/%2e%2e/%2e%2e/etc/passwd", "/sub/%2e%2e%2f%2e%2e%2fsecret.txt",
                 "/%E4%FF"):
        want(f"GET {path}", ask(port, "GET", path)[0], 404)
    if os.getuid() != 0:
        want("GET /locked.txt", ask(port, "GET", "/locked.txt")[0], 404)
    for method in ("POST", "PUT", "DELETE", "get", "\xe4".encode()):
        line = (method if isinstance(method, bytes) else method.encode()) + b" / HTTP/1.1\r\n\r\n"
        got = send(port, line)
        want(f"the method {method!r}", (got.split(b"\r\n")[0], b"Allow: GET, HEAD" in got),
             (b"HTTP/1.1 405 Method Not Allowed", True))
    got = send(port, b"POST / HTTP/1.1\r\nContent-Length: 200000\r\n\r\n" + b"x" * 200000)
    want("a request with a body", got.split(b"\r\n")[0], b"HTTP/1.1 405 Method Not Allowed")
    for data in (b"garbage\r\n\r\n", b"\r\n\r\n", b"GET /\r\n\r\n", b"GET / HTTP/1.1 more\r\n\r\n", b"GET  / HTTP/1.1\r\n\r\n",
                 b"GET index.html HTTP/1.1\r\n\r\n", b"GET / FTP/1.1\r\n\r\n", b"GET /%zz HTTP/1.1\r\n\r\n",
                 b"GET /a%0 HTTP/1.1\r\n\r\n", b"GET /index.html%00.txt HTTP/1.1\r\n\r\n", b"\xff\xfe\xe4 \xe4 \xe4\n\n"):
        want(f"the request {data!r}", send(port, data).split(b"\r\n")[0], b"HTTP/1.1 400 Bad Request")
    with socket.create_connection(("127.0.0.1", port), PATIENCE) as s:   # a request in pieces
        for part in (b"GE", b"T / HT", b"TP/1.1\r", b"\nHost: x\r\n\r", b"\n"):
            s.sendall(part)
            time.sleep(0.02)
        want("a request in pieces", s.recv(15), b"HTTP/1.1 200 OK")

    for data in (b"", b"GET", b"GET / HTTP/1.1\r\n\r\n") * 5:   # clients that hang up at once
        with socket.create_connection(("127.0.0.1", port), PATIENCE) as s:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            s.sendall(data)

    many = []
    threads = [threading.Thread(target=lambda: many.append(ask(port, "GET", "/bin.dat")[2])) for _ in range(40)]
    for t in threads:
        t.start()
    for t in threads:
        t.join(PATIENCE)
    want("40 requests at once", sum(body == (root / "bin.dat").read_bytes() for body in many), 40)


def check(command):
    wrong = []
    with tempfile.TemporaryDirectory() as scratch:
        root, home, elsewhere = (Path(scratch, name) for name in ("site", "home", "elsewhere"))
        for folder in (root / "sub/deeper", home, elsewhere):
            folder.mkdir(parents=True)
        Path(scratch, "secret.txt").write_text("not to be seen\n")
        (root / "index.html").write_text("<p>Grüße, €5\n", encoding="utf-8")
        (root / "bin.dat").write_bytes(bytes(range(256)) * 700)
        (root / "empty.txt").write_bytes(b"")
        (root / "one page.TXT").write_text("one\n")
        (root / "locked.txt").write_text("locked\n")
        (root / "locked.txt").chmod(0)
        for name in ("z.txt", "ä.txt", "a&b<c>.txt"):
            (root / "sub" / name).write_text(name)
        before = tree(root)

        port = free_port()
        server = Server(command, [port, root], home)
        try:
            if server.listens(port):
                check_answers(port, root, wrong)
                second = Server(command, [port, root], home)
                if second.ends() != 1 or f"127.0.0.1:{port}".encode() not in second.said:
                    wrong.append(f"a port that is taken: {second.said!r}")
            else:
                wrong.append("it doesn't listen")
        finally:
            server.stop()
        if wrong or b"Runtime" in server.said:
            wrong.append("it said: " + server.said.decode("utf-8", "replace")[-1500:])
        if tree(root) != before:
            wrong.append(f"the folder it served was changed: {[name for name, _ in tree(root)]}")

        # The folder first, and none at all: then it is the sample site of this clone.
        for arguments, page in (([root, free_port()], root / "index.html"), ([free_port()], SITE / "index.html")):
            port = arguments[-1]
            server = Server(command, arguments, home, cwd=elsewhere)
            try:
                got = ask(port, "GET", "/")[2] if server.listens(port) else server.said
                if got != page.read_bytes():
                    wrong.append(f"with the arguments {arguments}: {got!r}")
            finally:
                server.stop()

        for arguments in ([Path(scratch, "nowhere")], [99999, root], [0], [root, root], [port, root, 4, 64, "more"]):
            server = Server(command, arguments, home)
            if server.ends() != 2 or not server.said:
                wrong.append(f"the arguments {arguments} weren't refused: {server.said!r}")
        for folder in (home, elsewhere):
            if tree(folder):
                wrong.append(f"it left files behind: {[name for name, _ in tree(folder)]}")
        if Path(scratch, "nowhere").exists():
            wrong.append("it made the folder that wasn't there")
        (root / "locked.txt").chmod(0o600)
    return wrong


if __name__ == "__main__":
    found = check([os.path.abspath(word) if os.path.exists(word) else word for word in sys.argv[1:]])
    print("\n".join(found))
    sys.exit(1 if found else 0)
