// bug-211: deal stories sink below real news.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { isDealStory, rankNews } from '../src/newsRank.ts'

test('a deal or shopping headline is a deal; an update, trailer or date headline with a shopping word is not', () => {
  for (const t of ['Ghost of Yōtei Drops to $49 in Amazon Black Friday Sale', 'Where to Pre-Order God of War Ragnarok', 'Save 20% on Hades 2 This Weekend', 'PS5 Game Deals This Week'])
    assert.equal(isDealStory(t), true, t)
  for (const t of ['God of War Laufey Release Date Revealed, Pre-Orders Open', 'Ghost of Yōtei Update 1.10 Adds New Game Plus', 'Hades 2 Gets a New Trailer', 'Square Enix sales boost'])
    assert.equal(isDealStory(t), false, t)
})

test('rankNews keeps deals only as filler: dropped once three real stories exist, shown last otherwise', () => {
  const s = (title: string) => ({ title })
  const items = [s('Deal: 50% off Hades 2'), s('Hades 2 Update 1.2'), s('Hades 2 Gets a Trailer'), s('Hades 2 on sale now'), s('Hades 2 Release Date Set')]
  assert.deepEqual(rankNews(items).map((i) => i.title), ['Hades 2 Update 1.2', 'Hades 2 Gets a Trailer', 'Hades 2 Release Date Set'])
  assert.deepEqual(rankNews(items.slice(0, 2)).map((i) => i.title), ['Hades 2 Update 1.2', 'Deal: 50% off Hades 2'])
})
