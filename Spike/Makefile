# Release 0 test app. Builds outside the repository folder, like the main Makefile.
STAGE    := $(HOME)/Library/Caches/ShushSpikeBuild
SCRATCH  := $(STAGE)/scratch
BUNDLE   := $(STAGE)/ShushSpike.app
CONTENTS := $(BUNDLE)/Contents

# Pinned Harper (Apache 2.0). Change the version and checksum together.
HARPER_VERSION := 3.4.0
HARPER_SHA256  := 6ea895b1841801ef93a6fa9bef29c91c287decdd1d5c6b3a073698b2d8d255c1
HARPER_URL     := https://github.com/Automattic/harper/releases/download/v$(HARPER_VERSION)/harper-ls-aarch64-apple-darwin.tar.gz
HARPER_DIR     := $(STAGE)/harper-$(HARPER_VERSION)
HARPER         := $(HARPER_DIR)/harper-ls

# Same signing identities as the main app; a stable one keeps the Accessibility grant.
SIGN_ID := $(shell security find-identity -v -p codesigning 2>/dev/null \
             | grep -E "Developer ID Application|Shush Local Dev" | head -1 | sed -E 's/.*"(.*)".*/\1/')
ifeq ($(strip $(SIGN_ID)),)
SIGN_ID := -
endif

.PHONY: run app test harper clean

run: app
	@pkill -x ShushSpike 2>/dev/null || true
	@open "$(BUNDLE)"

harper: $(HARPER)

$(HARPER):
	@mkdir -p "$(HARPER_DIR)"
	@curl -fsSL -o "$(HARPER_DIR)/harper.tar.gz" "$(HARPER_URL)"
	@echo "$(HARPER_SHA256)  $(HARPER_DIR)/harper.tar.gz" | shasum -a 256 -c -
	@tar -xzf "$(HARPER_DIR)/harper.tar.gz" -C "$(HARPER_DIR)"

app: $(HARPER)
	swift build -c release --scratch-path "$(SCRATCH)"
	@rm -rf "$(BUNDLE)"
	@mkdir -p "$(CONTENTS)/MacOS" "$(CONTENTS)/Helpers" "$(CONTENTS)/Resources"
	@cp "$(SCRATCH)/release/ShushSpike" "$(CONTENTS)/MacOS/ShushSpike"
	@cp "$(HARPER)" "$(CONTENTS)/Helpers/harper-ls"
	@cp Info.plist "$(CONTENTS)/Info.plist"
	@cp Harper-LICENSE.txt "$(CONTENTS)/Resources/"
	@xattr -cr "$(BUNDLE)"
	@codesign --force --sign "$(SIGN_ID)" --options runtime --timestamp=none "$(CONTENTS)/Helpers/harper-ls"
	@codesign --force --sign "$(SIGN_ID)" --options runtime --timestamp=none "$(BUNDLE)"
	@codesign --verify --strict --deep "$(BUNDLE)"
	@echo "built $(BUNDLE)  [signed: $(SIGN_ID)]"

test: $(HARPER)
	HARPER_LS="$(HARPER)" swift test --scratch-path "$(SCRATCH)"

clean:
	@rm -rf "$(STAGE)"
