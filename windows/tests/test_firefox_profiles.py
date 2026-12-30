import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('apply_firefox_policy', Path(__file__).resolve().parents[1] / 'apply_firefox_policy.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

class ExistingProfilesTests(unittest.TestCase):
    def test_relative_profile_blocks_destructive_initial_policy(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            profile = root / 'Profiles' / 'example'
            profile.mkdir(parents=True)
            ini = root / 'profiles.ini'
            ini.write_text('[Profile0]\nPath=Profiles/example\nIsRelative=1\n')
            (profile / 'extensions.json').write_text(json.dumps({'addons': [{'id': 'uBlock0@raymondhill.net'}]}))
            policy = root / 'policies.json'
            original = '{"policies":{"Homepage":{"URL":"https://example.org"}}}'
            policy.write_text(original)
            with self.assertRaisesRegex(RuntimeError, 'Existing uBlock profile'):
                module.merge(policy, profiles_ini=ini)
            self.assertEqual(policy.read_text(), original)

    def test_absolute_profile_xpi_detected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            profile = root / 'custom'
            (profile / 'extensions').mkdir(parents=True)
            (profile / 'extensions' / 'uBlock0@raymondhill.net.xpi').touch()
            ini = root / 'profiles.ini'
            ini.write_text('[Profile0]\nPath=' + str(profile) + '\nIsRelative=0\n')
            self.assertTrue(module.existing_ublock(ini))

    def test_release_refuses_unrelated_managed_filters(self):
        with tempfile.TemporaryDirectory() as tmp:
            policy = Path(tmp) / 'policies.json'
            original = json.dumps({'policies': {'3rdparty': {'Extensions': {'uBlock0@raymondhill.net': {'toOverwrite': {'filters': ['my-existing-rule']}}}}}})
            policy.write_text(original)
            with self.assertRaises(RuntimeError): module.merge(policy, release=True)
            self.assertEqual(policy.read_text(), original)

    def test_previous_setup_list_set_is_recognized(self):
        with tempfile.TemporaryDirectory() as tmp:
            policy = Path(tmp) / 'policies.json'
            module.merge(policy)
            data = json.loads(policy.read_text())
            data['policies']['3rdparty']['Extensions']['uBlock0@raymondhill.net']['toOverwrite']['filterLists'].append('ublock-abuse')
            policy.write_text(json.dumps(data))
            module.merge(policy, release=True)
            self.assertNotIn('toOverwrite', json.loads(policy.read_text())['policies']['3rdparty']['Extensions']['uBlock0@raymondhill.net'])

    def test_previous_version_loses_both_twitch_items(self):
        lists = ['user-filters', 'ublock-filters', 'ublock-badware', 'ublock-privacy', 'ublock-unbreak',
                 'ublock-quick-fixes', 'easylist', 'easyprivacy', 'urlhaus-1', 'plowe-0', 'fanboy-cookiemonster',
                 'ublock-cookies-easylist', 'easylist-annoyances', 'ublock-annoyances', 'fanboy-social']
        released = {
            'userSettings': [['advancedUserEnabled', 'true']],
            'advancedSettings': [['userResourcesLocation', 'https://raw.githubusercontent.com/pixeltris/TwitchAdSolutions/master/vaft/vaft-ublock-origin.js']],
        }
        initial = {**released, 'toOverwrite': {'filters': ['twitch.tv##+js(twitch-videoad)'], 'filterLists': lists}}
        older = {**released, 'toOverwrite': {'filters': ['twitch.tv##+js(twitch-videoad)'], 'filterLists': lists + ['ublock-abuse']}}
        new_released = {'userSettings': [['advancedUserEnabled', 'true']]}
        # My filters is overwritten with nothing, which also removes the imported Twitch line.
        new_initial = {**new_released, 'toOverwrite': {'filters': [], 'filterLists': lists}}
        for name, old, release, expected in (
            ('initial', initial, False, new_initial),
            ('older lists', older, False, new_initial),
            ('released stays released', released, False, new_released),
            ('initial then release', initial, True, new_released),
            ('released again', released, True, new_released),
        ):
            with self.subTest(name), tempfile.TemporaryDirectory() as tmp:
                policy = Path(tmp) / 'policies.json'
                policy.write_text(json.dumps({'policies': {
                    'DisableTelemetry': True,
                    '3rdparty': {'Extensions': {'uBlock0@raymondhill.net': old, 'other@example.org': {'keep': 1}}},
                }}))
                module.merge(policy, release)
                policies = json.loads(policy.read_text())['policies']
                self.assertEqual(policies['3rdparty']['Extensions'],
                                 {'uBlock0@raymondhill.net': expected, 'other@example.org': {'keep': 1}})
                self.assertTrue(policies['DisableTelemetry'])
                updated = policy.read_text()
                module.merge(policy, release)
                self.assertEqual(policy.read_text(), updated)

    def test_changed_previous_version_is_refused_untouched(self):
        with tempfile.TemporaryDirectory() as tmp:
            policy = Path(tmp) / 'policies.json'
            original = json.dumps({'policies': {'3rdparty': {'Extensions': {'uBlock0@raymondhill.net': {
                'userSettings': [['advancedUserEnabled', 'true']],
                'advancedSettings': [['userResourcesLocation', 'https://example.org/my-own-script.js']],
            }}}}})
            policy.write_text(original)
            for release in (False, True):
                with self.assertRaisesRegex(RuntimeError, 'Different managed uBlock settings'):
                    module.merge(policy, release)
                self.assertEqual(policy.read_text(), original)

    def test_fresh_profile_allows_policy(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            module.merge(root / 'policies.json', profiles_ini=root / 'missing.ini')
            self.assertIn('ExtensionSettings', json.loads((root / 'policies.json').read_text())['policies'])

if __name__ == '__main__': unittest.main()
