"""SPDX-License-Identifier: MIT
Copyright (c) 2026 Daniel England (M3wP)

Free for anything, including commercial use, provided the notice stays
attached.  See LICENSE.
"""
"""Build an MDTF file for tony to load.

Replaces mdtflinkcli, and the reason is not that Pascal is inconvenient.  That
tool takes each block's destination from the first FOUR BYTES OF THE INPUT
FILE, so a block always lands where it was linked.  benito.bin is linked at
$2000 and has to be placed at $012000, and there is no way to say that.

Here the destination is an argument, so link address and load address are
finally two different things.

    python tools/mkmdtf.py -o obj/george.mdt --intent george \\
        --buffer E800 \\
        --block obj/benito.bin@012000 \\
        --block test/demo1.mma@020000

    python tools/mkmdtf.py --list obj/george.mdt

THE FORMAT, so the two ends can be checked against each other:

    every block   magic[4] size:u32 version:u16 intent[16] local:u16   28 bytes
    MDTF header   + format:u8 addrLoadBuffer:u32                       33
    BLKM          + addrDestination:u32, then the data                 32

`size` counts from `version` onward, payload included - it is the block's
total length less the 8 bytes of magic and size themselves.  The header's
size covers the WHOLE FILE the same way, which is what lets tony count down
to the end instead of asking the file system.  Get that wrong in either
direction and tony reads somebody's payload as a block header.
"""

import argparse
import os
import struct
import sys


MAGIC_HDR = b'MDTF'
MAGIC_BLKM = b'BLKM'
MAGIC_SEGM = b'SEGM'

VERSION = 0x0100

SZ_BLOCK = 28
SZ_HEADER = 33
SZ_BLKM = 32

#	What size does not count: magic and the size field itself.
SZ_UNCOUNTED = 8

#	28 bit address space.  Anything above this cannot be expressed by the
#	DMA's megabyte register and four bit bank nibble.
ADDR_MAX = 0x0FFFFFFF


def _block(magic, version, intent, local, tail, data):
	"""One block, with size filled in the way the reader expects."""
	size = SZ_BLOCK + len(tail) + len(data) - SZ_UNCOUNTED
	return (magic
			+ struct.pack('<IH', size, version)
			+ intent
			+ struct.pack('<H', local)
			+ tail
			+ data)


def _intent(s):
	"""16 bytes, NUL padded, which is what a Pascal char array assignment
	produces and therefore what existing files contain."""
	b = s.encode('ascii', 'strict')[:16]
	return b + b'\x00' * (16 - len(b))


def _addr(s):
	"""A 28 bit address, written in hex with or without a leading $."""
	t = s.strip()
	if t.startswith('$'):
		t = t[1:]
	elif t[:2].lower() == '0x':
		t = t[2:]

	try:
		v = int(t, 16)
	except ValueError:
		raise argparse.ArgumentTypeError('%r is not a hex address' % s)

	if not 0 <= v <= ADDR_MAX:
		raise argparse.ArgumentTypeError(
				'%s is outside the 28 bit address space' % s)
	return v


def _spec(s):
	"""file@address, the destination being where it LOADS and having nothing
	to do with where it was linked."""
	if '@' not in s:
		raise argparse.ArgumentTypeError(
				'%r is not file@address - the destination is not optional, '
				'because guessing it from the file is the bug this tool '
				'exists to fix' % s)
	path, _, addr = s.rpartition('@')
	return path, _addr(addr)


def build(out, intent, buffer, blocks, verbose=True):
	parts = []

	for path, dest in blocks:
		with open(path, 'rb') as f:
			data = f.read()

		if not data:
			raise SystemExit('%s is empty' % path)

#		tony walks the payload with a 16 bit counter.
		if len(data) > 0xFFFF:
			raise SystemExit(
					'%s is %d bytes; a block move tops out at %d'
					% (path, len(data), 0xFFFF))

		if dest + len(data) - 1 > ADDR_MAX:
			raise SystemExit(
					'%s at $%07X would run past the 28 bit address space'
					% (path, dest))

		parts.append(_block(MAGIC_BLKM, VERSION,
#				The Pascal writer puts spaces in a child's intent rather
#				than the file's, and tony does not read it either way.
				b' ' * 16, 0,
				struct.pack('<I', dest), data))

		if verbose:
			print('  %-28s $%07X - $%07X  %6d bytes'
					% (os.path.basename(path), dest,
						dest + len(data) - 1, len(data)))

	head = _block(MAGIC_HDR, VERSION, _intent(intent), 0,
			struct.pack('<BI', 0, buffer), b'')

