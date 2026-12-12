# TutorShot V1.1 Spec — Multi-Shot Composites & Crop Reuse

## 1. Crop Reuse & Continuous Locked-Crop Capture
- `TutorialProject.lockedCropRect: NormalizedRect?` stores an optional active crop template for the current project.
- **Lock current crop for continuous capture**: Toggle in Studio Crop Bar and Mini Capture panel. Whenever active, every newly captured `Shot` automatically inherits `lockedCropRect`.
- **Reuse previous shot's crop**: One-click button in Studio Crop Bar copies the previous shot's `cropRect` (or the nearest prior shot with a crop) onto the selected shot.
- **Batch apply crop to selected shots**: In Gallery multi-select mode, applying the current shot's `cropRect` to all checked shots aligns existing full-window captures to identical pixel regions before stitching.

## 2. Non-Destructive Multi-Shot Composite (`CompositeShot`)
- Stored in `TutorialProject.composites: [CompositeShot]` (backward-compatible `decodeIfPresent` default `[]`).
- Each `CompositeShot` references existing `Shot` IDs via ordered `[CompositeTile(id, shotID, caption)]`. Editing any source `Shot` (red box, cursor, blur, crop) live-updates all composites referencing it without destroying original shots.
- **13 Layout Presets** across 4 categories:
  - Horizontal: `1×2`, `1×3`, `1×4`, `1×N`
  - Grid: `2×2`, `3×2`, `2×3`
  - Vertical: `2×1`, `3×1`, `N×1`
  - Hero + Steps: `左1大 + 右2小`, `上1大 + 下2小`, `上1大 + 下3小`
- **3 Alignment Modes**:
  - `preserveUIScale`: Keeps identical UI text scale across tiles of different crop sizes, centered inside uniform cell background.
  - `equalEdgeFit`: Equal row height (horizontal) / equal column width (vertical) without secondary cropping.
  - `uniformGridContain`: Identical cell bounding boxes with aspect-fit content centering.
- **Tutorial Visual Controls**:
  - Flow arrows (`→` / `↓`) centered in gaps between adjacent steps.
  - Step badges: None / Numbered Circle (`1, 2, 3`) / Step Pill (`Step 1`).
  - Optional 1-line per-tile caption strip below each tile.
  - Dual-layer crisp borders: per-tile thin border (`cellBorderWidthPx`) + outer composite pixel ring (`outerBorderWidthPx`) with 100% opaque canvas background and export scale/width spec.

## 3. UI & Export Integration
- Left Sidebar supports single-shot + composite list sections plus a toggleable multi-select mode (`选择多张拼接`) with bottom action bar (`合并为步骤拼图` / `统一套用裁切框`).
- Selecting a `CompositeShot` displays a live WYSIWYG preview canvas + dedicated `CompositeInspectorView` (layout picker, quick presets, alignment mode, arrows/badges/captions, dual borders, reorder/add/remove tiles, copy PNG `⌘C`, export single, and batch export).
