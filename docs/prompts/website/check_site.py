"""Check src/site.json: python check_site.py. Prints "OK" or what to correct."""
import json
from pathlib import Path

TEXT = ['style', 'name', 'icon', 'description', 'headline', 'intro', 'action', 'photo', 'address', 'closing']
LISTS = {  # name: (fewest entries, most entries, the fields of each entry)
    'facts': (2, 4, ['value', 'label']), 'services': (3, 6, ['title', 'price', 'icon', 'photo', 'summary', 'text', 'includes']),
    'steps': (3, 4, ['title', 'text']), 'values': (3, 3, ['title', 'icon', 'text']), 'gallery': (4, 6, None),
    'tips': (3, 4, ['title', 'photo', 'summary', 'sections']), 'questions': (4, 6, ['question', 'answer']),
    'hours': (0, 7, ['days', 'time']),
}
problems = []
root = Path(__file__).resolve().parent if '__file__' in globals() else Path.cwd()
try:
    site = json.loads((root / 'src/site.json').read_text(encoding='utf-8'))
except (OSError, ValueError) as error:
    site = None
    problems.append(f'src/site.json is not valid JSON: {error}')
if site is not None:
    for key in TEXT:
        if not isinstance(site.get(key), str) or (not site[key].strip() and key != 'address'):
            problems.append(f'"{key}" must be a text')
    if site.get('style') not in ('workshop', 'poster', 'editorial', 'night'):
        problems.append('"style" must be workshop, poster, editorial or night')
    for key, (fewest, most, fields) in LISTS.items():
        entries = site.get(key)
        if not isinstance(entries, list) or not fewest <= len(entries) <= most:
            problems.append(f'"{key}" must be a list with {fewest} to {most} entries')
            continue
        for number, entry in enumerate(entries, 1):
            missing = [name for name in fields or [] if not isinstance(entry, dict) or name not in entry]
            if missing:
                problems.append(f'"{key}" entry {number} has no {", ".join(missing)}')
    story = site.get('story')
    if not isinstance(story, dict) or not all(story.get(name) for name in ('title', 'photo', 'text')):
        problems.append('"story" must have title, photo and text')
    icons = root / 'node_modules/@phosphor-icons/core/assets/regular'
    names = [site.get('icon')] + [e.get('icon') for k in ('services', 'values') for e in site.get(k) or [] if isinstance(e, dict)]
    if icons.is_dir():
        problems += [f'there is no icon "{name}"' for name in names if name and not (icons / f'{name}.svg').is_file()]
print('OK' if not problems else '\n'.join(['Correct this:', *problems]))
