#!/usr/bin/env python
"""Check the default Tumio model for newer upstream versions.

The checker is intentionally read-only. It reports candidates to the app;
downloading and replacing a model is handled by the app after the user
confirms, using the normal model downloader.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import time
import traceback
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import requests

REAL_STDOUT = sys.stdout
USER_AGENT = "TumioModelUpdates/0.4.0"
REQUEST_TIMEOUT = (5, 18)
DEFAULT_HF_ENDPOINTS = [
    "https://huggingface.co",
    "https://hf-mirror.com",
    "https://hf-mirror.net",
]

OFFICIAL_FAMILIES: dict[str, dict[str, str]] = {
    "qwen-image": {
        "label": "Qwen-Image",
        "hf_author": "Qwen",
        "modelscope_org": "qwen",
        "modelscope_query": "Qwen-Image",
        "civitai_query": "Qwen Image",
        "civitai_creator": "CivitaiOfficial",
    },
    "flux": {
        "label": "FLUX",
        "hf_author": "black-forest-labs",
        "modelscope_org": "black-forest-labs",
        "modelscope_query": "FLUX",
        "civitai_query": "FLUX",
        "civitai_creator": "CivitaiOfficial",
    },
}


def emit(event: dict[str, Any]) -> None:
    print(json.dumps(event, ensure_ascii=False), file=REAL_STDOUT, flush=True)


def iso_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def short_sha(value: str | None) -> str:
    return (value or "")[:7]


def safe_error(exc: BaseException) -> str:
    text = " ".join(str(exc).split())
    return text[:420] or exc.__class__.__name__


def version_tuple(value: str) -> tuple[int, ...]:
    return tuple(int(part) for part in value.split("."))


class RepositoryNotFound(RuntimeError):
    pass


class HFClient:
    """Hugging Face metadata API client with mirror fallback."""

    def __init__(self, endpoints: list[str] | None):
        cleaned = [str(e).rstrip("/") for e in (endpoints or []) if str(e).strip()]
        self.endpoints = list(dict.fromkeys(cleaned)) or list(DEFAULT_HF_ENDPOINTS)

    @staticmethod
    def _host(endpoint: str) -> str:
        return re.sub(r"^https?://", "", endpoint).rstrip("/")

    def _promote(self, endpoint: str) -> None:
        if endpoint in self.endpoints:
            self.endpoints.remove(endpoint)
            self.endpoints.insert(0, endpoint)

    def _demote(self, endpoint: str) -> None:
        if endpoint in self.endpoints:
            self.endpoints.remove(endpoint)
            self.endpoints.append(endpoint)

    def _get(self, path: str, params: dict[str, Any] | None = None) -> Any:
        last_error = "没有可用的 Hugging Face 地址"
        for endpoint in list(self.endpoints):
            url = endpoint + path
            try:
                response = requests.get(
                    url,
                    params=params,
                    headers={"User-Agent": USER_AGENT, "Accept": "application/json"},
                    timeout=REQUEST_TIMEOUT,
                )
            except requests.RequestException as exc:
                last_error = f"{self._host(endpoint)}: {safe_error(exc)}"
                self._demote(endpoint)
                continue
            if response.status_code == 404:
                raise RepositoryNotFound(f"{path} 在 {self._host(endpoint)} 上不存在")
            if response.status_code != 200:
                last_error = f"{self._host(endpoint)}: HTTP {response.status_code}"
                self._demote(endpoint)
                continue
            try:
                data = response.json()
            except ValueError as exc:
                last_error = f"{self._host(endpoint)}: 返回的不是 JSON（{safe_error(exc)}）"
                self._demote(endpoint)
                continue
            self._promote(endpoint)
            return data
        raise RuntimeError(last_error)

    def repo(self, repo_id: str) -> dict[str, Any]:
        data = self._get(f"/api/models/{repo_id}")
        if not isinstance(data, dict):
            raise RuntimeError("Hugging Face 返回了无效的仓库信息")
        return data

    def search(
        self,
        query: str | None = None,
        author: str | None = None,
        limit: int = 50,
        sort: str = "lastModified",
    ) -> list[dict[str, Any]]:
        params: dict[str, Any] = {
            "limit": limit,
            "sort": sort,
            "direction": -1,
        }
        if query:
            params["search"] = query
        if author:
            params["author"] = author
        data = self._get("/api/models", params=params)
        if not isinstance(data, list):
            raise RuntimeError("Hugging Face 搜索返回了无效结果")
        return [item for item in data if isinstance(item, dict)]

    def tree(self, repo_id: str, revision: str) -> list[dict[str, Any]]:
        data = self._get(
            f"/api/models/{repo_id}/tree/{revision}",
            params={"recursive": "true", "expand": "false"},
        )
        if not isinstance(data, list):
            raise RuntimeError("Hugging Face 返回了无效的文件列表")
        return [item for item in data if isinstance(item, dict)]


def quantization_tokens(quantization: str) -> list[str]:
    match = re.search(r"(\d+)", quantization or "")
    if not match:
        return []
    digits = match.group(1)
    return [f"{digits}bit", f"{digits}-bit", f"q{digits}"]


def has_quantization_token(name: str, tokens: list[str]) -> bool:
    if not tokens:
        return True
    lowered = name.lower()
    return any(
        re.search(rf"(?<![a-z0-9]){re.escape(token)}(?![a-z0-9])", lowered)
        for token in tokens
    )


def lineage_name(name: str, tokens: list[str]) -> str:
    """Normalize away quant/format/version suffixes for lineage comparison."""
    text = name.lower()
    text = re.sub(r"(?<![a-z0-9])v\d+(?:\.\d+)*(?![a-z0-9])", "", text)
    for token in tokens:
        text = re.sub(
            rf"(?<![a-z0-9]){re.escape(token)}(?![a-z0-9])", "", text
        )
    text = re.sub(r"(?<![a-z0-9])(?:mlx|mflux)(?![a-z0-9])", "", text)
    return re.sub(r"[^a-z0-9]+", "", text)


def explicit_version(name: str) -> tuple[int, ...] | None:
    matches = re.findall(r"(?<![a-z0-9])v(\d+(?:\.\d+)*)(?![a-z0-9])", name, re.I)
    if not matches:
        return None
    return max(version_tuple(value) for value in matches)


def search_query_for(name: str) -> str:
    text = re.sub(
        r"(?i)(?:[-_.]?(?:q\d+|bf16|fp16|fp8|\d+bit|\d+-bit))$", "", name
    )
    text = re.sub(r"(?i)(?:[-_.]?v\d+(?:\.\d+)*)$", "", text)
    return text.strip("-_ .") or name


def qwen_image_version(name: str) -> tuple[int, ...] | None:
    match = re.match(
        r"(?i)^qwen[\s_-]*image(?:[\s._-]+v?(\d+(?:\.\d+)*))?",
        name.strip(),
    )
    if not match or not match.group(1):
        return None
    parsed = version_tuple(match.group(1))
    if len(parsed) == 1 and parsed[0] >= 100:
        return None
    return parsed


def flux_version(name: str) -> tuple[int, ...] | None:
    match = re.match(
        r"(?i)^flux(?:[.\s_-]+)(\d+(?:\.\d+)*)",
        name.strip(),
    )
    return version_tuple(match.group(1)) if match else None


def is_flux_image_model(name: str) -> bool:
    lowered = name.lower()
    return not any(word in lowered for word in ("action", "pup", "moderation", "encoder"))


def files_to_check(model: dict[str, Any], source: dict[str, Any]) -> list[str]:
    if source.get("subdirectory", "model") == "model":
        return list(model.get("requiredModelFiles") or [])
    patterns = source.get("allowPatterns")
    if patterns:
        return list(patterns)
    return list(model.get("requiredLoraFiles") or [])


def missing_required(tree: list[dict[str, Any]], required: list[str]) -> list[str]:
    if not required:
        return []
    present = {
        str(item.get("path") or "")
        for item in tree
        if item.get("type") != "directory"
    }
    return [path for path in required if path not in present]


def find_newer_repo(
    hf: HFClient,
    model: dict[str, Any],
    source: dict[str, Any],
    current_info: dict[str, Any],
) -> dict[str, Any] | None:
    """Find a newer repository for the same model lineage and quantization."""
    repo_id = str(source.get("repoID") or "")
    if "/" not in repo_id:
        return None
    owner, name = repo_id.split("/", 1)
    tokens = (
        quantization_tokens(str(model.get("quantization") or ""))
        if source.get("subdirectory", "model") == "model"
        else []
    )
    normalized = lineage_name(name, tokens)
    current_version = explicit_version(name)
    current_created = str(current_info.get("createdAt") or "")
    query = search_query_for(name)
    results = hf.search(query=query, author=owner, limit=50, sort="createdAt")

    candidates: list[dict[str, Any]] = []
    for item in results:
        candidate_id = str(item.get("id") or "")
        if not candidate_id.startswith(owner + "/") or candidate_id == repo_id:
            continue
        candidate_name = candidate_id.split("/", 1)[1]
        if lineage_name(candidate_name, tokens) != normalized:
            continue
        if tokens and not has_quantization_token(candidate_name, tokens):
            continue
        candidate_version = explicit_version(candidate_name)
        if candidate_version and current_version:
            if candidate_version <= current_version:
                continue
        elif candidate_version and not current_version:
            pass
        elif current_version and not candidate_version:
            continue
        elif str(item.get("createdAt") or "") <= current_created:
            continue
        candidates.append(item)

    candidates.sort(
        key=lambda item: (
            explicit_version(str(item.get("id") or "").split("/", 1)[-1]) or (),
            str(item.get("createdAt") or ""),
        ),
        reverse=True,
    )

    first_incompatible: dict[str, Any] | None = None
    for item in candidates[:8]:
        candidate_id = str(item.get("id"))
        try:
            info = hf.repo(candidate_id)
            revision = str(info.get("sha") or "")
            if not revision:
                continue
            tree = hf.tree(candidate_id, revision)
        except Exception:
            continue
        required = files_to_check(model, source)
        if not missing_required(tree, required):
            return {
                "repoID": candidate_id,
                "revision": revision,
                "info": info,
                "missing": [],
            }
        if first_incompatible is None:
            first_incompatible = {
                "repoID": candidate_id,
                "revision": revision,
                "info": info,
                "missing": missing_required(tree, required),
            }
    return first_incompatible


def check_current_model(
    model: dict[str, Any],
    hf: HFClient,
) -> tuple[dict[str, Any] | None, bool, list[str]]:
    downloads = list(model.get("downloads") or [])
    errors: list[str] = []
    current_checked = bool(downloads)
    target_sources: list[dict[str, Any]] = []
    changed_notes: list[str] = []
    changed_urls: list[str] = []
    compatibility_notes: list[str] = []
    changed_any = False
    compatible = True

    for source in downloads:
        repo_id = str(source.get("repoID") or "")
        installed = str(source.get("revision") or "")
        if not repo_id:
            current_checked = False
            errors.append("当前模型缺少上游仓库信息")
            continue
        try:
            info = hf.repo(repo_id)
        except Exception as exc:
            current_checked = False
            errors.append(f"读取上游仓库 {repo_id} 失败：{safe_error(exc)}")
            target_sources.append(
                {
                    "repoID": repo_id,
                    "revision": installed,
                    "subdirectory": str(source.get("subdirectory") or "model"),
                    "allowPatterns": source.get("allowPatterns"),
                    "changed": False,
                }
            )
            continue

        latest = str(info.get("sha") or installed)
        target_repo = repo_id
        target_revision = latest
        changed = latest != installed
        missing: list[str] = []
        if not changed:
            try:
                newer = find_newer_repo(hf, model, source, info)
            except Exception as exc:
                current_checked = False
                errors.append(f"查询 {repo_id} 的同一模型新仓库失败：{safe_error(exc)}")
                newer = None
            if newer:
                target_repo = str(newer["repoID"])
                target_revision = str(newer["revision"])
                missing = list(newer.get("missing") or [])
                changed = True
                latest_info = newer.get("info") or {}
                changed_notes.append(
                    f"发现同一模型的新仓库 {target_repo}（替代 {repo_id}，发布日期 {str(latest_info.get('createdAt') or '')[:10]}）"
                )
        else:
            try:
                tree = hf.tree(repo_id, latest)
                missing = missing_required(tree, files_to_check(model, source))
            except Exception as exc:
                current_checked = False
                errors.append(f"读取 {repo_id} 更新后的文件列表失败：{safe_error(exc)}")
                missing = ["无法验证上游文件列表"]

        if changed:
            changed_any = True
            changed_urls.append(f"https://huggingface.co/{target_repo}")
            if target_repo == repo_id:
                changed_notes.append(
                    f"{repo_id} 有新提交：{short_sha(installed)} → {short_sha(target_revision)}"
                )
            if missing:
                compatible = False
                compatibility_notes.append(
                    f"{target_repo} 缺少所需文件：{'、'.join(missing[:4])}"
                )
        target_sources.append(
            {
                "repoID": target_repo,
                "revision": target_revision,
                "subdirectory": str(source.get("subdirectory") or "model"),
                "allowPatterns": source.get("allowPatterns"),
                "changed": changed,
            }
        )

    if not changed_any:
        return None, current_checked, errors

    downloads_target = [
        {
            "repoID": item["repoID"],
            "revision": item["revision"],
            "subdirectory": item["subdirectory"],
            "allowPatterns": item["allowPatterns"],
        }
        for item in target_sources
    ]
    notes = list(compatibility_notes)
    if not compatible:
        notes.append("上游文件结构或 LoRA 文件名已经变化；为避免无法加载，暂不提供自动替换。")
    elif errors:
        notes.append("部分上游信息未完整读取；可以稍后重试检查。")

    candidate = {
        "id": f"current-{model.get('id')}",
        "modelID": model.get("id"),
        "kind": "current",
        "title": f"{model.get('name')} 有新版本",
        "summary": "；".join(changed_notes),
        "sources": ["Hugging Face"],
        "sourceURL": changed_urls[0] if changed_urls else None,
        "compatible": compatible,
        "downloads": downloads_target,
        "estimatedBytes": int(model.get("sizeBytes") or 0) or None,
        "notes": notes,
    }
    return candidate, current_checked, errors


def hf_family_models(
    hf: HFClient, family: str, config: dict[str, str]
) -> list[dict[str, Any]]:
    author = config["hf_author"]
    items = hf.search(author=author, limit=100, sort="lastModified")
    models: list[dict[str, Any]] = []
    for item in items:
        repo_id = str(item.get("id") or "")
        if not repo_id.startswith(author + "/"):
            continue
        name = repo_id.split("/", 1)[1]
        version = (
            qwen_image_version(name)
            if family == "qwen-image"
            else (flux_version(name) if is_flux_image_model(name) else None)
        )
        if version is None:
            continue
        models.append(
            {
                "sourceID": "huggingface",
                "source": "Hugging Face",
                "name": name,
                "repo": repo_id,
                "version": version,
                "url": f"https://huggingface.co/{repo_id}",
                "updated": item.get("lastModified"),
            }
        )
    return models


def modelscope_family_models(
    family: str, config: dict[str, str]
) -> list[dict[str, Any]]:
    response = requests.put(
        "https://www.modelscope.cn/api/v1/dolphin/models",
        json={
            "Name": config["modelscope_query"],
            "PageNumber": 1,
            "PageSize": 50,
        },
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "application/json",
            "Content-Type": "application/json",
        },
        timeout=REQUEST_TIMEOUT,
    )
    response.raise_for_status()
    payload = response.json()
    models = (
        ((payload.get("Data") or {}).get("Model") or {}).get("Models") or []
        if isinstance(payload, dict)
        else []
    )
    organization = config["modelscope_org"].lower()
    result: list[dict[str, Any]] = []
    for item in models:
        path = str(item.get("Path") or "")
        name = str(item.get("Name") or "")
        if path.lower() != organization:
            continue
        if family == "qwen-image":
            if not name.lower().startswith("qwen-image"):
                continue
            version = qwen_image_version(name)
        else:
            if not name.lower().startswith("flux") or not is_flux_image_model(name):
                continue
            version = flux_version(name)
        if version is None:
            continue
        result.append(
            {
                "sourceID": "modelscope",
                "source": "ModelScope",
                "name": name,
                "repo": f"{path}/{name}",
                "version": version,
                "url": f"https://www.modelscope.cn/models/{path}/{name}",
                "updated": None,
            }
        )
    return result


def civitai_family_models(
    family: str, config: dict[str, str]
) -> list[dict[str, Any]]:
    response = requests.get(
        "https://civitai.com/api/v1/models",
        params={
            "query": config["civitai_query"],
            "limit": 50,
            "types": "Checkpoint",
        },
        headers={"User-Agent": USER_AGENT, "Accept": "application/json"},
        timeout=REQUEST_TIMEOUT,
    )
    response.raise_for_status()
    payload = response.json()
    items = payload.get("items") if isinstance(payload, dict) else []
    creator = config["civitai_creator"].lower()
    result: list[dict[str, Any]] = []
    for item in items or []:
        if not isinstance(item, dict):
            continue
        if str((item.get("creator") or {}).get("username") or "").lower() != creator:
            continue
        if item.get("type") != "Checkpoint":
            continue
        name = str(item.get("name") or "")
        version = (
            qwen_image_version(name)
            if family == "qwen-image"
            else (flux_version(name) if is_flux_image_model(name) else None)
        )
        if version is None:
            continue
        result.append(
            {
                "sourceID": "civitai",
                "source": "Civitai",
                "name": name,
                "repo": f"civitai:{item.get('id')}",
                "version": version,
                "url": f"https://civitai.com/models/{item.get('id')}",
                "updated": None,
            }
        )
    return result


def build_family_candidate(
    model: dict[str, Any],
    models: list[dict[str, Any]],
) -> dict[str, Any] | None:
    family = str(model.get("family") or "")
    config = OFFICIAL_FAMILIES.get(family)
    current_version_text = str(model.get("familyVersion") or "")
    if not config or not current_version_text:
        return None
    try:
        current_version = version_tuple(current_version_text)
    except ValueError:
        return None
    newer = [
        item
        for item in models
        if tuple(item.get("version") or ()) > current_version
    ]
    if not newer:
        return None
    latest_version = max(tuple(item["version"]) for item in newer)
    group = [item for item in newer if tuple(item["version"]) == latest_version]
    order = {"huggingface": 0, "modelscope": 1, "civitai": 2}
    group.sort(key=lambda item: (order.get(item["sourceID"], 9), item["name"]))
    primary = group[0]
    names = list(dict.fromkeys(item["name"] for item in group))
    source_names = list(dict.fromkeys(item["source"] for item in group))
    version_text = ".".join(str(part) for part in latest_version)
    current_label = f"{config['label']} {current_version_text}"
    summary_names = "、".join(names[:4])
    return {
        "id": f"family-{family}-{version_text}",
        "modelID": None,
        "kind": "family",
        "title": f"发现同系列新版本：{primary['name']}",
        "summary": (
            f"检测到 {summary_names}，高于当前使用的 {current_label} 系列。"
            "当前只提供更新提示；要一键下载并替换，需要该版本兼容当前运行时。"
        ),
        "sources": source_names,
        "sourceURL": primary.get("url"),
        "compatible": False,
        "downloads": None,
        "estimatedBytes": None,
        "notes": [
            "已检测并提示，但不会自动覆盖当前可用模型。",
            "可以先打开模型页面查看；等出现兼容当前运行时的 MFLUX 版本并完成适配后，才能下载使用。",
        ],
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("job", type=Path)
    args = parser.parse_args()
    started = time.perf_counter()
    try:
        query = json.loads(args.job.read_text(encoding="utf-8"))
        model = query.get("model") if isinstance(query, dict) else None
        if not isinstance(model, dict):
            raise ValueError("更新检查任务缺少模型信息")

        hf = HFClient(query.get("huggingFaceEndpoints") or [])
        errors: list[str] = []
        candidates: list[dict[str, Any]] = []

        emit({"type": "progress", "message": "检查当前模型的上游仓库…"})
        try:
            current_candidate, current_checked, current_errors = check_current_model(model, hf)
        except Exception as exc:  # noqa: BLE001
            current_candidate = None
            current_checked = False
            current_errors = [f"当前模型检查失败：{safe_error(exc)}"]
            traceback.print_exc(file=sys.stderr)
        errors.extend(current_errors)
        if current_candidate:
            candidates.append(current_candidate)

        family = str(model.get("family") or "")
        config = OFFICIAL_FAMILIES.get(family)
        family_models: list[dict[str, Any]] = []
        family_errors: dict[str, str] = {}

        if config:
            emit({"type": "progress", "message": "检查 Hugging Face 同系列模型…"})
            try:
                family_models.extend(hf_family_models(hf, family, config))
            except Exception as exc:
                family_errors["huggingface"] = safe_error(exc)
                errors.append(f"Hugging Face 同系列检查失败：{safe_error(exc)}")

            emit({"type": "progress", "message": "检查 ModelScope 同系列模型…"})
            try:
                family_models.extend(modelscope_family_models(family, config))
            except Exception as exc:
                family_errors["modelscope"] = safe_error(exc)
                errors.append(f"ModelScope 检查失败：{safe_error(exc)}")

            emit({"type": "progress", "message": "检查 Civitai 同系列模型…"})
            try:
                family_models.extend(civitai_family_models(family, config))
            except Exception as exc:
                family_errors["civitai"] = safe_error(exc)
                errors.append(f"Civitai 检查失败：{safe_error(exc)}")

        family_candidate = build_family_candidate(model, family_models)
        if family_candidate:
            candidates.append(family_candidate)

        sources = [
            {
                "id": "huggingface",
                "name": "Hugging Face",
                "ok": not current_errors and "huggingface" not in family_errors,
                "detail": (
                    f"当前模型 {len(model.get('downloads') or [])} 个上游仓库与同系列官方模型已检查。"
                ),
            },
            {
                "id": "modelscope",
                "name": "ModelScope",
                "ok": "modelscope" not in family_errors,
                "detail": (
                    f"{config['label']} 官方系列模型已检查。"
                    if config
                    else "当前模型系列没有配置官方查询。"
                ),
            },
            {
                "id": "civitai",
                "name": "Civitai",
                "ok": "civitai" not in family_errors,
                "detail": (
                    f"{config['label']} 官方 Checkpoint 已检查。"
                    if config
                    else "当前模型系列没有配置官方查询。"
                ),
            },
        ]
        for source in sources:
            if source["id"] in family_errors:
                source["detail"] = f"请求失败：{family_errors[source['id']]}"
            if source["id"] == "huggingface" and current_errors:
                source["ok"] = False
                source["detail"] = f"当前模型检查失败：{current_errors[0]}"

        report = {
            "modelID": model.get("id"),
            "modelName": model.get("name"),
            "checkedAt": iso_now(),
            "currentModelChecked": current_checked,
            "candidates": candidates,
            "sources": sources,
            "errors": errors,
        }
        emit({"type": "result", "report": report})
        emit({
            "type": "log",
            "message": f"模型更新检查完成（{time.perf_counter() - started:.1f}s）",
        })
        return 0
    except Exception as exc:  # noqa: BLE001
        traceback.print_exc(file=sys.stderr)
        emit({"type": "error", "message": str(exc)})
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
