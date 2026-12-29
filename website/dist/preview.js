// Interactive 5-scenario hero capture preview for Word Snip.
const demo = document.querySelector("#demo");
const preview = document.querySelector("#capture-preview");
const motionOff = matchMedia("(prefers-reduced-motion: reduce)");
const surface = preview.querySelector(".sample-page");
const modeButtons = [...preview.querySelectorAll("[data-mode]")];
const scenarioDots = [...demo.querySelectorAll(".scenarios input")];
const tryDemo = document.querySelector("#try-demo");
const canvas = preview.querySelector(".selection-layer");
const context = canvas.getContext("2d");
const demoCursor = preview.querySelector(".demo-cursor");
const hudToast = preview.querySelector(".hud-toast");
const hudTitle = hudToast.querySelector(".hud-title");

const bubble = demo.querySelector(".prompt-bubble");
const bubbleBadge = bubble.querySelector(".badge-icon");
const bubbleLabel = bubble.querySelector(".prompt-label");
const bubbleText = bubble.querySelector(".prompt-text");
const bubbleHeart = bubble.querySelector(".heart");

const samplePaper = preview.querySelector(".sample-paper");
const sampleParagraph = preview.querySelector(".sample-text");
const sampleText = preview.querySelector("#sample-text");
const sampleHint = preview.querySelector(".sample-hint");
const editButton = preview.querySelector(".edit-sample");
const editor = preview.querySelector(".sample-editor");
const input = preview.querySelector("#sample-input");

const scenePanels = {
  slide: samplePaper,
  notes: preview.querySelector(".scene-notes"),
  qr: preview.querySelector(".scene-qr"),
  translate: preview.querySelector(".scene-translate"),
  multilingual: preview.querySelector(".scene-multilingual"),
};

const translationOverlay = preview.querySelector(".translation-overlay");
const translationTarget = translationOverlay.querySelector(".translation-target");
const translationOutput = translationOverlay.querySelector(".translation-output");
const translationClose = translationOverlay.querySelector(".translation-close");

const qrPreviewCard = preview.querySelector(".qr-preview-card");
const qrClose = qrPreviewCard.querySelector(".qr-close");

const copyButton = preview.querySelector(".copy-button");
const selectAllButton = preview.querySelector(".select-all");
const copyStatus = preview.querySelector(".copy-status");
const clipboardText = preview.querySelector(".clipboard-text");
const segmenter = typeof Intl.Segmenter === "function"
  ? new Intl.Segmenter(undefined, { granularity: "grapheme" })
  : null;

const ICONS = {
  lasso: '<svg viewBox="0 0 24 24" fill="none"><ellipse cx="12" cy="10" rx="8" ry="5.5"/><path d="M9 15.2c1.5 1.5 1 4.2-1 5.3"/></svg>',
  qr: '<svg viewBox="0 0 24 24" fill="none"><rect x="4" y="4" width="6" height="6" rx="1"/><rect x="14" y="4" width="6" height="6" rx="1"/><rect x="4" y="14" width="6" height="6" rx="1"/><path d="M14 14h3v3h-3zM19 14v6M14 20h3"/></svg>',
  globe: '<svg viewBox="0 0 24 24" fill="none"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18"/></svg>',
  lang: '<svg viewBox="0 0 24 24" fill="none"><path d="M4 6h8M8 4v2M6 6c0 4 2.5 7 5.5 8.5M10 6c-.5 3.5-2.8 6.5-6 8.5M14 20l3.5-9L21 20M15.2 17.5h4.6"/></svg>',
};

const TRANSLATIONS = {
  en: "The library opens at 8 a.m. from Monday to Friday. Please return your borrowed books before December 15.",
  es: "La biblioteca abre a las 8:00 a. m. de lunes a viernes. Devuelva los libros prestados antes del 15 de diciembre.",
  ja: "図書館は月曜日から金曜日まで午前8時に開館します。借りた本は12月15日までに返却してください。",
  fil: "Nagbubukas ang aklatan ng 8:00 a.m. mula Lunes hanggang Biyernes. Pakiibalik ang mga hiniram na aklat bago ang Disyembre 15.",
};

