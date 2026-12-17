"""SPDX-License-Identifier: MIT
Copyright (c) 2026 Daniel England (M3wP)

Free for anything, including commercial use, provided the notice stays
attached.  See LICENSE.
"""
"""Send a device to Delia directly, over AppleMIDI, with no MIDI stack at all.

    python tools/deliasend.py --list                 # who is out there
    python tools/deliasend.py test/pulse1.syx        # the only one there is
    python tools/deliasend.py --name DELIA-3F2A test/robot.syx
    python tools/deliasend.py 192.168.137.65 test/pulse1.syx

Delia is a UDP listener and this is a UDP sender.  rtpMIDI, MIDI-OX and the
DAW are all conveniences between the two, and every one of them has its own
buffer limits, its own idea of when to transmit, and its own way of refusing.
This has none of that: it opens the session, streams the file, and prints
what comes back.

Which is the real point.  The MEGA65 can only show two numbers; this shows
the whole conversation, so a NAK arrives with its reason attached instead of
being inferred.

It also paces itself properly.  Every message waits for its ACK before the
next one goes, which is the flow control the protocol was designed around and
the reason a 60KB dump arrives intact over a link with no retransmission of
its own.

    --delay N     milliseconds between messages when not waiting for an ACK
    --no-ack      fire and forget, to see what the .mid route does
    --retry N     attempts per message before giving up
    --verbose     print every message, not just the failures
    --bye         end the session on the way out

It does NOT need the session to itself.  Delia answers whoever sent the
datagram in front of it rather than a remembered peer, so this can load a
bank with rtpMIDI still connected and playing - neither notices the other.

That is also why --bye is not the default.  valFoxState is shared, and a
goodbye from here would put Delia's screen back to SESSION IDLE while the
other end still believed it was connected.
"""

import argparse
import os
import random
import socket
import struct
import sys
import time

APPLE_CTRL = 5004
APPLE_DATA = 5005

MDNS_GROUP = '224.0.0.251'
MDNS_PORT = 5353
MDNS_SVC = '_apple-midi._udp.local'

# The address that last worked, so it only has to be typed once.  This goes
# when Delia answers mDNS and can be asked for by name instead; it will stay
# on as the fallback for a network where multicast is blocked.
HOSTFILE = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        '.deliahost')


def remembered():
    try:
        with open(HOSTFILE) as f:
            return f.read().strip() or None
    except IOError:
        return None


def remember(host):
    try:
        with open(HOSTFILE, 'w') as f:
            f.write(host + '\n')
    except IOError:
        pass

NAK_REASON = {
    0x01: 'checksum',
    0x02: 'framing or protocol version',
    0x03: 'unknown or reserved record type',
    0x04: 'size',
    0x05: 'busy - the disk loader has the bank',
    0x06: 'bank full',
    0x07: 'the engine refused the record',
    0x08: 'record count at DEVICE END',
    0x09: 'no transaction open',
}

# NAKs that end the TRANSACTION rather than one record.  Everything after
# one of these is futile, so the send stops instead of emptying the rest of
# the file into a synth that is refusing all of it.
NAK_FATAL = {
    0x05: 'the disk loader has the bank - F1 was pressed, or a load is '
          'still running',
    0x06: 'the bank is full',
    0x09: 'the transaction was aborted at the synth',
}

CMD_NAME = {
    0x01: 'IDENT', 0x10: 'DEVICE BEGIN', 0x11: 'REC OPEN',
    0x12: 'REC DATA', 0x13: 'REC CLOSE', 0x14: 'DEVICE END',
    0x15: 'EDIT BEGIN', 0x16: 'DEVICE ABORT',
}


# ---------------------------------------------------------------- discovery
def dns_name(text):
    out = bytearray()
    for label in text.split('.'):
        out.append(len(label))
        out += label.encode('ascii')
    out.append(0)
    return bytes(out)


def dns_read(d, i, seen=None):
    """A name, following compression pointers, as dotted text."""
    seen = seen or set()
    parts = []
    while True:
        if i >= len(d):
            raise ValueError('name runs off the end')
        n = d[i]
        if n == 0:
            return '.'.join(parts), i + 1
        if n & 0xC0 == 0xC0:
            ptr = ((n & 0x3F) << 8) | d[i + 1]
            if ptr in seen or ptr >= len(d):
                raise ValueError('bad compression pointer')
            seen.add(ptr)
            tail, _ = dns_read(d, ptr, seen)
            parts.append(tail)
            return '.'.join(parts), i + 2
        parts.append(d[i + 1:i + 1 + n].decode('ascii', 'replace'))
        i += 1 + n


