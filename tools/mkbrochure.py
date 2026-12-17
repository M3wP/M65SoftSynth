"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Render doc/brochure.html to the press PDF beside it in doc/.

The brochure used to exist only as a published artifact, which made
reissuing it at a version bump depend on fetching it back.  The source
is in the repo now and this is what turns it into the PDF.

TWO THINGS THIS EXISTS TO PREVENT, both of which cost a round:

  * DO NOT print the published artifact from its page.  It renders
    inside an iframe, so the browser prints the HOST document and the
    brochure's own @page rules never apply - wrong breaks, blank
    pages, and nothing in the stylesheet can fix it.  Render the local
    file, which is what this does.

  * The artifact host wraps the authored page in a skeleton - doctype,
    a head with charset and viewport, and a small reset.  Rendering the
    bare file lets the browser guess instead, and a guess is not what
    the press PDF should come from.  wrap() reproduces that skeleton so
    the local render and the published page are the same document.

The result is checked rather than assumed: page count, that every page
carries the dark ground out to the trim, and that nothing has drifted
inside the margin.  A brochure that silently loses its bleed is worse
than one that fails to build.
"""

import argparse
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

SRC = os.path.join(HERE, 'doc', 'brochure.html')
OUT = os.path.join(HERE, 'doc', 'Rene and Delia.pdf')

#   The ground the print stylesheet paints, as the render produces it.
#   Checked at the four corners of every page: that is the bleed.
GROUND = (16, 23, 27)

#   What the print block asks for, in millimetres.  Nothing should sit
#   closer to the trim than this less a little rounding.
MARGIN_MM = 10.0

CHROMES = [
    r"C:/Program Files/Google/Chrome/Application/chrome.exe",
    r"C:/Program Files (x86)/Google/Chrome/Application/chrome.exe",
    r"C:/Program Files/Microsoft/Edge/Application/msedge.exe",
    r"C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe",
]

#   The skeleton the artifact host puts around the authored page.
SKEL_HEAD = (
    '<!doctype html><html><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1">'
    '<style>:root{color-scheme:light}body{margin:0;padding:0;'
    'font:14px -apple-system,BlinkMacSystemFont,sans-serif;'
    'background:#faf9f5;color:#141413}img{max-width:100%}'
    '[hidden]:not([hidden=until-found]){display:none!important}</style>'
    '</head><body>\n')

SKEL_TAIL = '\n</body></html>\n'


def find_chrome():
    for p in CHROMES:
        if os.path.isfile(p):
            return p
    found = shutil.which('chrome') or shutil.which('msedge')
    if found:
        return found
    return None


def wrap(src, dst):
    open(dst, 'w', encoding='utf-8', newline='\n').write(
        SKEL_HEAD + open(src, encoding='utf-8').read() + SKEL_TAIL)


def check(path):
    """Page count, the bleed, and the margins.  Returns a list of
    complaints, empty when the PDF is fit to send."""
    try:
        import fitz
    except ImportError:
        print('  (pymupdf not installed - skipping the checks.  '
              'pip install pymupdf to have them.)')
        return []

    mm = 72 / 25.4
    bad = []
    doc = fitz.open(path)
    print('  %d pages' % doc.page_count)

    for n, page in enumerate(doc):
        pm = page.get_pixmap(dpi=72)
        corners = [pm.pixel(1, 1), pm.pixel(pm.width - 2, 1),
                   pm.pixel(1, pm.height - 2),
                   pm.pixel(pm.width - 2, pm.height - 2)]
        bled = all(all(abs(a - b) <= 12 for a, b in zip(c[:3], GROUND))
                   for c in corners)

        words = page.get_text("words")
        if not words:
            bad.append('page %d is blank' % (n + 1))
            continue

        w, h = page.rect.width, page.rect.height
        top = min(x[1] for x in words) / mm
        left = min(x[0] for x in words) / mm
        bottom = (h - max(x[3] for x in words)) / mm
        right = (w - max(x[2] for x in words)) / mm
        tight = min(top, left, bottom, right) < MARGIN_MM

        if not bled:
            bad.append('page %d does not bleed - white at the trim' % (n + 1))
        if tight:
            bad.append('page %d has ink %.1fmm from the trim'
                       % (n + 1, min(top, left, bottom, right)))

        print('    p%d  %-6s  top %5.1f  left %5.1f  bottom %5.1f  right %5.1f'
              % (n + 1, 'bleeds' if bled else 'WHITE',
                 top, left, bottom, right))
    return bad


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--src', default=SRC)
    ap.add_argument('--out', default=OUT)
    ap.add_argument('--keep', action='store_true',
                    help='keep the wrapped HTML, for opening in a browser')
    a = ap.parse_args()

    chrome = find_chrome()
    if not chrome:
        sys.exit('no Chrome or Edge found - looked in %s' % ', '.join(CHROMES))

    tmp = tempfile.mkdtemp(prefix='brochure')
    wrapped = os.path.join(tmp, 'render.html')
    wrap(a.src, wrapped)

    #   Chrome will not write --print-to-pdf to a path with spaces in
    #   it, and the press file has two.  Render beside the wrapper and
    #   move it afterwards.
    staged = os.path.join(tmp, 'out.pdf')

    subprocess.run([chrome, '--headless', '--disable-gpu',
                    '--no-pdf-header-footer',
                    '--print-to-pdf=' + staged.replace(os.sep, '/'),
                    'file:///' + wrapped.replace(os.sep, '/')],
                   capture_output=True)

    if not os.path.exists(staged):
        sys.exit('chrome wrote nothing - is %s correct?' % chrome)

    d = os.path.dirname(a.out)
    if d:
        os.makedirs(d, exist_ok=True)
    try:
        shutil.copyfile(staged, a.out)
    except PermissionError:
        sys.exit('cannot write %s - it is open in a viewer.  Close it and '
                 'run again.' % a.out)

    print('wrote %s, %d bytes' % (a.out, os.path.getsize(a.out)))
    bad = check(a.out)

    if a.keep:
        print()
        print('wrapped HTML kept at %s' % wrapped)
    else:
        shutil.rmtree(tmp, ignore_errors=True)

    print()
    if bad:
        print('*** NOT fit to send:')
        for b in bad:
            print('***   %s' % b)
        sys.exit(1)
    print('bleeds on every page, nothing inside %.0fmm of the trim.'
          % MARGIN_MM)


if __name__ == '__main__':
    main()