#	The header's size spans everything, so it can only be written once the
#	rest exists.
	total = len(head) + sum(len(p) for p in parts)
	head = (head[:4] + struct.pack('<I', total - SZ_UNCOUNTED) + head[8:])

	with open(out, 'wb') as f:
		f.write(head)
		for p in parts:
			f.write(p)

	if verbose:
		print('  %-28s staging buffer $%07X' % ('', buffer))
		print('%s  %d bytes, %d block(s)' % (out, total, len(parts)))

	return total


def dump(path):
	"""Read a file back the way tony does, so a bad size shows up here rather
	than as a machine that loads nothing and says it worked."""
	raw = open(path, 'rb').read()
	print('%s, %d bytes' % (path, len(raw)))

	if len(raw) < SZ_HEADER:
		raise SystemExit('shorter than a header')

	magic = raw[0:4]
	size, version = struct.unpack('<IH', raw[4:10])
	intent = raw[10:26].rstrip(b'\x00 ').decode('ascii', 'replace')
	fmt, buffer = struct.unpack('<BI', raw[SZ_BLOCK:SZ_HEADER])

	print('  %s  version $%04X  intent %r  format %d  buffer $%07X'
			% (magic.decode('ascii', 'replace'), version, intent, fmt, buffer))

	if magic != MAGIC_HDR:
		raise SystemExit('not an MDTF file')

	if size + SZ_UNCOUNTED != len(raw):
		raise SystemExit('header says %d bytes, file is %d'
				% (size + SZ_UNCOUNTED, len(raw)))

#	This is tony's own arithmetic, run here so a mismatch is caught on the
#	desk rather than on the machine.
	left = size - (SZ_HEADER - SZ_UNCOUNTED)
	at = SZ_HEADER

	while left > 0:
		if at + SZ_BLOCK > len(raw):
			raise SystemExit('a block header runs off the end at %d' % at)

		bmagic = raw[at:at + 4]
		bsize, bversion = struct.unpack('<IH', raw[at + 4:at + 10])

		if bmagic == MAGIC_BLKM:
			dest, = struct.unpack('<I', raw[at + SZ_BLOCK:at + SZ_BLKM])
			data = bsize - (SZ_BLKM - SZ_UNCOUNTED)
			print('  BLKM  $%07X - $%07X  %6d bytes'
					% (dest, dest + data - 1, data))
		elif bmagic == MAGIC_SEGM:
			print('  SEGM  %d bytes of payload' % (bsize - 20))
		else:
			print('  %s  %d bytes of payload, tony would skip it'
					% (bmagic.decode('ascii', 'replace'), bsize - 20))

		if bversion != VERSION:
			raise SystemExit('block version $%04X, tony wants $%04X'
					% (bversion, VERSION))

		step = bsize + SZ_UNCOUNTED
		at += step
		left -= step

	if left != 0:
		raise SystemExit('the block sizes overshoot the file by %d' % -left)

	if at != len(raw):
		raise SystemExit('%d bytes left over' % (len(raw) - at))

	print('  ends exactly on the last block')


def main(argv=None):
	ap = argparse.ArgumentParser(
			description='Build an MDTF file for tony.')

	ap.add_argument('--list', metavar='FILE',
			help='read a file back instead of writing one')
	ap.add_argument('-o', '--output', metavar='FILE')
	ap.add_argument('-i', '--intent', default='', metavar='NAME',
			help='up to 16 characters, stamped in the header')
	ap.add_argument('-b', '--buffer', type=_addr, default='E800',
			metavar='ADDR',
			help='1K staging buffer the CPU can address (hex, default E800)')
	ap.add_argument('--block', type=_spec, action='append', default=[],
			metavar='FILE@ADDR',
			help='a file and the 28 bit address it loads at (hex)')

	args = ap.parse_args(argv)

	if args.list:
		dump(args.list)
		return 0

	if not args.output:
		ap.error('-o is required')
	if not args.block:
		ap.error('at least one --block is required')

	build(args.output, args.intent, args.buffer, args.block)
	return 0


if __name__ == '__main__':
	sys.exit(main())
