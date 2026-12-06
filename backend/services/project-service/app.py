import os
import uuid

import mysql.connector
from flask import Flask, jsonify, request
from flask_cors import CORS

from common.auth import AuthTokenError, decode_token, get_bearer_token

ALLOWED_STATUSES = {"planning", "inDevelopment", "paused", "completed"}


def create_app() -> Flask:
    app = Flask(__name__)
    CORS(app)

    def db_connection():
        return mysql.connector.connect(
            host=os.environ["DB_HOST"],
            port=int(os.environ.get("DB_PORT", "3306")),
            user=os.environ["DB_USER"],
            password=os.environ["DB_PASSWORD"],
            database=os.environ["DB_NAME"],
            charset="utf8mb4",
            use_unicode=True,
        )

    def error(message: str, status: int):
        return jsonify({"error": message}), status

    def require_auth_user_id() -> str:
        token = get_bearer_token(request.headers.get("Authorization"))
        payload = decode_token(token)
        return payload["sub"]

    def parse_pagination():
        raw_page = request.args.get("page", "1")
        raw_limit = request.args.get("limit", "10")
        try:
            page = int(raw_page)
            limit = int(raw_limit)
        except ValueError:
            return None, None, error("Parâmetros de paginação inválidos.", 400)
        if page < 1 or limit < 1 or limit > 50:
            return None, None, error("Parâmetros de paginação inválidos.", 400)
        return page, limit, None

    def fetch_project_relations(cur, project_ids: list[str]) -> tuple[dict, dict]:
        languages_by_project: dict[str, list[str]] = {pid: [] for pid in project_ids}
        technologies_by_project: dict[str, list[str]] = {pid: [] for pid in project_ids}
        if not project_ids:
            return languages_by_project, technologies_by_project

        placeholders = ",".join(["%s"] * len(project_ids))
        cur.execute(
            f"SELECT project_id, language FROM project_languages WHERE project_id IN ({placeholders}) ORDER BY project_id, language",
            tuple(project_ids),
        )
        for row in cur.fetchall():
            languages_by_project.setdefault(row["project_id"], []).append(row["language"])

        cur.execute(
            f"SELECT project_id, technology FROM project_technologies WHERE project_id IN ({placeholders}) ORDER BY project_id, technology",
            tuple(project_ids),
        )
        for row in cur.fetchall():
            technologies_by_project.setdefault(row["project_id"], []).append(row["technology"])

        return languages_by_project, technologies_by_project

    def build_project(row: dict, languages: list[str], technologies: list[str]) -> dict:
        return {
            "id": row["id"],
            "name": row["name"],
            "description": row["description"],
            "languages": languages,
            "technologies": technologies,
            "status": row["status"],
            "ownerId": row["owner_id"],
            "ownerName": row["owner_name"],
        }

    def list_projects_page(where_clause: str = "", params: tuple = ()):
        page, limit, pagination_error = parse_pagination()
        if pagination_error:
            return pagination_error

        offset = (page - 1) * limit
        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor(dictionary=True)

            count_sql = "SELECT COUNT(*) AS total FROM projects p"
            if where_clause:
                count_sql += f" WHERE {where_clause}"
            cur.execute(count_sql, params)
            total = int(cur.fetchone()["total"])

            data_sql = (
                "SELECT p.id, p.name, p.description, p.status, p.owner_id, u.name AS owner_name "
                "FROM projects p JOIN users u ON u.id = p.owner_id"
            )
            if where_clause:
                data_sql += f" WHERE {where_clause}"
            data_sql += " ORDER BY p.id LIMIT %s OFFSET %s"
            cur.execute(data_sql, (*params, limit, offset))
            rows = cur.fetchall()
            project_ids = [row["id"] for row in rows]
            languages_by_project, technologies_by_project = fetch_project_relations(cur, project_ids)

            items = [
                build_project(
                    row,
                    languages_by_project.get(row["id"], []),
                    technologies_by_project.get(row["id"], []),
                )
                for row in rows
            ]
            has_more = offset + len(items) < total
            return jsonify(
                {
                    "items": items,
                    "page": page,
                    "limit": limit,
                    "total": total,
                    "hasMore": has_more,
                }
            ), 200
        except mysql.connector.Error:
            return error("Erro ao consultar o banco de dados.", 503)
        finally:
            if conn is not None:
                conn.close()

    def validate_project_payload(payload):
        if not isinstance(payload, dict):
            return None, error("JSON inválido.", 400)

        required_strings = ["name", "description", "status"]
        for field in required_strings:
            value = payload.get(field)
            if not isinstance(value, str) or not value.strip():
                return None, error(f"Campo \"{field}\" é obrigatório.", 400)

        status = payload["status"].strip()
        if status not in ALLOWED_STATUSES:
            return None, error("Status de projeto inválido.", 400)

        def parse_string_list(field: str):
            value = payload.get(field)
            if not isinstance(value, list) or not value:
                return None, error(f"Campo \"{field}\" deve conter uma lista não vazia.", 400)
            cleaned: list[str] = []
            seen = set()
            for item in value:
                if not isinstance(item, str) or not item.strip():
                    return None, error(f"Campo \"{field}\" deve conter apenas textos não vazios.", 400)
                normalized = item.strip()
                key = normalized.lower()
                if key in seen:
                    continue
                seen.add(key)
                cleaned.append(normalized)
            if not cleaned:
                return None, error(f"Campo \"{field}\" deve conter uma lista não vazia.", 400)
            return cleaned, None

        languages, err = parse_string_list("languages")
        if err:
            return None, err
        technologies, err = parse_string_list("technologies")
        if err:
            return None, err

        return {
            "name": payload["name"].strip(),
            "description": payload["description"].strip(),
            "status": status,
            "languages": languages,
            "technologies": technologies,
        }, None

    @app.get("/health")
    def health():
        try:
            conn = db_connection()
            try:
                cur = conn.cursor()
                cur.execute("SELECT 1")
                cur.fetchone()
            finally:
                conn.close()
            return jsonify({"status": "ok"}), 200
        except Exception:
            return error("Serviço indisponível.", 503)

    @app.get("/projects")
    def list_projects():
        return list_projects_page()

    @app.get("/projects/<project_id>")
    def get_project(project_id: str):
        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor(dictionary=True)
            cur.execute(
                "SELECT p.id, p.name, p.description, p.status, p.owner_id, u.name AS owner_name "
                "FROM projects p JOIN users u ON u.id = p.owner_id WHERE p.id = %s LIMIT 1",
                (project_id,),
            )
            row = cur.fetchone()
            if row is None:
                return error("Projeto não encontrado.", 404)
            languages_by_project, technologies_by_project = fetch_project_relations(cur, [project_id])
            project = build_project(
                row,
                languages_by_project.get(project_id, []),
                technologies_by_project.get(project_id, []),
            )
            return jsonify(project), 200
        except mysql.connector.Error:
            return error("Erro ao consultar o banco de dados.", 503)
        finally:
            if conn is not None:
                conn.close()

    @app.get("/users/<user_id>/projects")
    def list_user_projects(user_id: str):
        try:
            auth_user_id = require_auth_user_id()
        except AuthTokenError as exc:
            return error(str(exc), 401)
        except RuntimeError as exc:
            return error(str(exc), 500)

        if user_id != auth_user_id:
            return error("Você não tem permissão para acessar projetos de outro usuário.", 403)

        return list_projects_page("p.owner_id = %s", (user_id,))

    @app.post("/projects")
    def create_project():
        if not request.is_json:
            return error("Corpo da requisição deve ser JSON.", 400)

        payload = request.get_json(silent=True)
        data, validation_error = validate_project_payload(payload)
        if validation_error:
            return validation_error

        try:
            owner_id = require_auth_user_id()
        except AuthTokenError as exc:
            return error(str(exc), 401)
        except RuntimeError as exc:
            return error(str(exc), 500)

        conn = None
        try:
            conn = db_connection()
            conn.start_transaction()
            cur = conn.cursor(dictionary=True)

            cur.execute("SELECT id, name FROM users WHERE id = %s LIMIT 1", (owner_id,))
            owner = cur.fetchone()
            if owner is None:
                conn.rollback()
                return error("Usuário autenticado não encontrado.", 401)

            project_id = f"p{uuid.uuid4().hex[:12]}"
            cur.execute(
                "INSERT INTO projects (id, name, description, status, owner_id) VALUES (%s, %s, %s, %s, %s)",
                (project_id, data["name"], data["description"], data["status"], owner_id),
            )
            cur.executemany(
                "INSERT INTO project_languages (project_id, language) VALUES (%s, %s)",
                [(project_id, language) for language in data["languages"]],
            )
            cur.executemany(
                "INSERT INTO project_technologies (project_id, technology) VALUES (%s, %s)",
                [(project_id, technology) for technology in data["technologies"]],
            )
            conn.commit()

            project = {
                "id": project_id,
                "name": data["name"],
                "description": data["description"],
                "languages": data["languages"],
                "technologies": data["technologies"],
                "status": data["status"],
                "ownerId": owner_id,
                "ownerName": owner["name"],
            }
            return jsonify(project), 201
        except mysql.connector.Error:
            if conn is not None:
                conn.rollback()
            return error("Erro ao salvar o projeto.", 503)
        except KeyError as exc:
            if conn is not None:
                conn.rollback()
            return error(f"Configuração ausente: {exc.args[0]}.", 500)
        finally:
            if conn is not None:
                conn.close()

    return app


app = create_app()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")))
