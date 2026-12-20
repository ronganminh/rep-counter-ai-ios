"""Checks tool/fetch_beta_clips.py against a local fake Supabase (no network,
no key). Run by test/tool/fetch_beta_clips_test.dart."""
import importlib.util, json, sys, threading, http.server, pathlib, tempfile, os
spec = importlib.util.spec_from_file_location("fbc", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
U="11111111-1111-4111-8111-111111111111"; C="22222222-2222-4222-8222-222222222222"
rows=[{"id":C,"user_id":U,"storage_path":f"{U}/{C}.mp4","exercise_id":"squat","app_reps":12,"user_reps":10,"camera_angle":"front","platform":"ios","app_version":"2.0.0+23","duration_ms":20000,"fps_before":30,"fps_during":29,"created_at":"2026-12-20T09:00:00Z"}]
seen=[]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        seen.append((self.path,self.headers.get("Authorization")))
        if self.path.startswith("/rest/v1/beta_clips"):
            b=json.dumps(rows).encode()
        else: b=b"video-bytes"
        self.send_response(200); self.end_headers(); self.wfile.write(b)
    def log_message(self,*a): pass
s=http.server.HTTPServer(("127.0.0.1",0),H); threading.Thread(target=s.serve_forever,daemon=True).start()
base=f"http://127.0.0.1:{s.server_port}"
out=pathlib.Path(tempfile.mkdtemp())
for r in rows:
    size,sha=m.download(base,"k",r["storage_path"],out/"x.mp4")
e=m.manifest_entry(rows[0],out/"x.mp4",size,sha)
assert size==11 and e["app_minus_user"]==2 and e["smoke_entry"]["human_ground_truth"]==10 and e["smoke_entry"]["human_reviewed"] is False
assert m.list_clips(base,"k",since="2026-12-20",exercise="squat")==rows
assert "created_at=gte.2026-12-20" in seen[-1][0] and seen[-1][1]=="Bearer k"
try: m.download(base,"k","../etc/passwd",out/"y"); raise SystemExit("unsafe path accepted")
except ValueError: pass
os.environ.pop("SUPABASE_URL",None)
assert m.main(["--out",str(out)])==2
os.environ["SUPABASE_URL"]="https://abc.supabase.co"; os.environ["SUPABASE_SERVICE_ROLE_KEY"]="k"
repo=pathlib.Path(sys.argv[1]).resolve().parents[3]
assert m.main(["--out",str(repo/"clips")])==2
print("fetch_beta_clips ok")
