<p align="center">
  <img src="docs/icona.png" width="128" alt="Icona di Sbobina">
</p>

<h1 align="center">Sbobina</h1>

<p align="center">
  Trascrive audio e video dalla barra dei menu del Mac, usando <a href="https://deepgram.com">Deepgram</a>.<br>
  Trascini un file, trovi il testo in <code>Documenti/Trascrizioni</code>.
</p>

<p align="center">
  <img src="docs/screenshots/principale-chiaro.png" width="320" alt="Il popover di Sbobina con tema chiaro">
  &nbsp;&nbsp;
  <img src="docs/screenshots/principale-scuro.png" width="320" alt="Il popover di Sbobina con tema scuro">
</p>

## Cosa fa

Sbobina vive nella barra dei menu. Un clic sull'icona apre un popover con tre cose: un'area dove lasciare i file, il credito Deepgram rimasto e l'elenco dei file appena lavorati.

- **Trascrive audio e video.** MP3, M4A, WAV, FLAC, OGG, MP4, MOV, MKV, WebM e in generale tutto ciò che Deepgram sa leggere.
- **Salva da sola.** Ogni trascrizione diventa un file `.txt` in `~/Documents/Trascrizioni`, con lo stesso nome del file di partenza. Se il nome esiste già aggiunge un numero, senza sovrascrivere.
- **Mostra il saldo.** Sotto l'area di rilascio c'è il credito del tuo progetto Deepgram, aggiornato all'apertura del popover e dopo ogni trascrizione.
- **Parte con il Mac.** Al primo avvio da `Applicazioni` si registra tra gli elementi di login. Si disattiva dalle impostazioni.
- **Segue il tema del sistema.** Chiaro o scuro, con i controlli standard di macOS.
- **Tiene la chiave al sicuro.** La chiave API sta nel Portachiavi, non in un file di configurazione.

## Schermate

<table>
  <tr>
    <td align="center" width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/in-corso-scuro.png">
        <img src="docs/screenshots/in-corso-chiaro.png" width="320" alt="Un file in caricamento, uno in coda e uno completato">
      </picture>
      <br><sub>Più file in coda: uno alla volta, con l'avanzamento del caricamento</sub>
    </td>
    <td align="center" width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/completata-scuro.png">
        <img src="docs/screenshots/completata-chiaro.png" width="320" alt="Trascrizioni completate e un file rifiutato">
      </picture>
      <br><sub>A lavoro finito: apri il testo o mostralo nel Finder</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/impostazioni-scuro.png">
        <img src="docs/screenshots/impostazioni-chiaro.png" width="320" alt="Le impostazioni: chiave API, lingua, avvio al login">
      </picture>
      <br><sub>Impostazioni: chiave API, lingua dell'audio, avvio al login</sub>
    </td>
    <td align="center">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/primo-avvio-scuro.png">
        <img src="docs/screenshots/primo-avvio-chiaro.png" width="320" alt="Il popover prima di aver inserito la chiave API">
      </picture>
      <br><sub>Primo avvio, prima di inserire la chiave</sub>
    </td>
  </tr>
</table>

> Le immagini seguono il tema con cui stai guardando questa pagina. Sono prodotte da `make snapshots`, che disegna le viste reali dell'app con dati di esempio: contenuto e disposizione sono quelli dell'app, mentre lo sfondo traslucido del popover vero dipende dalla tua versione di macOS.

## Requisiti

