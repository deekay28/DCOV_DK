"""Online lookup: verdict rules, the API loop (with a fake Claude client - no
network, no key), and the HTTP endpoints."""
from __future__ import annotations

import asyncio
from types import SimpleNamespace

import pytest

from app.services import online_lookup as ol


def comp(**kw):
    base = {"name": "MCU", "part_number": "X1", "manufacturer": "", "manufacturer_country": "",
            "country_of_origin": "", "brand_or_seller": "", "is_chinese": "UNKNOWN",
            "chinese_link": "", "rebranded_or_resold": False, "confidence": 80,
            "evidence": "", "sources": []}
    base.update(kw)
    return base


# ---------------------------------------------------------------- verdict -- #
def test_chinese_component_flashes_red():
    v = ol.classify({"components": [comp(is_chinese="YES", confidence=90)]})
    assert v["banner"] == "RED" and v["flash"] is True
    assert v["headline"] == "CHINESE ORIGIN COMPONENT FOUND"


def test_low_confidence_chinese_is_still_red_but_asks_to_confirm():
    v = ol.classify({"components": [comp(is_chinese="YES", confidence=40)]})
    assert v["banner"] == "RED"
    assert "CONFIRM" in v["headline"]


def test_rebranded_part_with_chinese_country_is_red_even_if_flag_says_no():
    c = comp(is_chinese="NO", brand_or_seller="US Drone Parts LLC",
             country_of_origin="Made in Shenzhen, China", rebranded_or_resold=True)
    v = ol.classify({"components": [c]})
    assert v["banner"] == "RED"
    assert c["is_chinese"] == "YES"


@pytest.mark.parametrize("country", ["Hong Kong", "PRC", "People's Republic of China", "CHN"])
def test_china_spellings(country):
    assert ol.classify({"components": [comp(country_of_origin=country)]})["banner"] == "RED"


@pytest.mark.parametrize("country", ["Taiwan", "Taiwan (Republic of China)", "ROC",
                                     "Technology park, USA"])
def test_not_china(country):
    c = comp(is_chinese="NO", country_of_origin=country)
    assert ol.classify({"components": [c]})["banner"] == "YELLOW"


def test_one_chinese_part_on_a_pcb_makes_the_whole_result_red():
    v = ol.classify({"components": [comp(is_chinese="NO", country_of_origin="Japan"),
                                    comp(is_chinese="YES", part_number="GD32F103")]})
    assert v["banner"] == "RED" and "GD32F103" in v["detail"]


def test_non_chinese_online_is_never_green():
    v = ol.classify({"components": [comp(is_chinese="NO", country_of_origin="Germany")]})
    assert v["banner"] == "YELLOW" and v["result"] == "non_chinese_online"


def test_nothing_identified_is_grey():
    assert ol.classify({"identified": False, "components": []})["banner"] == "GREY"


# ------------------------------------------------------------ API loop ---- #
class FakeMessages:
    def __init__(self, responses):
        self.responses = list(responses)
        self.calls = []

    async def create(self, **kw):
        self.calls.append(kw)
        return self.responses.pop(0)


def fake_client(*responses):
    msgs = FakeMessages(responses)
    return SimpleNamespace(beta=SimpleNamespace(messages=msgs)), msgs


def resp(content, stop="end_turn"):
    return SimpleNamespace(content=content, stop_reason=stop, model="claude-opus-5-5",
                           container=None)


SEARCH = {"type": "web_search_tool_result", "tool_use_id": "s1",
          "content": [{"type": "web_search_result", "url": "https://lcsc.com/x",
                       "title": "LCSC GD32F103"}]}
REPORT = {"type": "tool_use", "id": "t1", "name": ol.REPORT_TOOL_NAME,
          "input": {"identified": True, "summary": "GigaDevice MCU",
                    "components": [comp(part_number="GD32F103C8T6", manufacturer="GigaDevice",
                                        manufacturer_country="China", is_chinese="YES")]}}


