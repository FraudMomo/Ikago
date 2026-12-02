#!/usr/bin/env python3
"""Regenerates article/index.html and table/data.js for the agent eval fixtures (seeded: the output never changes).

The pages are checked in; run this only to change the article text or the table data. The facts the tasks ask for are
written by hand below, and the table's answer is printed so scripts/agent_eval_tasks.json can be kept in step.
"""
import html
import pathlib
import random
import re

HERE = pathlib.Path(__file__).parent
rng = random.Random(20261130)

# ---- Article: about 6000 words on an invented coast, with one fact in the middle of a paragraph in section 5.

SECTIONS = ['Geography', 'Early settlement', 'Trade and the harbour', 'The salt works', 'Charts and navigation', 'Industry and decline',
            'Lighthouses and rescue', 'Culture and festivals', 'Wildlife and conservation', 'Modern life']
SUBJECTS = ['The peninsula', 'The harbour town', 'Local fishermen', 'The regional council', 'Merchants from the north', 'The coastal road',
            'The salt pans', 'A network of ferries', 'The old customs house', 'The marsh', 'Visiting naturalists', 'The parish records',
            'The tidal flats', 'Several shipping families', 'The market square', 'The lifeboat crew', 'The chapel at the point']
VERBS = ['expanded steadily', 'was rebuilt more than once', 'supplied most of the nearby villages', 'drew steady attention from travellers',
         'changed hands several times', 'kept careful accounts of the season', 'relied on the spring tides', 'was described in detail by visitors',
         'grew slowly through the long winters', 'struggled during the lean decades', 'adapted to new rules on fishing and trade',
         'served as a meeting place for the district', 'remained largely unchanged for generations', 'was repaired after each autumn storm']
TAILS = ['according to the surviving ledgers', 'which surprised many observers', 'despite the long distances involved', 'in the years that followed',
         'as local historians later noted', 'although records from that period are incomplete', 'much to the relief of the townspeople',
         'with help from neighbouring parishes', 'at a modest cost to the community', 'long before the railway arrived']
LINK_TOPICS = ['tidal range', 'longshore drift', 'salt production', 'brick kilns', 'Hanseatic trade', 'sail making', 'peat cutting', 'oyster beds',
               'wind pumps', 'harbour dues', 'lifeboat service', 'migratory birds', 'cod fisheries', 'ferry routes', 'coastal erosion']


def sentence():
    parts = [rng.choice(SUBJECTS), rng.choice(VERBS), rng.choice(TAILS)]
    text = ' '.join(parts) + '.'
    if rng.random() < 0.45:
        topic = rng.choice(LINK_TOPICS)
        text += f' See also <a href="topics.html#{topic.replace(" ", "-")}">{topic}</a>.'
    return text


def paragraph(sentences):
    return '<p>' + ' '.join(sentence() for _ in range(sentences)) + '</p>'


FACT = ('<p>Sailing directions before the nineteenth century described the water off the point only as "foul ground". The shoals themselves were '
        'first charted in 1887 by the harbour pilot Ingrid Vasquez-Holm, whose hand-drawn sheets recorded forty-one soundings between the point '
        'and the outer buoy. Her survey replaced guesswork with numbers, and captains began to trust the channel after dark. '
        'The regional council later paid for the sheets to be engraved.</p>')
DECOYS = {
    3: '<p>The shoals appear in a customs ledger as early as 1764, but only as a note that two cutters were lost "on the Marrowgate sands", without any chart.</p>',
    7: '<p>The shoals were re-surveyed in 1931 by the harbour engineer Tomas Reyes after the channel silted, and his depth tables were used until radar arrived.</p>',
}

toc, body = [], []
for number, title in enumerate(SECTIONS, 1):
    anchor = f's{number}'
    toc.append(f'<li><a href="#{anchor}">{number}. {title}</a></li>')
    chunks = [f'<h2 id="{anchor}">{number}. {title}</h2>']
    paragraphs = 6
    placed = False
    for i in range(paragraphs):
        if number == 5 and i == 4:
            chunks.append(FACT)
            placed = True
        elif number in DECOYS and i == 3:
            chunks.append(DECOYS[number])
        else:
            chunks.append(paragraph(rng.randint(5, 7)))
    assert number != 5 or placed
    if number == 5:
        chunks.insert(2, '<blockquote>"The sea keeps its own accounts, and the pilots keep the only copy."<cite> - pilots\' proverb</cite></blockquote>')
    body.append('\n'.join(chunks))

