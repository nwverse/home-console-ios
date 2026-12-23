"""假的控制台：不用真机器也能把 App 跑起来看，也是接口长什么样的参考。数据全是编的。
python3 -I tools/demo.py [端口=8095] [监听地址=127.0.0.1]"""
import http.server, json, math, random, struct, sys, time, urllib.parse, zlib

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8095
HOST = sys.argv[2] if len(sys.argv) > 2 else "127.0.0.1"
GB, TB, HOUR, DAY = 1e9, 1e12, 3600, 86400
now = time.time

def wave(t, mid, amp, seed=0, noise=0.12):
    """按时间算出来的假读数：一天一个起伏，加一点抖动；同一时刻每次都一样"""
    r = random.Random(int(t) * 31 + seed)
    v = mid + amp * math.sin(t / DAY * 2 * math.pi + seed) + amp * 0.35 * math.sin(t / 5000 + seed * 2) + mid * noise * (r.random() - 0.5)
    return round(max(0, v), 2)
def span(hours, n):
    end = now(); return [round(end - hours * HOUR * (1 - i / (n - 1))) for i in range(n)]

DEVICES = [("客厅电视", "192.168.1.31", "Living Room", "band5", 42, 2), ("macmini", "192.168.1.10", "Living Room", "wired", 180, 26), ("手机", "192.168.1.32", "Bedroom", "band6", 9, 1.2),
           ("平板", "192.168.1.33", "Bedroom", "band5", 6, 0.5), ("笔记本", "192.168.1.34", "Living Room", "mlo", 24, 5), ("游戏机", "192.168.1.35", "Living Room", "band5", 31, 0.8), ("扫地机", "192.168.1.36", "Living Room", "band2_4", 0.02, 0.05)]
ROUTES = [("直连", 0.8), ("中转机一", 0.13), ("中转机二", 0.05), ("分流网关", 0.02)]
SITES = ["video.example", "cdn.example.net", "update.example.com", "photos.example", "music.example", "code.example.org", "news.example", "mail.example"]
mac = lambda i: "02:00:00:00:00:%02x" % (i + 1)

def overview():
    t = now(); d, u = wave(t, 60, 30, 1), wave(t, 9, 4, 2)
    ping = {k: {"avg": wave(t, a, a * 0.05, i), "loss": 0} for i, (k, a) in enumerate([("router", 0.4), ("isp", 2.1), ("cloudflare", 6), ("google", 7), ("second", 168), ("relay1", 45)])}
    ping["relay1"]["loss"] = 2
    return {"wan": {"ip": "203.0.113.25", "up": True, "uptime": 12 * DAY + 5000, "now_mbps": [d, u], "series": [[x, wave(x, 60, 30, 1, 0.8), wave(x, 9, 4, 2, 0.8)] for x in span(1, 90)]},
            "nas": {"cpu": wave(t, 18, 6, 3), "mem": 54, "uptime": 41 * DAY, "age": 12, "temps": {"coretemp": 52}, "ping": ping, "services": {"jellyfin": True, "qbittorrent": True, "unraid": True}, "playing": [{"playing": "示例影片", "user": "客厅"}]},
            "router": {"conntrack": int(wave(t, 2100, 500, 4)), "conntrack_max": 65536}, "dns": {"queries": 182_400, "blocked": 21_300, "running": True, "protection": True, "avg_ms": 14},
            "traffic": {"down": 292 * GB, "up": 35.6 * GB, "devices": [{"dev": mac(i), "name": n, "down": d * GB, "up": u * GB} for i, (n, _, _, _, d, u) in enumerate(DEVICES)]},
            "alerts": [{"t": t - 5 * HOUR, "src": "选路", "msg": "中转机一丢包 12%，已换到中转机二", "level": "warn", "state": "recovered", "resolved": True, "why": "20 分钟后恢复", "fix_msg": "丢包回到 0，已换回来", "fix_t": t - 4.6 * HOUR},
                       {"t": t - 2 * HOUR, "src": "NAS", "msg": "媒体盘用了 91%，该清理了", "level": "warn", "state": "open", "resolved": False}]}

