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

$(TARGET): $(OBJECT)
	$(LD) -t none -o $(TARGET) $(OBJECT)

$(OBJECTD): $(SOURCESD)
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(OBJECTD) delia.s

$(TARGETD): $(OBJECTD)
	$(LD) -t none -o $(TARGETD) $(OBJECTD)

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

clean:
	rm -f $(OBJECT) $(TARGET) $(OBJECTD) $(TARGETD)

clean-tool:
	rm -rf $(TOOLDIR)/lib $(TOOL)

.PHONY: all rene delia tool clean clean-tool
