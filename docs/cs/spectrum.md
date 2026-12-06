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
| **Flex SmartSDR (panadapter)** | Panadapter rádia FlexRadio v síti (viz [níže](#panadapter-flex-smartsdr)). |
| **Airspy HF+ přes SpyServer** | Řádky FFT ze serveru SpyServer (streamovací server Airspy pro Airspy HF+ a další zařízení Airspy a RTL-SDR) přes TCP. Viz [SpyServer](#spyserver). |
| **Ukázkové pásmo (bez rádia)** | Pásmo generované softwarově: šum s nosnými na mřížce, část z nich klíčovaná. Nepotřebuje rádio, zvukovou kartu ani síť; hodí se k vyzkoušení zobrazení, voleb a ladění a k snímkům obrazovky. |

Ať je zdroj jakýkoli, kreslí ho stejná linka: doznívající čára, šum a práh signálu, detekce a značky signálů, zoom,
paleta vodopádu, spoty z clusteru a ladění klikem.

Zdroj jiný než audio přijímače nese frekvence na pásmu, takže zobrazení v každém režimu značí frekvenci příjmu
(žlutá čára) a vysílací frekvenci splitu (červená čára) a ukazuje celé rozpětí, které zdroj pokrývá; zoom
(**−** / **+**) ho zužuje kolem frekvence příjmu.

Problémy zdroje se ukážou v řádku nad panely: zdroj, který se nespustí nebo ztratí spojení, je tam červeně jmenován
a okno zůstane otevřené.

### Panadapter Flex SmartSDR

Vyberte **Flex SmartSDR (panadapter)** a do **Adresa rádia Flex** zadejte adresu rádia (`192.168.1.50`, případně
`host:port`, když příkazový port není obvyklých 4992). MCL pak

1. otevře příkazový kanál TCP rádia a přihlásí se jako klient (`client gui`);
2. otevře UDP socket na volném portu a oznámí ho rádiu (`client udpport`);
3. přihlásí odběr stavu panadapterů (`sub pan all`) a vytvoří panadapter (`display panafall create …`) vycentrovaný
   na frekvenci příjmu rigu s rozpětím z **Rozpětí zdroje**, pak mu nastaví velikost a rozsah úrovní
   (`display panafall set …`);
4. čte FFT data panadapteru z proudu UDP (pakety VITA-49) a skládá řádky, které rádio může rozdělit do více
   datagramů. Řádek, o jehož datagram se cestou přišlo, se zahodí a nezobrazí se napůl; nahradí ho další úplný.

Panadapter sleduje rig: když frekvence příjmu opustí prostřední polovinu rozpětí, nastaví se střed znovu na ni, a
změněné **Rozpětí zdroje** se pošle rádiu. Okno kreslí řádky stejným zobrazením, značkami, spoty a laděním jako každý
jiný zdroj; klik ladí rig cestou CAT v MCL (vlastní panadapter rádia se neladí). Zavření okna nebo výběr jiného zdroje
panadapter odstraní a obě spojení zavře. Odmítnutý příkaz, ztracené spojení nebo panadapter zrušený rádiem je červeně
jmenován v řádku nad panely.

Poznámky:

- Rádio musí být v síti dosažitelné a UDP port, který MCL otevře, nesmí blokovat firewall.
- Úrovně jsou vlastní vykreslení rádia: rádio posílá každý zásobník jako pixelový řádek svého panadapteru, který MCL
  lineárně převádí na rozsah úrovní, o který požádalo (−130 … −50 dBm, 700 řádků). Absolutní dBm jsou proto
  přibližné; relativní úrovně, signály a šum jsou správně.
- Nic se nevysílá do éteru. Očekává se SmartSDR verze 3 nebo novější (více GUI klientů najednou).

### Rozpětí zdroje

U zdroje, který umí změnit rozpětí (ukázkové pásmo, panadapter Flex a SpyServer; scope Icomu používá rozpětí nastavené na rádiu), nabízejí volby **Rozpětí zdroje** (50 kHz … 5 MHz). Pásmo
je vycentrované na frekvenci příjmu rigu; bez frekvence z rigu leží na 14,100 MHz. Nejširší rozpětí, které rádio Flex přijme, závisí na modelu.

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