def resources():
    t = now()
    svc = lambda k, ms, **x: dict({"key": k, "ok": True, "ms": ms}, **x)
    box = lambda n, cpu, mem, pct, state="running": {"name": n, "state": state, "status": "Up 12 days" if state == "running" else "Exited", "cpu": cpu, "mem": mem, "mem_pct": pct}
    return {"services": [svc("jellyfin", 21, counts={"MovieCount": 312, "SeriesCount": 48, "EpisodeCount": 1630}, sessions=[{"playing": "示例影片", "user": "客厅", "device": "电视"}]),
                         svc("qbittorrent", 14, states={"downloading": 2, "stalledUP": 61, "uploading": 4}, torrents=67, dl_speed=8.2e6, up_speed=1.1e6)] + [svc(k, 10 + i) for i, k in enumerate(["kavita", "sonarr", "prowlarr", "bazarr", "adguard", "router", "unraid", "uptimekuma"])],
            "nas": {"age": 12, "host": {"cpu_pct": 18, "mem_total": 32 * 1024 ** 2, "mem_avail": 14 * 1024 ** 2, "uptime": 41 * DAY, "unraid": "7.1", "temps": {"coretemp": 52}},
                    "containers": [box("jellyfin", 6.2, "1.2GiB / 4GiB", 30), box("qbittorrent", 3.1, "740MiB / 2GiB", 36), box("syncthing", 0.4, "210MiB / 1GiB", 20), box("scrutiny", 0.1, "90MiB / 512MiB", 17), box("dozzle", 0.1, "30MiB / 256MiB", 11), box("kopia", 0.2, "160MiB / 1GiB", 15), box("vaultwarden", 0.1, "60MiB / 256MiB", 23), box("old-test", 0, "", 0, "exited")],
                    "vms": [{"name": "router", "state": "running"}, {"name": "lab", "state": "shut off"}],
                    "array": {"state": "STARTED", "mounts": [{"path": "/mnt/fast", "size": 2 * TB, "free": 0.9 * TB}, {"path": "/mnt/media", "size": 8 * TB, "free": 0.7 * TB}],
                              "disks": [{"name": "fast", "fs_size": 2 * TB, "fs_free": 0.9 * TB, "temp": 44, "status": "DISK_OK"}, {"name": "media", "fs_size": 8 * TB, "fs_free": 0.7 * TB, "temp": 47, "status": "DISK_OK"}]}},
            # 其他应用卡片上的数字；f 是写法：ago 时间戳、size 字节、temp 摄氏度
            "app_stats": {k: {"t": t - 100, "s": [dict({"l": l, "v": v}, **({"f": f[0]} if f else {})) for l, v, *f in s]} for k, s in {"kavita": [("系列", 128), ("册", 940)], "sonarr": [("在追", 12), ("缺的集", 3), ("7 天内更新", 9)], "prowlarr": [("种子站", 6), ("出错的站", 0)],
                          "bazarr": [("剧集", 48), ("缺字幕", 5)], "syncthing": [("文件夹", 4), ("连着的设备", 3)], "vaultwarden": [("条密码", 86), ("登录设备", 4)], "kopia": [("上次成功", t - 6 * HOUR, "ago"), ("共备份", 448 * GB, "size")], "scrutiny": [("块盘", 2), ("最高温度", 47, "temp")], "dozzle": [("容器在跑", 7), ("停着", 1)], "router": [("连接", 2140), ("设备", 14)]}.items()},
            "tailscale_peers": [{"name": "macmini", "ip": "100.64.0.10", "online": True}, {"name": "nas", "ip": "100.64.0.20", "online": True}, {"name": "second-router", "ip": "100.64.0.30", "online": True}, {"name": "old-laptop", "ip": "100.64.0.40", "online": False}]}

