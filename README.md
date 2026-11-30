<p align="center">
  <img src="docs/icona.png" width="128" alt="Icona di Sbobina">
</p>

<h1 align="center">Sbobina</h1>

<p align="center">
  Trascrive audio e video dalla barra dei menu del Mac, con <a href="https://deepgram.com">Deepgram</a> nel cloud<br>
  oppure con <a href="https://github.com/ggml-org/whisper.cpp">Whisper</a> direttamente sul Mac, senza inviare i file a nessuno.<br>
  Trascini un file, trovi il testo in <code>Documenti/Trascrizioni</code>.
</p>

<p align="center">
  <img src="docs/screenshots/principale-chiaro.png" width="320" alt="Il popover di Sbobina con tema chiaro">
  &nbsp;&nbsp;
  <img src="docs/screenshots/principale-scuro.png" width="320" alt="Il popover di Sbobina con tema scuro">
</p>

## Cosa fa

Sbobina vive nella barra dei menu. Un clic sull'icona apre un popover con tre cose: un'area dove lasciare i file, il motore in uso (con il credito Deepgram rimasto, se usi Deepgram) e l'elenco dei file appena lavorati.

- **Due motori, scegli tu.** *Deepgram* trascrive nel cloud con la tua chiave API. *Whisper locale* trascrive sul Mac con whisper.cpp e l'accelerazione Metal: niente chiave, niente costi, funziona anche offline e i file non lasciano il computer.
- **Quattro livelli di qualità per Whisper.** Scegli la qualità nelle impostazioni e l'app scarica il modello giusto, una volta sola, verificandone l'integrità.
- **Trascrive audio e video.** MP3, M4A, WAV, FLAC, OGG, MP4, MOV, MKV, WebM e in generale tutto ciò che Deepgram sa leggere. Con Whisper locale valgono i formati che macOS sa decodificare (tutti questi tranne MKV e WebM).
- **Salva da sola.** Ogni trascrizione diventa un file `.txt` in `~/Documents/Trascrizioni`, con lo stesso nome del file di partenza. Se il nome esiste già aggiunge un numero, senza sovrascrivere.
- **Mostra il saldo.** Con Deepgram, sotto l'area di rilascio c'è il credito del tuo progetto, aggiornato all'apertura del popover e dopo ogni trascrizione.
- **Parte con il Mac.** Al primo avvio da `Applicazioni` si registra tra gli elementi di login. Si disattiva dalle impostazioni.
- **Segue il tema del sistema.** Chiaro o scuro, con i controlli standard di macOS.
- **Tiene la chiave al sicuro.** La chiave API sta nel Portachiavi, non in un file di configurazione.
- **Rilegge il testo con l'AI, se vuoi.** OpenAI, Anthropic, Gemini o DeepSeek sistemano punteggiatura, paragrafi ed esitazioni, oppure trasformano il parlato in prosa. Oppure un modello di [Ollama](https://ollama.com) sul tuo Mac, gratis e senza mandare il testo su Internet. Metti le chiavi che hai e scegli l'ordine: se un servizio finisce il credito, il testo passa al successivo.
- **Si aggiorna da sola.** Quando esce una nuova release su GitHub, in cima al popover compare *Aggiornamento disponibile*: un clic la scarica, la verifica, la installa e riapre l'app.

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
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/whisper-scuro.png">
        <img src="docs/screenshots/whisper-chiaro.png" width="320" alt="Una trascrizione con Whisper sul Mac al 38%">
      </picture>
      <br><sub>Con Whisper locale: l'avanzamento è quello della trascrizione sul Mac</sub>
    </td>
    <td align="center">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/impostazioni-whisper-scuro.png">
        <img src="docs/screenshots/impostazioni-whisper-chiaro.png" width="320" alt="Le impostazioni di Whisper locale con il download del modello in corso">
      </picture>
      <br><sub>Impostazioni di Whisper: qualità e download del modello</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/impostazioni-scuro.png">
        <img src="docs/screenshots/impostazioni-chiaro.png" width="320" alt="Le impostazioni di Deepgram: chiave API, lingua, avvio al login">
      </picture>
      <br><sub>Impostazioni di Deepgram: chiave API, lingua dell'audio, avvio al login</sub>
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

