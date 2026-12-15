# JUDGING PROTOCOL

Blind comparison against real SmileBASIC 4 and PICO-8 material. This file is
for the orchestrator and builders, never for the critic.

## Per round

1. Capture our piece with `tools/capture.tscn` (`--blind` strips branding).
2. Pick comparable reference screens (see pairing notes below).
3. Assemble: `tools/blind_set.py --out judging/round-NN/<piece> --title ... --question ... --image ours=... --image ref1=... --image ref2=...`
   - Images are normalized to PNG, small pixel art is nearest-upscaled,
     animated files contribute one representative frame.
   - Order is shuffled; the mapping is written to `.judge_keys/<set>.json`
     and never shown to the critic.
4. Spawn a critic subagent with ONLY the judging folder path and the
   instruction to read `BRIEF.md` there and nothing outside it.
5. Save its report as `judging/round-NN/<piece>/VERDICT.md` (mine, since the
   critic must not learn identities).
6. If the critic did not pick ours: feed its "single biggest gap" verbatim
   into the builder's next brief. Repeat.

## Critic rules (enforced in the brief)

- Harsh. Praise is not useful. Every claim grounded in something visible.
- Exactly one winner. The winner gets the three changes that would most
  increase its lead; every non-winner gets its single biggest gap.
- Judges UX for the stated question at 720p, controller in hand.
- Never guesses identities or reads outside the folder.

## Per-piece questions and reference pairing

| Piece | Question | Reference candidates |
| --- | --- | --- |
| P1 shell | Which editor shell gives the better overall UX for making games on a console? | SmileBASIC eShop editor screens; PICO-8 shell/SPLORE |
| P2 code | Which is the better code-authoring experience for Lua on a console with a controller? | SmileBASIC editor + software keyboard; PICO-8 console/code |
| P3 graph | Which makes building game logic faster and clearer? | SmileBASIC editor; PICO-8 console/code |
| P4a sprite | Which is the better pixel-art creation UX on a console? | SmileBASIC paint-tool screen; PICO-8 sprite editor |
| P4b sound | Which is the better chiptune creation UX on a console? | SmileBASIC tool screen; PICO-8 SFX tracker |
| P5 files | Which project/file management UX is better on-console? | SmileBASIC works grid; PICO-8 SPLORE |
| P6 preview | Which run/test loop is better for iterating on a game? | SmileBASIC run/direct-mode screens; PICO-8 console + game |
| P7 runtime | Which runtime/testing experience is better for Lua games? | PICO-8 console; SmileBASIC direct mode. Plus measured benchmark appendix (ours) vs documented limits (PICO-8: 4M VM instr/s, 8192 tokens; SmileBASIC: 60 fps target). This piece is partly non-visual: the critic must weigh measured evidence. |

## Answer-key discipline

- Keys live in `.judge_keys/` (gitignored). They are only read by the
  orchestrator when the verdict arrives.
- Our screenshots are captured with `--blind` so the app name and footer
  are hidden.
- Reference screens are used as-is (their branding is part of the product's
  real UX; the critic is told not to identify products, and ours is the one
  with branding removed).
- A round only counts when the critic had no path to the key: only the
  judging folder is passed in the prompt.

## Record keeping

```
judging/round-01/p2-code/
  A.png B.png C.png
  BRIEF.md
  VERDICT.md          # after the round
.judge_keys/round-01-p2-code.json
```

Verdicts are summarized on `progress.html`.
