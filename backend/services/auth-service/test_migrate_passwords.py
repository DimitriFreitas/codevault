import copy
import io
import os
import sys
import unittest
from contextlib import redirect_stderr, redirect_stdout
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

import migrate_passwords
from common.passwords import ARGON2ID_PREFIX, hash_password, verify_password


SEED_USERS = [
    {
        "id": "u1",
        "name": "User One",
        "username": "user.one",
        "password": "plain-one",
    },
    {
        "id": "u2",
        "name": "User Two",
        "username": "user.two",
        "password": "plain-two",
    },
    {
        "id": "u3",
        "name": "User Three",
        "username": "user.three",
        "password": "plain-three",
    },
]


class FakeCursor:
    def __init__(self, connection, dictionary=False):
        self.connection = connection
        self.rows = []
        self.rowcount = 0

    def execute(self, sql, params=()):
        normalized = " ".join(sql.split()).upper()
        self.rowcount = 0

        if normalized.startswith("SELECT ID, PASSWORD FROM USERS"):
            self.rows = [dict(user) for user in self.connection.users]
            return

        if normalized.startswith("UPDATE USERS SET PASSWORD"):
            new_hash, user_id, old_password = params
            if user_id == self.connection.fail_update_for_id:
                return
            for user in self.connection.users:
                if user["id"] == user_id and user["password"] == old_password:
                    user["password"] = new_hash
                    self.rowcount = 1
                    return
            return

        raise AssertionError(f"unexpected query: {sql}")

    def fetchall(self):
        return self.rows

    def close(self):
        return None


class FakeConnection:
    def __init__(self, users, fail_update_for_id=None):
        self.users = copy.deepcopy(users)
        self.initial_users = copy.deepcopy(users)
        self.fail_update_for_id = fail_update_for_id
        self.committed = False
        self.rolled_back = False
        self.closed = False

    def start_transaction(self):
        return None

    def cursor(self, dictionary=False):
        return FakeCursor(self, dictionary=dictionary)

    def commit(self):
        self.committed = True

    def rollback(self):
        self.rolled_back = True
        self.users = copy.deepcopy(self.initial_users)

    def close(self):
        self.closed = True


class MigratePasswordsTest(unittest.TestCase):
    def migrated_users(self):
        users = copy.deepcopy(SEED_USERS)
        connection = FakeConnection(users)
        migrated, skipped = migrate_passwords.migrate_users(connection)

        self.assertTrue(connection.committed)
        self.assertEqual((migrated, skipped), (3, 0))
        return connection.users

    def test_migrates_plaintext_without_changing_account_identity(self):
        migrated = self.migrated_users()

        for original, current in zip(SEED_USERS, migrated, strict=True):
            self.assertEqual(current["id"], original["id"])
            self.assertEqual(current["name"], original["name"])
            self.assertEqual(current["username"], original["username"])
            self.assertNotEqual(current["password"], original["password"])
            self.assertTrue(current["password"].startswith(ARGON2ID_PREFIX))
            self.assertTrue(verify_password(current["password"], original["password"]))

    def test_migration_is_idempotent(self):
        first = self.migrated_users()
        first_hashes = [user["password"] for user in first]
        connection = FakeConnection(first)

        migrated, skipped = migrate_passwords.migrate_users(connection)

        self.assertTrue(connection.committed)
        self.assertEqual((migrated, skipped), (0, 3))
        self.assertEqual(
            [user["password"] for user in connection.users], first_hashes
        )

    def test_skips_valid_hashes_and_migrates_remaining_plaintext(self):
        existing_hash = hash_password("already-migrated")
        users = [
            dict(SEED_USERS[0], password=existing_hash),
            dict(SEED_USERS[1]),
        ]
        connection = FakeConnection(users)

        migrated, skipped = migrate_passwords.migrate_users(connection)

        self.assertEqual((migrated, skipped), (1, 1))
        self.assertEqual(connection.users[0]["password"], existing_hash)
        self.assertTrue(connection.users[1]["password"].startswith(ARGON2ID_PREFIX))

    def test_aborts_on_malformed_argon2id_hash_without_updates(self):
        users = [
            dict(SEED_USERS[0], password="$argon2id$malformed"),
            dict(SEED_USERS[1]),
        ]
        connection = FakeConnection(users)

        with self.assertRaises(RuntimeError):
            migrate_passwords.migrate_users(connection)

        self.assertFalse(connection.committed)
        self.assertEqual(connection.users, users)

    def test_main_logs_only_counts_and_never_hashes(self):
        connection = FakeConnection(SEED_USERS)
        stdout = io.StringIO()

        with patch.object(
            migrate_passwords.mysql.connector,
            "connect",
            return_value=connection,
        ), redirect_stdout(stdout):
            exit_code = migrate_passwords.main()

        output = stdout.getvalue()
        self.assertEqual(exit_code, 0)
        self.assertIn("3 conta(s) migrada(s)", output)
        self.assertNotIn(ARGON2ID_PREFIX, output)
        self.assertNotIn("plain-one", output)

    def test_main_rolls_back_when_an_update_conflicts(self):
        connection = FakeConnection(SEED_USERS, fail_update_for_id="u2")
        stderr = io.StringIO()

        with patch.object(
            migrate_passwords.mysql.connector,
            "connect",
            return_value=connection,
        ), redirect_stderr(stderr):
            exit_code = migrate_passwords.main()

        self.assertEqual(exit_code, 1)
        self.assertTrue(connection.rolled_back)
        self.assertFalse(connection.committed)
        self.assertEqual(connection.users, SEED_USERS)
        self.assertNotIn("plain-one", stderr.getvalue())
        self.assertNotIn(ARGON2ID_PREFIX, stderr.getvalue())


if __name__ == "__main__":
    unittest.main()
