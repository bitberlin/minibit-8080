ASM     = zmac
ASMFLAGS = -8

.PHONY: all clean

all: counter.cim minibit-mon.cim

%.cim: %.asm
	$(ASM) $(ASMFLAGS) $<
	cp zout/$*.cim $*.cim

clean:
	rm -rf zout
	rm *.cim