- Un Mac con Apple Silicon e macOS 15 o successivo (sviluppata e provata su macOS 27)
- Xcode 16 o successivo, solo per compilare
- Per Deepgram: una chiave API, che si crea dalla [console](https://console.deepgram.com/)
- Per Whisper locale: spazio su disco per il modello scelto (da 148 MB a 3,1 GB) e una connessione per scaricarlo la prima volta

## Installazione

### Da una release

Scarica `Sbobina-x.y.z.zip` dalla pagina [Releases](https://github.com/bonciarello/Sbobina/releases), aprilo e trascina `Sbobina.app` in **Applicazioni**. Se la release non è notarizzata da Apple, al primo avvio macOS la blocca: vai in *Impostazioni di Sistema › Privacy e sicurezza* e premi **Apri comunque**.

Le versioni successive arrivano dall'app stessa: vedi [Aggiornamenti](#aggiornamenti).

### Dal codice

```bash
git clone https://github.com/bonciarello/Sbobina.git
cd Sbobina
make install
```

`make install` compila l'app, la copia in `/Applications` e la avvia. Da quel momento:

1. Nella barra dei menu compare l'icona a forma d'onda.
2. Il popover si apre da solo sulle impostazioni. Scegli il motore in **Trascrivi con**:
   - **Deepgram**: incolla la chiave API e premi **Salva**. L'app la verifica subito con Deepgram.
   - **Whisper locale**: scegli la **Qualità** e premi **Scarica**. A download finito l'app è pronta.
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

Con **Deepgram**:

1. Se è un video, Sbobina ne estrae la traccia audio sul Mac. Il caricamento diventa molto più piccolo e veloce.
2. Il file viene caricato su Deepgram. Vedi la percentuale nella riga del file e accanto all'icona nella barra dei menu.
3. Deepgram trascrive. Il testo arriva già con punteggiatura, maiuscole e paragrafi.

Con **Whisper locale**:

1. Sbobina legge l'audio (anche dai video) e lo converte nel formato che vuole Whisper.
2. Il modello viene caricato in memoria: qualche secondo, solo per il primo file della coda.
3. Whisper trascrive sulla GPU del Mac. La percentuale è nella riga del file e accanto all'icona.

In entrambi i casi, alla fine:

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
| **Trascrivi con** | *Deepgram* o *Whisper locale*. Il cambio vale per i file messi in coda da quel momento. |
| **Chiave API Deepgram** | Solo con Deepgram. Viene salvata nel Portachiavi e verificata. Dopo il salvataggio l'app ne mostra solo gli ultimi quattro caratteri. **Rimuovi** la cancella. |
| **Qualità** | Solo con Whisper locale. Sceglie il modello; se non è sul Mac compare **Scarica**, con la dimensione. Durante il download puoi chiudere il popover; **Annulla** lo ferma. **Elimina** cancella il modello dal disco. Se ne hai scaricati altri, una riga ne mostra lo spazio e li elimina. |
| **Revisione del testo** | Apre la schermata della revisione con l'AI (vedi sotto). A destra c'è lo stato: *Spenta*, il primo servizio in uso o *Nessun servizio pronto*. |
| **Lingua dell'audio** | *Automatica* lascia riconoscere la lingua al motore. Se sai già qual è, sceglierla evita errori sui file brevi o rumorosi. |
| **Apri al login** | Avvia Sbobina quando accendi il Mac. |
| **Aggiornamenti** | **Controlla ora** cerca subito una nuova versione e dice com'è andato l'ultimo controllo. Se ce n'è una, **Installa** la mette al posto di quella attuale. |

## Revisione del testo

<table>
  <tr>
    <td align="center" width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/revisione-scuro.png">
        <img src="docs/screenshots/revisione-chiaro.png" width="320" alt="La schermata Revisione del testo con cinque servizi in ordine">
      </picture>
      <br><sub>Interruttore, livello di intervento e servizi in ordine di utilizzo</sub>
    </td>
    <td align="center" width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/revisione-in-corso-scuro.png">
        <img src="docs/screenshots/revisione-in-corso-chiaro.png" width="320" alt="Un file in revisione con DeepSeek e uno già rivisto con OpenAI">
      </picture>
      <br><sub>Durante la revisione la riga dice quale servizio sta lavorando</sub>
    </td>
  </tr>
</table>

La trascrizione automatica restituisce il parlato così com'è: senza punteggiatura sensata, con le esitazioni, le ripetizioni e qualche parola capita male. Con **Migliora il testo con l'AI** acceso, dopo la trascrizione un servizio di AI rilegge il testo e Sbobina salva solo la versione rivista. Funziona con entrambi i motori, Deepgram e Whisper locale.

Si configura da *Impostazioni › Revisione del testo*:

| Voce | Cosa fa |
| --- | --- |
| **Migliora il testo con l'AI** | Accende o spegne la revisione. Spenta, Sbobina salva il testo così come arriva dal motore. |
| **Intervento** | *Pulizia leggera*: punteggiatura, paragrafi, parole capite male; toglie esitazioni (ehm, uhm), ripetizioni e frasi lasciate a metà. Stesse parole, stesso ordine. *Riscrittura scorrevole*: trasforma il parlato in testo scritto, con frasi più chiare, senza togliere né aggiungere informazioni. |
| **Servizi, in ordine di utilizzo** | OpenAI, Anthropic, Gemini, DeepSeek e Ollama. Un clic su un servizio apre la sua chiave API e il modello (per Ollama: interruttore, indirizzo e modello installato); le frecce lo spostano più su o più giù. |

**L'ordine conta.** Sbobina usa il primo servizio pronto: con una chiave, o Ollama acceso con un modello scelto. Se quel servizio ha finito il credito, rifiuta la chiave, ha troppe richieste, non risponde o restituisce un testo sospetto (molto più corto dell'originale), Sbobina passa al successivo e non lo riprova per il resto di quel file. I servizi senza chiave, e Ollama se è spento, vengono saltati. Se nessuno riesce, il file viene salvato con il testo originale e la riga lo segnala in arancione, con il motivo per ciascun servizio: la trascrizione non va mai persa.

Il testo viene diviso in pezzi di circa mille parole, così anche una lezione di due ore viene riletta un pezzo alla volta, con l'avanzamento nella riga del file. Se un servizio si ferma a metà, i pezzi rimanenti passano al successivo e quelli già riletti restano.

Le chiavi stanno nel Portachiavi, una per servizio. Appena salvata, ogni chiave viene verificata chiedendo al servizio l'elenco dei modelli, una richiesta gratuita.

### Ollama, sul Mac

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/revisione-ollama-scuro.png">
    <img src="docs/screenshots/revisione-ollama-chiaro.png" width="320" alt="La scheda di Ollama con il modello gemma4 scelto, primo nell'ordine">
  </picture>
</p>

[Ollama](https://ollama.com) fa girare modelli di linguaggio aperti sul Mac. Con Ollama la revisione non ha chiavi né costi e il testo non lascia il computer: insieme a Whisper locale, l'intero percorso dal file al testo rivisto resta sul Mac, anche offline.

1. Scarica Ollama da [ollama.com/download](https://ollama.com/download), spostalo in Applicazioni e aprilo: resta attivo nella barra dei menu.
2. Nel Terminale scarica un modello, per esempio `ollama pull gemma4` (circa 10 GB). Con 16 GB di memoria conviene restare sugli 8–14 miliardi di parametri; con 32 GB o più vanno bene anche modelli più grandi.
3. In Sbobina apri la scheda **Ollama**, accendi **Usa Ollama** e scegli il modello: l'elenco mostra quelli installati, con la loro dimensione. Se non ne avevi scelto uno, Sbobina prende il primo.

Sbobina parla con Ollama su `http://localhost:11434` (`POST /api/chat`). Spegne il ragionamento dei modelli che lo hanno (`think: false`), che sul Mac allungherebbe molto i tempi senza servire alla rilettura, e chiede un contesto di 8.192 token, abbastanza per le istruzioni, un pezzo di testo e la sua versione rivista. Con un modello da 8 miliardi di parametri su un M4 un pezzo di mille parole richiede pochi secondi; il primo pezzo aspetta anche che il modello si carichi in memoria.

Ollama può anche stare su un altro computer della rete, per esempio un Mac più potente: lì va avviato con `OLLAMA_HOST=0.0.0.0 ollama serve`, e nel campo **Indirizzo** si scrive il suo, come `192.168.1.20:11434`. In quel caso il testo arriva a quel computer e a nessun altro.

Due ordini tipici: **Ollama per primo**, per non mandare nulla fuori dal Mac e usare un servizio online solo se Ollama è chiuso; oppure **Ollama per ultimo**, come riserva gratuita quando i servizi online finiscono il credito o manca la rete.

### Saldo dei servizi

Con la revisione accesa, sotto il saldo Deepgram il popover mostra una riga per ogni servizio che ha una chiave, nell'ordine scelto. Lo stesso valore compare nella scheda del servizio, nelle impostazioni.

| Servizio | Cosa mostra Sbobina | Perché |
| --- | --- | --- |
| DeepSeek | Il credito rimasto, per esempio *8,42 USD*, in arancione quando non basta più per nuove richieste | DeepSeek lo comunica con la chiave API (`GET /user/balance`) |
| OpenAI | **Sul sito ↗**, che apre la pagina del credito | OpenAI non permette di leggere il credito con una chiave API |
| Anthropic | **Sul sito ↗** | Il credito si vede solo nella Console, nessuna API lo restituisce |
| Gemini | **Sul sito ↗** | Il credito prepagato si vede solo in AI Studio |
| Ollama | Nessuna riga | Gira sul tuo computer: non c'è credito da controllare |

Il saldo si aggiorna all'apertura del popover (al massimo una volta al minuto), dopo ogni revisione e quando salvi la chiave. Un clic sul valore apre la pagina del credito del servizio. Le API di amministrazione di OpenAI e Anthropic dicono quanto si è speso, non quanto resta, e richiedono una chiave di amministratore: Sbobina non le usa.

### Come creare le chiavi

Ogni servizio, nelle impostazioni, ha la sua guida (**Come creare la chiave**, aperta da sola finché la chiave manca). Lo scopo è una chiave dedicata a Sbobina, con un tetto di spesa: se un giorno va persa, la revochi senza toccare il resto.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/revisione-guida-scuro.png">
    <img src="docs/screenshots/revisione-guida-chiaro.png" width="320" alt="La scheda di Gemini con la guida per creare la chiave">
  </picture>
</p>

**OpenAI**

1. Accedi a [platform.openai.com](https://platform.openai.com) e in **Settings › Billing** aggiungi credito. Il credito è prepagato: decidi tu se attivare la ricarica automatica.
2. In **Settings › Limits** imposta un budget mensile, così una spesa inattesa si ferma da sola.
3. In **Settings › Projects** crea un progetto **Sbobina**: spese e chiavi restano separate dal resto.
4. In **API keys › Create new secret key** scegli il progetto Sbobina, nome **Sbobina**, permessi **Restricted**: **Models** in lettura e **Responses** in scrittura, il resto **None**. Se la verifica in Sbobina segnala un errore di permessi, ricreala con **All**.
5. Copia la chiave (inizia con `sk-`): OpenAI la mostra una volta sola.

**Anthropic**

1. Accedi a [platform.claude.com](https://platform.claude.com) e in **Settings › Billing** acquista crediti. Sono prepagati; la ricarica automatica è facoltativa.
2. In **Settings › Workspaces** crea un workspace **Sbobina** e imposta un **Monthly limit**: Sbobina non potrà spendere oltre quel tetto.
3. In **Settings › API keys › Create key** scegli il workspace Sbobina, nome **Sbobina** e, se vuoi, una scadenza.
4. Copia la chiave (inizia con `sk-ant-`): la Console la mostra una volta sola.

**Gemini**

1. Accedi a [aistudio.google.com](https://aistudio.google.com) con il tuo account Google.
2. In **Get API key › Create API key** scegli o crea un progetto. Le chiavi create in AI Studio sono già limitate alla Gemini API; una chiave vecchia senza limiti va ristretta con **Restrict to Gemini API only**, altrimenti Google la rifiuta.
3. Premi **Set up billing** e carica credito (Prepay, minimo 5 $). Senza billing restano i limiti bassi del piano gratuito, in cui Google può usare i testi inviati per migliorare i suoi prodotti: per trascrizioni private conviene attivarlo.
4. Copia la chiave (inizia con `AIza`).

**DeepSeek**

1. Registrati su [platform.deepseek.com](https://platform.deepseek.com).
2. In **Top up** ricarica il saldo. È prepagato e non si ricarica da solo: quando finisce, Sbobina passa al servizio successivo.
3. In **API keys › Create new API key** chiamala **Sbobina**.
4. Copia la chiave (inizia con `sk-`): DeepSeek la mostra una volta sola.
5. I server di DeepSeek sono in Cina: tienilo presente per i testi riservati.

I nomi delle voci di menu sono quelli dei siti a fine novembre 2026 e possono cambiare.

| Servizio | Modello predefinito | Dove si crea la chiave |
| --- | --- | --- |
| OpenAI | `gpt-6.2-sol` | [platform.openai.com/api-keys](https://platform.openai.com/api-keys) |
| Anthropic | `claude-opus-5-5` | [platform.claude.com/settings/keys](https://platform.claude.com/settings/keys) |
| Gemini | `gemini-3.8-flash` | [aistudio.google.com/apikey](https://aistudio.google.com/apikey) |
| DeepSeek | `deepseek-flash` | [platform.deepseek.com/api_keys](https://platform.deepseek.com/api_keys) |

Il modello si cambia nel campo **Modello** del servizio; vuoto torna a quello predefinito. Con Anthropic, sui modelli che lo permettono, Sbobina chiede uno sforzo di ragionamento basso (la rilettura non ne richiede molto) e attiva il ripiego automatico di Anthropic su un altro modello se un filtro di sicurezza rifiuta il testo.

La revisione costa: ogni servizio addebita il testo inviato e quello restituito sul tuo account. Per un'ora di lezione (circa 9.000 parole) si tratta in genere di qualche centesimo con i modelli veloci, di più con quelli grandi.

## Aggiornamenti

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/aggiornamento-scuro.png">
    <img src="docs/screenshots/aggiornamento-chiaro.png" width="320" alt="Il popover con il riquadro Aggiornamento disponibile">
  </picture>
</p>

Sbobina guarda l'ultima release pubblicata su GitHub poco dopo l'avvio, poi ogni 6 ore e quando apri il popover, se l'ultimo controllo ha più di un'ora. Se la versione è più recente di quella in uso, in cima al popover compare **Aggiornamento disponibile**, con il link alle novità. Premendo **Installa** l'app:

1. scarica l'archivio della release, con l'avanzamento nel riquadro (**Annulla** lo ferma);
2. ne controlla l'impronta SHA-256 con quella che GitHub dichiara per il file (o con il file `.sha256` allegato alla release);
3. lo estrae e verifica che dentro ci sia Sbobina, con la versione annunciata e una firma valida dello stesso team di sviluppo della versione installata;
4. sostituisce l'app nella sua cartella e la riapre.

Se un controllo fallisce l'app non viene toccata e il riquadro spiega il motivo, con **Riprova**. Durante una trascrizione o il download di un modello il pulsante resta disattivato, per non interrompere il lavoro.

I controlli automatici non segnalano errori: senza rete semplicemente non succede niente. Le versioni di prova (*pre-release*) e le bozze non vengono mai proposte.

Perché gli aggiornamenti funzionino, le release devono essere firmate con lo stesso certificato dell'app installata (vedi [Pubblicare una release](#pubblicare-una-release)). La stessa firma evita anche che macOS chieda di nuovo l'accesso al Portachiavi e alla cartella Documenti dopo l'aggiornamento.

## Whisper locale

Sbobina include [whisper.cpp](https://github.com/ggml-org/whisper.cpp), che esegue i modelli Whisper di OpenAI sulla GPU del Mac tramite Metal. I modelli sono i file ufficiali di whisper.cpp pubblicati su [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp):

| Qualità | Modello | Dimensione | Quando sceglierla |
| --- | --- | --- | --- |
| Rapida | `base` | 148 MB | Bozze veloci, anche su Mac poco potenti |
| Bilanciata | `small` | 488 MB | Audio puliti, con poco spazio su disco |
| **Accurata** (consigliata) | `large-v3-turbo` (q8_0) | 874 MB | Quasi come la massima, molto più veloce |
| Massima | `large-v3` | 3,1 GB | La più precisa, ma lenta e pesante |

Per dare un'idea: in una prova su un Mac con chip M5, la qualità *Accurata* ha trascritto quasi un minuto di parlato in circa tre secondi, caricamento del modello compreso.

Cose da sapere:

- I modelli stanno in `~/Library/Application Support/Sbobina/Modelli`. Ogni download viene confrontato con l'impronta SHA-256 pubblicata: un file danneggiato o incompleto viene scartato.
- Il modello resta in memoria mentre c'è una coda da lavorare e viene liberato quando la coda è vuota.
- Whisper legge i formati che macOS sa decodificare: MP3, M4A, WAV, AIFF, FLAC, OGG, MP4, MOV e simili. Per MKV e WebM usa Deepgram, oppure converti prima il file in M4A.
- Il testo viene diviso in paragrafi seguendo le pause del parlato. Le etichette come `[Musica]` vengono tolte.

## Come funziona

```mermaid
flowchart LR
    A[Audio o video] --> M{Motore}
    M -- Deepgram --> B{È un video?}
    B -- sì --> C[Estrazione dell'audio<br>in M4A, sul Mac]
    B -- no --> D
    C --> D[Caricamento<br>POST /v1/listen]
    D --> E[Testo in paragrafi]
    M -- Whisper locale --> W1[Decodifica in PCM<br>mono a 16 kHz]
    W1 --> W2[whisper.cpp con Metal]
    W2 --> E
    E --> R{Revisione<br>accesa?}
    R -- no --> F[~/Documents/Trascrizioni/nome.txt]
    R -- sì --> P[Pezzi da ~1.000 parole<br>al primo servizio con chiave]
    P -- errore o credito finito --> P2[Servizio successivo]
    P2 --> F
    P --> F
```

### Deepgram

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

### Whisper locale

L'audio viene decodificato con AVFoundation in campioni Float32, mono, a 16 kHz, e passato a `whisper_full` con questi parametri:

| Parametro | Valore | Effetto |
| --- | --- | --- |
| Strategia | ricerca a fascio, ampiezza 5 | Come il Whisper originale: più preciso della ricerca greedy |
| `language` | `auto`, `it`, `en`, … | Riconoscimento automatico o lingua scelta a mano |
| `no_context` | `true` | Ogni finestra di 30 secondi non eredita il testo precedente: meno ripetizioni a catena |
| `suppress_nst` | `true` | Niente token che non sono parlato |
| `use_gpu`, `flash_attn` | `true` | Calcolo su Metal |

L'unica connessione di rete di Whisper locale è il download del modello da `huggingface.co`, a una revisione fissa del repository.

## Privacy

- Con **Whisper locale** i file non lasciano il Mac: la trascrizione avviene interamente sul computer, anche senza connessione.
- Con **Deepgram** i file che trascrivi vengono inviati a Deepgram e a nessun altro. Valgono le [condizioni di Deepgram](https://deepgram.com/privacy) su come li tratta.
- Con la **revisione del testo** accesa, il testo trascritto (non l'audio) viene inviato al servizio di AI in uso: OpenAI, Anthropic, Google o DeepSeek, secondo l'ordine scelto. Con **Ollama** resta sul Mac, o va al computer della rete di cui hai scritto l'indirizzo. Valgono le condizioni di ciascun servizio. Con OpenAI la richiesta chiede di non conservare la risposta (`store: false`).
- La chiave API è custodita nel Portachiavi di login del Mac. Non viene scritta in file, preferenze o log.
- L'audio estratto dai video è un file temporaneo, cancellato appena finito il caricamento.
- Non c'è telemetria: oltre a Deepgram e ai servizi di AI che hai configurato, l'app contatta Hugging Face, solo quando scarichi un modello, e GitHub, per leggere l'ultima release e scaricarla quando premi **Installa**. La richiesta a GitHub non contiene dati tuoi.

## Struttura del progetto

È un pacchetto Swift con una sola dipendenza: il framework precompilato di whisper.cpp, scaricato da SwiftPM dalle [release ufficiali](https://github.com/ggml-org/whisper.cpp/releases) e controllato con il suo checksum.

```
Sources/
  SbobinaKit/               logica e interfaccia
    Deepgram/               client HTTP, modelli, errori
    Whisper/                motore locale, decodifica dell'audio, catalogo e download dei modelli
    Revision/               revisione del testo con l'AI: servizi, pezzi, passaggio al successivo
    Update/                 controllo delle release su GitHub e installazione degli aggiornamenti
    Views/                  viste SwiftUI del popover
    AppModel.swift          stato dell'app: coda, motore, saldo, impostazioni
    Media.swift             riconoscimento dei formati, estrazione dell'audio
    TranscriptStore.swift   salvataggio dei file di testo
    SecretStore.swift       Portachiavi
    LoginItem.swift         avvio al login
  Sbobina/                  l'app: icona nella barra dei menu, popover, notifiche
  Snapshots/                genera le immagini di questo README
Tests/SbobinaKitTests/      test
Resources/                  Info.plist e icona
scripts/                    compilazione, icona, firma delle release, finti server Deepgram, AI e GitHub
.github/workflows/          pubblicazione delle release
```

L'interfaccia è SwiftUI dentro un `NSPopover` agganciato a un `NSStatusItem`. Non c'è un progetto Xcode: `scripts/build-app.sh` compila con SwiftPM, assembla il bundle `.app` e ci copia `whisper.framework` in `Contents/Frameworks`.

## Sviluppo

```bash
make test        # esegue i test
make app         # compila build/Sbobina.app
make dist        # compila e comprime l'app in build/Sbobina.zip
make snapshots   # rigenera le immagini del README
make icon        # rigenera l'icona da scripts/make-icon.swift
```

### Provare Whisper sul serio

I test normali usano un finto Whisper. Due test facoltativi usano quello vero:

```bash
# Scarica davvero il modello più piccolo (148 MB) e ne verifica l'impronta
SBOBINA_TEST_DOWNLOAD=1 swift test --filter realDownload

# Trascrive un file con un modello già scaricato
SBOBINA_WHISPER_MODEL=~/Library/Application\ Support/Sbobina/Modelli/ggml-base.bin \
SBOBINA_WHISPER_AUDIO=prova.m4a \
swift test --filter realTranscription
```

### Pubblicare una release

Il workflow [`.github/workflows/release.yml`](.github/workflows/release.yml) esegue i test, compila l'app, la comprime e la pubblica tra le release di GitHub, con le note generate dai commit e dalle pull request dall'ultima versione. Si avvia in due modi:

```bash
git tag v1.1.0
git push origin v1.1.0
```

oppure da *Actions › Release › Run workflow*, scrivendo la versione: il tag viene creato sul commit scelto. La versione del tag finisce nell'`Info.plist` dell'app, il numero dell'esecuzione diventa il numero di build.

Senza altro l'app è firmata ad hoc, e chi la scarica deve autorizzarla al primo avvio. In più l'aggiornamento dall'app rifiuta una release firmata ad hoc quando la versione installata ha un certificato. Per firmare le release con il tuo certificato basta un comando, una volta sola:

```bash
./scripts/setup-release-signing.sh
```

Lo script sceglie il primo certificato *Developer ID Application* o *Apple Development* del Portachiavi, lo esporta con una password casuale (macOS chiede il permesso di esportare la chiave privata) e lo carica nei segreti del repository con `gh`. Il file `.p12` resta in una cartella temporanea, cancellata alla fine. Un certificato *Apple Development* scade dopo un anno: quando lo rinnovi, rilancia lo script.

Con un certificato *Developer ID* l'app può anche essere notarizzata da Apple. Questi sono tutti i segreti del repository (*Settings › Secrets and variables › Actions*):

| Segreto | Contenuto |
| --- | --- |
| `MACOS_CERTIFICATE` | Il certificato *Developer ID Application* o *Apple Development* esportato in `.p12`, codificato in base64 |
| `MACOS_CERTIFICATE_PASSWORD` | La password del `.p12` |
| `APPLE_ID` | L'Apple ID dell'account sviluppatore |
| `APPLE_TEAM_ID` | Il Team ID, 10 caratteri |
| `APPLE_APP_PASSWORD` | Una password per app, generata su [appleid.apple.com](https://appleid.apple.com) |

Con i primi due l'app viene firmata con il certificato (con hardened runtime, se è Developer ID); con tutti e cinque e un certificato Developer ID viene anche notarizzata e il ticket viene allegato all'app.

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

Opzioni utili del finto server Deepgram: `--upload 8` rallenta la ricezione per osservare la barra di avanzamento, `--processing 5` allunga la finta elaborazione. Le chiavi `invalid` e `member` simulano una chiave rifiutata e una senza accesso al saldo.

### Provare la revisione del testo

`scripts/mock-llm.py` imita i servizi di AI, ognuno con il suo formato, Ollama compreso. La sua "revisione" toglie le esitazioni e sistema maiuscole e punti, quanto basta per vedere il percorso completo:

```bash
python3 scripts/mock-llm.py --fail openai=credit
defaults write io.github.bonciarello.Sbobina revisionBaseURL http://127.0.0.1:18767
```

Riavvia Sbobina, accendi la revisione e metti una chiave qualsiasi a OpenAI e a DeepSeek: con `--fail openai=credit` il primo risponde «credito esaurito» e il testo passa a DeepSeek. I guasti possibili sono `credit`, `key`, `rate` e `server`, per servizio (`--fail openai=credit,deepseek=key`); la chiave `invalid` viene sempre rifiutata. Il finto DeepSeek ha anche un saldo (`--balance 8.42`), che scende di un centesimo a ogni pezzo riletto. Per il finto Ollama scrivi `127.0.0.1:18767` come indirizzo nella sua scheda: offre due modelli, e `--fail ollama=model` simula un modello non installato. Alla fine:

```bash
defaults delete io.github.bonciarello.Sbobina revisionBaseURL
```

Anche qui solo `localhost` o `127.0.0.1`: le chiavi non possono finire altrove.

### Provare gli aggiornamenti

`scripts/mock-releases.py` fa la parte di GitHub: annuncia una release e serve il suo archivio. Così il percorso completo, dal riquadro nel popover al riavvio, si prova senza pubblicare niente:

```bash
# L'app installata, e un archivio con una versione più alta
APP_VERSION=1.2.0 make install
APP_VERSION=1.2.1 ./scripts/build-app.sh
ditto -c -k --keepParent build/Sbobina.app /tmp/Sbobina-1.2.1.zip

python3 scripts/mock-releases.py /tmp/Sbobina-1.2.1.zip --version 1.2.1
defaults write io.github.bonciarello.Sbobina updatesBaseURL http://127.0.0.1:18766
```

Riavvia Sbobina e apri il popover: dopo qualche secondo compare il riquadro. Con `--no-digest` il finto GitHub omette l'impronta e l'app usa il file `.sha256`, come per le release più vecchie. Alla fine:

```bash
defaults delete io.github.bonciarello.Sbobina updatesBaseURL
```

Anche qui l'app accetta solo `localhost` o `127.0.0.1`.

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
Il motore non ha trovato parole: il file è muto, troppo breve o in una lingua diversa da quella impostata. Prova con *Automatica*.

**«Whisper locale non legge questo formato».**
macOS non sa decodificare il file (succede con MKV e WebM). Convertilo in M4A, per esempio con `ffmpeg -i file.webm file.m4a`, oppure passa a Deepgram per quel file.

**Il download del modello si ferma con un errore.**
Controlla la connessione e lo spazio libero, poi premi di nuovo **Scarica**: il download riparte da capo. «Il file scaricato è danneggiato» vuol dire che l'impronta non corrisponde, di solito per una connessione interrotta.

**Whisper è lento.**
Prova una qualità più bassa: *Accurata* è di solito il miglior compromesso, *Massima* è molto più pesante. Il primo file di una coda richiede qualche secondo in più per caricare il modello.

**«Senza revisione» in arancione sotto un file.**
Nessun servizio è riuscito a rileggere il testo, quindi è stato salvato quello originale. Il messaggio dice il motivo per ogni servizio: *credito esaurito* (ricarica l'account), *chiave non valida* (incollane una nuova), *modello non disponibile* (controlla il nome nel campo **Modello**), *troppe richieste* (riprova più tardi). Con «aggiungi una chiave o attiva Ollama nelle Impostazioni» la revisione è accesa ma nessun servizio è pronto. Con Ollama, *Ollama non risponde, è aperto?* vuol dire che l'app Ollama è chiusa o che l'indirizzo è sbagliato; *modello non disponibile* che il modello scelto non è più installato (`ollama list` mostra quelli presenti).

**La revisione ha cambiato troppo il testo.**
Passa a *Pulizia leggera*, che tiene le stesse parole nello stesso ordine. Se succede anche così, prova un altro servizio o un modello più grande.

**«La nuova versione non ha la stessa firma di questa».**
La release è firmata con un certificato diverso da quello dell'app installata, oppure ad hoc. Succede se il workflow non ha i segreti di firma o se hai cambiato certificato. Lancia `./scripts/setup-release-signing.sh` e pubblica di nuovo; intanto puoi installare la release a mano dalla sua pagina.

**«Non è possibile sostituire Sbobina in questa cartella».**
L'utente con cui usi il Mac non può scrivere nella cartella dell'app (per esempio se `/Applications/Sbobina.app` è stata copiata da un altro utente). Scarica la release a mano e sostituisci l'app dal Finder.

**L'app non parte al login.**
Controlla che sia in `/Applications` e che l'interruttore *Apri al login* sia attivo. Se l'hai disattivata da *Impostazioni di Sistema › Generali › Elementi login*, riattivala lì.

## Disinstallazione

```bash
make uninstall
```

Rimuove l'app da `/Applications`. Prima di farlo puoi togliere la chiave dal Portachiavi con **Rimuovi** nelle impostazioni. I modelli Whisper restano in `~/Library/Application Support/Sbobina`: cancellali da lì, o con **Elimina** nelle impostazioni prima di disinstallare. Le trascrizioni in `Documenti/Trascrizioni` restano dove sono.

## Licenza

[MIT](LICENSE)
