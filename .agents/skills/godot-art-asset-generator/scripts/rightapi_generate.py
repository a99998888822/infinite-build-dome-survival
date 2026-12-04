#!/usr/bin/env python3
"""Generate an image through RightAPI without ever storing the API token."""

from __future__ import annotations

import argparse
import base64
import gzip
import json
import mimetypes
import os
import re
import sys
import urllib.request
import urllib.error
import zlib
import time
from pathlib import Path
from urllib.parse import urlsplit


BASE_URL = "https://rightapi.io"
TASK_LOG = Path("artifacts/generated/.rightapi_tasks.jsonl")
COMMON_HEADERS = {
    "Accept": "application/json, text/plain, */*",
    "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
    "Accept-Encoding": "gzip, deflate",
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/131.0.0.0 Safari/537.36"
    ),
}
GEMINI_MODELS = {"gemini-nano-banana-2.1", "gemini-3-pro-image-preview"}
LEGACY_NANO_MODELS = {"nano-banana-2", "nano-banana-2-lite", "nano-banana-pro"}
SHARED_MODELS = {
    "gpt-image-2",
    "gpt-image-2.5-flare",
    "gpt-image-2.5-sunburst",
    "gpt-image-2.6-flare",
    "gpt-image-2.6-sunburst",
}
TOKEN_MODELS = {
    1: SHARED_MODELS | LEGACY_NANO_MODELS | {"gpt-image-2-vip", "gpt-image-2.5", "gpt-image-2.6"},
    2: SHARED_MODELS | GEMINI_MODELS,
}
TOKEN_ENV = {1: "NANOBANANA_API_TOKEN", 2: "NANOBANANA_API_TOKEN2"}
MODELS = TOKEN_MODELS[1] | TOKEN_MODELS[2]
TERMINAL_FAILURES = {"failed", "expired", "canceled"}


