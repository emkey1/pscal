---
title: PSCAL privacy policy
---

# PSCAL privacy policy

Effective 22 December 2026

The short version: PSCAL collects nothing about you, sends nothing about you
anywhere, and contains no analytics, advertising or tracking code. There is no
account to create, and nothing in the app reports back to us.

## What PSCAL is

PSCAL is a programming environment for iPhone and iPad: compilers for four
languages, a virtual machine that runs what they compile, a Unix-style shell
with its everyday commands, and a windowed Workspace. Your files live in the
app's own storage on your device. We have no way to reach them, and we run no
service.

## What we collect

Nothing. We do not receive your files, your programs, your commands, your
location, your IP address or any identifier, because nothing in the app sends
them to us. So there is nothing for us to keep, sell, share or delete.
Deleting the app deletes everything it stored.

## Connections

The app makes no network connection on its own. It does not check for updates
or report installs.

Connections happen when you ask for them. `ssh`, `curl`, `git`, `rsync` and
programs you write or run reach the hosts you name. The Workspace's browser shows
your own web pages, from your files or from a server on your device; a page can
load what it names, such as an image from the web. Links to websites open in
Safari. The video player fetches a video or playlist whose address you give it.
What a site or server does with what you send it is governed by its own policy,
not this one.

## Device permissions

iOS asks before granting any of these, and the app works without them:

- **Location.** Used only when a program you run reads `/dev/location`. The
  coordinates go to that program, for as long as it reads them, including while
  PSCAL is in the background. The app sends them nowhere.
- **Local network.** For commands and programs that reach computers on your own
  network.
- **Bluetooth.** For game controllers in graphics programs.

## Backups and crash reports

The app's storage is part of your device's normal backups, to iCloud or a
computer, under Apple's terms.

If you have "Share With App Developers" switched on in iOS Settings, Apple may
send us crash reports under its own terms. That data comes from Apple, not from
any code of ours.

## Children

PSCAL is for anyone learning to program, teenagers included, and is not directed
at young children. Its commands can reach the internet. We do not knowingly collect information from anyone, because we do not collect
information at all.

## Changes and contact

If the app's behaviour changes, this page changes with it. Its history is
public, in the same repository as the app's source code. Questions are best
raised at <https://github.com/emkey1/pscal/issues>.
