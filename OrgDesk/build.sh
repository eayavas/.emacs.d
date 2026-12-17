#!/bin/sh
set -eu
cd "$(dirname "$0")"
swiftc -module-cache-path "$TMPDIR/OrgDeskCache" main.swift -o OrgDesk.app/Contents/MacOS/OrgDesk
codesign --force --sign - OrgDesk.app
codesign --verify OrgDesk.app
OrgDesk.app/Contents/MacOS/OrgDesk --check
