# Permanent Eraser 3 — native Apple Silicon (M4)

A from-scratch rewrite, in **Swift + AppKit**, of [Edenwaith's Permanent Eraser](https://github.com/edenwaith/Permanent-Eraser).
Securely erases files by **dragging them onto the Dock icon** (or onto the app
window). **Native arm64** binary — no Rosetta, no external processes.

## Download

Grab the latest `.zip` from [**Releases**](../../releases/latest), unzip it and
follow [Install & use](#install--use). Every push to `main` publishes an
automatic build; `v*` tags create stable versions.

## Why a rewrite instead of recompiling the original?

The original PE **doesn't erase files itself**: it shells out to the `srm`
(secure remove) binary, which shipped **compiled for Intel only** and which
Apple has also removed from macOS. Combined with retired APIs
(`AuthorizationExecuteWithPrivileges`/`STPrivilegedTask`), the `AGRegex`
library and manual memory management (MRC), porting it 1:1 was more work and
more fragile than building a clean new core.

This version does the overwrite **inside the app, in pure Swift**:

- **Native arm64** for M-series (tested on M4 Pro / macOS 26).
- **More efficient**: instead of spawning an `srm` process per file, it
  overwrites with 4 MiB buffers on a background thread (`F_NOCACHE` to avoid
  polluting the cache, `F_FULLFSYNC` to force the write to the medium). The UI
  never freezes.
- **SSD-aware**: on internal drives (always SSD on Apple Silicon) it does a
  **single pass**, just like the original decided, because overwriting N times
  provides no real security and only wears the disk (see note below).

## Features

- **Real shredding**: overwrites the file's contents (with each pass's pattern)
  and *then* unlinks it. It's not a bare `rm`. Verified: a 1 MB file of `0xAB`
  ends up as random bytes (only ~0.4% match, the expected 1/256 by chance).
- Drag **files or folders** onto the Dock icon → secure erase.
- Also: drag onto the window, **Finder context menu** (right-click › Services ›
  **Securely Erase**), or the **File › Open…** menu.
- Erase methods (Preferences): Fast (1×), DoD 3×, **DoD 7× (default)**, Gutmann 35×.
- **"Optimize for SSD (1 pass)"** toggle: on by default; turn it off to force
  all passes (full shredding) on the internal SSD too.
- Confirmation dialog with a "don't ask again" option.
- Progress bar, **Dock badge** counter, and a sound on completion (the
  original's `Shredder.aiff`, trimmed to 2.2 s and −30% volume).
- "Launcher" behavior like the classic PE: if the app is opened by a Dock drop
  or the context menu, it erases, plays the sound and **quits itself**; if it
  was already open, it stays open.
- Erases folders recursively; **symbolic links** are removed without touching
  their target.
- Custom icon (shredder) generated with CoreGraphics ([Tools/MakeIcon.swift](Tools/MakeIcon.swift)).
- **Localized (i18n)**: follows the system language — English (base) and Spanish
  (`Resources/es.lproj`). The Finder service title is localized too.

## Build

Requires Xcode (or the Command Line Tools) on an Apple Silicon Mac.

```bash
./build.sh
```

Produces `build/Permanent Eraser.app` (~1.5 MB), ad-hoc signed.

## Install & use

1. Copy `Permanent Eraser.app` to `/Applications`.
2. First launch: if Gatekeeper complains (it's ad-hoc signed, no developer
   account), **right-click › Open** once.
3. Drag the app icon **to the Dock**.
4. Drag any file or folder **onto that icon** → confirm → erased.

> On the first erase inside Desktop/Documents/Downloads, macOS may ask for
> access to that folder (TCC). That's normal; grant it.

**Context menu**: it appears when you right-click files in Finder, near the
bottom (directly or inside the **Services** submenu), after launching the app
once. The title follows your system language ("Securely Erase" / "Borrar de
forma segura"). If it doesn't show up, enable it in **System Settings ›
Keyboard › Keyboard Shortcuts… › Services › Files and Folders › Securely
Erase**, or from the terminal:

```bash
defaults write pbs NSServicesStatus -dict-add \
  "com.edenwaith.permanenteraser.swift - Securely Erase - eraseFiles" \
  '{enabled_context_menu = 1; enabled_services_menu = 1; presentation_modes = {ContextMenu = 1; ServicesMenu = 1;};}'
killall pbs Finder
```

## An honest note about "secure erase" on SSDs

On the internal SSD of an Apple Silicon Mac, overwriting a file does **not**
guarantee destroying the original physical blocks: APFS is *copy-on-write* and
the SSD does *wear-leveling*, so writes land on fresh blocks. That's why Apple
removed "Secure Empty Trash" in OS X 10.11.

The real protection for your data on these Macs is the **hardware encryption of
the Secure Enclave + FileVault**: with FileVault on, deleting the file (and the
system discarding its keys) is what makes it unrecoverable. That's why this app
uses **1 pass** on internal drives.

Multiple passes (DoD/Gutmann) **are** useful on **external HDDs** and magnetic
media; there the app honors whichever method you pick in Preferences.

## Layout

```
Sources/
  main.swift                      Entry point
  AppDelegate.swift               Open events (drag-to-dock), menu, flow, quit policy
  MainWindowController.swift      Window, drop zone, progress
  PreferencesWindowController.swift  Preferences
  ServiceProvider.swift           Finder context menu (NSServices)
  SecureEraser.swift              Erase engine (pure Swift, background)
  EraseMethod.swift               Methods and pass patterns
  Preferences.swift               UserDefaults
Resources/                        Custom icon, the original's sound (edited), es.lproj localization
Tools/                            Icon and sound generators (not shipped in the app)
Info.plist                        CFBundleDocumentTypes = public.item (accepts the drop) + NSServices
build.sh                          Compile + bundle + sign
tests/main.swift                  Test harness for the erase engine
.github/workflows/release.yml     CI: builds, tests and publishes releases
AGENTS.md                         Guide for working in this repo with AI agents
```

## License & credits

**MIT** (see [LICENSE](LICENSE)). Based on
**[Permanent Eraser](https://github.com/edenwaith/Permanent-Eraser)** by
Chad Armstrong / Edenwaith, also MIT. The shredder sound (edited) is reused from
that project; the icon and all the code in this version are new. Unofficial
rewrite, not affiliated with Edenwaith — it keeps the spirit and the user
experience of the original, modernized and native for Apple Silicon.