const SCENARIOS = [
  {
    id: "slide",
    label: "Janelle L.",
    message: "Can you grab that Inyun line from the slide?",
    badge: "JL",
    tint: "#ffb1ce",
    heart: true,
    mode: "rectangle",
    hint: "Draw around any part of the text to copy it.",
    textNode: sampleText,
  },
  {
    id: "notes",
    label: "Freehand · ⌃⇧3",
    message: "Trace just the quote to skip the margin.",
    icon: ICONS.lasso,
    tint: "#b3edda",
    heart: false,
    mode: "freehand",
    hint: "Trace around the quote to skip the margin.",
    textNode: preview.querySelector('[data-scene-text="notes"]'),
  },
  {
    id: "qr",
    label: "QR code · ⌃⇧2",
    message: "Enclose a QR code to copy or preview its link.",
    icon: ICONS.qr,
    tint: "#c4ebff",
    heart: false,
    mode: "rectangle",
    hint: "Drag over the QR code to scan it.",
    qrTarget: preview.querySelector("[data-qr-target]"),
    qrURL: "https://word-snip.vercel.app",
  },
  {
    id: "translate",
    label: "Translate · ⌃⇧5",
    message: "Read foreign text right where it sits.",
    icon: ICONS.globe,
    tint: "#dfd4ff",
    heart: false,
    mode: "translate",
    hint: "Drag over text to translate it in place.",
    textNode: preview.querySelector('[data-scene-text="translate"]'),
  },
  {
    id: "multilingual",
    label: "Any language · Auto",
    message: "Captures Japanese, Korean, Thai, and more.",
    icon: ICONS.lang,
    tint: "#ffe493",
    heart: false,
    mode: "rectangle",
    hint: "Draw around any part of the text to copy it.",
    textNode: preview.querySelector('[data-scene-text="multilingual"]'),
  },
];

let sceneIndex = 0;
let drag;
let selection;
let clipboardValue = sampleText.textContent;
let resetCopyLabel;
let hudTimer;
let tourTimer;
let animFrame;
let inView = false;
let pending = null;
let editingSceneId = "slide";

for (const control of demo.querySelectorAll("[data-interactive], .scenarios")) {
  control.hidden = false;
}
tryDemo.hidden = false;
surface.classList.add("can-draw");

function currentScenario() {
  return SCENARIOS[sceneIndex];
}

function setMode(mode) {
  preview.dataset.shape = mode;
  for (const btn of modeButtons) {
    btn.setAttribute("aria-pressed", String(btn.dataset.mode === mode));
  }
}

for (const button of modeButtons) {
  button.addEventListener("click", () => {
    stopPlayback();
    setMode(button.dataset.mode);
    if (button.dataset.mode !== "translate") {
      translationOverlay.hidden = true;
    }
    const hintMap = {
      rectangle: currentScenario().id === "qr" ? "Drag over the QR code to scan it." : "Draw around any part of the text to copy it.",
      freehand: "Trace around the text you want to keep.",
      translate: "Drag over text to translate it in place.",
    };
    sampleHint.textContent = hintMap[button.dataset.mode] || currentScenario().hint;
  });
}

function selectionPath(shape, width, height) {
  const path = new Path2D();
  const [start, end = start] = shape.points;

  if (shape.mode === "rectangle" || shape.mode === "translate") {
    path.rect(
      Math.min(start.x, end.x) * width,
      Math.min(start.y, end.y) * height,
      Math.abs(start.x - end.x) * width,
      Math.abs(start.y - end.y) * height
    );
  } else {
    path.moveTo(start.x * width, start.y * height);
    for (const point of shape.points.slice(1)) path.lineTo(point.x * width, point.y * height);
    if (shape.points.length > 2) path.closePath();
  }
  return path;
}

