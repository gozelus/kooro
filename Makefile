.PHONY: build test app run install verify clean

CONFIG ?= release

build:
	swift build -c $(CONFIG) -Xswiftc -warnings-as-errors

test:
	swift test -Xswiftc -warnings-as-errors

app:
	bash ./scripts/build_kooro.sh $(CONFIG)

run: app
	@pkill -x Kooro 2>/dev/null || true
	open dist/Kooro.app

install:
	bash ./scripts/build_kooro.sh $(CONFIG) --install

verify:
	bash ./scripts/verify_kooro.sh

clean:
	rm -rf .build dist /tmp/kooro-build-stage
