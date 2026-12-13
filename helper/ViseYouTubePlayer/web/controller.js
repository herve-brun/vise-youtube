// controller.js — injecté dans m.youtube.com par ViseYouTubePlayer.
// Navigation façon manette : anneau de focus sur les éléments cliquables,
// commandes reçues via window.chrome.webview (PostWebMessageAsJson).
// Commandes : 2 haut, 3 bas, 4 gauche, 5 droite, 6 valider, 7 retour, 8 plein écran.
(() => {
  if (self !== top || !['m.youtube.com', 'www.youtube.com', 'consent.youtube.com'].includes(location.hostname)) return;
  const bridge = window.chrome.webview;
  const SELECTORS = 'a[href],button,[role="button"],[role="tab"],summary,video,ytm-search-box,[class*="search-box"]';
  let current = null, ring = null, active = false;

  const visible = node => {
    const r = node.getBoundingClientRect();
    if (r.width < 12 || r.height < 12 || r.bottom < 0 || r.top > innerHeight || r.right < 0 || r.left > innerWidth) return false;
    const x = Math.min(innerWidth - 1, Math.max(0, r.left + r.width / 2));
    const y = Math.min(innerHeight - 1, Math.max(0, r.top + r.height / 2));
    const hit = document.elementFromPoint(x, y);
    return hit && (node === hit || node.contains(hit));
  };

  const targets = () => [...document.querySelectorAll(SELECTORS)].filter(visible);

  function highlight(node) {
    current = node;
    if (!node || !active) { ring?.remove(); return; }
    const r = node.getBoundingClientRect();
    if (!ring) {
      ring = document.createElement('div');
      ring.setAttribute('aria-hidden', 'true');
      ring.style.cssText = 'position:fixed;pointer-events:none;z-index:2147483647;box-sizing:border-box;border:3px solid #73eaff;border-radius:8px;box-shadow:0 0 2px 2px #111';
    }
    Object.assign(ring.style, {
      left: Math.max(0, r.left) + 'px', top: Math.max(0, r.top) + 'px',
      width: Math.min(innerWidth, r.right) - Math.max(0, r.left) + 'px',
      height: Math.min(innerHeight, r.bottom) - Math.max(0, r.top) + 'px'
    });
    (document.fullscreenElement || document.body)?.append(ring);
  }

  function move(dir) {
    const list = targets();
    if (!list.length) return;
    if (!list.includes(current)) { highlight(list[0]); return; }
    const r = current.getBoundingClientRect();
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    const score = node => {
      const b = node.getBoundingClientRect();
      const nx = b.left + b.width / 2, ny = b.top + b.height / 2;
      const dx = nx - cx, dy = ny - cy;
      if (dir === 2 && dy >= -8) return Infinity;
      if (dir === 3 && dy <= 8) return Infinity;
      if (dir === 4 && dx >= -8) return Infinity;
      if (dir === 5 && dx <= 8) return Infinity;
      const primary = dir === 2 || dir === 3 ? Math.abs(dy) : Math.abs(dx);
      const secondary = dir === 2 || dir === 3 ? Math.abs(dx) : Math.abs(dy);
      return primary * 2 + secondary;
    };
    let best = null, bestScore = Infinity;
    for (const node of list) {
      if (node === current) continue;
      const s = score(node);
      if (s < bestScore) { bestScore = s; best = node; }
    }
    highlight(best ?? list[0]);
  }

  function activate() {
    if (!current) return;
    if (current.tagName === 'VIDEO') { current.paused ? current.play() : current.pause(); return; }
    const r = current.getBoundingClientRect();
    const x = r.left + r.width / 2, y = r.top + r.height / 2;
    current.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, clientX: x, clientY: y, pointerId: 1 }));
    current.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, clientX: x, clientY: y, pointerId: 1 }));
    current.click();
  }

  function back() {
    if (history.length > 1 && document.referrer.includes('youtube.com')) history.back();
    else bridge.postMessage({ exit: true });
  }

  window.viseYtToggleFullscreen = () => {
    const v = document.querySelector('video');
    if (v?.requestFullscreen) { v.requestFullscreen(); return true; }
    return false;
  };

  bridge.addEventListener('webmessage', e => {
    let msg;
    try { msg = JSON.parse(e.data); } catch { return; }
    if (msg.kind === 'open') { active = true; highlight(current ?? targets()[0]); }
    else if (msg.kind === 'close') { active = false; ring?.remove(); }
    else if (msg.kind === 'pad' && active) {
      if (msg.command === 2) move(2);
      else if (msg.command === 3) move(3);
      else if (msg.command === 4) move(4);
      else if (msg.command === 5) move(5);
      else if (msg.command === 6) activate();
      else if (msg.command === 7) back();
      else if (msg.command === 8) window.viseYtToggleFullscreen();
    }
  });

  document.addEventListener('click', e => { if (active) e.stopPropagation(); }, true);
})();
