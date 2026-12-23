SWIFTC := xcrun swiftc
SWIFTFLAGS := -O -wmo -swift-version 6 -target arm64-apple-macos26.0 -file-compilation-dir .
SWIFT_SOURCES := $(sort $(wildcard swift/*.swift))
HELPER := helper/macml-helper
TOOLCHAIN := swift/toolchain.txt
SWIFT_FORMAT := xcrun swift-format
BLOOD_SOURCES := $(sort $(wildcard macml/*.blood macml/*/*.blood fm/*.blood examples/*/*.blood tools/*/*.blood))

.PHONY: check typecheck lint test swift-lint helper embed verify-helper

check: typecheck lint swift-lint test

typecheck:
	blood check --all-errors

lint:
	blood lint $(filter-out %/package.blood,$(BLOOD_SOURCES))

test:
	blood test

swift-lint:
	$(SWIFT_FORMAT) lint --strict -r swift

# helper rebuilds the helper, records the toolchain that built it, and embeds
# it in macml.
helper:
	$(SWIFTC) $(SWIFTFLAGS) -o $(HELPER) $(SWIFT_SOURCES)
	./scripts/toolchain.sh > $(TOOLCHAIN)
	$(MAKE) embed

# embed writes the helper into macml/helper_image.blood. A test checks that
# they match.
embed:
	blood run macml_embed.main

# verify-helper checks that the committed helper is what the Swift sources
# build to. The build is reproducible only with the recorded toolchain.
verify-helper:
	@./scripts/toolchain.sh | diff -u $(TOOLCHAIN) - || \
		{ echo "toolchain differs from $(TOOLCHAIN); install that Xcode or run make helper"; exit 1; }
	@mkdir -p build
	@$(SWIFTC) $(SWIFTFLAGS) -o build/macml-helper $(SWIFT_SOURCES)
	@cmp build/macml-helper $(HELPER) || \
		{ echo "$(HELPER) does not match the Swift sources; run make helper"; exit 1; }