- macOS 15 o successivo (sviluppata e provata su macOS 27)
- Xcode 16 o successivo, per compilare
- Una chiave API di Deepgram: si crea dalla [console](https://console.deepgram.com/)

## Installazione

```bash
git clone https://github.com/bonciarello/Sbobina.git
cd Sbobina
make install
```

`make install` compila l'app, la copia in `/Applications` e la avvia. Da quel momento:

1. Nella barra dei menu compare l'icona a forma d'onda.
2. Il popover si apre da solo sulle impostazioni: incolla la chiave API e premi **Salva**. L'app la verifica subito con Deepgram.
3. L'app si registra per partire a ogni login. macOS lo segnala con una notifica e la elenca in *Impostazioni di Sistema › Generali › Elementi login*.

Se preferisci solo compilare, `make app` lascia il risultato in `build/Sbobina.app`.

### Firma

Lo script di compilazione firma l'app con il primo certificato *Apple Development* o *Developer ID* che trova nel Portachiavi, altrimenti con una firma ad hoc. Funziona in entrambi i casi. Con un certificato vero macOS riconosce l'app anche dopo averla ricompilata, quindi non richiede di nuovo i permessi. Per sceglierne uno a mano:

```bash
CODESIGN_IDENTITY="Apple Development: Nome Cognome (XXXXXXXXXX)" make install
```

## Uso

Ci sono tre modi per dare un file a Sbobina:

| Come | Dove |
| --- | --- |
| Trascinalo | Sull'area tratteggiata del popover, oppure direttamente sull'icona nella barra dei menu |
| Sceglilo | Clic sull'area tratteggiata: si apre il pannello di selezione, anche per più file insieme |
| Aprilo con Sbobina | Dal Finder, clic destro sul file › *Apri con* › Sbobina |

Poi succede questo:

1. Se è un video, Sbobina ne estrae la traccia audio sul Mac. Il caricamento diventa molto più piccolo e veloce.
2. Il file viene caricato su Deepgram. Vedi la percentuale nella riga del file e accanto all'icona nella barra dei menu.
3. Deepgram trascrive. Il testo arriva già con punteggiatura, maiuscole e paragrafi.
4. Il testo viene salvato in `~/Documents/Trascrizioni`. La riga mostra **Apri** e una lente per vederlo nel Finder.

Se chiudi il popover mentre un file è in lavorazione, a fine lavoro arriva una notifica: un clic apre il testo.

Altre cose utili:

- Più file vengono messi in coda e lavorati uno alla volta.
- La `×` accanto a un file in lavorazione lo annulla.
- Il popover resta aperto mentre trascini un file dal Finder. Si chiude con un clic altrove, con `Esc` o con un altro clic sull'icona.
- Clic destro sull'icona: apri la cartella delle trascrizioni, vai alle impostazioni, esci.

## Impostazioni

Si aprono con l'ingranaggio in basso a destra nel popover.

| Voce | Cosa fa |
| --- | --- |
| **Chiave API Deepgram** | Viene salvata nel Portachiavi e verificata. Dopo il salvataggio l'app ne mostra solo gli ultimi quattro caratteri. **Rimuovi** la cancella. |
| **Lingua dell'audio** | *Automatica* lascia riconoscere la lingua a Deepgram. Se sai già qual è, sceglierla evita errori sui file brevi o rumorosi. |
| **Apri al login** | Avvia Sbobina quando accendi il Mac. |

## Come funziona

```mermaid
flowchart LR
    A[Audio o video] --> B{È un video?}
    B -- sì --> C[Estrazione dell'audio<br>in M4A, sul Mac]
    B -- no --> D
    C --> D[Caricamento<br>POST /v1/listen]
    D --> E[Testo in paragrafi]
    E --> F[~/Documents/Trascrizioni/nome.txt]
```

L'app parla con tre indirizzi dell'API di Deepgram, sempre con l'intestazione `Authorization: Token <chiave>`:

| Chiamata | A cosa serve |
| --- | --- |
| `POST /v1/listen` | Trascrive il file, inviato come corpo binario della richiesta |
| `GET /v1/projects` | Trova il progetto a cui appartiene la chiave |
| `GET /v1/projects/{id}/balances` | Legge il credito residuo |

La trascrizione usa questi parametri:

| Parametro | Valore | Effetto |
| --- | --- | --- |
| `model` | `nova-3` | Il modello generale più accurato di Deepgram per file registrati |
| `smart_format` | `true` | Formatta numeri, date, orari, valute |
| `punctuate` | `true` | Punteggiatura e maiuscole |
| `paragraphs` | `true` | Divide il testo in paragrafi |
| `detect_language` | `true` | Con lingua *Automatica* |
| `language` | `it`, `en`, … | Con una lingua scelta a mano |

Limiti da conoscere, tutti di Deepgram: 2 GB per file e 10 minuti di elaborazione per richiesta. Estrarre l'audio dai video serve proprio a restare lontani dal primo.

## Privacy

- La chiave API è custodita nel Portachiavi di login del Mac. Non viene scritta in file, preferenze o log.
- I file che trascrivi vengono inviati a Deepgram e a nessun altro. Valgono le [condizioni di Deepgram](https://deepgram.com/privacy) su come li tratta.
- L'audio estratto dai video è un file temporaneo, cancellato appena finito il caricamento.
- Non c'è telemetria: l'app non contatta altri server.

## Struttura del progetto

È un pacchetto Swift senza dipendenze esterne.

```
Sources/
  SbobinaKit/               logica e interfaccia
    Deepgram/               client HTTP, modelli, errori
    Views/                  viste SwiftUI del popover
    AppModel.swift          stato dell'app: coda, saldo, impostazioni
    Media.swift             riconoscimento dei formati, estrazione dell'audio
    TranscriptStore.swift   salvataggio dei file di testo
    SecretStore.swift       Portachiavi
    LoginItem.swift         avvio al login
  Sbobina/                  l'app: icona nella barra dei menu, popover, notifiche
  Snapshots/                genera le immagini di questo README
Tests/SbobinaKitTests/      test
Resources/                  Info.plist e icona
scripts/                    compilazione, icona, finto server Deepgram
```

L'interfaccia è SwiftUI dentro un `NSPopover` agganciato a un `NSStatusItem`. Non c'è un progetto Xcode: `scripts/build-app.sh` compila con SwiftPM e assembla il bundle `.app`.

## Sviluppo

```bash
make test        # esegue i test
make app         # compila build/Sbobina.app
make snapshots   # rigenera le immagini del README
make icon        # rigenera l'icona da scripts/make-icon.swift
```

### Provare senza consumare credito

`scripts/mock-deepgram.py` è un finto server Deepgram: risponde alle tre chiamate che l'app usa, con un saldo e una trascrizione inventati.

```bash
make mock
defaults write io.github.bonciarello.Sbobina apiBaseURL http://127.0.0.1:18765
```

Riavvia l'app e inserisci una chiave qualsiasi. Per tornare al vero Deepgram:

```bash
defaults delete io.github.bonciarello.Sbobina apiBaseURL
```

L'app accetta un indirizzo alternativo solo se è `localhost` o `127.0.0.1`: la chiave non può essere dirottata verso un altro computer.

Opzioni utili del finto server: `--upload 8` rallenta la ricezione per osservare la barra di avanzamento, `--processing 5` allunga la finta elaborazione. Le chiavi `invalid` e `member` simulano una chiave rifiutata e una senza accesso al saldo.

## Problemi comuni

**Il saldo dice «Non visibile con questa chiave».**
La chiave funziona, ma Deepgram non le lascia leggere i dati di fatturazione: dipende dal ruolo scelto quando l'hai creata. Le trascrizioni funzionano lo stesso. Per vedere il saldo crea una chiave con un ruolo che includa la fatturazione.

**«Deepgram non riconosce questa chiave».**
La chiave è sbagliata, incompleta o è stata revocata. Creane una nuova dalla console e incollala nelle impostazioni.

**macOS chiede il permesso di accedere a Documenti.**
Succede alla prima trascrizione: Sbobina deve creare la cartella `Trascrizioni`. Se hai rifiutato, riattivalo in *Impostazioni di Sistema › Privacy e sicurezza › File e cartelle*.

**L'icona non compare nella barra dei menu.**
Se la barra è piena, macOS nasconde le icone in eccesso. Tieni premuto `⌘` e trascina via qualche icona, oppure riapri Sbobina da Spotlight: il popover si apre comunque.

**«Nessun parlato rilevato nel file».**
Deepgram ha risposto ma senza parole: il file è muto, troppo breve o in una lingua diversa da quella impostata. Prova con *Automatica*.

**L'app non parte al login.**
Controlla che sia in `/Applications` e che l'interruttore *Apri al login* sia attivo. Se l'hai disattivata da *Impostazioni di Sistema › Generali › Elementi login*, riattivala lì.

## Disinstallazione

```bash
make uninstall
```

Rimuove l'app da `/Applications`. Prima di farlo puoi togliere la chiave dal Portachiavi con **Rimuovi** nelle impostazioni. Le trascrizioni in `Documenti/Trascrizioni` restano dove sono.

## Licenza

[MIT](LICENSE)
