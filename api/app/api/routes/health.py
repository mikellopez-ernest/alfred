"""Process liveness; does not query databases or external providers."""

from typing import Literal

from fastapi import APIRouter
from pydantic import BaseModel

router = APIRouter(tags=["Health"])


class HealthResponse(BaseModel):
    status: Literal["ok"] = "ok"


@router.get("/health", response_model=HealthResponse, summary="Check API liveness")
async def health() -> HealthResponse:
    return HealthResponse()
