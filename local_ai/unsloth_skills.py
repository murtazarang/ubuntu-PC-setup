#!/usr/bin/env python3
"""Install the pinned writing, science and education skills and the humanizer for Unsloth Desktop.

Unsloth reads one flat folder per skill, and each folder name must equal the
skill's own name. Identical mirrors are installed once; two different skills with
the same name are both kept, one of them under a suffixed name. Folders this tool
did not create, and folders changed since it created them, are never touched.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

import hermes_config as hc

FRONTMATTER = re.compile(rb'(?:\xef\xbb\xbf)?---[ \t]*\r?\n(.*?\n)---[ \t]*\r?(?:\n|\Z)', re.S)
NAME_LINE = re.compile(rb'^name:[ \t]*([^\r\n]*?)[ \t]*(?=\r?$)', re.M)
VALID_NAME = re.compile(r'[a-z0-9]+(?:-[a-z0-9]+)*')
# Which version keeps the plain name; later ones get their label as a suffix.
PRECEDENCE = ('', 'writer', 'override')
STAGING = '.pc-setup-staging'


def label(package):
    if package['repository'] != 'claude-scientific-writer':
        return ''
    return 'override' if package['directory'].startswith('skill-overrides/') else 'writer'


def rank(package):
    return PRECEDENCE.index(label(package))


def name_span(manifest, source):
    front = FRONTMATTER.match(manifest)
    names = list(NAME_LINE.finditer(manifest, *front.span(1))) if front else []
    if len(names) != 1:
        raise ValueError(f'Expected one name in the SKILL.md header: {source}')
    return names[0].span(1)


def plan(packages):
    """Map each final folder name to its source, digests and renamed SKILL.md, if any."""
    distinct = {}
    for package in packages:
        distinct.setdefault(tuple(sorted(package['files'].items())), []).append(package)
    versions = {}
    for copies in distinct.values():
        package = min(copies, key=rank)
        manifest = (package['source'] / 'SKILL.md').read_bytes()
        start, end = name_span(manifest, package['source'])
        name = manifest[start:end].decode('utf-8')
        versions.setdefault(name, []).append((package, manifest, start, end))
    skills = {}
    for name, candidates in versions.items():
        candidates.sort(key=lambda candidate: rank(candidate[0]))
        for index, (package, manifest, start, end) in enumerate(candidates):
            suffix = label(package) if index else ''
            final = f'{name}-{suffix}' if suffix else name
            if len(final) > 64 or not VALID_NAME.fullmatch(final):
                raise ValueError(f'Invalid skill name {final!r}: {package["source"]}')
            if final in skills:
                raise ValueError(f'Two different skills need the name {final!r}: '
                                 f'{skills[final]["source"]} and {package["source"]}')
            digests, renamed = package['files'], None
            if suffix:
                renamed = manifest[:start] + final.encode() + manifest[end:]
                digests = {**digests, 'SKILL.md': hashlib.sha256(renamed).hexdigest()}
            skills[final] = {'source': package['source'], 'files': digests, 'manifest': renamed}
    return skills


def installed_digests(folder):
    """Digests of an installed folder, or None when it is not a plain folder."""
    try:
        digests = hc.digest_tree(folder)
    except ValueError:
        return None
    # Running a skill's Python scripts creates caches; that is not a user edit.
    return {path: digest for path, digest in digests.items() if '__pycache__' not in path.split('/')}


def install(skills, target, state_file):
    hc.no_links(target)
    hc.no_links(state_file)
    target.mkdir(parents=True, exist_ok=True)
    recorded = json.loads(state_file.read_text(encoding='utf-8')) if state_file.exists() else {}
    state = dict(recorded)
    fresh, outdated, preserved, unchanged = [], [], [], 0
    for name, skill in skills.items():
        folder = target / name
        if not os.path.lexists(folder):
            fresh.append(name)
            continue
        current = installed_digests(folder)
        if current == skill['files']:
            unchanged += 1
            if name in state:
                state[name] = skill['files']
        elif name in state and current == state[name]:
            outdated.append(name)
        else:
            preserved.append(name)

    def save():
        nonlocal recorded
        if state != recorded:
            hc.atomic_text(state_file, json.dumps(state, indent=2, sort_keys=True) + '\n')
            recorded = dict(state)

    # Record new folders before creating them, so that after an interruption the
    # next run still recognizes them as created here.
    state.update({name: skills[name]['files'] for name in fresh})
    save()
    staging = target / STAGING
    hc.no_links(staging)
    if staging.exists():
        shutil.rmtree(staging)
    if fresh or outdated:
        staging.mkdir()
        for name in fresh + outdated:
            skill = skills[name]
            staged = staging / name
            shutil.copytree(skill['source'], staged)
            if skill['manifest'] is not None:
                (staged / 'SKILL.md').write_bytes(skill['manifest'])
            if hc.digest_tree(staged) != skill['files']:
                raise ValueError(f'Copy verification failed: {staged}')
            if name in outdated:
                os.replace(target / name, staging / f'{name}.old')
            os.replace(staged, target / name)
            state[name] = skill['files']
        save()
        shutil.rmtree(staging)
    for name in preserved:
        print(f'WARNING: kept {target / name} as it is: it was changed, or was not created by this setup.')
    return {'installed': len(fresh) + len(outdated), 'unchanged': unchanged,
            'renamed': sum(skill['manifest'] is not None for skill in skills.values()),
            'preserved': len(preserved)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['install'])
    parser.add_argument('--repos', type=Path, required=True)
    parser.add_argument('--skills', type=Path, required=True)
    parser.add_argument('--state', type=Path, required=True)
    args = parser.parse_args()
    # Git for Windows converts line endings by default, which would change the skills.
    os.environ.update(GIT_CONFIG_COUNT='1', GIT_CONFIG_KEY_0='core.autocrlf', GIT_CONFIG_VALUE_0='false')
    try:
        counts = install(plan(hc.prepare(args.repos.absolute())), args.skills.absolute(), args.state.absolute())
    except (ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f'Skill installation stopped: {error}')
    print('Skills: {installed} installed, {unchanged} unchanged, {preserved} preserved; '
          '{renamed} renamed to keep both versions.'.format(**counts))


if __name__ == '__main__':
    main()
