import Foundation

public enum WebEditorHTML {
    public static func renderPage(initialProjectID: UUID?, initialShotID: UUID?) -> String {
        let initProjJSON = initialProjectID.map { "\"\($0.uuidString)\"" } ?? "null"
        let initShotJSON = initialShotID.map { "\"\($0.uuidString)\"" } ?? "null"

        return template
            .replacingOccurrences(of: "__INIT_PROJECT_ID__", with: initProjJSON)
            .replacingOccurrences(of: "__INIT_SHOT_ID__", with: initShotJSON)
    }

    private static let template = #"""
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>TutorShot Web Canvas — 本地离线微调画布</title>
<style>
  :root {
    --bg: #111318;
    --panel: #181b22;
    --panel-2: #1f242e;
    --border: #2b313e;
    --text: #eef1f6;
    --muted: #9aa3b2;
    --accent: #3b82f6;
    --danger: #ef4444;
    --ok: #22c55e;
    --warn: #f59e0b;
    --purple: #a855f7;
  }
  * { box-sizing: border-box; }
  html, body { margin: 0; padding: 0; height: 100%; background: var(--bg); color: var(--text); font: 13px/1.45 -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif; overflow: hidden; user-select: none; }
  button, select, input { font: inherit; color: var(--text); }
  .app { display: grid; grid-template-rows: 48px 1fr; height: 100vh; }