def dns_records(d):
    qd, an, ns, ar = struct.unpack('>HHHH', d[4:12])
    i = 12
    for _ in range(qd):
        _, i = dns_read(d, i)
        i += 4
    out = []
    for _ in range(an + ns + ar):
        nm, i = dns_read(d, i)
        t, cls, ttl, rdl = struct.unpack('>HHIH', d[i:i + 10])
        i += 10
        out.append((nm, t, d[i:i + rdl], i))
        i += rdl
    return out


def local_addrs():
    """Every IPv4 address this machine has, best effort.

    There is no dependency-free way to enumerate interfaces properly, but
    the addresses are enough: setting IP_MULTICAST_IF to one of them is
    what picks the interface a query leaves by.
    """
    out = []
    try:
        _, _, addrs = socket.gethostbyname_ex(socket.gethostname())
        out += addrs
    except OSError:
        pass
    # A connect() on a datagram socket sets a route without sending
    # anything, which reveals the address the default route would use.
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(('8.8.8.8', 53))
        out.append(s.getsockname()[0])
        s.close()
    except OSError:
        pass
    seen, uniq = set(), []
    for a in out:
        if a not in seen and not a.startswith('127.'):
            seen.add(a)
            uniq.append(a)
    return uniq


def browse(seconds=2.0, verbose=False, iface=None):
    """Every AppleMIDI service that answers, as {name: (host, ip, port)}.

    The question asks for a unicast answer, so this needs no group
    membership and no privileged port - which is the difference between
    working on a Windows box with Bonjour installed and not.
    """
    q = (struct.pack('>HHHHHH', 0, 0, 1, 0, 0, 0)
         + dns_name(MDNS_SVC)
         + struct.pack('>HH', 12, 0x8001))     # PTR, IN, unicast reply wanted

    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    try:
        s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 255)
    except OSError:
        pass
    s.bind(('', 0))

    # Out of every interface, because a multicast datagram leaves by only
    # one and the routing table's choice is very often a virtual adapter
    # rather than the link the synth is on.
    ifaces = [iface] if iface else local_addrs()
    sent = 0
    for addr in ifaces:
        try:
            s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF,
                         socket.inet_aton(addr))
        except OSError:
            continue
        try:
            s.sendto(q, (MDNS_GROUP, MDNS_PORT))
            sent += 1
            if verbose:
                print('  asked via %s' % addr)
        except OSError as e:
            if verbose:
                print('  %s: %s' % (addr, e))
    if not sent:
        s.sendto(q, (MDNS_GROUP, MDNS_PORT))

    found, srv, addr, deadline = {}, {}, {}, time.time() + seconds
    while time.time() < deadline:
        s.settimeout(max(0.05, deadline - time.time()))
        try:
            d, who = s.recvfrom(4096)
        except socket.timeout:
            break
        try:
            recs = dns_records(d)
        except Exception:
            continue
        if verbose:
            print('  %d bytes from %s' % (len(d), who[0]))
        for nm, t, rd, at in recs:
            try:
                if t == 12 and nm.lower() == MDNS_SVC:
                    inst, _ = dns_read(d, at)
                    found.setdefault(inst, None)
                elif t == 33:
                    _, _, port = struct.unpack('>HHH', rd[:6])
                    target, _ = dns_read(d, at + 6)
                    srv[nm] = (target, port)
                elif t == 1 and len(rd) == 4:
                    addr[nm.lower()] = '.'.join(str(b) for b in rd)
            except Exception:
                continue
        # The address the answer came FROM is as good as an A record, and
        # arrives even when the responder left one out.
        for nm in found:
            found[nm] = found[nm] or who[0]

    out = {}
    for inst in found:
        host, port = srv.get(inst, ('', APPLE_CTRL))
        ip = addr.get(host.lower()) or found[inst]
        out[inst] = (host, ip, port)
    return out


