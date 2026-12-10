"""Alertmanager webhook -> Nextcloud Talk: one message per alert, 🔴/✅ reaction tracks its state."""
import base64
import json
import os
import sqlite3
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer

NC_URL = os.environ.get("NC_URL", "").rstrip("/")
TALK_TOKEN = os.environ.get("TALK_TOKEN", "")
AUTH = "Basic " + base64.b64encode(
    f"{os.environ.get('NC_USER', '')}:{os.environ.get('NC_PASSWORD', '')}".encode()
).decode()
LABELS = ["namespace", "pod", "container", "node", "instance", "service", "persistentvolumeclaim"]
FIRING, RESOLVED = "🔴", "✅"

db = sqlite3.connect(os.environ.get("DB_PATH", "/data/alerts.db"))
db.execute("CREATE TABLE IF NOT EXISTS alerts (fingerprint TEXT PRIMARY KEY, message_id INTEGER, status TEXT)")
db.execute("CREATE TABLE IF NOT EXISTS heartbeat (day TEXT PRIMARY KEY)")


def talk(method, path, body=None):
    req = urllib.request.Request(
        f"{NC_URL}/ocs/v2.php/apps/spreed/api/v1/{path}",
        method=method,
        data=json.dumps(body).encode() if body else None,
        headers={
            "Authorization": AUTH,
            "OCS-APIRequest": "true",
            "Accept": "application/json",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=10) as r:
        return json.load(r)["ocs"]["data"]


def react(message_id, emoji, remove=False):
    path = f"reaction/{TALK_TOKEN}/{message_id}"
    if remove:
        talk("DELETE", f"{path}?{urllib.parse.urlencode({'reaction': emoji})}")
    else:
        talk("POST", path, {"reaction": emoji})


def render(alert):
    labels, ann = alert["labels"], alert.get("annotations", {})
    lines = [f"**{labels.get('alertname', '?')}** · {labels.get('severity', 'none')}"]
    if text := ann.get("description") or ann.get("summary"):
        lines.append(text)
    if details := " · ".join(f"{k}: `{labels[k]}`" for k in LABELS if k in labels):
        lines.append(details)
    lines.append(f"started: {alert['startsAt'][:16].replace('T', ' ')} UTC")
    if runbook := ann.get("runbook_url"):
        lines.append(f"[Runbook]({runbook})")
    return "\n".join(lines)


def handle(payload):
    for alert in payload["alerts"]:
        if alert["labels"].get("alertname") == "Watchdog":
            # Watchdog repeats hourly; post at most one silent heartbeat per (UTC) day.
            day = datetime.now(timezone.utc).date().isoformat()
            if not db.execute("SELECT 1 FROM heartbeat WHERE day = ?", (day,)).fetchone():
                talk("POST", f"chat/{TALK_TOKEN}", {"message": "💓 Alertmanager OK", "silent": True})
                db.execute("INSERT INTO heartbeat VALUES (?)", (day,))
                db.commit()
            continue
        fp = alert["fingerprint"]
        row = db.execute("SELECT message_id, status FROM alerts WHERE fingerprint = ?", (fp,)).fetchone()
        if alert["status"] == "firing":
            if row and row[1] == "firing":
                continue  # repeat notification for an alert we already posted
            message_id = talk("POST", f"chat/{TALK_TOKEN}", {"message": render(alert)})["id"]
            # Store before reacting, so a failed reaction + Alertmanager retry doesn't post a duplicate.
            db.execute("REPLACE INTO alerts VALUES (?, ?, 'firing')", (fp, message_id))
            db.commit()
            react(message_id, FIRING)
        elif row and row[1] == "firing":
            # Mark resolved last: if a reaction call fails, Alertmanager's retry redoes the swap.
            react(row[0], RESOLVED)
            react(row[0], FIRING, remove=True)
            db.execute("UPDATE alerts SET status = 'resolved' WHERE fingerprint = ?", (fp,))
            db.commit()


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        try:
            handle(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
            self.send_response(200)
        except Exception as e:  # 500 makes Alertmanager retry
            self.log_error("failed: %r", e)
            self.send_response(500)
        self.end_headers()


if __name__ == "__main__":
    HTTPServer(("", 8080), Handler).serve_forever()
