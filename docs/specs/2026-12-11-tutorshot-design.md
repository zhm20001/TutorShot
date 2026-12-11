# TutorShot Design Spec

## 1. Purpose
TutorShot is a native macOS desktop application built for tutorial writers who need visually consistent application screenshots with repeatable window aspect ratios, clean non-transparent outer pixel borders, customizable cursor markers, and non-destructive annotations.

## 2. Core User Flows & Windowing Behavior
- **Quit truly exits**: Closing the main window (`×`), pressing `⌘Q`, or clicking Quit in the menu bar immediately terminates the process and removes the menu bar icon. Nothing lingers in the background.
- **Hide to Menu Bar (Opt-in)**: Clicking "缩到菜单栏" hides the app window while keeping the menu bar shortcut icon active for distraction-free global-hotkey shooting.
- **Mini Capture Mode (右侧迷你抓拍小窗)**: One-click switch shrinks the window to a compact ~280×480pt control panel docked on the right side of the screen (optional Always-on-Top), leaving the left side unobstructed for the target app (e.g., Orca). Supports both mouse button clicks and global hotkeys.
- **Full Studio Workbench**: Three-column macOS layout — Tutorial Shot Gallery (left), Interactive WYSIWYG Vector Canvas (center), Style Preset & Properties Inspector (right).

## 3. Architecture & Module Boundaries

### `TutorShotCore` (Pure Library, Unit-Testable)
1. **Models**:
   - `StylePreset`: Window sizing spec (`aspectRatio(w, h)` / `fixedSize(w, h)` / `keepCurrent`), `FrameStyle` (borderWidthPx, borderColor, paddingPx, backgroundColor, cornerMode: `fillCornersOpaque` | `roundedClip`), `CursorStyle` (isVisible, shape: `targetCircle` | `hollowRing` | `solidDot` | `spotlight` | `arrow`, size, ringWidth, dotRadius, primaryColor, accentColor, opacity), `AnnotationDefaults`, `ExportSpec` (format PNG/JPEG, scaleMode: `original` | `logical1x` | `fixedWidth(Int)`, filenameTemplate).
   - `AnnotationItem`: Normalized raw-image coordinates `[0,1]` for `.rectangle`, `.ellipse`, `.arrow`, `.stepBadge`, `.blur` (Gaussian / Pixelate).
   - `Shot`: Pristine raw capture reference (`raw/<id>.png`), captured cursor relative normalized position, optional `cropRect`, ordered `annotations`, per-shot overrides, and `presetID`.
   - `TutorialProject`: Ordered collection of shots + active preset ID.
2. **Geometry (`ScreenGeometry`)**:
   - Multi-monitor AppKit (bottom-left) ↔ Quartz/AX (top-left) coordinate conversion.
   - Aspect-ratio & fixed-size window frame solver clamped inside `visibleFrame` without distorting ratio.
   - Normalized ↔ cropped/scaled canvas coordinate transforms and hit-testing for every annotation type and resize handle.
3. **Rendering (`RenderEngine`)**:
   - Single deterministic `CoreGraphics` + `CoreImage` pipeline shared by live preview and export:
     1. Raw `CGImage`
     2. Privacy `.blur` redactions (`CIGaussianBlur` clamped / `CIPixellate`) masked to rects
     3. Crop transform (`cropRect`)
     4. Output content scaling (`original` / `logical1x` / `fixedWidth`)
     5. Vector annotations (`.rectangle`, `.ellipse`, `.arrow`, `.stepBadge`)
     6. Custom cursor overlay (`.targetCircle` ring+center dot, etc.) mapped cleanly through crop & scale
     7. `FrameStyle` at final output pixel resolution: opaque corner fill or rounded clip + crisp pixel-aligned `paddingPx` + `borderWidthPx` outer ring
     8. PNG / JPEG encoding via `ImageIO`
4. **Persistence (`WorkspaceStore`)**:
   - Stored under `~/Library/Application Support/TutorShot/` (injectable for tests): `presets.json`, `projects/<id>/project.json`, `projects/<id>/raw/<shot-id>.png`.
   - Undo/redo snapshot stack per active shot.
   - Batch export formatter (`step-01.png`, etc.).
5. **System Services**:
   - `PermissionManager`: Accessibility (`AXIsProcessTrusted`) and Screen Recording (`CGPreflightScreenCaptureAccess`) checks + System Settings deep links.
   - `WindowManager`: Lists visible on-screen windows, stores original window frames for one-click restore, resizes/repositions target windows via `AXUIElement`, verifies actual settled frame and reports app min-size limits clearly.
   - `CaptureService`: `ScreenCaptureKit` single-window capture (`ignoreShadowsSingleWindow = true`, `showsCursor = false`, native Retina scale) + optional "include app popups/menus" capture mode (`SCContentFilter(display:including:exceptingWindows:)`) + exact window-relative mouse capture.
   - `GlobalHotKeyManager`: Carbon `RegisterEventHotKey` (`⌥⌘S` capture now, `⌥⌘D` delayed capture, `⌥⌘R` apply window ratio) unregistered cleanly on quit.

### `TutorShotApp` (macOS GUI Executable)
- `AppState` (`@MainActor @Observable`): Coordinates active project, selected shot, active preset, target window, active tool, undo/redo, delayed countdown timer, toast notifications, and mini vs studio window mode.
- `EditorCanvasView` (`NSViewRepresentable` wrapping `EditorCanvasNSView`): Smooth AppKit mouse tracking, drag-to-create annotations (Shift-constrained circles/squares/45° arrows), drag handles for moving/resizing annotations and crop rect, direct cursor position dragging, `Delete`/`⌘Z`/`⇧⌘Z`/`⌘C` shortcuts.
- `CountdownHUDPanel` & `CaptureToastPanel`: `.nonactivatingPanel` overlays that never steal focus from the target app or close hover/dropdown menus.
- `scripts/build-app.sh`: Builds release binary, synthesizes `.icns`, bundles `dist/TutorShot.app` with `Info.plist`, and ad-hoc signs with `codesign`.
