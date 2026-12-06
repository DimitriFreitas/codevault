-- CodeVault initial schema and seed data.
-- Seed records are derived from assets/data/*.json (read-only in Flutter).
-- User passwords are stored as Argon2id hashes; no plaintext credentials here.

CREATE DATABASE IF NOT EXISTS codevault
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE codevault;
SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS users (
  id VARCHAR(36) NOT NULL,
  name VARCHAR(100) NOT NULL,
  username VARCHAR(50) NOT NULL,
  password VARCHAR(255) NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_users_username (username)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS projects (
  id VARCHAR(36) NOT NULL,
  name VARCHAR(150) NOT NULL,
  description TEXT NOT NULL,
  status VARCHAR(30) NOT NULL,
  owner_id VARCHAR(36) NOT NULL,
  PRIMARY KEY (id),
  CONSTRAINT fk_projects_owner
    FOREIGN KEY (owner_id) REFERENCES users (id)
    ON DELETE RESTRICT
    ON UPDATE CASCADE,
  CONSTRAINT chk_projects_status
    CHECK (status IN ('planning', 'inDevelopment', 'paused', 'completed'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS project_languages (
  project_id VARCHAR(36) NOT NULL,
  language VARCHAR(50) NOT NULL,
  PRIMARY KEY (project_id, language),
  CONSTRAINT fk_project_languages_project
    FOREIGN KEY (project_id) REFERENCES projects (id)
    ON DELETE CASCADE
    ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS project_technologies (
  project_id VARCHAR(36) NOT NULL,
  technology VARCHAR(50) NOT NULL,
  PRIMARY KEY (project_id, technology),
  CONSTRAINT fk_project_technologies_project
    FOREIGN KEY (project_id) REFERENCES projects (id)
    ON DELETE CASCADE
    ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS comments (
  id VARCHAR(36) NOT NULL,
  project_id VARCHAR(36) NOT NULL,
  author_id VARCHAR(36) NOT NULL,
  content TEXT NOT NULL,
  created_at DATETIME NOT NULL,
  PRIMARY KEY (id),
  CONSTRAINT fk_comments_project
    FOREIGN KEY (project_id) REFERENCES projects (id)
    ON DELETE CASCADE
    ON UPDATE CASCADE,
  CONSTRAINT fk_comments_author
    FOREIGN KEY (author_id) REFERENCES users (id)
    ON DELETE RESTRICT
    ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS favorites (
  user_id VARCHAR(36) NOT NULL,
  project_id VARCHAR(36) NOT NULL,
  PRIMARY KEY (user_id, project_id),
  CONSTRAINT fk_favorites_user
    FOREIGN KEY (user_id) REFERENCES users (id)
    ON DELETE CASCADE
    ON UPDATE CASCADE,
  CONSTRAINT fk_favorites_project
    FOREIGN KEY (project_id) REFERENCES projects (id)
    ON DELETE CASCADE
    ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Seed users with Argon2id password hashes
INSERT INTO users (id, name, username, password) VALUES
  ('u1', 'Ana Souza', 'ana.souza', '$argon2id$v=19$m=65536,t=3,p=4$QFCRhpZdjjA1lgWWZRTY6g$SN13EhSe5gttyXgBtDxXOlzYewZGC2gRuU9cIyJ+5KQ'),
  ('u2', 'Bruno Lima', 'bruno.lima', '$argon2id$v=19$m=65536,t=3,p=4$0y+4aZKq/74lAf0w88pBAQ$s769ZNrYj2cReXgKDuRWU30vvKGLAA6zmMZ44aFwxgQ'),
  ('u3', 'Carla Mendes', 'carla.mendes', '$argon2id$v=19$m=65536,t=3,p=4$9u4CGJf/acMcPLXqrankbg$To/uq1L4tLnHh1g/KNSrponWnt3vFRoFGPvWoKX/3OE');

-- Seed data (exact values from assets/data/projects.json)
INSERT INTO projects (id, name, description, status, owner_id) VALUES
  ('p1', 'CodeVault Mobile', 'Aplicativo acadêmico para cadastrar e acompanhar projetos de programação, com catálogo público e área autenticada.', 'inDevelopment', 'u1'),
  ('p2', 'TaskFlow API', 'API REST para gerenciamento de tarefas com autenticação, filtros e relatórios de produtividade.', 'completed', 'u2'),
  ('p3', 'PyNotes', 'Editor de notas simples com suporte a markdown e organização por tags, escrito em Python.', 'completed', 'u3'),
  ('p4', 'Portfólio Web', 'Site pessoal responsivo para apresentar projetos, artigos e formas de contato.', 'planning', 'u1'),
  ('p5', 'Jogo da Vida em C', 'Implementação do autômato celular de Conway no terminal, com carregamento de padrões pré-definidos.', 'paused', 'u2'),
  ('p6', 'Dashboard de Dados', 'Painel interativo para visualização de dados abertos, com gráficos e filtros dinâmicos.', 'inDevelopment', 'u3');

-- Seed data (languages from assets/data/projects.json, order preserved)
INSERT INTO project_languages (project_id, language) VALUES
  ('p1', 'Dart'),
  ('p2', 'TypeScript'),
  ('p3', 'Python'),
  ('p4', 'HTML'),
  ('p4', 'CSS'),
  ('p4', 'JavaScript'),
  ('p5', 'C'),
  ('p6', 'Python'),
  ('p6', 'JavaScript');

-- Seed data (technologies from assets/data/projects.json, order preserved)
INSERT INTO project_technologies (project_id, technology) VALUES
  ('p1', 'Flutter'),
  ('p1', 'Material 3'),
  ('p2', 'Node.js'),
  ('p2', 'Express'),
  ('p2', 'PostgreSQL'),
  ('p3', 'Tkinter'),
  ('p3', 'SQLite'),
  ('p4', 'Vite'),
  ('p4', 'Netlify'),
  ('p5', 'Makefile'),
  ('p5', 'Ncurses'),
  ('p6', 'Pandas'),
  ('p6', 'Plotly'),
  ('p6', 'D3.js');

-- Seed data (exact values from assets/data/comments.json)
INSERT INTO comments (id, project_id, author_id, content, created_at) VALUES
  ('c1', 'p1', 'u2', 'Gostei da organização das telas. Vai adicionar filtro por status?', '2026-09-02 14:30:00'),
  ('c2', 'p1', 'u3', 'Ótima ideia para a disciplina. O catálogo público ficou bem claro.', '2026-09-03 09:15:00'),
  ('c3', 'p2', 'u1', 'A documentação da API está muito completa. Parabéns!', '2026-08-21 18:05:00'),
  ('c4', 'p3', 'u1', 'O suporte a markdown ficou excelente.', '2026-07-30 11:40:00'),
  ('c5', 'p5', 'u3', 'Boa escolha usar ncurses. Pretende portar para WebAssembly?', '2026-06-11 20:20:00');
