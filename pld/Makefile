TARGET = minibit-8080

all: $(TARGET).jed

$(TARGET).jed: $(TARGET).pld
	galasm $<

clean:
	rm -f $(TARGET).jed $(TARGET).fus $(TARGET).pin $(TARGET).chp

.PHONY: all clean
