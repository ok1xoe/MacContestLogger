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
| **Scope Icomu přes CI-V** | Spektrální scope IC-7300, IC-7610 nebo IC-785x, čtený přes vlastní sériový port CI-V (viz níže). |
| **Ukázkové pásmo (bez rádia)** | Pásmo generované softwarově: šum s nosnými na mřížce, část z nich klíčovaná. Nepotřebuje rádio, zvukovou kartu ani síť; hodí se k vyzkoušení zobrazení, voleb a ladění a k snímkům obrazovky. |

Ať je zdroj jakýkoli, kreslí ho stejná linka: doznívající čára, šum a práh signálu, detekce a značky signálů, zoom,
paleta vodopádu, spoty z clusteru a ladění klikem.

Zdroj jiný než audio přijímače nese frekvence na pásmu, takže zobrazení v každém režimu značí frekvenci příjmu
(žlutá čára) a vysílací frekvenci splitu (červená čára) a ukazuje celé rozpětí, které zdroj pokrývá; zoom
(**−** / **+**) ho zužuje kolem frekvence příjmu.

Problémy zdroje se ukážou v řádku nad panely: zdroj, který se nespustí nebo ztratí spojení, je tam červeně jmenován
a okno zůstane otevřené.

### Rozpětí ukázkového pásma

U zdroje, který umí změnit rozpětí (dnes ukázkové pásmo; scope Icomu používá rozpětí nastavené na rádiu), nabízejí volby **Rozpětí zdroje** (50 kHz … 5 MHz). Pásmo
je vycentrované na frekvenci příjmu rigu; bez frekvence z rigu leží na 14,100 MHz.

## Scope Icomu přes CI-V

IC-7300, IC-7610 a IC-785x posílají obraz svého spektrálního scope přes CI-V: příkaz `27 00` nese jeden řádek
rozdělený do číslovaných rámců (první řádek popisuje — režim Center se středem a polovinou rozpětí, nebo Fixed
s dolní a horní hranou, a příznak mimo rozsah —, ostatní nesou průběh, jeden bajt 0…160 na bod), poté co byl scope
a jeho výstup dat zapnut příkazy `27 10 01` a `27 11 01`. MCL tyto rámce dekóduje a řádek ukáže v zobrazení jako
každý jiný zdroj s pásmem: rozpětí a režim jsou ty z rádia, takže rozpětí se nastavuje na rádiu (*Rozpětí zdroje* se
nenabízí).

**Vlastní sériový port.** `rigctld` drží CAT port a příkazy rigu, které MCL používá, scope nezpřístupňují, proto tento
zdroj otevírá druhé spojení CI-V. Musí to být port, který `rigctld` nepoužívá:

- IC-7610 a IC-785x mají dva USB sériové porty; CAT dejte jednomu a scope druhému (v menu rádia nastavte u toho portu
  *CI-V USB Port* / rychlost).
- IC-7300 má jediný USB sériový port. Pokud ho používá `rigctld`, scope potřebuje zdířku REMOTE s převodníkem úrovní
  CI-V na druhém sériovém portu, jinak MCL nemůže číst scope současně s CAT.

Ve **Volby → Zdroj a síť** po výběru *Scope Icomu přes CI-V*:

- **Sériový port scope**: port (menu **Porty** vypíše nalezené porty; do pole lze zadat libovolnou cestu). Bez portu se
  zdroj nespustí a řekne to v řádku nad panely.
- **Rychlost portu scope (baud)**: výchozí 115200; musí odpovídat nastavení tohoto portu v rádiu.
- **Adresa CI-V rádia (hex)**: `94` IC-7300, `98` IC-7610, `8E` IC-7850 / IC-7851 (menu **Předvolba rádia** vyplní
  adresu a 115200 baud); změňte ji, pokud byla změněna *CI-V Address* v rádiu. Čte se jen hlavní scope.

Změna portu, rychlosti nebo adresy spojení restartuje. Spuštění zdroje zapne scope rádia a výstup jeho dat; výběr
jiného zdroje nebo zavření okna výstup dat vypne a port zavře.

Co zobrazení ukazuje: úrovně jsou výšky z displeje rádia (0…160) převedené na 0,5 dB na jednotku, výšky signálů jsou
tedy relativní (šum a práh fungují jako u každého zdroje) a nejde o kalibrované dB. Vodopád a značky signálů nad nimi
fungují jako u každého zdroje s pásmem. Řádek, kterému chybí rámec, se zahodí a zůstane poslední dobrý; v režimu Fixed
s laděním mimo hrany rádio průběh neposílá a řádek nad panely to řekne. Při vytažení kabelu nebo chybě portu se zdroj
zastaví a ukáže důvod; zdroj vyberte znovu (nebo okno znovu otevřete) a spustí se.

Neověřeno na rádiu: rozložení rámců vychází z dokumentace CI-V rádií a bylo zkoušeno jen na syntetických a ručně
sestavených rámcích. Otevřené body: přesné chování zapnutí scope a rozpětí u každého modelu, výchozí rychlost
a adresa CI-V konkrétního kusu a jak rychle řádky přes skutečné spojení chodí.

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
