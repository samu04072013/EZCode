# Notes on reference material

Concrete UI capabilities taken from the official documentation and from the
screenshots/captures saved in `raw/`. Each item is tagged:

- **[manual]** - stated in the official product documentation (PICO-8 v0.2.7 manual;
  SmileBASIC 4 English electronic manual at sup4.smilebasic.com)
- **[press]** - stated in an official press release / product page
- **[observed]** - visible in the saved screenshots/captures
- **[inferred]** - reasonable reading of the material, but not verified

## PICO-8 (fantasy console, Lua)

### Machine / limits
- **[manual]** Display: 128x128, fixed 16-colour palette.
- **[manual]** Input: 6-button controllers.
- **[manual]** Carts: 32k data encoded as PNG files.
- **[manual]** Sound: 4 channels, 64 definable chip "blerps".
- **[manual]** Code: P8 Lua, max 8192 tokens; CPU 4M VM instructions/sec.
- **[manual]** Sprites: one bank of 128 8x8 sprites (+128 shared); Map 128x32 (+ shared).

### Editor shell
- **[manual]** ESC toggles between console and editor; editing-mode tabs are at the
  top right, switchable with ALT+LEFT/RIGHT.
- **[manual]** Code editor has tabs (`[+]` button adds one, CTRL-TAB switches); the token
  count is shown bottom-right (right-click cycles character count / compressed size).
- **[manual]** Code editor shortcuts include CTRL-X/C/V, CTRL-Z/Y, CTRL-F (search),
  CTRL-L (goto line), CTRL-D (duplicate line), CTRL-B (comment block), CTRL-U (help on
  the keyword under the cursor), ALT-UP/DOWN (previous/next function).
- **[manual]** The editor also has hiragana/katakana/puny-font entry modes
  (CTRL-J, CTRL-K, CTRL-P).
- **[observed]** The shell screen (`console_prompt.webp`) is a plain black screen with
  monospace text and no chrome; **[inferred]** the usual `>`-style prompt.
- **[observed]** KEYCONFIG is a full-screen list UI for button mapping (`keyconfig.webp`).
- **[observed]** SPLORE is a two-pane cart browser: list of carts + selected cart
  preview (`splore.webp`, `splore_anim.webp`, `p8_splore.gif`).

### Tools
- **[manual]** Sprite editor: pixel-wise and sprite-wise editing, draw/stamp/select/
  pan/fill/shape tools, sprite navigator at the bottom, 8 flag circles per sprite,
  hex view (CTRL-H), grid toggle (CTRL-G), zoom via mousewheel or `<`/`>`.
- **[manual]** SFX editor: 64 SFX x 32 notes; pitch mode and tracker mode (TAB
  toggles); 8 built-in instruments; effects 0-7 (slide, vibrato, drop, fade in/out,
  arpeggio fast/slow); filters NOIZ/BUZZ/DETUNE-1/DETUNE-2/REVERB/DAMPEN.
- **[observed]** `p8_tracker.gif` shows the tracker mode: note rows with per-column
  fields, instrument colouring, playback cursor moving down the pattern.
- **[manual]** Music editor: patterns of 4 channel references; loop-start/loop-back/
  stop flow-control buttons at the top right.
- **[manual]** Map editor: 128x32 tilemap (up to 128x64 with shared area); same tool
  family as the sprite editor.
- **[manual]** Screenshots from inside the console: CTRL-6 screenshot, CTRL-7 cart
  label, CTRL-8/9 GIF recording (8 s default, up to 120 s).

## SmileBASIC 4 (SmileBoom, Nintendo Switch)

### Editor / console
- **[manual]** There are two main contexts: the editor (edit mode) and the console
  (direct mode); the X button switches between them, and code can be executed in
  direct mode to check behaviour.
- **[manual]** The software keyboard can be summoned at any time with the
  `-` (minus) button; there is also an inline help view and a search/replace mode.
- **[manual]** USB keyboard shortcuts exist for the main functions (F1, F3, F4, F5,
  F7, F8, F12, plus F9 = SmileTool, F10 = GAHAKU).
- **[observed]** The editor screenshots are text-dense listings occupying nearly the
  whole 16:9 screen, with the software keyboard taking the lower part when open
  (`sb4_programming_screen.jpg`, `eshop_gallery_2.jpg`).
- **[inferred]** Syntax colouring is used in the listings (multiple text colours in
  the code area).

### Display / graphics model
- **[manual]** Resolution is set with SCREEN: 128x128 up to 1280x720, in 4-pixel units.
- **[manual]** The screen is composed of layers: BACKCOLOR (background colour),
  GRAPHIC (circles, squares...), TEXT (characters), SPRITE (freely movable images),
  FADER (colour covering the whole display); CONSOLE is treated specially.
- **[manual]** Lower layer number = more in front in the default ordering; priority
  (depth) can be changed.
- **[manual]** Two fonts: 8x8 and 16x16; colours are unified as 32-bit alpha colour.

### Built-in tools
- **[manual]** **SmileTool** - browse/check sound and image material: sound effects
  (BEEP), music (BGM), instrument sounds, drum tones, sprite definition info, user
  character definition info.
- **[manual]** **GAHAKU** - pixel-art tool: view/edit six graphic pages, change sprite
  definitions, make simple sprite animations.
- **[observed]** The eShop gallery includes screens that match these tools (paint
  canvas with palette; multi-panel material browser).

### TOPMENU / works flow
- **[manual]** TOPMENU leads to: File Manager, Make a Program, Projects, Released
  Works, Beginner's Guide, Official Website, Settings.
- **[manual]** Works are downloaded from the published-works page (browsable, or by
  direct public key) and then run locally.
- **[observed]** `sb4_game_select.jpg` shows the works-selection grid.
- **[manual]** Console text screen (screen #4) runs BASIC commands directly:
  PRINT, CLS, LOCATE, ATTR, SCROLL, COLOR, CHKCHR, INPUT, LINPUT, INKEY$().
- **[press]** Price reference: US$29.99 / EUR26.99 including one Server Ticket.

### Hardware
- **[press]** Designed for Switch: Joy-Con, HD rumble, motion IR camera, Toy-Con,
  plus USB keyboard and mouse support.

## Cross-cutting observations relevant to EZCode

- **[observed]** Both products are pixel-grid UIs rendered at a fixed low resolution
  and scaled: PICO-8 is always 128x128 (captures are square, e.g. 520x520 with
  border), SmileBASIC 4 is a 16:9 Switch UI (eShop screenshots are 1280x720).
- **[manual]** Both expose a *direct/immediate* command console next to the editor
  (PICO-8 shell vs SmileBASIC direct mode) - a core workflow for a Lua-based studio.
- **[manual]** Both have a tab/editor-switch model (PICO-8: mode tabs + code tabs;
  SmileBASIC: edit/direct toggle X + inline help + search/replace).
- **[observed]** Dark editor backgrounds dominate in both products, with the
  keyboard/tool panel occupying a large share of the screen.
