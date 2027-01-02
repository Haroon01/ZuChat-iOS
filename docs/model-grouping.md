# Model sheet: grouping a company's models

Agreed on 2 January 2027, not built yet. Part of [bug 13](bugs.md#companies-and-model-names), with the companies' own names and full model names.
The layout and the icons of the [model sheet](model-sheet.md) stay.

<img src="images/model-grouping.png" width="900" alt="Google as the sheet opens, scrolled down, with Previous Versions open, and with a folded model in use">

Drawn in the grey dark look. The models, prices and counts in the picture are made up.

## The sheet

- Under the chosen company, its main models come first, always open.
- Below them one card with three rows, each with its count: "Previous Versions", "Image and Audio" and "Other Models".
  A tap opens the group in place. A group without models is left out.
- A chosen model that lies in a folded group also stands on top, under "In Use", with its abilities and thinking strength.
- The owner's condition: it must be visible that there is more further down. When the sheet opens, part of what comes next shows at the bottom edge,
  as the sixth row of logos does under "Show all".
- Search and favourites find every model, folded or not, and stay as they are.
- Every row has the full name without brackets: "Gemini 4 Argon", not "Gemini 4 (Argon)" and never "4 (Argon)".

## Which group a model is in

The first of these that fits:

1. **Image and Audio:** it makes pictures, sound or video as well as text (`Model.output`), such as Nano Banana, Lyria or Gemini Omni. Models that make no text are not shown at all, as before.
2. **Other Models:** it is not of the company's main family (Gemma, gpt-oss, Llama), or it is an alias ("Latest"), a model that only decides or sorts
   ("Decision"), an open model named by its size ("27B"), or one without a version number.
3. **Main** or **Previous Versions**, by its line and version.

A **line** is the name without the family, the version, dates and "Preview" or "Exp": "Flash Lite", "Opus", "Sol Pro", or nothing at all ("Grok 4.7").
The newest of each line is a candidate for the main list; all others are previous versions. Which is newest goes by the version, and between equals by
the date in OpenRouter's list (`created`, which the app does not read yet). A "free", "TEE" or "Custom Tools" variant goes where its model goes and never takes its place.

A **generation** is the whole number of the version. For some companies a line stays in the main list only if it is of the newest generation.

## Companies

A short list in the app says which family is a company's main one. It is the only thing here that knows any names.

| Company | Main family | Older generations stay in the main list |
|---|---|---|
| Anthropic | Claude | Yes |
| OpenAI | GPT | No |
| Google | Gemini | Yes |
| DeepSeek | DeepSeek | No |
| Qwen | Qwen | Yes |
| Mistral | Mistral | Yes |
| xAI | Grok | Yes |
| Meta | Muse | Yes |
| Moonshot AI | Kimi | No |
| Z.ai | GLM | No |
| MiniMax | MiniMax | Yes |

Every other company, and any with fewer than 6 models, has one plain list with no groups. On that day this made MiniMax a plain list.
Meta's Llama comes under another id (`meta-llama`) and is in Meta's "Other Models".

## What that gives

The rules were tried in a script on 2 January 2027 on OpenRouter's own list (`https://openrouter.ai/api/v1/models`, which needs no key): 490 models,
all of which make text. Batch variants were left out.

| Company | Main list |
|---|---|
| Anthropic | Claude Fable 5.2, Haiku 5.5, Mythos 5.2, Opus 5.6, Sonnet 5.6 |
| OpenAI | GPT-6.3 Astra, 6.2 Astra Pro, 6.2 Cyber, 6.2 Sol, 6.2 Sol Pro, 6.1 Terra, 6.1 Terra Pro, 6 Luna, 6 Luna Pro |
| Google | Gemini 4 Argon, 4 Carbon, 4 Hydrogen, 4 Neon, 3.8 Flash, 3.5 Flash Lite, 3.1 Pro |
| DeepSeek | DeepSeek V4.1 Flash, V4 Flash Vision, V4 Pro |
| Qwen | Qwen4 Max, Qwen3.8 Flash, 3.8 Max Prime, 3.8 Omni Flash, 3.7 Plus, Qwen3 Coder Flash, Coder Next |
| Mistral | Mistral 5 Flash, 5 Nano, Large 4, Medium 3.5, Small 4 |
| xAI | Grok 4.7, 4.20 Multi-Agent |
| Meta | Muse Ember 1.1, Glimmer 1.5, Spark 1.3 |
| Moonshot AI | Kimi K3, K3.1 Pro, K3.2 Flash |
| Z.ai | GLM 5.4, 5.3 Flash, 5.3 FlashX, 5.3 FlashX Legal, 5.3 Prime |
| MiniMax | MiniMax M4, M3.1 Flash |

## To settle or check when it is built

- The order within the main list: the largest model first. The price per message (`Model.price`) is the proposed measure, as the app cannot know
  the sizes of names such as Argon and Neon.
- Tests of the rules on real names from OpenRouter's list.
- Names without a version that are a company's newest, such as "Gemini Helium", land under "Other Models".
