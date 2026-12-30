# TOUR — joc de ciclisme per a ZX Spectrum Next

Joc de ciclisme vist des de darrere, estil Tour de França, fet des de zero en
llenguatge màquina Z80/Z80N per a **ZX Spectrum Next** (i clons compatibles
com la **N-Go**). Es juga amb teclat o joystick Kempston i aprofita les
capacitats gràfiques del Next: Layer 2 8bpp amb paleta de 9 bits, sprites
hardware escalats, tilemap de text, copper amb efectes per línia de rastreig,
turbo de CPU i xip AY.

![Cursa](docs/screenshots/race.png)

Més captures a [`docs/screenshots/`](docs/screenshots): títol, mapa
d'etapes, corba, pujada, baixada, classificació general, podi final i final
d'etapa.

## Què inclou

- **5 etapes** seleccionables des d'un mapa de França:
  PLA, COSTES, PIRINEUS, ALPS i RIVIERA, amb distància, amplitud de corba i
  pujades/baixades pròpies; cada etapa afavoreix un perfil de corredor
  (esprint, escalada o rouleur).
- **Carretera amb perspectiva 3D** que gira a esquerra/dreta i fa pujades i
  baixades de muntanya.
- **6 rivals** (LEBLANC, MOREAU, DURAND, LEROY, SIMON, BERNARD) amb mallots
  de colors i un perfil propi (SPRINT, ESCALA o ROULEU) que els dona bonus o
  penalització segons l'etapa. Es simulen tota la cursa sense teleports:
  es poden avançar o embestir, i la posició només canvia quan algú et passa.
- **Públic animat** a les cures (16 espectadors amb tres poses), a més
  d'arbres, senyals de quilòmetres i banderes.
- **HUD** en tilemap: DIST, POS, TIME, SPD i barra d'estamina (STM).
- **Classificació general acumulada** entre etapes, amb títol, posicions,
  corredors, perfil (`TIPUS`) i temps `mm:ss`; accessible en acabar cada
  etapa o amb la tecla `M` des del mapa.
- **So AY**: fanfàrria d'inici i final, ding en avançar un rival i xiulet de
  caiguda.
- **Precisió de maquinari**: el joc arrenca amb el seu propi handler IM 2
  (no depèn de la ROM de NextZXOS) i fixa la CPU a 7 MHz (`NextReg 0x07=1`).

### Controls

| Acció | Tecles | Kempston |
|---|---|---|
| Girar a l'esquerra | `Z` o `O` | Esquerra |
| Girar a la dreta | `X` o `P` | Dreta |
| Començar / esprintar / confirmar | `SPACE` | Foc |
| Obrir la classificació (al mapa) | `M` | — |
| Tornar al mapa / anar al podi | `SPACE` o `M` | Foc |
| Nova temporada (al podi) | `SPACE` | Foc |

- Al **títol**: `SPACE` obre el mapa d'etapes.
- Al **mapa**: `Z`/`X` trien etapa, `SPACE` comença, `M` mostra la
  classificació.
- En **cursa**: mantenir `SPACE` fa esprint (gasta la barra STM, que es
  recupera poc a poc); xocar amb un rival frena i empeny.
- Al **final d'etapa** (`FINISH!`): `SPACE` mostra la classificació
  actualitzada i, tornant a prémer `SPACE`, obre el mapa amb la següent
  etapa seleccionada (les completades surten en cian).
- Després de la **cinquena etapa**, la classificació porta al **podi final**:
  els tres primers pugen als blocs daurat/plata/bronze i el campió vesteix
  el mallot groc. `SPACE` reinicia la temporada (etapes, classificació i
  mallots) i torna al títol.

## Com està fet

El codi és **assemblador Z80/Z80N modular** sota `src/` (`main.asm` inclou la
resta de fitxers amb `INCLUDE`) i genera un binari de 27.392 bytes, sense ROM
ni llibreries externes. Els gràfics, mapes, paletes, sprites i el programa de
copper es generen amb un script Python pur (`tools/gen_assets.py`, sense
dependències) i es guarden comprimits a `assets/`.