def short(inst):
    """The instance name without the service tacked on the end."""
    tail = '.' + MDNS_SVC
    return inst[:-len(tail)] if inst.lower().endswith(tail) else inst


# ------------------------------------------------------------------ session
def ck_payload(ssrc, count, ts1=0, ts2=0, ts3=0):
    return (b'\xff\xffCK' + struct.pack('>I', ssrc)
            + bytes([count, 0, 0, 0])
            + struct.pack('>QQQ', ts1, ts2, ts3))


def invitation(token, ssrc, name):
    return (b'\xff\xffIN' + struct.pack('>III', 2, token, ssrc)
            + name.encode('ascii') + b'\x00')


def parse_session(d):
    """(command, token, ssrc, name) for an FF FF message, else None."""
    if len(d) < 4 or d[0:2] != b'\xff\xff':
        return None
    cmd = d[2:4].decode('ascii', 'replace')
    if cmd in ('OK', 'NO', 'IN', 'BY') and len(d) >= 16:
        _, token, ssrc = struct.unpack('>III', d[4:16])
        name = d[16:].split(b'\x00')[0].decode('ascii', 'replace')
        return cmd, token, ssrc, name
    return cmd, None, None, None


class Session(object):
    def __init__(self, host, verbose=False):
        self.host = host
        self.verbose = verbose
        self.ssrc = random.getrandbits(31) | 1
        self.token = random.getrandbits(31) | 1
        self.seq = random.getrandbits(15) | 1
        self.peer_ssrc = None
        self.peer_name = '?'
        self.t0 = time.time()

        # Two consecutive local ports, as the convention wants.  Delia
        # answers to whatever port a datagram came FROM, so this is manners
        # rather than necessity.
        self.ctrl = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.data = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        for base in range(50004, 50100, 2):
            try:
                self.ctrl.bind(('', base))
                self.data.bind(('', base + 1))
                break
            except OSError:
                self.ctrl.close()
                self.data.close()
                self.ctrl = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                self.data = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        else:
            raise SystemExit('no free local port pair')

    def timestamp(self):
        """Our clock in the hundred microsecond units AppleMIDI counts in."""
        return int((time.time() - self.t0) * 10000) & 0xFFFFFFFF

    def _handshake(self, sock, port, what):
        sock.settimeout(1.0)
        for attempt in range(5):
            sock.sendto(invitation(self.token, self.ssrc, 'PC'),
                        (self.host, port))
            try:
                d, _ = sock.recvfrom(2048)
            except socket.timeout:
                continue
            got = parse_session(d)
            if not got:
                continue
            cmd, _, ssrc, name = got
            if cmd == 'OK':
                self.peer_ssrc = ssrc
                self.peer_name = name or '?'
                print('  %-5s invited, %s answered' % (what, name or '?'))
                return True
            if cmd == 'NO':
                raise SystemExit('  %s refused the invitation' % what)
        return False

    def open(self):
        print('opening a session with %s' % self.host)
        if not self._handshake(self.ctrl, APPLE_CTRL, 'ctrl'):
            raise SystemExit('  no answer on %d - is Delia running, and is '
                             'the address right?' % APPLE_CTRL)
        if not self._handshake(self.data, APPLE_DATA, 'data'):
            raise SystemExit('  control port answered but %d did not'
                             % APPLE_DATA)

        # One clock sync, because that is the thing that proves the session
        # is really up rather than merely accepted.
        self.data.settimeout(1.0)
        self.data.sendto(ck_payload(self.ssrc, 0, self.timestamp()),
                         (self.host, APPLE_DATA))
        try:
            d, _ = self.data.recvfrom(2048)
            if d[0:4] == b'\xff\xffCK':
                print('  clock sync answered - the session is up')
        except socket.timeout:
            print('  WARNING: no clock sync answer.  The session will drop.')

    def close(self):
        """Only when asked - see the note at the top about the shared state."""
        for sock, port in ((self.data, APPLE_DATA), (self.ctrl, APPLE_CTRL)):
            sock.sendto(b'\xff\xffBY'
                        + struct.pack('>III', 2, self.token, self.ssrc),
                        (self.host, port))

    # -------------------------------------------------------------- RTP-MIDI
    def send_midi(self, midi):
        """One RTP-MIDI packet carrying `midi` as its whole command list."""
        self.seq = (self.seq + 1) & 0xFFFF
        hdr = struct.pack('>BBHII', 0x80, 0x61, self.seq,
                          self.timestamp(), self.ssrc)
        n = len(midi)
        # Long form length always: one byte more, nothing to think about.
        cmd = bytes([0x80 | ((n >> 8) & 0x0F), n & 0xFF])
        self.data.sendto(hdr + cmd + midi, (self.host, APPLE_DATA))

    def recv_midi(self, timeout):
        """The MIDI command list out of the next data packet, or None."""
        self.data.settimeout(timeout)
        try:
            d, _ = self.data.recvfrom(2048)
        except socket.timeout:
            return None
        if len(d) < 13 or d[0] != 0x80:
            return None
        if d[1] & 0x7F != 97:
            return None
        h = d[12]
        if h & 0x80:
            if len(d) < 14:
                return None
            n = ((h & 0x0F) << 8) | d[13]
            body = d[14:14 + n]
        else:
            n = h & 0x0F
            body = d[13:13 + n]
        return body