function paintSelection() {
  const { width, height } = surface.getBoundingClientRect();
  if (!width || !height) return;
  const scale = window.devicePixelRatio || 1;
  const pixelWidth = Math.round(width * scale);
  const pixelHeight = Math.round(height * scale);
  if (canvas.width !== pixelWidth) canvas.width = pixelWidth;
  if (canvas.height !== pixelHeight) canvas.height = pixelHeight;
  context.setTransform(scale, 0, 0, scale, 0, 0);
  context.clearRect(0, 0, width, height);

  const shape = editor.hidden ? drag || selection : null;
  if (!shape) return;

  const path = selectionPath(shape, width, height);
  context.fillStyle = "rgba(36, 77, 213, .12)";
  context.strokeStyle = "rgba(0, 0, 0, .46)";
  context.lineWidth = 3;
  context.lineJoin = "round";
  context.fill(path, "evenodd");
  context.stroke(path);
  context.strokeStyle = "#ffffff";
  context.lineWidth = 1.25;
  context.stroke(path);
}

function textInSelection(shape, targetNode) {
  const node = targetNode?.firstChild;
  if (!node) return "";

  const { width, height, left, top } = surface.getBoundingClientRect();
  const path = selectionPath(shape, width, height);
  const range = document.createRange();
  const text = node.textContent;
  const parts = segmenter ? Array.from(segmenter.segment(text), part => part.segment) : text;
  const lineHeight = parseFloat(getComputedStyle(targetNode).lineHeight) || 20;
  let offset = 0;
  let lastEnd = 0;
  let previousY;
  let result = "";

  context.save();
  context.resetTransform();
  for (const part of parts) {
    const start = offset;
    offset += part.length;
    range.setStart(node, start);
    range.setEnd(node, offset);
    const rect = range.getClientRects()[0];
    if (!rect?.width) continue;

    const x = rect.left + rect.width / 2 - left;
    const y = rect.top + rect.height / 2 - top;
    if (!context.isPointInPath(path, x, y, "evenodd")) continue;

    if (previousY !== undefined && Math.abs(y - previousY) > lineHeight / 2) {
      result += "\n";
    } else if (result && start !== lastEnd && !/\s$/.test(result) && !/^\s/.test(part)) {
      result += " ";
    }
    result += part;
    previousY = y;
    lastEnd = offset;
  }
  context.restore();
  return result.trim();
}

function qrHit(shape) {
  const target = currentScenario().qrTarget;
  if (!target) return false;
  const sRect = surface.getBoundingClientRect();
  const qRect = target.getBoundingClientRect();
  const [start, end = start] = shape.points;
  const left = sRect.left + Math.min(start.x, end.x) * sRect.width;
  const right = sRect.left + Math.max(start.x, end.x) * sRect.width;
  const top = sRect.top + Math.min(start.y, end.y) * sRect.height;
  const bottom = sRect.top + Math.max(start.y, end.y) * sRect.height;
  const overlapX = Math.max(0, Math.min(right, qRect.right) - Math.max(left, qRect.left));
  const overlapY = Math.max(0, Math.min(bottom, qRect.bottom) - Math.max(top, qRect.top));
  return overlapX * overlapY > qRect.width * qRect.height * 0.35;
}

function showHud(message) {
  window.clearTimeout(hudTimer);
  hudTitle.textContent = message;
  hudToast.hidden = false;
  hudTimer = window.setTimeout(() => {
    hudToast.hidden = true;
  }, 1900);
}

function copyLabel() {
  return selection ? "Copy selection" : "Copy";
}

