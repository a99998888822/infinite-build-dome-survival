# AGENTS.md

## Git commit authorization

- Do not create Git commits without the user's explicit authorization. Requests to implement, fix, test, or edit files do not authorize committing.
- Leave changes uncommitted for the user to review unless they explicitly ask for a commit. Do not infer permission from earlier unrelated tasks.
- Do not push commits or rewrite existing commit history without the user's explicit authorization for those actions.

## Spell VFX art direction

- The user's preferred visual reference is the existing copper lamp's spray flame (`scripts/effects/copper_lamp_flame.gd` and `shaders/effects/copper_lamp_flame.gdshader`). Keep future spell VFX coherent with its pixel-art style: clear stepped silhouettes, broad color clusters, restrained particles, and readable palette steps. Preserve each element's own colors and identity.
- Adapt pixelfx techniques to the current project's effects. Do not wholesale replace project effects with pixelfx originals. Compare the current effect, candidate references, and proposed adaptation direction on a review page before implementing the corresponding VFX refactor.

## Dungeon prop art direction

- The approved style sample is `artifacts/reference/dungeon_prop_style/source_board_r04.png`; the full rule set, palette, prompt template and acceptance thresholds live in [docs/asset/dungeon_prop_art_style.md](docs/asset/dungeon_prop_art_style.md). Generate new dungeon props, obstacles and scene pieces in that style, and reduce world props to **64x64** (2x display), not 128.
- In short: flat solid fills with hard edges and a dark contour that lands on exactly one source pixel at 64, two to three tones per face, six to ten planes per prop, orthographic top-down. No oil-paint brushwork, gradients, speckle or pixel grid in the source; the pixel look comes only from the Picxel reduction step, which must pass the locked 16-colour palette.
- The shipped near-view corner artwork is finished asset. Use it as tone and construction reference only; never regenerate it, and never reuse its pixel grid as a style reference.

## Character sprite scale (grey-haired character)

- The approved look for this character, confirmed 2026-11-27, is **72x72 source at 2.0 display scale**: 82x124 screen px, about 2.5 m at 50 px per metre, i.e. 25 source px per metre — the same grain as world props. 96 at 1x read too small (84 px) and 96 at 2x too big (168 px), so do not re-open that comparison.
- Every later variant of this character (animation frames, expressions, outfits) must land on 72 and reuse one shared palette, otherwise frames will shift colour. The still-derived sheet uses the 11 colours in `artifacts/previews/char_grey_hair_scales/r01/work/char_grey_hair.pal`; the video-derived stand/run frames use the 16 colours in `artifacts/previews/char_grey_hair_anim_72/r08/anim72.pal` (see [docs/asset/character_grey_hair_anim_72_20261127.md](docs/asset/character_grey_hair_anim_72_20261127.md)). Pick one palette before merging the two into a single atlas.
- 72px character frames must keep the source's detail and colour: merge only single stray pixels, never whole 2-4 px regions, and never repaint a closed contour across the grid — at most pull a light silhouette cell one tone darker. Eyes and other sub-cell features are re-stated explicitly on the 72 grid instead of being averaged away by the block vote. The record and the exact params live in [docs/asset/character_grey_hair_anim_72_20261127.md](docs/asset/character_grey_hair_anim_72_20261127.md).
- The only source is a 384x384 preview whose real pixel grid is 96 (384 = 96x4); 72 is a faithful reduction of that 96 master and must never be produced by upscaling a smaller image. "Bigger and finer" requires a genuine 128/192 redraw. Do not invent animation frames: this asset arrived as one still frame, so ask for the original GIF or a frame sequence before building idle/move/attack.

## External-image pixel art workflow

For requests to pixelize supplied high-resolution images, convert references into pixel-art assets, process character expressions, or use Picxel on image files, read `.agents/skills/picxel-external-images/SKILL.md` and use that project workflow. It accepts external files, requires no image-generation tool or image API key, and records AI-guided local pixel repairs honestly. Prefer it over the global Picxel generation workflow for these tasks. Source-code reviews and replacement of already completed assets do not start a new conversion task.

A bare "picxel" or a request to open/setup Picxel in this project opens the project skill's panel (normally port 8771) and reads its existing settings; it does not start conversion. Keep the global panel's job separate. When the user has selected inputs in the global panel for this task, follow the skill's `adopt-job` procedure instead of asking them to select everything again. Explicit requests for upstream image-model redrawing or creation from scratch follow the corresponding art-generation workflow; do not present local pixel conversion as model redrawing.

## Encoding Rules for Codex on Windows

This project uses UTF-8 for source code, JSON data, Markdown design docs, Godot scenes, and Godot scripts.

When working in this repository on Windows:

