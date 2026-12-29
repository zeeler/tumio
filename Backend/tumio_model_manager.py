#!/usr/bin/env python
"""Download a Tumio model bundle from a best-performing Hugging Face endpoint."""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import sys
import time
import traceback
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from urllib.parse import urlparse

# hf-mirror-style endpoints do not always proxy the Xet CAS server.
os.environ.setdefault("HF_HUB_DISABLE_XET", "1")

import requests
from huggingface_hub import snapshot_download

REAL_STDOUT = sys.stdout
DEFAULT_ENDPOINTS = [
    "https://huggingface.co",
    "https://hf-mirror.com",
    "https://hf-mirror.net",
]


def emit(event: dict) -> None:
    print(json.dumps(event, ensure_ascii=False), file=REAL_STDOUT, flush=True)


def endpoint_host(endpoint: str) -> str:
    return urlparse(endpoint).netloc or endpoint.rstrip("/")


def probe_speed(endpoint: str, repo_id: str, revision: str) -> float | None:
    """Read a short range of a real weight file from the endpoint."""
    base = endpoint.rstrip("/")
    for filename in ("transformer/0.safetensors", "model_index.json"):
        url = f"{base}/{repo_id}/resolve/{revision}/{filename}"
        headers = {"User-Agent": "TumioMirrorProbe/1.0"}
        if filename.endswith(".safetensors"):
            headers["Range"] = "bytes=0-4194303"
        started = time.perf_counter()
        try:
            with requests.get(url, headers=headers, stream=True, timeout=(5, 20)) as response:
                if response.status_code not in (200, 206):
                    continue
                received = 0
                for chunk in response.iter_content(chunk_size=262144):
                    if not chunk:
                        continue
                    received += len(chunk)
                    if received >= 4 * 1024 * 1024:
                        break
                elapsed = max(time.perf_counter() - started, 0.001)
                if received >= 262144:
                    return received / elapsed
        except requests.RequestException:
            continue
    return None


def pick_endpoints(endpoints: list[str], downloads: list[dict]) -> list[str]:
    endpoints = list(dict.fromkeys(e.rstrip("/") for e in endpoints if e.strip()))
    if not endpoints:
        endpoints = list(DEFAULT_ENDPOINTS)
    if len(endpoints) == 1:
        return endpoints

    first = downloads[0]
    repo_id = str(first["repo_id"])
    revision = str(first["revision"])
    speeds: dict[str, float | None] = {}
    with ThreadPoolExecutor(max_workers=min(3, len(endpoints))) as pool:
        futures = {
            pool.submit(probe_speed, endpoint, repo_id, revision): endpoint
            for endpoint in endpoints
        }
        for future in as_completed(futures):
            endpoint = futures[future]
            try:
                speeds[endpoint] = future.result()
            except Exception:
                speeds[endpoint] = None
            if speeds[endpoint]:
                emit({
                    "type": "log",
                    "message": f"测速 {endpoint_host(endpoint)}：{speeds[endpoint] / 1e6:.1f} MB/s",
                })
            else:
                emit({
                    "type": "log",
                    "message": f"测速 {endpoint_host(endpoint)}：不可用",
                })
    return sorted(endpoints, key=lambda endpoint: speeds.get(endpoint) or -1, reverse=True)


def download_all(downloads: list[dict], endpoint: str) -> None:
    for entry in downloads:
        repo_id = str(entry["repo_id"])
        revision = str(entry["revision"])
        local_dir = Path(entry["local_dir"]).expanduser()
        local_dir.mkdir(parents=True, exist_ok=True)
        allow_patterns = entry.get("allow_patterns")
        emit({"type": "log", "message": f"下载仓库：{repo_id}（{endpoint_host(endpoint)}）"})
        with contextlib.redirect_stdout(sys.stderr):
            snapshot_download(
                repo_id=repo_id,
                revision=revision,
                local_dir=str(local_dir),
                allow_patterns=allow_patterns,
                max_workers=4,
                endpoint=endpoint,
            )
        emit({"type": "log", "message": f"仓库下载完成：{repo_id}"})


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("job", type=Path)
    args = parser.parse_args()
    started = time.perf_counter()
    try:
        job = json.loads(args.job.read_text(encoding="utf-8"))
        downloads = job.get("downloads", [])
        if not downloads:
            raise ValueError("下载任务为空")
        endpoints = job.get("endpoints") or DEFAULT_ENDPOINTS
        ranked = pick_endpoints(endpoints, downloads)
        last_error: Exception | None = None
        for index, endpoint in enumerate(ranked):
            emit({"type": "endpoint", "message": endpoint_host(endpoint)})
            try:
                download_all(downloads, endpoint)
                emit({"type": "log", "message": f"使用下载源：{endpoint_host(endpoint)}"})
                emit({"type": "log", "message": f"全部下载完成（{time.perf_counter() - started:.1f}s）"})
                return 0
            except Exception as exc:  # noqa: BLE001
                last_error = exc
                traceback.print_exc(file=sys.stderr)
                emit({
                    "type": "log",
                    "message": f"下载源 {endpoint_host(endpoint)} 失败，尝试下一个…",
                })
                if index + 1 >= len(ranked):
                    break
        raise RuntimeError(f"所有下载源均失败：{last_error}")
    except Exception as exc:
        traceback.print_exc(file=sys.stderr)
        emit({"type": "error", "message": str(exc)})
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