function showClipboard(value, status = "") {
  window.clearTimeout(resetCopyLabel);
  clipboardValue = value.trim();
  clipboardText.textContent = clipboardValue || "No text selected";
  const lang = currentScenario().textNode?.getAttribute("lang");
  if (clipboardValue && lang) clipboardText.lang = lang;
  else clipboardText.removeAttribute("lang");
  clipboardText.classList.toggle("is-empty", !clipboardValue);
  copyButton.disabled = !clipboardValue;
  copyButton.textContent = copyLabel();
  selectAllButton.hidden = !selection;
  copyStatus.textContent = status;
}

function updateTranslationText() {
  const target = translationTarget.value;
  if (currentScenario().id === "translate" && currentScenario().textNode.textContent.startsWith("La bibliothèque")) {
    translationOutput.textContent = TRANSLATIONS[target] || TRANSLATIONS.en;
  } else {
    const label = translationTarget.selectedOptions[0]?.textContent || "English";
    translationOutput.textContent = `[${label} preview] ${clipboardValue || currentScenario().textNode?.textContent || ""}`;
  }
}

translationTarget.addEventListener("change", () => {
  stopPlayback();
  updateTranslationText();
});

translationClose.addEventListener("click", () => {
  stopPlayback();
  translationOverlay.hidden = true;
});

qrClose.addEventListener("click", () => {
  stopPlayback();
  qrPreviewCard.hidden = true;
});

document.addEventListener("keydown", event => {
  if (event.key === "Escape") {
    if (!translationOverlay.hidden) {
      translationOverlay.hidden = true;
      event.preventDefault();
    } else if (!qrPreviewCard.hidden) {
      qrPreviewCard.hidden = true;
      event.preventDefault();
    }
  }
});

function setBubble(scenario) {
  bubble.style.setProperty("--tint", scenario.tint);
  if (scenario.badge) {
    bubbleBadge.textContent = scenario.badge;
  } else {
    bubbleBadge.innerHTML = scenario.icon;
  }
  bubbleLabel.textContent = scenario.label;
  bubbleText.textContent = scenario.message;
  bubbleHeart.hidden = !scenario.heart;
  if (!motionOff.matches) {
    bubble.animate([
      { opacity: .45, translate: "0 -10px", scale: .96 },
      { opacity: 1, translate: "0 2px", scale: 1.015, offset: .7 },
      { opacity: 1, translate: "0 0", scale: 1 },
    ], { duration: 320, easing: "ease-out" });
  }
}

function activateScenario(index, { applyImmediately = false } = {}) {
  sceneIndex = index;
  const scenario = currentScenario();
  scenarioDots[index].checked = true;
  if (!editor.hidden) toggleEditor(false);
  Object.entries(scenePanels).forEach(([id, el]) => {
    el.hidden = id !== scenario.id;
  });
  translationOverlay.hidden = true;
  qrPreviewCard.hidden = true;
  hudToast.hidden = true;
  selection = undefined;
  drag = undefined;
  demoCursor.hidden = true;
  setMode(scenario.mode);
  setBubble(scenario);
  sampleHint.textContent = scenario.hint;

  const defaultText = scenario.qrURL || scenario.textNode.textContent;
  showClipboard(defaultText);
  paintSelection();

  if (applyImmediately) {
    applyCompletedShape(buildTargetShape(scenario), true);
  }
}

function buildTargetShape(scenario) {
  const sRect = surface.getBoundingClientRect();
  const targetEl = scenario.qrTarget || scenario.textNode;
  if (!sRect.width || !targetEl) return null;
  const tRect = targetEl.getBoundingClientRect();
  const padX = scenario.id === "qr" ? 6 : 8;
  const padY = scenario.id === "qr" ? 6 : 5;
  const x1 = Math.max(0.02, (tRect.left - sRect.left - padX) / sRect.width);
  const y1 = Math.max(0.02, (tRect.top - sRect.top - padY) / sRect.height);
  const x2 = Math.min(0.98, (tRect.right - sRect.left + padX) / sRect.width);
  const y2 = Math.min(0.98, (tRect.bottom - sRect.top + padY) / sRect.height);

  if (scenario.mode === "freehand") {
    const cx = (x1 + x2) / 2;
    const cy = (y1 + y2) / 2;
    const rx = (x2 - x1) / 2 + 0.015;
    const ry = (y2 - y1) / 2 + 0.025;
    const pts = [];
    const steps = 28;
    for (let i = 0; i <= steps; i++) {
      const a = (i / steps) * Math.PI * 2;
      const wobble = 1 + 0.03 * Math.sin(a * 3 + 0.7);
      pts.push({
        x: Math.max(0.01, Math.min(0.99, cx + Math.cos(a) * rx * wobble)),
        y: Math.max(0.01, Math.min(0.99, cy + Math.sin(a) * ry * wobble)),
      });
    }
    return { mode: "freehand", points: pts };
  }
  return { mode: scenario.mode, points: [{ x: x1, y: y1 }, { x: x2, y: y2 }] };
}

