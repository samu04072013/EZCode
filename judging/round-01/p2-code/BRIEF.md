# Blind judging - Lua code editor

You are judging blind. Do NOT try to identify the products or the sources.
Judge only what you can see in the images, against the question below.
Do not read files outside this folder. Do not search the web or the repository.

## Images

All images were normalized to PNG. Animated captures show one representative frame.
Small pixel screens may have been upscaled with nearest-neighbor.

| Image | Size |
| --- | --- |
| A | 1280x720 |
| B | 1058x498 |
| C | 1280x720 |

Image sizes differ because these are real captures from different hardware generations. Judge the interaction model and information design, not raw resolution.

## Question

Three on-console creation environments, focusing on writing Lua code with a controller. Which is the better code-authoring experience - editing, discovering the language, and typing without a physical keyboard?

## Deliverable (write it in your report)

1. One paragraph per image: what it shows, what works, what hurts. Ground every
   claim in something visible - layout, density, hierarchy, affordances, legibility.
2. Winner: exactly one letter.
3. The single biggest gap for each non-winner.
4. For the winner: the three changes that would most increase its lead.
5. End with a fenced JSON verdict:

```json
{"winner": "A", "confidence": 0.0, "biggest_gap": {"A": "...", "B": "...", "C": "..."}}
```

Be harsh. Praise is not useful. Judge UX for the stated question only, at a
1280x720 console screen distance, controller in hand.
