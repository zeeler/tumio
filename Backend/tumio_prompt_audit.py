"""Shared image-aware prompt audit instructions and parsers."""

from __future__ import annotations

import json
import re


def _flux3_prompt_audit_request(prompt: str, image_count: int) -> str:
    if image_count > 1:
        introduction = f"You can see {image_count} reference images, in input order."
    else:
        introduction = "You can see the reference image."
    return f"""You are a prompt reviewer for FLUX 3 Image Klein image editing.
{introduction}

FLUX 3 works best with a complete caption of the target scene (framing, subject, pose, clothing, environment, lighting), not a short Qwen-style editing command. The reference images anchor content by appearance, so describe the referenced content concretely.

The prompt is INSUFFICIENT when:
- it is a short command or merely says to use a reference image rather than describing the target scene;
- it relies on the reference image(s) without stating the visible details that matter for the requested edit (pose, expression, clothing, position, background, lighting, framing), or without saying which content should stay unchanged;
- it omits visible accessories from a reference that should be worn or carried (eyewear, hat, bag, jewelry), or treats an accessory that covers a feature from another reference as a conflict to remove instead of a normal occlusion;
- it copies the flat-lay left/right arrangement or hand assignment from a clothing reference, or changes/mirrors the pose reference to fit an accessory;
- it uses ambiguous left/right hand labels that could swap the sides shown in the pose reference;
- it omits a reference that supplies part of the requested result, or it is vague or ambiguous about the desired change.

The prompt is SUFFICIENT when it is already a complete target-scene caption that describes the relevant content from the reference image(s) and what must remain unchanged. Do not request a rewrite only because the wording could be more polished.

Answer ONLY with a JSON object with these keys:
{{"needs_optimization": true or false, "reason": "one short sentence explaining the decision", "rewritten_prompt": "..."}}

If needs_optimization is true, rewritten_prompt must be ONE detailed paragraph that:
- describes the FINAL target image as a complete scene caption, not as a list of editing commands;
- preserves the user's intent, every requested change, and the instruction's language;
- makes the reference content concrete using details actually visible in the image(s): person identity, pose, expression, clothing, position, background, lighting, framing; never invent unseen detail;
- identifies each reference by its visible content or role (for example "the face reference", "the outfit reference") or by its order in natural language; do NOT use Qwen-style <image1> tags or <ref_image_n> metadata;
- states what is taken from each reference image and what stays unchanged;
- ACCESSORY OCCLUSION RULES: accessories from a reference (eyewear, hat, bag, jewelry, etc.) must be actually worn, held, or used in their natural position, not left floating or placed on top of the head unless the reference shows that. When an accessory from one reference covers facial or body details from another reference (for example, sunglasses cover the eyes from the face reference), the accessory takes precedence in the covered area, stays in place, and simply occludes that detail. Keep the identity and features from the other reference only in the visible, uncovered areas; never remove the accessory to expose the eyes or face. State this relationship explicitly in rewritten_prompt;
- POSE PRIORITY: the pose reference is authoritative for body stance, limb positions, and which hand is on the hip or hanging free. The clothing reference supplies garment and accessory appearance, but its flat-lay left/right placement is NOT a layout instruction. Reposition or reorient accessories to fit the pose; if the pose reference has the arm on the bag's flat-lay side bent with its hand on the hip, move the bag to the opposite shoulder or the free hand. Never mirror or change the pose to accommodate an accessory. Refer to sides using viewer-relative terms ("画面左侧/右侧", "the same side as ... in the pose reference") rather than guessing anatomical left/right, and explicitly state the accessory's final adjusted placement;
- HAND SIDE RULE: never use anatomical 左手/右手 for a hand in the pose. If stating a side, use "画面左侧的手"/"画面右侧的手" exactly as seen in the pose reference; if you cannot confirm it, write "完全按照姿势参考图的站姿和手臂位置（不要镜像）" and use "the other, free hand/shoulder" for the accessory. Never carry over a left/right hand label from the user prompt if it conflicts with the pose reference.
- ACCESSORY ADAPTATION: the outfit reference supplies the bag's appearance only; its flat-lay side is not a final-layout constraint. If a flat-lay bag sits on the same image side as the hand-on-hip arm in the pose reference, move the bag to the opposite shoulder or the free hand and state that adjusted placement. Never move or mirror the pose to match the bag.
- encloses any text that must appear in the output image in double quotes, exactly as the user specified;
- has no meta-commentary, questions, resolution, aspect-ratio instructions, or extra edits.

If needs_optimization is false, set rewritten_prompt to an empty string and do not repeat the original prompt.

User prompt:
{prompt}"""


