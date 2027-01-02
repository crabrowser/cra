import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        print("GET", s.path, s.headers.get("User-Agent", "")[-60:], flush=True)
        b = b"<title>Sign in</title><h1>Sign in</h1>"
        if s.path.startswith("/go"): b += b"<script>setTimeout(()=>location.href='/done',3000)</script>"
        if s.path == "/done":
            s.send_response(302); s.send_header("Location", "cra-e2e://done?code=42"); s.end_headers(); return
        s.send_response(200); s.send_header("Content-Type", "text/html"); s.end_headers(); s.wfile.write(b)
    def log_message(s, *a): pass
http.server.ThreadingHTTPServer(("127.0.0.1", 8765), H).serve_forever()
