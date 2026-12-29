#!/usr/bin/env python3
"""A pretend IPTV provider for the simulator tests: Xtream Codes sign-in, a guide, live HLS and MPEG-TS channels (one of
them HEVC, like many 24/7 channels), catch-up, and movies in MP4 and MKV. Usage: mock_provider.py <folder with clips> [port]"""
import base64, json, os, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

CLIPS, PORT = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 8099
BASE = f"http://127.0.0.1:{PORT}"
SEG = 4
GROUPS = {"1": "News", "2": "Sports", "3": "24/7 Shows", "4": "Kids", "5": "Movies Channels", "6": "Local"}
NAMES = {"1": ["Harbor News", "World Desk", "City 24", "Market Watch"], "2": ["Meridian Sports", "Courtside", "Apex Motor"],
         "3": ["24/7 Classic Comedy", "24/7 Space Docs"], "4": ["Pebble Kids", "Toon Harbor"], "5": ["Cinema Vault", "Reel Classics"], "6": ["Riverside 4"]}
CH = []
for g, names in NAMES.items():
    for n in names: CH.append({"num": len(CH) + 1, "stream_id": 1000 + len(CH), "name": n, "category_id": g, "stream_icon": f"{BASE}/logo.png" if len(CH) % 3 == 0 else "",
                               "epg_channel_id": "", "tv_archive": 1 if g in "15" else 0, "tv_archive_duration": 3})
SHOWS = ["Morning Briefing", "The Midday Report", "Highlights Reel", "Quiz Rush", "Open House", "Late Edition", "World Tonight"]
MOVIES = [("Test Movie MP4", "mp4"), ("Test Movie MKV", "mkv")] + [(f"Feature {i}", "mp4") for i in range(3, 40)]
b64 = lambda s: base64.b64encode(s.encode()).decode()

def epg(sid):
    now, out = int(time.time()) // 1800 * 1800, []
    for k in range(-24, 60):
        s = now + k * 1800
        out.append({"title": b64(SHOWS[(k + sid) % len(SHOWS)]), "description": b64("What happened today, and what it means for tomorrow."), "start_timestamp": s, "stop_timestamp": s + 1800})
    return {"epg_listings": out}

