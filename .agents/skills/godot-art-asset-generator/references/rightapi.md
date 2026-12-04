# RightAPI reference

The bundled helper defaults to `https://rightapi.io`. Set `RIGHTAPI_BASE_URL` or pass `--base-url` when the RightAPI console provides a different channel host.

| Slot | Environment variable | Model IDs |
| --- | --- | --- |
| 1 | `NANOBANANA_API_TOKEN` | `gpt-image-2`, `gpt-image-2-vip`, `gpt-image-2.5`, `gpt-image-2.5-flare`, `gpt-image-2.5-sunburst`, `gpt-image-2.6`, `gpt-image-2.6-flare`, `gpt-image-2.6-sunburst`, `nano-banana-2`, `nano-banana-2-lite`, `nano-banana-pro` |
| 2 | `NANOBANANA_API_TOKEN2` | `gemini-3-pro-image-preview`, `gemini-nano-banana-2.1`, `gpt-image-2`, `gpt-image-2.5-flare`, `gpt-image-2.5-sunburst`, `gpt-image-2.6-flare`, `gpt-image-2.6-sunburst` |

Gemini defaults to slot 2. Other models default to slot 1. For a shared GPT Image model, select the desired channel explicitly with `--token-slot 1` or `--token-slot 2`. An unsupported pairing or a missing selected token stops locally without an API call.

Run from the project root:

```powershell
$generator = '.agents/skills/godot-art-asset-generator/scripts/rightapi_generate.py'
python $generator --model gemini-nano-banana-2.1 --token-slot 2 --aspect-ratio 16:9 --image-size 1K --image assets/sprites/player/actions/novice_96/idle.png --prompt 'Create an idle animation sheet' --output artifacts/generated/gemini_idle.png
python $generator --model nano-banana-2 --token-slot 1 --aspect-ratio 16:9 --image-size 2K --prompt 'Create an idle animation sheet' --output artifacts/generated/legacy_idle.png
python $generator --model gpt-image-2 --token-slot 2 --size 1536x1024 --prompt 'Create an idle animation sheet' --output artifacts/generated/gpt_idle.png
```

## OpenAI Images

```text
POST {BASE_URL}/v1/images/generations
GET  {BASE_URL}/v1/tasks/{task_id}
```

The JSON payload uses `model`, `prompt`, `n`, `size` (pixel dimensions such as `1536x1024`), and `async: true`. Reference images use the top-level `image` array of data URLs. Image edits use `/v1/images/edits`.

## Gemini

```text
POST {BASE_URL}/v1beta/models/{model}:generateContent
GET  {BASE_URL}/v1/tasks/{task_id}
```

Use `gemini-3-pro-image-preview` or `gemini-nano-banana-2.1`. Put the prompt and references in `contents[].parts`; reference images use `inline_data` with pure base64 and a MIME type. Use `generationConfig.imageConfig.aspectRatio` and `imageSize` (`1K`, `2K`, or `4K`).

## Legacy Nano Banana

The legacy adapter submits `POST {BASE_URL}/draw/v1/images/generations`, with `model`, `prompt`, `n`, `async`, `size` (aspect ratio, not pixel dimensions), and `imageSize`. Optional references are sent as a top-level `image` array of data URLs. Use the slot 1 channel host that exposes this legacy route.

## Async results

Always send `async: true`, persist `task_id`, and poll every few seconds. OpenAI results return `data[].url`. Gemini results return the image URL in `candidates[].content.parts[].text`. A completed response may omit `status`; the terminal failure statuses are `failed`, `expired`, and `canceled`. Never retry a submission that already returned a task ID.

Do not put API tokens in examples, fixtures, logs, or source control.
