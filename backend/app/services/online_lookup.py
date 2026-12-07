"""Online origin lookup for components that are NOT in the DCOV catalogue.

When a marking (or a photograph of a component, module or PCB) does not
match any catalogue record, DCOV can ask Claude to research it on the open
web (web search + web fetch, run on Anthropic's servers) and report:

* what the item is (part number, manufacturer, brand / seller),
* where it is made and who actually makes it - tracing rebranded, OEM,
  white-label and distributor-resold products back to the real maker,
* whether China (PRC, incl. Hong Kong / Macau) is the origin, with sources.

The model's answer is collected through a strict "report" tool, so the
result is always schema-valid JSON. The verdict colour is then decided here,
in code, by :func:`classify` - not by the model - using the same rules the
offline app uses (``frontend_flutter/lib/services/online_lookup.dart``):

* any item with Chinese origin            -> RED   CHINESE ORIGIN COMPONENT FOUND
* every item documented non-Chinese       -> YELLOW (online result, never a GREEN
                                             clearance: it is not catalogue evidence)
* nothing identified / origin unknown     -> GREY / YELLOW, manual review

Online findings are screening evidence. They never edit the catalogue; the
database manager decides whether to add the part.
"""
from __future__ import annotations

import base64
import logging
import re
from dataclasses import dataclass, field
from typing import Any

from app.core.config import settings
from app.services.importer import UNKNOWN_COUNTRY_VALUES

log = logging.getLogger("dcov.online")

REPORT_TOOL_NAME = "report_origin_findings"
MAX_IMAGE_BYTES = 5 * 1024 * 1024     # Claude API per-image limit (base64 source)
MAX_PAUSE_RESUMES = 5
MAX_REPORT_NUDGES = 2

SYSTEM_PROMPT = """\
You are the online research step of DCOV, a drone component origin-verification \
tool used by inspectors. The item you are given was NOT found in the inspector's \
offline catalogue. Your job is to find out, from sources on the web, whether the \
item is of Chinese origin, and to report it with the report_origin_findings tool.

How to research:
- Identify the item first. For a marking, work out the exact manufacturer part \
number (markings often carry lot/date codes, package suffixes or top-mark codes \
that differ from the orderable part number; look up top-mark/marking-code tables \
when needed). For a photo, read every legible marking, logo and silkscreen and \
recognise the product (motor, ESC, flight controller, camera, gimbal, GNSS module, \
radio/VTX, battery, frame, PCB) before searching.
- Search manufacturer datasheets and product pages, authorised distributors \
(e.g. Mouser, Digi-Key, Arrow, Farnell, LCSC), and distributor or customs \
"country of origin" fields. Prefer primary sources over forums and marketplaces.
- Trace the real maker. A product sold under a non-Chinese brand, or by a seller \
or distributor outside China, can still be Chinese-origin: rebranded, OEM / ODM, \
white-label, private-label or relabelled goods, and chips made by a Chinese \
company or its subsidiary. Report the actual manufacturer and its country, and \
the brand/seller separately.

What counts as Chinese origin (is_chinese = "YES"):
- the item is manufactured or assembled in the People's Republic of China, \
including Hong Kong and Macau; or
- the manufacturer / design owner is a company headquartered in the PRC, Hong Kong \
or Macau (or a subsidiary of one), even if it is sold by someone else; or
- the item is a rebrand / OEM / white-label of a product made by such a company.
Taiwan (Republic of China) is NOT the PRC: a Taiwanese maker is not Chinese origin \
unless the item itself is made in the PRC.

Use "NO" only when sources document a non-Chinese maker AND nothing indicates \
manufacture in, or sourcing from, the PRC. Use "UNKNOWN" when you cannot tell. \
Never guess origin from the language on the packaging, the shape of the item or \
a barcode prefix. When a photo shows several components (for example a PCB), \
report each one you can identify, most important first, up to 12.

When you are done, call report_origin_findings exactly once. Keep `evidence` to \
one or two sentences and cite the pages you relied on in `sources`.\
"""

