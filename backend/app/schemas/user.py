"""Pydantic schemas for User and UserPreference."""

import re
import uuid
from datetime import datetime
from decimal import Decimal
from typing import Literal, Optional

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator

OperatingModeType = Literal["blind_accessibility", "regular_shopping"]
ThemeModeType = Literal["system", "light", "dark"]


class UserPreferenceBase(BaseModel):
    operating_mode: OperatingModeType = "blind_accessibility"
    preferred_language: str = Field(default="en-IN", min_length=2, max_length=16)
    speech_rate: float = Field(default=0.5, ge=0.25, le=2.0)
    voice_feedback_enabled: bool = True
    auto_speak_screens: bool = True
    high_contrast_enabled: bool = True
    theme_mode: ThemeModeType = "system"
    default_budget: Optional[Decimal] = Field(default=None, ge=0)


class UserPreferenceUpdate(BaseModel):
    operating_mode: Optional[OperatingModeType] = None
    preferred_language: Optional[str] = Field(default=None, min_length=2, max_length=16)
    speech_rate: Optional[float] = Field(default=None, ge=0.25, le=2.0)
    voice_feedback_enabled: Optional[bool] = None
    auto_speak_screens: Optional[bool] = None
    high_contrast_enabled: Optional[bool] = None
    theme_mode: Optional[ThemeModeType] = None
    default_budget: Optional[Decimal] = Field(default=None, ge=0)

    @field_validator("preferred_language")
    @classmethod
    def validate_language(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        cleaned = value.strip()
        if not re.fullmatch(r"[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})?", cleaned):
            raise ValueError("Invalid BCP-47 language tag.")
        return cleaned


class UserPreferenceRead(UserPreferenceBase):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    user_id: uuid.UUID
    created_at: datetime
    updated_at: datetime


class UserBase(BaseModel):
    email: EmailStr
    full_name: str = Field(min_length=2, max_length=120)
    phone_number: Optional[str] = Field(default=None, max_length=32)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()

    @field_validator("full_name")
    @classmethod
    def normalize_name(cls, value: str) -> str:
        cleaned = " ".join(value.strip().split())
        if len(cleaned) < 2:
            raise ValueError("Full name must contain at least 2 characters.")
        return cleaned

    @field_validator("phone_number")
    @classmethod
    def validate_phone(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        cleaned = value.strip()
        if not cleaned:
            return None
        digits = re.sub(r"\D", "", cleaned)
        if len(digits) < 7 or len(digits) > 15:
            raise ValueError("Phone number must contain between 7 and 15 digits.")
        return cleaned


class UserCreate(UserBase):
    password: str = Field(min_length=8, max_length=128)
    operating_mode: OperatingModeType = "blind_accessibility"

    @field_validator("password")
    @classmethod
    def validate_password_strength(cls, value: str) -> str:
        if len(value) < 8:
            raise ValueError("Password must be at least 8 characters long.")
        if not re.search(r"[A-Za-z]", value) or not re.search(r"\d", value):
            raise ValueError(
                "Password must contain at least one letter and one number."
            )
        return value


class UserRead(UserBase):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    role: Literal["customer", "admin"] = "customer"
    is_active: bool
    is_verified: bool
    created_at: datetime
    updated_at: datetime
    preference: Optional[UserPreferenceRead] = None


class AccountDeleteRequest(BaseModel):
    password: str = Field(min_length=1, max_length=128)
    confirm_deletion: bool = False


class AccountDeletionResponse(BaseModel):
    status: str
    deleted_user_id: uuid.UUID
    deleted_sessions: int
    deleted_carts: int
    deleted_orders: int


class UserDataSummaryResponse(BaseModel):
    user_id: uuid.UUID
    role: str
    retention_policy_days: int
    shopping_sessions_count: int
    conversation_messages_count: int
    orders_count: int
    has_active_cart: bool
    personalization_enabled: bool

