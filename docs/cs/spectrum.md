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
| **Ukázkové pásmo (bez rádia)** | Pásmo generované softwarově: šum s nosnými na mřížce, část z nich klíčovaná. Nepotřebuje rádio, zvukovou kartu ani síť; hodí se k vyzkoušení zobrazení, voleb a ladění a k snímkům obrazovky. |

Ať je zdroj jakýkoli, kreslí ho stejná linka: doznívající čára, šum a práh signálu, detekce a značky signálů, zoom,
paleta vodopádu, spoty z clusteru a ladění klikem.

Zdroj jiný než audio přijímače nese frekvence na pásmu, takže zobrazení v každém režimu značí frekvenci příjmu
(žlutá čára) a vysílací frekvenci splitu (červená čára) a ukazuje celé rozpětí, které zdroj pokrývá; zoom
(**−** / **+**) ho zužuje kolem frekvence příjmu.

Problémy zdroje se ukážou v řádku nad panely: zdroj, který se nespustí nebo ztratí spojení, je tam červeně jmenován
a okno zůstane otevřené.

### Rozpětí ukázkového pásma

U zdroje, který umí změnit rozpětí (dnes ukázkové pásmo), nabízejí volby **Rozpětí zdroje** (50 kHz … 5 MHz). Pásmo
je vycentrované na frekvenci příjmu rigu; bez frekvence z rigu leží na 14,100 MHz.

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