# --------------------------------------------------------------- the replies
def parse_reply(midi):
    """(kind, cmd, offset, reason) out of one of Delia's SysEx answers."""
    i = midi.find(b'\xf0')
    if i < 0:
        return None
    j = midi.find(b'\xf7', i)
    if j < 0:
        return None
    m = midi[i:j + 1]
    if len(m) < 7 or m[1] != 0x7D or m[2] != 0x44:
        return None
    body = m[4:-1]
    if sum(body) & 0x7F:
        return ('BADSUM', None, None, None)
    cmd, pay = body[0], body[1:-1]
    if cmd in (0x7E, 0x7F) and len(pay) >= 4:
        off = (pay[1] << 14) | (pay[2] << 7) | pay[3]
        why = pay[4] if cmd == 0x7F and len(pay) >= 5 else None
        return ('ACK' if cmd == 0x7E else 'NAK', pay[0], off, why)
    return ('OTHER', cmd, None, None)


def split_syx(raw):
    out, i = [], 0
    while True:
        a = raw.find(b'\xf0', i)
        if a < 0:
            return out
        b = raw.find(b'\xf7', a)
        if b < 0:
            return out
        out.append(raw[a:b + 1])
        i = b + 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('args', nargs='*', metavar='[HOST] SYX',
                    help="the .syx to send, and Delia's address if it is "
                         'not the one that worked last time')
    ap.add_argument('--list', action='store_true',
                    help='find every synth on the network and print it')
    ap.add_argument('--name', metavar='NAME',
                    help='find one by name rather than by address, e.g. '
                         'DELIA-3F2A.  With no --name and no address, one '
                         'that answers on its own is used.')
    ap.add_argument('--iface', metavar='ADDR',
                    help='ask only via this local address.  Normally every '
                         'one is tried, which is what gets past a machine '
                         'whose default route is a virtual adapter.')
    ap.add_argument('--delay', type=float, default=5.0,
                    help='milliseconds between messages, default 5')
    ap.add_argument('--timeout', type=float, default=1.0,
                    help='seconds to wait for an ACK, default 1')
    ap.add_argument('--retry', type=int, default=3,
                    help='attempts per message, default 3')
    ap.add_argument('--no-ack', action='store_true',
                    help='do not wait for replies - what the .mid route '
                         'does, and worth trying once to see the difference')
    ap.add_argument('--bye', action='store_true',
                    help='end the session on the way out.  Off by default: '
                         'Delia holds one session state between all its '
                         'senders, so saying goodbye here would put its '
                         'screen back to IDLE while rtpMIDI still thought '
                         'it was connected.')
    ap.add_argument('--verbose', action='store_true')
    a = ap.parse_args()

    if a.list:
        print('looking for %s ...' % MDNS_SVC)
        seen = browse(verbose=a.verbose, iface=a.iface)
        if not seen:
            print('nothing answered.\n'
                  'Multicast is blocked on some networks and by some '
                  'wireless access points;\ngive the address instead and it '
                  'will be remembered.')
            return 1
        for inst in sorted(seen):
            host, ip, port = seen[inst]
            print('  %-14s %-16s port %d   %s'
                  % (short(inst), ip or '?', port, host))
        return 0

    if len(a.args) == 2:
        host, syx = a.args
    elif len(a.args) == 1:
        syx, host = a.args[0], None

        if a.name:
            seen = browse(iface=a.iface)
            for inst in seen:
                if short(inst).lower() == a.name.lower():
                    host = seen[inst][1]
                    print('found %s at %s' % (a.name, host))
                    break
            if not host:
                raise SystemExit('no answer from %s.  --list shows what is '
                                 'out there.' % a.name)
        else:
            host = remembered()

        if not host:
            seen = browse(iface=a.iface)
            if len(seen) == 1:
                inst = list(seen)[0]
                host = seen[inst][1]
                print('found %s at %s' % (short(inst), host))
            elif seen:
                raise SystemExit(
                    'more than one answered - say which with --name:\n'
                    + '\n'.join('  %s' % short(i) for i in sorted(seen)))

        if not host:
            raise SystemExit('no address given, none remembered, and nothing '
                             'answered.\nSay it once and it will be kept:\n'
                             '  python tools/deliasend.py <address> %s' % syx)
    else:
        raise SystemExit('give a .syx, and an address or --name the first '
                         'time')

    raw = open(syx, 'rb').read()
    msgs = split_syx(raw)
    if not msgs:
        raise SystemExit('%s has no system exclusive in it' % syx)

    print('%s: %d bytes, %d messages, largest %d'
          % (os.path.basename(syx), len(raw), len(msgs),
             max(len(m) for m in msgs)))

    s = Session(host, a.verbose)
    s.open()
    remember(host)
    print()

    naks, lost, t0 = [], 0, time.time()
    stopped = None

    for n, m in enumerate(msgs):
        cmd = m[4] if len(m) > 4 else 0
        label = CMD_NAME.get(cmd, '?%02X' % cmd)

        for attempt in range(a.retry):
            s.send_midi(m)

            if a.no_ack:
                time.sleep(a.delay / 1000.0)
                break

            body = s.recv_midi(a.timeout)
            got = parse_reply(body) if body else None

            if got is None:
                if attempt == a.retry - 1:
                    lost += 1
                    print('  %4d/%d  %-13s NO REPLY after %d attempts'
                          % (n + 1, len(msgs), label, a.retry))
                continue

            kind, echo, off, why = got
            if kind == 'ACK':
                if a.verbose:
                    print('  %4d/%d  %-13s ack' % (n + 1, len(msgs), label))
                break
            if kind == 'NAK':
                naks.append((label, off, why))
                print('  %4d/%d  %-13s NAK  %s'
                      % (n + 1, len(msgs), label,
                         NAK_REASON.get(why, 'reason $%02X' % (why or 0))))
                if why in NAK_FATAL:
                    stopped = (n, why)
                break
            print('  %4d/%d  %-13s odd reply: %s'
                  % (n + 1, len(msgs), label, kind))
            break

        if a.delay and not a.no_ack:
            time.sleep(a.delay / 1000.0)

        if not a.verbose and (n + 1) % 50 == 0:
            sys.stdout.write('  %d/%d\r' % (n + 1, len(msgs)))
            sys.stdout.flush()

        if stopped:
            break

    dt = time.time() - t0

    if stopped:
        n, why = stopped
        print('\nSTOPPED at message %d of %d - %s.'
              % (n + 1, len(msgs), NAK_FATAL[why]))
        print('%d message(s) not sent.  Nothing after that NAK could have'
              % (len(msgs) - n - 1))
        print('landed, so there was no point sending them.')
        print()
        print('The synth is left NOT READY.  Send the file again once it is'
              ' idle.')
        print('%d messages in %.1fs' % (n + 1, dt))
    else:
        print('\n%d messages in %.1fs' % (len(msgs), dt))
    if lost:
        print('%d with no reply at all' % lost)
    if naks:
        print('%d NAK:' % len(naks))
        for label, off, why in naks[:20]:
            print('  %-13s offset %-6s %s'
                  % (label, off, NAK_REASON.get(why, '$%02X' % (why or 0))))
    if not naks and not lost:
        print('every message acknowledged - the device is loaded')

    if a.bye:
        s.close()


if __name__ == '__main__':
    main()
