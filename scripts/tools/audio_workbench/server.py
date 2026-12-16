"""Local Earshot workbench for the Godot project's audio assets."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from functools import lru_cache
import hashlib
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from importlib.metadata import version
import json
import mimetypes
import os
from pathlib import Path
import re
import shutil
import sys
from threading import RLock
import traceback
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import urlopen
from uuid import uuid4
import webbrowser

import soundfile as sf
from earshot import api, recipe
from earshot.build import build

HERE = Path(__file__).resolve().parent
TOOLS = HERE.parent
PROJECT = TOOLS.parents[1]
DEFAULT_OUTPUT = PROJECT / "artifacts/reviews/audio-workbench"
sys.path.insert(0, str(TOOLS))
from build_all_sfx_review import AUDIO_EXTENSIONS, inventory

EXTENSIONS = AUDIO_EXTENSIONS | {".opus", ".aiff", ".aif"}
REFERENCE_ROOT = PROJECT / "scripts/tools/audio_sources"
ASSET_TITLES = {
    "player_walk": "角色 · 移动",
    "copper_lamp_loop": "赤铜炉灯 · 喷火循环",
    "interest_tick": "利息 · 数字跳动",
    "interest_bonus": "利息 · 加成揭晓",
    "interest_arrive": "利息 · 到账",
    "bgm_menu": "菜单 / 营地 BGM",
    "bgm_battle": "战斗 BGM",
    "lightning_bright_approved": "落雷 · 原味提亮（确认版）",
    "before_light_sword_01": "光辉剑 · 修改前",
    "before_plasma_hit_01": "离子枪 · 修改前",
    "option_C_source": "电火花 · C 方案源音频",
    "option_C_preview": "电火花 · C 方案试听",
}
VARIANT_TITLES = {
    "exp_orb_collect": ("拾取", "经验球 · 第 {} 档"),
    "trade_type": ("界面与银行", "交易 · 打字变体 {}"),
    "stage": ("结算", "结算 · 第 {} 阶段"),
}
STATIC_FILES = {
    "/": ("index.html", "text/html"),
    "/app.js": ("app.js", "text/javascript"),
    "/style.css": ("style.css", "text/css"),
}


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path, data):
    temporary = path.with_name(path.name + ".tmp")
    temporary.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    temporary.replace(path)


def audio_info(path):
    try:
        info = sf.info(path)
    except sf.SoundFileError:
        return None, None, None
    return round(info.duration, 4), info.channels, info.samplerate


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def media_url(kind, key):
    return "/media?" + urlencode({"kind": kind, "id": key})


def take_snapshot():
    entries = inventory(audio_info=audio_info)
    manifest = read_json(REFERENCE_ROOT / "user_audio_manifest.json")
    descriptions = {row["asset"]: row["description"] for row in manifest["sounds"]}
    combat_library = (PROJECT / "scripts/audio/combat_sound_library.gd").read_text(encoding="utf-8")
    disabled = re.search(r"(?m)^const DISABLED_PATHS\b[^\n{]*\{([^}]*)\}", combat_library)
    disabled_paths = set(re.findall(r'"res://([^"]+)":\s*true\b', disabled[1])) if disabled else set()
    known_paths = {row["path"] for row in entries}
    additional_roots = [(PROJECT / "assets", "bgm")]
    for base, group in additional_roots:
        for file in sorted(base.rglob("*")):
            path = file.relative_to(PROJECT).as_posix()
            if file.suffix.lower() not in EXTENSIONS or path in known_paths or not file.is_file():
                continue
            is_music = group == "bgm" and "bgm" in file.parts
            seconds, channels, rate = audio_info(file)
            entries.append({
                "path": path, "title": file.stem, "category": "背景音乐" if is_music else
                "参考素材" if group == "reference" else "其他", "seconds": seconds,
                "channels": channels, "rate": rate, "exists": True,
                "status": group if is_music or group == "reference" else "active",
                "description": "", "references": [], "uses": [],
            })
    entries = [row for row in entries if row["path"] not in disabled_paths]
    for row in entries:
        path = row["path"]
        stem = Path(path).stem
        row["title"] = ASSET_TITLES.get(stem, row["title"])
        if stem == "player_walk":
            row["category"] = "角色"
        if stem.startswith("interest_") and row["exists"]:
            row["category"] = "财务"
        prefix, _, variant = stem.rpartition("_")
        if prefix in VARIANT_TITLES and variant.isdigit() and row["exists"]:
            row["category"], pattern = VARIANT_TITLES[prefix]
            row["title"] = pattern.format(int(variant))
            row["status"] = "active"
        row["description"] = descriptions.get(path, row["description"])
        row["url"] = media_url("asset", path) if row["exists"] else None
        row["target"] = path.startswith("assets/")
        row["loop"] = row["status"] == "bgm" or "_loop" in stem
    entries.sort(key=lambda row: (not row["exists"], row["status"] == "bgm",
                                  row["status"] == "reference", row["path"]))
    return {row["path"]: row for row in entries}


@lru_cache(maxsize=48)
def waveform(path, modified):
    with sf.SoundFile(path) as stream:
        block = max(1, (len(stream) + 179) // 180)
        peaks = [float(abs(chunk).max()) for chunk in stream.blocks(blocksize=block, dtype="float32")]
    return [round(peak, 4) for peak in peaks]


class Workbench:
    def __init__(self, output):
        self.output = output.resolve()
        self.candidates = self.output / "candidates"
        self.selected = self.output / "selected"
        self.candidates.mkdir(parents=True, exist_ok=True)
        (self.selected / "audio").mkdir(parents=True, exist_ok=True)
        self.manifest_path = self.selected / "manifest.json"
        self.manifest = (read_json(self.manifest_path) if self.manifest_path.exists() else
                         {"schema": 1, "project": PROJECT.name, "selections": []})
        if not self.manifest_path.exists():
            write_json(self.manifest_path, self.manifest)
        self.assets = take_snapshot()
        self.catalogue = api.sounds()["sounds"]
        self.designs = {row["id"]: row for row in self.catalogue}
        self.results = {}
        for location in sorted(self.candidates.glob("*/result.json"), reverse=True):
            result = read_json(location)
            if all((location.parent / clip["file"]).is_file() for clip in result["clips"]):
                self.results[result["id"]] = result
        self.jobs = {}
        self.lock = RLock()
        self.worker = ThreadPoolExecutor(max_workers=1, thread_name_prefix="earshot")

    def state(self):
        with self.lock:
            return {
                "project": PROJECT.name, "earshot": version("earshot"),
                "catalogue_count": len(self.catalogue), "output": str(self.selected),
                "assets": list(self.assets.values()),
                "results": sorted(self.results.values(), key=lambda row: row["created"], reverse=True),
                "selections": self.manifest["selections"],
                "jobs": [job.copy() for job in self.jobs.values() if job["status"] in {"queued", "running"}],
            }

    def search(self, query, domain, offset):
        if domain and domain not in {"game", "ui", "ambience", "motion", "music"}:
            raise ValueError("Unknown catalogue domain")
        matching = self.designs.get(query.casefold())
        if matching and (not domain or domain in matching["domains"]):
            rows = [matching]
        elif query:
            rows = api.sounds(search=query[:250], domain=domain or None)["sounds"]
        else:
            rows = [row for row in self.catalogue if not domain or domain in row["domains"]]
        return {"rows": rows[offset:offset + 12], "count": len(rows)}

    def submit(self, body):
        mode = body.get("mode")
        if mode not in {"make", "preset", "build", "recipe"}:
            raise ValueError("Unknown render mode")
        with self.lock:
            if any(job["status"] in {"queued", "running"} for job in self.jobs.values()):
                raise ValueError("Earshot is already rendering a sound")
            if mode == "preset":
                for result in self.results.values():
                    if result["mode"] == "preset" and result["sound"] == body.get("sound"):
                        return {"id": result["id"], "status": "done", "result": result}
            key = uuid4().hex
            self.jobs[key] = {"id": key, "status": "queued", "mode": mode}
            self.worker.submit(self.render, key, body)
            return self.jobs[key].copy()

    def job(self, key):
        with self.lock:
            job = self.jobs.get(key)
            if job:
                return job.copy()
            if key in self.results:
                return {"id": key, "status": "done", "result": self.results[key]}
            raise FileNotFoundError(key)

    def render(self, key, body):
        with self.lock:
            self.jobs[key]["status"] = "running"
        folder = self.candidates / key
        try:
            folder.mkdir()
            output = str(folder / "take.wav")
            mode = body["mode"]
            prompt = str(body.get("prompt") or "").strip()[:500]
            recipe_data = None
            if mode == "preset":
                sound = body.get("sound")
                if sound not in self.designs:
                    raise ValueError("Choose a valid Earshot design")
                result = api.make(sound=sound, out=output, fmt="wav", bits=16)
                prompt = self.designs[sound]["says"][0]
            elif mode == "recipe":
                recipe_data = recipe.check(body.get("recipe"))
                prompt = recipe_data.get("says", recipe_data["name"])
                result = api.make(recipe=recipe_data, out=output, fmt="wav", bits=16)
            elif not prompt:
                raise ValueError("Enter an English sound description")
            elif mode == "build":
                parts = body.get("parts") or []
                if not isinstance(parts, list) or len(parts) > 12 or not all(
                    isinstance(part, str) and 0 < len(part) <= 250 for part in parts
                ):
                    raise ValueError("Use up to 12 short part descriptions")
                result = build(prompt, out=output, parts=parts or None, listen=False, drafts=1, layers=False)
                recipe_data = result["recipe"]
            else:
                count = int(body.get("count", 1))
                duration = body.get("duration")
                if not 1 <= count <= 8:
                    raise ValueError("Choose 1 to 8 variations")
                if duration is not None and not 0.05 <= float(duration) <= 60:
                    raise ValueError("Duration must be between 0.05 and 60 seconds")
                loop = body.get("loop")
                if loop is not None and not isinstance(loop, bool):
                    raise ValueError("Invalid loop setting")
                result = api.make(prompt, out=output, n=count, fmt="wav", bits=16,
                                  dur=duration, loop=loop)
            clips = []
            for index, (file, take) in enumerate(zip(result["files"], result["takes"], strict=True), 1):
                path = Path(file).resolve()
                if path.parent != folder or path.suffix != ".wav":
                    raise ValueError("Earshot returned an unexpected output path")
                seconds, channels, rate = audio_info(path)
                clip_id = f"{key}-{index}"
                clips.append({
                    "id": clip_id, "file": path.name, "url": media_url("candidate", clip_id),
                    "seconds": seconds, "channels": channels, "rate": rate, "loop": bool(take.get("loop")),
                    "lufs": take.get("lufs_max"), "title": result["sound"], "index": index,
                    "warnings": take.get("checks", {}).get("warnings", []),
                })
            if not clips:
                raise ValueError("Earshot returned no audio")
            ready = {
                "id": key, "mode": mode, "prompt": prompt, "sound": result["sound"], "clips": clips,
                "summary": result["summary"], "recipe": recipe_data, "also": result.get("also", []),
                "created": datetime.now(timezone.utc).isoformat(),
            }
            write_json(folder / "result.json", ready)
            with self.lock:
                self.results[key] = ready
                self.jobs[key].update(status="done", result=ready)
        except Exception as error:
            traceback.print_exc()
            with self.lock:
                self.jobs[key].update(status="error", error=str(error))

    def candidate(self, key):
        result = self.results.get(key.partition("-")[0])
        clip = next((clip for clip in result["clips"] if clip["id"] == key), None) if result else None
        if not clip:
            raise FileNotFoundError(key)
        path = self.candidates / result["id"] / clip["file"]
        if path.resolve().parent != self.candidates / result["id"] or not path.is_file():
            raise FileNotFoundError(key)
        return path, clip, result

    def media(self, kind, key):
        with self.lock:
            if kind == "candidate":
                return self.candidate(key)[0]
            if kind == "asset" and key in self.assets and self.assets[key]["exists"]:
                path = (PROJECT / key).resolve()
                if path.is_relative_to(PROJECT) and path.is_file():
                    return path
        raise FileNotFoundError(key)

    def remove_staged_audio(self, entry):
        path = (self.selected / entry["file"]).resolve()
        if path.parent == self.selected / "audio":
            try:
                path.unlink(missing_ok=True)
            except OSError as error:
                print(f"Could not remove old staged audio {path.name}: {error}", file=sys.stderr)

    def stage(self, body):
        with self.lock:
            path, clip, result = self.candidate(str(body.get("candidate", "")))
            target = str(body.get("target") or "")
            if target and (target not in self.assets or not self.assets[target]["target"]):
                raise ValueError("Choose an audio asset from the current project")
            asset = self.assets.get(target)
            entry_id = hashlib.sha256((target or clip["id"]).encode("utf-8")).hexdigest()[:16]
            stem = Path(target).stem if target else result["sound"].replace("/", "_")
            stem = re.sub(r"[^\w-]", "_", stem)[:64]
            filename = f"audio/{stem}-{entry_id[:8]}-{clip['id'][:8]}-{clip['index']}.wav"
            dest = self.selected / filename
            entry = {
                "id": entry_id, "file": filename, "candidate": clip["id"],
                "target": "res://" + target if target else None,
                "target_title": asset["title"] if asset else None,
                "target_sha256": digest(PROJECT / target) if asset and (PROJECT / target).is_file() else None,
                "audio_sha256": digest(path), "sound": result["sound"], "prompt": result["prompt"],
                "seconds": clip["seconds"], "channels": clip["channels"], "rate": clip["rate"],
                "loop": clip["loop"], "recipe": result["recipe"], "note": str(body.get("note") or "")[:1000],
                "selected_at": datetime.now(timezone.utc).isoformat(),
            }
            def replaced(row):
                return row["id"] == entry_id or (target and not row["target"] and row["candidate"] == clip["id"])

            previous = [row for row in self.manifest["selections"] if replaced(row)]
            tmp = dest.with_suffix(".tmp")
            shutil.copyfile(path, tmp)
            tmp.replace(dest)
            manifest = {**self.manifest, "selections": [
                row for row in self.manifest["selections"] if not replaced(row)
            ] + [entry]}
            try:
                write_json(self.manifest_path, manifest)
            except OSError:
                if not any(row["file"] == filename for row in previous):
                    dest.unlink(missing_ok=True)
                raise
            self.manifest = manifest
            for row in previous:
                if row["file"] != filename:
                    self.remove_staged_audio(row)
            return manifest["selections"]

    def unstage(self, key):
        with self.lock:
            current = self.manifest["selections"]
            entry = next((row for row in current if row["id"] == key), None)
            if entry is None:
                return current
            manifest = {**self.manifest, "selections": [row for row in current if row["id"] != key]}
            write_json(self.manifest_path, manifest)
            self.manifest = manifest
            self.remove_staged_audio(entry)
            return manifest["selections"]


class Handler(BaseHTTPRequestHandler):
    def trusted(self):
        port = self.server.server_port
        hosts = {f"127.0.0.1:{port}", f"localhost:{port}"}
        origin = self.headers.get("Origin")
        return self.headers.get("Host") in hosts and (origin is None or origin in {
            "http://" + host for host in hosts
        })

    def response(self, data, content_type, status=HTTPStatus.OK):
        self.send_response(status)
        self.send_header("Content-Type", content_type + "; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; base-uri 'none'; frame-ancestors 'self'; form-action 'self'")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def json(self, data, status=HTTPStatus.OK):
        self.response(json.dumps(data, ensure_ascii=False).encode("utf-8"), "application/json", status)

    def serve_audio(self, path):
        with path.open("rb") as stream:
            size = os.fstat(stream.fileno()).st_size
            start, end = 0, size - 1
            requested = self.headers.get("Range")
            if requested:
                match = re.fullmatch(r"bytes=(\d*)-(\d*)", requested)
                if not match or not any(match.groups()):
                    self.send_error(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                    return
                first, last = match.groups()
                if first:
                    start = int(first)
                    end = min(end, int(last)) if last else end
                else:
                    start = max(0, size - int(last))
                if not start <= end:
                    self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                    self.send_header("Content-Range", f"bytes */{size}")
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
            self.send_response(HTTPStatus.PARTIAL_CONTENT if requested else HTTPStatus.OK)
            mime_type = {".wav": "audio/wav", ".ogg": "audio/ogg", ".opus": "audio/ogg"}.get(path.suffix.lower())
            self.send_header("Content-Type", mime_type or mimetypes.guess_type(path)[0] or "application/octet-stream")
            self.send_header("Accept-Ranges", "bytes")
            length = end - start + 1
            self.send_header("Content-Length", str(length))
            self.send_header("Cache-Control", "no-cache")
            if requested:
                self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            self.end_headers()
            if self.command != "HEAD":
                stream.seek(start)
                while length > 0:
                    data = stream.read(min(65536, length))
                    if not data:
                        break
                    self.wfile.write(data)
                    length -= len(data)

    def dispatch(self):
        if not self.trusted():
            self.json({"error": "Open the workbench using its local URL"}, HTTPStatus.FORBIDDEN)
            return
        app = self.server.workbench
        url = urlsplit(self.path)
        params = {key: values[0] for key, values in parse_qs(url.query).items()}
        path = url.path
        if self.command == "POST":
            count = int(self.headers.get("Content-Length", "0"))
            if self.headers.get_content_type() != "application/json" or not 0 < count <= 65536:
                raise ValueError("Expected a JSON request")
            body = json.loads(self.rfile.read(count))
            if not isinstance(body, dict):
                raise ValueError("Expected a JSON object")
            if path == "/api/jobs":
                self.json(app.submit(body), HTTPStatus.ACCEPTED)
            elif path == "/api/stage":
                self.json(app.stage(body))
            elif path == "/api/unstage":
                self.json(app.unstage(body.get("id")))
            elif path == "/api/refresh":
                assets = take_snapshot()
                with app.lock:
                    app.assets = assets
                self.json(app.state())
            else:
                raise FileNotFoundError(path)
        elif path in STATIC_FILES:
            filename, mime_type = STATIC_FILES[path]
            self.response((HERE / "static" / filename).read_bytes(), mime_type)
        elif path == "/api/state":
            self.json(app.state())
        elif path == "/api/ping":
            self.json({"project": str(PROJECT)})
        elif path == "/api/catalogue":
            query = params.get("q", "").strip()
            self.json(app.search(query, params.get("domain"), max(0, int(params.get("offset", 0)))))
        elif path == "/api/job":
            self.json(app.job(params.get("id", "")))
        elif path in {"/media", "/api/waveform"}:
            file = app.media(params.get("kind"), params.get("id"))
            if path == "/media":
                self.serve_audio(file)
            else:
                try:
                    peaks = waveform(file, file.stat().st_mtime_ns)
                except sf.SoundFileError:
                    peaks = []
                self.json({"peaks": peaks})
        else:
            raise FileNotFoundError(path)

    def handle_request(self):
        try:
            self.dispatch()
        except (BrokenPipeError, ConnectionAbortedError, ConnectionResetError):
            pass
        except FileNotFoundError:
            self.json({"error": "File or job not found"}, HTTPStatus.NOT_FOUND)
        except (ValueError, TypeError) as error:
            self.json({"error": str(error)}, HTTPStatus.BAD_REQUEST)
        except Exception:
            traceback.print_exc()
            self.json({"error": "Workbench error. Check the local server log."}, HTTPStatus.INTERNAL_SERVER_ERROR)

    do_GET = do_HEAD = do_POST = handle_request


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8784)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--open", action="store_true", help="open the page in the default browser")
    args = parser.parse_args()
    url = f"http://127.0.0.1:{args.port}"
    try:
        server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    except OSError:
        if args.open:
            try:
                with urlopen(url + "/api/ping", timeout=1) as response:
                    same_project = json.load(response).get("project") == str(PROJECT)
            except (OSError, ValueError):
                same_project = False
            if same_project:
                webbrowser.open(url)
                return
        raise
    with server:
        server.workbench = Workbench(args.output)
        print(f"Audio workbench: {url}", flush=True)
        print(f"Selected audio: {server.workbench.selected}", flush=True)
        if args.open:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
