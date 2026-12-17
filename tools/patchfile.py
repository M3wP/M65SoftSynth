"""SPDX-License-Identifier: MIT
Copyright (c) 2026 Daniel England (M3wP)

Free for anything, including commercial use, provided the notice stays
attached.  See LICENSE.
"""
"""Edit project files without mangling their line endings.

Every source edit in this project should go through here.  Hand rolling it
each time has broken things repeatedly: LF written into CRLF assembly, a doc
truncated to nothing when open(p,'w') emptied it before the write raised.

The rules, in one place:

  src/*.s, Makefile, doc/STRUCTURE.md   CRLF
  doc/*.md (except STRUCTURE.md)        LF
  tools/*.py                            LF

Usage:

    from patchfile import Patch

    p = Patch('src/nigel.s')
    p.sub("old text\\n", "new text\\n")     # exactly one match, or it raises
    p.save()

Patterns and replacements are written with plain \\n.  The file's real ending
is applied on the way in and out, so the pattern always matches whatever the
file actually uses.

Two things this exists to prevent:

  * Reading text without newline='' silently turns CRLF into LF, so a pattern
    containing \\r\\n never matches and one containing \\n matches text that is
    not really there.

  * open(p, 'w') truncates immediately.  If anything then raises - a stray
    character the encoding cannot take, say - the file is left empty.  Here
    the bytes are fully prepared first and written in one go.
"""

import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Anything not listed is CRLF, because the assembly is and that is most of it.
# Nothing is currently mixed.  .gitignore is, and is edited by hand for that
# reason - it is not routed through here at all.  tools/bendcheck.py is CRLF
# while the other scripts are LF, which is deliberate and predates this.
KNOWN_MIXED = set()

LF_FILES = {
    'README.md',
    'doc/CLOCKS.md',
    'doc/DELIA.md',
    'doc/DEVICEMAP.md',
    'doc/FORTESTERS.md',
    'doc/HISTORY.md',
    'doc/IPAD.md',
    'doc/OPL.md',
    'doc/OPLDESIGNER.md',
    'doc/PLAN.md',
}

# tools/*.py is LF by RULE and not by list, so a script written next year
# cannot quietly come out CRLF because nobody remembered to add it here.
# tools/bendcheck.py is the one exception and was CRLF before any of this.
CRLF_SCRIPTS = {'tools/bendcheck.py'}


def _wanted(rel):
    if rel in LF_FILES:
        return '\n'
    if rel.startswith('tools/') and rel.endswith('.py'):
        return '\r\n' if rel in CRLF_SCRIPTS else '\n'
    return '\r\n'


def _ending(rel):
    """What this file uses.  The file itself is the authority; the table is
    only the answer for one that does not exist yet."""
    path = os.path.join(ROOT, rel)
    if os.path.exists(path):
        raw = open(path, 'rb').read()
        crlf = raw.count(b'\r\n')
        lf = raw.count(b'\n') - crlf
        if crlf and lf and rel not in KNOWN_MIXED:
            raise ValueError('%s has MIXED endings, %d CRLF and %d LF - fix '
                             'that deliberately before patching it'
                             % (rel, crlf, lf))
        if crlf:
            return '\r\n'
        if lf:
            return '\n'
    return _wanted(rel.replace('\\', '/'))


class Patch(object):
    def __init__(self, rel):
        self.rel = rel.replace('\\', '/')
        self.path = os.path.join(ROOT, self.rel)
        self.eol = _ending(self.rel)
        raw = open(self.path, 'rb').read()
        self.text = raw.decode('utf-8').replace(self.eol, '\n')
        self.n0 = len(raw)
        self.edits = 0

    def sub(self, old, new, count=1):
        """Replace `old` with `new`, which must match exactly `count` times."""
        got = self.text.count(old)
        if got != count:
            raise AssertionError('%s: %d matches (wanted %d) for %r'
                                 % (self.rel, got, count, old[:70]))
        self.text = self.text.replace(old, new)
        self.edits += 1

    def has(self, s):
        return s in self.text

    def append(self, s):
        self.text = self.text.rstrip('\n') + '\n' + s
        self.edits += 1

    def save(self):
        # Prepare the bytes COMPLETELY before touching the file, so a bad
        # character cannot leave a truncated one behind.
        data = self.text.replace('\n', self.eol).encode('utf-8')
        tmp = self.path + '.tmp'
        with open(tmp, 'wb') as f:
            f.write(data)
        os.replace(tmp, self.path)
        print('%-24s %6d -> %6d bytes, %d edit(s), %s'
              % (self.rel, self.n0, len(data), self.edits,
                 'CRLF' if self.eol == '\r\n' else 'LF'))


def normalise(rel):
    """Force a file to the ending this project wants for it.

    New files written by an editor arrive as LF.  Assembly must be CRLF, so
    every freshly created .s goes through here once."""
    rel = rel.replace('\\', '/')
    path = os.path.join(ROOT, rel)
    raw = open(path, 'rb').read()
    body = raw.replace(b'\r\n', b'\n')
    want = _wanted(rel)
    if want == '\r\n':
        body = body.replace(b'\n', b'\r\n')
    tmp = path + '.tmp'
    with open(tmp, 'wb') as f:
        f.write(body)
    os.replace(tmp, path)
    print('%-24s normalised to %s, %d bytes'
          % (rel, 'CRLF' if want == '\r\n' else 'LF', len(body)))


def check_all():
    """Report the ending of every source and doc file, and flag mixtures."""
    bad = 0
    for sub in ('src', 'doc', 'tools'):
        d = os.path.join(ROOT, sub)
        for name in sorted(os.listdir(d)):
            if not name.endswith(('.s', '.md', '.py')):
                continue
            rel = '%s/%s' % (sub, name)
            raw = open(os.path.join(d, name), 'rb').read()
            crlf = raw.count(b'\r\n')
            lf = raw.count(b'\n') - crlf
            tag = 'MIXED' if (crlf and lf) else ('CRLF' if crlf else 'LF')
            if tag == 'MIXED' and rel not in KNOWN_MIXED:
                bad += 1
            if tag == 'MIXED':
                tag = 'mixed'
            print('  %-28s %-5s  %6d bytes' % (rel, tag, len(raw)))
    for name in ('Makefile',):
        raw = open(os.path.join(ROOT, name), 'rb').read()
        crlf = raw.count(b'\r\n')
        lf = raw.count(b'\n') - crlf
        tag = 'MIXED' if (crlf and lf) else ('CRLF' if crlf else 'LF')
        if tag == 'MIXED':
            bad += 1
        print('  %-28s %-5s  %6d bytes' % (name, tag, len(raw)))
    return bad


if __name__ == '__main__':
    import sys
    sys.exit(1 if check_all() else 0)
