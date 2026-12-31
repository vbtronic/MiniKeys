# MiniKeys

Keyboard shortcuts for the whole Mac, with a black window where you can search them.

| Keys | What happens |
|---|---|
| ⌘ Enter | all shortcuts, with search |
| ⌘ and a digit or a letter | open an app or a website, you choose which |
| ⌘ V S | one more app you choose |
| ⌘ N | a new tab instead of a new window |
| ⌘ L | keep the screen awake for as long as you choose |
| ⌥ and a key | signs such as @ # { } [ ] without Shift, good for a Czech keyboard |

## Your own shortcuts

At first there is only a skeleton: ⌘ 1 opens Finder, ⌘ 2 Apps and ⌘ 0 System Settings. The rest is up to you.

You change them with your AI: press ⌘ Enter and choose **Copy Prompt for AI**. Paste it into Claude Code or another AI and add what you
want, for example “⌘ K opens Calendar”. The shortcuts change by themselves.

A shortcut for an app that is not on your Mac does nothing, the key goes to the app you are using.

It belongs together with [MiniBar](https://github.com/vbtronic/MiniBar) and [MiniDock](https://github.com/vbtronic/MiniDock).

## Install

You need a Mac with the Xcode Command Line Tools (`xcode-select --install`).

```
git clone https://github.com/vbtronic/MiniKeys.git
cd MiniKeys
./build.sh
open ~/Applications/MiniKeys.app
```

Allow it in System Settings → Privacy & Security → **Accessibility**.

If you build it again, macOS may ask for the permissions once more. To avoid that, write the name of your own
signing certificate into a file called `.sign-id`.

**To change the program itself,** open this folder in Claude Code or another AI and tell it what you want. `AGENTS.md` tells it
how the program works.

## What to know first

- It is made for my own Mac (macOS 27, Apple chip). I have not tried it anywhere else.
- The code is written with AI, from my design and instructions.
- It connects to no server of mine and collects nothing. There is no AI inside, you use your own.
- **It sees every key you press**, otherwise shortcuts could not work. It does not write keys down, save them or send
  them anywhere: read `handle` in `main.swift`. Give this permission only to programs you trust.
- It changes shortcuts you may be used to: ⌘ N, ⌘ L and the ones in your list no longer do what they do in other apps.
- If you use `VS`, ⌘ V waits a moment to see whether S follows.
- It keeps the mouse a few points away from the right edge of the screen, so that the original Dock does not slide out there.
