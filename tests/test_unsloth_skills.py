"""Fixture tests for porting the pinned skills to Unsloth's flat skill folder."""
import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'local_ai'))
import hermes_config as hc
import unsloth_skills as us

SCIENCE = 'scientific-agent-skills'
WRITER = 'claude-scientific-writer'


class UnslothSkillTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.skills = self.root / 'home/.agents/skills'
        self.state = self.root / 'state/skills.json'

    def package(self, repository, directory, name, body='text'):
        source = self.root / 'repos' / repository / directory
        (source / 'scripts').mkdir(parents=True, exist_ok=True)
        (source / 'SKILL.md').write_bytes(
            f'---\nname: {name}\ndescription: Example\n---\n{body}\nname: {name}\n'.encode())
        (source / 'scripts/run.py').write_bytes(b'print(1)\r\n')
        return {'repository': repository, 'directory': directory, 'source': source,
                'files': hc.digest_tree(source)}

    def install(self, packages):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            counts = us.install(us.plan(packages), self.skills, self.state)
        return counts, output.getvalue()

    def folders(self):
        return sorted(path.name for path in self.skills.iterdir())

    def test_identical_copies_are_installed_once(self):
        counts, _ = self.install([self.package(WRITER, '.claude/skills/review', 'review'),
                                  self.package(WRITER, 'skills/review', 'review')])
        self.assertEqual(counts, {'installed': 1, 'unchanged': 0, 'renamed': 0, 'preserved': 0})
        self.assertEqual(self.folders(), ['review'])

    def test_different_versions_are_both_kept_under_matching_names(self):
        packages = [self.package(WRITER, 'skill-overrides/pdf', 'pdf', 'override'),
                    self.package(WRITER, 'skills/pdf', 'pdf', 'original'),
                    self.package(WRITER, 'skills/review', 'review', 'writer'),
                    self.package(SCIENCE, 'skills/review', 'review', 'science')]
        counts, _ = self.install(packages)
        self.assertEqual((counts['installed'], counts['renamed']), (4, 2))
        self.assertEqual(self.folders(), ['pdf', 'pdf-override', 'review', 'review-writer'])
        for folder, body, original in (('pdf', 'original', 'pdf'), ('pdf-override', 'override', 'pdf'),
                                       ('review', 'science', 'review'), ('review-writer', 'writer', 'review')):
            # Only the header's name changes; the same text in the body stays.
            self.assertEqual((self.skills / folder / 'SKILL.md').read_bytes().decode(),
                             f'---\nname: {folder}\ndescription: Example\n---\n{body}\nname: {original}\n')
            self.assertEqual((self.skills / folder / 'scripts/run.py').read_bytes(), b'print(1)\r\n')

    def test_changed_and_foreign_folders_are_preserved_with_a_warning(self):
        packages = [self.package(SCIENCE, 'skills/edited', 'edited'),
                    self.package(SCIENCE, 'skills/foreign', 'foreign'),
                    self.package(SCIENCE, 'skills/plain', 'plain')]
        foreign = self.skills / 'foreign/SKILL.md'
        foreign.parent.mkdir(parents=True)
        foreign.write_text('mine')
        self.install(packages)
        edited = self.skills / 'edited/SKILL.md'
        edited.write_text('my edit')
        packages = [self.package(SCIENCE, f'skills/{name}', name, 'new version')
                    for name in ('edited', 'foreign', 'plain')]
        counts, output = self.install(packages)
        self.assertEqual((counts['installed'], counts['preserved']), (1, 2))
        self.assertEqual((edited.read_text(), foreign.read_text()), ('my edit', 'mine'))
        self.assertIn('new version', (self.skills / 'plain/SKILL.md').read_text())
        for path in (edited.parent, foreign.parent):
            self.assertIn(f'WARNING: kept {path} ', output)
        self.assertNotIn('foreign', json.loads(self.state.read_text()))

    def test_identical_foreign_folder_is_not_taken_over(self):
        package = self.package(SCIENCE, 'skills/shared', 'shared')
        (self.skills / 'shared/scripts').mkdir(parents=True)
        for name in package['files']:
            (self.skills / 'shared' / name).write_bytes((package['source'] / name).read_bytes())
        self.assertEqual(self.install([package])[0]['unchanged'], 1)
        counts, _ = self.install([self.package(SCIENCE, 'skills/shared', 'shared', 'new version')])
        self.assertEqual(counts['preserved'], 1)
        self.assertNotIn('new version', (self.skills / 'shared/SKILL.md').read_text())

    def test_linked_folder_is_preserved(self):
        package = self.package(SCIENCE, 'skills/linked', 'linked')
        elsewhere = self.root / 'elsewhere'
        elsewhere.mkdir()
        self.skills.mkdir(parents=True)
        try:
            (self.skills / 'linked').symlink_to(elsewhere, target_is_directory=True)
        except OSError:
            self.skipTest('symlink unavailable')
        self.assertEqual(self.install([package])[0]['preserved'], 1)
        self.assertEqual(list(elsewhere.iterdir()), [])

    def test_rerun_changes_nothing(self):
        packages = [self.package(SCIENCE, 'skills/review', 'review', 'science'),
                    self.package(WRITER, 'skills/review', 'review', 'writer')]
        self.install(packages)
        # Python leaves caches behind when a skill's script has been used.
        cache = self.skills / 'review/scripts/__pycache__'
        cache.mkdir()
        (cache / 'run.pyc').write_bytes(b'cache')

        def snapshot():
            return {path: path.stat().st_mtime_ns for path in self.root.rglob('*')}
        before = snapshot()
        counts, output = self.install(packages)
        self.assertEqual(counts, {'installed': 0, 'unchanged': 2, 'renamed': 1, 'preserved': 0})
        self.assertEqual(output, '')
        self.assertEqual(snapshot(), before)

    def test_interrupted_run_is_completed_by_the_next_one(self):
        packages = [self.package(SCIENCE, f'skills/{name}', name) for name in ('one', 'two', 'three')]
        self.install(packages[:1])
        packages[0] = self.package(SCIENCE, 'skills/one', 'one', 'new version')
        # Stop before anything, after folder two, then with folder one moved away.
        for allowed in (0, 1, 2):
            with self.subTest(completed_renames=allowed):
                renames, replace = [], us.os.replace

                def interrupted(source, destination):
                    if Path(destination).parent.is_relative_to(self.skills):
                        if len(renames) == allowed:
                            raise KeyboardInterrupt
                        renames.append(destination)
                    replace(source, destination)
                with mock.patch.object(us.os, 'replace', interrupted), self.assertRaises(KeyboardInterrupt):
                    self.install(packages)
        counts, _ = self.install(packages)
        self.assertEqual(counts['preserved'], 0)
        self.assertEqual(self.folders(), ['one', 'three', 'two'])
        self.assertIn('new version', (self.skills / 'one/SKILL.md').read_text())
        # A later version still replaces every folder, so none was mistaken for the user's.
        counts, _ = self.install([self.package(SCIENCE, f'skills/{name}', name, 'third version')
                                  for name in ('one', 'two', 'three')])
        self.assertEqual((counts['installed'], counts['preserved']), (3, 0))

    def test_invalid_and_colliding_names_are_rejected(self):
        for name in ('Upper', 'two--hyphens', '-leading', 'under_score', '"quoted"', '', 'a' * 65):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, 'Invalid skill name'):
                us.plan([self.package(SCIENCE, 'skills/invalid', name)])
        long_name = 'a' * 60
        with self.assertRaisesRegex(ValueError, 'Invalid skill name'):
            us.plan([self.package(SCIENCE, 'skills/long', long_name, 'science'),
                     self.package(WRITER, 'skills/long', long_name, 'writer')])
        with self.assertRaisesRegex(ValueError, 'Two different skills'):
            us.plan([self.package(SCIENCE, 'skills/a', 'same', 'one'),
                     self.package(SCIENCE, 'skills/b', 'same', 'two')])
        with self.assertRaisesRegex(ValueError, 'Two different skills'):
            us.plan([self.package(SCIENCE, 'skills/review', 'review', 'science'),
                     self.package(WRITER, 'skills/review', 'review', 'writer'),
                     self.package(SCIENCE, 'skills/taken', 'review-writer')])


if __name__ == '__main__':
    unittest.main()
