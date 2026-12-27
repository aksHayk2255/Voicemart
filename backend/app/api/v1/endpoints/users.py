"""Authenticated user preference endpoints."""

from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.database.session import get_db
from app.models.user import User
from app.schemas.recommendation import (
    RecommendationPreferencesRead,
    RecommendationPreferencesUpdate,
)
from app.schemas.user import (
    AccountDeleteRequest,
    AccountDeletionResponse,
    UserDataSummaryResponse,
    UserPreferenceRead,
    UserPreferenceUpdate,
)
from app.services import personalization_service
from app.services.user_service import (
    delete_user_account,
    get_or_create_user_preferences,
    get_user_data_summary,
    update_user_preferences,
)

router = APIRouter(prefix="/users", tags=["Users"])


@router.get(
    "/me/preferences",
    response_model=UserPreferenceRead,
    status_code=status.HTTP_200_OK,
    summary="Get current user's accessibility and app preferences",
)
def read_my_preferences(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> UserPreferenceRead:
    """Retrieve persisted accessibility, voice, and theme preferences."""
    return get_or_create_user_preferences(db=db, user=current_user)


@router.put(
    "/me/preferences",
    response_model=UserPreferenceRead,
    status_code=status.HTTP_200_OK,
    summary="Update current user's accessibility and app preferences",
)
def update_my_preferences(
    payload: UserPreferenceUpdate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> UserPreferenceRead:
    """Persist validated accessibility, voice, and theme preferences in PostgreSQL."""
    return update_user_preferences(db=db, user=current_user, payload=payload)


@router.get(
    "/me/preferences/recommendations",
    response_model=RecommendationPreferencesRead,
    status_code=status.HTTP_200_OK,
    summary="Get personalized recommendation preferences and order context",
)
def read_recommendation_preferences(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> RecommendationPreferencesRead:
    """Return user-isolated non-sensitive personalization preferences and context signals."""
    return personalization_service.get_recommendation_preferences(
        db, user_id=current_user.id
    )


@router.put(
    "/me/preferences/recommendations",
    response_model=RecommendationPreferencesRead,
    status_code=status.HTTP_200_OK,
    summary="Update personalized recommendation preferences",
)
def update_recommendation_preferences(
    payload: RecommendationPreferencesUpdate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> RecommendationPreferencesRead:
    """Save explicit preferred categories, brands, and budget targets."""
    return personalization_service.update_recommendation_preferences(
        db, user_id=current_user.id, payload=payload
    )


@router.delete(
    "/me/preferences/recommendations",
    response_model=RecommendationPreferencesRead,
    status_code=status.HTTP_200_OK,
    summary="Reset personalized recommendation history and saved preferences",
)
def reset_recommendation_preferences(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> RecommendationPreferencesRead:
    """Clear stored recommendation preferences and viewed-category history for the user."""
    return personalization_service.reset_recommendation_preferences(
        db, user_id=current_user.id
    )


@router.get(
    "/me/data-summary",
    response_model=UserDataSummaryResponse,
    status_code=status.HTTP_200_OK,
    summary="View stored privacy and data-retention summary for current user",
)
def read_my_data_summary(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> UserDataSummaryResponse:
    """Return counts of persisted user records without exposing internal identifiers of other users."""
    return get_user_data_summary(db=db, user=current_user)


@router.delete(
    "/me",
    response_model=AccountDeletionResponse,
    status_code=status.HTTP_200_OK,
    summary="Permanently delete authenticated user account and associated data",
)
def delete_my_account(
    payload: AccountDeleteRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> AccountDeletionResponse:
    """Verify user password + confirmation and purge user profile, preferences, sessions, carts, and orders."""
    return delete_user_account(
        db=db,
        user=current_user,
        password=payload.password,
        confirm_deletion=payload.confirm_deletion,
    )
