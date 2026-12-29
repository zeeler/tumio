#!/usr/bin/env python
"""Tumio's local generation backend.

Reads a job JSON and writes JSON Lines progress/log events to stdout.
The model, LoRA and quantized weights are local; no network is required.
"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import resource
import sys
import time
import traceback
from pathlib import Path

import mlx.core as mx
from PIL import Image, ImageOps
from mflux.callbacks.instances.memory_saver import MemorySaver
from mflux.models.common.config import ModelConfig
from mflux.models.flux3.variants import Flux3Klein, Flux3KleinEdit
from mflux.models.qwen21.variants.edit.qwen_image_21_edit import QwenImage21Edit
from mflux.models.qwen21.variants.txt2img.qwen_image_21 import QwenImage21
from tumio_prompt_audit import parse_prompt_audit as _parse_prompt_audit
from tumio_prompt_audit import prompt_audit_request as _prompt_audit_request
from tumio_prompt_audit import wrong_reference_tags as _wrong_reference_tags

REAL_STDOUT = sys.stdout


def emit(event: dict) -> None:
    print(json.dumps(event, ensure_ascii=False), file=REAL_STDOUT, flush=True)


def _audit_reference_prompt(model, prompt: str, refs: list[str]):
    if getattr(model, "small_text_encoder", False):
        raise RuntimeError("当前模型使用 small text encoder，不支持参考图提示词检查")
    if getattr(model, "text_encoder", None) is None:
        raise RuntimeError("当前模型没有可用的视觉文本编码器")
    images = []
    for path in refs:
        with Image.open(path) as source:
            images.append(ImageOps.exif_transpose(source).convert("RGBA"))
    reply = model._vision_reply(_prompt_audit_request(prompt, len(images)), images, 512)
    parsed = _parse_prompt_audit(reply)
    if parsed is None:
        raise ValueError("无法解析模型返回的提示词检查结果")
    return parsed


class StepProgress:
    """Translate MFLUX's per-step callbacks into Tumio progress events."""

    def __init__(self, total: int, start: float = 0.12, end: float = 0.95):
        self.total = max(1, total)
        self.start = start
        self.end = end

    def call_before_loop(self, **kwargs) -> None:
        emit({
            "type": "progress",
            "stage": "denoise",
            "value": self.start,
            "current": 0,
            "total": self.total,
            "message": f"开始去噪（{self.total} 步）",
        })

    def call_in_loop(self, t, **kwargs) -> None:
        current = min(self.total, max(1, t + 1))
        value = self.start + (self.end - self.start) * current / self.total
        emit({
            "type": "progress",
            "stage": "denoise",
            "value": round(value, 4),
            "current": current,
            "total": self.total,
            "message": f"去噪 {current}/{self.total}",
        })

    def call_after_loop(self, **kwargs) -> None:
        emit({"type": "progress", "stage": "decode", "value": self.end, "message": "解码并保存图片"})


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("job", type=Path)
    args = parser.parse_args()

    started = time.perf_counter()
    cpu_started = resource.getrusage(resource.RUSAGE_SELF)
    try:
        job = json.loads(args.job.read_text(encoding="utf-8"))
        refs = [str(Path(p).expanduser().resolve()) for p in job.get("references", [])]
        prompt = str(job.get("prompt", "")).strip()
        original_prompt = prompt
        prompt_was_optimized = False
        prompt_optimization_seconds = 0.0
        prompt_audit_reason = ""
        auto_optimize_prompt = bool(job.get("auto_optimize_prompt", False))
        if not prompt:
            raise ValueError("提示词为空")
        if len(refs) > 6:
            raise ValueError("参考图最多 6 张")
        if any(not Path(p).is_file() for p in refs):
            raise FileNotFoundError("有参考图文件不存在")

        steps = int(job.get("steps", 8))
        model_name = str(job.get("model_name", job.get("model_id", "本地模型")))
        model_path = Path(job.get("model_path", "")).expanduser().resolve()
        if not model_path.is_dir():
            raise FileNotFoundError(f"模型目录不存在：{model_path}")
        model_config_name = str(job.get("model_config", "qwen_image_21"))
        if model_config_name not in ("qwen_image_21", "qwen_image_21_turbo", "flux3_klein"):
            raise ValueError(f"不支持的 model_config：{model_config_name}")
        if model_config_name == "qwen_image_21_turbo":
            if steps != 8:
                raise ValueError("官方 Qwen-Image-2.1 Turbo 只支持 8 步")
        elif model_config_name == "flux3_klein":
            if steps != 16:
                raise ValueError("FLUX 3 Image Klein 只支持 16 步")
        elif steps not in (4, 8, 35):
            raise ValueError("当前模型步数只支持 4 / 8 / 35")
        lora_value = job.get("lora_path")
        # Keep the .safetensors symlink path (do not resolve to the extension-less blob):
        # MFLUX uses the filename suffix to pick the LoRA reader.
        lora_path = Path(lora_value).expanduser().absolute() if lora_value else None
        if lora_path is not None and not lora_path.is_file():
            raise FileNotFoundError(f"LoRA 文件不存在：{lora_path}")
        seed = int(job.get("seed", 42))
        width = int(job.get("width", 864))
        height = int(job.get("height", 1152))
        if model_config_name == "flux3_klein" and (width % 16 or height % 16):
            raise ValueError("FLUX 3 Image Klein 的宽高必须是 16 的倍数")
        output = Path(job.get("output", "")).expanduser().resolve()
        output_resolution = int(job.get("output_resolution", 1024))
        low_ram = bool(job.get("low_ram", True))
        compute_name = job.get("compute_precision")
        if compute_name not in (None, "float16"):
            raise ValueError(f"不支持的 compute_precision: {compute_name}")
        compute_precision = mx.float16 if compute_name == "float16" else None
        negative_value = job.get("negative_prompt")
        negative_prompt = str(negative_value) if negative_value not in (None, "") else None
        guidance = float(job.get("guidance", 1.0))
        mode = "edit" if refs else "t2i"

        output.parent.mkdir(parents=True, exist_ok=True)
        emit({"type": "log", "message": f"开始：{model_name}，{mode}，参考图 {len(refs)} 张，{steps} 步，{width}×{height}"})
        emit({"type": "progress", "stage": "load", "value": 0.01, "message": "准备本地模型"})

        with contextlib.redirect_stdout(sys.stderr):
            emit({"type": "progress", "stage": "load", "value": 0.03, "message": f"加载模型：{model_name}"})
            t_load = time.perf_counter()
            if model_config_name == "flux3_klein":
                model_config = ModelConfig.flux3_image_klein()
                model_cls = Flux3KleinEdit if mode == "edit" else Flux3Klein
            elif model_config_name == "qwen_image_21_turbo":
                model_config = ModelConfig.qwen_image_21_turbo()
                model_cls = QwenImage21Edit if mode == "edit" else QwenImage21
            else:
                model_config = ModelConfig.qwen_image_21()
                model_config.sigma_shift_terminal = None if steps in (4, 8) else 0.02
                model_cls = QwenImage21Edit if mode == "edit" else QwenImage21
            model = model_cls(
                model_path=str(model_path),
                model_config=model_config,
                lora_paths=[str(lora_path)] if lora_path else None,
                lora_scales=[1.0] if lora_path else None,
                compute_precision=compute_precision,
            )
            load_seconds = time.perf_counter() - t_load
            emit({"type": "log", "message": f"模型加载完成（{load_seconds:.1f}s）"})
            if lora_path:
                emit({"type": "log", "message": f"已加载 {steps} 步 Turbo LoRA"})

            if (refs and auto_optimize_prompt
                    and model_config_name in ("qwen_image_21", "qwen_image_21_turbo")):
                emit({
                    "type": "progress",
                    "stage": "enhance",
                    "value": 0.06,
                    "message": "检查提示词与参考图…",
                })
                t_optimize = time.perf_counter()
                try:
                    needs_optimization, rewritten, prompt_audit_reason = _audit_reference_prompt(
                        model, prompt, refs
                    )
                    if needs_optimization:
                        if rewritten and rewritten.strip() and rewritten.strip() != prompt.strip():
                            wrong_tags = _wrong_reference_tags(rewritten, len(refs))
                            if wrong_tags:
                                emit({
                                    "type": "log",
                                    "message": "自动改写没有覆盖全部参考图标签，为避免丢失参考内容，沿用原提示词",
                                })
                            else:
                                prompt = rewritten.strip()
                                prompt_was_optimized = True
                                emit({
                                    "type": "log",
                                    "message": f"提示词已根据参考图自动优化（{time.perf_counter() - t_optimize:.1f}s）",
                                })
                        elif rewritten.strip():
                            emit({
                                "type": "log",
                                "message": "提示词检查完成：改写结果与原提示词一致，沿用原提示词",
                            })
                        else:
                            emit({
                                "type": "log",
                                "message": "提示词需要优化，但模型没有返回可用的改写；沿用原提示词",
                            })
                    else:
                        emit({"type": "log", "message": "提示词检查通过：无需根据参考图改写"})
                except Exception as exc:  # noqa: BLE001
                    traceback.print_exc(file=sys.stderr)
                    emit({
                        "type": "log",
                        "message": f"提示词检查失败：{str(exc)[:240]}；尝试改写后继续",
                    })
                    try:
                        fallback = model.rewrite_prompt(prompt, refs)
                        if fallback and fallback.strip() and fallback.strip() != prompt.strip():
                            prompt = fallback.strip()
                            prompt_was_optimized = True
                            emit({"type": "log", "message": "已使用备用改写继续生成"})
                        else:
                            emit({"type": "log", "message": "备用改写没有产生变化，沿用原提示词"})
                    except Exception as fallback_exc:  # noqa: BLE001
                        traceback.print_exc(file=sys.stderr)
                        emit({
                            "type": "log",
                            "message": f"当前模型无法自动优化提示词：{str(fallback_exc)[:200]}；沿用原提示词",
                        })
                prompt_optimization_seconds = time.perf_counter() - t_optimize

            emit({"type": "progress", "stage": "encode", "value": 0.08, "message": "编码提示词和参考图"})

            saver = MemorySaver(
                model=model,
                keep_transformer=not low_ram,
                cache_limit_bytes=1000**3 if low_ram else None,
                num_seeds=1,
                keep_text_encoder=False,
            )
            model.callbacks.register(saver)
            model.callbacks.register(StepProgress(steps))
            emit({"type": "log", "message": "开始去噪"})
            t_gen = time.perf_counter()
            if model_config_name == "flux3_klein":
                if mode == "edit":
                    image = model.generate_image(
                        seed=seed,
                        prompt=prompt,
                        image_paths=refs,
                        num_inference_steps=steps,
                        height=height,
                        width=width,
                    )
                else:
                    image = model.generate_image(
                        seed=seed,
                        prompt=prompt,
                        num_inference_steps=steps,
                        height=height,
                        width=width,
                    )
            elif mode == "edit":
                image = model.generate_image(
                    seed=seed,
                    prompt=prompt,
                    num_inference_steps=steps,
                    guidance=guidance,
                    negative_prompt=negative_prompt,
                    image_paths=refs,
                    width=width,
                    height=height,
                    output_resolution=output_resolution,
                    use_kv_cache=True,
                    strength=1.0,
                )
            else:
                image = model.generate_image(
                    seed=seed,
                    prompt=prompt,
                    num_inference_steps=steps,
                    guidance=guidance,
                    negative_prompt=negative_prompt,
                    width=width,
                    height=height,
                )
            generation_seconds = time.perf_counter() - t_gen
            image.save(output, overwrite=True)
            total_seconds = time.perf_counter() - started
            peak_gb = mx.get_peak_memory() / 1e9

        cpu_finished = resource.getrusage(resource.RUSAGE_SELF)
        cpu_seconds = (
            cpu_finished.ru_utime - cpu_started.ru_utime
            + cpu_finished.ru_stime - cpu_started.ru_stime
        )
        emit({"type": "log", "message": f"生成完成（{generation_seconds:.1f}s），已保存"})
        emit({"type": "progress", "stage": "done", "value": 1.0, "message": "完成"})
        emit({
            "type": "result",
            "image": str(output),
            "seed": seed,
            "width": width,
            "height": height,
            "steps": steps,
            "prompt_used": prompt,
            "original_prompt": original_prompt,
            "prompt_optimized": prompt_was_optimized,
            "prompt_optimization_seconds": round(prompt_optimization_seconds, 2),
            "prompt_audit_reason": prompt_audit_reason,
            "total_seconds": round(total_seconds, 2),
            "generation_seconds": round(generation_seconds, 2),
            "load_seconds": round(load_seconds, 2),
            "peak_memory_gb": round(peak_gb, 2),
            "cpu_seconds": round(cpu_seconds, 2),
            "cpu_avg_cores": round(cpu_seconds / max(total_seconds, 0.001), 2),
            "process_peak_rss_gb": round(cpu_finished.ru_maxrss / 1e9, 2),
        })
        return 0
    except Exception as exc:
        traceback.print_exc(file=sys.stderr)
        emit({"type": "error", "message": str(exc)})
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
