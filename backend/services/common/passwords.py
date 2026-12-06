from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError

ARGON2ID_PREFIX = "$argon2id$"

_password_hasher = PasswordHasher()


def hash_password(password: str) -> str:
    return _password_hasher.hash(password)


def verify_password(stored_hash: str, password: str) -> bool:
    if not isinstance(stored_hash, str) or not stored_hash.startswith(ARGON2ID_PREFIX):
        return False
    try:
        return _password_hasher.verify(stored_hash, password)
    except (VerificationError, InvalidHashError):
        return False


def is_argon2id_hash(value: str) -> bool:
    if not isinstance(value, str) or not value.startswith(ARGON2ID_PREFIX):
        return False
    try:
        _password_hasher.check_needs_rehash(value)
        return True
    except (VerificationError, InvalidHashError):
        return False
