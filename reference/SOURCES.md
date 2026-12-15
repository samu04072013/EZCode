# Sources

All files below were downloaded from the listed URL, checked with `file`/`ffprobe`
(valid image, listed dimensions), and visually inspected. Nothing was generated or
edited except where noted (PICO-8 wiki files were served as WebP by the CDN and were
renamed from `.png` to `.webp` to match their actual content type).

Confidence = how sure we are that the file is a genuine screenshot/asset of the
product's real UI and that the "shows" description is correct.

## SmileBASIC 4 (SmileBoom, Nintendo Switch)

| Local file | Source | Shows | Confidence |
|---|---|---|---|
| `raw/smilebasic/eshop_gallery_1.jpg` (1280x720) | https://www.nintendo.com/us/store/products/smilebasic-4-switch/ (official eShop gallery, served via assets.nintendo.com) | Official eShop screenshot 1 of 8: dark-themed 16:9 Switch UI (menu/editor-type screen) | High that it is genuine UI; exact screen not verified |
| `raw/smilebasic/eshop_gallery_2.jpg` (1280x720) | same eShop gallery | Official eShop screenshot 2: editor screen dominated by a light-coloured software keyboard below the text area | High (UI); screen type medium |
| `raw/smilebasic/eshop_gallery_3.jpg` (1280x720) | same eShop gallery | Official eShop screenshot 3: dark, text-dense editor screen (code listing style) | High (UI); screen type medium |
| `raw/smilebasic/eshop_gallery_4.jpg` (1280x720) | same eShop gallery | Official eShop screenshot 4: dark-blue tool screen with graphic content | High (UI); screen type low-medium |
| `raw/smilebasic/eshop_gallery_5.jpg` (1280x720) | same eShop gallery | Official eShop screenshot 5: creation-tool screen (sprite/paint-tool style canvas + panels) | High (UI); screen type medium |
| `raw/smilebasic/eshop_gallery_6.jpg` (1280x720) | same eShop gallery | Official eShop screenshot 6: creation-tool screen, multi-panel layout | High (UI); screen type low |
| `raw/smilebasic/eshop_gallery_7.jpg` (1280x720) | same eShop gallery | Official eShop screenshot 7: busiest/most colourful screen of the set (graphics/paint tool) | High (UI); screen type medium |
| `raw/smilebasic/sb4_programming_screen.jpg` (480x240) | https://smilebasic.com/en/ (official site; image `737849_3ed0a75a580a4b1f9e28a236d5727694~mv2.jpg` on static.wixstatic.com) | Programming screen: code editor with dense text and the software keyboard area | High (official, filename literally "programming screen") |
| `raw/smilebasic/sb4_game_select.jpg` (480x240) | https://smilebasic.com/en/ (official site; image `737849_b238b0621b0c4685aadc8e576a3dc907~mv2.jpg`) | Game/program selection screen (grid of works) | High (official, filename "game select screen") |
| `raw/smilebasic/yt_promo_en_MTsfdJYd5Uo.jpg` (1280x720) | https://www.youtube.com/watch?v=MTsfdJYd5Uo -> https://i.ytimg.com/vi/MTsfdJYd5Uo/maxresdefault.jpg | Thumbnail of the official "SmileBASIC 4" Promotional Video (Nintendo Switch) | High that it is the official thumbnail; it is marketing art, not a pure UI capture |
| `raw/smilebasic/yt_promo_jp_L4-nxmC2Gbk.jpg` (1280x720) | https://www.youtube.com/watch?v=L4-nxmC2Gbk -> https://i.ytimg.com/vi/L4-nxmC2Gbk/maxresdefault.jpg | Thumbnail of the official Japanese プチコン4 promotional video | High that it is the official thumbnail; marketing art |

Also documented but not kept (deleted after verification):
- `sb4_hero_1920.jpg` (1920x1080): official site hero banner; perceptual hash proved it is
  the same artwork as `eshop_gallery_4.jpg`, i.e. marketing art, not a distinct UI screen.

## PICO-8 (Lexaloffle)

| Local file | Source | Shows | Confidence |
|---|---|---|---|
| `raw/pico8/p8_tracker.gif` (276x276, 239 frames) | https://www.lexaloffle.com/gfx/p8_tracker.gif (linked from https://www.lexaloffle.com/pico-8.php) | Animated capture of the SFX tracker editor | High |
| `raw/pico8/p8_splore.gif` (256x256, 537 frames) | https://www.lexaloffle.com/gfx/p8_splore.gif (official site) | Animated capture of SPLORE (cart browser) | High |
| `raw/pico8/jelpi_demo.gif` (256x256, 465 frames) | https://www.lexaloffle.com/gfx/jelpi_demo.gif (official site) | Animated gameplay of the bundled Jelpi demo cart (run output, not editor) | High |
| `raw/pico8/controls_keyboard.png` (200x132) | https://www.lexaloffle.com/gfx/controls_keyboard.png | Keyboard control overlay diagram | High (official diagram, not a screenshot) |
| `raw/pico8/controls_keyboard2.png` (200x132) | https://www.lexaloffle.com/gfx/controls_keyboard2.png | Alternate keyboard control overlay diagram | High (official diagram) |
| `raw/pico8/console_prompt.webp` (529x249) | https://pico-8.fandom.com/ - File:Commandprompt.png (`static.wikia.nocookie.net/pico-8/images/e/e6/Commandprompt.png`) | Console/shell screen with the command prompt | High |
| `raw/pico8/splore.webp` (519x513) | pico-8.fandom.com - File:Splore.png | SPLORE browser (cart list + preview) | High |
| `raw/pico8/splore_anim.webp` (521x519, animated) | pico-8.fandom.com - File:Splore.gif | Animated SPLORE walkthrough | High |
| `raw/pico8/install_demos.webp` (521x519, animated) | pico-8.fandom.com - File:Install demos.gif | Animated capture of the `INSTALL_DEMOS` shell command | High |
| `raw/pico8/keyconfig.webp` (520x520) | pico-8.fandom.com - File:Keyconfig.png | KEYCONFIG screen (button/controller mapping UI) | High |
| `raw/pico8/sprite_editor_flags.webp` (519x520) | pico-8.fandom.com - File:Sprite flags.png | Sprite editor showing the 8 sprite-flag toggle circles | High |
| `raw/pico8/screen_2016-06-05.webp` (500x510) | pico-8.fandom.com - File:Screen Shot 2016-06-05 at 10.48.07 AM.png | Dark PICO-8 screen with small white text (console-like); content not conclusive | Medium |

Also documented but not kept (deleted after verification):
- `pico8_000/001/002.webp` (384x384): nearly black frames (0-3 % non-black pixels);
  no usable UI content.
- `pi_tv_1.jpg` (1224x1224): not identifiable as toolchain UI (promo/game art).
