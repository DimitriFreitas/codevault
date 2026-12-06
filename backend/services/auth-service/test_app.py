import os
import sys
import unittest
from unittest.mock import patch

SERVICE_DIR = os.path.dirname(os.path.abspath(__file__))
SERVICES_DIR = os.path.dirname(SERVICE_DIR)
if SERVICES_DIR not in sys.path:
    sys.path.insert(0, SERVICES_DIR)
if SERVICE_DIR not in sys.path:
    sys.path.insert(0, SERVICE_DIR)

os.environ.setdefault("DB_HOST", "127.0.0.1")
os.environ.setdefault("DB_USER", "test")
os.environ.setdefault("DB_PASSWORD", "test")
os.environ.setdefault("DB_NAME", "test")
os.environ.setdefault("JWT_SECRET_KEY", "test-secret-with-enough-entropy")

import app as auth_app
from common.auth import decode_token
from common.passwords import hash_password


USER_ID = "test-user-id"
USERNAME = "test.user"
PASSWORD = "correct horse battery staple"


class FakeCursor:
    def __init__(self, database):
        self.database = database
        self.row = None

    def execute(self, sql, params=()):
        if "FROM users" not in sql:
            raise AssertionError(f"unexpected query: {sql}")
        username = params[0]
        self.row = self.database.get(username)

    def fetchone(self):
        return self.row

    def close(self):
        return None


class FakeConnection:
    def __init__(self, database):
        self.database = database

    def cursor(self, dictionary=False):
        return FakeCursor(self.database)

    def close(self):
        return None


def connect_to(database):
    def connect(**kwargs):
        return FakeConnection(database)

    return connect


class AuthAppTest(unittest.TestCase):
    def setUp(self):
        self.client = auth_app.create_app().test_client()
        self.user = {
            "id": USER_ID,
            "name": "Test User",
            "username": USERNAME,
            "password": hash_password(PASSWORD),
        }

    def login(self, database, username=USERNAME, password=PASSWORD):
        with patch.object(
            auth_app.mysql.connector, "connect", side_effect=connect_to(database)
        ):
            return self.client.post(
                "/auth/login",
                json={"username": username, "password": password},
            )

    def test_login_returns_expected_contract_without_password(self):
        response = self.login({USERNAME: self.user}, username=" TEST.USER ")

        self.assertEqual(response.status_code, 200)
        body = response.get_json()
        self.assertEqual(set(body), {"token", "user"})
        self.assertEqual(
            body["user"],
            {"id": USER_ID, "name": "Test User", "username": USERNAME},
        )
        self.assertNotIn("password", response.get_data(as_text=True))

        payload = decode_token(body["token"])
        self.assertEqual(payload["sub"], USER_ID)
        self.assertGreater(payload["exp"], payload["iat"])

    def test_invalid_password_is_rejected(self):
        response = self.login({USERNAME: self.user}, password="wrong-password")

        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.get_json(), {"error": "Usuário ou senha inválidos."})
        self.assertNotIn(PASSWORD, response.get_data(as_text=True))
        self.assertNotIn(self.user["password"], response.get_data(as_text=True))

    def test_unknown_user_uses_the_same_generic_error(self):
        response = self.login({}, username="missing.user")

        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.get_json(), {"error": "Usuário ou senha inválidos."})

    def test_plaintext_stored_password_is_rejected(self):
        legacy_user = dict(self.user, password=PASSWORD)
        response = self.login({USERNAME: legacy_user})

        self.assertEqual(response.status_code, 401)
        self.assertNotIn(PASSWORD, response.get_data(as_text=True))

    def test_malformed_argon2id_hash_is_rejected_without_server_error(self):
        malformed_user = dict(self.user, password="$argon2id$malformed")
        response = self.login({USERNAME: malformed_user})

        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.get_json(), {"error": "Usuário ou senha inválidos."})


if __name__ == "__main__":
    unittest.main()
