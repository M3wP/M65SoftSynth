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

# none.cfg puts MAIN between the load address and __STACKSTART__ less
# __STACKSIZE__, which defaults to $8000 - $800 and caps a program at
# $6800.  Neither program has a cc65 runtime or a C stack, so that 2K is
# reserved for something that does not exist, and the real ceiling is the
# $C000 the documentation has always claimed.  Both symbols are weak so
# that a program can say so.
LDFLAGS = -t none -Wl -D,__STACKSTART__=0xC000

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
	$(SRCDIR)/sandy.s \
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
$(TARGET): $(OBJECT)
	$(LD) $(LDFLAGS) -Wl -Ln,$(OBJDIR)/rene.lbl -o $(TARGET) $(OBJECT)

$(OBJECTD): $(SOURCESD)
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(OBJECTD) delia.s

$(TARGETD): $(OBJECTD)
	$(LD) $(LDFLAGS) -Wl -Ln,$(OBJDIR)/delia.lbl -o $(TARGETD) $(OBJECTD)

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

distro: all
	python tools/mkdistro.py

# The capability brochure.  doc/brochure.html is the source; the PDF
# in _press/ is generated and gitignored, the same way _distro is.
#
# Do NOT print the published artifact from its own page - it renders
# in an iframe, so the browser prints the host document and the
# brochure's @page rules never apply.
brochure:
	python tools/mkbrochure.py

clean:
	rm -f $(OBJECT) $(TARGET) $(OBJECTD) $(TARGETD)
	rm -f $(OBJDIR)/rene.lbl $(OBJDIR)/delia.lbl

clean-tool:
	rm -rf $(TOOLDIR)/lib $(TOOL)

.PHONY: all rene delia tool distro brochure clean clean-tool
