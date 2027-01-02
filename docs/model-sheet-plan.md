# Building the new model sheet

All batches were built together on the branch `model-sheet`, without the trial branch of batch 0: its question is answered by `testAllCompanies`. What is still open says so.

The design: [model-sheet.md](model-sheet.md). Work is on the branch `model-sheet`, which is merged into `master` once the last batch is done,
so that `master` never has half a sheet. The version number is agreed before any release.

A batch is done when its tests pass and its pictures from the simulator look like the design. The core is tested with
`swift test --package-path Core`; the app with `[try]` and `[tests] only:` on GitHub.

## Batch 0: try the scrolling

The riskiest part, so it comes first. On a branch `model-sheet-scroll-test`, which is not merged.

- [ ] A sheet with a scroll view holding a card of logos that scrolls by itself.
- [ ] A swipe on the card scrolls the card; at its top or bottom, the sheet.
- [ ] Neither closes the sheet or jumps at the hand-over.
- [ ] Find out on the iPhone, not only in the simulator. If SwiftUI does not do it, decide between a scroll view of UIKit and another way.

## Batch 1: what the core has to know

- [ ] A price step from `Model.price`: 1 to 5, free, or none. Tests at each edge, for free and for a price that varies.
- [ ] Check the proposed steps against the models in use, and change them if most land on the same one.
- [ ] Companies in the order Claude, OpenAI, Gemini, DeepSeek, Qwen, Mistral, Grok, Meta, then by the alphabet.
- [ ] Their names in the sheet, and a model's name without the company's word ("Opus 5", "2.5 Pro"). "GPT" stays.
- [ ] Two models of a company that would look the same keep their full names, as today.
- [ ] Abilities need no new work: pictures is `input` with an image, tools and thinking are `abilities`.
- [ ] Update the tests of the order and of names. The test that only `Model.title` is shown must still pass.

## Batch 2: the new layout

- [ ] Title bar: close, "Select Model" with the balance under it.
- [ ] Search field as drawn; autocorrection stays off.
- [ ] The card of eight companies with ring and name; tapping one shows its models. It opens on the company of the model in use.
- [ ] The list of models: name, price, tick, "Offline". `Uptime` is still asked for the rows on screen.
- [ ] A screen's own choices (`ModelChoice`) as rows above the card.
- [ ] "Add a Key", loading and "No Models" as today.
- [ ] Remove the folders, counts and badges.

## Batch 3: "Show all"

- [ ] The bar, the growth downwards and the turning chevron; no movement with Reduce Motion.
- [ ] The other companies and "Other".
- [ ] The cap at three quarters of the screen with the last row half showing, worked out from the row's height so that larger text keeps the half row.
- [ ] Scrolling as found in batch 0. Closing goes back to the top.
- [ ] A chosen company from further down takes the eighth place while the card is closed.

## Batch 4: the chosen model, favourites and search

- [ ] Choosing keeps the sheet open.
- [ ] Under the chosen row: abilities, the star, and "Thinking strength" (`ThinkingPicker`) where the model can think.
- [ ] No strength where the screen has none (trying a reply again).
- [ ] The star at the top and the list of favourites, with dragging to reorder.
- [ ] Search results with logos and full names, and "No results".

## Batch 5: looks, access and tests

- [ ] Light, black and grey dark, from `Theme`.
- [ ] Large text: nothing cut off, four logos a row or fewer.
- [ ] VoiceOver: companies say whether they are chosen, prices "Price 3 of 5", the star what it does.
- [ ] A white mark for Kimi in the dark looks; check the other black logos.
- [ ] Rewrite the UI tests that go through folders and rows: `testThinkingInTheSheet`, `testAnOfflineModel`, the one of the folders,
      and those of settings and setup that choose a model. Selecting no longer closes the sheet.
- [ ] Update [project.md](project.md) and the changelog, then merge into `master`.
