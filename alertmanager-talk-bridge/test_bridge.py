"""Run: DB_PATH=:memory: python3 -m unittest test_bridge (from this directory)."""
import unittest

import bridge


def alert(status, fp="abc"):
    return {
        "status": status,
        "fingerprint": fp,
        "startsAt": "2026-11-29T14:02:11.123Z",
        "labels": {"alertname": "KubePodCrashLooping", "severity": "warning", "namespace": "media", "job": "x"},
        "annotations": {"description": "Pod is restarting.", "runbook_url": "https://rb/x"},
    }


class BridgeTest(unittest.TestCase):
    def setUp(self):
        bridge.db.execute("DELETE FROM alerts")
        self.calls = []
        self.next_id = 100

        def fake_talk(method, path, body=None):
            self.calls.append((method, path, body))
            self.next_id += 1
            return {"id": self.next_id}

        bridge.talk = fake_talk

    def test_render(self):
        self.assertEqual(
            bridge.render(alert("firing")),
            "**KubePodCrashLooping** · warning\nPod is restarting.\nnamespace: `media`\n"
            "started: 2026-11-29 14:02 UTC\n[Runbook](https://rb/x)",
        )

    def test_lifecycle(self):
        bridge.handle({"alerts": [alert("firing")]})
        bridge.handle({"alerts": [alert("firing")]})  # repeat: ignored
        bridge.handle({"alerts": [alert("resolved")]})
        bridge.handle({"alerts": [alert("resolved")]})  # already resolved: ignored
        bridge.handle({"alerts": [alert("firing")]})  # fires again: new message
        self.assertEqual(
            [(m, p.split("?")[0]) for m, p, _ in self.calls],
            [
                ("POST", "chat/"),
                ("POST", "reaction//101"),
                ("POST", "reaction//101"),
                ("DELETE", "reaction//101"),
                ("POST", "chat/"),
                ("POST", "reaction//105"),
            ],
        )
        self.assertEqual(self.calls[2][2], {"reaction": bridge.RESOLVED})

    def test_failed_resolve_is_retried(self):
        bridge.handle({"alerts": [alert("firing")]})
        working_talk = bridge.talk

        def broken_talk(*args):
            raise OSError("talk down")

        bridge.talk = broken_talk
        with self.assertRaises(OSError):
            bridge.handle({"alerts": [alert("resolved")]})
        bridge.talk = working_talk
        self.calls.clear()
        bridge.handle({"alerts": [alert("resolved")]})  # Alertmanager retry
        self.assertEqual([m for m, _, _ in self.calls], ["POST", "DELETE"])

    def test_unknown_resolved_is_ignored(self):
        bridge.handle({"alerts": [alert("resolved", fp="never-seen")]})
        self.assertEqual(self.calls, [])


if __name__ == "__main__":
    unittest.main()
