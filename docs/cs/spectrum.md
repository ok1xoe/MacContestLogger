# Zobrazení spektra a zdroje spektra

Zobrazení spektra je okno otevřené přes **Okno → Vodopád**: nahoře panel spektra, pod ním vodopád. Jeho panely,
akce myší, značky signálů, spoty a volby popisuje stránka [Vodopád a audio přijímače](waterfall.md). Tato stránka
popisuje, odkud se řádky zobrazení berou.

## Zdroje

Zobrazení kreslí řádky úrovní (dB na zásobník, každý zásobník na nějaké frekvenci). **Volby → Zdroj a síť → Zdroj
spektra** vybírá, odkud přicházejí:

| Zdroj | Co to je |
|---|---|
| **Audio přijímače** | FFT 0–3 kHz ze zvukového vstupu přijímače (výchozí). |
| **Externí přes UDP** | Široké spektrum, které posílá jiný program ve formátu spektra N1MM (CW Skimmer, SDR program, jiný logger). |
| **Airspy HF+ přes SpyServer** | Řádky FFT ze serveru SpyServer (streamovací server Airspy pro Airspy HF+ a další zařízení Airspy a RTL-SDR) přes TCP. Viz [SpyServer](#spyserver). |
| **Ukázkové pásmo (bez rádia)** | Pásmo generované softwarově: šum s nosnými na mřížce, část z nich klíčovaná. Nepotřebuje rádio, zvukovou kartu ani síť; hodí se k vyzkoušení zobrazení, voleb a ladění a k snímkům obrazovky. |

Ať je zdroj jakýkoli, kreslí ho stejná linka: doznívající čára, šum a práh signálu, detekce a značky signálů, zoom,
paleta vodopádu, spoty z clusteru a ladění klikem.

Zdroj jiný než audio přijímače nese frekvence na pásmu, takže zobrazení v každém režimu značí frekvenci příjmu
(žlutá čára) a vysílací frekvenci splitu (červená čára) a ukazuje celé rozpětí, které zdroj pokrývá; zoom
(**−** / **+**) ho zužuje kolem frekvence příjmu.

Problémy zdroje se ukážou v řádku nad panely: zdroj, který se nespustí nebo ztratí spojení, je tam červeně jmenován
a okno zůstane otevřené.

### Rozpětí zdroje

U zdroje, který umí změnit rozpětí (ukázkové pásmo a SpyServer), nabízejí volby **Rozpětí zdroje** (50 kHz … 5 MHz).
Pásmo je vycentrované na frekvenci příjmu rigu; bez frekvence z rigu leží na 14,100 MHz.

## SpyServer

Jako zdroj vyberte **Airspy HF+ přes SpyServer** a ve stejné části voleb zadejte **host** a **port** serveru (výchozí
5555). Okno musí být otevřené: spojení se naváže, když je zdroj vybraný a okno otevřené, a zavře se se zavřením okna
nebo s výběrem jiného zdroje. Změna hostu nebo portu přesune běžící spojení na novou adresu. Spojení se navazuje na
vlastním vlákně, takže okno na něj nečeká; odmítnuté spojení, server, který je obsazený nebo nemá zařízení, server
s jinou verzí protokolu i spojení, které ztichne, jsou jmenovány v řádku nad panely. S `MCL_INERT_NETWORK=1` se
žádné spojení nenaváže.

- **Odkud se FFT bere.** FFT počítá server; MCL si říká o jeho 8bitový proud FFT s 1024 zásobníky na řádek a bajty
  převádí na dB. Režim serveru, který nese FFT, nese i malý proud IQ; MCL ho čte a zahazuje. Vlastní FFT z IQ MCL
  nepočítá.
- **Okno a rozpětí.** Okno FFT serveru je šířka pásma zařízení půlená libovolněkrát (u Airspy HF+ 660 kHz, 330 kHz,
  165 kHz, …). Zdroj si říká o nejužší okno, které pokryje **Rozpětí zdroje** (širší rozpětí, než zařízení nabízí,
  ukáže celou šířku pásma), a 1024 zásobníků položí na pásmo kolem frekvence příjmu rigu.
- **Sledování rigu.** Okno se posune, když frekvence příjmu opustí prostřední polovinu okna, nejvýš osmkrát za
  sekundu; změna rozpětí ho posune hned. První řádky po posunu mohou být ještě ze starého okna, proto zobrazení
  při posunu maže historii.
- **Řízení.** MCL nikdy nemění zesílení zařízení a nastavuje jen vlastní okno FFT. Když má řízení zařízení jiný
  klient serveru, může se okno posouvat jen v tom, co zařízení přijímá; zdroj ho tam drží.
- **Úrovně.** Bajty se lineárně mapují na 140 dB pod plným rozsahem zařízení; úrovně nejsou kalibrované, zobrazení
  používá tvar a úroveň šumu.
- **Rychlost řádků.** Určuje provozovatel serveru (výchozí 15 řádků za sekundu); zobrazení ji měří.

## Volby nezávislé na zdroji

- **Držet špičky (oranžová čára)**: nejvyšší úroveň každého zásobníku zůstává jako čára nad spektrem, dokud ji
  nesmažete tlačítkem **Smazat špičky** (nebo dokud se nezmění zdroj, počet zásobníků nebo — při *Při ladění vymazat
  spektrum* — frekvence). Doznívající (modrá) čára dál padá podle **Doznívání signálu**.
- **Referenční úroveň**, **práh** a **rozsah dB**: kolečko myši nad spektrem (viz [Myš](waterfall.md#myš)).
- Barevná paleta vodopádu je pro každý zdroj stejná.

## Ladění a spoty

Klik na spektrum nebo vodopád ladí rig běžnou cestou CAT v MCL (stejně jako u audia přijímače; se zapnutým
*Klik přichytí na signál* na střed nejbližšího signálu do ±2 kHz). Spoty z clusteru a lokální spoty v zobrazeném
rozsahu se kreslí na své frekvenci; klik na značku jde na spot. Okno nic nevysílá.

## Přidání zdroje (pro vývojáře)

Zdroj implementuje protokol `SpectrumSource` v `MCLCore`:

- `latestFrame(tuning:)` vrací nejnovější řádek (`SpectrumFrame`: počáteční frekvence, krok zásobníku v Hz, úrovně v
  dB) se sériovým číslem rostoucím s každým novým řádkem a `waterfallRows()` poslední řádky normalizované na 0…1;
- `secondsPerFrame` je čas mezi řádky (obnovovací rychlost je jeho převrácená hodnota);
- `start()` / `stop()` otevírají a zavírají, co zdroj potřebuje (spojení, port); `start()` může vyhodit chybu a
  `lastError` hlásí pozdější selhání;
- `supportsSpan` a `configure(spanHz:)` pro zdroje, jimž lze rozpětí zadat.

Pak se přidá do `SpectrumSourceRegistry` pomocí `SpectrumSourceDescriptor` (id uložené ve volbách, název v nabídce
a továrna). Zobrazení, jeho volby a testy s ukázkovým pásmem na něm fungují bez dalších úprav. Zdroj musí jít testovat
bez hardwaru: dejte mu transport jako port a v testech použijte atrapu, jako ukázkové pásmo bere hodiny jako parametr.