_STR = {"type": "string"}
REPORT_TOOL: dict[str, Any] = {
    "name": REPORT_TOOL_NAME,
    "description": (
        "Report the outcome of the online origin research. Call exactly once, "
        "at the end, with every item identified (or identified=false if nothing "
        "could be identified)."),
    "strict": True,
    "input_schema": {
        "type": "object",
        "additionalProperties": False,
        "required": ["identified", "summary", "components"],
        "properties": {
            "identified": {"type": "boolean",
                           "description": "True if at least one item was identified."},
            "summary": {"type": "string",
                        "description": "One or two sentences for the inspector."},
            "components": {
                "type": "array",
                "items": {
                    "type": "object",
                    "additionalProperties": False,
                    "required": ["name", "part_number", "manufacturer",
                                 "manufacturer_country", "country_of_origin",
                                 "brand_or_seller", "is_chinese", "chinese_link",
                                 "rebranded_or_resold", "confidence", "evidence",
                                 "sources"],
                    "properties": {
                        "name": {"type": "string",
                                 "description": "What the item is, e.g. '32-bit MCU' or 'FPV VTX'."},
                        "part_number": {"type": "string",
                                        "description": "Manufacturer part number / model, or ''."},
                        "manufacturer": {"type": "string",
                                         "description": "Company that actually makes it, or ''."},
                        "manufacturer_country": {"type": "string",
                                                 "description": "Headquarters country of the manufacturer, or ''."},
                        "country_of_origin": {"type": "string",
                                              "description": "Where the item is made/assembled, or ''."},
                        "brand_or_seller": {"type": "string",
                                            "description": "Brand or seller if different from the manufacturer, or ''."},
                        "is_chinese": {"type": "string", "enum": ["YES", "NO", "UNKNOWN"]},
                        "chinese_link": {"type": "string",
                                         "description": "How China is involved (e.g. 'made in Shenzhen, "
                                                        "sold under brand X'), or ''."},
                        "rebranded_or_resold": {"type": "boolean",
                                                "description": "True if sold under another brand/seller "
                                                               "than the real maker."},
                        "confidence": {"type": "integer",
                                       "description": "0-100: how sure you are of is_chinese."},
                        "evidence": {"type": "string"},
                        "sources": {
                            "type": "array",
                            "items": {"type": "object", "additionalProperties": False,
                                      "required": ["title", "url"],
                                      "properties": {"title": _STR, "url": _STR}},
                        },
                    },
                },
            },
        },
    },
}


class OnlineLookupUnavailable(RuntimeError):
    """Online lookup is switched off or has no API credential configured."""


class OnlineLookupFailed(RuntimeError):
    """The lookup ran but produced no usable report."""


# --------------------------------------------------------------------------- #
# Verdict - deterministic, shared rules with the Flutter app
# Whole words only: "CHN" must not match inside "TECHNOLOGY".
_CHINA_RE = re.compile(r"\b(CHINA|PRC|P\.R\.C\.?|HONG\s*KONG|MACAU|MACAO|SHENZHEN|CHN)\b")
_NOT_PRC_RE = re.compile(r"\bREPUBLIC OF CHINA\b|\bROC\b")


def _text_is_chinese(*values: str) -> bool:
    for v in values:
        u = (v or "").upper().strip()
        if not u or u in UNKNOWN_COUNTRY_VALUES:
            continue
        u = re.sub(r"PEOPLE'?S REPUBLIC OF CHINA", "PRC", u)
        u = _NOT_PRC_RE.sub(" ", u)          # Taiwan (ROC) is not the PRC
        if _CHINA_RE.search(u):
            return True
    return False


def effective_is_chinese(c: dict[str, Any]) -> str:
    """The model's YES/NO/UNKNOWN, tightened: if the countries it reported
    name China, the item is Chinese even when the flag said otherwise
    (false negatives are the expensive mistake here)."""
    flag = str(c.get("is_chinese", "UNKNOWN")).upper()
    if flag == "YES":
        return "YES"
    if _text_is_chinese(c.get("country_of_origin", ""), c.get("manufacturer_country", "")):
        return "YES"
    return flag if flag in ("NO", "UNKNOWN") else "UNKNOWN"