def test_loop_resumes_pause_turn_and_returns_report():
    client, msgs = fake_client(resp([SEARCH], "pause_turn"), resp([REPORT], "tool_use"))
    out = asyncio.run(ol.OnlineLookup(client).lookup_marking("GD32F103C8T6"))
    assert len(msgs.calls) == 2
    # pause_turn: the paused assistant turn is sent back unchanged, no "continue" text
    assert msgs.calls[1]["messages"][-1]["role"] == "assistant"
    assert out.consulted == [{"title": "LCSC GD32F103", "url": "https://lcsc.com/x"}]
    api = out.to_api("GD32F103C8T6", "marking")
    assert api["verdict"]["banner"] == "RED"
    tools = {t.get("name") for t in msgs.calls[0]["tools"]}
    assert {"web_search", "web_fetch", ol.REPORT_TOOL_NAME} <= tools


def test_loop_nudges_once_when_model_forgets_the_report():
    client, msgs = fake_client(resp([{"type": "text", "text": "It is Chinese."}]),
                               resp([REPORT], "tool_use"))
    out = asyncio.run(ol.OnlineLookup(client).lookup_marking("GD32"))
    assert out.report["identified"] is True
    assert msgs.calls[1]["messages"][-1]["role"] == "user"


def test_loop_gives_up_on_refusal():
    client, _ = fake_client(resp([], "refusal"))
    with pytest.raises(ol.OnlineLookupFailed):
        asyncio.run(ol.OnlineLookup(client).lookup_marking("X"))


def test_image_lookup_sends_image_block():
    client, msgs = fake_client(resp([REPORT], "tool_use"))
    png = b"\x89PNG\r\n\x1a\n" + b"0" * 100
    asyncio.run(ol.OnlineLookup(client).lookup_image(png, "PCB from FC"))
    block = msgs.calls[0]["messages"][0]["content"][0]
    assert block["type"] == "image" and block["source"]["media_type"] == "image/png"


def test_image_lookup_rejects_non_images():
    client, _ = fake_client()
    with pytest.raises(ValueError):
        asyncio.run(ol.OnlineLookup(client).lookup_image(b"not an image"))


# ------------------------------------------------------------ endpoints -- #
def test_lookup_endpoint(client, inspector_headers, monkeypatch):
    fake, _ = fake_client(resp([REPORT], "tool_use"))
    monkeypatch.setattr(ol, "service", ol.OnlineLookup(fake))
    r = client.post("/api/v1/online/lookup", headers=inspector_headers,
                    json={"marking": "GD32F103C8T6"})
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["verdict"]["headline"] == "CHINESE ORIGIN COMPONENT FOUND"
    assert body["components"][0]["manufacturer"] == "GigaDevice"


def test_lookup_image_endpoint(client, inspector_headers, monkeypatch):
    fake, _ = fake_client(resp([REPORT], "tool_use"))
    monkeypatch.setattr(ol, "service", ol.OnlineLookup(fake))
    r = client.post("/api/v1/online/lookup-image", headers=inspector_headers,
                    files={"image": ("pcb.jpg", b"\xff\xd8\xff" + b"0" * 50, "image/jpeg")})
    assert r.status_code == 200, r.text
    assert r.json()["verdict"]["banner"] == "RED"


def test_lookup_unconfigured_returns_503(client, inspector_headers, monkeypatch):
    monkeypatch.setattr(ol, "service", ol.OnlineLookup())
    monkeypatch.setattr(ol.settings, "anthropic_api_key", "")
    r = client.post("/api/v1/online/lookup", headers=inspector_headers,
                    json={"marking": "ABC"})
    assert r.status_code == 503


def test_viewer_cannot_run_lookups(client, viewer_headers):
    r = client.post("/api/v1/online/lookup", headers=viewer_headers, json={"marking": "ABC"})
    assert r.status_code == 403
