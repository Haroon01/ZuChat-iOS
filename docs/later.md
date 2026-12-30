# Ideas for after v0.1

A running list for later releases. Nothing here is agreed or designed yet, and none of it belongs in v0.1; that plan is [next.md](next.md).

| # | Idea | Notes |
|---|---|---|
| 1 | Web search | OpenRouter's web search tool, with sources under the reply. See below |
| 2 | Siri, Shortcuts and the Action button | App Intents in the app itself, as the IPA has no extensions. To be tried on a sideloaded build first |
| 3 | Read a reply aloud | From the menu of a reply, with the voices of the iPhone. Free |
| 4 | Suggested replies | Two or three to tap under a reply, written by Apple's model or a cheap one |
| 5 | Compare models | Ask another model for the same reply and see both |
| 6 | A tool for reminders | Close to the calendar tool |
| 7 | A tool for the location | Most useful together with web search |
| 8 | Image generation | Needs models that do not only write text, which v0.1 leaves out. Costs more |

## Web search (1)

Looked up on 30 December 2026. Nothing was tried, and prices are to be checked again before building.

| Engine | Price for 1,000 searches |
|---|---|
| Parallel, fast | $1 |
| Parallel, basic | $5 |
| Perplexity | $5 |
| Exa (the default) | $7 |
| Google's own, Gemini models only (engine `native`) | $14 |

- On top come the tokens of the results, at the price of the chat's model.
- A model can search more than once for one reply. `max_total_results` limits this, but not for native search.
- Gemini models use Exa unless `native` is set.
- To decide: on or off for each chat or assistant, which engine, and how the cost of searches is shown.
