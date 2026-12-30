#!/usr/bin/env python3
"""Merge requested Firefox add-on policies without deleting unrelated settings."""
import json, sys
if len(sys.argv) > 2 or (len(sys.argv) == 2 and sys.argv[1] != '--release'):
    raise SystemExit('Usage: firefox-policy.py [--release]')
src = json.load(sys.stdin)
if not isinstance(src, dict): raise SystemExit('Invalid existing policy root')
p = src.setdefault('policies', {})
if not isinstance(p, dict): raise SystemExit('Invalid existing policies object')
addons = p.setdefault('ExtensionSettings', {})
if '--release' not in sys.argv:
    for ident, slug in [('uBlock0@raymondhill.net','ublock-origin'),('seventv-next@7tv.app','7tv-new'),('{76ef94a4-e3d0-4c6f-961a-d38a429a332b}','ttv-lol-pro')]:
        addons.setdefault(ident, {}).update({'installation_mode':'normal_installed','install_url':f'https://addons.mozilla.org/firefox/downloads/latest/{slug}/latest.xpi'})
third = p.setdefault('3rdparty', {}).setdefault('Extensions', {})
desired={
  'userSettings':[['advancedUserEnabled','true']],
  'toOverwrite':{
    # The empty list also clears the Twitch filter the previous version put in My filters.
    'filters':[],
    'filterLists':['user-filters','ublock-filters','ublock-badware','ublock-privacy','ublock-unbreak','ublock-quick-fixes','easylist','easyprivacy','urlhaus-1','plowe-0','fanboy-cookiemonster','ublock-cookies-easylist','easylist-annoyances','ublock-annoyances','fanboy-social']
  }
}
# The previous version of this setup also managed a Twitch script and filter.
previous={
  **desired,
  'advancedSettings':[['userResourcesLocation','https://raw.githubusercontent.com/pixeltris/TwitchAdSolutions/master/vaft/vaft-ublock-origin.js']],
  'toOverwrite':{**desired['toOverwrite'],'filters':['twitch.tv##+js(twitch-videoad)']}
}
def without_lists(settings):
    return {k:v for k,v in settings.items() if k != 'toOverwrite'}
existing=third.get('uBlock0@raymondhill.net')
# Accept this setup's earlier values without treating arbitrary managed data
# as ours. ublock-abuse no longer exists in uBO's current assets catalog.
normalized = json.loads(json.dumps(existing))
if isinstance(normalized, dict) and isinstance(normalized.get('toOverwrite'), dict):
    lists = normalized['toOverwrite'].get('filterLists')
    if isinstance(lists, list):
        normalized['toOverwrite']['filterLists'] = [x for x in lists if x != 'ublock-abuse']
initial = normalized in (desired, previous)
if existing is not None and not initial and normalized not in (without_lists(desired), without_lists(previous)):
    raise SystemExit('Different managed uBlock settings found; refusing to overwrite them')
if '--release' in sys.argv:
    if existing is not None: third['uBlock0@raymondhill.net']=without_lists(desired)
else:
    # Settings that were already released stay released.
    third['uBlock0@raymondhill.net']=desired if existing is None or initial else without_lists(desired)
json.dump(src,sys.stdout,indent=2); print()
