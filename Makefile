#===========================================================
# Rene  - MIDI file player for the MEGA65
# Delia - live network MIDI synthesizer, over AppleMIDI
#
# Two programs, one engine.  Everything below benito.s is
# shared; rene.s adds the MIDI file reader and delia.s adds
# the network.
#===========================================================

CC65BIN = C:/cc65/bin
AS      = $(CC65BIN)/ca65
LD      = $(CC65BIN)/cl65

# ld65 direct for the blob and for george.  Neither wants a C runtime,
# and the blob has no load address to prepend.
LDBIN   = $(CC65BIN)/ld65

# src/m65.cfg, rather than none.cfg with __STACKSTART__ moved from the
# command line.  That -D was a workaround for not owning the
# configuration - it made the ceiling a property of two cc65 symbols
# instead of a fact about the machine, and it stopped 4K short: the
# limit is the I/O page at $D000, not $C000.
LDFLAGS = -t none -C $(SRCDIR)/m65.cfg

# What turns a $0801 C64 mode image into something BASIC 65 can RUN.
# Placement and re-entry are exomizer's; the assembled binary is the
# same one either way.
EXOMIZER = C:/TOOLS/exomizer/win32/exomizer.exe

# sfx 0x080d is `bootstrap:`, which both programs already assert sits
# there.  -t 65 is the C65 target.  The $$ is one dollar after make has
# read it.
EXOFLAGS = sfx 0x080d -n -t 65 -Di_ram_enter=$$85 -Di_ram_exit=0

SRCDIR  = src
OBJDIR  = obj

TARGET  = $(OBJDIR)/rene.prg
OBJECT  = $(OBJDIR)/rene.o

# rene.s pulls every other module in with .include, so the whole
# synth is one translation unit.  They are all dependencies of
# the single object file.
SOURCES = \
	$(SRCDIR)/rene.s \
	$(SRCDIR)/austin.s \
	$(SRCDIR)/felicity.s \
	$(SRCDIR)/gerald.s \
	$(SRCDIR)/sandy.s \
	$(SRCDIR)/amy.s \
	$(SRCDIR)/robbie.s \
	$(SRCDIR)/herbie.s \
	$(SRCDIR)/benito.s \
	$(SRCDIR)/basil.s \
	$(SRCDIR)/quincy.s \
	$(SRCDIR)/munch.s \
	$(SRCDIR)/bigglesworth.s \
	$(SRCDIR)/minime.s

TARGETD = $(OBJDIR)/delia.prg
OBJECTD = $(OBJDIR)/delia.o

# Same shared modules, less the MIDI file reader, plus the
# network stack.
SOURCESD = \
	$(SRCDIR)/delia.s \
	$(SRCDIR)/austin.s \
	$(SRCDIR)/felicity.s \
	$(SRCDIR)/sandy.s \
	$(SRCDIR)/amy.s \
	$(SRCDIR)/robbie.s \
	$(SRCDIR)/herbie.s \
	$(SRCDIR)/nigel.s \
	$(SRCDIR)/mustafa.s \
	$(SRCDIR)/foxxy.s \
	$(SRCDIR)/scott.s \
	$(SRCDIR)/frau.s \
	$(SRCDIR)/benito.s \
	$(SRCDIR)/basil.s \
	$(SRCDIR)/quincy.s \
	$(SRCDIR)/munch.s \
	$(SRCDIR)/bigglesworth.s \
	$(SRCDIR)/minime.s

all: $(TARGET) $(TARGETD)

rene: $(TARGET)

delia: $(TARGETD)

# Assembled from inside src so .include resolves without -I
$(OBJECT): $(SOURCES)
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(OBJECT) rene.s

# -Ln writes a VICE style label file beside the program.  It is what
# lets something outside the machine find an address without having a
# number copied into it by hand - see valRenKeyIn in austin.s.
$(TARGET): $(OBJECT) $(SRCDIR)/m65.cfg
	$(LD) $(LDFLAGS) -Wl -Ln,$(OBJDIR)/rene.lbl -o $(TARGET) $(OBJECT)

$(OBJECTD): $(SOURCESD)
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(OBJECTD) delia.s

$(TARGETD): $(OBJECTD) $(SRCDIR)/m65.cfg
	$(LD) $(LDFLAGS) -Wl -Ln,$(OBJDIR)/delia.lbl -o $(TARGETD) $(OBJECTD)

#-----------------------------------------------------------
# benito.bin and george - the engine as a blob, and the
# smallest thing that embeds it
#-----------------------------------------------------------
#
# benito.bin is the engine with no program around it, linked at
# $2000 with a sixteen slot jump table at its first byte.  An
# embedder places it there, includes src/benito.inc for the
# addresses, and never needs a symbol table.
#
# george is the worked example.  It is NOT part of `make all` -
# rene and delia are the products - but an example that compiles
# cannot go stale the way prose does, so it is built the same way
# everything else is.

