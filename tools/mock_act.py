"""假的操作接口：whoami 说能操作，action 只记到屏幕，不转给任何机器。python3 -I tools/mock_act.py [端口] [监听地址=127.0.0.1]"""
import http.server, json, sys
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def out(self, o):
        b = json.dumps(o, ensure_ascii=False).encode(); self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self): self.out({"user": "", "data": {"can_act": True}})
    def do_POST(self):
        print("ACTION", self.rfile.read(int(self.headers["Content-Length"])).decode(), flush=True); self.out({"ok": True, "message": "假接口收到"})
http.server.ThreadingHTTPServer((sys.argv[2] if len(sys.argv) > 2 else "127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 18096), H).serve_forever()
