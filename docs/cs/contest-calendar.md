# Kalendář závodů

**Závod → Kalendář závodů…** otevře kalendář nadcházejících radioamatérských závodů: jejich termíny v UTC i v místním
čase, pořadatele, odkaz na pravidla a, pokud pro závod MacContestLogger má definici, tlačítko, které pro něj připraví
nový deník.

Kalendář se zveřejňuje spolu s definicemi závodů (`contest-data/calendar/calendar.json` v repozitáři projektu) a
před zveřejněním se kontroluje stejně jako definice (viz [Server závodů: návrh](contest-server.md)). Program si
poslední stažený kalendář ukládá do své datové složky (`contest-calendar/`), takže okno funguje i bez připojení.

## Okno

- **Horní lišta**: přepínač **Kontrolovat kalendář závodů**, tlačítko **Zkontrolovat nyní** a výsledek poslední
  kontroly (nebo kdy byl kalendář naposledy zkontrolován). Vpravo jsou tlačítka velikosti písma jako v každém okně.
- **Filtry**: **Pásmo** (jedno pásmo nebo všechna), **Mód** (jeden druh provozu nebo všechny), **Období** (příštích
  7, 30, 90 nebo 365 dní, nebo vše dopředu) a **Hledat** (část názvu, pořadatele, id události nebo id definice
  závodu; na velikosti písmen a diakritice nezáleží).
- **Seznam** (vlevo): závody, které ještě neskončily, seřazené podle začátku v UTC. Každý řádek ukazuje název,
  začátek v UTC (`Z`), druhy provozu a pásma. Právě probíhající závod zůstává v seznamu až do konce.
- **Detail** (vpravo) závodu vybraného v seznamu:
  - **Termín (UTC)** a **Termín (místní čas, …)**: každá provozní perioda od začátku do konce, v UTC a v časovém
    pásmu vašeho Macu;
  - pořadatel, sponzor, jak se závod opakuje, pásma, druhy provozu, krátké shrnutí výměny a násobičů a verze
    pravidel;
  - **Zdroj**: odkud záznam pochází (například od pořadatelů závodu). Ukazuje se u každého závodu;
  - **Otevřít pravidla** otevře stránku pravidel v prohlížeči;
  - **Vytvořit závod** (viz níže).

Pokud okno hlásí, že kalendář zatím není k dispozici, žádný kalendář ještě nebyl zveřejněn ani stažen.

## Vytvoření závodu z kalendáře

**Vytvořit závod** otevře obvyklé okno **Nový závod** s již vybranou definicí závodu a vyplněným začátkem a koncem
(UTC). Zkontrolujte kategorie a odesílanou výměnu a okno potvrďte jako obvykle.

Tlačítko je dostupné jen tehdy, když MacContestLogger pro závod definici má; jinak je šedé a jeho nápověda to
vysvětlí. Pokud kalendář uvádí definici, kterou program ještě nemá, nabídne detail také **Aktualizovat definice
z internetu**: stáhne jen definici tohoto závodu a soubory, které potřebuje (jeho sady násobičů, jejich seznamy hodnot a
seznam členů), ne všechny definice (**Nástroje → Aktualizovat definice z internetu** i tlačítko u oznámení o změně
pravidel aktualizují dál vše). Lokálně upravený soubor zůstane. Okno s výpisem průběhu ukazuje, co se právě děje,
a na konci souhrn; má tlačítko **Zrušit**.

Závod, který definici má (zveřejněnou, právě staženou nebo vámi k němu přiřazenou), má v detailu také tlačítko
**Zobrazit / upravit definici**. Otevře editor definic s touto existující definicí načtenou ze souboru; žádná nová
definice se nezakládá. Má-li v editoru jiná definice neuložené změny, editor nepřepne a v patičce uvede, která definice
je neuložená a že ji můžete uložit (**Uložit**) nebo změny zahodit (**Zahodit změny**).

