# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Mousecape is a macOS cursor manager (SwiftUI interface over an Objective-C core) that replaces system cursors using private CoreGraphics Services (CGS) APIs. The license permits personal, non-commercial use only.

## Building

Needs Xcode 26 or later; the app requires macOS 26 (Liquid Glass APIs). There are no external dependencies. Run from the repo root:

```sh
xcodebuild -project Mousecape/Mousecape.xcodeproj -scheme Mousecape -configuration Debug -derivedDataPath build build
```

Schemes: `Mousecape` (app; also embeds the other two), `mousecloak` (CLI), `com.alexzielenski.mousecloakhelper` (login item). Products land in `build/Build/Products/Debug/` (`build/` is gitignored). Targets are signed to run locally (ad hoc), with no team set.

To run the app against a separate cape library, point it at another home folder. This does not isolate preferences (they still go to the real `com.alexzielenski.Mousecape` domain), and applying a cape still changes the live cursors:

```sh
CFFIXED_USER_HOME=/some/empty/dir build/Build/Products/Debug/Mousecape.app/Contents/MacOS/Mousecape
```

There are no tests and no linter. Changes to cursor code can be exercised with the CLI, but note that `--apply`, `--reset`, `--scale <n>` and `--dump` act on the live cursors of the logged-in session:

```sh
build/Build/Products/Debug/mousecloak --help
build/Build/Products/Debug/mousecloak --apply Mousecape/com.maxrudberg.svanslosbluehazard.cape
build/Build/Products/Debug/mousecloak --reset
```

Archive/install builds run a "Build Number" script phase that increments the version in the tracked `Mousecape-Info.plist`.

## Architecture

### Three targets, one shared core

The core lives in `Mousecape/mousecloak/` as plain C-style functions (`apply.m`, `backup.m`, `restore.m`, `create.m`, `scale.m`, `listen.m`, `MCDefs.m`, `MCPrefs.m`). It is not a library: each target compiles the files it needs directly, so a new core file must be added to each relevant target's Sources phase in the project file.

- **mousecloak**: CLI that parses options and calls the core functions.
- **mousecloakHelper**: just runs `listener()` (same as `mousecloak --listen`). Registered by the app's Settings through `SMAppService`; re-applies the user's cape at launch, on console user switch and on display reconfiguration.
- **Mousecape**: the GUI, which calls the core in-process rather than shelling out to the CLI.

**Memory management is mixed.** The CLI and helper build without ARC. The app builds with ARC, but compiles the core files with a per-file `-fno-objc-arc`. Code in those core files must use manual retain/release; a core file newly added to the app target needs that flag too. `NSBitmapImageRep+ColorSpace.m` is the exception: it is compiled both ways. `MCDefs.h` comes in through the prefix headers, and Swift sees the core and models through `App/Mousecape-Bridging-Header.h`.

### How cursors are applied

Private API declarations are in `mousecloak/CGSInternal/`. There are two families of cursor identifiers, and they are handled differently:

- `com.apple.coregraphics.*` (listed in `defaultCursors[]`): named cursors. Before the first apply they are copied to `com.alexzielenski.mousecape.<identifier>` registrations in the window server; reset copies them back and removes the backups. `restoreStringForIdentifier` strips that prefix by hard-coded length.
  Current macOS draws the arrow and I-beam from `ArrowS` and `IBeamS` and silently ignores `Arrow` and `IBeam` (registering them still returns success). `alternateIdentifierForCursor` pairs the names; apply, backup and reset must handle both.
- `com.apple.cursor.<N>` (0–44): core cursors. Never backed up; reset uses `CoreCursorUnregisterAll`.

`applyCape` always does reset → backup → register each cursor, and records the cape identifier in preferences. It stops at the first cursor that fails. Frame count must be 1–24. Left-handed mode mirrors images and hotspots at apply time, only for cursors in `MCCursorIsPointer`. Human-readable cursor names are in `cursorMap()` in `MCDefs.m`.

### Cape format

