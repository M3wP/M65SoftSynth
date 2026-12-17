"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Assemble _distro/ and write the two zips a tester gets.

    python tools/mkdistro.py

This exists because the folder was kept by hand and drifted.  When it was
written, _distro held a delia.prg from before the sample envelope went in
and a FORTESTERS.md from before the envelope and the CC 7 fix were
documented - while Delia Tests.zip beside them was current.  A tester
would have had fixtures for features their binary did not have and
documentation that disagreed with both.

So the whole point is FRESHNESS, and the checks below matter more than the
zipping:

  * the .prg files must be newer than every source they are built from,
    or this refuses to run.  A stale binary is the failure mode that
    actually happened.
  * FORTESTERS.md is copied from doc/ every time rather than edited in
    place, so the copy can never lead its source.
  * everything excluded is NAMED on the way past, so nothing is dropped
    silently.

Copyright material is excluded by rule, not by memory.  See EXCLUDE.
"""
import argparse
import os
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

DISTRO = '_distro'
BETA = 'Delia Beta.zip'
TESTS = 'Delia Tests.zip'


#   Directories under test/ that are NOT ours to hand on.  Untracked was
#   never enough - a zip built by hand is another way to redistribute
#   something by accident, which is what this list exists to prevent.
#
#   huge1 is NOT on it.  It is ours and it ships; it is out of git for
#   size alone.  It was on this list for one run, because .gitignore filed
#   it beside the copyright material, and that is worth remembering: a
#   wrong reason in a comment propagates into the code that trusts it.
EXCLUDE = {
    '_covers', 'bangkok', 'heyyou', 'robot', 'children',
    '_sbi', '_opl', 'olskool',
}

#   olskool is ours or public domain, but its samples have no recorded
#   source each.  It ships in its own demo download, not here.

#   _opl is on that list for the same reason .gitignore has it, and it
#   was a real hole until it was: this walks the FILESYSTEM, not git,
#   so a bank built with --sbi was correctly kept out of the
#   repository and would have been zipped and handed to a tester
#   anyway.  Untracked was never enough - which the comment above has
#   said since the list was written, about a different directory.
#
#   Anything in there worth keeping leaves by being MOVED to test/,
#   the way demo2 did.  Not by an exception here.

#   DAW leavings.  Big, uninteresting, and already ignored by git.
EXCLUDE_DIR = {'Audio Export', 'MixScenes'}
EXCLUDE_EXT = {'.mp3', '.wav', '.flac', '.lps',
               '.sbi', '.bnk'}

#   Imported instrument data is on both lists on purpose.  We
#   distribute no patch we did not build and no SBI at all - the
#   collections that call themselves free are labelled that way
#   because nobody checked.  .gitignore keeps them out of git, which
#   is the guard that cannot be forgotten; this is the one that names
#   anything that got in anyway on the way past.

#   The InsDesigner source a tester gets: enough to read and rebuild, not
#   the build tree.
TOOL_EXT = {'.pas', '.lfm', '.lpr', '.lpi', '.exe'}

#   The tools that MAKE things, which a tester needs if they are to write
#   for the synth rather than only listen to it.  Without these the only
#   instruments they can play are the ones already in the tests zip -
#   fine for finding out whether it works, useless for finding out
#   whether it is any good to write for, which is what a beta asks.
#
#   mkbank is NOT optional: mkoplkit, mkdemo2 and mkbalance all import
#   it, so leaving it out ships three tools that cannot run.
MAKE_TOOLS = [
    ('mkbank.py',    'banks, device maps, drum maps and SysEx'),
    ('mkoplkit.py',  'a rhythm mode kit, and FM patches beside it'),
    ('mkdemo2.py',   'the FM demonstration, and the cymbal audition'),
    ('mkbalance.py', 'one note on each device, to judge levels by ear'),
    ('mkmidi.py',    "the SID side's worked examples"),
    ('mkpancheck.py', 'the DAC wiring, all four voices, one at a time'),
    ('mkwobble.py',  'the mod wheel on a drum channel, with its controls'),
    ('mksbi.py',     'SBI instruments to try Import SBI with'),
    ('deliasend.py', 'a SysEx bank to Delia, over the network'),
]


def rel(*parts):
    return os.path.join(ROOT, *parts)


def newest(paths):
    t = 0
    for p in paths:
        if os.path.exists(p):
            t = max(t, os.path.getmtime(p))
    return t


def check_fresh(quiet):
    """Refuse to package a binary older than its own source."""
    src = []
    for d in ('src',):
        for f in sorted(os.listdir(rel(d))):
            if f.endswith('.s'):
                src.append(rel(d, f))

    newest_src = newest(src)
    bad = []

    #   The packed ones are checked too.  They are made FROM the .prg
    #   rather than from source, so a stale pack is the easy mistake -
    #   a current rene.prg beside a rene65.prg from an hour ago looks
    #   fine and ships the wrong build.
    for prg in ('delia.prg', 'rene.prg', 'delia65.prg', 'rene65.prg'):
        p = rel('obj', prg)

        if not os.path.exists(p):
            bad.append('%s has never been built' % prg)
        elif os.path.getmtime(p) < newest_src:
            bad.append('%s is older than src/ - run make' % prg)

    if bad:
        for b in bad:
            print('REFUSING: %s' % b)
        return False

    if not quiet:
        print('build is current')

    return True


def walk(base, skip_top):
    """Every file under base, as (absolute, archive-relative) pairs."""
    out = []

    for dirpath, dirnames, filenames in os.walk(base):
        r = os.path.relpath(dirpath, base).replace('\\', '/')

        if r == '.':
            dirnames[:] = [d for d in dirnames if d not in skip_top]
        else:
            top = r.split('/')[0]
            if top in skip_top:
                dirnames[:] = []
                continue

        dirnames[:] = [d for d in dirnames if d not in EXCLUDE_DIR]

        for f in sorted(filenames):
            if os.path.splitext(f)[1].lower() in EXCLUDE_EXT:
                continue

            a = os.path.join(dirpath, f)
            n = f if r == '.' else '%s/%s' % (r, f)
            out.append((a, n))

    return sorted(out, key=lambda x: x[1])


def write_zip(path, entries, quiet):
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        for src, name in entries:
            z.write(src, name)

    n = os.path.getsize(path)

    print('%-24s %5d files, %8d bytes' % (os.path.basename(path),
                                          len(entries), n))
    return n


def tools_readme():
    """Written rather than kept, so it cannot drift from MAKE_TOOLS.

    The list above is the one place a tool is named.  A hand kept
    README beside it would be a second place, and the whole reason
    this script exists is that _distro was kept by hand and drifted.
    """
    out = ['# The tools', '',
           'Python 3. Run them from the folder you unpacked this into.',
           '', '| | |', '|---|---|']

    for f, what in MAKE_TOOLS:
        out.append('| `%s` | %s |' % (f, what))

    out += ['',
            '`mkoplkit`, `mkdemo2` and `mkbalance` all import `mkbank`,',
            'so keep them together.',
            '',
            'Every one of them takes `--help` and means it.',
            '',
            '## The shape of it',
            '',
            'A `.mma` is a standard MIDI file with two extra chunks: a',
            'device map saying which MIDI channel drives which device and',
            'voice, and a patch bank holding the instruments. One file',
            'carries the music and everything it needs to make a sound.',
            '',
            'Ren\u00e9 plays them off the SD card. For Delia the same'
            ' bank goes',
            'over the network as SysEx - build it with `mkbank sysex` and',
            'send it with `deliasend`.',
            '',
            '## Starting points',
            '',
            '```',
            '# the FM demonstration, and a plain SMF beside it',
            'python tools/mkdemo2.py --out demo2.mma',
            '',
            '# a drum kit and an FM patch, with something to play them',
            'python tools/mkoplkit.py --out kit.m65b --mid kit.mma',
            '',
            '# one note on the SID, the sampler and the FM chip in turn',
            'python tools/mkbalance.py --out balance.mma',
            '',
            '# three SBI instruments, to try the FM page\'s Import with',
            'python tools/mksbi.py',
            '',
            '# that same bank, as SysEx, into a running Delia',
            'python tools/mkbank.py sysex --mma demo2.mma --syx demo2.syx',
            'python tools/deliasend.py --name DELIA-XXXX demo2.syx',
            '```',
            '',
            'The patches in `mkoplkit.py` and `mkdemo2.py` are written out',
            'one register per line with what each field does, so they can',
            'be pushed around without decoding a hex constant first. That',
            'is the intended way in.',
            '',
            '`mkpancheck` and `mkwobble` build two of the fixtures in the',
            'tests zip. They are here because each asks about a specific',
            'voice, channel or device, and changing which one is a matter',
            'of editing a constant at the top.',
            '',
            '`mksbi` writes three AdLib instruments - one plain, one that',
            'trips every warning the importer has, one percussion - so the',
            'FM page\'s **Import SBI...** can be tried without going',
            'looking for a collection. Note that nothing imported ships:',
            'this project distributes no patch it did not build, which is',
            'why the generator is here and no `.sbi` file is.',
            '']

    return '\n'.join(out)


def build_beta(quiet):
    """What a tester runs: both programs, the docs, and the tools."""
    out = rel(DISTRO)

    entries = []

    #   ONLY the packed pair.  The C64 mode builds are the same code
    #   and exist so etherload and the monitor have something that does
    #   not decrunch itself first - which is a developer's problem, and
    #   a tester offered four files picks the wrong two.
    for f in ('delia65.prg', 'rene65.prg'):
        shutil.copy2(rel('obj', f), os.path.join(out, f))
        entries.append((os.path.join(out, f), f))

    #   Copied from source every time rather than edited in place, so a
    #   copy can never lead the thing it came from.  FORTESTERS is how to
    #   run it, the README is what it is, and the brochure is the one a
    #   tester is most likely to forward to somebody else.
    for src, name in (
            (rel('doc', 'FORTESTERS.md'), 'FORTESTERS.md'),
            (rel('doc', 'IPAD.md'), 'IPAD.md'),
            (rel('README.md'), 'README.md'),
            (rel('LICENSE'), 'LICENSE'),
            (rel('doc', 'Rene and Delia.pdf'), 'Rene and Delia.pdf')):
        shutil.copy2(src, os.path.join(out, name))
        entries.append((os.path.join(out, name), name))

    for f, _ in MAKE_TOOLS:
        entries.append((rel('tools', f), 'tools/' + f))

    readme = os.path.join(out, 'TOOLS.md')

    #   UTF-8 EXPLICITLY.  Without it Python takes the platform
    #   default, which on Windows is cp1252 - and the acute in Rene's
    #   name would take the whole distro build down with a
    #   UnicodeEncodeError.
    with open(readme, 'w', newline='\n', encoding='utf-8') as fh:
        fh.write(tools_readme())
    entries.append((readme, 'tools/TOOLS.md'))

    ins = rel('tools', 'insdesigner')

    for f in sorted(os.listdir(ins)):
        p = os.path.join(ins, f)

        if not os.path.isfile(p):
            continue

        if os.path.splitext(f)[1].lower() not in TOOL_EXT:
            continue

        if f.lower() == 'insdesigner.exe':
            entries.append((p, 'tools/InsDesigner.exe'))
        else:
            entries.append((p, 'tools/insdesigner/' + f))

    return write_zip(os.path.join(out, BETA), entries, quiet)


def build_tests(quiet, skip):
    entries = walk(rel('test'), skip)

    return write_zip(os.path.join(rel(DISTRO), TESTS), entries, quiet)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--no-huge1', action='store_true',
                    help='leave test/huge1 out of the tests zip.  It is a '
                         '44.1kHz 16 bit vocal and the banks built from it, '
                         'and it is most of the download - drop it when the '
                         'large sample path is not what is being tested.')
    ap.add_argument('--beta-only', action='store_true',
                    help='build the beta zip and leave the tests zip\n                         alone.  For an engine side change where\n                         nothing under test/ has moved - the tests zip\n                         is most of the time and all of it would be\n                         spent reproducing the same bytes.')
    ap.add_argument('--quiet', action='store_true')
    a = ap.parse_args()

    if not check_fresh(a.quiet):
        return 1

    skip = set(EXCLUDE)

    if a.no_huge1:
        skip.add('huge1')

    out = rel(DISTRO)

    if not os.path.isdir(out):
        os.makedirs(out)

    print()

    if a.beta_only:
        print('beta only - the tests zip is left as it stands')
    else:
        print('excluded from the tests zip: %s' % ', '.join(sorted(skip)))

    if a.no_huge1:
        print('  huge1 dropped by request - most of the download goes with it')

    print()

    build_beta(a.quiet)

    if not a.beta_only:
        build_tests(a.quiet, skip)

    print()

    if a.beta_only:
        print('_distro/ beta is current with obj/ and '
              'doc/FORTESTERS.md; the tests zip was not rebuilt')
    else:
        print('_distro/ is current with obj/ and doc/FORTESTERS.md')

    return 0


if __name__ == '__main__':
    sys.exit(main())
