# Blind judging - Lua runtime experience

You are judging blind. Do NOT try to identify the products or the sources.
Judge only what you can see in the images, against the question below.
Do not read files outside this folder. Do not search the web or the repository.

## Images

All images were normalized to PNG. Animated captures show one representative frame.
Small pixel screens may have been upscaled with nearest-neighbor.

| Image | Size |
| --- | --- |
| A | 1280x720 |
| B | 960x480 |
| C | 1058x498 |

Image sizes differ because these are real captures from different hardware generations. Judge the interaction model and information design, not raw resolution.

Benchmark appendix (measured facts, source labels withheld): Environment A was measured on a desktop CPU: VM startup 0.078 ms, ~110M Lua instructions/s, 3.4 ms per 10k-particle frame, 117 KB idle heap, hard instruction budget stops infinite loops with a line-numbered error, sandbox removes io/os/package/debug. Environment B publishes a CPU limit of 4M VM instructions/s and an 8192-token code limit. Environment C is a BASIC environment on a console with no published instruction budget.

## Question

Three on-console runtime/testing experiences for Lua-style game code. Which is better for testing a game: fast feedback, clear failures, safe execution, and room to grow?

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
