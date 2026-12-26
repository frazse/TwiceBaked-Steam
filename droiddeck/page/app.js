(function () {
  "use strict";
  const STALE_MS = 2500;
  const RANKS = ["I", "II", "III", "IV"];
  const TIERS = ["#8792a8", "#559ade", "#be70e8", "#f37470"];
  const HEX = /^[0-9a-f]{6}$/i;
  const BASE64 = /^[A-Za-z0-9+/]+=*$/;

  const $ = (id) => document.getElementById(id);
  const icons = new Map();
  let state = null, stateAt = 0, items = null, link = "waiting", tab = "primary";
  try { tab = localStorage.getItem("tab") || tab; } catch (_) { /* storage is optional */ }

  function el(tag, cls, text) {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text !== undefined) node.textContent = text;
    return node;
  }
  const list = (value) => (Array.isArray(value) ? value : []);
  const css = (hex, fallback) => (HEX.test(hex || "") ? "#" + hex : fallback);
  const tierColor = (thing) => css(thing.color, TIERS[Math.max(0, Math.min(3, thing.tier | 0))]);

  function icon(id) {
    if (!icons.has(id)) return null;
    const img = el("img");
    img.src = icons.get(id);
    img.alt = "";
    return img;
  }

  /** Rebuilds a part of the page only when what it shows has changed. */
  const drawn = new Map();
  function draw(target, data, build) {
    const key = JSON.stringify(data);
    if (drawn.get(target) === key) return;
    drawn.set(target, key);
    target.replaceChildren(...build());
  }
  const ready = (things) => things.map((t) => (t && t.icon && icons.has(t.icon) ? 1 : 0)).join("");

  function slot(thing, badge) {
    const node = el("div", "slot tiered");
    node.style.setProperty("--tier", tierColor(thing));
    const img = icon(thing.icon);
    node.append(img || el("div", "noicon", thing.label || "?"));
    if (img) node.append(el("div", "name", thing.label || ""));
    if (badge) node.append(el("div", "badge", badge));
    node.addEventListener("click", () => toast(thing));
    return node;
  }

  let toastTimer = 0;
  function toast(thing) {
    const node = $("toast");
    node.textContent = (thing.label || "?") + (thing.count > 1 ? " ×" + thing.count : "");
    node.style.setProperty("--tier", tierColor(thing));
    node.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { node.hidden = true; }, 2500);
  }

  function drawHeader() {
    const s = state || {};
    $("wave").textContent = s.wave_label || "TWICEBAKED";
    const left = Number.isFinite(s.wave_time_left) ? s.wave_time_left : -1;
    $("timer").textContent = left >= 0 ? String(left) : "";
    $("timer").classList.toggle("low", left >= 0 && left <= 5);
    $("status").textContent = link === "port_busy" ? "Port in use"
      : !state ? "Waiting for Brotato"
      : s.paused ? "Paused" : s.scene === "shop" ? "Shop" : s.scene === "run" ? "" : "Connected";
    const known = s.hp !== undefined && s.max_hp > 0;
    const bar = known && s.hp_bar !== false;
    $("fill").style.width = bar ? Math.max(0, Math.min(100, (100 * s.hp) / s.max_hp)) + "%" : "0";
    $("health").classList.toggle("shield", s.shields > 0);
    $("hp").textContent = !known ? "Health —" : s.hp_label === false ? "" : s.hp + " / " + s.max_hp;
    $("shields").textContent = s.shields > 0 ? "Shields " + s.shields : "";
  }

  function drawWeapons() {
    const weapons = list(state && state.weapons).slice(0, 6);
    draw($("weapons"), [weapons, ready(weapons)], () => {
      const cells = weapons.map((w) => slot(w, RANKS[w.tier] || String((w.tier | 0) + 1)));
      while (cells.length < 6) cells.push(el("div", "slot"));
      return cells;
    });
  }

  function statRow(stat) {
    const row = el("div", "stat");
    const img = icon(stat.icon);
    if (img) row.append(img);
    const value = el("span", "value", stat.value);
    value.style.color = css(stat.color, "#e6e9ef");
    row.append(el("span", "label", stat.label), value);
    return row;
  }

  function drawStats(view, which) {
    const columns = [0, 1].map((i) => list(list(state && state[which])[i]).slice());
    if (which === "primary" && state) {
      if (state.evolution) columns[0].unshift(state.evolution);
      if (state.curse) columns[1].unshift(state.curse);
    }
    if (!columns[0].length && !columns[1].length) return empty(view, state ? "Start a run to see your stats" : "Waiting for Brotato");
    draw(view, [which, columns, ready(columns.flat())], () => {
      const grid = el("div", "stats");
      grid.style.setProperty("--rows", Math.max(columns[0].length, columns[1].length));
      for (const column of columns) {
        const col = el("div", "col");
        col.append(...column.map(statRow));
        grid.append(col);
      }
      return [grid];
    });
  }

  function drawItems(view) {
    const rows = list(items && items.items);
    if (!rows.length) return empty(view, state && items ? "No items yet" : "Waiting for Brotato");
    const scroll = view.firstChild && view.firstChild.className === "items" ? view.firstChild.scrollTop : 0;
    draw(view, ["items", rows, ready(rows)], () => {
      const grid = el("div", "items");
      grid.append(...rows.map((r) => slot(r, r.count > 1 ? "×" + r.count : "")));
      return [grid];
    });
    if (scroll && view.firstChild.scrollTop !== scroll) view.firstChild.scrollTop = scroll;
  }

  function empty(view, text) { draw(view, ["empty", text], () => [el("div", "empty", text)]); }

  function render() {
    drawHeader();
    drawWeapons();
    for (const button of document.querySelectorAll("nav button")) {
      button.classList.toggle("on", button.dataset.tab === tab);
      if (button.dataset.tab === "items") button.textContent = items && items.item_count ? "Items " + items.item_count : "Items";
    }
    if (tab === "items") drawItems($("view"));
    else drawStats($("view"), tab === "secondary" ? "secondary" : "primary");
  }

  let queued = false;
  function schedule() {
    if (queued) return;
    queued = true;
    requestAnimationFrame(() => { queued = false; render(); });
  }

  function receive(line) {
    let m;
    try { m = JSON.parse(line); } catch (_) { return; }
    if (!m || m.v !== 1) return;
    if (m.scene === "icon") {
      if (typeof m.id === "string" && typeof m.png === "string" && BASE64.test(m.png)) icons.set(m.id, "data:image/png;base64," + m.png);
    } else if (m.scene === "items") {
      items = m;
    } else {
      state = m;
      stateAt = performance.now();
    }
    schedule();
  }

  for (const button of document.querySelectorAll("nav button")) button.addEventListener("click", () => {
    tab = button.dataset.tab;
    try { localStorage.setItem("tab", tab); } catch (_) { /* storage is optional */ }
    window.droiddeck.haptic(15);
    render();
  });
  window.droiddeck.onMessage(receive);
  window.droiddeck.onStatus((status) => {
    link = status;
    if (status !== "connected") { state = null; items = null; }
    schedule();
  });
  setInterval(() => {
    if (state && performance.now() - stateAt > STALE_MS) { state = null; items = null; schedule(); }
  }, 500);
  render();
})();
