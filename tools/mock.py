"""测试用的假控制台：python3 -I tools/mock.py <接口样例目录> [端口] [多少秒后退出] [监听地址]；样例目录里每个接口一个文件，如 api_x_macmini.json
/partial 部分接口失败；/empty 字段全缺；/wrong 类型全乱；/dies 取过一轮后就断开"""
import http.server, json, sys, time, collections
D, PORT = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 18095
seen = collections.Counter()
def scramble(o, i=0):
    if isinstance(o, dict): return {k: scramble(v, n) for n, (k, v) in enumerate(o.items())}
    if isinstance(o, list): return "乱" if i % 2 else {str(n): scramble(v, n) for n, v in enumerate(o[:5])}
    if isinstance(o, bool): return "是"
    if isinstance(o, (int, float)): return [None, "abc", [], {}, True, 1e300][i % 6]
    return [None, 0, [], {}][i % 4]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def out(self, code, body, ct="application/json"):
        self.send_response(code); self.send_header("Content-Type", ct); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        p = self.path.split("?")[0].strip("/")
        ok = "CF_Authorization=" in (self.headers.get("Cookie") or "")
        if p in ("login", "login/enter") or p.startswith("cdn-cgi"):    # 模仿 Cloudflare 登录
            if p == "login/enter" or p == "login" and not ok:
                self.send_response(302); self.send_header("Location", "/login" if p == "login/enter" else "/cdn-cgi/login")
                if p == "login/enter": self.send_header("Set-Cookie", "CF_Authorization=ok; Path=/; HttpOnly")
                self.send_header("Content-Length", "0"); self.end_headers(); return
            return self.out(200, ('<meta charset=utf-8><meta name=viewport content="width=device-width"><h1>%s</h1><a href="/login/enter">进去</a>' % ("首页" if ok else "登录")).encode(), "text/html")
        if p == "login/app-login":                                     # 系统登录窗口登录完，跳回 App
            self.send_response(302); self.send_header("Location", "kchome://login?token=a.b.c"); self.send_header("Content-Length", "0"); self.end_headers(); return
        mode, path = p.split("/", 1)
        if mode == "login":
            if not ok: return self.out(401, b"<html>login", "text/html")
            return self.out(200, open(D + "/" + path.replace("/", "_") + ".json", "rb").read())
        f = D + "/" + path.replace("/", "_") + ".json"
        if mode == "dies":
            seen[path] += 1
            if path != "api/whoami" and seen[path] > 1 or path == "api/whoami" and seen["api/overview"] > 1:
                self.connection.close(); return
        elif path != "api/whoami":
            if mode == "empty": return self.out(200, b'{"user":"","data":{}}')
            if mode == "wrong": return self.out(200, json.dumps({"user": "", "data": scramble(json.load(open(f))["data"])}).encode())
            if path == "api/resources": return self.out(500, b'{"error":"x"}')
            if path == "api/x/macmini": return self.out(200, b"<html>oops")
        self.out(200, open(f, "rb").read())
# 到点自己退出（默认 10 分钟），不用别人来关
import os, threading
threading.Timer(float(sys.argv[3]) if len(sys.argv) > 3 else 600, lambda: os._exit(0)).start()
http.server.ThreadingHTTPServer((sys.argv[4] if len(sys.argv) > 4 else "127.0.0.1", PORT), H).serve_forever()
