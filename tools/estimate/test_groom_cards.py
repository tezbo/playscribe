import datetime
import unittest
from groom import close_rows, created_at, find_card, unsized_rows

NOW = datetime.datetime(2026, 12, 30, 23, 0, tzinfo=datetime.timezone.utc)   # 31 Dec 10:00 AM AEDT


def ids(cards):
    return [c['_id'] for c in cards]


class Find(unittest.TestCase):
    cards = [{'_id': 'bug-27-a'}, {'_id': 'bug-278-list'}, {'_id': 'bug-278-two'}, {'_id': 'bug-279-old'}, {'_id': 'bug-279'}]

    def test_the_start_of_an_id_finds_its_card(self):
        self.assertEqual(ids(find_card(self.cards, 'bug-27')), ['bug-27-a'])

    def test_two_that_fit_are_both_given(self):
        self.assertEqual(ids(find_card(self.cards, 'bug-278')), ['bug-278-list', 'bug-278-two'])

    def test_the_exact_id_wins(self):
        self.assertEqual(ids(find_card(self.cards, 'bug-279')), ['bug-279'])

    def test_nothing_fits(self):
        self.assertEqual(find_card(self.cards, 'bug-9'), [])


class Close(unittest.TestCase):
    cards = [{'_id': 'a-1', 'col': 'done'}, {'_id': 'a-2', 'col': 'done', 'actual_work': 'n/e: not timed'}, {'_id': 'a-3-x', 'col': 'doing'}]

    def pr(self, n, card, merged='x'):
        return {'number': n, 'merged_at': merged, 'body': f'Card: {card}'}

    def test_done_without_an_actual_is_listed(self):
        self.assertEqual(close_rows(self.cards, [self.pr(1, 'a-1'), self.pr(2, 'a-2')]), ([('a-1', [1])], []))

    def test_a_pr_that_names_no_card_says_what_it_could_mean(self):
        self.assertEqual(close_rows(self.cards, [self.pr(3, 'a-3')]), ([], [(3, 'a-3', ['a-3-x'])]))

    def test_an_open_pr_does_not_count(self):
        self.assertEqual(close_rows(self.cards, [self.pr(1, 'a-1', None)]), ([], []))


class Unsized(unittest.TestCase):
    def card(self, **k):
        return {'_id': 'a-1', 'col': 'doing', 'owner': 'Theo (app)', 'created': '2026-12-31 7:00 AM AEDT', **k}

    def test_over_two_hours_with_no_size(self):
        self.assertEqual(unsized_rows([self.card()], NOW), [('a-1', 'Theo', 3)])

    def test_sized_new_or_not_started_is_fine(self):
        fine = [self.card(est_work='1.5 h'), self.card(created='2026-12-31 9:00 AM AEDT'), self.card(col='backlog')]
        self.assertEqual(unsized_rows(fine, NOW), [])

    def test_a_created_time_nobody_can_read_is_listed_not_dropped(self):
        self.assertEqual(unsized_rows([self.card(created='last week')], NOW), [('a-1', 'Theo', None)])

    def test_noon_and_midnight(self):
        self.assertEqual(created_at({'created': '2026-12-31 12:20 AM AEDT'}).hour, 0)
        self.assertEqual(created_at({'created': '2026-12-31 12:20 PM AEDT'}).hour, 12)


if __name__ == '__main__':
    unittest.main()