related = ''.join(f'<li><a href="topics.html#{t.replace(" ", "-")}">{t.capitalize()}</a></li>' for t in LINK_TOPICS[:10])
article = f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>The Marrowgate Peninsula - Coastal Encyclopedia</title><link rel="stylesheet" href="../assets/site.css">
<style>.page {{ display: grid; grid-template-columns: 240px minmax(0, 1fr) 260px; gap: 28px; align-items: start; }} .toc, .side {{ background: #fff; border: 1px solid var(--line); border-radius: 8px; padding: 14px 16px; position: sticky; top: 70px; }}
.toc ul, .side ul {{ list-style: none; padding: 0; margin: 6px 0 0; }} .toc li, .side li {{ margin: 6px 0; }} article {{ background: #fff; border: 1px solid var(--line); border-radius: 8px; padding: 8px 32px 24px; }}
article h2 {{ margin-top: 32px; }} blockquote {{ margin: 16px 0; padding: 4px 16px; border-left: 4px solid var(--brand); color: var(--muted); }} .infobox {{ background: #f1efe9; padding: 10px 14px; border-radius: 8px; }}</style></head>
<body><header class="site-header"><div class="bar"><a class="logo" href="#">Coastal Encyclopedia</a>
<form class="site-search" role="search" action="#"><input type="search" placeholder="Search the encyclopedia" aria-label="Search the encyclopedia"><button type="button">Search</button></form>
<nav class="utility"><a href="#">Random article</a><a href="#">Log in</a></nav></div></header>
<main><div class="page">
<nav class="toc" aria-label="Contents"><strong>Contents</strong><ul>{''.join(toc)}</ul></nav>
<article><h1>The Marrowgate Peninsula</h1>
<p class="infobox"><strong>Marrowgate Peninsula</strong> - a low headland on a northern sea coast. Population about 4,200. Main town: Marrowgate Harbour.</p>
{chr(10).join(body)}
<h2 id="refs">References</h2><ol>{''.join(f'<li><a href="topics.html#ref{i}">Source {i}: regional record office, volume {rng.randint(2, 40)}</a></li>' for i in range(1, 13))}</ol></article>
<aside class="side"><strong>Related articles</strong><ul>{related}</ul><p class="infobox">Last edited by volunteers. <a href="#">View history</a> &middot; <a href="#">Talk</a></p></aside>
</div></main></body></html>
'''
(HERE / 'article' / 'index.html').write_text(article)
words = len(re.sub(r'<[^>]+>', ' ', html.unescape(article)).split())

# ---- Table: 150 rows, 6 regions. The answer is the highest revenue in one region, on a later page of the default order.

table_rng = random.Random(41)
REGIONS = ['Nordics', 'Benelux', 'Iberia', 'DACH', 'Baltics', 'Alps']
CATEGORIES = ['Hardware', 'Software', 'Services', 'Licences']
NAMES = ['Aster', 'Brightwater', 'Cobalt', 'Driftwood', 'Elmstead', 'Fenwick', 'Granite', 'Harlow', 'Ironbark', 'Juniper', 'Kestrel', 'Lanternfly',
         'Morrow', 'Nightjar', 'Oakhurst', 'Pinecrest', 'Quill', 'Ravenhill', 'Saltmarsh', 'Thistle']
rows = []
used = set()
for i in range(150):
    revenue = table_rng.randint(8_000, 480_000)
    while revenue in used:
        revenue += 1
    used.add(revenue)
    rows.append({'id': f'TX-{4100 + i * 7}', 'name': f'{table_rng.choice(NAMES)} {table_rng.choice(["Ltd", "GmbH", "BV", "AB", "SA"])}',
                 'region': REGIONS[table_rng.randrange(len(REGIONS))], 'category': table_rng.choice(CATEGORIES), 'revenue': revenue,
                 'date': f'2026-{table_rng.randint(1, 11):02d}-{table_rng.randint(1, 28):02d}'})
best = max((r for r in rows if r['region'] == 'Iberia'), key=lambda r: r['revenue'])
assert rows.index(best) >= 25
lines = ',\n'.join('  ' + repr(r).replace("'", '"') for r in rows)
(HERE / 'table' / 'data.js').write_text(f'// Generated by ../generate.py\nconst ROWS = [\n{lines}\n];\n')
print(f'article words: {words}')
print(f'table answer (highest revenue in Iberia): {best["id"]} at row {rows.index(best) + 1}, revenue {best["revenue"]}')