function applyCompletedShape(shape, silent = false) {
  if (!shape) return;
  selection = shape;
  paintSelection();
  const scenario = currentScenario();
  if (shape.mode === "translate") {
    const text = scenario.textNode
      ? (textInSelection(shape, scenario.textNode) || scenario.textNode.textContent)
      : "";
    showClipboard(text, "Translation overlay open.");
    updateTranslationText();
    translationOverlay.hidden = false;
  } else if (scenario.id === "qr" && qrHit(shape)) {
    showClipboard(scenario.qrURL, "QR code copied.");
    qrPreviewCard.hidden = false;
    if (!silent) showHud("QR code copied");
  } else if (scenario.textNode) {
    const text = textInSelection(shape, scenario.textNode);
    showClipboard(text, text ? "Selection ready to copy." : "No text selected.");
    if (text && !silent) showHud("Text copied");
  }
}

// Auto-tour playback
function cancelAnimation() {
  if (animFrame) {
    cancelAnimationFrame(animFrame);
    animFrame = null;
  }
  demoCursor.hidden = true;
}

function syncPlayback() {
  clearTimeout(tourTimer);
  const playing = pending !== null && inView && !document.hidden;
  demo.classList.toggle("playing", playing);
  if (!playing) {
    cancelAnimation();
    return;
  }
  tourTimer = setTimeout(pending.action, pending.delay);
}

function schedule(action, delay) {
  pending = { action, delay };
  syncPlayback();
}

function stopPlayback() {
  pending = null;
  clearTimeout(tourTimer);
  cancelAnimation();
  demo.classList.remove("playing");
}

function animateCurrentSelection(returningToStart = false) {
  const shape = buildTargetShape(currentScenario());
  if (!shape) {
    if (returningToStart) stopPlayback();
    else schedule(advanceScenario, 2400);
    return;
  }
  const duration = shape.mode === "freehand" ? 860 : 680;
  const startTime = performance.now();
  demoCursor.hidden = false;

  const tick = now => {
    if (!pending) return;
    const t = Math.min(1, (now - startTime) / duration);
    const eased = 1 - Math.pow(1 - t, 3);
    if (shape.mode === "freehand") {
      const count = Math.max(2, Math.round(eased * shape.points.length));
      drag = { mode: "freehand", points: shape.points.slice(0, count) };
      const tip = drag.points[drag.points.length - 1];
      demoCursor.style.left = `${tip.x * 100}%`;
      demoCursor.style.top = `${tip.y * 100}%`;
    } else {
      const [p0, p1] = shape.points;
      const tip = { x: p0.x + (p1.x - p0.x) * eased, y: p0.y + (p1.y - p0.y) * eased };
      drag = { mode: shape.mode, points: [p0, tip] };
      demoCursor.style.left = `${tip.x * 100}%`;
      demoCursor.style.top = `${tip.y * 100}%`;
    }
    paintSelection();
    if (t < 1) {
      animFrame = requestAnimationFrame(tick);
    } else {
      animFrame = null;
      drag = undefined;
      demoCursor.hidden = true;
      applyCompletedShape(shape, false);
      if (returningToStart) stopPlayback();
      else schedule(advanceScenario, 3000);
    }
  };
  animFrame = requestAnimationFrame(tick);
}

