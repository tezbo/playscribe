#!/usr/bin/env python3
"""bug-pop-start-stall: aggregate an xctrace time-profile export for the Playscribe main thread.
usage: trace_top.py export.xml  -> top leaf frames, and top frames inside the app binary (inclusive), by sample count."""
import sys, collections
import xml.etree.ElementTree as ET
refs = {}
def reg(e):
    i = e.get('id')
    if i: refs[i] = e
    return refs.get(e.get('ref'), e) if e.get('ref') else e
leaf = collections.Counter(); incl = collections.Counter(); n = 0
for ev, e in ET.iterparse(sys.argv[1], events=('end',)):
    if e.tag == 'row':
        pass
    if e.get('id') and e.tag not in ('row',):
        refs[e.get('id')] = e
    if e.tag != 'row':
        continue
    proc = thread = bt = None
    for c in e:
        c = reg(c)
        if c.tag == 'process': proc = c.get('fmt', '')
        elif c.tag == 'thread': thread = c.get('fmt', '')
        elif c.tag == 'tagged-backtrace':
            bt = c
    if not proc or 'Playscribe' not in proc or not thread or 'Main Thread' not in thread: continue
    frames = []
    if bt is not None:
        for b in bt.iter('frame'):
            b = reg(b); frames.append((b.get('name', '?'), [x.get('name', '') for x in b.iter('binary')]))
    if not frames: continue
    n += 1
    leaf[frames[0][0]] += 1
    seen = set()
    for name, bins in frames:
        if any('Playscribe' in x for x in bins) and name not in seen:
            seen.add(name); incl[name] += 1
print('main-thread samples:', n)
print('--- top leaf frames'); [print(c, k) for k, c in leaf.most_common(15)]
print('--- top Playscribe frames (inclusive)'); [print(c, k) for k, c in incl.most_common(40)]
