from datetime import datetime, timedelta, timezone
import os
import unittest
from unittest.mock import patch

import dsh_watch as watch


NOW = datetime(2026, 12, 29, 16, 47, tzinfo=timezone.utc)


def run(minutes, status="completed", conclusion="success"):
    return dict(id=100, created_at=(NOW - timedelta(minutes=minutes)).isoformat(),
                status=status, conclusion=conclusion)


class WatchTest(unittest.TestCase):
    def test_beijing_midnight(self):
        self.assertEqual(watch.decision(NOW, [run(47)]), "healthy")
        self.assertEqual(watch.decision(NOW, [run(48)]), "missing")
        self.assertEqual(watch.decision(NOW, [run(5, conclusion="failure")]), "missing")
        self.assertEqual(watch.decision(NOW, []), "missing")
        self.assertEqual(watch.decision(NOW, [run(5)], True), "manual")

    def test_no_overlap(self):
        for status in ["in_progress", "queued", "waiting"]:
            self.assertEqual(watch.decision(NOW, [run(3, status, None)], True), "busy")

    @patch.object(watch, "api")
    def test_manual_stop(self, api):
        api.return_value = {"state": "disabled_manually"}
        self.assertEqual(watch.check(NOW), "disabled")
        api.assert_called_once_with(watch.WORKFLOW)

    @patch.dict(os.environ, {"GITHUB_EVENT_NAME": "schedule"})
    @patch.object(watch, "api")
    def test_no_release_is_success(self, api):
        api.side_effect = [{"state": "active"}, {"workflow_runs": [run(44)]}]
        self.assertEqual(watch.check(NOW), "healthy")
        self.assertEqual(api.call_count, 2)

    @patch.dict(os.environ, {"GITHUB_EVENT_NAME": "schedule"})
    @patch.object(watch, "api")
    def test_recover_and_dispatch(self, api):
        api.side_effect = [{"state": "disabled_inactivity"}, None, {"state": "active"},
                           {"workflow_runs": []}, None]
        self.assertEqual(watch.check(NOW), "missing")
        api.assert_any_call(watch.WORKFLOW + "/enable", "PUT")
        api.assert_called_with(watch.WORKFLOW + "/dispatches", "POST", ref="main")

    @patch.object(watch, "api")
    def test_report_interval_and_guard(self, api):
        listing = [{"type": "file", "path": watch.REPORT, "sha": "original"}]
        def recent(days):
            return [{"commit": {"committer": {"date": (NOW - timedelta(days=days)).isoformat()}}}]
        api.side_effect = [listing, recent(29)]
        watch.report(NOW)
        self.assertEqual(api.call_count, 2)
        api.side_effect = [listing, recent(30), {"sha": "original", "content": ""}]
        with self.assertRaises(RuntimeError):
            watch.report(NOW)
        api.side_effect = [listing, recent(30), {"sha": "original", "content":
                           watch.base64.b64encode((watch.MARKER + "\n").encode())},
                           {"workflow_runs": [run(3)]}, {"commit": {"html_url": "ok"}}]
        watch.report(NOW)
        self.assertEqual(api.call_args.args, ("contents/" + watch.REPORT, "PUT"))
        self.assertEqual(api.call_args.kwargs["sha"], "original")


if __name__ == "__main__":
    unittest.main(buffer=True)