function advanceScenario() {
  const next = (sceneIndex + 1) % SCENARIOS.length;
  activateScenario(next);
  if (motionOff.matches) {
    applyCompletedShape(buildTargetShape(currentScenario()), true);
    if (next === 0) stopPlayback();
    else schedule(advanceScenario, 3000);
  } else {
    schedule(() => animateCurrentSelection(next === 0), 420);
  }
}

function play() {
  stopPlayback();
  activateScenario(0);
  if (motionOff.matches) {
    applyCompletedShape(buildTargetShape(currentScenario()), true);
    return;
  }
  schedule(() => animateCurrentSelection(false), 620);
}

scenarioDots.forEach((dot, index) => {
  dot.title = dot.dataset.title;
  dot.setAttribute("aria-label", dot.dataset.title);
  dot.addEventListener("click", () => {
    stopPlayback();
    activateScenario(index, { applyImmediately: true });
  });
});

// Manual pointer drawing
function pointerPoint(event) {
  const { left, top, width, height } = surface.getBoundingClientRect();
  return {
    x: Math.max(0, Math.min(1, (event.clientX - left) / width)),
    y: Math.max(0, Math.min(1, (event.clientY - top) / height)),
  };
}

function extendDrag(event) {
  const point = pointerPoint(event);
  const start = drag.points[0];
  const { width, height } = surface.getBoundingClientRect();
  drag.moved ||= Math.hypot((point.x - start.x) * width, (point.y - start.y) * height) >= 4;
  if (drag.mode === "freehand") drag.points.push(point);
  else drag.points[1] = point;
}

surface.addEventListener("pointerdown", event => {
  if (drag || !editor.hidden || !event.isPrimary || event.button !== 0) return;
  if (event.target.closest("button, select, a, form, .translation-overlay, .qr-preview-card")) return;
  stopPlayback();
  translationOverlay.hidden = true;
  qrPreviewCard.hidden = true;
  drag = {
    mode: preview.dataset.shape || "rectangle",
    pointerId: event.pointerId,
    points: [pointerPoint(event)],
    moved: false,
  };
  surface.setPointerCapture(event.pointerId);
  paintSelection();
});

surface.addEventListener("pointermove", event => {
  if (drag?.pointerId !== event.pointerId) return;
  extendDrag(event);
  paintSelection();
});

surface.addEventListener("pointerup", event => {
  if (drag?.pointerId !== event.pointerId) return;
  extendDrag(event);
  const finished = drag;
  drag = undefined;
  if (finished.moved) {
    applyCompletedShape(finished, false);
  }
  paintSelection();
});

function cancelDrag(event) {
  if (drag?.pointerId !== event.pointerId) return;
  drag = undefined;
  paintSelection();
}
surface.addEventListener("pointercancel", cancelDrag);
surface.addEventListener("lostpointercapture", cancelDrag);
new ResizeObserver(paintSelection).observe(surface);

// Pause auto-tour immediately when user interacts inside the preview window.
preview.addEventListener("pointerdown", () => stopPlayback(), { passive: true });
preview.addEventListener("focusin", () => stopPlayback());

selectAllButton.addEventListener("click", () => {
  stopPlayback();
  selection = undefined;
  translationOverlay.hidden = true;
  qrPreviewCard.hidden = true;
  const full = currentScenario().qrURL || currentScenario().textNode.textContent;
  showClipboard(full, "All sample text selected.");
  paintSelection();
});

function toggleEditor(editing) {
  editor.hidden = !editing;
  editButton.hidden = editing;
  sampleParagraph.hidden = editing;
  sampleHint.hidden = editing;
  surface.classList.toggle("can-draw", !editing);
  paintSelection();
  if (editing) input.focus();
}

