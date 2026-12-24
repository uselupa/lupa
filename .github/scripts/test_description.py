"""When a pull request that waits for its author is reminded and closed. Run: python3 .github/scripts/test_description.py"""
import datetime, unittest

import description
from description import WAITING, asked, step

US, AUTHOR, BOT = "ihakhverdiyev-dev", "ayla", "github-actions"


def said(day, who=US, body="please", **more):
    return {"url": f"on-{day}", "body": body, "createdAt": f"2026-12-{day:02}T00:00:00Z", "authorAssociation": "MEMBER" if who == US else "NONE",
            "author": {"login": who, "__typename": "Bot" if who == BOT else "User"}, **more}


def due(day, comments=(), reviews=(), threads=(), labels=(), pushed=1, edited=None, draft=False, reopened=None):
    pr = {"number": 1, "isDraft": draft, "createdAt": "2026-12-01T00:00:00Z", "lastEditedAt": edited, "author": {"login": AUTHOR, "__typename": "User"},
          "labels": {"nodes": [{"name": name} for name in labels]},
          "commits": {"nodes": [{"commit": {"committedDate": f"2026-12-{pushed:02}T00:00:00Z"}}]},
          "timelineItems": {"nodes": [{"createdAt": f"2026-12-{reopened:02}T00:00:00Z"}] if reopened else []},
          "comments": {"nodes": list(comments)}, "reviews": {"nodes": list(reviews)},
          "reviewThreads": {"nodes": [{"comments": {"nodes": list(threads)}}]}}
    due.asked = asked(pr)
    return step(pr, datetime.datetime(2026, 12, day, 1, tzinfo=datetime.timezone.utc))


FIRST, SECOND, CLOSE = 0, 1, 2
REMINDED = [said(5), said(6, BOT, WAITING), said(8, BOT, WAITING)]


class Waiting(unittest.TestCase):
    def test_day_one_day_three_and_day_seven(self):
        self.assertEqual([due(5, REMINDED[:1]), due(6, REMINDED[:1])], [None, FIRST])
        self.assertEqual([due(7, REMINDED[:2]), due(8, REMINDED[:2])], [None, SECOND])
        self.assertEqual([due(11, REMINDED), due(12, REMINDED)], [None, CLOSE])

    def test_nothing_is_closed_that_was_not_reminded(self):
        self.assertEqual(due(30, [said(2)]), FIRST)
        self.assertEqual(due(30, [said(2), said(28, BOT, WAITING)]), SECOND)

    def test_whatever_the_author_does_starts_the_days_anew(self):
        self.assertIsNone(due(30, REMINDED + [said(9, AUTHOR)]))
        self.assertIsNone(due(30, REMINDED, threads=[said(9, AUTHOR)]))
        self.assertIsNone(due(30, REMINDED, pushed=9))
        self.assertIsNone(due(30, REMINDED, edited="2026-12-09T00:00:00Z"))
        self.assertIsNone(due(30, REMINDED, reopened=13))
        self.assertEqual(due(11, REMINDED + [said(9, AUTHOR), said(10)]), FIRST)

    def test_a_pull_request_that_waits_for_us_is_left_alone(self):
        self.assertIsNone(due(30))
        self.assertIsNone(due(30, [said(4, AUTHOR)]))
        self.assertIsNone(due(30, [said(5)], reviews=[said(6, state="APPROVED")]))

    def test_a_draft_and_one_on_hold_are_left_alone(self):
        self.assertIsNone(due(30, REMINDED, draft=True))
        self.assertIsNone(due(30, REMINDED, labels=["on hold"]))

    def test_missing_information_is_waited_for_too(self):
        bot = said(1, BOT, description.MARK)
        self.assertEqual(due(3, [bot], labels=["needs info"]), FIRST)
        self.assertIsNone(due(4, [bot, said(4, AUTHOR)], labels=["needs info"]))
        self.assertEqual(due(5, [bot, said(4, AUTHOR)], labels=["needs info"]), FIRST)

    def test_the_reminder_points_to_the_newest_request(self):
        due(9, [said(1, BOT, description.MARK), said(5), said(7)], labels=["needs info"])
        self.assertEqual(due.asked[1], "on-7")


if __name__ == "__main__":
    unittest.main()
