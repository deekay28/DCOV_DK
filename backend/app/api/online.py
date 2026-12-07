"""Online origin lookup - for markings and photos that are not in the catalogue.

See app/services/online_lookup.py. Every lookup is written to the audit log
(query, verdict, components found) so an online finding is traceable, but it
never changes the catalogue.
"""
from __future__ import annotations

import logging
from typing import Annotated

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile, status
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.database import get_session
from app.core.security import Principal, current_user, requires
from app.services import audit
from app.services import online_lookup as ol

router = APIRouter(prefix="/online", tags=["online lookup"])
log = logging.getLogger("dcov.online")


class MarkingLookup(BaseModel):
    marking: str = Field(min_length=1, max_length=200)
    other_lines: str = Field(default="", max_length=2000)
    context: str = Field(default="", max_length=500)


@router.get("/status")
async def online_status(user: Annotated[Principal, Depends(current_user)]) -> dict:
    return {"enabled": ol.service.enabled, "model": settings.online_lookup_model}


async def _audit(session: AsyncSession, request: Request, user: Principal, kind: str,
                 query: str, body: dict) -> None:
    await audit.record(
        session, action="online_lookup", actor_id=user.id, entity_type="online_lookup",
        entity_id=query[:64],
        detail={"kind": kind, "query": query[:200], "banner": body["verdict"]["banner"],
                "headline": body["verdict"]["headline"],
                "components": [{k: c.get(k, "") for k in
                                ("part_number", "manufacturer", "country_of_origin", "is_chinese")}
                               for c in body["components"]][:12]},
        ip=request.client.host if request.client else "",
        user_agent=request.headers.get("user-agent", ""))


async def _run(coro):
    try:
        return await coro
    except ol.OnlineLookupUnavailable as e:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(e)) from e
    except ValueError as e:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, str(e)) from e
    except ol.OnlineLookupFailed as e:
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, str(e)) from e
    except Exception as e:  # network / API errors from the provider
        log.exception("online lookup failed")
        raise HTTPException(status.HTTP_502_BAD_GATEWAY,
                            f"Online lookup failed: {type(e).__name__}") from e


@router.post("/lookup")
async def lookup_marking(body: MarkingLookup, request: Request,
                         session: Annotated[AsyncSession, Depends(get_session)],
                         user: Annotated[Principal, Depends(requires("scan:execute"))]) -> dict:
    outcome = await _run(ol.service.lookup_marking(body.marking, body.other_lines, body.context))
    out = outcome.to_api(body.marking, "marking")
    await _audit(session, request, user, "marking", body.marking, out)
    return out


@router.post("/lookup-image")
async def lookup_image(request: Request,
                       session: Annotated[AsyncSession, Depends(get_session)],
                       user: Annotated[Principal, Depends(requires("scan:execute"))],
                       image: Annotated[UploadFile, File()],
                       hint: Annotated[str, Form(max_length=2000)] = "") -> dict:
    data = await image.read()
    outcome = await _run(ol.service.lookup_image(data, hint))
    out = outcome.to_api(hint or (image.filename or "photo"), "image")
    await _audit(session, request, user, "image", hint or "photo", out)
    return out