def macmini(q):
    G = 1024 ** 3
    if q.get("part") == "hist":
        ts = span({"1h": 1, "6h": 6, "24h": 24, "7d": 168, "30d": 720}.get(q.get("range"), 24), 180)
        s = {"cpu": (32, 14), "gpu": (12, 8), "tc": (58, 9), "tg": (52, 7), "ma": (9 * G, 2 * G), "mw": (3 * G, 0.3 * G), "mca": (6 * G, G), "mc": (1.5 * G, 0.5 * G), "pw": (22, 9), "pc": (14, 7), "dr": (9e6, 6e6), "dw": (5e6, 4e6), "n_en0_rx": (4e6, 3e6), "n_en0_tx": (1e6, 8e5)}
        return {"t": ts, "s": {k: [wave(t, a, b, i) for t in ts] for i, (k, (a, b)) in enumerate(s.items())}}
    t = now(); core = lambda i: {"u": wave(t, 24, 14, i, 1), "s": 6, "busy": wave(t, 30, 14, i, 1)}
    job = lambda n, **k: dict({"name": n, "loaded": True, "pid": 400, "rss": 0.4 * G, "cpu": 3, "up_s": 9 * DAY}, **k)
    prog = [{"name": n, "cpu": c, "rss": m * G} for n, c, m in [("node", 41, 1.9), ("python3", 22, 0.8), ("WindowServer", 14, 0.6), ("Safari", 9, 2.4), ("mds", 5, 0.3), ("kernel_task", 4, 0.2)]]
    return {"age": 3, "cpu": {"busy": 32, "user": 25, "sys": 7, "cores": [core(i) for i in range(10)], "clusters": {"P": 41, "E": 19}}, "freq": {"P": 3900, "E": 2100}, "load": [3.1, 2.8, 2.6],
            "static": {"os": "macOS 27", "ncpu": 10, "clusters": [["P", [0, 1, 2, 3]], ["E", [4, 5, 6, 7, 8, 9]]]}, "mem": {"total": 24 * G, "used": 14.6 * G, "swap_used": 0.4 * G, "app": 9.2 * G, "wired": 3.1 * G, "comp": 1.6 * G, "cached": 6.4 * G, "pressure": 31, "plevel": 1},
            "gpu": {"busy": 11, "freq": 620}, "vols": [{"name": "硬盘", "pct": 63, "avail": 370 * GB, "total": TB}], "io": {"r": 9e6, "w": 4e6}, "temp": {"cpu": 58, "gpu": 51}, "fans": [{"rpm": 1000}], "power": {"sys": 21, "chip": 13, "cpu": 9}, "uptime": 23 * DAY,
            "kc": {"ok": True, "ms": 4.2}, "services": [job("控制台"), job("采集"), job("每日备份", pid=None, periodic=True, log_t=now() - 7 * HOUR, last_exit=0)], "top_cpu": prog, "top_mem": sorted(prog, key=lambda p: -p["rss"]),
            "by_job": [{"name": n, "cpu": c, "desc": w} for n, c, w in [("主服务", 88, "收发消息、排任务"), ("网页内容", 41, "浏览器里开着的网页"), ("屏幕显示", 22, "把所有窗口画到屏幕上"), ("系统搜索索引", 9, "聚焦搜索给文件建索引"), ("系统日志", 4, "收集各程序的日志")]],
            "by_mem": [{"name": n, "rss": m * G, "desc": w} for n, m, w in [("虚拟机", 4.6, "几个服务都装在这里面"), ("网页内容", 2.4, "浏览器里开着的网页"), ("主服务", 1.9, "收发消息、排任务"), ("系统组件", 1.7, "几百个零碎的系统程序加起来"), ("系统搜索索引", 0.8, "聚焦搜索的索引库")]]}

