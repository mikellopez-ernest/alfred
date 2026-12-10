"""Authenticated liveness response; the shared guard validates the stored session."""

from typing import Literal

from fastapi import APIRouter
from pydantic import BaseModel

router = APIRouter(tags=["Health"])


class HealthResponse(BaseModel):
    status: Literal["ok"] = "ok"


@router.get("/health", response_model=HealthResponse, summary="Check API liveness")
async def health() -> HealthResponse:
    return HealthResponse()