A `.cape` file is a property list whose keys are the `MCCursorDictionary*` constants in `MCDefs.m`; only format version 2.0 is read. `Cursors` maps identifier → size, hotspot, frame data and `Representations`, one image per scale (1x, 2x, 5x, 10x). Animation frames are stacked vertically in a single image. Image data is written as LZW TIFF, despite names and comments that say PNG.

The core works on the raw `NSDictionary`; the GUI wraps it in `MCCursorLibrary` (a cape) and `MCCursor` (`Mousecape/src/models`). A format change needs updating in both places.

### GUI

Two layers inside `Mousecape/Mousecape/`:

- `src/`: Objective-C models. `MCLibraryController` owns the capes in `~/Library/Application Support/Mousecape/capes`, each named `<identifier>.cape`. The helper finds the applied cape by that name, so changing an identifier moves the file on save (`MCLibraryWillSaveNotificationName`).
- `App/`: SwiftUI. It is a folder-synchronized group, so new files there join the app target without editing the project file. `LibraryStore` holds the selection and every user action; views and menu commands call it rather than the controllers.

How they connect:

- `CapeModel` and `CursorModel` (`App/Models.swift`) are `@Observable` wrappers that turn KVO on the Objective-C objects into SwiftUI updates. A new model property needs its key in the wrapper's observed list, and in `undoProperties`/`cursorUndoProperties` in `MCCursorLibrary.m` to be undoable and mark the cape as edited.
- Each change to the model is one undo step. Text fields therefore use a `format:` (they commit when editing ends), and drags write once when they finish. `LibraryStore` ends text editing before saving for the same reason.
- Applying reads the saved file, so `LibraryStore.apply` saves first. Saving the cape in use re-applies it.
- `MCCursor` derives the cursor size from its first image and the current frame count, so set `frameCount` before the image (see `CursorModel.store`).
- `MCCursor` exposes per-scale images through dynamic KVC keys such as `cursorRep200`, handled in `valueForUndefinedKey:`; undo relies on them.
- `selectedCapeID` is nil on the homepage (`HomeView`), so actions on the open cape need to handle having none.
- The selection is a slot identifier (`LibraryStore.selectedSlot`), not a cursor, because the overview lists every slot including ones the cape leaves empty. Fill a slot through `CapeModel.update(_:_:)`, which adds the cursor only if the change succeeds.
- All dropped, chosen and opened files go through `LibraryStore.open(_:slot:scale:)`, which routes by extension. `.ani` and `.cur` files are parsed in `CursorFile.swift` and set `pendingImport`, which shows `CursorImportView` for one cursor or `MassImportView` for several (one cape with a slot each, or a cape per file); timing is resampled to at most 24 evenly spaced frames.
- Explore (`ExploreBrowser`, `ExploreView`) is a real web view on cursors-4u.com, not a scraper: the site turns away scripted requests. It only accepts downloads from that site, and "Install" presses the page's own `.download-button`. The site sends sets as ZIP files and many single cursors as bare `.ani`/`.cur` files with meaningless names, so files are identified by content and named after the page. `LibraryStore.install` unpacks the ZIP (`CursorArchive`), assigns slots from its `install.inf` or, failing that, the file names, and fills the Mac's extra resize slots through `CursorKind.variants`.
- Hot spots are exact coordinates in points from the top left, not pixel indexes, and may be fractional.
- `SystemCursor.swift` reads the default artwork from HIServices' resource files, since the window server returns whatever cape is applied.
- `CursorCatalog.swift` has the names and groups shown in the interface; it must cover the same identifiers as `cursorMap()` in `MCDefs.m`.

Cards, cursor tiles and headers are glass, mostly tinted black, over a `Backdrop` that is the window's own background: the desktop blurred behind the window, darkened, with a faint gradient from `CapeModel.palette`. The window is always dark. Keep them inside one `GlassEffectContainer` per page, and use plain bordered buttons on top of glass rather than glass on glass.

Preferences use the `com.alexzielenski.Mousecape` domain, shared by all three targets. The core accesses it through the `MCDefault`/`MCSetDefault` helpers in `MCPrefs`; the GUI also uses `@AppStorage` with the same key names.