def ci():
    t = now(); run = lambda what, branch, state, h, **k: dict({"what": what, "branch": branch, "state": state, "created": t - h * HOUR - 60, "start": t - h * HOUR}, **k)
    return {"t": t, "age": 6, "mbp_t": t, "mbp_paused": False, "mbp": {"cpu": 46, "mem_free": 58, "mem_size": 32 * 1024 ** 3, "disk_size": TB, "disk_free": 214 * GB, "ac": True, "batt": 100, "idle_s": 1500, "online": True, "busy": True, "sims": 2},
            "runs": [run("全页面检查", "main", "running", 0.4, where="笔记本", step="Sweep"), run("编译和测试", "feature/search", "running", 0.1, where="台式机", step="Build for testing"), run("编译和测试", "fix/login", "queued", 0.05)] +
                    [run("编译和测试", b, "done", h, where=w, result=r, end=t - h * HOUR + 700) for b, h, w, r in [("feature/search", 2, "笔记本", "success"), ("fix/login", 3, "台式机", "failure"), ("main", 6, "笔记本", "success")]],
            "sweep": {"running": False, "paused": False, "next": (t // DAY + 1) * DAY, "plan": [{"seg": f"第 {i} 组"} for i in (3, 4, 5)], "done": [{"seg": f"第 {i} 组", "where": "笔记本", "t": t - (5 + i) * HOUR, "result": "success"} for i in (1, 2)]}}

def gpu():
    t = now(); run = lambda n, h, r, **k: dict({"name": n, "start": t - h * HOUR, "dur": 1500, "result": r, "w": 1920, "h": 1080, "frames": 240, "steps": 30}, **k)
    return {"reachable": True, "status": "rendering", "status_t": "正在渲", "age": 5, "last_ok": t, "boot": t - 3 * DAY, "gpu": {"util": 97, "mem_used": 21000, "mem_total": 24564, "temp": 71, "fan": 58, "power": 318, "limit": 350, "driver": "600.10"},
            "job": {"name": "示例片段 03", "stage_t": "第 2 步，共 3 步", "pct": 46, "eta": 840, "elapsed": 730, "stall": 8, "w": 1920, "h": 1080, "frames": 240, "steps": 30},
            "runs": [run("示例片段 03", 0.2, "running"), run("示例片段 02", 2, "ok"), run("示例片段 01", 5, "ok"), run("测试", 27, "fail", why="显存不够")],
            "sys": {"commit_limit": 96 * 1024 ** 3, "commit_free": 41 * 1024 ** 3, "vols": [{"l": "C", "size": TB, "free": 310 * GB}, {"l": "D", "size": 4 * TB, "free": 1.9 * TB}]},
            "events": [{"t": t - 3 * DAY, "kind": "boot"}, {"t": t - 3 * DAY - 90, "kind": "restart", "why": "系统更新"}], "offline": []}

def nas(q):
    if q.get("part") == "ov":
        return {"wan": {"today": {"down": 121 * GB, "up": 14 * GB}, "h24": {"down": 292 * GB, "up": 35.6 * GB}}, "nas": {"st": "good", "issues": [], "disks": [{"name": "高速盘", "temp": 44}, {"name": "媒体盘", "temp": 47}]}, "dns_today": {"queries": 81_200, "blocked": 9_640}}
    t = now(); return {"fast": {"cpu": {"all": wave(t, 18, 6, 3), "iowait": 1.2}, "temps": {"cpu": {"pkg": 52}}, "disks": {"nvme0n1": {"r": 22e6, "w": 8e6}, "nvme1n1": {"r": 3e6, "w": 1e6}}},
                       "slow": {"pools": [{"name": "fast", "errors": {"read": 0}, "scrub": {"started": t - 9 * DAY}}, {"name": "media", "errors": {"read": 0}, "scrub": {"started": t - 9 * DAY}}]}}

def item(k, v, st="good"): return {"k": k, "v": v, "st": st}
def router(q):
    t, p = now(), q.get("part")
    if p == "summary": return {"title": "软路由", "sub": "4 项都正常", "items": [item("外网", "在线"), item("CPU", "9%"), item("内存", "38%"), item("连接数", "2,140")]}
    if p == "live": return {"cpu": wave(t, 9, 4, 5), "mem": {"total": 4e9, "avail": 2.5e9}, "ct": int(wave(t, 2100, 500, 4)), "ct_max": 65536, "load": [0.21], "up": 33 * DAY, "if": {"pppoe-wan": {"rx": wave(t, 60, 30, 1), "tx": wave(t, 9, 4, 2)}}}
    if p == "all":
        ts = span(1, 180); return {"hist": {"t": ts, "wr": [wave(x, 60, 30, 1, 0.8) for x in ts], "wt": [wave(x, 9, 4, 2, 0.8) for x in ts], "ct": [wave(x, 2100, 500, 4) for x in ts], "cpu": [wave(x, 9, 4, 5) for x in ts]}}
    if p == "rrd": return {"series": {k: {"rows": [[x, wave(x, a, a * 0.1, i)] for x in span(24, 200)]} for i, (k, a) in enumerate([("ping_cf", 6), ("ping_g", 7)])}}
    return {"wan": {"up": True, "uptime": 12 * DAY, "ip": "203.0.113.25"}, "wan6": {"up": True}, "board": {"release": {"version": "24.10"}}, "leases4": [{}] * 14,
            "fw": {"redirects": [{"src": "wan", "dest_name": "nas", "proto": "tcp", "src_dport": "44300", "dest_port": "443", "name": "反向代理"}]}, "upnp": [{"name": "游戏机", "descr": "game", "extport": "3074"}],
            "services": [{"name": n, "running": 1} for n in ["network", "dnsmasq", "odhcpd", "miniupnpd", "dropbear", "uhttpd"]], "ppp_events": [{"t": t - 12 * DAY, "ip": "203.0.113.25", "old_ip": "203.0.113.90"}]}

def second(q):
    t, p, ts = now(), q.get("part"), span(1, 180)
    if p == "summary": return {"title": "老家", "sub": "都正常", "items": [item("外网", "在线"), item("到这边", "168 毫秒"), item("NAS", "CPU 12%")], "alerts": [{"st": "warn", "msg": "2 号盘有 1 个坏扇区"}]}
    if p == "live": return {"ok": True, "age": 6, "now": {"cpu": wave(t, 7, 3, 6), "mem": {"total": 1e9, "avail": 4.4e8}, "ct": 1210, "wan": {"down": wave(t, 12, 8, 7), "up": wave(t, 3, 2, 8)}, "uptime": 61 * DAY}, "hist": {"t": ts, "wd": [wave(x, 12, 8, 7, 0.9) for x in ts], "wu": [wave(x, 3, 2, 8, 0.9) for x in ts]}}
    host = lambda i, label, kind, on, rtt: {"key": mac(40 + i), "mac": mac(40 + i), "label": label, "kind": kind, "ip": "192.168.2.%d" % (10 + i), "online": on, "rtt": rtt, "loss": 0, "last_on": t - 3 * DAY}
    devs = [host(0, "NAS", "qnap", True, 0.4), host(1, "台式机", "pc", True, 0.7), host(2, "路由器", "ap", True, 1.2), host(3, "摄像头", "iot", True, 18), host(4, "空气净化器", "iot", True, 24), host(5, None, "other", False, None)]
    if p == "router": return {"router_age": 8, "devices": devs, "events": [{"t": t - k * HOUR, "k": mac(43), "ip": "192.168.2.13", "on": k % 2 == 0} for k in range(1, 6)]}
    disk = lambda b, r: {"bay": b, "model": "示例硬盘", "temp": 41, "poh": 21000, "realloc": r, "pending": 0, "smart": "GOOD", "bytes": 8 * TB}
    return {"router": {"wan": {"up": True, "ip": "198.51.100.7"}, "host": {"ct_max": 65536}}, "link": {"ping": {"avg": 168, "loss": 0}, "lines": [{"k": k, "name": n, "sh": {"avg": a, "loss": 0}} for k, n, a in [("relay1", "中转机一", 41), ("relay2", "中转机二", 66)]]},
            "qnap": {"cpu": 12, "mem_pct": 47, "temp": {"cpu": 49}}, "devices": devs, "disks": [disk(1, 0), disk(2, 1)], "vols": [{"name": "DataVol1", "size": 7.2 * TB, "free": 2.9 * TB, "raid_type": "RAID 1"}], "ext": [], "svc": [{"name": "文件共享", "running": True}], "containers": [{"name": "jellyfin", "state": "running"}]}

def bus(q):
    t = now(); job = lambda n, s, **k: dict({"name": n, "state": s, "host": "macmini", "seen": t}, **k)
    return {"seq": 1, "bridges": {}, "tasks": [job("照片备份", "running", started=t - 1300, done=6400, total=9200, unit="张", pct=69, eta=t + 600, stage="正在传到网盘"), job("字幕转写", "waiting", started=t - 300, msg="等显卡空出来"), job("每周整理", "done", ended=t - 9 * HOUR, pct=100), job("旧任务", "failed", ended=t - 30 * HOUR, msg="网盘满了")]}

ROOMS = [(1, "客厅", [60, 60, 560, 460]), (2, "厨房", [560, 60, 940, 320]), (3, "主卧", [560, 320, 940, 740]), (4, "书房", [60, 460, 320, 740]), (5, "走廊", [320, 460, 560, 740])]
def vacuum():
    poly = lambda b: [[b[0], b[1]], [b[2], b[1]], [b[2], b[3]], [b[0], b[3]]]
    path = [[90 + (i % 2) * 430, 90 + i * 22] for i in range(16)]
    return {"ok": True, "age": 4, "status": {"state": 8, "state_name": "在充电", "battery": 100, "charging": True, "clean_area_m2": 62.4, "clean_time_s": 4100, "fan_power": 102, "modes": {"fan": "标准", "route": "标准"}, "cleaning": False, "error_code": 0, "fix": {"on": True, "hour": 14}, "auto": {"on": False},
            "consumables": [{"name": n, "left_pct": p, "eta_days": d} for n, p, d in [("主刷", 71, 120), ("边刷", 38, 45), ("滤网", 18, 12)]]},
            "map": {"rooms": [{"id": i, "name": n, "poly": poly(b)} for i, n, b in ROOMS], "path": path, "charger": {"x": 90, "y": 90}, "robot": {"x": 110, "y": 96}}}
def plan():
    """户型图：白底黑墙的 PNG"""
    W, H = 1000, 800; px = [bytearray(b"\xff" * W) for _ in range(H)]
    for _, _, (a, b, c, d) in ROOMS:
        for x in range(a, c + 1):
            for y in (b, d):
                for k in range(-3, 4): px[y + k][x] = 40
        for y in range(b, d + 1):
            for k in range(-3, 4): px[y][a + k] = 40; px[y][c + k] = 40
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 0, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(b"".join(b"\0" + bytes(r) for r in px))) + chunk(b"IEND", b"")

def dns(q):
    names = {ip: n for n, ip, *_ in DEVICES}
    if q.get("part") == "client_domains": return {"client_domains": {ip: [[s, 900 - 100 * i] for i, s in enumerate(SITES)] for ip in names}}
    base = now() // HOUR * HOUR; hrs = [base - HOUR * (167 - i) for i in range(168)]
    qs = [int(wave(t, 7600, 2600, 9, 0.3)) for t in hrs]; bl = [int(x * 0.12) for x in qs]
    rank = lambda l, top: [{s: int(top / (i + 1))} for i, s in enumerate(l)]
    return {"dns_queries": qs, "blocked_filtering": bl, "num_dns_queries": sum(qs), "num_blocked_filtering": sum(bl), "avg_processing_time": 0.014, "client_names": names, "top_queried_domains": rank(SITES, 98000), "top_blocked_domains": rank(["ads.example", "track.example", "metrics.example"], 31000),
            "top_clients": rank(["192.168.1.1"] + list(names), 610000), "top_upstreams_responses": rank(["https://1.1.1.1:443/dns-query", "https://8.8.8.8:443/dns-query", "192.168.1.1:53"], 240000), "top_upstreams_avg_time": [{"https://1.1.1.1:443/dns-query": 0.021}, {"https://8.8.8.8:443/dns-query": 0.024}, {"192.168.1.1:53": 0.002}]}

def traffic(q):
    k = int(q.get("hours", 24)) / 24
    split = lambda d, u, l: [{"site": s, "route": ROUTES[i % 3][0], "down": d * GB * k * 0.45 / (i + 1), "up": u * GB * k * 0.45 / (i + 1)} for i, s in enumerate(l)]
    return {"down": 292 * GB * k, "up": 35.6 * GB * k, "devices": [{"dev": mac(i), "name": n, "down": d * GB * k, "up": u * GB * k, "sites": split(d, u, SITES)} for i, (n, _, _, _, d, u) in enumerate(DEVICES)],
            "routes": [{"route": n, "down": 292 * GB * k * s, "up": 35.6 * GB * k * s} for n, s in ROUTES], "sites": split(292, 35.6, SITES)}
def hourly(q):
    n = int(q.get("hours", 24)); base = now() // HOUR * HOUR; hrs = [base - HOUR * (n - i) for i in range(n + 1)]; tot = [wave(t, 13, 8, 11, 0.6) * GB for t in hrs]; s = sum(d[4] for d in DEVICES)
    return {"hours": hrs, "route": {r: [x * p for x in tot] for r, p in ROUTES}, "dev": {d[0]: [x * d[4] / s for x in tot] for d in DEVICES}}
SHAPE = {"wan.down": (60, 30), "wan.up": (9, 4), "nas.cpu": (18, 6), "nas.mem": (54, 3), "router.conntrack": (2100, 500), "gw.conns": (60, 30), "qb.dl": (40, 30), "qb.up": (8, 6), "temp.coretemp": (52, 5), "disktemp.fast": (44, 3), "disktemp.media": (47, 3), "disk.mnt_fast": (55, 1), "disk.mnt_media": (91, 0.5),
         "ping.isp.ms": (2.1, 0.3), "ping.cloudflare.ms": (6, 0.8), "ping.google.ms": (7, 0.8), "ping.second.ms": (168, 6), "ping.relay1.ms": (45, 3), "ping.relay2.ms": (71, 4)}
def series(q):
    h = {"1h": 1, "6h": 6, "24h": 24, "7d": 168, "30d": 720}.get(q.get("range"), 24); ts = span(h, 180); out = []
    for i, k in enumerate(q.get("keys", "").split(",")[:20]):
        a, b = SHAPE.get(k, (0, 0) if k.endswith(".loss") else (8, 4)); out.append({"key": k, "step": h * HOUR / 180, "points": [[t, v := wave(t, a, b, i), v] for t in ts]})
    return out
def events(q):
    t = now(); e = lambda h, src, msg, level="warn", state="recovered", why="自己恢复了": {"t": t - h * HOUR, "src": src, "msg": msg, "level": level, "state": state, "resolved": state == "recovered", "why": why}
    return [e(2, "NAS", "媒体盘用了 91%，该清理了", state="open"), e(5, "选路", "中转机一丢包 12%，已换到中转机二"), e(9, "维护", "软路由升级", "info"), e(26, "外网", "重新拨号，断了 20 秒"), e(31, "选路", "中转机二延迟变高"), e(31.2, "选路", "中转机二延迟变高"), e(50, "Mac", "备份比平时慢", state="quiet")]

API = {"api/whoami": lambda q: {"can_act": True}, "api/overview": lambda q: overview(), "api/resources": lambda q: resources(), "api/x/macmini": macmini, "api/x/ci": lambda q: ci(), "api/x/gpu": lambda q: gpu(), "api/x/nas": nas, "api/x/router": router, "api/x/second": second,
       "api/x/backup": lambda q: {"sources": [{"name": n, "state": "正常", "last_ok": {"t": now() - 6 * HOUR, "size": s * GB}} for n, s in [("照片", 410), ("文档", 38)]]}, "api/x/bus": bus, "api/x/tasks": lambda q: {"age": 20, "tasks": [{"name": "媒体库扫描", "cpu": 0.8, "pct": 40}]}, "api/x/vacuum": lambda q: vacuum(),
       "api/devices": lambda q: [{"mac": mac(i), "name": n, "host": n, "ip": ip, "deco": {"deco_name": node, "band": band, "online": True}, "down24": d * GB, "up24": u * GB, "expires": now() + 40000} for i, (n, ip, node, band, d, u) in enumerate(DEVICES)],
       "api/live": lambda q: {"devices": {mac(i): {"routes": {"直连": {"down": wave(now(), d[4] / 8, d[4] / 16, i), "up": wave(now(), d[5] / 8, d[5] / 16, i)}}} for i, d in enumerate(DEVICES)}},
       "api/events": events, "api/dns": dns, "api/traffic": traffic, "api/traffic_hourly": hourly, "api/series": series}
PAGE = """<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width"><style>body{font:16px -apple-system;padding:40px 24px;color:#5b6b80}@media(prefers-color-scheme:dark){body{background:#0a0f1a;color:#9fb0c6}}</style>
<h2 id=t></h2><p>没有原生版的页会打开你自己控制台的网页版，地址是 <code>/#页面 id</code>。</p><script>var CUR;function f(){CUR=location.hash.slice(1);t.textContent='网页版示例：'+CUR}f();onhashchange=f</script>"""

class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def out(self, body, ct="application/json", code=200):
        self.send_response(code); self.send_header("Content-Type", ct); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        u = urllib.parse.urlparse(self.path); p = u.path.strip("/"); q = dict(urllib.parse.parse_qsl(u.query))
        if p in API:
            if p == "api/x/bus" and "wait" in q and q.get("since") == "1": time.sleep(min(20, float(q["wait"])))      # 有变化才返回；这里没有变化，等到点
            return self.out(json.dumps({"user": "demo", "data": API[p](q)}, ensure_ascii=False).encode())
        if p == "static/plan.png": return self.out(plan(), "image/png")
        if p == "": return self.out(PAGE.encode(), "text/html; charset=utf-8")
        self.out(b'{"error":"not found"}', code=404)
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0)); self.out(json.dumps({"ok": True, "message": "假接口收到"}).encode())

if __name__ == "__main__":
    print("http://%s:%d" % (HOST, PORT)); http.server.ThreadingHTTPServer((HOST, PORT), H).serve_forever()