editButton.addEventListener("click", () => {
  stopPlayback();
  editingSceneId = "slide";
  input.value = sampleText.textContent;
  toggleEditor(true);
});

for (const btn of preview.querySelectorAll(".edit-scene-text")) {
  btn.addEventListener("click", () => {
    stopPlayback();
    const scenario = currentScenario();
    if (!scenario.textNode) return;
    editingSceneId = scenario.id;
    Object.entries(scenePanels).forEach(([id, el]) => {
      el.hidden = id !== "slide";
    });
    input.value = scenario.textNode.textContent;
    toggleEditor(true);
  });
}

editor.querySelector(".cancel-edit").addEventListener("click", () => {
  toggleEditor(false);
  Object.entries(scenePanels).forEach(([id, el]) => {
    el.hidden = id !== currentScenario().id;
  });
});

editor.addEventListener("keydown", event => {
  if (event.key === "Escape") {
    event.preventDefault();
    editor.querySelector(".cancel-edit").click();
  }
});

editor.addEventListener("submit", event => {
  event.preventDefault();
  const target = SCENARIOS.find(s => s.id === editingSceneId)?.textNode || sampleText;
  if (target.textContent !== input.value) {
    target.textContent = input.value;
    target.removeAttribute("lang");
    selection = undefined;
    showClipboard(input.value, "Sample text updated.");
  }
  toggleEditor(false);
  Object.entries(scenePanels).forEach(([id, el]) => {
    el.hidden = id !== currentScenario().id;
  });
  paintSelection();
});

copyButton.addEventListener("click", async () => {
  stopPlayback();
  const value = clipboardValue;
  window.clearTimeout(resetCopyLabel);
  try {
    await navigator.clipboard.writeText(value);
    if (clipboardValue !== value) return;
    copyButton.textContent = "Copied";
    copyStatus.textContent = "Text copied to the clipboard.";
    showHud(currentScenario().id === "qr" ? "QR code copied" : "Text copied");
    resetCopyLabel = window.setTimeout(() => {
      copyButton.textContent = copyLabel();
      copyStatus.textContent = "";
    }, 2500);
  } catch {
    if (clipboardValue !== value) return;
    const range = document.createRange();
    range.selectNodeContents(clipboardText);
    const sel = window.getSelection();
    sel.removeAllRanges();
    sel.addRange(range);
    copyStatus.textContent = "Text selected. Press Command+C or Ctrl+C to copy it.";
    copyButton.textContent = "Selected";
  }
});

// Subtle 3D tilt on mouse hover
function tilt(x, y) {
  demo.style.setProperty("--rx", `${-y * 4}deg`);
  demo.style.setProperty("--ry", `${x * 5}deg`);
  demo.style.setProperty("--dx", `${x * 12}px`);
  demo.style.setProperty("--dy", `${y * 10}px`);
}
demo.addEventListener("pointermove", event => {
  if (motionOff.matches || event.pointerType !== "mouse") return;
  const rect = demo.getBoundingClientRect();
  tilt((event.clientX - rect.left) / rect.width - .5, (event.clientY - rect.top) / rect.height - .5);
});
demo.addEventListener("pointerleave", () => tilt(0, 0));

tryDemo.addEventListener("click", event => {
  event.preventDefault();
  demo.scrollIntoView({ block: "center", behavior: motionOff.matches ? "instant" : "smooth" });
  play();
});

motionOff.addEventListener("change", () => {
  tilt(0, 0);
  if (motionOff.matches && pending) {
    stopPlayback();
    activateScenario(0, { applyImmediately: true });
  }
});

const observer = new IntersectionObserver(([entry]) => {
  inView = entry.intersectionRatio >= .35;
  syncPlayback();
}, { threshold: .35 });
document.addEventListener("visibilitychange", syncPlayback);

if (motionOff.matches) {
  activateScenario(0, { applyImmediately: true });
} else {
  play();
}
observer.observe(demo);
