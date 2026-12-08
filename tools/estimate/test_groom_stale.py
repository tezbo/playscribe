import datetime
import unittest
from groom import stale_rows

NOW = datetime.datetime(2026, 12, 8, 12, 0, tzinfo=datetime.timezone.utc)
CARDS = [{'_id': 'a-1', 'col': 'doing'}, {'_id': 'b-2', 'col': 'done'}, {'_id': 'c-3', 'col': 'todo'}, {'_id': 'd-4', 'col': 'review'}]


class Stale(unittest.TestCase):
    def test_open_card_named_by_a_merged_pr_is_stale(self):
        prs = [{'number': 1, 'merged_at': 'x', 'title': 't', 'body': 'Card: a-1\nEstimate: 1 h'}]
        self.assertEqual(stale_rows(CARDS, prs, NOW)[0], [('a-1', 'doing', [1])])

    def test_done_card_and_unnamed_card_are_not(self):
        prs = [{'number': 1, 'merged_at': 'x', 'title': 't', 'body': 'Card: b-2'}]
        self.assertEqual(stale_rows(CARDS, prs, NOW)[0], [])

    def test_card_id_in_title_or_text_does_not_count(self):
        prs = [{'number': 2, 'merged_at': 'x', 'title': 'fix c-3 now', 'body': 'see also c-3 and Card: a-1b'}]
        self.assertEqual(stale_rows(CARDS, prs, NOW)[0], [])

    def test_open_pr_idle_over_48h(self):
        prs = [{'number': 5, 'state': 'open', 'updated_at': '2026-12-06T09:00:00Z'}, {'number': 6, 'state': 'open', 'updated_at': '2026-12-08T09:00:00Z'}]
        self.assertEqual(stale_rows(CARDS, prs, NOW)[1], [(5, 51)])

    def test_open_card_with_open_pr_is_not_stale(self):
        prs = [{'number': 7, 'state': 'open', 'merged_at': None, 'updated_at': '2026-12-08T09:00:00Z', 'title': '', 'body': 'Card: d-4'}]
        self.assertEqual(stale_rows(CARDS, prs, NOW)[0], [])


if __name__ == '__main__':
    unittest.main()