def classify(report: dict[str, Any]) -> dict[str, Any]:
    comps = list(report.get("components") or [])
    for c in comps:
        c["is_chinese"] = effective_is_chinese(c)
    chinese = [c for c in comps if c["is_chinese"] == "YES"]
    if chinese:
        sure = max(int(c.get("confidence") or 0) for c in chinese)
        names = ", ".join(filter(None, (c.get("part_number") or c.get("name") for c in chinese)))
        return {
            "result": "chinese", "banner": "RED", "flash": True,
            "headline": ("CHINESE ORIGIN COMPONENT FOUND" if sure >= 60
                         else "POSSIBLE CHINESE ORIGIN COMPONENT - CONFIRM"),
            "detail": (f"Online sources link {names or 'this item'} to China. "
                       "Do not fit. Record the finding and refer it to the database manager."),
            "review_required": True,
        }
    if comps and all(c["is_chinese"] == "NO" for c in comps):
        return {
            "result": "non_chinese_online", "banner": "YELLOW", "flash": False,
            "headline": "NO CHINESE ORIGIN FOUND ONLINE - NOT A CLEARANCE",
            "detail": ("Online sources point to a non-Chinese maker. This is not catalogue "
                       "evidence: confirm and add the part to the catalogue before relying on it."),
            "review_required": True,
        }
    if comps:
        return {
            "result": "unknown_origin", "banner": "YELLOW", "flash": False,
            "headline": "ORIGIN NOT FOUND ONLINE - REQUIRES MANUAL REVIEW",
            "detail": "The item was identified online but its origin could not be established.",
            "review_required": True,
        }
    return {
        "result": "not_found", "banner": "GREY", "flash": False,
        "headline": "NOT IDENTIFIED ONLINE - REQUIRES MANUAL REVIEW",
        "detail": "No online source identified this item. Photograph it and refer it for review.",
        "review_required": True,
    }


# --------------------------------------------------------------------------- #
@dataclass
class LookupOutcome:
    report: dict[str, Any]
    consulted: list[dict[str, str]] = field(default_factory=list)
    model: str = ""

    def to_api(self, query: str, kind: str) -> dict[str, Any]:
        return {"query": query, "kind": kind, "model": self.model,
                "identified": bool(self.report.get("identified")),
                "summary": self.report.get("summary", ""),
                "components": self.report.get("components", []),
                "consulted_sources": self.consulted[:20],
                "verdict": classify(self.report),
                "disclaimer": ("Online research result - screening evidence only, not a "
                               "catalogue record. Chinese-origin findings must be acted on; "
                               "non-Chinese findings are not a clearance.")}


def sniff_image_type(data: bytes) -> str | None:
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "image/gif"
    return None


def _block_dict(block: Any) -> dict[str, Any]:
    return block.model_dump(exclude_none=True) if hasattr(block, "model_dump") else dict(block)


def _collect_sources(content: list[Any], into: list[dict[str, str]]) -> None:
    """URLs the web search actually returned - real pages, independent of
    what the model chose to cite."""
    seen = {s["url"] for s in into}
    for b in content:
        d = _block_dict(b)
        if d.get("type") != "web_search_tool_result":
            continue
        results = d.get("content")
        if not isinstance(results, list):       # error object, e.g. max_uses_exceeded
            continue
        for r in results:
            url = r.get("url", "")
            if url and url not in seen:
                seen.add(url)
                into.append({"title": r.get("title", ""), "url": url})


