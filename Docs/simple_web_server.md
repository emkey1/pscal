# The example web server

`components/clike/examples/base/simple_web_server` is a small web server written in
CLike, for trying things out on your own computer. It serves the files of one folder,
with several threads. `components/pascal/examples/base/OOWebServer` does the same in
Pascal, one connection after the other, and shows how an interface keeps the HTTP part
apart from the part that knows the files.

## Starting it

```sh
build/bin/clike components/clike/examples/base/simple_web_server                        # the sample site, port 5555
build/bin/clike components/clike/examples/base/simple_web_server ~/site                 # a folder of yours
build/bin/clike components/clike/examples/base/simple_web_server 8080 ~/site            # and another port
build/bin/clike components/clike/examples/base/simple_web_server ~/site 8080 16 128     # 16 threads, a queue of 128
build/bin/pascal components/pascal/examples/base/OOWebServer 8080 ~/site
```

Port and folder may stand in either order. The number of threads goes from 1 to 64 (8 if
you don't say) and the queue from 8 to 256 (64); a number outside is moved to the nearest
that is allowed. The Pascal server knows only the port and the folder. With arguments it
can't use, a server says why and ends with exit status 2; if the port is taken, with 1.

Open `http://127.0.0.1:5555/` in a browser. Ctrl-C ends the server.

**Which folder?** The one you name, as it is. Without one, the first of these that is
there:

1. the folder in `PSCALI_DOC_ROOT`,
2. `var/htdocs` in the folder that `PSCALI_WORKSPACE_ROOT` names, which the apps set,
3. `/var/htdocs`,
4. the sample site that comes with PSCAL, `lib/misc/simple_web_server/htdocs`,
5. none: then the server has a single page of its own.

The Pascal server goes straight to 4. The servers only read: they make and change no file
and no folder.

## What it answers

| Request | Answer |
| --- | --- |
| `GET` of a file | 200 and the file, with the content type that goes with its ending |
| `GET` of a folder, with a slash at the end | its `index.html`; without one, a page with links to all that lies in it |
| the same without the slash | 301, to the address with the slash |
| `HEAD` | what `GET` would answer, without the content |
| something that isn't there, or can't be read | 404 |
| another method | 405 |
| a request that isn't HTTP/1, a path without a `/` in front, a `%` without two hex digits | 400 |
| a request whose end doesn't come within five seconds | 408 |

What follows a `?` in the address is ignored. `%XX` stands for a byte, so names with
blanks and other characters work. Each connection serves one request.

Content types are known for `.html`, `.htm`, `.css`, `.js`, `.json`, `.txt`, `.png`,
`.gif`, `.svg`, `.jpg` and `.jpeg`; everything else is `application/octet-stream`.

## Is it safe?

It is made for your own computer: it listens on `127.0.0.1`, which other computers don't
reach. No path leads out of the folder, neither with `..` nor with its encoded forms. But
a symbolic link in the folder is followed wherever it leads, and there is no encryption, no
password and no limit on what one client may ask for. Don't put it on a network.

## What it prints

A line for each request, and once a minute a line that begins with `[HB]`:

```
2026-12-30 14:05:11 [127.0.0.1] GET /style.css HTTP/1.1 -> 200, 935 bytes | q=0 served=2 drop=0
2026-12-30 14:06:03 [HB] q=0/64 thr=8 accepted=2 served=2 drop=0 in this minute=2
```

`q` is how many connections wait for a thread, `served` how many got an answer and `drop`
how many were turned away with 503 because the queue was full.

## How it works

The main program accepts connections and puts them in a ring of fixed size, `Queue`.
`worker()` runs in several threads; each takes the connection that has waited longest,
reads the request (`readRequest`), and answers it (`serveConnection`). A mutex guards the
queue and the counters. `heartbeat()` runs in a thread of its own.

What a client sends may be any bytes, and so may a file's name. The functions that work on
such text go through it byte by byte with a `char*`; `length()` and `s[i]` count whole
characters. For the same reason `bytesIn()` gives the `Content-Length`.

`Tests/examples/web_server.py` asks both servers the same things: files, folders, names
with odd characters, paths out of the folder, broken requests, many clients at once. It
runs with the other example tests: `ctest --test-dir build -R examples`.