Mnohé týdenní a měsíční sprinty a testy z kalendáře mají definici (například Weekly RTTY Test, K1USN Slow
Speed Test, NCCC Sprint, Wednesday Mini-Test a PRO CW Contest), stejně jako mnoho národních závodů.

Nástroj kalendáře (`mcl-calendar`) propojí událost s definicí, když se název události, porovnaný tak, jak se názvy
závodů porovnávají všude jinde (na velikosti písmen, interpunkci, letopočtech a výplňových slovech nezáleží), přesně
shoduje s názvem jedné zveřejněné definice. Název, který sdílejí dvě definice, nepropojí nic, a výslovná položka
`definitionLinks` v `sources.json` má vždy přednost. Definice přidaná do `contest-data/contests` se tak zachytí při
příštím crawlu bez úpravy odkazů.

### Závod bez definice

U ostatních, například sprinty SKCC, NAQCC nebo QRP fox hunty, detail uvede, že program zatím definici tohoto
závodu nemá. Když kalendář ví, kterému obecnému typu pravidla odpovídají (například **DXSERIAL**, RST a pořadové
číslo, u většiny malých sprintů, nebo **VHFDX** u závodů s výměnou lokátorů), text tento typ jmenuje. **Vytvořit
závod** zůstane vidět a šedé a **Otevřít definici závodu** otevře editor definic s novou, neuloženou definicí:

- vychází z obecné definice, které pravidla odpovídají (z vlastní šablony editoru, když kalendář žádnou neuvádí);
  výměna a bodování jsou tedy výchozí bod, ne skutečná pravidla závodu: před použitím je zkontrolujte podle
  pravidel;
- nese název závodu, id odvozené z názvu (volné: je-li obsazené, přidá se `-2`, `-3`…) a pásma a druhy provozu,
  které kalendář u závodu uvádí.

Uložte ji tlačítkem **Uložit** nebo **Uložit a přenačíst závody**; definice založená z kalendáře se přenačte vždy.
Od té chvíle je definice k dispozici v **Nový závod** a **Vytvořit závod** je aktivní pro tento závod i pro každý
jeho další termín v kalendáři. Vazba mezi názvem závodu a vaší definicí se uchovává v nastavení programu na tomto
počítači (`calendarDefinitionLinks`); definice, kterou projekt později zveřejní pro stejný závod, má přednost, a vazba
na smazanou definici se ignoruje. Editor odmítne začít novou definici, dokud jiná má neuložené změny.

## Upozornění na změny závodu

Každá kontrola porovná uložený kalendář s novým. Když se u sledovaného závodu změní **termín** nebo **pravidla**
(jejich odkaz, verze nebo kontrolní součet dokumentu pravidel), program vás upozorní:

- oznámením nahoře v okně kalendáře (kliknutím se závod zobrazí, křížek oznámení skryje);
- řádkem ve stavovém řádku hlavního okna;
- řádkem ve zprávách programu v okně **Info**.

Závod sledujete, když jeho definice patří otevřenému závodu nebo kterémukoli závodu v aktuální databázi. Změny
závodů, které už skončily, se nehlásí, a první stažení (není s čím porovnat) žádná upozornění nevyvolá.

Když se změnila pravidla sledovaného závodu, oznámení nabídne **Aktualizovat definice z internetu**: správci po
přečtení nových pravidel definici upraví, takže může být zveřejněna novější.

## Nastavení

- **Kontrolovat kalendář závodů** (v okně kalendáře, standardně zapnuto): při spuštění se program na nový kalendář
  zeptá nejvýš jednou denně. Server se ptá s ETagem uložené kopie, takže nezměněný kalendář se znovu nestahuje.
  Přepínač se ukládá s ostatním nastavením.
- **Zkontrolovat nyní** se zeptá hned, i když je přepínač vypnutý.

Nepovedená kontrola (bez připojení, chyba serveru, soubor, který nejde přečíst) ponechá kalendář, který už máte.
S nastavenou proměnnou prostředí `MCL_INERT_NETWORK` se nic nestahuje a okno ukazuje uloženou kopii.
