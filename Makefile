PREFIX ?= $(HOME)/.local

.PHONY: build test install uninstall clean

build:
	swift build -c release

test:
	swift test

install: build
	install -d $(PREFIX)/bin
	install -m 0755 .build/release/vision-ocr $(PREFIX)/bin/vision-ocr

uninstall:
	rm -f $(PREFIX)/bin/vision-ocr

clean:
	rm -rf .build
