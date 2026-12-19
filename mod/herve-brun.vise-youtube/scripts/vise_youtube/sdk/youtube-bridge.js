(() => {
  if (window.__viseYoutubeBridge || window.top !== window) return;
  const hostname = location.hostname.toLowerCase();
  const youtubeDomains = ['youtube.com', 'youtube-nocookie.com', 'youtu.be'];
  if (!youtubeDomains.some((domain) => hostname === domain || hostname.endsWith(`.${domain}`))) return;
  const wv = window.chrome && window.chrome.webview;
  if (!wv) return;
  window.__viseYoutubeBridge = true;

  const FOCUSABLE = 'a[href],button:not([disabled]),input:not([disabled]):not([type=hidden]),select:not([disabled]),textarea:not([disabled]),summary,[data-focus],[tabindex]:not([tabindex="-1"])';
  const post = (message) => wv.postMessage(message);
  let current = null;
  let entry = location.href;
  try {
    const saved = sessionStorage.getItem('vise-youtube-entry');
    if (saved) entry = saved;
    else sessionStorage.setItem('vise-youtube-entry', entry);
  } catch (_) {}

  const isText = (el) => el && (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT' || el.isContentEditable);
  const visible = (el) => {
    try {
      const rect = el.getBoundingClientRect();
      const style = getComputedStyle(el);
      return rect.width > 0 && rect.height > 0 && style.display !== 'none' && style.visibility !== 'hidden';
    } catch (_) {
      return false;
    }
  };
  const all = () => {
    const result = [];
    const visit = (root) => {
      let elements;
      try { elements = root.querySelectorAll('*'); } catch (_) { return; }
      for (const el of elements) {
        try {
          if (el.matches(FOCUSABLE) && visible(el)) result.push(el);
        } catch (_) {}
        if (el.shadowRoot) visit(el.shadowRoot);
      }
    };
    visit(document);
    return result;
  };
  const find = (selector) => {
    let found = null;
    const visit = (root) => {
      if (found) return;
      let elements;
      try { elements = root.querySelectorAll(selector); } catch (_) { return; }
      for (const el of elements) {
        if (visible(el)) { found = el; return; }
        if (el.shadowRoot) visit(el.shadowRoot);
      }
      if (found) return;
      let allElements;
      try { allElements = root.querySelectorAll('*'); } catch (_) { return; }
      for (const el of allElements) if (el.shadowRoot) visit(el.shadowRoot);
    };
    visit(document);
    return found;
  };
  const focus = (el) => {
    if (current) current.classList.remove('vy-focus');
    current = el || null;
    if (!current) return;
    current.classList.add('vy-focus');
    try { current.focus({ preventScroll: true }); } catch (_) { current.focus(); }
    try { current.scrollIntoView({ block: 'nearest', inline: 'nearest' }); } catch (_) {}
  };
  const move = (direction) => {
    const items = all();
    if (!items.length) return;
    if (!current || !current.isConnected || !items.includes(current)) {
      focus(items[0]);
      return;
    }
    const a = current.getBoundingClientRect();
    const ax = a.left + a.width / 2;
    const ay = a.top + a.height / 2;
    let best = null;
    let bestScore = Infinity;
    for (const el of items) {
      if (el === current) continue;
      const b = el.getBoundingClientRect();
      const dx = b.left + b.width / 2 - ax;
      const dy = b.top + b.height / 2 - ay;
      let along;
      let side;
      if (direction === 'up') { along = -dy; side = dx; }
      else if (direction === 'down') { along = dy; side = dx; }
      else if (direction === 'left') { along = -dx; side = dy; }
      else { along = dx; side = dy; }
      if (along <= 1) continue;
      const score = along + Math.abs(side) * 2;
      if (score < bestScore) { best = el; bestScore = score; }
    }
    if (best) focus(best);
    else if (direction === 'up' || direction === 'down') {
      window.scrollBy({ top: direction === 'up' ? -160 : 160 });
    }
  };
  const video = () => find('video');
  const togglePlay = () => {
    const el = video();
    if (el) {
      if (el.paused) {
        const promise = el.play();
        if (promise && promise.catch) promise.catch(() => {});
      } else el.pause();
      return;
    }
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'k', code: 'KeyK', keyCode: 75, which: 75, bubbles: true }));
  };
  const toggleMute = () => {
    const el = video();
    if (el) {
      el.muted = !el.muted;
      el.dispatchEvent(new Event('volumechange', { bubbles: true }));
    }
  };
  const search = () => {
    const el = find('input[name="search_query"],input[type="search"],input#search');
    if (el) focus(el);
  };
  const press = () => {
    if (current && current.isConnected && visible(current)) {
      if (isText(current)) focus(current);
      else current.click();
    } else togglePlay();
  };
  const back = () => {
    const active = document.activeElement;
    if (isText(active)) { active.blur(); return; }
    if (entry && location.href !== entry && history.length > 1) {
      history.back();
      return;
    }
    post({ t: 'exit' });
  };
  const inputText = (text) => {
    const el = document.activeElement;
    if (!isText(el)) return false;
    if (el.isContentEditable) {
      document.execCommand('insertText', false, text);
      return true;
    }
    const start = el.selectionStart === null ? el.value.length : el.selectionStart;
    const end = el.selectionEnd === null ? start : el.selectionEnd;
    el.value = el.value.slice(0, start) + text + el.value.slice(end);
    el.selectionStart = el.selectionEnd = start + text.length;
    el.dispatchEvent(new Event('input', { bubbles: true }));
    return true;
  };
  const deleteText = () => {
    const el = document.activeElement;
    if (!isText(el) || el.isContentEditable) return false;
    const start = el.selectionStart === null ? el.value.length : el.selectionStart;
    const end = el.selectionEnd === null ? start : el.selectionEnd;
    if (start !== end) {
      el.value = el.value.slice(0, start) + el.value.slice(end);
      el.selectionStart = el.selectionEnd = start;
    } else if (start > 0) {
      el.value = el.value.slice(0, start - 1) + el.value.slice(start);
      el.selectionStart = el.selectionEnd = start - 1;
    }
    el.dispatchEvent(new Event('input', { bubbles: true }));
    return true;
  };
  const key = (message) => {
    const directions = { 37: 'left', 38: 'up', 39: 'right', 40: 'down' };
    if (directions[message.vk]) { move(directions[message.vk]); return; }
    if (message.vk === 8 && deleteText()) return;
    if (message.vk === 27 && isText(document.activeElement)) { document.activeElement.blur(); return; }
    if (message.vk === 13) {
      if (isText(document.activeElement)) {
        document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true }));
        document.activeElement.dispatchEvent(new Event('change', { bubbles: true }));
        document.activeElement.blur();
      } else press();
      return;
    }
    if (message.vk === 8 || message.vk === 27) { back(); return; }
    if (message.vk === 75) { togglePlay(); return; }
    if (message.vk === 77) { toggleMute(); return; }
    if (message.ch) inputText(message.ch);
  };

  wv.addEventListener('message', (event) => {
    const message = event.data || {};
    if (message.t === 'key') { key(message); return; }
    if (message.t !== 'pad') return;
    if (message.b === 'up' || message.b === 'down' || message.b === 'left' || message.b === 'right') move(message.b);
    else if (message.b === 'a') press();
    else if (message.b === 'b') back();
    else if (message.b === 'x') toggleMute();
    else if (message.b === 'y') search();
  });

  const installStyle = () => {
    if (document.getElementById('vy-focus-style')) return;
    const style = document.createElement('style');
    style.id = 'vy-focus-style';
    style.textContent = '.vy-focus{outline:3px solid #ff0033 !important;outline-offset:3px !important;}';
    (document.head || document.documentElement).appendChild(style);
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', installStyle, { once: true });
  else installStyle();
})();
