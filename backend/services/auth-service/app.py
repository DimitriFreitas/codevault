import os

import mysql.connector
from flask import Flask, jsonify, request
from flask_cors import CORS

from common.auth import AuthTokenError, decode_token, generate_token
from common.passwords import verify_password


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

    @app.post("/auth/login")
    def login():
        if not request.is_json:
            return error("Corpo da requisição deve ser JSON.", 400)

        payload = request.get_json(silent=True)
        if not isinstance(payload, dict):
            return error("JSON inválido.", 400)

        username = payload.get("username")
        password = payload.get("password")
        if not isinstance(username, str) or not username.strip():
            return error("Campo \"username\" é obrigatório.", 400)
        if not isinstance(password, str) or not password:
            return error("Campo \"password\" é obrigatório.", 400)

        normalized_username = username.strip().lower()
        conn = None
        try:
            conn = db_connection()
            cur = conn.cursor(dictionary=True)
            cur.execute(
                "SELECT id, name, username, password FROM users WHERE LOWER(username) = %s LIMIT 1",
                (normalized_username,),
            )
            user = cur.fetchone()
        except KeyError as exc:
            return error(f"Configuração ausente: {exc.args[0]}.", 500)
        except mysql.connector.Error:
            return error("Erro ao consultar o banco de dados.", 503)
        finally:
            if conn is not None:
                conn.close()

        if user is None or not verify_password(user["password"], password):
            return error("Usuário ou senha inválidos.", 401)

        try:
            token = generate_token(user["id"])
        except RuntimeError as exc:
            return error(str(exc), 500)
        except Exception:
            return error("Não foi possível gerar o token.", 500)

        return (
            jsonify(
                {
                    "token": token,
                    "user": {
                        "id": user["id"],
                        "name": user["name"],
                        "username": user["username"],
                    },
                }
            ),
            200,
        )

    @app.post("/auth/logout")
    def logout():
        # Stateless JWT: the client discards the token.
        return jsonify({"message": "Logout realizado com sucesso."}), 200

    @app.get("/auth/token/validate")
    def validate_token():
        # Dev/diagnostic endpoint to exercise shared token validation logic.
        authorization = request.headers.get("Authorization")
        try:
            from common.auth import get_bearer_token

            token = get_bearer_token(authorization)
            payload = decode_token(token)
        except AuthTokenError as exc:
            return error(str(exc), 401)
        except RuntimeError as exc:
            return error(str(exc), 500)

        return jsonify({"valid": True, "user_id": payload["sub"]}), 200

    return app


app = create_app()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")))
