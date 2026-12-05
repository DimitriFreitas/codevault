import os
from datetime import datetime, timedelta, timezone

import jwt


class AuthTokenError(Exception):
    """Raised when a token is missing, invalid, or expired."""


def _secret_key() -> str:
    secret = os.environ.get("JWT_SECRET_KEY")
    if not secret:
        raise RuntimeError("JWT_SECRET_KEY is not configured.")
    return secret


def _expiration_minutes() -> int:
    raw = os.environ.get("JWT_EXPIRATION_MINUTES", "60")
    try:
        value = int(raw)
    except ValueError as exc:
        raise RuntimeError("JWT_EXPIRATION_MINUTES must be an integer.") from exc
    if value <= 0:
        raise RuntimeError("JWT_EXPIRATION_MINUTES must be positive.")
    return value


def generate_token(user_id: str) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": user_id,
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(minutes=_expiration_minutes())).timestamp()),
    }
    return jwt.encode(payload, _secret_key(), algorithm="HS256")


def decode_token(token: str) -> dict:
    try:
        payload = jwt.decode(token, _secret_key(), algorithms=["HS256"])
    except jwt.ExpiredSignatureError as exc:
        raise AuthTokenError("Token expirado.") from exc
    except jwt.InvalidTokenError as exc:
        raise AuthTokenError("Token inválido.") from exc

    subject = payload.get("sub")
    if not isinstance(subject, str) or not subject:
        raise AuthTokenError("Token inválido.")
    return payload


def get_bearer_token(authorization_header: str | None) -> str:
    if not authorization_header:
        raise AuthTokenError("Token de autenticação ausente.")
    scheme, _, token = authorization_header.partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        raise AuthTokenError("Token de autenticação ausente.")
    return token.strip()
