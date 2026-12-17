"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Check the SysEx device protocol without going near a MEGA65.

    python tools/scottcheck.py

Three things, in order of how much they are worth:

  encoder   mkbank.py sysex output decoded back to records, and the same
            again pulled out of the generated .mid - which is a different
            wrapping and so proves something the .syx round trip does not

  negative  the checks actually FIRING.  A checksum nobody has ever seen
            reject anything is not a checksum

  receiver  a transcription of src/scott.s, fed the real streams

The receiver model is NOT the assembly and cannot catch a register clobber -
the first bug in that module was exactly that, and Python has no way to
reproduce it.  What it does catch is the algorithm and the constants: the one
byte hold back, the seven bit splits, the packing phase, the chunk
addressing, the high water mark, the record sum, the transaction count.  The
second bug - a full 256 byte chunk being refused because the guard asked
after the store instead of before it - was of exactly that kind, and this
finds it in a second rather than on hardware.

Keep it transcribed.  When scott.s changes, change this beside it, or it
quietly stops meaning anything.
"""

import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

import mkbank as M


def test(name):
    return os.path.join(ROOT, 'test', name)


def opl_fixture():
    """test/opl1.mma - pulse1 with OPL and reserved records dropped in.

    Three additions, each holding a different claim.

    A VALID $30 patch, which must be accepted and land byte for byte -
    the path that opened when the driver arrived.

    A MALFORMED $30, right type and wrong size, which must be refused by
    the ENGINE rather than by the protocol.  benitoAcceptPBPage wants
    exactly the core's size, not at least it: a record claiming more
    would be read past its own end and one claiming less would leave
    half an instrument behind with no way to know.

    And a $50, still reserved, big enough to span several chunks - which
    holds the original claim that the frame is type-agnostic: it must
    stream, chunk and checksum exactly like any other and be refused
    only where the synth is asked to DO something with it.

    This file USED to carry a 600 byte $30 of nonsense and assert it was
    refused.  That assertion outlived the behaviour - $30 is accepted now
    - and the test went on passing because the record was also the wrong
    size.  A green check for something that stopped being true is worth a
    paragraph, because nothing in the output says anything is wrong.

    Built here rather than kept as a binary, so it is a fixture with a
    reason rather than a file nobody can regenerate.
    """
    dest = test('opl1.mma')
    if os.path.exists(dest):
        return dest

    src = open(test('pulse1.mma'), 'rb').read()
    out = bytearray()
    pos = 0
    while pos + 8 <= len(src):
        tag = src[pos:pos + 4]
        ln = struct.unpack('>I', src[pos + 4:pos + 8])[0]
        body = src[pos + 8:pos + 8 + ln]
        pos += 8 + ln
        if tag == b'M65B':
            import mkbank

            #  A real one, built the way the tools build them, so this
            #  tests the format rather than a guess at it.
            good = mkbank.meta8('OPLTEST') + mkbank.opl_core(
                [0x21, 0x1F, 0xF0, 0x0F, 0x00],
                [0x21, 0x00, 0xF0, 0x0F, 0x00], 0x0A)
            body = body + bytes([0x30, 5, 0,
                                 (len(good) >> 8) & 0xFF,
                                 len(good) & 0xFF]) + good

            #  Right type, wrong size.  The protocol has no opinion; the
            #  engine must be the one to refuse it.
            bad = good + b'\x00'
            body = body + bytes([0x30, 6, 0,
                                 (len(bad) >> 8) & 0xFF,
                                 len(bad) & 0xFF]) + bad

            #  Reserved, and big enough to span several chunks.  The
            #  contents are nonsense on purpose: nothing anywhere may
            #  look at them.
            pay = bytes((i * 37 + 11) & 0xFF for i in range(600))
            body = body + bytes([0x50, 0, 0,
                                 (len(pay) >> 8) & 0xFF,
                                 len(pay) & 0xFF]) + pay
            ln = len(body)
        out += tag + struct.pack('>I', ln) + body

    with open(dest, 'wb') as f:
        f.write(bytes(out))
    print('built %s, %d bytes' % (os.path.relpath(dest, ROOT), len(out)))
    return dest


# ------------------------------------------------------------------ scott
VAL_SCO_MFR, VAL_SCO_DEV, VAL_SCO_VER = 0x7D, 0x44, 0x01

CMD_IDENT, CMD_BEGIN, CMD_OPEN = 0x01, 0x10, 0x11
CMD_DATA, CMD_CLOSE, CMD_END = 0x12, 0x13, 0x14
CMD_EDIT, CMD_ABORT = 0x15, 0x16

NAK_SUM, NAK_FRAME, NAK_TYPE, NAK_SIZE = 0x01, 0x02, 0x03, 0x04
NAK_BUSY, NAK_FULL, NAK_ENGINE, NAK_COUNT, NAK_SHUT = 5, 6, 7, 8, 9

#  $30 came off this list when herbie arrived.  RESERVED means "the
#  protocol carries it and the engine has nothing to do with it", and
#  that is now true of $50 alone.
TYP_VOICE, TYP_SAMPLE, TYP_OPL, TYP_MAP, TYP_SET = (0x10, 0x20, 0x30,
                                                    0x40, 0x50)
RESERVED = (TYP_SET,)

#  sizeof(BEN_OPCH_CORE): meta[8] plus the sixteen of doc/OPL.md.
OPL_CORE = 24

PBNKSTRT, PBNKEND = 0x00020000, 0x00060000


class Scott(object):
    """src/scott.s, routine for routine and test for test."""

    def __init__(self):
        self.mem = {}
        self.ptrPatchData = PBNKSTRT
        self.flgScoRdy = 1
        self.flgScoTxn = self.flgScoBusy = self.flgScoRec = 0
        self.flgScoMsg = self.flgScoDead = self.flgScoHeld = 0
        self.valScoHold = self.valScoSum = 0
        self.valScoRaw = self.valScoPos = self.valScoCmd = 0
        self.valScoArg = [0] * 6
        self.valScoType = self.valScoIdx = self.valScoPage = 0
        self.valScoSize = self.valScoBase = self.valScoHigh = 0
        self.valScoOff = self.valScoCnt = 0
        self.valScoPhase = self.valScoMSB = 0
        self.valScoRecs = self.ptrScoDat = 0
        self.naks = []
        self.acks = 0
        self.accepted = []

    # -- scottSysExOpen / Cont / Byte / End
    def open(self):
        self.flgScoMsg = 1
        self.flgScoDead = self.flgScoHeld = 0
        self.valScoSum = self.valScoRaw = self.valScoPos = 0
        self.valScoCmd = 0

    def cont(self):
        if not self.flgScoMsg:
            self.flgScoDead = 1

    def byte(self, b):
        raw = self.valScoRaw
        if raw != 0xFF:
            self.valScoRaw += 1
        if raw >= 3:
            self.valScoSum = (self.valScoSum + b) & 0xFF
        if self.flgScoHeld:
            self._take(self.valScoHold)
        self.valScoHold = b
        self.flgScoHeld = 1

    def end(self, term):
        if term == 0xF0:
            return
        if term == 0xF7:
            self._finish()
        self.flgScoMsg = self.flgScoHeld = self.flgScoDead = 0

    # -- _scottTake
    def _take(self, b):
        pos = self.valScoPos
        if pos != 0xFF:
            self.valScoPos += 1
        if self.flgScoDead:
            return
        if pos == 0:
            if b != VAL_SCO_MFR:
                self.flgScoDead = 1
            return
        if pos == 1:
            if b != VAL_SCO_DEV:
                self.flgScoDead = 1
            return
        if pos == 2:
            if b != VAL_SCO_VER:
                self._nak(NAK_FRAME)
                self.flgScoDead = 1
            return
        if pos == 3:
            self.valScoCmd = b
            self.valScoPhase = self.valScoCnt = self.valScoOff = 0
            return
        self._pay(b, pos - 4)

    def _pay(self, b, i):
        if self.valScoCmd == CMD_DATA:
            return self._data(b, i)
        if i < 6:
            self.valScoArg[i] = b

    # -- _scottData
    def _data(self, b, i):
        # A byte OFFSET, three seven bit bytes, most significant first.
        if i == 0:
            self.valScoOff = b
            return
        if i < 3:
            self.valScoOff = ((self.valScoOff << 7) | b) & 0xFFFF
            if i == 2 and self.flgScoRec:
                self.ptrScoDat = self.valScoBase + self.valScoOff
            return
        if not self.flgScoRec:
            return
        if self.valScoPhase == 0:
            self.valScoMSB = b
            self.valScoPhase = 1
            return
        bit = (self.valScoMSB >> (self.valScoPhase - 1)) & 1
        v = b | (0x80 if bit else 0)
        if self.valScoCnt >> 8:
            self.flgScoRec = 0
            return self._nak(NAK_SIZE)
        self.mem[self.ptrScoDat + (self.valScoCnt & 0xFF)] = v
        self.valScoCnt += 1
        self.valScoPhase += 1
        if self.valScoPhase == 8:
            self.valScoPhase = 0

    # -- _scottFinish
    def _finish(self):
        if self.flgScoDead or self.valScoRaw < 5:
            return
        if self.valScoSum & 0x7F:
            return self._nak(NAK_SUM)
        c = self.valScoCmd
        if c == CMD_BEGIN:
            return self._begin(1)
        if c == CMD_EDIT:
            return self._begin(0)
        if c == CMD_OPEN:
            return self._open()
        if c == CMD_DATA:
            return self._dataend()
        if c == CMD_CLOSE:
            return self._close()
        if c == CMD_END:
            return self._end()
        if c == CMD_ABORT:
            self._undo()
            return self._ack()
        if c == CMD_IDENT:
            return self._ack()
        self._nak(NAK_FRAME)

    def _begin(self, replace):
        if self.flgScoBusy:
            return self._nak(NAK_BUSY)
        self.flgScoRdy = self.flgScoRec = self.valScoRecs = 0
        self.flgScoTxn = 1
        if replace:
            self.ptrPatchData = PBNKSTRT
            self.mem = {}
        self._ack()

    def _open(self):
        # Nothing is writable until the whole of this has agreed to it.
        self.flgScoRec = 0
        if not self.flgScoTxn:
            return self._nak(NAK_SHUT)
        a = self.valScoArg
        self.valScoHigh = 0
        self.valScoType, self.valScoIdx, self.valScoPage = a[0], a[1], a[2]
        self.valScoSize = ((((a[3] << 7) | a[4]) << 7) | a[5]) & 0xFFFF
        self.valScoBase = self.ptrPatchData
        if self.valScoBase < PBNKSTRT:
            return self._nak(NAK_FULL)
        if self.valScoBase + self.valScoSize >= PBNKEND:
            return self._nak(NAK_FULL)
        self.flgScoRec = 1
        self._ack()

    def _dataend(self):
        if not self.flgScoRec:
            return self._ack()
        end = self.valScoOff + self.valScoCnt
        if end > 0xFFFF:
            self.flgScoRec = 0
            return self._nak(NAK_SIZE)
        if end > self.valScoHigh:
            self.valScoHigh = end
        self._ack()

    def _close(self):
        if not self.flgScoTxn:
            return self._nak(NAK_SHUT)
        if not self.flgScoRec:
            return
        self.flgScoRec = 0
        if self.valScoHigh != self.valScoSize:
            return self._nak(NAK_SIZE)

        got = 0
        for n in range(self.valScoSize):
            got = (got + self.mem.get(self.valScoBase + n, 0)) & 0xFFFF
        a = self.valScoArg
        if got != ((((a[0] << 7) | a[1]) << 7) | a[2]) & 0xFFFF:
            return self._nak(NAK_SUM)

        t = self.valScoType
        if t in (TYP_VOICE, TYP_SAMPLE):
            self.ptrPatchData += self.valScoSize
        elif t == TYP_OPL:
            #  benitoAcceptPBPage's own tests, transcribed.  One page,
            #  because an OPL patch has no table to follow it, and
            #  EXACTLY the core size - a record claiming more would be
            #  read past its own end and one claiming less would leave
            #  half an instrument behind with no way to know.
            #
            #  The engine refuses it, not the protocol, so the NAK is
            #  ENGINE and not TYPE or SIZE.  That distinction is the
            #  point of the malformed record in the fixture.
            if self.valScoPage != 0 or self.valScoSize != OPL_CORE:
                return self._nak(NAK_ENGINE)
        elif t == TYP_MAP:
            if self.valScoPage > 1:
                return self._nak(NAK_TYPE)
            want = 32 if self.valScoPage == 0 else 128
            if self.valScoSize != want:
                return self._nak(NAK_SIZE)
        else:
            return self._nak(NAK_TYPE)

        self.accepted.append((t, self.valScoIdx, self.valScoPage,
                              bytes(self.mem.get(self.valScoBase + n, 0)
                                    for n in range(self.valScoSize))))
        self.valScoRecs += 1
        self._ack()

    def _end(self):
        if not self.flgScoTxn:
            return self._nak(NAK_SHUT)
        self.flgScoTxn = 0
        a = self.valScoArg
        if ((a[0] << 7) | a[1]) != self.valScoRecs:
            return self._nak(NAK_COUNT)
        self.flgScoRdy = 1
        self._ack()

    def _undo(self):
        if self.flgScoTxn:
            self.flgScoTxn = self.flgScoRec = 0
            self.flgScoRdy = 1

    def _ack(self):
        self.acks += 1

    def _nak(self, why):
        self.naks.append((self.valScoCmd, self.valScoOff, why))


def feed(s, raw):
    """Hand a raw stream to Scott the way foxxy.s does."""
    i = 0
    while i < len(raw):
        b = raw[i]
        i += 1
        if b == 0xF0:
            s.open()
        elif b == 0xF7:
            s.end(0xF7)
            continue
        else:
            s.byte(b)
            continue
        while i < len(raw):
            b = raw[i]
            i += 1
            if b < 0x80:
                s.byte(b)
            elif b >= 0xF8:
                continue
            else:
                s.end(b)
                break


# -------------------------------------------------------------- the files
def records(path):
    src = open(path, 'rb').read()
    out = []
    for tag in (b'M65D', b'M65B'):
        c = M.find_chunk(src, tag)
        if c:
            out += M.walk_records(c[8:])
    return out


def vlq_at(b, i):
    v = 0
    while True:
        v = (v << 7) | (b[i] & 0x7F)
        more = b[i] & 0x80
        i += 1
        if not more:
            return v, i


def messages_from_mid(path):
    """The SysEx back out of a .mid.

    A file wraps a message differently from the wire - the leading $F0 is the
    event type and a length follows it - so agreeing with itself on the .syx
    proves nothing at all about this.
    """
    d = open(path, 'rb').read()
    pos, out = 0, []
    while pos + 8 <= len(d):
        tag = d[pos:pos + 4]
        ln = struct.unpack('>I', d[pos + 4:pos + 8])[0]
        body = d[pos + 8:pos + 8 + ln]
        pos += 8 + ln
        if tag != b'MTrk':
            continue
        i = 0
        while i < len(body):
            _, i = vlq_at(body, i)
            st = body[i]
            i += 1
            if st == 0xFF:
                i += 1
                n, i = vlq_at(body, i)
                i += n
            elif st in (0xF0, 0xF7):
                n, i = vlq_at(body, i)
                if st == 0xF0:
                    out.append(b'\xf0' + body[i:i + n])
                i += n
            else:
                raise ValueError('unexpected status %02X' % st)
    return out


def walk_track(path):
    """Every event of a format 0 track, the way a player reads it.

    Split three ways, because the combined file has to be judged on each
    separately: the dump must decode, the song must be untouched, and no
    note may land before DEVICE END has.
    """
    d = open(path, 'rb').read()
    trk = M.find_chunk(d, b'MTrk')[8:]
    i, t, run = 0, 0, None
    sysex, music, meta = [], [], []
    while i < len(trk):
        dt, i = vlq_at(trk, i)
        t += dt
        st = trk[i]
        if st & 0x80:
            i += 1
            if st < 0xF0:
                run = st
        else:
            st = run
            if st is None:
                raise ValueError('data byte with no running status')

        if st == 0xFF:
            typ = trk[i]
            i += 1
            n, i = vlq_at(trk, i)
            meta.append((t, typ, trk[i:i + n]))
            i += n
        elif st in (0xF0, 0xF7):
            n, i = vlq_at(trk, i)
            if st == 0xF0:
                sysex.append((t, b'\xf0' + trk[i:i + n]))
            i += n
        else:
            n = 1 if (st & 0xF0) in (0xC0, 0xD0) else 2
            music.append((t, st, trk[i:i + n]))
            i += n
    return sysex, music, meta


FAILED = []


def check(what, cond, note=''):
    print('  %-46s %s%s' % (what, 'ok' if cond else 'FAILED',
                            '  ' + note if note else ''))
    if not cond:
        FAILED.append(what)


def main():
    opl_fixture()

    print('encoder')
    for name in ('pulse1', 'demo1', 'opl1'):
        mma = test('%s.mma' % name)
        if not os.path.exists(mma):
            print('  %-46s skipped, no such file' % name)
            continue
        recs = records(mma)
        msgs = M.device_messages(recs)
        check('%s: .syx decodes back to its records' % name,
              M.decode_messages(msgs) == recs,
              '%d records, %d messages' % (len(recs), len(msgs)))

        mid = test('%sbank.mid' % name)
        if os.path.exists(mid):
            check('%s: .mid decodes back to its records' % name,
                  M.decode_messages(messages_from_mid(mid)) == recs)

    print('\ncombined - one file that loads its own instruments')
    for name in ('pulse1', 'demo1'):
        full = test('%sfull.mid' % name)
        song = test('%s.mid' % name)
        if not (os.path.exists(full) and os.path.exists(song)):
            print('  %-46s skipped, not built' % name)
            continue

        out_sx, out_mu, _ = walk_track(full)
        _, src_mu, _ = walk_track(song)

        check('%s: the dump still decodes to its records' % name,
              M.decode_messages([m for _, m in out_sx])
              == records(test('%s.mma' % name)))

        shift = out_mu[0][0] - src_mu[0][0] if out_mu and src_mu else 0
        check('%s: the song survives the splice note for note' % name,
              [(t - shift, s, d) for t, s, d in out_mu] == src_mu,
              '%d events, shifted %d ticks' % (len(out_mu), shift))

        last = max(t for t, _ in out_sx)
        check('%s: no note lands before DEVICE END' % name,
              out_mu[0][0] > last,
              'gap %d ticks, %.2fs' % (out_mu[0][0] - last,
                                       (out_mu[0][0] - last) * 5.0 / 1000))

    print('\na lost DEVICE BEGIN must cost nothing but NAKs')
    recs = records(test('pulse1.mma'))
    msgs = M.device_messages(recs)
    s = Scott()
    feed(s, b''.join(msgs[1:]))         # everything EXCEPT the BEGIN

    check('nothing is written anywhere at all',
          s.mem == {},
          '%d bytes written' % len(s.mem))
    check('nothing is written below the patch bank',
          not [a for a in s.mem if a < PBNKSTRT],
          'zero page and stack live down there')
    check('every record is refused, none accepted',
          s.accepted == [],
          '%d NAK - one per OPEN, one per CLOSE, one for END' % len(s.naks))
    check('the synth stays READY on what it already had',
          s.flgScoRdy == 1,
          'refusing a bank is not a reason to go silent')
    check('the first refusal says no transaction open',
          bool(s.naks) and s.naks[0][2] == NAK_SHUT)

    print('\nnegative')
    recs = records(test('pulse1.mma'))
    msgs = M.device_messages(recs)

    def raises(fn):
        try:
            fn()
        except Exception:
            return True
        return False

    bad = list(msgs)
    m = bytearray(bad[3])
    m[7] ^= 0x01
    bad[3] = bytes(m)
    check('a flipped payload bit is caught',
          raises(lambda: M.decode_messages(bad)))
    check('a whole missing record is caught',
          raises(lambda: M.decode_messages(msgs[:1] + msgs[4:])))
    check('a record short of its declared size is caught',
          raises(lambda: M.decode_messages([m for n, m in enumerate(msgs)
                                            if n != 2])))
    check('a foreign manufacturer ID is refused',
          raises(lambda: M.decode_messages(
              [bytes([0xF0, 0x43, 0x00, 0x01, 0xF7])])))
    fut = bytearray(msgs[0])
    fut[3] = 0x02
    check('a newer protocol version is refused',
          raises(lambda: M.decode_messages([bytes(fut)])))
    check('REC DATA with nothing open is refused',
          raises(lambda: M.decode_messages(
              [M.message(M.CMD_DATA, bytes([0, 0]))])))
    check('EDIT differs from DEVICE in one message only',
          [n for n, (x, y) in enumerate(
              zip(M.device_messages(recs, edit=True), msgs)) if x != y] == [0])

    print('\nreceiver, against the real streams')
    for name in ('pulse1', 'demo1', 'opl1'):
        mma = test('%s.mma' % name)
        if not os.path.exists(mma):
            continue
        recs = records(mma)
        s = Scott()
        feed(s, b''.join(M.device_messages(recs)))

        #  Three ways a record can end, and they are checked apart.  A
        #  single count of NAKs would go green if the engine refused
        #  the wrong one.
        reserved = [r for r in recs if r[0] in RESERVED]
        malformed = [r for r in recs
                     if r[0] == TYP_OPL and len(r[3]) != OPL_CORE]
        want = [r for r in recs
                if r not in reserved and r not in malformed]

        note = '%d/%d accepted, %d ACK, %d NAK, ready=%d' % (
            len(s.accepted), len(recs), s.acks, len(s.naks), s.flgScoRdy)
        check('%s: every record lands byte for byte' % name,
              s.accepted == want, note)

        if malformed:
            check('%s: a wrong sized OPL record is refused by the ENGINE'
                  % name,
                  NAK_ENGINE in [n[2] for n in s.naks],
                  'the protocol has no opinion on it, which is right')

        if reserved:
            check('%s: the reserved type is refused, and only at CLOSE'
                  % name,
                  [n[2] for n in s.naks][-2:] == [NAK_TYPE, NAK_COUNT]
                  and s.flgScoRdy == 0,
                  'device stays NOT READY, which is the honest answer')

    print()
    if FAILED:
        print('%d FAILED' % len(FAILED))
        return 1
    print('all good')
    return 0


if __name__ == '__main__':
    sys.exit(main())
