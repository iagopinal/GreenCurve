CC := xcrun clang
CFLAGS := -Os -Wall -Wextra -Werror -mmacosx-version-min=14.0
APP := GreenCurve.app
CONTENTS := $(APP)/Contents
OBJECTS := build/assay.o build/workbook.o build/report.o build/main.o

.PHONY: all run clean
all: build/.signed

build/%.o: src/%.c src/assay.h Makefile
	mkdir -p build
	$(CC) $(CFLAGS) -std=c17 -c $< -o $@

build/%.o: src/%.m src/workbook.h src/report.h src/assay.h Makefile
	mkdir -p build
	$(CC) $(CFLAGS) -fobjc-arc -c $< -o $@

$(CONTENTS)/MacOS/GreenCurve: $(OBJECTS) Makefile
	mkdir -p $(CONTENTS)/MacOS
	$(CC) $(CFLAGS) -Wl,-dead_strip -framework Cocoa -framework UniformTypeIdentifiers $(OBJECTS) -o $@
	strip -x $@

$(CONTENTS)/Info.plist: src/Info.plist
	mkdir -p $(CONTENTS)
	cp $< $@

$(CONTENTS)/Resources/GreenCurve.icns: src/GreenCurve.icns
	mkdir -p $(CONTENTS)/Resources
	cp $< $@

build/.signed: $(CONTENTS)/MacOS/GreenCurve $(CONTENTS)/Info.plist $(CONTENTS)/Resources/GreenCurve.icns
	codesign --force --sign - $(APP)
	touch $(APP) $@

run: all
	open $(APP)

clean:
	rm -rf build $(APP)
