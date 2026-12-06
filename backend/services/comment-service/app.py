import os
import uuid
from datetime import datetime, timezone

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

    def format_created_at(value) -> str:
        if isinstance(value, datetime):
            dt = value
        else:
            dt = datetime.fromisoformat(str(value))
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        else:
            dt = dt.astimezone(timezone.utc)
        return dt.isoformat().replace("+00:00", "Z")

    def serialize_comment(row: dict) -> dict:
        return {
            "id": row["id"],
            "projectId": row["project_id"],
            "authorId": row["author_id"],
            "authorName": row["author_name"],
            "content": row["content"],
            "createdAt": format_created_at(row["created_at"]),
        }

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

    @app.get("/projects/<project_id>/comments")
    def list_comments(project_id: str):
        page, limit, pagination_error = parse_pagination()
        if pagination_error:
            return pagination_error

        offset = (page - 1) * limit
        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor(dictionary=True)

            cur.execute("SELECT id FROM projects WHERE id = %s LIMIT 1", (project_id,))
            if cur.fetchone() is None:
                return error("Projeto não encontrado.", 404)

            cur.execute(
                "SELECT COUNT(*) AS total FROM comments WHERE project_id = %s",
                (project_id,),
            )
            total = int(cur.fetchone()["total"])

            cur.execute(
                """
                SELECT c.id, c.project_id, c.author_id, u.name AS author_name, c.content, c.created_at
                FROM comments c
                JOIN users u ON u.id = c.author_id
                WHERE c.project_id = %s
                ORDER BY c.created_at ASC, c.id ASC
                LIMIT %s OFFSET %s
                """,
                (project_id, limit, offset),
            )
            rows = cur.fetchall()
            items = [serialize_comment(row) for row in rows]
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

    @app.post("/projects/<project_id>/comments")
    def create_comment(project_id: str):
        if not request.is_json:
            return error("Corpo da requisição deve ser JSON.", 400)

        payload = request.get_json(silent=True)
        if not isinstance(payload, dict):
            return error("JSON inválido.", 400)

        content = payload.get("content")
        if not isinstance(content, str) or not content.strip():
            return error("Campo \"content\" é obrigatório.", 400)
        if len(content.strip()) > 2000:
            return error("Campo \"content\" excede o tamanho máximo.", 400)

        try:
            author_id = require_auth_user_id()
        except AuthTokenError as exc:
            return error(str(exc), 401)
        except RuntimeError as exc:
            return error(str(exc), 500)

        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor(dictionary=True)

            cur.execute("SELECT id FROM projects WHERE id = %s LIMIT 1", (project_id,))
            if cur.fetchone() is None:
                return error("Projeto não encontrado.", 404)

            cur.execute("SELECT id, name FROM users WHERE id = %s LIMIT 1", (author_id,))
            author = cur.fetchone()
            if author is None:
                return error("Usuário autenticado não encontrado.", 401)

            comment_id = f"c{uuid.uuid4().hex[:12]}"
            created_at = datetime.now(timezone.utc).replace(microsecond=0)
            created_at_db = created_at.strftime("%Y-%m-%d %H:%M:%S")

            cur.execute(
                """
                INSERT INTO comments (id, project_id, author_id, content, created_at)
                VALUES (%s, %s, %s, %s, %s)
                """,
                (comment_id, project_id, author_id, content.strip(), created_at_db),
            )
            conn.commit()

            return jsonify(
                {
                    "id": comment_id,
                    "projectId": project_id,
                    "authorId": author_id,
                    "authorName": author["name"],
                    "content": content.strip(),
                    "createdAt": format_created_at(created_at),
                }
            ), 201
        except mysql.connector.Error:
            if conn is not None:
                conn.rollback()
            return error("Erro ao salvar o comentário.", 503)
        except KeyError as exc:
            return error(f"Configuração ausente: {exc.args[0]}.", 500)
        finally:
            if conn is not None:
                conn.close()

    @app.delete("/comments/<comment_id>")
    def delete_comment(comment_id: str):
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
            cur.execute(
                "SELECT id, author_id FROM comments WHERE id = %s LIMIT 1",
                (comment_id,),
            )
            row = cur.fetchone()
            if row is None:
                return error("Comentário não encontrado.", 404)
            if row["author_id"] != user_id:
                return error("Você não tem permissão para excluir este comentário.", 403)

            cur.execute("DELETE FROM comments WHERE id = %s", (comment_id,))
            conn.commit()
            return ("", 204)
        except mysql.connector.Error:
            if conn is not None:
                conn.rollback()
            return error("Erro ao excluir o comentário.", 503)
        finally:
            if conn is not None:
                conn.close()

    return app


app = create_app()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")))