  /* Top Toolbar */
  .topbar { display: flex; align-items: center; gap: 8px; padding: 0 12px; background: var(--panel); border-bottom: 1px solid var(--border); overflow-x: auto; }
  .brand { font-weight: 700; font-size: 13px; letter-spacing: 0.2px; display: flex; align-items: center; gap: 6px; padding-right: 8px; border-right: 1px solid var(--border); white-space: nowrap; }
  .brand-dot { width: 9px; height: 9px; border-radius: 50%; background: var(--danger); box-shadow: 0 0 0 3px rgba(239,68,68,.22); }
  .tool-group { display: flex; align-items: center; gap: 4px; padding-right: 8px; border-right: 1px solid var(--border); }
  .btn { background: var(--panel-2); border: 1px solid var(--border); border-radius: 6px; padding: 5px 9px; cursor: pointer; display: inline-flex; align-items: center; gap: 5px; white-space: nowrap; font-size: 12px; transition: background .12s, border-color .12s; }
  .btn:hover { background: #293040; border-color: #3c4557; }
  .btn:disabled { opacity: .45; cursor: not-allowed; }
  .btn.active { background: rgba(59,130,246,.22); border-color: var(--accent); color: #fff; }
  .btn.primary { background: var(--accent); border-color: var(--accent); color: #fff; font-weight: 600; }
  .btn.primary:hover { background: #2563eb; }
  .btn.danger { color: #fca5a5; border-color: rgba(239,68,68,.4); }
  .btn.danger:hover { background: rgba(239,68,68,.2); }
  .btn.sm { padding: 3px 7px; font-size: 11px; }
  .spacer { flex: 1; }
  .status-pill { font-size: 11px; padding: 3px 8px; border-radius: 999px; background: var(--panel-2); border: 1px solid var(--border); color: var(--muted); white-space: nowrap; }
  .status-pill.dirty { color: var(--warn); border-color: rgba(245,158,11,.45); }
  .status-pill.saved { color: var(--ok); border-color: rgba(34,197,94,.45); }

  /* 3-Column Body */
  .main { display: grid; grid-template-columns: 236px 1fr 296px; min-height: 0; }

  /* Left Sidebar */
  .sidebar { background: var(--panel); border-right: 1px solid var(--border); display: flex; flex-direction: column; min-height: 0; }
  .sidebar-head { padding: 10px; border-bottom: 1px solid var(--border); display: flex; flex-direction: column; gap: 6px; }
  .row { display: flex; align-items: center; gap: 6px; }
  .select, .input { background: var(--bg); border: 1px solid var(--border); border-radius: 6px; padding: 5px 8px; font-size: 12px; width: 100%; outline: none; }
  .select:focus, .input:focus { border-color: var(--accent); }
  .list-scroll { flex: 1; overflow-y: auto; padding: 8px; display: flex; flex-direction: column; gap: 6px; }
  .list-label { font-size: 11px; font-weight: 600; color: var(--muted); padding: 4px 4px 2px; text-transform: uppercase; letter-spacing: 0.4px; }
  .thumb-card { background: var(--panel-2); border: 1px solid var(--border); border-radius: 8px; padding: 6px; cursor: pointer; display: flex; flex-direction: column; gap: 5px; transition: border-color .12s, background .12s; }
  .thumb-card:hover { border-color: #4b5568; }
  .thumb-card.active { border-color: var(--accent); background: rgba(59,130,246,.14); }
  .thumb-card.composite.active { border-color: var(--purple); background: rgba(168,85,247,.14); }
  .thumb-img-wrap { width: 100%; aspect-ratio: 4/3; background: #0b0d11; border-radius: 5px; overflow: hidden; display: flex; align-items: center; justify-content: center; }
  .thumb-img-wrap img { max-width: 100%; max-height: 100%; object-fit: contain; display: block; }
  .thumb-meta { display: flex; align-items: center; justify-content: space-between; gap: 4px; font-size: 11px; }
  .thumb-title { font-weight: 500; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .thumb-sub { color: var(--muted); font-size: 10px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }

  /* Center Canvas Area */
  .stage-wrap { display: flex; flex-direction: column; min-width: 0; min-height: 0; background: radial-gradient(circle at 50% 40%, #191d26, #0f1116); }
  .stage-subbar { display: flex; align-items: center; gap: 8px; padding: 6px 12px; background: rgba(24,27,34,.85); border-bottom: 1px solid var(--border); font-size: 11px; color: var(--muted); flex-wrap: wrap; }
  .stage-viewport { flex: 1; position: relative; overflow: auto; display: flex; align-items: center; justify-content: center; padding: 20px; }
  #editorCanvas { background: #fff; box-shadow: 0 12px 36px rgba(0,0,0,.55); cursor: crosshair; display: block; }
  #previewImg { max-width: 100%; max-height: 100%; object-fit: contain; box-shadow: 0 12px 36px rgba(0,0,0,.55); display: none; background: #fff; }
  .empty-state { color: var(--muted); text-align: center; padding: 40px; display: flex; flex-direction: column; align-items: center; gap: 12px; }
  .sidebar-import-btn { width: 100%; justify-content: center; background: rgba(59,130,246,.14); border-color: rgba(59,130,246,.45); color: #dbeafe; font-weight: 500; }
  .sidebar-import-btn:hover { background: rgba(59,130,246,.26); border-color: var(--accent); color: #fff; }
  .drop-overlay { position: fixed; inset: 0; background: rgba(15,23,42,.78); backdrop-filter: blur(4px); display: none; align-items: center; justify-content: center; z-index: 90; pointer-events: none; padding: 24px; }
  .drop-overlay.show { display: flex; }
  .drop-overlay-card { border: 2px dashed var(--accent); border-radius: 16px; background: rgba(24,27,34,.92); padding: 32px 44px; text-align: center; display: flex; flex-direction: column; gap: 8px; box-shadow: 0 18px 48px rgba(0,0,0,.55); }
  .drop-overlay-title { font-size: 16px; font-weight: 700; color: #fff; }
  .drop-overlay-sub { font-size: 12px; color: var(--muted); }
  .ratio-badge { padding: 2px 7px; border-radius: 999px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 11px; }
  .ratio-badge.ok { background: rgba(34,197,94,.16); color: #86efac; border: 1px solid rgba(34,197,94,.35); }
  .ratio-badge.warn { background: rgba(245,158,11,.16); color: #fcd34d; border: 1px solid rgba(245,158,11,.35); }

  /* Right Inspector */
  .inspector { background: var(--panel); border-left: 1px solid var(--border); overflow-y: auto; padding: 12px; display: flex; flex-direction: column; gap: 12px; }
  .section { background: var(--panel-2); border: 1px solid var(--border); border-radius: 8px; padding: 10px; display: flex; flex-direction: column; gap: 8px; }
  .section-title { font-size: 11px; font-weight: 700; color: var(--muted); letter-spacing: 0.3px; display: flex; align-items: center; justify-content: space-between; }
  .field { display: flex; align-items: center; justify-content: space-between; gap: 8px; font-size: 12px; }
  .field label { color: var(--muted); white-space: nowrap; }
  .swatches { display: flex; gap: 5px; align-items: center; }
  .swatch { width: 17px; height: 17px; border-radius: 50%; border: 2px solid rgba(255,255,255,.22); cursor: pointer; padding: 0; }
  .swatch.active { border-color: #fff; transform: scale(1.12); }
  .seg { display: grid; grid-auto-flow: column; grid-auto-columns: 1fr; gap: 4px; }
  .seg .btn { justify-content: center; padding: 4px 4px; font-size: 11px; }
  .hint { font-size: 11px; color: var(--muted); line-height: 1.4; }
  .toast { position: fixed; bottom: 16px; left: 50%; transform: translateX(-50%); background: #1e293b; border: 1px solid #334155; color: #f8fafc; padding: 8px 14px; border-radius: 8px; font-size: 12px; box-shadow: 0 8px 24px rgba(0,0,0,.45); opacity: 0; pointer-events: none; transition: opacity .18s; z-index: 99; }
  .toast.show { opacity: 1; }
  .mono { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
</style>
</head>
<body>
<div class="app">
  <!-- Top Toolbar -->
  <header class="topbar">
    <div class="brand"><span class="brand-dot"></span>TutorShot Web Canvas</div>

    <div class="tool-group" id="toolGroup">
      <button class="btn active" data-tool="select" title="选择/拖拽/缩放标注 (V)">选择 <span class="mono">V</span></button>
      <button class="btn" data-tool="crop" title="拖拽裁剪框 (C)">裁剪 <span class="mono">C</span></button>
      <button class="btn" data-tool="rectangle" title="红框 (R)">红框 <span class="mono">R</span></button>
      <button class="btn" data-tool="ellipse" title="椭圆 (O)">椭圆 <span class="mono">O</span></button>
      <button class="btn" data-tool="arrow" title="箭头 (A)">箭头 <span class="mono">A</span></button>
      <button class="btn" data-tool="stepBadge" title="步骤圆标 (N)">序号 <span class="mono">N</span></button>
      <button class="btn" data-tool="blur" title="隐私打码 (B)">打码 <span class="mono">B</span></button>
      <button class="btn" data-tool="cursor" title="定位光标 (M)">光标 <span class="mono">M</span></button>
    </div>

    <div class="tool-group">
      <button class="btn" id="btnUndo" title="撤销 (⌘Z)">撤销</button>
      <button class="btn danger" id="btnDeleteAnn" title="删除选中标注 (Delete)">删标注</button>
    </div>

    <div class="tool-group">
      <button class="btn" id="btnRenderPreview" title="切换后端 RenderEngine 像素级渲染预览">RenderEngine 真图预览</button>
    </div>

    <div class="spacer"></div>
    <span class="status-pill" id="saveStatus">已同步</span>
    <button class="btn primary" id="btnSave" title="保存到 project.json (⌘S)">保存</button>
    <button class="btn" id="btnDownload" title="导出并下载最终 PNG/JPEG">下载成图</button>
  </header>

  <!-- Main 3-column Workbench -->
  <div class="main">
    <!-- Left Sidebar -->
    <aside class="sidebar">
      <div class="sidebar-head">
        <div class="row">
          <select class="select" id="projectSelect"></select>
          <button class="btn sm" id="btnReload" title="从磁盘重新加载 project.json">↻</button>
        </div>
        <button class="btn sm sidebar-import-btn" id="btnImportImages" title="导入一张或多张本地图片（也支持直接拖入窗口）">＋ 导入本地图片</button>
        <input type="file" id="importFileInput" accept="image/*" multiple style="display:none" />
      </div>
      <div class="list-scroll" id="sidebarList"></div>
    </aside>

    <!-- Center Stage -->
    <main class="stage-wrap">
      <div class="stage-subbar" id="stageSubbar">
        <span id="shotMetaText">请选择左侧截图</span>
        <span class="ratio-badge ok" id="framingBadge" style="display:none"></span>
        <div class="spacer"></div>
        <button class="btn sm" id="btnZoomOut">-</button>
        <span class="mono" id="zoomLabel">适配</span>
        <button class="btn sm" id="btnZoomIn">+</button>
        <button class="btn sm" id="btnZoomFit">适配窗口</button>
      </div>
      <div class="stage-viewport" id="stageViewport">
        <canvas id="editorCanvas"></canvas>
        <img id="previewImg" alt="RenderEngine 渲染预览" />
        <div class="empty-state" id="emptyState" style="display:none">
          <div style="font-size:15px;font-weight:600;color:var(--text)">当前项目暂无图片</div>
          <div>可直接拖拽 PNG / JPG / HEIC / WebP 图片到窗口，或点击下方按钮导入</div>
          <div><button class="btn primary" id="btnEmptyImport">＋ 导入本地图片</button></div>
          <div style="font-size:11px;opacity:.75">也可在终端运行 <code>tutorshot capture</code> 抓拍应用窗口</div>
        </div>
      </div>
    </main>

    <!-- Right Inspector -->
    <aside class="inspector" id="inspectorPanel">
      <div class="section">
        <div class="section-title"><span>风格预设</span><span class="mono" id="presetSpecBadge"></span></div>
        <select class="select" id="presetSelect"></select>
        <div class="field">
          <label>截图标题</label>
          <input class="input" id="shotTitleInput" placeholder="步骤标题" />
        </div>
      </div>

      <div class="section" id="cropSection">
        <div class="section-title"><span>裁剪比例（公众号护栏 4:3 ~ 2:1）</span></div>
        <div class="seg" id="cropRatioGroup">
          <button class="btn active" data-ratio="free">自由</button>
          <button class="btn" data-ratio="4:3">4:3</button>
          <button class="btn" data-ratio="16:10">16:10</button>
          <button class="btn" data-ratio="2:1">2:1</button>
        </div>
        <div class="row">
          <button class="btn sm" id="btnStartCrop" style="flex:1">进入裁剪工具 (C)</button>
          <button class="btn sm danger" id="btnClearCrop">清除裁剪</button>
        </div>
        <div class="hint" id="cropInfoHint">未裁剪（使用整窗原图）</div>
      </div>

      <div class="section" id="styleSection">
        <div class="section-title"><span>单图外框 &amp; 光标微调</span><button class="btn sm" id="btnResetStyle">恢复预设</button></div>
        <div class="field">
          <label>外框宽度</label>
          <div class="seg" style="width:156px" id="borderPxGroup">
            <button class="btn" data-bw="0">0px</button>
            <button class="btn" data-bw="1">1px</button>
            <button class="btn" data-bw="2">2px</button>
            <button class="btn" data-bw="4">4px</button>
          </div>
        </div>
        <div class="field">
          <label>外框颜色</label>
          <input type="color" id="borderColorInput" value="#D0D7DE" style="width:42px;height:24px;border:none;background:none;cursor:pointer" />
        </div>
        <div class="field">
          <label>纯色留边 (px)</label>
          <input type="number" class="input" id="paddingPxInput" min="0" max="128" style="width:76px" />
        </div>
        <div class="field">
          <label>显示光标</label>
          <input type="checkbox" id="cursorVisibleInput" />
        </div>
        <div class="field">
          <label>光标形状</label>
          <select class="select" id="cursorShapeSelect" style="width:156px">
            <option value="targetCircle">带圆心的圆形</option>
            <option value="hollowRing">空心圆环</option>
            <option value="solidDot">实心圆点</option>
            <option value="spotlight">高亮光晕圆</option>
            <option value="arrow">矢量箭头</option>
          </select>
        </div>
        <div class="field">
          <label>光标大小</label>
          <input type="number" class="input" id="cursorDiamInput" min="16" max="96" style="width:76px" />
        </div>
      </div>

      <div class="section" id="annotationSection" style="display:none">
        <div class="section-title"><span id="annSectionTitle">选中标注</span><button class="btn sm danger" id="btnInspectorDelAnn">删除</button></div>
        <div class="field" id="annColorRow">
          <label>颜色</label>
          <div class="swatches" id="annSwatches">
            <button class="swatch" data-hex="#EF4444" style="background:#EF4444"></button>
            <button class="swatch" data-hex="#F97316" style="background:#F97316"></button>
            <button class="swatch" data-hex="#2563EB" style="background:#2563EB"></button>
            <button class="swatch" data-hex="#16A34A" style="background:#16A34A"></button>
            <input type="color" id="annColorPicker" value="#EF4444" style="width:26px;height:22px;border:none;background:none;cursor:pointer" />
          </div>
        </div>
        <div class="field" id="annLineWidthRow">
          <label>线宽</label>
          <input type="number" class="input" id="annLineWidthInput" min="1" max="14" step="0.5" style="width:76px" />
        </div>
        <div class="field" id="annStepNumRow" style="display:none">
          <label>步骤数字</label>
          <input type="number" class="input" id="annStepNumInput" min="1" max="99" style="width:76px" />
        </div>
        <div class="field" id="annBlurKindRow" style="display:none">
          <label>打码方式</label>
          <select class="select" id="annBlurKindSelect" style="width:140px">
            <option value="gaussian">高斯模糊</option>
            <option value="pixelate">像素马赛克</option>
          </select>
        </div>
        <div class="field" id="annBlurIntensityRow" style="display:none">
          <label>模糊强度</label>
          <input type="number" class="input" id="annBlurIntensityInput" min="4" max="40" style="width:76px" />
        </div>
      </div>

      <div class="section">
        <div class="section-title"><span>批量导出到本地目录</span></div>
        <input class="input mono" id="exportDirInput" placeholder="~/Desktop/tutorial-images" />
        <button class="btn" id="btnBatchExport">导出当前项目全部图片</button>
        <div class="hint" id="exportHint">渲染完全复用 TutorShotCore.RenderEngine，与 CLI 导出像素级一致。</div>
      </div>
    </aside>
  </div>
</div>
<div class="drop-overlay" id="dropOverlay">
  <div class="drop-overlay-card">
    <div class="drop-overlay-title">松开即可导入本地图片</div>
    <div class="drop-overlay-sub">支持一次拖入多张 PNG / JPG / HEIC / WebP / TIFF 图片到当前项目</div>
  </div>
</div>
<div class="toast" id="toast"></div>

<script>
const INIT_PROJECT_ID = __INIT_PROJECT_ID__;
const INIT_SHOT_ID = __INIT_SHOT_ID__;

const S = {
  presets: [],
  projects: [],
  project: null,
  activeProjectID: null,
  activePresetID: null,
  mode: 'shot', // 'shot' | 'composite'
  shotID: null,
  compositeID: null,
  tool: 'select',
  cropRatio: 'free',
  selectedAnnID: null,
  previewRenderMode: false,
  dirty: false,
  zoom: null, // null = fit
  rawImg: null,
  rawImgShotID: null,
  undoStack: [],
  drag: null,
  thumbBust: Date.now(),
  isImporting: false
};

const $ = (id) => document.getElementById(id);
const canvas = $('editorCanvas');
const ctx = canvas.getContext('2d');
const previewImg = $('previewImg');

// ---- Color Helpers (Swift ColorRGBA <-> Hex) ----
function rgbaToHex(c) {
  if (!c) return '#EF4444';
  const r = Math.round(Math.min(1, Math.max(0, c.r)) * 255);
  const g = Math.round(Math.min(1, Math.max(0, c.g)) * 255);
  const b = Math.round(Math.min(1, Math.max(0, c.b)) * 255);
  return '#' + [r, g, b].map(v => v.toString(16).padStart(2, '0')).join('').toUpperCase();
}
function hexToRgba(hex, a = 1.0) {
  const clean = (hex || '#EF4444').replace(/[^0-9a-fA-F]/g, '');
  const n = parseInt(clean.length === 6 ? clean : 'EF4444', 16);
  return { r: ((n >> 16) & 255) / 255, g: ((n >> 8) & 255) / 255, b: (n & 255) / 255, a };
}
function rgbaCSS(c, alphaOverride) {
  if (!c) return 'rgba(239,68,68,1)';
  const a = alphaOverride !== undefined ? alphaOverride : (c.a ?? 1);
  return `rgba(${Math.round(c.r*255)},${Math.round(c.g*255)},${Math.round(c.b*255)},${a})`;
}
function uuid() {
  if (crypto && crypto.randomUUID) return crypto.randomUUID().toUpperCase();
  return 'XXXXXXXX-XXXX-4XXX-YXXX-XXXXXXXXXXXX'.replace(/[XY]/g, ch => {
    const r = Math.random() * 16 | 0;
    return (ch === 'X' ? r : (r & 0x3 | 0x8)).toString(16).toUpperCase();
  });
}
function clamp(v, lo, hi) { return Math.min(hi, Math.max(lo, v)); }
function toast(msg) {
  const el = $('toast');
  el.textContent = msg;
  el.classList.add('show');
  clearTimeout(toast._t);
  toast._t = setTimeout(() => el.classList.remove('show'), 2400);
}

// ---- Current Model Accessors ----
function currentShot() {
  if (!S.project || S.mode !== 'shot') return null;
  return S.project.shots.find(s => s.id === S.shotID) || null;
}
function currentComposite() {
  if (!S.project || S.mode !== 'composite') return null;
  return S.project.composites.find(c => c.id === S.compositeID) || null;
}
function presetById(id) {
  return S.presets.find(p => p.id === id) || S.presets[0] || null;
}
function effectiveFrame(shot) {
  const p = presetById(shot.presetID);
  return (shot.styleOverride && shot.styleOverride.frameStyle) || (p && p.frameStyle) || { borderWidthPx: 1, borderColor: hexToRgba('#D0D7DE'), paddingPx: 0, backgroundColor: hexToRgba('#FFFFFF'), cornerMode: { fillCornersOpaque: {} } };
}
function effectiveCursor(shot) {
  const p = presetById(shot.presetID);
  return (shot.styleOverride && shot.styleOverride.cursorStyle) || (p && p.cursorStyle) || { isVisible: true, shape: 'targetCircle', diameter: 36, ringLineWidth: 2.5, centerDotRadius: 4, primaryColor: hexToRgba('#EF4444'), accentColor: hexToRgba('#FFFFFF'), fillOpacity: 0.14 };
}
function scaleModeText(m) {
  if (!m) return '';
  if ('original' in m) return '原图';
  if ('logical1x' in m) return '1x';
  if ('fixedWidth' in m) return `定宽 ${m.fixedWidth._0}px`;
  if ('maxWidth' in m) return `限宽 ${m.maxWidth._0}px`;
  return '';
}

function setDirty(flag) {
  S.dirty = flag;
  const el = $('saveStatus');
  if (flag) {
    el.textContent = '未保存变更';
    el.className = 'status-pill dirty';
  } else {
    el.textContent = '已同步到磁盘';
    el.className = 'status-pill saved';
  }
}

function pushUndo() {
  const shot = currentShot();
  if (!shot) return;
  S.undoStack.push(JSON.stringify({
    title: shot.title,
    presetID: shot.presetID,
    cropRect: shot.cropRect || null,
    annotations: shot.annotations || [],
    capturedCursor: shot.capturedCursor || null,
    styleOverride: shot.styleOverride || null
  }));
  if (S.undoStack.length > 40) S.undoStack.shift();
}

function undo() {
  const shot = currentShot();
  if (!shot || S.undoStack.length === 0) return;
  const snap = JSON.parse(S.undoStack.pop());
  Object.assign(shot, snap);
  S.selectedAnnID = null;
  setDirty(true);
  syncInspector();
  drawCanvas();
  if (S.previewRenderMode) saveCurrentShot(true);
}

// ---- API Calls ----
async function fetchState(projectID) {
  const q = projectID ? `?project=${encodeURIComponent(projectID)}` : '';
  const res = await fetch(`/api/state${q}`);
  const data = await res.json();
  if (!data.ok) { toast('加载失败：' + (data.error || '未知错误')); return; }
  S.presets = data.presets || [];
  S.projects = data.projects || [];
  S.project = data.project;
  S.activeProjectID = data.activeProjectID;
  S.activePresetID = data.activePresetID;

  // Choose initial shot
  const shots = S.project.shots || [];
  const composites = S.project.composites || [];
  if (INIT_SHOT_ID && !S._appliedInitShot && shots.some(s => s.id === INIT_SHOT_ID)) {
    S.mode = 'shot';
    S.shotID = INIT_SHOT_ID;
    S._appliedInitShot = true;
  } else if (S.mode === 'shot' && shots.some(s => s.id === S.shotID)) {
    // keep
  } else if (S.mode === 'composite' && composites.some(c => c.id === S.compositeID)) {
    // keep
  } else if (data.selectedShotID && shots.some(s => s.id === data.selectedShotID)) {
    S.mode = 'shot';
    S.shotID = data.selectedShotID;
  } else if (shots.length > 0) {
    S.mode = 'shot';
    S.shotID = shots[shots.length - 1].id;
  } else if (composites.length > 0) {
    S.mode = 'composite';
    S.compositeID = composites[0].id;
  } else {
    S.shotID = null;
    S.compositeID = null;
  }

  S.selectedAnnID = null;
  S.undoStack = [];
  setDirty(false);
  renderProjectSelect();
  renderSidebar();
  renderPresetSelect();
  await loadActiveItem();
}

async function saveCurrentShot(refreshPreview = false) {
  const shot = currentShot();
  if (!shot || !S.project) return true;
  const payload = {
    title: shot.title,
    presetID: shot.presetID,
    cropRect: shot.cropRect || null,
    clearCrop: !shot.cropRect,
    annotations: shot.annotations || [],
    capturedCursor: shot.capturedCursor || null,
    styleOverride: shot.styleOverride || null,
    clearStyleOverride: !shot.styleOverride
  };
  const res = await fetch(`/api/projects/${S.project.id}/shots/${shot.id}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload)
  });
  const data = await res.json();
  if (!data.ok) { toast('保存失败：' + (data.error || '未知错误')); return false; }
  setDirty(false);
  S.thumbBust = Date.now();
  renderSidebar();
  if (refreshPreview || S.previewRenderMode) {
    await refreshBackendPreview();
  }
  return true;
}

async function refreshBackendPreview() {
  if (!S.project) return;
  let url = '';
  if (S.mode === 'shot' && S.shotID) {
    url = `/api/projects/${S.project.id}/shots/${S.shotID}/render?t=${Date.now()}`;
  } else if (S.mode === 'composite' && S.compositeID) {
    url = `/api/projects/${S.project.id}/composites/${S.compositeID}/render?t=${Date.now()}`;
  } else {
    return;
  }
  const res = await fetch(url);
  if (!res.ok) { toast('后端渲染预览失败'); return; }
  const w = res.headers.get('X-Rendered-Width');
  const h = res.headers.get('X-Rendered-Height');
  const blob = await res.blob();
  const objURL = URL.createObjectURL(blob);
  if (previewImg._objURL) URL.revokeObjectURL(previewImg._objURL);
  previewImg._objURL = objURL;
  previewImg.src = objURL;
  if (w && h) {
    const ratio = (Number(w) / Number(h)).toFixed(2);
    $('shotMetaText').textContent = `RenderEngine 真图输出：${w} × ${h} px (${ratio}:1)`;
  }
}

// ---- UI Rendering ----
function renderProjectSelect() {
  const sel = $('projectSelect');
  sel.innerHTML = '';
  for (const p of S.projects) {
    const opt = document.createElement('option');
    opt.value = p.id;
    opt.textContent = `${p.name} (${p.shotCount}图${p.compositeCount ? ` · ${p.compositeCount}拼` : ''})`;
    if (p.id === S.activeProjectID) opt.selected = true;
    sel.appendChild(opt);
  }
}

function renderPresetSelect() {
  const sel = $('presetSelect');
  sel.innerHTML = '';
  for (const p of S.presets) {
    const opt = document.createElement('option');
    opt.value = p.id;
    opt.textContent = p.name;
    sel.appendChild(opt);
  }
  syncInspector();
}

function renderSidebar() {
  const box = $('sidebarList');
  box.innerHTML = '';
  if (!S.project) return;
  const shots = S.project.shots || [];
  const composites = S.project.composites || [];

  const shotHdr = document.createElement('div');
  shotHdr.className = 'list-label';
  shotHdr.textContent = `单张截图 (${shots.length})`;
  box.appendChild(shotHdr);

  shots.forEach((shot, i) => {
    const card = document.createElement('div');
    card.className = 'thumb-card' + (S.mode === 'shot' && S.shotID === shot.id ? ' active' : '');
    card.onclick = async () => {
      if (S.dirty) await saveCurrentShot(false);
      S.mode = 'shot';
      S.shotID = shot.id;
      S.selectedAnnID = null;
      S.undoStack = [];
      S.previewRenderMode = false;
      $('btnRenderPreview').classList.remove('active');
      renderSidebar();
      await loadActiveItem();
    };
    card.innerHTML = `
      <div class="thumb-img-wrap"><img loading="lazy" src="/api/projects/${S.project.id}/shots/${shot.id}/render?width=320&t=${S.thumbBust}" /></div>
      <div class="thumb-meta">
        <span class="thumb-title">${String(i+1).padStart(2,'0')} · ${escapeHTML(shot.title)}</span>
        <span class="thumb-sub">${shot.annotations.length ? shot.annotations.length + '标' : ''}</span>
      </div>
      <div class="thumb-sub">${shot.rawPixelWidth}×${shot.rawPixelHeight}${shot.cropRect ? ' · 已裁' : ''}</div>
    `;
    box.appendChild(card);
  });

  if (composites.length > 0) {
    const compHdr = document.createElement('div');
    compHdr.className = 'list-label';
    compHdr.textContent = `步骤拼图 (${composites.length})`;
    box.appendChild(compHdr);

    composites.forEach((comp, i) => {
      const card = document.createElement('div');
      card.className = 'thumb-card composite' + (S.mode === 'composite' && S.compositeID === comp.id ? ' active' : '');
      card.onclick = async () => {
        if (S.dirty) await saveCurrentShot(false);
        S.mode = 'composite';
        S.compositeID = comp.id;
        S.selectedAnnID = null;
        S.previewRenderMode = true;
        renderSidebar();
        await loadActiveItem();
      };
      card.innerHTML = `
        <div class="thumb-img-wrap"><img loading="lazy" src="/api/projects/${S.project.id}/composites/${comp.id}/render?width=320&t=${S.thumbBust}" /></div>
        <div class="thumb-meta">
          <span class="thumb-title">${escapeHTML(comp.title)}</span>
          <span class="thumb-sub">${comp.tiles.length}图</span>
        </div>
      `;
      box.appendChild(card);
    });
  }
}

function escapeHTML(str) {
  return String(str || '').replace(/[&<>"']/g, m => ({ '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;' }[m]));
}

async function loadActiveItem() {
  if (S.mode === 'composite') {
    const comp = currentComposite();
    canvas.style.display = 'none';
    $('emptyState').style.display = comp ? 'none' : 'flex';
    previewImg.style.display = comp ? 'block' : 'none';
    syncInspector();
    if (comp) await refreshBackendPreview();
    return;
  }

  const shot = currentShot();
  if (!shot) {
    canvas.style.display = 'none';
    previewImg.style.display = 'none';
    $('emptyState').style.display = 'flex';
    syncInspector();
    return;
  }
  $('emptyState').style.display = 'none';

  if (S.previewRenderMode) {
    canvas.style.display = 'none';
    previewImg.style.display = 'block';
    syncInspector();
    await refreshBackendPreview();
    return;
  }

  previewImg.style.display = 'none';
  canvas.style.display = 'block';

  if (S.rawImgShotID !== shot.id) {
    S.rawImg = null;
    const img = new Image();
    img.src = `/api/projects/${S.project.id}/shots/${shot.id}/raw?t=${S.thumbBust}`;
    await new Promise(resolve => {
      img.onload = () => { S.rawImg = img; S.rawImgShotID = shot.id; resolve(); };
      img.onerror = () => resolve();
    });
  }
  syncInspector();
  drawCanvas();
}

function syncInspector() {
  const shot = currentShot();
  const isShot = !!shot;
  $('cropSection').style.display = isShot ? 'flex' : 'none';
  $('styleSection').style.display = isShot ? 'flex' : 'none';
  $('shotTitleInput').disabled = !isShot;
  $('presetSelect').disabled = !isShot;

  if (!isShot) {
    const comp = currentComposite();
    $('annotationSection').style.display = 'none';
    $('framingBadge').style.display = 'none';
    if (comp) {
      $('shotTitleInput').value = comp.title;
      $('shotMetaText').textContent = `拼图：${comp.title} · ${comp.tiles.length} 图 · ${comp.style.layout}`;
    }
    return;
  }

  $('shotTitleInput').value = shot.title;
  $('presetSelect').value = shot.presetID;
  const preset = presetById(shot.presetID);
  $('presetSpecBadge').textContent = preset ? scaleModeText(preset.exportSpec.scaleMode) : '';

  const frame = effectiveFrame(shot);
  const cursor = effectiveCursor(shot);
  document.querySelectorAll('#borderPxGroup .btn').forEach(b => {
    b.classList.toggle('active', Number(b.dataset.bw) === frame.borderWidthPx);
  });
  $('borderColorInput').value = rgbaToHex(frame.borderColor);
  $('paddingPxInput').value = frame.paddingPx;
  $('cursorVisibleInput').checked = !!cursor.isVisible;
  $('cursorShapeSelect').value = cursor.shape;
  $('cursorDiamInput').value = Math.round(cursor.diameter || 36);

  // Crop & WeChat framing guardrail readout
  const rawW = shot.rawPixelWidth || (S.rawImg ? S.rawImg.naturalWidth : 1440);
  const rawH = shot.rawPixelHeight || (S.rawImg ? S.rawImg.naturalHeight : 1080);
  const cr = shot.cropRect;
  const cw = cr ? Math.round(cr.width * rawW) : rawW;
  const ch = cr ? Math.round(cr.height * rawH) : rawH;
  const ratio = cw / Math.max(1, ch);
  $('shotMetaText').textContent = `${shot.sourceAppName} · 原图 ${rawW}×${rawH} px${cr ? ` → 裁切 ${cw}×${ch} px` : ''}`;
  const badge = $('framingBadge');
  badge.style.display = 'inline-block';
  const ratioOk = ratio >= 1.30 && ratio <= 2.05;
  const widthOk = cw >= 900;
  badge.className = 'ratio-badge ' + (ratioOk && widthOk ? 'ok' : 'warn');
  badge.textContent = `${cw}×${ch} (${ratio.toFixed(2)}:1)` + (ratioOk && widthOk ? ' ✓ 符合公众号护栏' : (!widthOk ? ' ⚠ 宽度<900px' : ' ⚠ 超出 4:3~2:1'));
  $('cropInfoHint').textContent = cr
    ? `当前裁剪区：x=${(cr.x*100).toFixed(1)}% y=${(cr.y*100).toFixed(1)}% · ${cw}×${ch} px (${ratio.toFixed(2)}:1)`
    : '未裁剪（使用整窗原图）';

  // Selected annotation inspector
  const ann = (shot.annotations || []).find(a => a.id === S.selectedAnnID);
  const annSec = $('annotationSection');
  if (!ann) {
    annSec.style.display = 'none';
  } else {
    annSec.style.display = 'flex';
    const names = { rectangle:'红框', ellipse:'椭圆', arrow:'箭头', stepBadge:'步骤序号', blur:'隐私打码' };
    $('annSectionTitle').textContent = `选中标注 · ${names[ann.kind] || ann.kind}`;
    const isBlur = ann.kind === 'blur';
    const isBadge = ann.kind === 'stepBadge';
    $('annColorRow').style.display = isBlur ? 'none' : 'flex';
    $('annLineWidthRow').style.display = (isBlur || isBadge) ? 'none' : 'flex';
    $('annStepNumRow').style.display = isBadge ? 'flex' : 'none';
    $('annBlurKindRow').style.display = isBlur ? 'flex' : 'none';
    $('annBlurIntensityRow').style.display = isBlur ? 'flex' : 'none';

    const hex = rgbaToHex(ann.color);
    $('annColorPicker').value = hex;
    document.querySelectorAll('#annSwatches .swatch').forEach(sw => sw.classList.toggle('active', sw.dataset.hex === hex));
    $('annLineWidthInput').value = ann.lineWidth;
    $('annStepNumInput').value = ann.stepNumber;
    $('annBlurKindSelect').value = ann.blurKind || 'gaussian';
    $('annBlurIntensityInput').value = ann.blurIntensity || 14;
  }
}

// ---- Canvas Geometry & Rendering ----
function computeCanvasDisplaySize() {
  const shot = currentShot();
  if (!shot || !S.rawImg) return { w: 800, h: 600, scale: 1 };
  const vp = $('stageViewport');
  const maxW = Math.max(320, vp.clientWidth - 44);
  const maxH = Math.max(240, vp.clientHeight - 44);
  const natW = S.rawImg.naturalWidth;
  const natH = S.rawImg.naturalHeight;
  const fitScale = Math.min(maxW / natW, maxH / natH, 1.0);
  const scale = S.zoom === null ? fitScale : S.zoom;
  $('zoomLabel').textContent = S.zoom === null ? `适配 (${Math.round(fitScale*100)}%)` : `${Math.round(scale*100)}%`;
  return { w: Math.round(natW * scale), h: Math.round(natH * scale), scale };
}

function drawCanvas() {
  const shot = currentShot();
  if (!shot || !S.rawImg || S.previewRenderMode) return;
  const { w, h, scale } = computeCanvasDisplaySize();
  const dpr = window.devicePixelRatio || 1;
  canvas.style.width = w + 'px';
  canvas.style.height = h + 'px';
  canvas.width = Math.round(w * dpr);
  canvas.height = Math.round(h * dpr);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

  // 1. Raw image
  ctx.clearRect(0, 0, w, h);
  ctx.drawImage(S.rawImg, 0, 0, w, h);

  const logicalW = (shot.rawPixelWidth || S.rawImg.naturalWidth) / Math.max(1, shot.backingScale || 1);
  const vScale = w / Math.max(1, logicalW);

  // 2. Annotations
  for (const ann of (shot.annotations || [])) {
    drawAnnotation(ann, w, h, vScale, ann.id === S.selectedAnnID);
  }

  // 3. Cursor (skip unmoved cursors captured outside window, matching RenderEngine)
  const curStyle = effectiveCursor(shot);
  const cc = shot.capturedCursor;
  const cursorMoved = cc && cc.originalPosition && cc.currentPosition &&
    (cc.currentPosition.x !== cc.originalPosition.x || cc.currentPosition.y !== cc.originalPosition.y);
  if (curStyle.isVisible && cc && cc.currentPosition && (cc.wasInsideWindow !== false || cursorMoved)) {
    const p = cc.currentPosition;
    drawCursor(p.x * w, p.y * h, curStyle, vScale);
  }

  // 4. Crop overlay
  if (shot.cropRect) {
    const cr = shot.cropRect;
    const rx = cr.x * w, ry = cr.y * h, rw = cr.width * w, rh = cr.height * h;
    ctx.save();
    ctx.fillStyle = 'rgba(0,0,0,0.48)';
    ctx.beginPath();
    ctx.rect(0, 0, w, h);
    ctx.rect(rx, ry, rw, rh);
    ctx.fill('evenodd');

    ctx.strokeStyle = '#38bdf8';
    ctx.lineWidth = 2;
    ctx.setLineDash([6, 4]);
    ctx.strokeRect(rx, ry, rw, rh);
    ctx.setLineDash([]);

    // Rule of thirds subtle lines when in crop tool
    if (S.tool === 'crop') {
      ctx.strokeStyle = 'rgba(56,189,248,0.35)';
      ctx.lineWidth = 1;
      for (let i = 1; i <= 2; i++) {
        ctx.beginPath(); ctx.moveTo(rx + rw * i / 3, ry); ctx.lineTo(rx + rw * i / 3, ry + rh); ctx.stroke();
        ctx.beginPath(); ctx.moveTo(rx, ry + rh * i / 3); ctx.lineTo(rx + rw, ry + rh * i / 3); ctx.stroke();
      }
      drawHandles([[rx,ry],[rx+rw,ry],[rx,ry+rh],[rx+rw,ry+rh]], '#38bdf8');
    }
    ctx.restore();
  }

  // 5. Outer frame preview hint
  const frame = effectiveFrame(shot);
  if (frame.borderWidthPx > 0) {
    ctx.save();
    ctx.strokeStyle = rgbaCSS(frame.borderColor);
    ctx.lineWidth = Math.max(1, frame.borderWidthPx);
    ctx.strokeRect(0.5, 0.5, w - 1, h - 1);
    ctx.restore();
  }
}

function drawAnnotation(ann, w, h, vScale, selected) {
  const lw = Math.max(1.5, (ann.lineWidth || 3) * vScale);
  ctx.save();
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';

  if (ann.kind === 'blur') {
    const x = ann.rect.x * w, y = ann.rect.y * h, rw = ann.rect.width * w, rh = ann.rect.height * h;
    ctx.fillStyle = 'rgba(30, 41, 59, 0.65)';
    ctx.fillRect(x, y, rw, rh);
    ctx.strokeStyle = selected ? '#38bdf8' : 'rgba(255,255,255,0.6)';
    ctx.lineWidth = 1.5;
    ctx.setLineDash([4, 3]);
    ctx.strokeRect(x, y, rw, rh);
    ctx.setLineDash([]);
    ctx.fillStyle = '#e2e8f0';
    ctx.font = '600 11px -apple-system, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(ann.blurKind === 'pixelate' ? '马赛克' : '模糊打码', x + rw/2, y + rh/2);
    if (selected) drawHandles([[x,y],[x+rw,y],[x,y+rh],[x+rw,y+rh]], '#38bdf8');
  } else if (ann.kind === 'rectangle') {
    const x = ann.rect.x * w, y = ann.rect.y * h, rw = ann.rect.width * w, rh = ann.rect.height * h;
    const cr = Math.min((ann.cornerRadius || 6) * vScale, rw/2, rh/2);
    ctx.strokeStyle = rgbaCSS(ann.color);
    ctx.lineWidth = lw;
    roundRectPath(ctx, x, y, rw, rh, cr);
    ctx.stroke();
    if (selected) drawHandles([[x,y],[x+rw,y],[x,y+rh],[x+rw,y+rh]], '#38bdf8');
  } else if (ann.kind === 'ellipse') {
    const x = ann.rect.x * w, y = ann.rect.y * h, rw = ann.rect.width * w, rh = ann.rect.height * h;
    ctx.strokeStyle = rgbaCSS(ann.color);
    ctx.lineWidth = lw;
    ctx.beginPath();
    ctx.ellipse(x + rw/2, y + rh/2, Math.abs(rw/2), Math.abs(rh/2), 0, 0, Math.PI * 2);
    ctx.stroke();
    if (selected) drawHandles([[x,y],[x+rw,y],[x,y+rh],[x+rw,y+rh]], '#38bdf8');
  } else if (ann.kind === 'arrow' && ann.startPoint && ann.endPoint) {
    const sx = ann.startPoint.x * w, sy = ann.startPoint.y * h;
    const ex = ann.endPoint.x * w, ey = ann.endPoint.y * h;
    const dx = ex - sx, dy = ey - sy, len = Math.hypot(dx, dy);
    if (len > 2) {
      const ang = Math.atan2(dy, dx);
      const headLen = Math.min(Math.max(lw * 4.2, 14 * vScale), len * 0.55);
      const headW = Math.max(lw * 3.0, 10 * vScale);
      const shaftEx = ex - Math.cos(ang) * headLen * 0.78;
      const shaftEy = ey - Math.sin(ang) * headLen * 0.78;
      ctx.strokeStyle = rgbaCSS(ann.color);
      ctx.fillStyle = rgbaCSS(ann.color);
      ctx.lineWidth = lw;
      ctx.beginPath(); ctx.moveTo(sx, sy); ctx.lineTo(shaftEx, shaftEy); ctx.stroke();
      const bx = ex - Math.cos(ang) * headLen, by = ey - Math.sin(ang) * headLen;
      const px = -Math.sin(ang), py = Math.cos(ang);
      ctx.beginPath();
      ctx.moveTo(ex, ey);
      ctx.lineTo(bx + px * headW / 2, by + py * headW / 2);
      ctx.lineTo(bx - px * headW / 2, by - py * headW / 2);
      ctx.closePath();
      ctx.fill();
    }
    if (selected) drawHandles([[sx,sy],[ex,ey]], '#38bdf8');
  } else if (ann.kind === 'stepBadge') {
    const cx = (ann.rect.x + ann.rect.width/2) * w;
    const cy = (ann.rect.y + ann.rect.height/2) * h;
    const d = Math.max(16, (ann.badgeSize || 28) * vScale);
    const r = d / 2;
    ctx.fillStyle = rgbaCSS(ann.color);
    ctx.strokeStyle = selected ? '#38bdf8' : 'rgba(255,255,255,0.92)';
    ctx.lineWidth = Math.max(1.5, 2 * vScale);
    ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
    ctx.fillStyle = rgbaCSS(ann.textColor || hexToRgba('#FFFFFF'));
    ctx.font = `700 ${Math.round(d * 0.56)}px -apple-system, sans-serif`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(String(ann.stepNumber || 1), cx, cy + 0.5);
  }
  ctx.restore();
}

function drawCursor(px, py, style, vScale) {
  const d = (style.diameter || 36) * vScale;
  const r = d / 2;
  const rw = Math.max(1, (style.ringLineWidth || 2.5) * vScale);
  const dotR = Math.max(1.5, (style.centerDotRadius || 4) * vScale);
  const halo = Math.max(1, 1.5 * vScale);
  ctx.save();
  if (style.shape === 'targetCircle') {
    if ((style.fillOpacity || 0) > 0.001) {
      ctx.fillStyle = rgbaCSS(style.primaryColor, style.fillOpacity);
      ctx.beginPath(); ctx.arc(px, py, r, 0, Math.PI * 2); ctx.fill();
    }
    ctx.strokeStyle = rgbaCSS(style.accentColor, 0.88);
    ctx.lineWidth = rw + halo * 2;
    ctx.beginPath(); ctx.arc(px, py, r, 0, Math.PI * 2); ctx.stroke();
    ctx.strokeStyle = rgbaCSS(style.primaryColor, 1);
    ctx.lineWidth = rw;
    ctx.beginPath(); ctx.arc(px, py, r, 0, Math.PI * 2); ctx.stroke();
    ctx.fillStyle = rgbaCSS(style.accentColor, 0.95);
    ctx.beginPath(); ctx.arc(px, py, dotR + halo, 0, Math.PI * 2); ctx.fill();
    ctx.fillStyle = rgbaCSS(style.primaryColor, 1);
    ctx.beginPath(); ctx.arc(px, py, dotR, 0, Math.PI * 2); ctx.fill();
  } else if (style.shape === 'hollowRing') {
    ctx.strokeStyle = rgbaCSS(style.accentColor, 0.88);
    ctx.lineWidth = rw + halo * 2;
    ctx.beginPath(); ctx.arc(px, py, r, 0, Math.PI * 2); ctx.stroke();
    ctx.strokeStyle = rgbaCSS(style.primaryColor, 1);
    ctx.lineWidth = rw;
    ctx.beginPath(); ctx.arc(px, py, r, 0, Math.PI * 2); ctx.stroke();
  } else if (style.shape === 'solidDot') {
    const sr = Math.max(dotR * 2, r * 0.45);
    ctx.fillStyle = rgbaCSS(style.primaryColor, 1);
    ctx.strokeStyle = rgbaCSS(style.accentColor, 1);
    ctx.lineWidth = Math.max(1.5, 2 * vScale);
    ctx.beginPath(); ctx.arc(px, py, sr, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
  } else if (style.shape === 'spotlight') {
    ctx.fillStyle = rgbaCSS(style.primaryColor, Math.max(0.16, style.fillOpacity || 0.16));
    ctx.beginPath(); ctx.arc(px, py, r * 1.35, 0, Math.PI * 2); ctx.fill();
    ctx.strokeStyle = rgbaCSS(style.primaryColor, 1);
    ctx.lineWidth = rw;
    ctx.beginPath(); ctx.arc(px, py, r, 0, Math.PI * 2); ctx.stroke();
    ctx.fillStyle = rgbaCSS(style.primaryColor, 1);
    ctx.beginPath(); ctx.arc(px, py, dotR, 0, Math.PI * 2); ctx.fill();
  } else {
    const sc = d / 32;
    ctx.beginPath();
    ctx.moveTo(px, py);
    ctx.lineTo(px, py + 24 * sc);
    ctx.lineTo(px + 6.5 * sc, py + 18.5 * sc);
    ctx.lineTo(px + 11.5 * sc, py + 28.5 * sc);
    ctx.lineTo(px + 15 * sc, py + 26.8 * sc);
    ctx.lineTo(px + 10.2 * sc, py + 16.8 * sc);
    ctx.lineTo(px + 18 * sc, py + 16.5 * sc);
    ctx.closePath();
    ctx.fillStyle = rgbaCSS(style.primaryColor, 1);
    ctx.strokeStyle = rgbaCSS(style.accentColor, 1);
    ctx.lineWidth = Math.max(1.5, 2.2 * vScale);
    ctx.fill(); ctx.stroke();
  }
  ctx.restore();
}

function drawHandles(pts, color) {
  ctx.save();
  for (const [hx, hy] of pts) {
    ctx.fillStyle = '#fff';
    ctx.strokeStyle = color;
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.rect(hx - 4.5, hy - 4.5, 9, 9);
    ctx.fill(); ctx.stroke();
  }
  ctx.restore();
}

function roundRectPath(c, x, y, w, h, r) {
  c.beginPath();
  c.moveTo(x + r, y);
  c.arcTo(x + w, y, x + w, y + h, r);
  c.arcTo(x + w, y + h, x, y + h, r);
  c.arcTo(x, y + h, x, y, r);
  c.arcTo(x, y, x + w, y, r);
  c.closePath();
}

// ---- Canvas Pointer Interactions ----
function canvasPoint(ev) {
  const rect = canvas.getBoundingClientRect();
  const px = clamp(ev.clientX - rect.left, 0, rect.width);
  const py = clamp(ev.clientY - rect.top, 0, rect.height);
  return { px, py, nx: px / rect.width, ny: py / rect.height, w: rect.width, h: rect.height };
}

function distSeg(px, py, x1, y1, x2, y2) {
  const dx = x2 - x1, dy = y2 - y1, l2 = dx*dx + dy*dy;
  if (l2 < 0.001) return Math.hypot(px - x1, py - y1);
  const t = clamp(((px - x1)*dx + (py - y1)*dy) / l2, 0, 1);
  return Math.hypot(px - (x1 + t*dx), py - (y1 + t*dy));
}

function hitTestAnnotations(shot, px, py, w, h) {
  const list = shot.annotations || [];
  for (let i = list.length - 1; i >= 0; i--) {
    const a = list[i];
    if (a.kind === 'arrow' && a.startPoint && a.endPoint) {
      const x1 = a.startPoint.x * w, y1 = a.startPoint.y * h;
      const x2 = a.endPoint.x * w, y2 = a.endPoint.y * h;
      if (Math.hypot(px - x1, py - y1) <= 10) return { ann: a, handle: 'start' };
      if (Math.hypot(px - x2, py - y2) <= 10) return { ann: a, handle: 'end' };
      if (distSeg(px, py, x1, y1, x2, y2) <= 10) return { ann: a, handle: 'body' };
    } else if (a.kind === 'stepBadge') {
      const cx = (a.rect.x + a.rect.width/2) * w, cy = (a.rect.y + a.rect.height/2) * h;
      if (Math.hypot(px - cx, py - cy) <= 18) return { ann: a, handle: 'body' };
    } else {
      const x = a.rect.x * w, y = a.rect.y * h, rw = a.rect.width * w, rh = a.rect.height * h;
      const corners = [['tl', x, y], ['tr', x+rw, y], ['bl', x, y+rh], ['br', x+rw, y+rh]];
      for (const [name, cx, cy] of corners) {
        if (Math.hypot(px - cx, py - cy) <= 10) return { ann: a, handle: name };
      }
      if (px >= x - 6 && px <= x + rw + 6 && py >= y - 6 && py <= y + rh + 6) {
        return { ann: a, handle: 'body' };
      }
    }
  }
  return null;
}

function hitTestCrop(shot, px, py, w, h) {
  if (!shot.cropRect) return null;
  const cr = shot.cropRect;
  const x = cr.x * w, y = cr.y * h, rw = cr.width * w, rh = cr.height * h;
  const corners = [['tl', x, y], ['tr', x+rw, y], ['bl', x, y+rh], ['br', x+rw, y+rh]];
  for (const [name, cx, cy] of corners) {
    if (Math.hypot(px - cx, py - cy) <= 11) return name;
  }
  if (px >= x && px <= x + rw && py >= y && py <= y + rh) return 'body';
  return null;
}

function targetCropAspectValue() {
  if (S.cropRatio === '4:3') return 4 / 3;
  if (S.cropRatio === '16:10') return 16 / 10;
  if (S.cropRatio === '2:1') return 2 / 1;
  return null;
}

function constrainCropRect(anchorX, anchorY, curX, curY, imgW, imgH) {
  const aspect = targetCropAspectValue();
  let dx = curX - anchorX;
  let dy = curY - anchorY;
  if (aspect) {
    // Convert to pixel delta to enforce exact pixel aspect ratio
    const pxW = Math.abs(dx) * imgW;
    const pxH = Math.abs(dy) * imgH;
    let finalPxW, finalPxH;
    if (pxW / Math.max(1, pxH) >= aspect) {
      finalPxW = pxW;
      finalPxH = pxW / aspect;
    } else {
      finalPxH = pxH;
      finalPxW = pxH * aspect;
    }
    dx = (dx >= 0 ? 1 : -1) * (finalPxW / imgW);
    dy = (dy >= 0 ? 1 : -1) * (finalPxH / imgH);
  }
  const x0 = clamp(Math.min(anchorX, anchorX + dx), 0, 1);
  const y0 = clamp(Math.min(anchorY, anchorY + dy), 0, 1);
  const x1 = clamp(Math.max(anchorX, anchorX + dx), 0, 1);
  const y1 = clamp(Math.max(anchorY, anchorY + dy), 0, 1);
  return { x: x0, y: y0, width: Math.max(0.01, x1 - x0), height: Math.max(0.01, y1 - y0) };
}

canvas.addEventListener('pointerdown', (ev) => {
  const shot = currentShot();
  if (!shot || !S.rawImg) return;
  canvas.setPointerCapture(ev.pointerId);
  const pt = canvasPoint(ev);
  const preset = presetById(shot.presetID);
  const defs = (preset && preset.annotationDefaults) || { strokeColor: hexToRgba('#EF4444'), strokeWidth: 3, rectangleCornerRadius: 6, badgeFillColor: hexToRgba('#EF4444'), badgeTextColor: hexToRgba('#FFFFFF'), badgeSize: 28, blurKind: 'gaussian', blurIntensity: 14 };

  if (S.tool === 'cursor') {
    pushUndo();
    const orig = (shot.capturedCursor && shot.capturedCursor.originalPosition) || { x: pt.nx, y: pt.ny };
    shot.capturedCursor = { originalPosition: orig, currentPosition: { x: pt.nx, y: pt.ny }, wasInsideWindow: true };
    S.drag = { type: 'cursor' };
    setDirty(true); syncInspector(); drawCanvas();
    return;
  }

  if (S.tool === 'crop') {
    pushUndo();
    const hit = hitTestCrop(shot, pt.px, pt.py, pt.w, pt.h);
    if (hit === 'body') {
      S.drag = { type: 'cropMove', startPt: pt, origRect: { ...shot.cropRect } };
    } else if (hit) {
      const cr = shot.cropRect;
      const anchorX = (hit === 'tl' || hit === 'bl') ? cr.x + cr.width : cr.x;
      const anchorY = (hit === 'tl' || hit === 'tr') ? cr.y + cr.height : cr.y;
      S.drag = { type: 'cropDraw', anchorX, anchorY };
    } else {
      shot.cropRect = { x: pt.nx, y: pt.ny, width: 0.01, height: 0.01 };
      S.drag = { type: 'cropDraw', anchorX: pt.nx, anchorY: pt.ny };
    }
    setDirty(true); syncInspector(); drawCanvas();
    return;
  }

  if (S.tool === 'select') {
    const hit = hitTestAnnotations(shot, pt.px, pt.py, pt.w, pt.h);
    if (hit) {
      S.selectedAnnID = hit.ann.id;
      pushUndo();
      S.drag = {
        type: 'annEdit',
        ann: hit.ann,
        handle: hit.handle,
        startPt: pt,
        origRect: { ...hit.ann.rect },
        origStart: hit.ann.startPoint ? { ...hit.ann.startPoint } : null,
        origEnd: hit.ann.endPoint ? { ...hit.ann.endPoint } : null
      };
    } else {
      // Allow dragging cursor directly in select tool if clicked near cursor
      const curStyle = effectiveCursor(shot);
      if (curStyle.isVisible && shot.capturedCursor && shot.capturedCursor.currentPosition) {
        const cp = shot.capturedCursor.currentPosition;
        if (Math.hypot(pt.px - cp.x * pt.w, pt.py - cp.y * pt.h) <= 22) {
          pushUndo();
          S.drag = { type: 'cursor' };
        }
      }
      S.selectedAnnID = null;
    }
    syncInspector(); drawCanvas();
    return;
  }

  if (S.tool === 'stepBadge') {
    pushUndo();
    const maxNum = (shot.annotations || []).filter(a => a.kind === 'stepBadge').reduce((m, a) => Math.max(m, a.stepNumber || 0), 0);
    const item = {
      id: uuid(), kind: 'stepBadge',
      rect: { x: pt.nx, y: pt.ny, width: 0, height: 0 },
      color: { ...defs.badgeFillColor },
      textColor: { ...defs.badgeTextColor },
      lineWidth: 2, cornerRadius: 0,
      stepNumber: maxNum + 1, badgeSize: defs.badgeSize || 28,
      blurKind: 'gaussian', blurIntensity: 14
    };
    shot.annotations.push(item);
    S.selectedAnnID = item.id;
    setDirty(true); syncInspector(); drawCanvas();
    return;
  }

  // Create rectangle / ellipse / arrow / blur
  pushUndo();
  let item;
  if (S.tool === 'arrow') {
    item = {
      id: uuid(), kind: 'arrow',
      rect: { x: pt.nx, y: pt.ny, width: 0, height: 0 },
      startPoint: { x: pt.nx, y: pt.ny },
      endPoint: { x: pt.nx, y: pt.ny },
      color: { ...defs.strokeColor },
      textColor: hexToRgba('#FFFFFF'),
      lineWidth: defs.strokeWidth || 3, cornerRadius: 0,
      stepNumber: 1, badgeSize: 28, blurKind: 'gaussian', blurIntensity: 14
    };
  } else {
    item = {
      id: uuid(), kind: S.tool,
      rect: { x: pt.nx, y: pt.ny, width: 0.005, height: 0.005 },
      color: S.tool === 'blur' ? hexToRgba('#374151') : { ...defs.strokeColor },
      textColor: hexToRgba('#FFFFFF'),
      lineWidth: S.tool === 'blur' ? 1 : (defs.strokeWidth || 3),
      cornerRadius: S.tool === 'rectangle' ? (defs.rectangleCornerRadius || 6) : 0,
      stepNumber: 1, badgeSize: 28,
      blurKind: defs.blurKind || 'gaussian',
      blurIntensity: defs.blurIntensity || 14
    };
  }
  shot.annotations.push(item);
  S.selectedAnnID = item.id;
  S.drag = { type: 'create', ann: item, startPt: pt };
  setDirty(true); syncInspector(); drawCanvas();
});

canvas.addEventListener('pointermove', (ev) => {
  if (!S.drag) return;
  const shot = currentShot();
  if (!shot || !S.rawImg) return;
  const pt = canvasPoint(ev);
  const d = S.drag;

  if (d.type === 'cursor') {
    shot.capturedCursor.currentPosition = { x: pt.nx, y: pt.ny };
    shot.capturedCursor.wasInsideWindow = true;
    setDirty(true); drawCanvas();
    return;
  }

  if (d.type === 'cropMove') {
    const dx = pt.nx - d.startPt.nx;
    const dy = pt.ny - d.startPt.ny;
    shot.cropRect = {
      x: clamp(d.origRect.x + dx, 0, 1 - d.origRect.width),
      y: clamp(d.origRect.y + dy, 0, 1 - d.origRect.height),
      width: d.origRect.width,
      height: d.origRect.height
    };
    setDirty(true); syncInspector(); drawCanvas();
    return;
  }

  if (d.type === 'cropDraw') {
    shot.cropRect = constrainCropRect(d.anchorX, d.anchorY, pt.nx, pt.ny, S.rawImg.naturalWidth, S.rawImg.naturalHeight);
    setDirty(true); syncInspector(); drawCanvas();
    return;
  }

  if (d.type === 'create') {
    const a = d.ann;
    if (a.kind === 'arrow') {
      a.endPoint = { x: pt.nx, y: pt.ny };
      a.rect = { x: Math.min(a.startPoint.x, pt.nx), y: Math.min(a.startPoint.y, pt.ny), width: Math.abs(pt.nx - a.startPoint.x), height: Math.abs(pt.ny - a.startPoint.y) };
    } else {
      a.rect = { x: Math.min(d.startPt.nx, pt.nx), y: Math.min(d.startPt.ny, pt.ny), width: Math.abs(pt.nx - d.startPt.nx), height: Math.abs(pt.ny - d.startPt.ny) };
    }
    setDirty(true); drawCanvas();
    return;
  }

  if (d.type === 'annEdit') {
    const a = d.ann;
    const dx = pt.nx - d.startPt.nx;
    const dy = pt.ny - d.startPt.ny;
    if (a.kind === 'arrow') {
      if (d.handle === 'start') a.startPoint = { x: pt.nx, y: pt.ny };
      else if (d.handle === 'end') a.endPoint = { x: pt.nx, y: pt.ny };
      else {
        a.startPoint = { x: clamp(d.origStart.x + dx, 0, 1), y: clamp(d.origStart.y + dy, 0, 1) };
        a.endPoint = { x: clamp(d.origEnd.x + dx, 0, 1), y: clamp(d.origEnd.y + dy, 0, 1) };
      }
      a.rect = { x: Math.min(a.startPoint.x, a.endPoint.x), y: Math.min(a.startPoint.y, a.endPoint.y), width: Math.abs(a.endPoint.x - a.startPoint.x), height: Math.abs(a.endPoint.y - a.startPoint.y) };
    } else if (d.handle === 'body') {
      a.rect = {
        x: clamp(d.origRect.x + dx, 0, 1 - d.origRect.width),
        y: clamp(d.origRect.y + dy, 0, 1 - d.origRect.height),
        width: d.origRect.width,
        height: d.origRect.height
      };
    } else {
      const r = d.origRect;
      const ax = (d.handle === 'tl' || d.handle === 'bl') ? r.x + r.width : r.x;
      const ay = (d.handle === 'tl' || d.handle === 'tr') ? r.y + r.height : r.y;
      a.rect = { x: Math.min(ax, pt.nx), y: Math.min(ay, pt.ny), width: Math.max(0.008, Math.abs(pt.nx - ax)), height: Math.max(0.008, Math.abs(pt.ny - ay)) };
    }
    setDirty(true); drawCanvas();
  }
});

canvas.addEventListener('pointerup', () => {
  if (!S.drag) return;
  const d = S.drag;
  S.drag = null;
  const shot = currentShot();
  if (shot && d.type === 'create') {
    const a = d.ann;
    if (a.kind !== 'arrow' && a.rect.width < 0.008 && a.rect.height < 0.008) {
      shot.annotations = shot.annotations.filter(x => x.id !== a.id);
      S.selectedAnnID = null;
    } else {
      selectTool('select');
    }
  }
  syncInspector(); drawCanvas();
});

// ---- Controls Wiring ----
function selectTool(tool) {
  S.tool = tool;
  document.querySelectorAll('#toolGroup .btn').forEach(b => b.classList.toggle('active', b.dataset.tool === tool));
  canvas.style.cursor = tool === 'select' ? 'default' : 'crosshair';
  drawCanvas();
}

document.querySelectorAll('#toolGroup .btn').forEach(btn => {
  btn.addEventListener('click', () => {
    if (S.previewRenderMode) {
      S.previewRenderMode = false;
      $('btnRenderPreview').classList.remove('active');
      loadActiveItem();
    }
    selectTool(btn.dataset.tool);
  });
});

document.querySelectorAll('#cropRatioGroup .btn').forEach(btn => {
  btn.addEventListener('click', () => {
    S.cropRatio = btn.dataset.ratio;
    document.querySelectorAll('#cropRatioGroup .btn').forEach(b => b.classList.toggle('active', b === btn));
    const shot = currentShot();
    if (shot && shot.cropRect && S.rawImg && S.cropRatio !== 'free') {
      pushUndo();
      const cr = shot.cropRect;
      shot.cropRect = constrainCropRect(cr.x, cr.y, cr.x + cr.width, cr.y + cr.height, S.rawImg.naturalWidth, S.rawImg.naturalHeight);
      setDirty(true); syncInspector(); drawCanvas();
    }
  });
});

$('btnStartCrop').addEventListener('click', () => selectTool('crop'));
$('btnClearCrop').addEventListener('click', () => {
  const shot = currentShot();
  if (!shot || !shot.cropRect) return;
  pushUndo();
  shot.cropRect = null;
  setDirty(true); syncInspector(); drawCanvas();
});

function ensureStyleOverride(shot) {
  if (!shot.styleOverride) shot.styleOverride = {};
  if (!shot.styleOverride.frameStyle) shot.styleOverride.frameStyle = JSON.parse(JSON.stringify(effectiveFrame(shot)));
  if (!shot.styleOverride.cursorStyle) shot.styleOverride.cursorStyle = JSON.parse(JSON.stringify(effectiveCursor(shot)));
}

document.querySelectorAll('#borderPxGroup .btn').forEach(btn => {
  btn.addEventListener('click', () => {
    const shot = currentShot(); if (!shot) return;
    pushUndo(); ensureStyleOverride(shot);
    shot.styleOverride.frameStyle.borderWidthPx = Number(btn.dataset.bw);
    setDirty(true); syncInspector(); drawCanvas();
  });
});
$('borderColorInput').addEventListener('input', (e) => {
  const shot = currentShot(); if (!shot) return;
  ensureStyleOverride(shot);
  shot.styleOverride.frameStyle.borderColor = hexToRgba(e.target.value);
  setDirty(true); drawCanvas();
});
$('paddingPxInput').addEventListener('change', (e) => {
  const shot = currentShot(); if (!shot) return;
  pushUndo(); ensureStyleOverride(shot);
  shot.styleOverride.frameStyle.paddingPx = clamp(Number(e.target.value) || 0, 0, 128);
  setDirty(true); syncInspector(); drawCanvas();
});
$('cursorVisibleInput').addEventListener('change', (e) => {
  const shot = currentShot(); if (!shot) return;
  pushUndo(); ensureStyleOverride(shot);
  shot.styleOverride.cursorStyle.isVisible = !!e.target.checked;
  setDirty(true); syncInspector(); drawCanvas();
});
$('cursorShapeSelect').addEventListener('change', (e) => {
  const shot = currentShot(); if (!shot) return;
  pushUndo(); ensureStyleOverride(shot);
  shot.styleOverride.cursorStyle.shape = e.target.value;
  setDirty(true); syncInspector(); drawCanvas();
});
$('cursorDiamInput').addEventListener('change', (e) => {
  const shot = currentShot(); if (!shot) return;
  pushUndo(); ensureStyleOverride(shot);
  shot.styleOverride.cursorStyle.diameter = clamp(Number(e.target.value) || 36, 16, 96);
  setDirty(true); syncInspector(); drawCanvas();
});
$('btnResetStyle').addEventListener('click', () => {
  const shot = currentShot(); if (!shot) return;
  pushUndo();
  shot.styleOverride = null;
  setDirty(true); syncInspector(); drawCanvas();
});

$('presetSelect').addEventListener('change', async (e) => {
  const shot = currentShot(); if (!shot) return;
  pushUndo();
  shot.presetID = e.target.value;
  shot.styleOverride = null;
  setDirty(true); syncInspector(); drawCanvas();
  await fetch('/api/select-preset', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ presetID: e.target.value }) });
  if (S.previewRenderMode) await saveCurrentShot(true);
});

$('shotTitleInput').addEventListener('input', (e) => {
  const shot = currentShot(); if (!shot) return;
  shot.title = e.target.value;
  setDirty(true);
});

function mutateSelectedAnn(fn) {
  const shot = currentShot();
  if (!shot || !S.selectedAnnID) return;
  const ann = shot.annotations.find(a => a.id === S.selectedAnnID);
  if (!ann) return;
  fn(ann);
  setDirty(true); syncInspector(); drawCanvas();
}
document.querySelectorAll('#annSwatches .swatch').forEach(sw => {
  sw.addEventListener('click', () => { pushUndo(); mutateSelectedAnn(a => { a.color = hexToRgba(sw.dataset.hex); }); });
});
$('annColorPicker').addEventListener('input', (e) => mutateSelectedAnn(a => { a.color = hexToRgba(e.target.value); }));
$('annLineWidthInput').addEventListener('change', (e) => { pushUndo(); mutateSelectedAnn(a => { a.lineWidth = clamp(Number(e.target.value) || 3, 1, 14); }); });
$('annStepNumInput').addEventListener('change', (e) => { pushUndo(); mutateSelectedAnn(a => { a.stepNumber = clamp(Math.round(Number(e.target.value) || 1), 1, 99); }); });
$('annBlurKindSelect').addEventListener('change', (e) => { pushUndo(); mutateSelectedAnn(a => { a.blurKind = e.target.value; }); });
$('annBlurIntensityInput').addEventListener('change', (e) => { pushUndo(); mutateSelectedAnn(a => { a.blurIntensity = clamp(Number(e.target.value) || 14, 4, 40); }); });

function deleteSelectedAnnotation() {
  const shot = currentShot();
  if (!shot || !S.selectedAnnID) return;
  pushUndo();
  shot.annotations = shot.annotations.filter(a => a.id !== S.selectedAnnID);
  S.selectedAnnID = null;
  setDirty(true); syncInspector(); drawCanvas();
}
$('btnDeleteAnn').addEventListener('click', deleteSelectedAnnotation);
$('btnInspectorDelAnn').addEventListener('click', deleteSelectedAnnotation);
$('btnUndo').addEventListener('click', undo);

$('btnSave').addEventListener('click', async () => {
  const ok = await saveCurrentShot(false);
  if (ok) toast('已保存到 project.json');
});

$('btnRenderPreview').addEventListener('click', async () => {
  if (S.mode !== 'shot') return;
  S.previewRenderMode = !S.previewRenderMode;
  $('btnRenderPreview').classList.toggle('active', S.previewRenderMode);
  if (S.previewRenderMode && S.dirty) {
    await saveCurrentShot(false);
  }
  await loadActiveItem();
});

$('btnDownload').addEventListener('click', async () => {
  if (!S.project) return;
  if (S.mode === 'shot' && S.shotID) {
    if (S.dirty) await saveCurrentShot(false);
    window.location.href = `/api/projects/${S.project.id}/shots/${S.shotID}/download?t=${Date.now()}`;
  } else if (S.mode === 'composite' && S.compositeID) {
    window.location.href = `/api/projects/${S.project.id}/composites/${S.compositeID}/download?t=${Date.now()}`;
  }
});

$('btnBatchExport').addEventListener('click', async () => {
  if (!S.project) return;
  const outDir = $('exportDirInput').value.trim();
  if (!outDir) { toast('请先填写导出目录路径'); return; }
  if (S.dirty) await saveCurrentShot(false);
  const res = await fetch(`/api/projects/${S.project.id}/export`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ outDir, includeComposites: true })
  });
  const data = await res.json();
  if (data.ok) {
    toast(data.message || '批量导出完成');
    $('exportHint').textContent = data.message;
  } else {
    toast('导出失败：' + (data.error || '未知错误'));
  }
});

$('projectSelect').addEventListener('change', async (e) => {
  if (S.dirty) await saveCurrentShot(false);
  await fetch('/api/select-project', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ projectID: e.target.value })
  });
  S.shotID = null;
  S.mode = 'shot';
  await fetchState(e.target.value);
});

$('btnReload').addEventListener('click', async () => {
  S.thumbBust = Date.now();
  await fetchState(S.activeProjectID);
  toast('已从磁盘刷新');
});

// ---- Local Image Import (File Picker + Drag & Drop) ----
async function importFiles(fileList) {
  const files = Array.from(fileList || []);
  if (!files.length || !S.project || S.isImporting) return;
  if (S.dirty) await saveCurrentShot(false);

  S.isImporting = true;
  const importBtn = $('btnImportImages');
  const emptyImportBtn = $('btnEmptyImport');
  if (importBtn) importBtn.disabled = true;
  if (emptyImportBtn) emptyImportBtn.disabled = true;

  const imported = [];
  const failed = [];
  const statusEl = $('saveStatus');

  try {
    for (let i = 0; i < files.length; i++) {
      const file = files[i];
      statusEl.textContent = `正在导入 ${i + 1}/${files.length}...`;
      statusEl.className = 'status-pill dirty';
      try {
        const res = await fetch(`/api/projects/${S.project.id}/shots/import?filename=${encodeURIComponent(file.name)}`, {
          method: 'POST',
          headers: { 'Content-Type': file.type || 'application/octet-stream' },
          body: file
        });
        const data = await res.json().catch(() => ({ ok: false, error: `HTTP ${res.status}` }));
        if (res.ok && data.ok && data.shot) {
          imported.push(data.shot);
        } else {
          failed.push({ name: file.name, error: data.error || `HTTP ${res.status}` });
        }
      } catch (err) {
        failed.push({ name: file.name, error: err && err.message ? err.message : '网络请求失败' });
      }
    }
  } finally {
    S.isImporting = false;
    if (importBtn) importBtn.disabled = false;
    if (emptyImportBtn) emptyImportBtn.disabled = false;
  }

  if (imported.length > 0) {
    const last = imported[imported.length - 1];
    S.mode = 'shot';
    S.shotID = last.id;
    S.selectedAnnID = null;
    S.undoStack = [];
    S.previewRenderMode = false;
    $('btnRenderPreview').classList.remove('active');
    S.thumbBust = Date.now();
    await fetchState(S.project.id);
    if (failed.length === 0) {
      toast(imported.length === 1
        ? `已导入「${last.title}」（${last.rawPixelWidth}×${last.rawPixelHeight}）`
        : `已导入 ${imported.length} 张本地图片`);
    } else {
      toast(`已导入 ${imported.length} 张，跳过 ${failed.length} 个无效文件`);
    }
  } else if (failed.length > 0) {
    setDirty(S.dirty);
    toast(failed.length === 1
      ? `导入失败：${failed[0].error}`
      : `导入失败：${failed.length} 个文件均不是有效图片`);
  } else {
    setDirty(S.dirty);
  }
}

function triggerImportPicker() {
  if (S.isImporting) return;
  const input = $('importFileInput');
  input.value = '';
  input.click();
}
$('btnImportImages').addEventListener('click', triggerImportPicker);
$('btnEmptyImport').addEventListener('click', triggerImportPicker);
$('importFileInput').addEventListener('change', (e) => {
  if (e.target.files && e.target.files.length > 0) {
    importFiles(e.target.files);
  }
  e.target.value = '';
});

let dragDepth = 0;
function eventHasFiles(e) {
  return !!(e.dataTransfer && e.dataTransfer.types && Array.from(e.dataTransfer.types).includes('Files'));
}
window.addEventListener('dragenter', (e) => {
  if (!eventHasFiles(e)) return;
  e.preventDefault();
  dragDepth += 1;
  $('dropOverlay').classList.add('show');
});
window.addEventListener('dragover', (e) => {
  if (!eventHasFiles(e)) return;
  e.preventDefault();
  e.dataTransfer.dropEffect = 'copy';
});
window.addEventListener('dragleave', (e) => {
  if (dragDepth <= 0) return;
  dragDepth -= 1;
  if (dragDepth <= 0) {
    dragDepth = 0;
    $('dropOverlay').classList.remove('show');
  }
});
window.addEventListener('dragend', () => {
  dragDepth = 0;
  $('dropOverlay').classList.remove('show');
});
window.addEventListener('drop', (e) => {
  if (!eventHasFiles(e) && dragDepth <= 0) return;
  e.preventDefault();
  dragDepth = 0;
  $('dropOverlay').classList.remove('show');
  if (e.dataTransfer && e.dataTransfer.files && e.dataTransfer.files.length > 0) {
    importFiles(e.dataTransfer.files);
  }
});

$('btnZoomIn').addEventListener('click', () => {
  const cur = S.zoom === null ? computeCanvasDisplaySize().scale : S.zoom;
  S.zoom = clamp(cur * 1.2, 0.2, 3.0);
  drawCanvas();
});
$('btnZoomOut').addEventListener('click', () => {
  const cur = S.zoom === null ? computeCanvasDisplaySize().scale : S.zoom;
  S.zoom = clamp(cur / 1.2, 0.2, 3.0);
  drawCanvas();
});
$('btnZoomFit').addEventListener('click', () => { S.zoom = null; drawCanvas(); });

window.addEventListener('resize', () => { if (S.zoom === null) drawCanvas(); });
window.addEventListener('keydown', async (e) => {
  const tag = (e.target && e.target.tagName || '').toLowerCase();
  if (tag === 'input' || tag === 'textarea' || tag === 'select') return;
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 's') {
    e.preventDefault();
    const ok = await saveCurrentShot(false);
    if (ok) toast('已保存到 project.json');
    return;
  }
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z') {
    e.preventDefault();
    undo();
    return;
  }
  if (e.key === 'Delete' || e.key === 'Backspace') {
    if (S.selectedAnnID) { e.preventDefault(); deleteSelectedAnnotation(); }
    return;
  }
  const map = { v:'select', c:'crop', r:'rectangle', o:'ellipse', a:'arrow', n:'stepBadge', b:'blur', m:'cursor' };
  const t = map[e.key.toLowerCase()];
  if (t && !e.metaKey && !e.ctrlKey) selectTool(t);
});

fetchState(INIT_PROJECT_ID);
</script>
</body>
</html>
"""#
}
