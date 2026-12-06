import os
import sys

import mysql.connector

SERVICE_DIR = os.path.dirname(os.path.abspath(__file__))
SERVICES_DIR = os.path.dirname(SERVICE_DIR)
if SERVICES_DIR not in sys.path:
    sys.path.insert(0, SERVICES_DIR)

from common.passwords import ARGON2ID_PREFIX, hash_password, is_argon2id_hash


def migrate_users(conn) -> tuple[int, int]:
    cursor = conn.cursor(dictionary=True)
    cursor.execute("SELECT id, password FROM users FOR UPDATE")
    rows = cursor.fetchall()

    migrated = 0
    skipped = 0
    for row in rows:
        stored_password = row["password"]
        if is_argon2id_hash(stored_password):
            skipped += 1
            continue
        if isinstance(stored_password, str) and stored_password.startswith(
            ARGON2ID_PREFIX
        ):
            raise RuntimeError("Registro com hash Argon2id inválido.")

        cursor.execute(
            "UPDATE users SET password = %s "
            "WHERE id = %s AND BINARY password = BINARY %s",
            (hash_password(stored_password), row["id"], stored_password),
        )
        if cursor.rowcount != 1:
            raise RuntimeError("Registro alterado durante a migração.")
        migrated += 1

    conn.commit()
    return migrated, skipped


def main() -> int:
    conn = None
    try:
        conn = mysql.connector.connect(
            host=os.environ["DB_HOST"],
            port=int(os.environ.get("DB_PORT", "3306")),
            user=os.environ["DB_USER"],
            password=os.environ["DB_PASSWORD"],
            database=os.environ["DB_NAME"],
            charset="utf8mb4",
            use_unicode=True,
        )
        conn.start_transaction()
        migrated, skipped = migrate_users(conn)
    except Exception:
        if conn is not None:
            conn.rollback()
        print("Falha na migração; nenhuma alteração foi confirmada.", file=sys.stderr)
        return 1
    finally:
        if conn is not None:
            conn.close()

    print(
        f"Migração concluída: {migrated} conta(s) migrada(s), "
        f"{skipped} já estava(m) em Argon2id."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
