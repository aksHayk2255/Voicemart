"""Pydantic schemas for authentication requests and JWT token responses."""

from pydantic import BaseModel, EmailStr, Field, field_validator

from app.schemas.user import UserRead


class LoginRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()


class AuthResponse(BaseModel):
    """Authentication response carrying a signed JWT and safe user profile."""

    access_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserRead
