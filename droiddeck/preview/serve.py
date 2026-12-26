#!/usr/bin/env python3
"""Stands in for DroidDeck on a PC: serves the page and passes it what a mod (or --sample) sends.

  python3 preview/serve.py --sample      open http://127.0.0.1:8099/ and see made-up data
  DROIDDECK_COMPANION_TOKEN=x python3 preview/serve.py      wait for the real game on the link's port
"""
import argparse, base64, json, os, queue, socket, struct, threading, time, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TYPES = {".html": "text/html", ".js": "text/javascript", ".css": "text/css"}
BRIDGE = """(() => { const m = [], s = []; const d = window.droiddeck = { status: "waiting", info: {}, onMessage: f => m.push(f),
onStatus: f => { s.push(f); f(d.status); }, send: () => false, haptic() {} };
const q = new URLSearchParams(location.search);
if (q.has("tab")) localStorage.setItem("tab", q.get("tab"));
if (q.has("hold")) new Image().src = "/hold";  // delays the load event, so a headless screenshot has data
const e = new EventSource("/events"); e.onmessage = v => { const [k, t] = JSON.parse(v.data);
if (k === "status") { d.status = t; s.forEach(f => f(t)); } else m.forEach(f => f(t)); }; })();"""
clients, lock, last = [], threading.Lock(), {}


def publish(kind, text):
    with lock:
        if kind == "status":
            last.clear()
            last["status"] = (kind, text)
        else:
            o = json.loads(text)
            last[o.get("scene") + o.get("id", "") if o.get("scene") in ("icon", "items") else "state"] = (kind, text)
        for q in clients:
            q.put((kind, text))


class Page(BaseHTTPRequestHandler):
    def log_message(self, *_): pass

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/events":
            q = queue.Queue()
            with lock:
                for item in last.values(): q.put(item)
                clients.append(q)
            self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.end_headers()
            try:
                while True:
                    self.wfile.write(b"data: " + json.dumps(q.get()).encode() + b"\n\n"); self.wfile.flush()
            except OSError:
                return
            finally:
                with lock: clients.remove(q)
        if path == "/hold":
            time.sleep(2); self.send_error(404); return
        if path == "/":
            self.send_response(302); self.send_header("Location", "/page/index.html"); self.end_headers(); return
        if path == "/droiddeck/bridge.js":
            body, kind = BRIDGE.encode(), "text/javascript"
        else:
            file = (ROOT / path.lstrip("/")).resolve()
            if not (file.is_file() and (ROOT / "page") in file.parents):
                self.send_error(404); return
            body, kind = file.read_bytes(), TYPES.get(file.suffix, "application/octet-stream")
        self.send_response(200); self.send_header("Content-Type", kind); self.send_header("Cache-Control", "no-store")
        self.end_headers(); self.wfile.write(body)


def listen(port, token):
    """Same rules as DroidDeck: one client at a time, whose first line must be the token."""
    server = socket.create_server(("127.0.0.1", port))
    while True:
        publish("status", "waiting")
        conn, _ = server.accept()
        with conn, conn.makefile("rb") as lines:
            if lines.readline(4096).rstrip(b"\r\n").decode() != token:
                print("refused: wrong token", flush=True); continue
            print("connected", flush=True)
            publish("status", "connected")
            try:
                for line in lines: publish("message", line.decode().rstrip("\r\n"))
            except (OSError, ValueError) as e:
                print("link:", e, flush=True)
        print("closed", flush=True)


def png(rgb):
    rows = b"".join(b"\0" + b"".join(bytes(rgb) + (b"\xff" if (x - 7.5) ** 2 + (y - 7.5) ** 2 < 50 else b"\0") for x in range(16)) for y in range(16))
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return base64.b64encode(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 16, 16, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")).decode()


def sample():
    publish("status", "connected")
    for i, rgb in enumerate([(230, 90, 80), (90, 200, 120), (90, 140, 240), (240, 200, 90)]):
        publish("message", json.dumps({"v": 1, "scene": "icon", "id": f"i{i}", "png": png(rgb)}))
    stat = lambda n, v, i: {"label": n, "value": str(v), "icon": f"i{i % 4}", "color": "00ff00" if v > 0 else "ff0000" if v < 0 else "ffffff"}
    left = ["Max HP", "HP Regeneration", "% Life Steal", "% Damage", "Melee Damage", "Ranged Damage", "Elemental Damage", "% Attack Speed"]
    right = ["% Crit Chance", "Engineering", "Range", "Armor", "% Dodge", "% Speed", "Luck", "Harvesting"]
    sec = ["Consumable Heal", "XP Gain", "Pickup Range", "Items Price", "Explosion Damage", "Explosion Size", "Bounce", "Piercing", "Piercing Damage", "Damage against Bosses", "Knockback"]
    items = [{"label": f"Item number {i}", "tier": i % 4, "count": 1 + i % 3, "icon": f"i{i % 4}"} for i in range(60)]
    t = 0
    while True:
        publish("message", json.dumps({"v": 1, "scene": "run", "paused": False, "wave": 7, "wave_label": "WAVE 7", "wave_time_left": 40 - t // 4 % 41,
            "hp": 31 - t % 20, "max_hp": 31, "shields": 0, "hp_label": True, "weapons": [{"label": f"Long weapon {i}", "tier": i % 4, "icon": f"i{i % 4}"} for i in range(5)],
            "primary": [[stat(n, i * 3 - 6, i) for i, n in enumerate(c)] for c in (left, right)], "curse": stat("Curse", 4, 1),
            "secondary": [[stat(n, i - 2, i) for i, n in enumerate(c)] for c in (sec, sec)]}))
        if t % 4 == 0: publish("message", json.dumps({"v": 1, "scene": "items", "items": items, "item_count": 120}))
        t += 1; time.sleep(.25)


p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
p.add_argument("--sample", action="store_true"); p.add_argument("--http", type=int, default=8099)
a = p.parse_args()
port = int(json.loads((ROOT / "companion.json").read_text())["link"]["listen"].rsplit(":", 1)[1])
token = os.environ.get("DROIDDECK_COMPANION_TOKEN", "")
if not a.sample and not token: p.error("set DROIDDECK_COMPANION_TOKEN to the value the game gets")
threading.Thread(target=sample if a.sample else listen, args=() if a.sample else (port, token), daemon=True).start()
print(f"http://127.0.0.1:{a.http}/  link port {port}", flush=True)
ThreadingHTTPServer(("127.0.0.1", a.http), Page).serve_forever()
