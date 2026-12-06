# CodeVault

CodeVault é uma aplicação acadêmica de gerenciamento de projetos de software. O
cliente Flutter permite autenticar, navegar/criar projetos, comentar e favoritar
projetos. O backend é dividido em quatro microsserviços Python que compartilham
um banco MySQL.

## Arquitetura

```
Flutter (Web / Linux / Android)
        |
        |-- auth-service      :5001  (login, JWT, Argon2id)
        |-- project-service   :5002  (projetos)
        |-- comment-service   :5003  (comentários)
        |-- favorite-service  :5005  (favoritos)
                 |
              MySQL :3306
```

- O **auth-service** emite o JWT usado pelos demais serviços.
- O **project-service** expõe listagem pública paginada, detalhes e projetos do
  usuário autenticado.
- O **comment-service** expõe comentários por projeto.
- O **favorite-service** expõe favoritos por usuário e status por projeto.
- Os quatro serviços e o MySQL sobem juntos pelo `backend/docker-compose.yml`.

## Tecnologias

- Flutter / Dart
- Python 3.12, Flask e Gunicorn
- MySQL 8.4
- Docker e Docker Compose
- JWT (PyJWT) e Argon2id (`argon2-cffi`)

## Pré-requisitos

- Git
- Docker
- Docker Compose (plugin `docker compose`)
- Flutter SDK (canal stable) com suporte à plataforma desejada

Confira as versões:

```bash
git --version
docker --version
docker compose version
flutter --version
```

## Instalação do backend

Clone o repositório e entre na pasta do backend:

```bash
git clone https://github.com/DimitriFreitas/codevault.git
cd codevault/backend
```

Crie o arquivo de ambiente local a partir do exemplo:

```bash
cp .env.example .env
```

Edite `backend/.env` e preencha, no mínimo:

- `MYSQL_ROOT_PASSWORD`: senha do usuário root do MySQL.
- `MYSQL_USER`: usuário da aplicação.
- `MYSQL_PASSWORD`: senha do usuário da aplicação.
- `MYSQL_DATABASE`: nome do banco (padrão `codevault`).
- `JWT_SECRET_KEY`: segredo usado para assinar os tokens JWT.

As portas têm valores padrão e só precisam ser alteradas em caso de conflito:
`MYSQL_PORT=3306`, `AUTH_PORT=5001`, `PROJECT_PORT=5002`, `COMMENT_PORT=5003`,
`FAVORITE_PORT=5005`.

O arquivo `backend/.env` contém credenciais locais e **não deve ser versionado**.

Suba os serviços (a primeira execução também constrói as imagens):

```bash
docker compose up -d --build
```

Verifique os containers:

```bash
docker compose ps
```

Todos devem aparecer como `healthy`. Os endpoints de saúde são:

```bash
curl http://localhost:5001/health   # auth-service
curl http://localhost:5002/health   # project-service
curl http://localhost:5003/health   # comment-service
curl http://localhost:5005/health   # favorite-service
```

Cada um deve responder `{"status": "ok"}`.

### Portas utilizadas

| Serviço           | Porta padrão |
|-------------------|--------------|
| auth-service      | 5001         |
| project-service   | 5002         |
| comment-service   | 5003         |
| favorite-service  | 5005         |
| MySQL             | 3306         |

As portas externas podem ser alteradas no `backend/.env`; a porta interna dos
containers continua sendo 5000.

### Inicialização do banco

O arquivo `backend/db/init.sql` cria o schema e os dados de demonstração. Ele é
executado **automaticamente pelo MySQL apenas quando o volume de dados está
vazio**, ou seja, na primeira inicialização de uma instalação nova.

Se o volume `backend_mysql_data` já existir, o `init.sql` **não é executado
novamente**. Alterações posteriores no arquivo não são aplicadas
automaticamente a um banco já inicializado. Não apague volumes como
procedimento normal de instalação: isso remove os dados existentes.

