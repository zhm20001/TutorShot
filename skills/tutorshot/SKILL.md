---
name: tutorshot
description: Automate styled macOS tutorial screenshots, precision UI annotations, multi-step composite strips, and illustrated Markdown guides via TutorShot.app and tutorshot-cli. Use when authoring an app tutorial, capturing fixed-ratio (e.g. 4:3) shadow-free window shots, highlighting buttons with red boxes or target-circle cursors, or stitching consecutive step images.
---

# TutorShot — Automated Tutorial Capture & Annotation

Drive `TutorShot.app` over its local Unix-socket IPC using `tutorshot-cli`. Every command returns structured JSON on `stdout` and updates the live `TutorShot.app` canvas non-destructively so the human can tweak any red box, cursor, or composite afterward.

## Binary Discovery

Locate `tutorshot-cli` in this order (set `CLI=...` for the rest of the run):
1. `/Applications/TutorShot.app/Contents/MacOS/tutorshot-cli`
2. `/Users/zhm20001/Virxact/教程老师/dist/TutorShot.app/Contents/MacOS/tutorshot-cli`
3. Run `$CLI --help` whenever you need exact flag syntax or enum names.

## Workflow

Execute these steps in order. Do not skip verification gates.

### 1. Preflight & Project Setup
1. Run `$CLI ping`. If `TutorShot.app` is not open, the CLI auto-launches it in the background so macOS Screen Recording and Accessibility permissions are inherited cleanly.
2. Check `accessibilityGranted` and `screenRecordingGranted` in the JSON response. If either is `false`, stop and ask the user to grant the missing permission to `TutorShot.app` in System Settings before continuing.
3. Run `$CLI select-project --name "<tutorial-title>"` and `$CLI presets` → `$CLI select-preset --preset "<match>"`.

*Done when*: `ping` succeeds with both permissions `true`, and the target tutorial project + preset are active.

### 2. Standardize Target Window Ratio
1. Run `$CLI windows` to verify the exact `appName` and `windowID`.
2. Run `$CLI resize --app "<App>" --ratio 4:3` (or the ratio requested by the user).

*Done when*: `resize` returns `ok: true` and `actualFrame` confirms the settled window dimensions.

### 3. Capture & Locate UI Controls Precisely
For each tutorial step:
1. Run `$CLI capture --app "<App>" --title "<step-title>"` (pass `--popups` when capturing an open dropdown menu, context menu, or hover tooltip).
2. **Prefer AX coordinates over visual guessing**: run `$CLI inspect-ui --app "<App>" --query "<button-or-label>"` right before or after capture. It returns exact `normalizedRect` (`x,y,width,height` in `[0,1]`) and `center` (`x,y`) for visible controls.
3. Inspect the returned `rawImagePath` directly with your file-reading tool when verifying visual framing, checking for private data to blur, or locating custom non-AX canvas regions.

*Done when*: every planned step has a captured `shotID` and verified coordinates for its callouts.

### 4. Annotate Non-Destructively
Run `$CLI annotate --shot <shotID>` to apply callouts:
- Frame AX button boxes with `--rect x,y,w,h --rect-padding 6` so the red stroke sits cleanly outside button text instead of covering glyphs.
- Place the click indicator with `--cursor-pos cx,cy --cursor-visible true --cursor-shape targetCircle` (default ring + center dot).
- Redact any visible emails, tokens, API keys, or personal paths with `--blur x,y,w,h`.
- For consecutive local sub-steps intended for stitching, apply the **same** `--crop x,y,w,h` across all sub-steps so UI scale and framing align identically.

*Done when*: every shot's annotations and crops are saved (`ok: true`).

### 5. Stitch Related Multi-Step Sub-Flows
When 2–6 consecutive shots illustrate one short interaction sequence (e.g., open menu → toggle switch → save), stitch them instead of stacking large standalone screenshots:
- Run `$CLI stitch --shots <id1,id2,id3> --layout horizontal3 --captions "步骤1|步骤2|步骤3"` (use `grid2x2` for 4 equal steps, `heroLeft2Right` or `heroTop3Bottom` for overview + zoom-ins, `verticalAuto` for mobile-friendly tall flows).
- Keep `--alignment preserveUIScale` whenever sub-crops differ in width so UI font size stays visually consistent across tiles.

*Done when*: each grouped sub-flow has a `compositeID`.

### 6. Export Manifest & Write Markdown Tutorial
1. Run `$CLI export --out "<images-dir>"` (use `--no-composites` only if composites should be excluded).
2. Visually inspect key exported files from `data.exported[].absolutePath` to confirm clean `1px/2px` borders, zero unwanted transparency, crisp alignment, and readable callouts.
3. Write the Markdown tutorial referencing the exported images with relative paths, concise action-first step prose, and matching step numbers.
4. Note to the user that all shots, vector boxes, cursors, and composites remain open and editable inside `TutorShot.app`, and restore the target window with `$CLI resize --app "<App>" --restore` if requested.

*Done when*: all referenced image files exist at their Markdown paths and passed visual inspection.