BLOB      = $(OBJDIR)/benito.bin
BLOBOBJ   = $(OBJDIR)/benitolib.o
GEORGE    = $(OBJDIR)/george.prg
GEORGEOBJ = $(OBJDIR)/george.o
GEORGEMDT = $(OBJDIR)/george.mdt
SHIM      = $(OBJDIR)/phyllis.bin
SHIMOBJ   = $(OBJDIR)/phyllis.o

# Where tony puts the engine.  Out of the CPU's reach entirely -
# phyllis MAPs it over $2000 for the length of a call and takes it
# away again.  Must agree with VAL_GEO_ENGINE in george.s.
GEORGEENG = 012000

# And the shim, which is resident and never mapped.  Top of bank 0,
# under the CPU vectors at $FFFA.  Must agree with PHY_BASE.
GEORGESHIM = 00FC00

# 1K staging buffer tony reads through.  RAM once george has BASIC
# and the KERNAL out of the map, and clear of the rings in bank 1.
GEORGEBUF = E800

BLOBSRC = \
	$(SRCDIR)/benitolib.s \
	$(SRCDIR)/austin.s \
	$(SRCDIR)/benito.s \
	$(SRCDIR)/sandy.s \
	$(SRCDIR)/amy.s \
	$(SRCDIR)/robbie.s \
	$(SRCDIR)/herbie.s \
	$(SRCDIR)/munch.s \
	$(SRCDIR)/felicity.s \
	$(SRCDIR)/gerald.s \
	$(SRCDIR)/evette.s

blob: $(BLOB)

shim: $(SHIM)

$(SHIMOBJ): $(SRCDIR)/phyllis.s $(SRCDIR)/phyllis.inc $(SRCDIR)/benito.inc
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(SHIMOBJ) phyllis.s

$(SHIM): $(SHIMOBJ) $(SRCDIR)/phyllis.cfg
	$(LDBIN) -C $(SRCDIR)/phyllis.cfg -o $(SHIM) $(SHIMOBJ)

george: $(GEORGE) $(GEORGEMDT)

$(BLOBOBJ): $(BLOBSRC)
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(BLOBOBJ) benitolib.s

$(BLOB): $(BLOBOBJ) $(SRCDIR)/benitolib.cfg
	$(LDBIN) -C $(SRCDIR)/benitolib.cfg -o $(BLOB) $(BLOBOBJ)

# The blob is NOT a source of the .prg any more - george loads it.
# tony and bigglesworth are, because they are linked in.
$(GEORGEOBJ): $(SRCDIR)/george.s $(SRCDIR)/benito.inc \
		$(SRCDIR)/phyllis.inc $(SRCDIR)/tony.s $(SRCDIR)/bigglesworth.s
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(GEORGEOBJ) george.s

$(GEORGE): $(GEORGEOBJ) $(SRCDIR)/george.cfg
	$(LDBIN) -C $(SRCDIR)/george.cfg -o $(GEORGE) $(GEORGEOBJ)

# What george actually loads.  Put this on the SD card as
# GEORGE.MDT - three characters, because the hypervisor's directory
# record is 8.3 and a longer extension does not survive it.
# The shim goes FIRST, so that if a load is ever cut short the thing
# that arrived is the resident half rather than an engine with no way
# to reach it.
$(GEORGEMDT): $(BLOB) $(SHIM) tools/mkmdtf.py
	@mkdir -p $(OBJDIR)
	python tools/mkmdtf.py -o $(GEORGEMDT) --intent george \
		--buffer $(GEORGEBUF) \
		--block $(SHIM)@$(GEORGESHIM) \
		--block $(BLOB)@$(GEORGEENG)


#-----------------------------------------------------------
# billy - the shim for BASIC 65, and the disk that tests it
#-----------------------------------------------------------
#
# Billy is resident at $1600 and maps the blob in from bank 4.
# billy.d81 carries both and the tests in test/, tokenised:
#
#	DLOAD "BILLY1"			notes from BASIC
#	DLOAD "BILLY2"			a song into attic
#	DLOAD "BILLY3"			the song played, and fireworks
#	DLOAD "BILLY4"			another, and two fires
#
# BILLY2 and BILLY3 read SONG, a SEQ file - BILLYSONG, if it exists;
# BILLY4 reads BLADE - BILLYBLADE - and CITY, its 80x25 screen and
# then its colours.  The covers are not in the repository, so
# without one the disk is built without it.
#
# bas65.py reads BASIC 65's keyword table from the ROM source,
# which is not ours to copy - MEGAROM is where it is checked out.

BILLY     = $(OBJDIR)/billy.prg
BILLYOBJ  = $(OBJDIR)/billy.o
BLOBPRG   = $(OBJDIR)/benito.prg
BILLYTEST = $(OBJDIR)/billy1.prg $(OBJDIR)/billy2.prg $(OBJDIR)/billy3.prg \
	$(OBJDIR)/billy4.prg