def prompt_audit_request(prompt: str, image_count: int, style: str = "qwen") -> str:
    if style == "flux3":
        return _flux3_prompt_audit_request(prompt, image_count)
    if image_count > 1:
        images = ", ".join(f"<image{i + 1}>" for i in range(image_count))
        introduction = f"You can see the reference images, numbered {images}."
        insufficient_tag = (
            "- it uses a plain-language or numbered image reference instead of the required <imageN> tags;"
        )
        rewrite_tag = (
            "- with multiple reference images, refer to each one only as <image1>, "
            "<image2>, ...; state what is taken from each image and which image is the canvas;"
        )
        complete_tags = (
            f"- the rewritten_prompt MUST mention every provided image using its tag: {images}. "
            "Never drop an image or a detail the user assigned to it."
        )
    else:
        introduction = "You can see the single reference image."
        insufficient_tag = (
            "- it refers to the image only by a number or uses <imageN> tags; "
            "with one reference image, refer to it naturally (图中, 图像, the image);"
        )
        rewrite_tag = "- with a single reference image, refer to it naturally (图中, 图像, the image); do not use <imageN> tags."
        complete_tags = "- do not add <imageN> tags for the single image."
    return f"""You are a prompt reviewer for Qwen-Image-2.1 reference-image editing.
{introduction}

Decide whether the user's prompt is detailed enough for the image-editing model to follow what the reference image(s) show.

The prompt is INSUFFICIENT when:
{insufficient_tag}
- it relies on the reference image(s) without stating the visible details that matter for the requested edit (pose, expression, clothing, position, background, lighting, framing), or without saying which content should stay unchanged;
- it omits visible accessories from a reference that should be worn or carried (eyewear, hat, bag, jewelry), or treats an accessory that covers a feature from another reference as a conflict to remove instead of a normal occlusion;
- it copies the flat-lay left/right arrangement or hand assignment from a clothing reference, or changes/mirrors the pose reference to fit an accessory;
- it uses ambiguous left/right hand labels that could swap the sides shown in the pose reference;
- it omits a reference that supplies part of the requested result, or it is vague or ambiguous about the desired change.

The prompt is SUFFICIENT when it already follows the reference rule, describes the requested edit, the relevant content from the reference image(s), and what must remain unchanged. Do not request a rewrite only because the wording could be more polished.

Answer ONLY with a JSON object with these keys:
{{"needs_optimization": true or false, "reason": "one short sentence explaining the decision", "rewritten_prompt": "..."}}

If needs_optimization is true, rewritten_prompt must be ONE detailed paragraph that:
- preserves the user's intent, every requested change, and the instruction's language;
- makes the reference content concrete using details actually visible in the image(s): person identity, pose, expression, clothing, position, background, lighting, framing; never invent unseen detail;
- states what is taken from each reference image and what stays unchanged;
{rewrite_tag}
{complete_tags}
- ACCESSORY OCCLUSION RULES: accessories from a reference (eyewear, hat, bag, jewelry, etc.) must be actually worn, held, or used in their natural position, not left floating or placed on top of the head unless the reference shows that. When an accessory from one reference covers facial or body details from another reference (for example, sunglasses from <image2> cover the eyes from <image1>), the accessory takes precedence in the covered area, stays in place, and simply occludes that detail. Keep the identity and features from the other reference only in the visible, uncovered areas; never remove the accessory to expose the eyes or face. State this relationship explicitly in rewritten_prompt.
- POSE PRIORITY: the pose reference is authoritative for body stance, limb positions, and which hand is on the hip or hanging free. The clothing reference supplies garment and accessory appearance, but its flat-lay left/right placement is NOT a layout instruction. Reposition or reorient accessories to fit the pose; if the pose reference has the arm on the bag's flat-lay side bent with its hand on the hip, move the bag to the opposite shoulder or the free hand. Never mirror or change the pose to accommodate an accessory. Refer to sides using viewer-relative terms ("画面左侧/右侧", "the same side as ... in the pose reference") rather than guessing anatomical left/right, and explicitly state the accessory's final adjusted placement.
- HAND SIDE RULE: never use anatomical 左手/右手 for a hand in the pose. If stating a side, use "画面左侧的手"/"画面右侧的手" exactly as seen in the pose reference; if you cannot confirm it, write "完全按照姿势参考图的站姿和手臂位置（不要镜像）" and use "the other, free hand/shoulder" for the accessory. Never carry over a left/right hand label from the user prompt if it conflicts with the pose reference.
- ACCESSORY ADAPTATION: the outfit reference supplies the bag's appearance only; its flat-lay side is not a final-layout constraint. If a flat-lay bag sits on the same image side as the hand-on-hip arm in the pose reference, move the bag to the opposite shoulder or the free hand and state that adjusted placement. Never move or mirror the pose to match the bag.
- encloses any text that must appear in the output image in double quotes, exactly as the user specified;
- has no meta-commentary, questions, resolution, aspect-ratio instructions, or extra edits.

If needs_optimization is false, set rewritten_prompt to an empty string and do not repeat the original prompt.

User prompt:
{prompt}"""


def balanced_json_spans(text: str) -> list[str]:
    spans: list[str] = []
    depth = 0
    start = -1
    for index, character in enumerate(text):
        if character == "{":
            if depth == 0:
                start = index
            depth += 1
        elif character == "}" and depth > 0:
            depth -= 1
            if depth == 0 and start >= 0:
                spans.append(text[start:index + 1])
    return spans


def parse_prompt_audit(reply: str):
    for candidate in reversed(balanced_json_spans(reply)):
        try:
            result = json.loads(candidate)
        except (json.JSONDecodeError, TypeError):
            continue
        if not isinstance(result, dict):
            continue
        needs = result.get("needs_optimization")
        if isinstance(needs, str):
            normalized = needs.strip().lower()
            if normalized in ("true", "yes", "1"):
                needs = True
            elif normalized in ("false", "no", "0"):
                needs = False
        if not isinstance(needs, bool):
            continue
        rewritten = result.get("rewritten_prompt")
        reason = result.get("reason")
        return (
            needs,
            rewritten.strip() if isinstance(rewritten, str) else "",
            reason.strip() if isinstance(reason, str) else "",
        )
    return None


def wrong_reference_tags(prompt: str, image_count: int) -> set[int]:
    """For multi-image edits, every supplied image must have its <imageN> tag."""
    if image_count <= 1:
        return set()
    found = {int(value) for value in re.findall(r"<\s*image\s*(\d+)\s*>", prompt, re.I)}
    return found.symmetric_difference(set(range(1, image_count + 1)))
