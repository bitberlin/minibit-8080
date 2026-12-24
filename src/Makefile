ASM     = zmac
ASMFLAGS = -8

.PHONY: all clean

all: zout/counter.bin zout/counter.hex

zout/%.bin zout/%.hex: %.asm
	$(ASM) $(ASMFLAGS) $<
	cp zout/$*.cim zout/$*.bin

clean:
	rm -rf zout