def api(q):
    a = q.get("action", [""])[0]
    if q.get("username") != ["demo"] or q.get("password") != ["demo"]: return {"user_info": {"auth": 0}}
    if not a: return {"user_info": {"auth": 1, "status": "Active", "exp_date": str(int(time.time()) + 86400 * 200), "max_connections": "2", "active_cons": "1", "is_trial": "0"}, "server_info": {"timezone": "UTC"}}
    if a == "get_live_categories": return [{"category_id": k, "category_name": v} for k, v in GROUPS.items()]
    if a == "get_live_streams": return CH
    if a in ("get_simple_data_table", "get_short_epg"): return epg(int(q["stream_id"][0]))
    if a == "get_vod_categories": return [{"category_id": "1", "category_name": "Drama"}, {"category_id": "2", "category_name": "Comedy"}]
    if a == "get_vod_streams": return [{"stream_id": 1 + i, "name": n, "stream_icon": f"{BASE}/logo.png" if i % 4 == 1 else "", "category_id": str(1 + i % 2), "rating": 6 + i % 4, "year": str(1990 + i), "container_extension": e, "added": i} for i, (n, e) in enumerate(MOVIES)]
    if a == "get_vod_info":
        n, e = MOVIES[int(q["vod_id"][0]) - 1]
        return {"info": {"plot": "A lighthouse keeper finds a logbook that rewrites her family history, one storm at a time.", "genre": "Drama", "cast": "Mara Ellison, Tom Avery", "director": "Lena Hart", "duration_secs": 120, "rating": 7.4, "releasedate": "2019"}, "movie_data": {"container_extension": e}}
    if a == "get_series_categories": return [{"category_id": "9", "category_name": "Drama series"}]
    if a == "get_series": return [{"series_id": i, "name": f"Show {i}", "cover": "", "category_id": "9", "rating": 8, "plot": "A coastal town keeps its secrets.", "genre": "Drama"} for i in range(1, 9)]
    if a == "get_series_info":
        return {"info": {"plot": "A coastal town keeps its secrets until a new harbor master starts asking questions.", "genre": "Drama", "rating": 8.1},
                "episodes": {str(s): [{"id": f"{s}{e:02d}", "season": s, "episode_num": e, "title": f"Episode {e}", "container_extension": "mkv", "info": {"duration_secs": 120, "plot": "Someone new steps off the ferry."}} for e in range(1, 9)] for s in (1, 2, 3)}}
    return []

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, f, *a): sys.stderr.write("%s %s\n" % (time.strftime("%H:%M:%S"), f % a))
    def body(self, data, kind, code=200):
        self.send_response(code); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(data))); self.end_headers()
        if self.command != "HEAD": self.wfile.write(data)
    def file(self, name, kind):
        path = os.path.join(CLIPS, name)
        if not os.path.exists(path): return self.body(b"", "text/plain", 404)
        size, r = os.path.getsize(path), self.headers.get("Range")
        a, b = 0, size - 1
        if r:
            x, y = r.split("=")[1].split("-")
            a = int(x) if x else size - int(y); b = int(y) if x and y else size - 1
            if a >= size: return self.body(b"", kind, 416)
        self.send_response(206 if r else 200); self.send_header("Content-Type", kind); self.send_header("Accept-Ranges", "bytes"); self.send_header("Content-Length", str(b - a + 1))
        if r: self.send_header("Content-Range", f"bytes {a}-{b}/{size}")
        self.end_headers()
        if self.command == "HEAD": return
        with open(path, "rb") as f:
            f.seek(a); left = b - a + 1
            while left > 0:
                d = f.read(min(65536, left))
                if not d: break
                self.wfile.write(d); left -= len(d)
    def live(self, codec):
        n = len([f for f in os.listdir(CLIPS) if f.startswith(codec + "-seg")]); now = int(time.time()) // SEG
        out = ["#EXTM3U", "#EXT-X-VERSION:3", f"#EXT-X-TARGETDURATION:{SEG + 1}", f"#EXT-X-MEDIA-SEQUENCE:{now - 6}", f"#EXT-X-DISCONTINUITY-SEQUENCE:{(now - 6) // n}"]
        for k in range(now - 6, now):
            if k % n == 0: out.append("#EXT-X-DISCONTINUITY")
            out += [f"#EXTINF:{SEG}.0,", f"{BASE}/clip/{codec}-seg{k % n}.ts?n={k}"]
        self.body("\n".join(out).encode() + b"\n", "application/vnd.apple.mpegurl")
    def do_HEAD(self): self.do_GET()
    def do_GET(self):
        u = urlparse(self.path); p = u.path.strip("/").split("/")
        if p[0] == "player_api.php": return self.body(json.dumps(api(parse_qs(u.query))).encode(), "application/json")
        if p[0] == "logo.png": return self.file("logo.png", "image/png")
        if p[0] == "clip": return self.file(p[1], "video/mp2t")
        if p[0] == "live":
            sid, ext = p[3].split("."); ch = next(c for c in CH if c["stream_id"] == int(sid)); codec = "hevc" if ch["category_id"] == "3" else "h264"
            if ext == "m3u8": return self.live(codec)
            # an endless MPEG-TS stream at about its own speed
            self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.send_header("Connection", "close"); self.end_headers()
            data = open(os.path.join(CLIPS, codec + "-long.ts"), "rb").read(); secs = 60; step = 188 * 40
            try:
                sent, t0 = 0, time.time() - 4
                while sent < len(data):
                    self.wfile.write(data[sent:sent + step]); sent += step
                    time.sleep(max(0, sent / len(data) * secs - (time.time() - t0)))
            except (BrokenPipeError, ConnectionResetError): pass
            self.close_connection = True; return
        if p[0] == "timeshift":
            n = len([f for f in os.listdir(CLIPS) if f.startswith("h264-seg")])
            out = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-PLAYLIST-TYPE:VOD", f"#EXT-X-TARGETDURATION:{SEG + 1}"]
            for k in range(450):
                if k and k % n == 0: out.append("#EXT-X-DISCONTINUITY")
                out += [f"#EXTINF:{SEG}.0,", f"{BASE}/clip/h264-seg{k % n}.ts?n={k}"]
            return self.body(("\n".join(out) + "\n#EXT-X-ENDLIST\n").encode(), "application/vnd.apple.mpegurl")
        if p[0] in ("movie", "series"): return self.file("movie." + p[3].split(".")[-1], "video/mp4" if p[3].endswith("mp4") else "video/x-matroska")
        self.body(b"not here", "text/plain", 404)

ThreadingHTTPServer.daemon_threads = True
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
