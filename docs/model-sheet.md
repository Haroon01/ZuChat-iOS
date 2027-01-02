# New model sheet: reference, grey dark look

The agreed design A, not built yet. Why it is wanted and what is still open: [later.md](later.md#new-model-sheet-design-agreed-no-version-yet).

| Closed | "Show all" open |
|---|---|
| <img src="images/model-sheet-grey.png" width="300" alt="The model sheet in grey, with eight companies"> | <img src="images/model-sheet-grey-all.png" width="300" alt="The model sheet in grey, with every company"> |

The pictures are drawn from the mockup in a browser, at 390 × 844 points and twice that in pixels. Inter stands in for San Francisco,
and glass is only imitated. The model names and prices are made up. Where iOS has a control, its own look wins over these numbers.

## Colours

| Use | Value | In `Theme` (grey) |
|---|---|---|
| Behind the sheet | `#121212` | the dimming of iOS |
| Sheet | `#1E1E1E` | `background` |
| Cards, search field, close button | `#2B2B2B` | `card` |
| Logo circles | `#3A3A3A` | `fill` |
| Lines between rows, line above "Show all" | `#484848`, 0.5 pt | separator |
| Rim of the close button | `#555555`, 0.5 pt, inside | glass of iOS |
| Handle | `#5A5A5A` | that of iOS |
| Main text, close cross | `#FFFFFF` | `text` |
| Secondary text, search hint, company names, filled `$` | `#B0B0B0` | secondary |
| Faint `$` | `#555555` | |
| Ring, chosen name, "Show all", tick | `#409CFF` | `accent` |

Neutral greys only, with no blue in them. No gradients, and no shadows but the rim of the close button.

## The sheet

- 780 of 844 pt tall, top corners 38 pt.
- Padding: 5 pt at the top, 16 pt at the sides, 24 pt at the bottom.
- 14 pt between its parts. It scrolls as a whole when they do not fit.
- Handle: 36 × 5 pt, corners 3 pt, centred.

## Title bar

- Close button on the left: a circle of 44 pt with a cross of 18 pt, its line 2.4 pt with round ends.
- "Select Model": 17 pt semibold, line 22 pt, centred on the sheet, with 44 pt kept free on both sides.
- The balance of today's sheet is not in the design.

## Search

- A capsule, 44 pt high, the full width.
- Magnifier of 18 pt (line 2.2 pt), 8 pt, then "Search" in 17 pt, both secondary. 14 pt inside at the sides.

## Companies

- One card, corners 26 pt.
- Four columns of equal width, 14 pt between rows. Padding: 16 pt above, 8 pt at the sides.
- Each: a circle of 56 pt, the logo 30 pt in it, 6 pt, the name in 12 pt (line 16 pt).
- Eight, in this order: Claude, OpenAI, Gemini, DeepSeek, Qwen, Mistral, Grok, Meta. Meta stands where "More" was first.
- Chosen: a ring of 2.5 pt around the circle, and the name in the accent colour and semibold. Others are regular and secondary.
- Logos keep their colours. The black ones turn white (OpenAI, Grok, Xiaomi, Thinking Machines). Kimi is inverted with its blue kept, which leaves a white tile:
  worth a white mark of its own when built.

## "Show all"

- A bar across the foot of the card, 48 pt high, 12 pt below the logos, with a line above it from edge to edge.
- "Show all" in 15 pt, 8 pt, a chevron down of 14 pt (line 3 pt), all in the accent colour.
- Open, the card grows downwards, up to 526 pt with the bar, and no further. The logos then scroll inside it, the first eight with the rest,
  and the bar stays where it is. At that height five rows fit. Closing goes back to the top of the logos.
- What is below moves with it: 0.4 s, curve (0.32, 0.72, 0, 1). The chevron turns over in the same time.
  The words become "Show fewer".
- The other companies follow in the same grid, 14 pt below the first eight and 4 pt above the bar: Cohere, Perplexity, NVIDIA, Kimi, Z.ai,
  MiniMax, ByteDance, Xiaomi, StepFun, Tencent, Thinking Machines ("Thinking M."), SenseNova, InternLM, LongCat. Which ones there are
  comes from OpenRouter's list.

## Models

- The company's name above the card: 17 pt semibold, secondary, 16 pt in, 7 pt above the card.
- One card, corners 26 pt, with a row of 52 pt for each model.
- Lines between rows start 16 pt in and run to the right edge. None above the first.
- Left: the name in 17 pt regular, without the company, which stands above. No logo, no second line.
- Right: the price, 10 pt, then 20 pt kept for the tick, 16 pt from the edge. The prices so line up with or without a tick.
- The one in use: a tick of 20 pt (line 3 pt) in the accent colour. Its row is not filled.
- No stars, counts or capability badges.

## Price

- Always five `$` in a row, each 9 pt wide, 15 pt, medium, rounded system font.
- As many as the model costs are secondary, the rest faint. The whole shows how full it is.
- Plain text: no pill, background or recess. A sunken pill was tried and turned down as not looking native.
- VoiceOver says "Price 3 of 5".
- The steps are in [later.md](later.md#new-model-sheet-design-agreed-no-version-yet).

## Not decided by the mockup

- Whether choosing a model closes the sheet, as today's does.
- How a chosen company behind "Show all" appears while the card is closed.
- What is under "Still to settle" in [later.md](later.md#new-model-sheet-design-agreed-no-version-yet).
