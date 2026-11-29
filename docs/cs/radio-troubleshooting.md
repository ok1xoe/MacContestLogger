# Rádio se nepřipojí

Když se CAT nepřipojí, nebo se připojí, ale rádio neodpovídá, začněte dvěma nástroji:

- **Test spojení** v okně **CAT log** (Okno → CAT log). Ověří po krocích: sériový port existuje, rigctld odpovídá,
  rádio odpovídá, kmitočet se načte a model, který hlásí rigctld, odpovídá nastavení v MCL. U každého neúspěšného
  kroku poradí, co zkontrolovat. Test jen čte a nikdy nevysílá.
- Samotný **CAT log**: ukazuje výstup rigctld (`-vvv`), každý příkaz a odpověď a po neúspěšném připojení i co
  zkontrolovat.

Rádio se nastavuje v Nastavení → Hardware → **Set**, nebo **Průvodcem nastavením rádia** na stejné kartě. Viz
[Nastavení](settings.md#volby-rádia-hardware--set).

## Rádio je vypnuté nebo má vypnutý CAT

rigctld běží, ale rádio neodpovídá (test skončí u **Rádio odpovídá**, CAT log ukazuje časové limity `RPRT -5`).

- Zapněte rádio; některá rádia odpovídají na CAT jen úplně zapnutá, ne v pohotovosti.
- Zkontrolujte CAT v menu rádia: CAT/remote zapnuté, u Icomu adresa CI-V (**Icom CI-V adresa** v MCL musí odpovídat
  rádiu, nebo zůstat prázdná pro výchozí hodnotu hamlibu) a **CI-V transceive** podle potřeby.

## Špatný port

Test skončí u **Sériový port**, nebo se rigctld spustí a rádio mlčí.

- Použijte port rádia `/dev/cu.*` (rozbalovací nabídka je vypíše). Port označený `*` byl nastavený, ale teď není k
  dispozici: USB kabel nebo převodník je odpojený.
- Žádný port: připojte USB kabel; některé USB-sériové převodníky potřebují ovladač (Silicon Labs CP210x, FTDI,
  Prolific).
- Rádia s vestavěným USB rozhraním často nabízejí **dva** sériové porty; CAT funguje jen na jednom z nich (který,
  uvádí manuál rádia, např. „Enhanced" a „Standard" u Yaesu). Zkuste ten druhý.

## Špatná rychlost nebo nastavení linky

rigctld se spustí, ale rádio neodpovídá nebo odpovídá nesmysly.

- Rychlost musí odpovídat menu rádia (CAT RATE, CI-V baud rate). Výběr modelu vyplní linku z hamlibu s **nejvyšší**
  rychlostí, kterou rádio umí; pokud je rádio nastavené na nižší, zvolte ji.
- Datové bity, parita, stop bity a řízení toku pocházejí také z hamlibu; měňte je, jen když manuál rádia říká
  jinak. Některá rozhraní potřebují DTR nebo RTS zapnuté (nebo vypnuté) kvůli napájení převodníku úrovní.

## rigctld běží pro jiné rádio

Při připojení k rigctld, který spouštíte sami (**Připojit k běžícímu**), MCL porovná model, který rigctld hlásí, s
modelem v MCL a varuje ve stavovém řádku: *rigctld je nastavený na Kenwood TS-590SG, v MCL je Yaesu FTDX-101D*.
Test spojení ukáže totéž jako varování u **Model rádia**.

- Spusťte rigctld znovu se správným modelem (`rigctld -m <model> …`), nebo ho nechte spouštět aplikaci:
  Nastavení → Hardware → Set → **Spustit rigctld**.
- **rigctld v síti** na kartě Hardware vypíše běžící rigctld i s rádiem, které každý hlásí.

## Port je obsazený

Sériový port smí otevřít jen jeden program. Pokud port rádia už drží WSJT-X, fldigi, flrig, jiný deník nebo jiný
rigctld, rigctld ho neotevře (CAT log ukáže chybu rigctld).

- Zavřete druhý program, nebo rádio sdílejte: spusťte jeden rigctld a všechny programy připojte k němu (v MCL
  **Připojit k běžícímu**, host `localhost`, port 4532; ve WSJT-X rádio „Hamlib NET rigctl").
- Starší rigctld, který zůstal po pádu, port drží: MCL převezme rigctld, který už na jeho portu poslouchá, a CAT log
  to oznámí; jinak ho ukončete (Monitor činnosti, `rigctld`).

## Chybí rigctld

MCL používá `rigctld` z hamlibu v `/opt/homebrew/bin`, `/usr/local/bin` nebo v `PATH`. Bez něj má seznam rádií jen
pár modelů a nic se nepřipojí. Nainstalujte hamlib, např. `brew install hamlib`.

## rigctld na jiném počítači

rigctld na jiném počítači musí poslouchat v síti (`rigctld … -T 0.0.0.0`) a firewall musí pustit port 4532.
**Prohledat lokální síť** na kartě Hardware ho najde.
