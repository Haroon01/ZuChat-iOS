# New model sheet: the agreed design

**Changed in v0.4.1:** companies have their own names, rows the full names, and a company's models are in groups: [model-grouping.md](model-grouping.md).
The pictures still show the older names.

Built for v0.4, in the batches of [model-sheet-plan.md](model-sheet-plan.md). What was settled on the way is [at the end](#settled-when-it-was-built).
The rule behind it: **a row shows only what is compared, its name and price.** Everything else appears when it matters.

| At rest | "Show all" open | Favourites |
|---|---|---|
| <img src="images/model-sheet-grey.png" width="250" alt="Eight companies, and the chosen model with its abilities and thinking strength"> | <img src="images/model-sheet-grey-all.png" width="250" alt="Every company, with the sixth row half showing"> | <img src="images/model-sheet-grey-favourites.png" width="250" alt="The favourite models in one list"> |

| Searching | With a choice of the screen's own |
|---|---|
| <img src="images/model-sheet-grey-search.png" width="250" alt="Search results with logos"> | <img src="images/model-sheet-grey-choice.png" width="250" alt="A row above the companies"> |

The pictures are the grey dark look, drawn from the mockup "ZuChat model sheet ideas" in a browser, at 390 × 844 points and twice that in pixels.
Inter stands in for San Francisco, and glass is only imitated. The models, prices, abilities and balance are made up. Where iOS has a
control, its own look wins over these numbers. The light and black looks take the same layout with the colours of `Theme`.

## Colours

| Use | Value | In `Theme` (grey) |
|---|---|---|
| Behind the sheet | `#121212` | the dimming of iOS |
| Sheet | `#1E1E1E` | `background` |
| Cards, search field, close button | `#2B2B2B` | `card` |
| Logo circles | `#3A3A3A` | `fill` |
| Lines between rows, line above "Show all" | `#484848`, 0.5 pt | separator |
| The chosen model's row and what is under it | `#333333` | |
| Name of an offline model | `#6E6E6E` | |
| Favourite star | `#FFD60A` | yellow |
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
- "Select Model": 17 pt semibold, line 21 pt, centred on the sheet.
- Under it the balance, "$4.20 left": 12 pt, line 16 pt, secondary.
- Favourites button on the right, the same circle, with a star of 20 pt. While favourites are shown it is filled and yellow.

## Search

- A capsule, 44 pt high, the full width.
- Magnifier of 18 pt (line 2.2 pt), 8 pt, then the field in 17 pt, "Search" while empty. 14 pt inside at the sides.
- While something is typed, the companies and any choice of the screen's own are gone, and one list stands under "Results", or "No results".
  Every word is looked for in the names and the company.

## Companies

- One card, corners 26 pt.
- Four columns of equal width, 14 pt between rows. Padding: 16 pt above, 8 pt at the sides.
- Each: a circle of 56 pt, the logo 30 pt in it, 6 pt, the name in 12 pt (line 16 pt).
- A choice of the screen's own (such as "Same as Titles") is a row of its own above this card: 52 pt, corners 26 pt.
- Eight, in this order: Anthropic, OpenAI, Google, DeepSeek, Qwen, Mistral, xAI, Meta. Meta stands where "More" was first.
- Chosen: a ring of 2.5 pt around the circle, and the name in the accent colour and semibold. Others are regular and secondary.
- Logos keep their colours. The black ones turn white (OpenAI, Grok, Xiaomi, Thinking Machines). Kimi is inverted with its blue kept, which leaves a white tile:
  worth a white mark of its own when built.

## "Show all"

- A bar across the foot of the card, 48 pt high, 12 pt below the logos, with a line above it from edge to edge.
- "Show all" in 15 pt, 8 pt, a chevron down of 14 pt (line 3 pt), all in the accent colour.
- Open, the card grows downwards. The words become "Show fewer". 0.4 s, curve (0.32, 0.72, 0, 1), and the chevron turns over in the same time.
- The open card ends at about three quarters of the screen at most, so that the models stay in sight. The pictures show it larger, as it was drawn first.
  The logos stop growing where **a row half shows**, and scroll from there, the first eight with the rest: after three and a half rows (331 pt), or four and a half on the largest iPhones.
  The bar stays under them, with no gap above its line while open (12 pt while closed).
- What is below moves with it.
- The other companies follow in the same grid, 14 pt below the first eight and 4 pt above the bar, as OpenRouter's list has them.
  Models whose names say no company are under "Other", a circle with three dots, at the end.
- Closing goes back to the top of the logos.

## Scrolling

- A swipe on the logos scrolls them first.
- At their top, pulling down moves the sheet; at their bottom, pushing up does. It feels like over-scrolling the sheet itself.
- The logos bounce at their ends after a flick, never under a finger: there the same finger moves the sheet on, and a fast one sends it further. iOS does not hand a finger on by itself, which was measured, so `CompaniesCard` does it. A touch during the bounce moves the sheet at once, while the logos spring back by themselves.
- The sheet scrolls as a whole otherwise.

## Models

- A heading above the card: the company, "Favourites" or "Results". 17 pt semibold, secondary, 16 pt in, 7 pt above the card.
- One card, corners 26 pt, with a row of 52 pt for each model.
- Lines between rows start 16 pt in and run to the right edge. None above the first.
- Left: the full name in 17 pt regular. No logo, no second line, unless the name is too long for one.
- In favourites and results, which mix companies: a logo of 24 pt, and the name with its company's.
- Right: the price, 10 pt, then 20 pt kept for the tick, 16 pt from the edge. The prices so line up with or without a tick.
- The one in use: a tick of 20 pt (line 3 pt) in the accent colour.
- Offline: the name dimmed, "Offline" in 15 pt where the price stands, and it cannot be chosen.
- No stars, counts or badges on a row.

## Under the chosen model

Only the chosen row has this, on the same background as the row.

- A line of 44 pt: what the model can do, each as a small symbol (15 pt) and a word in 13 pt secondary, 14 pt apart:
  "Pictures", "Tools", "Thinking". Only those it has.
- At its right end a star of 21 pt in a target of 44 pt: filled and yellow for a favourite, otherwise an outline. It adds and removes.
- For a model that can think, below a line that starts 16 pt in, a row of 48 pt: "Thinking strength" in 15 pt, and on the right the
  level with a menu: Off, Auto, Low, Medium, High, Extra high, Max.
- **Choosing a model keeps the sheet open**, so that these can be set. The close button or a swipe closes it.

## Favourites

- The star at the top right swaps the companies and their models for one list, "Favourites". Pressed again, it goes back.

## Price

- Always five `$` in a row, each 9 pt wide, 15 pt, medium, rounded system font.
- As many as the model costs are secondary, the rest faint. The whole shows how full it is.
- Plain text: no pill, background or recess. A sunken pill was tried and turned down as not looking native.
- VoiceOver says "Price 3 of 5".
- One message is taken as 10,000 tokens in and 1,000 out, at the prices of OpenRouter's list (`Model.price`), without the cache.
  No further request is needed.
- Proposed steps, in US cents for such a message: `$` under 0.5, `$$` under 2, `$$$` under 5, `$$$$` under 12, `$$$$$` from 12.
- A free model says "Free". One whose price varies shows nothing.

## Kept from today's sheet, though not drawn

- "Add a Key" at the top while there is none.
- The wheel while the list loads for the first time, and "No Models" with "Try Again".
- Favourites can be put in another order by dragging them.
- The sheet for trying a reply again has no thinking strength.

## Settled when it was built

- The proposals below are used.
- The title bar and the search field stay at the top while the rest scrolls, so that the sheet can be closed from anywhere in a long list.
- In the dark looks the mark of Kimi is white with the blue dot, without the tile.
- OpenRouter gives ByteDance two names, "ByteDance" and "ByteDance Seed". In the sheet it is one company.
- The other companies come by the alphabet, not in OpenRouter's order, so that one can be found.
- A model that is not called after its company gets the company's own name in favourites and results: "Google Gemma 4", not "Gemini Gemma 4".
- A choice of the screen's own, such as "Same as Titles", has the thinking strength under it while it is chosen, for the model that it stands for.
- The prices of the 398 models of 2 January 2027 fall into all steps: 173 in the first, then 84, 71, 24 and 19, with 18 free and 9 that vary. The well-known companies are spread over all five, so the proposed steps stay.

## What was proposed

- A chosen company behind "Show all", with the card closed: it takes the eighth place while it is chosen.
- The height of the sheet: it opens at full height, as drawn, rather than at 0.7 as today.
- Until v0.4.1: the names "Claude", "Gemini" and "Grok" are not OpenRouter's, which says Anthropic, Google and xAI. A small list in the app gives these names.
  Google's other models, such as Gemma, then stand under "Gemini" too.