### Mapa de memòria

| Adreça / banc | Contingut |
|---|---|
| `0x0000` (banc RAM 0x20) | Vectors IM 2 (pàgina mapejada a l'init) |
| `0x4000` (banc 5) | Tilemap: definicions de tiles a `0x0800`, mapa a `0x2000`; pila a `0x7F00` |
| `0x8000` (banc 2) | Codi, rutes, dades xicotetes i variables (cap < 16 KiB) |
| `0xC000` (banc 0) | `map.rle`, `rank.rle`, `copper_dyn`, perfils de pujada/baixada |
| `0xE000` (banc 0) | Patrons de sprites (`spr_pat.bin`, 11 patrons de 16x16x8bpp) |
| Bancs 9,10,11 | Fons de la cursa Layer 2 (256x192x8bpp) |
| Bancs 12,13,14 | Fons del mapa d'etapes Layer 2 |
| Bancs 15,16,17 | Fons de la classificació Layer 2 |
| Bancs 18,19,20 | Fons del podi final Layer 2 |

### Maquinari aprofitat

| Peça del Next | Ús al joc |
|---|---|
| **Layer 2 8bpp** (256x192) | Quatre fons comprimits amb PackBits per blocs de 16 KiB: cursa (posta de sol amb serralada), mapa de França amb Còrsega, fons zebrat de la classificació i podi daurat/plata/bronze |
| **Paleta de 9 bits** | 256 colors per Layer 2 (RGB333) i 16 esquemes de 16 colors per als sprites |
| **Sprites hardware** | 11 patrons 16x16x8bpp; fins a 48 slots actius en cursa: 6 rivals (palette offset per mallot), 28 elements de voral, 6 línies centrals i el jugador; escalat X/Y independent i animació de pedaleig (2 frames), públic (3 poses) i bandera del mapa |
| **Tilemap text 1-bit** | HUD de 3 files a dalt (DIST/POS/TIME/SPD/STM), text del mapa, números d'etapa i taula de classificació; clip window `0x1B` i prioritat USL (`0x15=0x11`) |
| **Copper** | Degradat vertical del sol per paleta (línies 66..99), scroll X del Layer 2 per a les corbes (línies 96..127) i scroll Y cada 2 línies per a pujades/baixades (48..190); només s'actualitzen 104 valors dinàmics per frame |
| **Z80N** | `NEXTREG`, `SWAPNIB`, `MUL D,E`, `BSRL DE,B` |
| **Turbo 7 MHz** | `NextReg 0x07=1`; el pitjor frame de cursa ocupa ~110.000 T sobre 139.776 T del frame de 7 MHz |
| **AY-3-8910** | Efectes de to i soroll (fanfàrries, ding, caiguda) via ports `0xFFFD`/`0xBFFD` |
| **IM 2 propi** | Handler a pàgina RAM `0x20` (direct boot, sense ISR de ROM); `EI`/`HALT` per sincronitzar a 50 Hz |
| **Kempston** | Lectura del port `0x1F` combinada amb el teclat |

### Pujades, baixades i corbes

- Cada 40 m s'avança un segment de 16 valors de `curve_pattern` i un altre
  d'`elev_pattern`; s'escalen per l'amplitud de l'etapa
  (`stage_curve` / `stage_hills`) i es suavitzen 1 px/frame.
- **Corbes**: `curve_off[y]` (32 files, y 96..127) desplaça el scroll X del
  Layer 2 i també els sprites (rivals, props i línies) amb
  `curve_at_y()`.
- **Pujades/baixades**: `vert_off[y]` (72 valors per a files parells
  48..190) desplaça el scroll Y del Layer 2:
  - perfil **hill** (`elev_now > 0`): el terreny puja per sobre l'horitzó i
    la distància es comprimeix, formant un cim;
  - perfil **valley** (`elev_now < 0`): la carretera s'allarga cap avall i
    mai no es mostreja cel dins la carretera.
- El copper s'actualitza de manera selectiva: `assets/copper_dyn.bin` llista
  els 104 valors (32 X + 72 Y) amb la seva adreça dins la memòria de copper,
  i el joc els reescriu via `0x62`/`0x61`/`0x60` sense reiniciar el CPC del
  copper.

### Etapes

| # | Nom | Distància | Corba | Pujades | Perfil dominant |
|---|---|---|---|---|---|
| 1 | PLA | 400 m | 16 | 16 | SPRINT |
| 2 | COSTES | 550 m | 30 | 26 | ROULEU |
| 3 | PIRINEUS | 700 m | 44 | 40 | ESCALA |
| 4 | ALPS | 800 m | 48 | 44 | ESCALA |
| 5 | RIVIERA | 1000 m | 34 | 30 | ROULEU |

### Classificació general

- `gc_secs[0..6]` acumula els segons totals de cada corredor durant la
  sessió (0 = TU, 1..6 = LEBLANC, MOREAU, DURAND, LEROY, SIMON, BERNARD).
- En acabar l'etapa, `gc_update()` suma el temps del jugador (`mins*60+secs`,
  mínim 1 s) i estima el temps de cada rival a partir del gap en aquell
  moment: si el rival va `gap_hi` metres al davant, acabà `gap_hi/32` segons
  abans (i al revés, a 32 m/s de joc); es limita a un mínim de 1 s.
