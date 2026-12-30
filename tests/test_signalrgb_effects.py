"""Check that each SignalRGB effect is a complete, offline, standalone file."""
from html.parser import HTMLParser
from pathlib import Path
import re
import unittest

EFFECTS = Path(__file__).resolve().parents[1] / 'windows/signalrgb/effects'
TITLES = {
    'aurora-drift.html': 'Aurora Drift',
    'comet-trail.html': 'Comet Trail',
    'dual-wave.html': 'Dual Wave',
    'ocean-ripple.html': 'Ocean Ripple',
    'zone-colours.html': 'Zone Colours',
}
HEX_COLOUR = re.compile(r'#[0-9a-f]{6}')
FORBIDDEN = re.compile(
    r'https?:|wss?:|//\w+\.\w|\bfetch\b|XMLHttpRequest|WebSocket|EventSource|sendBeacon|'
    r'\bimport\b|importScripts|\beval\b|\bnew\s+Function\b|\burl\s*\(|\bconsole\b', re.IGNORECASE)


class EffectParser(HTMLParser):
    def __init__(self, text):
        super().__init__()
        self.tags = []
        self.text = {'title': '', 'script': ''}
        self.current = None
        self.feed(text)
        self.close()

    def handle_starttag(self, tag, attrs):
        self.tags.append((tag, dict(attrs)))
        self.current = tag

    def handle_endtag(self, tag):
        self.current = None

    def handle_data(self, data):
        if self.current in self.text:
            self.text[self.current] += data

    def find(self, tag):
        return [attrs for name, attrs in self.tags if name == tag]


class SignalRgbEffectTests(unittest.TestCase):
    def each_effect(self):
        for name in TITLES:
            text = (EFFECTS / name).read_text(encoding='utf-8')
            with self.subTest(effect=name):
                yield name, text, EffectParser(text)

    def test_exactly_the_five_effects_are_shipped(self):
        self.assertEqual({path.name for path in EFFECTS.iterdir()}, set(TITLES))

    def test_required_tags(self):
        for name, _, page in self.each_effect():
            self.assertEqual(page.text['title'], TITLES[name])
            for key in ('description', 'publisher'):
                values = [meta[key] for meta in page.find('meta') if key in meta]
                self.assertEqual(len(values), 1, key)
                self.assertTrue(values[0].strip(), key)
            canvas, = page.find('canvas')
            self.assertEqual((canvas['id'], canvas['width'], canvas['height']), ('exCanvas', '320', '200'))
            self.assertEqual(len(page.find('script')), 1)

    def test_controls_have_valid_defaults_and_are_used(self):
        for _, _, page in self.each_effect():
            controls = [meta for meta in page.find('meta') if 'property' in meta]
            names = [control['property'] for control in controls]
            self.assertEqual(len(names), len(set(names)), 'duplicate control')
            self.assertIn('speed', names)
            self.assertGreaterEqual(sum(control['type'] == 'color' for control in controls), 2)
            for control in controls:
                name, default = control['property'], control['default']
                self.assertRegex(name, r'^[A-Za-z]\w*$')
                self.assertTrue(control['label'].strip(), name)
                if control['type'] == 'number':
                    self.assertLess(int(control['min']), int(control['max']), name)
                    self.assertIn(int(default), range(int(control['min']), int(control['max']) + 1), name)
                elif control['type'] == 'color':
                    self.assertRegex(default, rf'^{HEX_COLOUR.pattern}$', name)
                    self.assertEqual((control['min'], control['max']), ('0', '360'), name)
                elif control['type'] == 'list':
                    self.assertIn(default, control['values'].split(','), name)
                else:
                    self.fail(f'{name}: unexpected control type {control["type"]}')
                self.assertRegex(page.text['script'], rf'\b{name}\b', f'{name} is never used')
                self.assertNotRegex(page.text['script'], rf'\b(?:const|let|var|function)\s+{name}\b',
                                    f'{name} would hide the value from SignalRGB')

    def test_direction_choices_all_exist_in_the_script(self):
        page = EffectParser((EFFECTS / 'dual-wave.html').read_text(encoding='utf-8'))
        choices, = [meta['values'] for meta in page.find('meta') if meta.get('property') == 'direction']
        for choice in choices.split(','):
            self.assertRegex(page.text['script'], rf'\b{choice}: \{{')

    def test_no_network_external_files_or_dynamic_code(self):
        for _, text, page in self.each_effect():
            self.assertIsNone(FORBIDDEN.search(text))
            self.assertLessEqual({tag for tag, _ in page.tags}, {'head', 'title', 'meta', 'body', 'canvas', 'script'})
            for tag, attrs in page.tags:
                self.assertFalse({'src', 'href'} & set(attrs), tag)


if __name__ == '__main__':
    unittest.main()