BILLYD81  = $(OBJDIR)/billy.d81
BILLYSONG = test/_covers/macarena/macarena.mma
BILLYBLADE = test/_covers/BladeRunner/BladeRunner.mma
BILLYCITY = test/_covers/BladeRunner/city.prg
CC1541    = C:/TOOLS/cc1541.exe
MEGAROM   = C:/Projects/_M65/mega65-rom

billy: $(BILLYD81)

$(BILLYOBJ): $(SRCDIR)/billy.s $(SRCDIR)/billy.inc $(SRCDIR)/benito.inc
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(BILLYOBJ) billy.s

$(BILLY): $(BILLYOBJ) $(SRCDIR)/billy.cfg
	$(LDBIN) -C $(SRCDIR)/billy.cfg -o $(BILLY) $(BILLYOBJ)

# Billy maps three 8K blocks at most: BASIC 65's ROM is MAPHI's.
$(BLOBPRG): $(BLOB) tools/mkprg.py
	python -c "import os,sys; n=os.path.getsize(sys.argv[1]); sys.exit(n > 24576 and 'billy maps 24576 bytes and benito.bin is %d' % n)" $(BLOB)
	python tools/mkprg.py $(BLOB) 2000 -o $(BLOBPRG)

$(OBJDIR)/billy%.prg: test/billy%.bas tools/bas65.py
	@mkdir -p $(OBJDIR)
	python tools/bas65.py $< -o $@ --rom $(MEGAROM)

# cc1541 adds to an image that exists, so start from nothing.  Lower
# case here is unshifted PETSCII on the disk, which is what BASIC
# types as BILLY.
$(BILLYD81): $(BILLY) $(BLOBPRG) $(BILLYTEST) $(wildcard $(BILLYSONG)) \
		$(wildcard $(BILLYBLADE)) $(wildcard $(BILLYCITY))
	rm -f $(BILLYD81)
	$(CC1541) -n "billy test" -i "b1" \
		-f "billy" -w $(BILLY) \
		-f "benito" -w $(BLOBPRG) \
		-f "billy1" -w $(OBJDIR)/billy1.prg \
		-f "billy2" -w $(OBJDIR)/billy2.prg \
		-f "billy3" -w $(OBJDIR)/billy3.prg \
		-f "billy4" -w $(OBJDIR)/billy4.prg \
		$(if $(wildcard $(BILLYSONG)),-f "song" -T SEQ -w $(BILLYSONG)) \
		$(if $(wildcard $(BILLYBLADE)),-f "blade" -T SEQ -w $(BILLYBLADE)) \
		$(if $(wildcard $(BILLYCITY)),-f "city" -w $(BILLYCITY)) \
		$(BILLYD81)


#-----------------------------------------------------------
# InsDesigner - the patch bank editor (Lazarus / FPC)
#-----------------------------------------------------------

LAZBUILD = G:/Lazarus/lazbuild.exe
TOOLDIR  = tools/insdesigner
TOOL     = $(TOOLDIR)/InsDesigner.exe

TOOLSRC = $(wildcard $(TOOLDIR)/*.pas) $(wildcard $(TOOLDIR)/*.lfm)

tool: $(TOOL)

$(TOOL): $(TOOLSRC)
	$(LAZBUILD) $(TOOLDIR)/InsDesigner.lpi

# The release builds a tester actually runs.  Same binaries, packed so
# BASIC 65 can load them without a GO64 first.
RELEASE  = $(OBJDIR)/rene65.prg
RELEASED = $(OBJDIR)/delia65.prg

release: $(RELEASE) $(RELEASED)

$(RELEASE): $(TARGET)
	$(EXOMIZER) $(EXOFLAGS) -o $(RELEASE) $(TARGET)

$(RELEASED): $(TARGETD)
	$(EXOMIZER) $(EXOFLAGS) -o $(RELEASED) $(TARGETD)

distro: all release
	python tools/mkdistro.py

# The capability brochure.  doc/brochure.html is the source and the PDF
# lands beside it in doc/, where it is tracked - it is what people are
# pointed at, and a link that needs a build first is not a link.
#
# Do NOT print the published artifact from its own page - it renders
# in an iframe, so the browser prints the host document and the
# brochure's @page rules never apply.
brochure:
	python tools/mkbrochure.py

clean:
	rm -f $(OBJECT) $(TARGET) $(OBJECTD) $(TARGETD)
	rm -f $(RELEASE) $(RELEASED)
	rm -f $(OBJDIR)/rene.lbl $(OBJDIR)/delia.lbl

clean-tool:
	rm -rf $(TOOLDIR)/lib $(TOOL)

.PHONY: all rene delia tool distro brochure clean clean-tool billy