- Treat every text file as UTF-8. Prefer UTF-8 without BOM for new files unless the existing file already uses a different encoding.
- Do not rely on the active PowerShell or console code page for reading or writing non-ASCII text.
- Prefer `apply_patch` for focused edits. Keep patches small and avoid rewriting entire Chinese documents unless necessary.
- When using PowerShell to read text, pass `-Encoding UTF8`, for example `Get-Content -Encoding UTF8`.
- When using PowerShell to write text, pass `-Encoding UTF8` explicitly and verify the result before continuing.
- For bulk text transforms, prefer Python with explicit `encoding="utf-8"` on every `open()`, `Path.read_text()`, and `Path.write_text()` call.
- Avoid passing Chinese text through fragile shell here-strings, redirected `echo`, or default `Out-File` calls. These can produce question-mark mojibake on some Windows shells.
- Do not put Chinese literals directly inside inline scripts passed through PowerShell, including `@' ... '@ | python -`, `python -c "..."`, `node -e "..."`, or similar command strings. Even when the target file is opened as UTF-8, the script source itself may already have been decoded through the console code page and can silently turn Chinese literals into question marks.
- If a command must generate or compare non-ASCII text, use one of these safer approaches:
  - Prefer `apply_patch` for small edits that include Chinese text.
  - Reuse already-correct text read from existing UTF-8 files instead of retyping Chinese literals in the command.
  - Use ASCII-only inline scripts with Unicode escapes such as `"\u672a\u5b58\u5728"` for Chinese constants.
  - Write a temporary UTF-8 script file with a tool that preserves bytes, then execute that file, instead of piping script text through PowerShell.
- After editing Chinese text, JSON strings, or Godot text resources, check for accidental replacement characters or mojibake before finalizing.
- Do not trust terminal-rendered Chinese alone as proof of correctness. PowerShell output may render mojibake while the file is still valid, or render replacement-looking text after the file has already been damaged. Use byte/escape-based checks for verification.

Recommended quick checks:

```powershell
rg '\x{FFFD}|\?{4,}' . --glob '!AGENTS.md'
git diff --check
```

Safer Python verification pattern:

```powershell
@'
from pathlib import Path
text = Path("docs/asset/asset_checklist_summary.md").read_text(encoding="utf-8", errors="replace")
bad_question_run = "?" * 4
for line_no, line in enumerate(text.splitlines(), 1):
    if "\ufffd" in line or bad_question_run in line:
        print(line_no, line.encode("unicode_escape").decode("ascii"))
'@ | python -
```

When writing automation scripts from PowerShell, keep the script source ASCII-only whenever possible. Build Chinese strings using Unicode escapes or copy them from previously decoded UTF-8 file content; never manually retype long Chinese rows inside a PowerShell here-string.

PowerShell Compatibility Notes:

- This environment may use Windows PowerShell 5.x, which does not support Bash-style heredocs such as `<<'PATCH'`. To invoke `apply_patch`, use a tool-native patch call when available; otherwise write the patch to a UTF-8 temporary file and pipe it with `Get-Content -Raw -Encoding UTF8 <file> | apply_patch`.
- Do not use Bash operators such as `||` or `&&` in PowerShell commands. Check `$LASTEXITCODE` or `$?` explicitly, for example: `$result = rg 'pattern' .; if ($LASTEXITCODE -ne 0) { 'NONE' }`.
- Do not assume `godot` or `godot4` is installed. Probe with `Get-Command godot -ErrorAction SilentlyContinue` and `Get-Command godot4 -ErrorAction SilentlyContinue`.
- If PATH probing does not find Godot, check running processes, common install directories, and desktop/start-menu shortcuts. Resolve `.lnk` targets instead of searching only for directly named executables; for example:
  ```powershell
  $shortcut = 'C:\Users\<user>\Desktop\Godot*.lnk'
  $shell = New-Object -ComObject WScript.Shell
  Get-ChildItem -Path $shortcut -File -ErrorAction SilentlyContinue | ForEach-Object {
      $link = $shell.CreateShortcut($_.FullName)
      $link.TargetPath
  }
  ```
- Verify that the resolved target exists, then use its absolute path for headless validation. Report `GODOT_NOT_FOUND` only after PATH, process, common-directory, and shortcut checks all fail; do not treat a missing shell command alone as proof that Godot is unavailable.
- Avoid PowerShell here-strings for commands containing Chinese or other non-ASCII literals, even when the destination file is UTF-8. Prefer a small `apply_patch` edit, an ASCII-only script with `\uXXXX` escapes, or a temporary script written with explicit UTF-8 encoding.
- When a multiline patch fails with a PowerShell parser error, do not retry the same `<<...` syntax. Switch immediately to `@' ... '@ | apply_patch` or a UTF-8 temporary patch file, and keep the patch content separate from the command string.
- For verification commands that intentionally return a non-zero status, capture the result and normalize the status before running subsequent checks; do not chain them with Bash syntax.

Godot-specific notes:

- Keep `.gd`, `.tscn`, `.tres`, `.json`, and `.md` files UTF-8 encoded.
- Do not hand-create `.gd.uid` files unless Godot itself generated them or the project already follows that convention.
- Preserve existing line endings unless a formatter or project convention says otherwise.

## Godot Headless Debugging

- User preference: Godot validation must not take focus, appear on top, or cover the browser. Use headless checks first. For GPU screenshots, use `scripts/tools/run_godot_background.py` on its private Windows desktop without switching the input desktop; the helper passes `--background-capture`. Verify the actual engine desktop and `foreground_samples=0`. Do not launch a normal visible game window for automated validation. Keep this behavior confined to review runs, not normal gameplay settings.

- For Godot script, scene, autoload, or runtime changes, automatically use headless validation when Godot is available.
- Locate `godot.exe`/`godot4.exe` using PATH probing first, then resolve desktop/start-menu `.lnk` shortcuts when necessary. Use the discovered absolute executable path to run:
  `godot.exe --headless --editor --path <project> --quit`
  and, when runtime behavior matters, the Bootstrap or main scene with `--headless --path <project> --scene <scene> --quit-after 120`.
- Check output for Parse/Compile/SCRIPT ERROR, validation warnings/errors, and self-test failures. Report `GODOT_NOT_FOUND` if no executable is available.
