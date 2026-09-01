#===========================================================
# Rene - MIDI software synthesizer for the MEGA65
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
	$(SRCDIR)/benito.s \
	$(SRCDIR)/basil.s \
	$(SRCDIR)/quincy.s \
	$(SRCDIR)/munch.s \
	$(SRCDIR)/bigglesworth.s \
	$(SRCDIR)/minime.s

all: $(TARGET)

# Assembled from inside src so .include resolves without -I
$(OBJECT): $(SOURCES)
	@mkdir -p $(OBJDIR)
	cd $(SRCDIR) && $(AS) -o ../$(OBJECT) rene.s

$(TARGET): $(OBJECT)
	$(LD) -t none -o $(TARGET) $(OBJECT)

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
	rm -f $(OBJECT) $(TARGET)

clean-tool:
	rm -rf $(TOOLDIR)/lib $(TOOL)

.PHONY: all tool clean clean-tool
