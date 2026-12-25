#!/usr/bin/env python3
"""
KodaLith Remote Build Server (v3.1)
Real execution & APK/binary build daemon with:
- Multi-threaded HTTP server (Ping won't block during builds)
- Automatic LAN IP detection printed on startup
- Windows-friendly python3/python detection
- Isolated temp workspace + path traversal protection (/api/run)
- Real artifact download (/api/artifact/<job_id>/<path>)
- Optional API token auth (--token)
"""
import argparse
import json
import mimetypes
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

JOBS_ROOT = Path(tempfile.gettempdir()) / "kodalith_jobs"
JOBS_ROOT.mkdir(parents=True, exist_ok=True)
AUTH_TOKEN = None


def get_lan_ip() -> str:
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.connect(("8.8.8.8", 80))
        ip = sock.getsockname()[0]
        sock.close()
        return ip
    except Exception:
        return "127.0.0.1"


def probe_toolchains() -> dict:
    tools = {
        "flutter": ["flutter", "--version"],
        "dart": ["dart", "--version"],
        "java": ["java", "-version"],
        "javac": ["javac", "-version"],
        "gradle": ["gradle", "--version"],
        "g++": ["g++", "--version"],
        "gcc": ["gcc", "--version"],
        "clang++": ["clang++", "--version"],
        "python": [sys.executable, "--version"],
        "node": ["node", "--version"],
        "git": ["git", "--version"],
        "rustc": ["rustc", "--version"],
        "go": ["go", "version"],
    }
    found = {}
    for name, cmd in tools.items():
        if name != "python" and shutil.which(cmd[0]) is None:
            found[name] = {"installed": False, "version": None}
            continue
        try:
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=5)
            text = (proc.stdout or proc.stderr or "").strip().splitlines()
            found[name] = {
                "installed": proc.returncode == 0,
                "version": text[0] if text else "available",
            }
        except Exception:
            found[name] = {"installed": False, "version": None}
    return found


def safe_write_files(root: Path, files: list) -> None:
    root_resolved = root.resolve()
    for item in files:
        rel = str(item.get("path", "")).replace("\\", "/").lstrip("/")
        if not rel or ".." in Path(rel).parts or "\x00" in rel:
            raise ValueError(f"Unsafe path rejected: {rel}")
        target = (root_resolved / rel).resolve()
        if not str(target).startswith(str(root_resolved)):
            raise ValueError(f"Path escapes workspace: {rel}")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(str(item.get("content", "")), encoding="utf-8")


def normalize_command(command: str) -> str:
    stripped = command.strip()
    # On Windows, "python3" often fails with Microsoft Store stub; map to current Python binary.
    if os.name == "nt":
        if stripped == "python3" or stripped.startswith("python3 "):
            rest = stripped[len("python3"):]
            return f'"{sys.executable}"{rest}'
        if stripped == "python" or stripped.startswith("python "):
            rest = stripped[len("python"):]
            return f'"{sys.executable}"{rest}'
    return stripped


class KodaLithServerHandler(BaseHTTPRequestHandler):
    def _authorized(self) -> bool:
        if not AUTH_TOKEN:
            return True
        return self.headers.get("Authorization") == f"Bearer {AUTH_TOKEN}"

    def _send_json(self, status: int, data: dict):
        body = json.dumps(data).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self._send_json(200, {"ok": True})

    def do_GET(self):
        if self.path == "/api/health":
            self._send_json(200, {
                "status": "online",
                "service": "kodalith-build-server",
                "version": "3.1.0",
                "os": os.name,
                "toolchains": probe_toolchains(),
            })
            return

        if self.path.startswith("/api/artifact/"):
            if not self._authorized():
                self._send_json(401, {"error": "Unauthorized"})
                return
            parts = self.path.split("/", 4)
            if len(parts) < 5:
                self._send_json(400, {"error": "Invalid artifact path"})
                return
            job_id, rel = parts[3], parts[4]
            job_dir = (JOBS_ROOT / job_id).resolve()
            if not str(job_dir).startswith(str(JOBS_ROOT.resolve())) or not job_dir.exists():
                self._send_json(404, {"error": "Job not found"})
                return
            target = (job_dir / rel).resolve()
            if not str(target).startswith(str(job_dir)) or not target.is_file():
                self._send_json(404, {"error": "Artifact not found"})
                return
            data = target.read_bytes()
            ctype, _ = mimetypes.guess_type(str(target))
            self.send_response(200)
            self.send_header("Content-Type", ctype or "application/octet-stream")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return

        self._send_json(404, {"error": "Not found"})

    def do_POST(self):
        if self.path != "/api/run":
            self._send_json(404, {"error": "Not found"})
            return
        if not self._authorized():
            self._send_json(401, {"error": "Unauthorized"})
            return

        length = int(self.headers.get("Content-Length", 0))
        try:
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
        except Exception as exc:
            self._send_json(400, {"error": f"Invalid JSON: {exc}"})
            return

        command = str(payload.get("command", "")).strip()
        files = payload.get("files", [])
        if not command:
            self._send_json(400, {"error": "Missing command"})
            return

        job_id = uuid.uuid4().hex[:12]
        job_dir = JOBS_ROOT / job_id
        job_dir.mkdir(parents=True, exist_ok=True)
        try:
            safe_write_files(job_dir, files)
            exec_cmd = normalize_command(command)
            proc = subprocess.run(
                exec_cmd,
                shell=True,
                cwd=str(job_dir),
                capture_output=True,
                text=True,
                timeout=600,
            )
            self._send_json(200, {
                "job_id": job_id,
                "exit_code": proc.returncode,
                "stdout": proc.stdout,
                "stderr": proc.stderr,
            })
        except ValueError as ve:
            self._send_json(400, {"error": str(ve)})
        except subprocess.TimeoutExpired:
            self._send_json(200, {"job_id": job_id, "exit_code": -1, "stdout": "", "stderr": "Timeout (>600s)"})
        except Exception as exc:
            self._send_json(500, {"error": str(exc)})


def main():
    global AUTH_TOKEN
    parser = argparse.ArgumentParser(description="KodaLith Remote Build Server")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--token", default=None, help="Optional Bearer token for API auth")
    args = parser.parse_args()
    AUTH_TOKEN = args.token
    lan_ip = get_lan_ip()
    server = ThreadingHTTPServer((args.host, args.port), KodaLithServerHandler)
    print(f"[KodaLith Server v3.1] Listening on {args.host}:{args.port}")
    print(f"[KodaLith Server v3.1] Masukkan URL ini di HP -> http://{lan_ip}:{args.port}")
    print("[KodaLith Server v3.1] Pastikan HP & laptop ada di Wi-Fi yang sama.")
    server.serve_forever()


if __name__ == "__main__":
    main()