def read_json(url: str, request: urllib.request.Request) -> dict:
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read()
            status = response.status
            content_encoding = (response.headers.get("Content-Encoding") or "").lower()
    except urllib.error.HTTPError as error:
        body = error.read(512).decode("utf-8", errors="replace")
        raise RuntimeError(f"RightAPI HTTP {error.code}: {body[:240]}") from error
    except urllib.error.URLError as error:
        raise RuntimeError(f"RightAPI network error: {error.reason}") from error
    if status < 200 or status >= 300:
        raise RuntimeError(f"RightAPI HTTP {status}")
    if content_encoding == "gzip":
        try:
            raw = gzip.decompress(raw)
        except OSError as error:
            raise RuntimeError("RightAPI returned invalid gzip data") from error
    elif content_encoding == "deflate":
        try:
            raw = zlib.decompress(raw)
        except zlib.error as error:
            raise RuntimeError("RightAPI returned invalid deflate data") from error
    if not raw.strip():
        raise RuntimeError(f"RightAPI returned an empty response from {url}")
    try:
        data = json.loads(raw.decode("utf-8-sig"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        preview = raw[:240].decode("utf-8", errors="replace")
        raise RuntimeError(f"RightAPI returned non-JSON data: {preview!r}") from error
    if not isinstance(data, dict):
        raise RuntimeError("RightAPI returned a JSON value that is not an object")
    return data


def image_data_url(path: Path) -> str:
    mime_type, _ = mimetypes.guess_type(path.name)
    if mime_type not in {"image/png", "image/jpeg", "image/webp", "image/gif"}:
        raise ValueError(f"unsupported reference image type: {path}")
    if not path.is_file():
        raise FileNotFoundError(f"reference image not found: {path}")
    if path.stat().st_size > 50 * 1024 * 1024:
        raise ValueError(f"reference image exceeds 50 MB: {path}")
    encoded = base64.b64encode(path.read_bytes()).decode("ascii")
    return f"data:{mime_type};base64,{encoded}"


def select_token_slot(model: str, requested: int | None) -> int:
    slot = requested if requested is not None else (2 if model in GEMINI_MODELS else 1)
    if model not in TOKEN_MODELS.get(slot, set()):
        raise ValueError(f"model {model} is not supported by token slot {slot}")
    return slot


def draw_request(
    prompt: str, model: str, images: list[Path], *,
    size: str | None, aspect_ratio: str | None, image_size: str | None,
) -> tuple[str, dict]:
    if model not in MODELS:
        raise ValueError(f"unsupported model: {model}")
    if model in GEMINI_MODELS:
        if size is not None:
            raise ValueError("--size is only for GPT Image; use --aspect-ratio and --image-size")
        parts = [{"text": prompt}]
        for image in images:
            header, encoded = image_data_url(image).split(",", 1)
            mime_type = header.removeprefix("data:").removesuffix(";base64")
            if mime_type not in {"image/png", "image/jpeg", "image/webp"}:
                raise ValueError(f"unsupported Gemini reference image type: {mime_type}")
            parts.append({"inline_data": {"mime_type": mime_type, "data": encoded}})
        config = {"imageSize": image_size or "1K"}
        if aspect_ratio is not None:
            config["aspectRatio"] = aspect_ratio
        return f"/v1beta/models/{model}:generateContent", {
            "async": True,
            "contents": [{"role": "user", "parts": parts}],
            "generationConfig": {"imageConfig": config},
        }
    if model in LEGACY_NANO_MODELS:
        if size is not None:
            raise ValueError("--size is only for GPT Image; use --aspect-ratio and --image-size")
        payload = {
            "model": model, "prompt": prompt, "n": 1, "async": True,
            "size": aspect_ratio or "1:1", "imageSize": image_size or "1K",
        }
        if images:
            payload["image"] = [image_data_url(image) for image in images]
        return "/draw/v1/images/generations", payload
    if aspect_ratio is not None or image_size is not None:
        raise ValueError("GPT Image uses --size, not --aspect-ratio or --image-size")
    if size not in {None, "auto"} and not re.fullmatch(r"[1-9][0-9]*x[1-9][0-9]*", size):
        raise ValueError("--size must be auto or a pixel size such as 1536x1024")
    payload = {"model": model, "prompt": prompt, "n": 1, "size": size or "auto", "async": True}
    if images:
        payload["image"] = [image_data_url(image) for image in images]
    return ("/v1/images/edits" if images else "/v1/images/generations"), payload


def result_url(task: dict) -> str | None:
    urls = [item.get("url") for item in task.get("data") or [] if isinstance(item, dict)]
    for candidate in task.get("candidates") or []:
        content = candidate.get("content") if isinstance(candidate, dict) else None
        if isinstance(content, dict):
            urls.extend(part.get("text") for part in content.get("parts") or [] if isinstance(part, dict))
    return next(
        (url.strip() for url in urls if isinstance(url, str) and re.fullmatch(r"https?://[^\s]+", url.strip())),
        None,
    )


def append_task_record(record: dict[str, object], task_log: Path) -> None:
    task_log.parent.mkdir(parents=True, exist_ok=True)
    with task_log.open("a", encoding="utf-8") as stream:
        stream.write(json.dumps(record, ensure_ascii=True) + "\n")


def find_task_record(task_id: str, task_log: Path) -> dict[str, object] | None:
    if not task_log.is_file():
        return None
    for line in reversed(task_log.read_text(encoding="utf-8").splitlines()):
        try:
            record = json.loads(line)
        except json.JSONDecodeError:
            continue
        if isinstance(record, dict) and record.get("task_id") == task_id and record.get("status") == "submitted":
            return record
    return None


def _read_token(variable: str) -> str | None:
    token = os.environ.get(variable, "").strip()
    if token:
        return token
    if os.name == "nt":
        try:
            import winreg

            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment") as key:
                token, _ = winreg.QueryValueEx(key, variable)
            if isinstance(token, str) and token.strip():
                return token.strip()
        except OSError:
            pass
    return None


def request_image(
    prompt: str,
    model: str,
    poll_seconds: float,
    timeout_seconds: float,
    images: list[Path],
    task_log: Path,
    output_path: Path,
    resume_task_id: str | None = None,
    *,
    base_url: str = BASE_URL,
    size: str | None = None,
    aspect_ratio: str | None = None,
    image_size: str | None = None,
    token_slot: int | None = None,
) -> str:
    if resume_task_id:
        saved = find_task_record(resume_task_id, task_log)
        if saved is None:
            raise RuntimeError(f"task ID is not present in task log: {resume_task_id}")
        slot = saved.get("token_slot", 1)
        if slot not in TOKEN_ENV or (token_slot is not None and token_slot != slot):
            raise RuntimeError("resume task must use the original token slot")
        if saved.get("base_url") and saved["base_url"] != base_url:
            raise RuntimeError("resume task base URL differs from the logged submission; pass the original --base-url")
    else:
        slot = select_token_slot(model, token_slot)
    variable = TOKEN_ENV[slot]
    token = _read_token(variable)
    if not token:
        raise RuntimeError(f"{variable} is not set in the process or Windows user environment")
    if resume_task_id:
        task_id = resume_task_id
    else:
        route, payload_data = draw_request(
            prompt, model, images, size=size, aspect_ratio=aspect_ratio, image_size=image_size,
        )
        draw_url = base_url + route
        payload = json.dumps(payload_data, ensure_ascii=False).encode("utf-8")
        request = urllib.request.Request(
            draw_url,
            data=payload,
            headers={
                **COMMON_HEADERS,
                "Authorization": f"Bearer {token}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        data = read_json(draw_url, request)
        submission_status = data.get("status")
        task_id = data.get("task_id")
        if not isinstance(task_id, str) or not task_id:
            if submission_status in TERMINAL_FAILURES:
                raise RuntimeError(f"RightAPI submission {submission_status}: {data.get('error')}")
            raise RuntimeError("RightAPI draw submission did not return task_id")
        append_task_record(
            {
                "submitted_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                "task_id": task_id,
                "model": model,
                "token_slot": slot,
                "base_url": base_url,
                "output": str(output_path),
                "status": "submitted",
            },
            task_log,
        )
        if submission_status in TERMINAL_FAILURES:
            append_task_record({"task_id": task_id, "status": submission_status}, task_log)
            raise RuntimeError(f"RightAPI submission {submission_status} ({task_id}): {data.get('error')}")
    deadline = time.monotonic() + timeout_seconds
    while time.monotonic() < deadline:
        task_url = f"{base_url}/v1/tasks/{task_id}"
        task_request = urllib.request.Request(
            task_url,
            headers={**COMMON_HEADERS, "Authorization": f"Bearer {token}"},
        )
        task = read_json(task_url, task_request)
        status = task.get("status") or task.get("state")
        result_data = task.get("data")
        candidates = task.get("candidates")
        # Some Images-compatible completed responses omit status and expose
        # the result directly as data/candidates. Treat those as completed.
        direct_result = isinstance(result_data, list) or isinstance(candidates, list)
        if status is None and direct_result:
            status = "completed"
        if status in {"queued", "processing", "in_progress", "pending"}:
            time.sleep(poll_seconds)
            continue
        if status in TERMINAL_FAILURES:
            error = task.get("error", {})
            detail = error.get("message", "unknown task error") if isinstance(error, dict) else str(error)
            append_task_record(
                {"task_id": task_id, "status": status, "error": detail},
                task_log,
            )
            raise RuntimeError(f"RightAPI task {status} ({task_id}): {detail}")
        if status not in {"completed", "success", "succeeded"}:
            raise RuntimeError(f"RightAPI task returned unexpected status: {status!r}")
        url = result_url(task)
        if url is not None:
            append_task_record({"task_id": task_id, "status": "completed", "url": url}, task_log)
            return url
        raise RuntimeError("RightAPI task completed without data URL or supported result")
    raise RuntimeError(f"RightAPI task timed out after {timeout_seconds:.0f}s: {task_id}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--prompt")
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--model", default="gemini-nano-banana-2.1", choices=sorted(MODELS))
    parser.add_argument("--token-slot", type=int, choices=(1, 2), help="API token slot; Gemini defaults to 2, other models to 1")
    parser.add_argument("--base-url", default=os.environ.get("RIGHTAPI_BASE_URL") or BASE_URL)
    parser.add_argument("--size", help="GPT Image pixel dimensions, e.g. 1536x1024")
    parser.add_argument("--aspect-ratio", help="Nano Banana aspect ratio, e.g. 16:9")
    parser.add_argument("--image-size", choices=("1K", "2K", "4K"), help="Nano Banana resolution tier")
    parser.add_argument("--poll-seconds", type=float, default=3.0)
    parser.add_argument("--timeout-seconds", type=float, default=600.0)
    parser.add_argument("--image", action="append", type=Path, default=[])
    parser.add_argument("--task-log", type=Path, default=TASK_LOG)
    parser.add_argument("--resume-task")
    args = parser.parse_args()
    if not args.resume_task and not args.prompt:
        parser.error("--prompt is required for a new task")
    base = urlsplit(args.base_url)
    if base.scheme != "https" or not base.hostname or base.username or base.query or base.fragment:
        parser.error("--base-url must be an HTTPS API base URL without user info, query, or fragment")
    args.task_log.parent.mkdir(parents=True, exist_ok=True)
    url = request_image(
        args.prompt or "",
        args.model,
        args.poll_seconds,
        args.timeout_seconds,
        args.image,
        args.task_log,
        args.output,
        args.resume_task,
        base_url=args.base_url.rstrip("/"),
        size=args.size,
        aspect_ratio=args.aspect_ratio,
        image_size=args.image_size,
        token_slot=args.token_slot,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    image_request = urllib.request.Request(
        url, headers={"Accept": "image/*", "User-Agent": COMMON_HEADERS["User-Agent"]},
    )
    try:
        with urllib.request.urlopen(image_request, timeout=120) as response:
            image_bytes = response.read()
            content_type = response.headers.get_content_type()
    except (urllib.error.HTTPError, urllib.error.URLError) as error:
        raise RuntimeError(f"image download failed: {error}") from error
    if not image_bytes:
        raise RuntimeError("image URL returned an empty body")
    if content_type not in {"image/png", "image/jpeg", "image/webp", "image/gif"}:
        if not image_bytes.startswith((b"\x89PNG", b"\xff\xd8", b"RIFF", b"GIF8")):
            raise RuntimeError(f"image URL returned unexpected content type: {content_type}")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(image_bytes)
    append_task_record(
        {"status": "downloaded", "output": str(args.output), "url": url},
        args.task_log,
    )
    print(args.output)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"rightapi_generate: {error}", file=sys.stderr)
        raise SystemExit(1)