class OnlineLookup:
    """Thin wrapper over the Claude Messages API with server-side web tools."""

    def __init__(self, client: Any = None):
        self._client = client

    @property
    def enabled(self) -> bool:
        return settings.online_lookup_enabled and bool(self._client or settings.anthropic_api_key)

    def _get_client(self) -> Any:
        if self._client is None:
            if not self.enabled:
                raise OnlineLookupUnavailable(
                    "Online lookup is not configured on this server. Set "
                    "DCOV_ANTHROPIC_API_KEY (and DCOV_ONLINE_LOOKUP_ENABLED=true).")
            import anthropic
            self._client = anthropic.AsyncAnthropic(
                api_key=settings.anthropic_api_key,
                timeout=settings.online_lookup_timeout_seconds, max_retries=2)
        return self._client

    async def lookup_marking(self, marking: str, other_lines: str = "",
                             context: str = "") -> LookupOutcome:
        text = (f"Component marking / part number as read by the inspector: {marking.strip()}\n")
        if other_lines.strip():
            text += f"Other lines printed on the package:\n{other_lines.strip()}\n"
        if context.strip():
            text += f"Context from the inspector: {context.strip()}\n"
        text += ("Find out what this component is, who actually makes it, where it is "
                 "made, and whether it is of Chinese origin.")
        return await self._run([{"type": "text", "text": text}])

    async def lookup_image(self, data: bytes, hint: str = "") -> LookupOutcome:
        media_type = sniff_image_type(data)
        if media_type is None:
            raise ValueError("Unsupported image format - send JPEG, PNG, WebP or GIF.")
        if len(data) > MAX_IMAGE_BYTES:
            raise ValueError("Image is larger than 5 MB - retake it at a lower resolution.")
        text = ("This photo was taken by an inspector of a drone component, module or "
                "PCB that is not in the offline catalogue. Identify what it shows (read "
                "every marking, logo and silkscreen), research it online, and determine "
                "whether it - or any component on it - is of Chinese origin.")
        if hint.strip():
            text += f"\nMarkings / notes from the inspector: {hint.strip()}"
        return await self._run([
            {"type": "image", "source": {"type": "base64", "media_type": media_type,
                                         "data": base64.standard_b64encode(data).decode()}},
            {"type": "text", "text": text},
        ])

    async def _run(self, user_content: list[dict[str, Any]]) -> LookupOutcome:
        client = self._get_client()
        tools = [
            {"type": "web_search_20260318", "name": "web_search",
             "max_uses": settings.online_lookup_max_searches},
            {"type": "web_fetch_20260318", "name": "web_fetch",
             "max_uses": settings.online_lookup_max_fetches},
            REPORT_TOOL,
        ]
        messages: list[dict[str, Any]] = [{"role": "user", "content": user_content}]
        consulted: list[dict[str, str]] = []
        container_id: str | None = None
        resumes = nudges = 0
        model = settings.online_lookup_model

        while True:
            extra: dict[str, Any] = {"container": container_id} if container_id else {}
            response = await client.beta.messages.create(
                model=settings.online_lookup_model,
                max_tokens=16000,
                system=[{"type": "text", "text": SYSTEM_PROMPT,
                         "cache_control": {"type": "ephemeral"}}],
                tools=tools,
                tool_choice={"type": "auto"},
                thinking={"type": "adaptive"},
                output_config={"effort": settings.online_lookup_effort},
                messages=messages,
                betas=["server-side-fallback-2026-07-01"],
                fallbacks="default",
                **extra,
            )
            model = getattr(response, "model", model) or model
            container = getattr(response, "container", None)
            if container is not None and getattr(container, "id", None):
                container_id = container.id
            _collect_sources(response.content, consulted)

            for block in response.content:
                d = _block_dict(block)
                if d.get("type") == "tool_use" and d.get("name") == REPORT_TOOL_NAME:
                    report = dict(d.get("input") or {})
                    report.setdefault("components", [])
                    report.setdefault("summary", "")
                    report.setdefault("identified", bool(report["components"]))
                    return LookupOutcome(report, consulted, model)

            if response.stop_reason == "refusal":
                raise OnlineLookupFailed("The online research request was declined.")
            if response.stop_reason == "max_tokens":
                raise OnlineLookupFailed("The online research ran out of output budget.")
            messages.append({"role": "assistant", "content": response.content})
            if response.stop_reason == "pause_turn":
                resumes += 1
                if resumes > MAX_PAUSE_RESUMES:
                    raise OnlineLookupFailed("Online research did not finish in time.")
                continue
            # end_turn without the report (tool_choice "auto" does not force it).
            nudges += 1
            if nudges > MAX_REPORT_NUDGES:
                raise OnlineLookupFailed("Online research returned no structured report.")
            pending_tool_ids = [
                _block_dict(b).get("id") for b in response.content
                if _block_dict(b).get("type") == "tool_use"]
            nudge: list[dict[str, Any]] = [
                {"type": "tool_result", "tool_use_id": tid, "is_error": True,
                 "content": "Unknown tool."} for tid in pending_tool_ids if tid]
            nudge.append({"type": "text", "text":
                          f"Now call {REPORT_TOOL_NAME} with your findings."})
            messages.append({"role": "user", "content": nudge})


service = OnlineLookup()
