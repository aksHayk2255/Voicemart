"""Authenticated Gemini NLU shopping assistant API endpoints."""

import uuid
from typing import List

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, get_gemini_service
from app.core.config import Settings, get_settings
from app.database.session import get_db
from app.models.user import User
from app.schemas.assistant import (
    AssistantChatRequest,
    AssistantChatResponse,
    AssistantSessionRead,
)
from app.services import assistant_service
from app.services.gemini_service import GeminiService

router = APIRouter(prefix="/assistant", tags=["assistant"])


@router.post("/chat", response_model=AssistantChatResponse)
def assistant_chat(
    payload: AssistantChatRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    gemini_service: GeminiService = Depends(get_gemini_service),
    settings: Settings = Depends(get_settings),
) -> AssistantChatResponse:
    """Process a natural language shopping message using Gemini and PostgreSQL catalog grounding."""
    return assistant_service.process_chat_turn(
        db,
        user=current_user,
        request=payload,
        gemini_service=gemini_service,
        settings=settings,
    )


@router.get("/sessions", response_model=List[AssistantSessionRead])
def list_assistant_sessions(
    limit: int = Query(default=10, ge=1, le=50),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[AssistantSessionRead]:
    """List persisted shopping assistant sessions for the authenticated user."""
    return assistant_service.list_user_sessions(
        db,
        user_id=current_user.id,
        limit=limit,
    )


@router.get("/sessions/{session_id}", response_model=AssistantSessionRead)
def get_assistant_session(
    session_id: uuid.UUID,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> AssistantSessionRead:
    """Fetch one persisted conversation session scoped to the authenticated user."""
    return assistant_service.get_user_session_detail(
        db,
        user_id=current_user.id,
        session_id=session_id,
    )
