import os

import mysql.connector
from flask import Flask, jsonify, request
from flask_cors import CORS

from common.auth import AuthTokenError, decode_token, get_bearer_token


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

    def project_exists(cur, project_id: str) -> bool:
        cur.execute("SELECT id FROM projects WHERE id = %s LIMIT 1", (project_id,))
        return cur.fetchone() is not None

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

    @app.get("/users/<user_id>/favorites")
    def list_favorites(user_id: str):
        try:
            auth_user_id = require_auth_user_id()
        except AuthTokenError as exc:
            return error(str(exc), 401)
        except RuntimeError as exc:
            return error(str(exc), 500)

        if user_id != auth_user_id:
            return error("Você não tem permissão para acessar favoritos de outro usuário.", 403)

        page, limit, pagination_error = parse_pagination()
        if pagination_error:
            return pagination_error

        offset = (page - 1) * limit
        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor(dictionary=True)

            cur.execute(
                "SELECT COUNT(*) AS total FROM favorites WHERE user_id = %s",
                (user_id,),
            )
            total = int(cur.fetchone()["total"])

            cur.execute(
                """
                SELECT p.id, p.name, p.description, p.status, p.owner_id, u.name AS owner_name
                FROM favorites f
                JOIN projects p ON p.id = f.project_id
                JOIN users u ON u.id = p.owner_id
                WHERE f.user_id = %s
                ORDER BY p.id
                LIMIT %s OFFSET %s
                """,
                (user_id, limit, offset),
            )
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

    @app.get("/projects/<project_id>/favorites/status")
    def favorite_status(project_id: str):
        try:
            user_id = require_auth_user_id()
        except AuthTokenError as exc:
            return error(str(exc), 401)
        except RuntimeError as exc:
            return error(str(exc), 500)

        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor(dictionary=True)
            if not project_exists(cur, project_id):
                return error("Projeto não encontrado.", 404)

            cur.execute(
                "SELECT 1 FROM favorites WHERE user_id = %s AND project_id = %s LIMIT 1",
                (user_id, project_id),
            )
            favorited = cur.fetchone() is not None
            return jsonify({"projectId": project_id, "favorited": favorited}), 200
        except mysql.connector.Error:
            return error("Erro ao consultar o banco de dados.", 503)
        finally:
            if conn is not None:
                conn.close()

    @app.post("/projects/<project_id>/favorites")
    def add_favorite(project_id: str):
        try:
            user_id = require_auth_user_id()
        except AuthTokenError as exc:
            return error(str(exc), 401)
        except RuntimeError as exc:
            return error(str(exc), 500)

        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor(dictionary=True)

            if not project_exists(cur, project_id):
                return error("Projeto não encontrado.", 404)

            cur.execute("SELECT id FROM users WHERE id = %s LIMIT 1", (user_id,))
            if cur.fetchone() is None:
                return error("Usuário autenticado não encontrado.", 401)

            cur.execute(
                "SELECT 1 FROM favorites WHERE user_id = %s AND project_id = %s LIMIT 1",
                (user_id, project_id),
            )
            if cur.fetchone() is not None:
                return jsonify(
                    {"projectId": project_id, "favorited": True, "alreadyFavorited": True}
                ), 200

            try:
                cur.execute(
                    "INSERT INTO favorites (user_id, project_id) VALUES (%s, %s)",
                    (user_id, project_id),
                )
                conn.commit()
            except mysql.connector.IntegrityError:
                conn.rollback()
                return jsonify(
                    {"projectId": project_id, "favorited": True, "alreadyFavorited": True}
                ), 200

            return jsonify({"projectId": project_id, "favorited": True}), 201
        except mysql.connector.Error:
            if conn is not None:
                conn.rollback()
            return error("Erro ao salvar o favorito.", 503)
        finally:
            if conn is not None:
                conn.close()

    @app.delete("/projects/<project_id>/favorites")
    def remove_favorite(project_id: str):
        try:
            user_id = require_auth_user_id()
        except AuthTokenError as exc:
            return error(str(exc), 401)
        except RuntimeError as exc:
            return error(str(exc), 500)

        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor()
            cur.execute(
                "DELETE FROM favorites WHERE user_id = %s AND project_id = %s",
                (user_id, project_id),
            )
            conn.commit()
            if cur.rowcount == 0:
                return error("Favorito não encontrado.", 404)
            return ("", 204)
        except mysql.connector.Error:
            if conn is not None:
                conn.rollback()
            return error("Erro ao remover o favorito.", 503)
        finally:
            if conn is not None:
                conn.close()

    return app


app = create_app()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")))