- `compute_ranks()` ordena per temps acumulat (desempat per ordre de
  corredor) i la pantalla `CLASSIFICACIO GENERAL` mostra `POS`, `CORREDOR`,
  `TIPUS` i `TEMPS` (`mm:ss`) amb el títol i la nota de temps acumulat.

### Generació d'assets

`tools/gen_assets.py` genera tot el que hi ha a `assets/` i previsualitzacions
a `tools/out/` (ignorades per git):

```bash
python3 tools/gen_assets.py
```

Produeix: fons de cursa, mapa de França, classificació i podi comprimits
(`bg.rle`, `map.rle`, `rank.rle`, `podium.rle`), paletes (`l2_pal.bin`, `spr_pal.bin`,
`tile_pal.bin`), 11 patrons de sprite (`spr_pat.bin`), font 8x8
(`font.bin`), programa de copper i taula de valors dinàmics
(`copper.bin`, `copper_dyn.bin`), perfils de pujada/baixada
(`elev_hill.bin`, `elev_valley.bin`), marcadors del mapa i taula `gap_y`.
El build **no** necessita executar el generador: els assets ja són al repo.

### Historial d'enginyeria

El fitxer [`bitacora.txt`](bitacora.txt) conté el registre cronològic complet
de cada pas (18 entrades): decisions de maquinari, bugs trobats, càlculs de
temps de frame, comandes de verificació i resultats. És la referència per
continuar el projecte.

## Com provar-ho (emulador / navegador)

Requisits:

