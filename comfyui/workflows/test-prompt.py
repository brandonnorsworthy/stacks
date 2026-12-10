"""Queue one API-format workflow on ComfyUI and wait for the image.

Usage: python3 -I test-prompt.py <workflow.api.json> [base_url]
Default base_url is http://127.0.0.1:10090 (the stack's host-local port).
Prints the elapsed time and the saved file name(s); exits non-zero on error.
"""
import json
import sys
import time
import urllib.request
import uuid

path = sys.argv[1]
base = sys.argv[2] if len(sys.argv) > 2 else "http://127.0.0.1:10090"
prompt = json.load(open(path))


def call(url, data=None):
    req = urllib.request.Request(base + url, data=json.dumps(data).encode() if data is not None else None,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


start = time.time()
try:
    pid = call("/prompt", {"prompt": prompt, "client_id": str(uuid.uuid4())})["prompt_id"]
except urllib.error.HTTPError as e:
    print("rejected:", e.read().decode()[:2000])
    sys.exit(2)
while True:
    time.sleep(2)
    hist = call(f"/history/{pid}")
    if pid in hist:
        h = hist[pid]
        status = h.get("status", {})
        if status.get("status_str") == "error":
            print("error:", json.dumps(status.get("messages"))[:3000])
            sys.exit(1)
        files = [f"{img.get('subfolder')}/{img['filename']}" for out in h["outputs"].values() for img in out.get("images", [])]
        print(f"ok in {time.time() - start:.1f}s: {', '.join(files)}")
        break
    if time.time() - start > 3600:
        print("timeout")
        sys.exit(3)