## Instalação do Flutter

Na raiz do repositório (uma pasta acima de `backend`):

```bash
flutter pub get
```

Execute a aplicação conforme a plataforma:

```bash
# Web (Chrome)
flutter run -d chrome

# Linux desktop
flutter run -d linux

# Emulador Android (usa 10.0.2.2 automaticamente)
flutter run
```

### Endereço da API

O host é definido em `lib/config/app_config.dart` e pode ser sobrescrito em tempo
de build com `--dart-define=API_HOST=...`:

- **Web e Linux:** usam `localhost` por padrão.
- **Emulador Android:** usa `10.0.2.2` por padrão (loopback do host visto pelo
  emulador).
- **Dispositivo Android físico:** informe o IP da máquina na rede local.

Exemplo para dispositivo físico (substitua pelo IP da sua máquina):

```bash
flutter run --dart-define=API_HOST=192.168.0.10
```

O computador e o dispositivo precisam estar na mesma rede, e as portas do
backend precisam estar acessíveis. Se você alterou as portas no `backend/.env`,
passe também os valores correspondentes ao Flutter:

```bash
flutter run \
  --dart-define=API_HOST=192.168.0.10 \
  --dart-define=AUTH_PORT=5001 \
  --dart-define=PROJECT_PORT=5002 \
  --dart-define=COMMENT_PORT=5003 \
  --dart-define=FAVORITE_PORT=5005
```

Os nomes aceitos são exatamente `API_HOST`, `AUTH_PORT`, `PROJECT_PORT`,
`COMMENT_PORT` e `FAVORITE_PORT`.

## Contas de demonstração

O `init.sql` cria três contas fictícias para avaliação:

| Usuário        | Senha      |
|----------------|------------|
| `ana.souza`    | `ana123`   |
| `bruno.lima`   | `bruno123` |
| `carla.mendes` | `carla123` |

Essas são credenciais acadêmicas de demonstração. No banco, as senhas são
armazenadas como hashes **Argon2id**; o login verifica exclusivamente esse
formato.

## Solução de problemas

### Porta já ocupada

Se algum serviço não subir porque a porta está em uso, confira o processo (ex.:
`ss -ltnp | grep 5001`) ou altere a porta externa no `backend/.env` e execute
novamente:

```bash
docker compose up -d
```

Se alterar as portas do backend, ajuste também os `--dart-define` do Flutter.

### Containers não saudáveis

Primeiro, aguarde a inicialização do MySQL. Depois consulte o estado e os logs:

```bash
docker compose ps
docker compose logs mysql
docker compose logs auth-service
```

Se o código de um serviço mudou, reconstrua apenas ele:

```bash
docker compose build auth-service
docker compose up -d --no-deps auth-service
```

### A aplicação Flutter não alcança a API

- Web/Linux: use `localhost` (padrão).
- Emulador Android: use `10.0.2.2` (padrão).
- Dispositivo físico: use `--dart-define=API_HOST=<IP-da-maquina>` e garanta que
  ambos estejam na mesma rede.
- Verifique se os endpoints de saúde respondem e se firewall/rede não bloqueiam
  as portas 5001, 5002, 5003 e 5005.
- Em builds **release** para Android, tráfego HTTP sem TLS pode ser bloqueado
  pela política de segurança do sistema; para a avaliação, use a build de debug
  (`flutter run`).

### Volume MySQL já inicializado

Se o banco já existia, o `init.sql` não roda de novo e os dados atuais são
preservados. Para aplicar mudanças de schema/seed, faça o procedimento
explicitamente (com backup). Se você veio de uma versão anterior na qual as
senhas ainda estavam em texto puro, a imagem do auth-service inclui o script de
conversão para Argon2id:

```bash
cd backend
docker compose build auth-service
docker compose run --rm --no-deps auth-service python migrate_passwords.py
```

Não use `docker compose down -v` como rotina: ele apaga o volume e todos os
dados do banco.
