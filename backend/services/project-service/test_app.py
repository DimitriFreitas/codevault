import os
import sys
import unittest
from unittest.mock import patch

SERVICE_DIR = os.path.dirname(os.path.abspath(__file__))
SERVICES_DIR = os.path.dirname(SERVICE_DIR)
sys.path.insert(0, SERVICES_DIR)
sys.path.insert(0, SERVICE_DIR)

os.environ.setdefault("JWT_SECRET_KEY", "test-secret")
os.environ.setdefault("JWT_EXPIRATION_MINUTES", "60")
os.environ.setdefault("DB_HOST", "test-db")
os.environ.setdefault("DB_PORT", "3306")
os.environ.setdefault("DB_USER", "test-user")
os.environ.setdefault("DB_PASSWORD", "test-password")
os.environ.setdefault("DB_NAME", "test-db")

import app as project_service
from common.auth import generate_token

PROJECTS = [
    {
        "id": "p1",
        "name": "CodeVault Mobile",
        "description": "Descrição do projeto.",
        "status": "inDevelopment",
        "owner_id": "u1",
        "owner_name": "Ana Souza",
    },
    {
        "id": "p4",
        "name": "Portfólio Web",
        "description": "Outra descrição.",
        "status": "planning",
        "owner_id": "u1",
        "owner_name": "Ana Souza",
    },
    {
        "id": "p2",
        "name": "TaskFlow API",
        "description": "Projeto de outro usuário.",
        "status": "completed",
        "owner_id": "u2",
        "owner_name": "Bruno Lima",
    },
]


class FakeCursor:
    def __init__(self, dictionary=False):
        self.dictionary = dictionary
        self._sql = ""
        self._one = None
        self._rows = []

    def execute(self, sql, params=()):
        self._sql = " ".join(sql.split())
        self._one = None
        self._rows = []

        if "COUNT(*) AS total FROM projects" in self._sql:
            rows = PROJECTS
            if "WHERE p.owner_id = %s" in self._sql:
                rows = [row for row in rows if row["owner_id"] == params[0]]
            self._one = {"total": len(rows)}
        elif "FROM project_languages" in self._sql:
            self._rows = [
                {"project_id": row["id"], "language": "Dart"} for row in PROJECTS
            ]
        elif "FROM project_technologies" in self._sql:
            self._rows = [
                {"project_id": row["id"], "technology": "Flutter"}
                for row in PROJECTS
            ]
        elif "SELECT id, name FROM users WHERE id = %s" in self._sql:
            self._one = {"id": params[0], "name": "Ana Souza"}
        elif "FROM projects p JOIN users u ON u.id = p.owner_id WHERE p.id = %s" in self._sql:
            self._one = next(
                (row for row in PROJECTS if row["id"] == params[0]), None
            )
        elif "FROM projects p JOIN users u ON u.id = p.owner_id" in self._sql:
            rows = PROJECTS
            if "WHERE p.owner_id = %s" in self._sql:
                rows = [row for row in rows if row["owner_id"] == params[0]]
            self._rows = rows

    def executemany(self, sql, params):
        return None

    def fetchone(self):
        if self._one is not None:
            return self._one
        if self._rows:
            return self._rows[0]
        return None

    def fetchall(self):
        return list(self._rows)

    def close(self):
        return None


class FakeConnection:
    def cursor(self, dictionary=False):
        return FakeCursor(dictionary=dictionary)

    def start_transaction(self):
        return None

    def commit(self):
        return None

    def rollback(self):
        return None

    def close(self):
        return None


def fake_connection(**kwargs):
    return FakeConnection()


class ProjectAuthorizationTest(unittest.TestCase):
    def setUp(self):
        self.client = project_service.create_app().test_client()
        self.u1_token = generate_token("u1")

    def _authorization(self, token):
        return {"Authorization": f"Bearer {token}"}

    def test_public_project_listing_remains_public(self):
        with patch.object(
            project_service.mysql.connector, "connect", side_effect=fake_connection
        ):
            response = self.client.get("/projects?page=1&limit=10")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["total"], 3)
        self.assertEqual(len(response.json["items"]), 3)

    def test_project_detail_remains_public(self):
        with patch.object(
            project_service.mysql.connector, "connect", side_effect=fake_connection
        ):
            response = self.client.get("/projects/p1")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["id"], "p1")

    def test_user_can_list_own_projects(self):
        with patch.object(
            project_service.mysql.connector, "connect", side_effect=fake_connection
        ):
            response = self.client.get(
                "/users/u1/projects", headers=self._authorization(self.u1_token)
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["total"], 2)
        self.assertEqual(
            {item["ownerId"] for item in response.json["items"]}, {"u1"}
        )

    def test_user_cannot_list_another_users_projects(self):
        response = self.client.get(
            "/users/u2/projects", headers=self._authorization(self.u1_token)
        )

        self.assertEqual(response.status_code, 403)
        self.assertEqual(
            response.json["error"],
            "Você não tem permissão para acessar projetos de outro usuário.",
        )

    def test_user_projects_requires_authentication(self):
        response = self.client.get("/users/u1/projects")

        self.assertEqual(response.status_code, 401)

    def test_user_projects_rejects_invalid_token(self):
        response = self.client.get(
            "/users/u1/projects", headers=self._authorization("invalid-token")
        )

        self.assertEqual(response.status_code, 401)

    def test_project_creation_still_uses_authenticated_user(self):
        with patch.object(
            project_service.mysql.connector, "connect", side_effect=fake_connection
        ):
            response = self.client.post(
                "/projects",
                headers=self._authorization(self.u1_token),
                json={
                    "name": "Novo Projeto",
                    "description": "Descrição do novo projeto.",
                    "status": "planning",
                    "languages": ["Dart"],
                    "technologies": ["Flutter"],
                },
            )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json["ownerId"], "u1")
        self.assertEqual(response.json["name"], "Novo Projeto")


if __name__ == "__main__":
    unittest.main()
