# MiniKeys: notes for an AI agent

Keyboard shortcuts for the whole Mac, written in Swift.

## Changing the shortcuts

The code stays as it is, only the list changes.

Change my MiniKeys, keyboard shortcuts for the Mac. They are in ~/.config/minikeys/shortcuts.json, a JSON list.
- An app: { "keys": "1", "name": "Finder", "app": "/System/Library/CoreServices/Finder.app", "newWindow": "cmd+N" }. newWindow is "cmd+N" or "cmd+shift+N", whichever the app uses for a new window; leave it out if it has none.
- A website: { "keys": "7", "name": "Wikipedia", "url": "https://wikipedia.org", "browser": "/Applications/Safari.app", "icon": "~/Pictures/w.png" }. icon can be left out.
- keys is one digit or one letter, pressed with Command. C, L, N, S and V cannot be used. "VS" means Command with V and S together. No key can be there twice.
Read the file first and keep everything I do not mention. Check that each app exists on this Mac. The file must stay valid JSON without comments. MiniKeys reads it by itself after saving, so restart nothing. If you cannot open files on my Mac, ask me for the file and give me the whole new one.

## Changing the program itself

- Everything is in `main.swift`. `handle` in `HotkeyEngine` gets every key: it must be quick and must never save or send what was pressed.
- The signs without Shift are in `optionSymbolMap`.
- `./build.sh` builds and signs the app into `~/Applications`. `APP_DIR=some/folder ./build.sh` builds it elsewhere, for a test.
- Before you replace the running app, ask the person: it has to be quit and opened again, and macOS may ask for permissions.
- No libraries, only Swift and what is in macOS. Keep it black and white.
- Send nothing over the internet and write no keys, window names or passwords into a file.