- Aquest projecte: [`zx-next-tour`](https://github.com/agustim/zx-next-tour)
  (`git clone https://github.com/agustim/zx-next-tour.git`).
- El toolkit [`zx-vibes`](https://github.com/agustim/zx-vibes) amb l'ordre
  `zxs` al `PATH` (cal clonar-lo i seguir les instruccions del seu README per
  instal·lar-lo o enllaçar-lo).
- Python 3 només si vols regenerar assets o preparar el NEX per a maquinari
  de 1 MB.

Des de l'arrel del repositori:

```bash
# Compilar el binari
zxs build --json

# Executar els 10 tests declaratius (títol, mapa, cursa, sprint, etapes,
# final, classificació, tornada al mapa, podi i reinici de temporada)
zxs test tests --json

# Verificació completa: build + run 300 frames + tots els tests
zxs verify --json

# Previsualització interactiva al navegador (amb recàrrega en calent)
zxs preview --watch --port 5173
# Obre http://127.0.0.1:5173 i prem SPACE al títol
```

Altres ordres útils:

```bash
# Generar el NEX per a NextZXOS / maquinari real
zxs build --nex --json

# Executar el NEX dins l'emulador del toolkit
zxs run --machine zxnext --nex build/main.nex --frames 120 --json

# Executar amb tecles programades i captura de pantalla
zxs run --frames 160 --keys "40:SPACE*2,45:SPACE*2,55:X*10,62:SPACE*12" \
    --screenshot shot.png --scale 3 --border --json

# Capturar l'àudio AY (WAV estèreo 16-bit 44,1 kHz)
zxs run --frames 60 --keys "40:SPACE*2" --wav tour.wav --json
```

Els tests `tests/*.test.json` esperen el flag `booted=0x5A` (l'init triga
~46 frames a 7 MHz) amb `waitFor`, de manera que els temps de les tecles són
relatius a l'inici del joc. Els specs cobreixen: títol, mapa i selecció
d'etapa, inici de cursa i direcció, esprint i stamina, paràmetres de l'etapa
3, final d'etapa amb meta curta (`setup` sobre `stage_goals`), pantalla de
classificació i retorn al mapa amb l'etapa avançada, podi final després de
l'etapa 5 i reinici de la temporada.

## Com provar-ho en un ZX Spectrum Next o una N-Go

El joc s'executa com un fitxer **`.nex`** estàndard (NEX V1.2). Tant el
ZX Spectrum Next original (KS1/KS2) com la N-Go (clon Issue 2B 100% compatible,
normalment amb 2 MB de RAM) fan servir el mateix nucli Next i NextZXOS, així
que el procediment és idèntic.

### 1. Generar el fitxer `.nex`

```bash
zxs build --nex --json
```

Això crea:

- `build/main.nex` — NEX V1.2 de 33.280 bytes; PC `0x8000`, SP `0xFF00`,
  entry bank 0, bancs presents `[0, 2]`, flags de pantalla `0x80` (sense
  pantalla de càrrega ni paleta prèvia). Demana 1792 KB de RAM al header
  (`ramRequired=1`), que és el que tenen els Next/N-Go de 2 MB.
- `build/main.bin` — binari pla per a l'emulador del toolkit.

Si el teu Next és de **1 MB** (768 KB útils) o vols assegurar la
compatibilitat amb qualsevol màquina, prepara la variant de 768 KB:

```bash
python3 tools/nex_hardware.py
# Crea build/tour.nex (33.280 bytes) posant ramRequired=0 (768 KB) i border 0
# al header. La resta del fitxer és idèntica; el joc només usa fins al banc 17.
```

`tools/nex_hardware.py` només modifica els bytes 8 (RAM requerida) i 11
(border) del header NEX; no toca codi ni bancs. També pots copiar
directament `build/main.nex` en un Next/N-Go de 2 MB.

### 2. Copiar-lo a la targeta SD

- Formata la targeta en **FAT16/FAT32** (la que facis servir amb NextZXOS).
- Copia `build/tour.nex` (o `build/main.nex`) a l'arrel o a una carpeta,
  per exemple `/games/tour.nex`. Un nom curt (`tour.nex`) evita problemes
  amb alguns navegadors.

### 3. Engegar-lo al Next / N-Go

1. Insereix la targeta SD i engega la màquina; espera que arrenqui
   **NextZXOS**.
2. Obre el **navegador de fitxers de NextZXOS** (botó **NMI/Menu** de la
   placa o del teclat, segons el model) i navega fins a `tour.nex`.
3. Selecciona'l amb les fletxes i prem **Enter** (o el botó de foc del
   joystick). Els fitxers `.nex` s'executen directament com a programa
   autònom.
4. Alternativament, des de la línia de comandes de NextZXOS:

   ```text
   .nexload tour.nex
   ```

   (o la ruta on l'hagis copiat).

El joc **pren el control de la màquina** (és un NEX direct boot amb el seu
propi IM 2 i la seva pròpia paleta/Layer 2): no torna sol a NextZXOS. Per
eixir i tornar al sistema, prem el botó de **reset** del Next/N-Go.

### 4. Jugabilitat en maquinari real

- Teclat: `Z`/`O` esquerra, `X`/`P` dreta, `SPACE` començar/esprintar,
  `M` classificació al mapa.
- Joystick **Kempston** connectat al port de joystick del Next/N-Go:
  esquerra/dreta i foc (el foc fa les funcions de `SPACE`).
- La màquina ha d'estar en un nucli Next estàndard amb Layer 2, sprites,
  tilemap i copper (qualsevol nucli oficial del Next o de la N-Go els té) i
  a **50 Hz** (PAL), que és la freqüència amb què està sincronitzat el joc.
- Requisits de memòria: el joc usa els bancs 0, 2, 5 i 9..20 (menys de
  300 KB), així que `tour.nex` (768 KB) funciona fins i tot en un Next de
  1 MB; `main.nex` demana 1792 KB només perquè és el valor per defecte del
  generador de NEX.

### Notes per si alguna cosa no va

- Si el navegador no arrenca el `.nex`, comprova que la targeta és FAT32 i
  que el fitxer no està corrupte (mida de `tour.nex` = 33.280 bytes).
- Si apareix un avís de memòria insuficient: usa `build/tour.nex`
  (`ramRequired=0`).
- Si el joc va massa ràpid o massa lent, comprova que el nucli està a
  50 Hz; el joc fixa el turbo a 7 MHz via `NextReg 0x07=1` a l'init.
- Per tornar a carregar una versió nova: substitueix el `.nex` a la targeta
  i reinicia el Next/N-Go (o torna a executar-lo des del navegador).

## Estructura del projecte

```text
zx-next-tour/
├── src/main.asm          Entrada, init, ISR IM 2 i bucle principal
├── src/rle.asm           Descompressor Layer 2 PackBits
├── src/input.asm         Teclat, Kempston i animació de pedaleig
├── src/hud.asm           Escriptura al tilemap i finestres de clip
├── src/road.asm          Corbes, copper, pujades/baixades (scroll X/Y)
├── src/screens.asm       Mapa d'etapes, classificació, podi, títol i final
├── src/race.asm          Cursa, rivals, voral, línies i HUD de cursa
├── src/render.asm        Sprites hardware i actualització del HUD
├── src/audio.asm         AY-3-8910 i efectes de so
├── src/data.asm          Textos, taules d'etapes/rivals, assets binaris
├── src/vars.asm          Variables RAM
├── src/bank0.asm         Dades extra del banc 0 (0xC000..0xE000)
├── assets/               Gràfics, paletes, sprites, font, copper i perfils
├── tools/gen_assets.py   Generador d'assets (Python pur, sense deps)
├── tools/nex_hardware.py Copia build/main.nex -> build/tour.nex (768 KB)
├── tests/                10 specs declaratius de zxs test
├── docs/screenshots/     Captures reals (title, map, race, curve, climb,
│                         descent, ranking, podium, finish)
├── bitacora.txt          Registre cronològic de tot el desenvolupament
├── zx.config.json        Configuració zxs (machine zxnext, entry, org)
└── README.md             Aquest fitxer
```

## Resum de comandes

```bash
zxs build --json                 # binari per emulador
zxs build --nex --json           # NEX per NextZXOS
python3 tools/nex_hardware.py    # NEX de 768 KB (build/tour.nex)
zxs test tests --json            # tests
zxs verify --json                # gate complet
zxs preview --watch --port 5173  # jugar al navegador
python3 tools/gen_assets.py      # regenerar assets
```
