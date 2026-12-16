# Photo Viewer

A native macOS photo viewer built with SwiftUI. Open a folder and browse all its images in a grid, then open any photo in a full-screen viewer with slideshow, navigation, zoom and info.

## Build & run

```bash
./build.sh          # builds PhotoViewer.app (release)
open PhotoViewer.app
```

You can also open a folder directly:

```bash
open -a PhotoViewer.app ~/Pictures
```

Requires macOS 13+ and Xcode (the build script uses Xcode's toolchain for the SwiftUI macros).

## Features

**Library**
- Open any folder with `Open Folder` (⌘O) or drag a folder / image onto the window
- Grid of thumbnails with adjustable size (slider in the footer)
- Search by filename, sort by Name / Date Modified / Date Created / File Size
- Optional `Include Subfolders`, refresh with ⌘R
- Double-click a photo (or select and press Return / Space) to open the viewer
- Right-click for Open / Reveal in Finder / Copy Path
- Arrow keys move the selection in the grid

**Viewer**
- Previous / next buttons, first / last buttons, wrap-around navigation
- Slideshow: play / pause, interval 1–30 s, loop, shuffle
- Zoom: buttons, pinch, `+` / `−`, double-click to toggle 2.5×, drag to pan, `0` to fit
- Info panel: name, size, created/modified dates, dimensions, megapixels, color model, camera / lens / exposure / ISO / focal length, capture date, full path, Reveal in Finder, Copy Path
- Full-screen toggle; toolbar auto-hides while the slideshow plays and reappears on mouse movement

**Keyboard shortcuts**

| Key | Action |
| --- | --- |
| ← / → (or ↑ / ↓, Page Up / Page Down) | Previous / next photo |
| Home / End | First / last photo |
| Space or S | Play / pause slideshow |
| Esc | Back to library (exits full screen first if needed) |
| F | Toggle full screen |
| I | Toggle info panel |
| + / − | Zoom in / out |
| 0 | Fit to window |

## Project layout

```
PhotoViewer/
├── Package.swift
├── build.sh                     # builds PhotoViewer.app bundle (pass "debug" for a debug build)
├── Resources/
│   └── AppIcon.icns             # app icon, copied into the bundle when present
└── Sources/PhotoViewer/
    ├── PhotoViewerApp.swift     # app entry point
    ├── ContentView.swift        # library browser, toolbar, drag & drop
    ├── Library.swift            # folder scanning, sorting, search
    ├── PhotoGridView.swift      # thumbnail grid + cells
    ├── Viewer.swift             # full-screen viewer and chrome
    ├── ViewerModel.swift        # navigation, slideshow, zoom state
    ├── ZoomableImage.swift      # pinch / drag / double-click zoom
    ├── PhotoInfoPanel.swift     # metadata panel (EXIF etc.)
    ├── ImageStore.swift         # background decoding + caches
    └── Keyboard.swift           # key event handling
```
