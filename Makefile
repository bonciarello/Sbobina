APP := build/Sbobina.app
INSTALLED := /Applications/Sbobina.app

.PHONY: app dist install uninstall test snapshots icon mock clean

## Compila e assembla build/Sbobina.app
app:
	./scripts/build-app.sh

## Comprime l'app in build/Sbobina.zip, pronta da allegare a una release
dist: app
	rm -f build/Sbobina.zip
	ditto -c -k --keepParent "$(APP)" build/Sbobina.zip

## Copia l'app in /Applications e la avvia (al primo avvio si registra per partire al login)
install: app
	-pkill -x Sbobina
	rm -rf "$(INSTALLED)"
	ditto "$(APP)" "$(INSTALLED)"
	open "$(INSTALLED)"

## Rimuove l'app. La chiave API resta nel Portachiavi finché non la togli dalle impostazioni
uninstall:
	-pkill -x Sbobina
	rm -rf "$(INSTALLED)"

test:
	swift test

## Rigenera le immagini del README dalle viste reali
snapshots:
	swift run Snapshots docs/screenshots

icon:
	./scripts/make-icon.sh

## Avvia il finto server Deepgram per provare l'app senza consumare credito
mock:
	python3 scripts/mock-deepgram.py

clean:
	rm -rf .build build
