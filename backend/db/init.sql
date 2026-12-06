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

-- Additional demo projects (idempotent seed; safe to run repeatedly)
INSERT IGNORE INTO projects (id, name, description, status, owner_id) VALUES
  ('p7', 'FinTrack Mobile', 'Aplicativo mobile para controle de despesas pessoais, com metas mensais, categorias e relatórios simples.', 'inDevelopment', 'u1'),
  ('p8', 'DevOps Toolkit', 'Conjunto de scripts e pipelines reutilizáveis para automatizar builds, testes e deploys de pequenos serviços.', 'completed', 'u2'),
  ('p9', 'AgroSense IoT', 'Estação de monitoramento agrícola com sensores de umidade e temperatura conectados por MQTT.', 'inDevelopment', 'u3'),
  ('p10', 'StudyBuddy', 'Plataforma de flashcards com repetição espaçada para apoiar estudos em grupo.', 'planning', 'u1'),
  ('p11', 'Rust Notes CLI', 'Ferramenta de linha de comando para criar, buscar e organizar notas em markdown diretamente no terminal.', 'completed', 'u2'),
  ('p12', 'Sabor Local', 'Guia colaborativo de restaurantes locais com mapa, avaliações e filtros por tipo de culinária.', 'inDevelopment', 'u3'),
  ('p13', 'API Gateway Lab', 'Laboratório para experimentar roteamento, autenticação e limite de requisições em um gateway de APIs.', 'paused', 'u1'),
  ('p14', 'Pixel Racer', 'Jogo 2D de corrida com pistas procedurais, placar local e controles para teclado.', 'inDevelopment', 'u2'),
  ('p15', 'HealthTrack', 'Aplicativo para acompanhar consultas, exames e lembretes de saúde com histórico de medições.', 'completed', 'u3'),
  ('p16', 'OpenData Explorer', 'Explorador de conjuntos de dados públicos com busca, filtros e visualizações comparativas.', 'planning', 'u1'),
  ('p17', 'Chatbot Acadêmico', 'Assistente conversacional para tirar dúvidas sobre calendário, disciplinas e serviços da universidade.', 'paused', 'u2'),
  ('p18', 'EcoRoute', 'Sistema de otimização de rotas de coleta seletiva com cálculo de menor trajeto e horários.', 'inDevelopment', 'u3'),
  ('p19', 'Portfólio 3D', 'Portfólio interativo com cenas tridimensionais para apresentar projetos e experimentos visuais.', 'completed', 'u1'),
  ('p20', 'Library Manager', 'Sistema de gestão de biblioteca com cadastro de livros, empréstimos e reservas.', 'completed', 'u2'),
  ('p21', 'WeatherNow', 'Aplicativo de previsão do tempo com alertas, favoritos e visualização por localização.', 'planning', 'u3'),
  ('p22', 'Data Pipeline Lab', 'Pipeline de dados para ingestão, transformação e análise de métricas acadêmicas.', 'inDevelopment', 'u1'),
  ('p23', 'Game Jam Toolkit', 'Biblioteca de utilitários para prototipagem rápida de jogos durante game jams.', 'paused', 'u2'),
  ('p24', 'Acessibilidade Web', 'Kit de componentes acessíveis com testes automatizados e documentação de boas práticas.', 'completed', 'u3');

INSERT IGNORE INTO project_languages (project_id, language) VALUES
  ('p7', 'Dart'),
  ('p8', 'Python'),
  ('p8', 'Shell'),
  ('p9', 'C++'),
  ('p9', 'Python'),
  ('p10', 'TypeScript'),
  ('p10', 'CSS'),
  ('p11', 'Rust'),
  ('p12', 'JavaScript'),
  ('p12', 'HTML'),
  ('p12', 'CSS'),
  ('p13', 'Go'),
  ('p14', 'C#'),
  ('p15', 'Java'),
  ('p15', 'Kotlin'),
  ('p16', 'Python'),
  ('p16', 'JavaScript'),
  ('p17', 'Python'),
  ('p18', 'Java'),
  ('p19', 'JavaScript'),
  ('p19', 'GLSL'),
  ('p20', 'PHP'),
  ('p21', 'Swift'),
  ('p22', 'Python'),
  ('p23', 'C++'),
  ('p24', 'JavaScript'),
  ('p24', 'HTML'),
  ('p24', 'CSS');

INSERT IGNORE INTO project_technologies (project_id, technology) VALUES
  ('p7', 'Flutter'),
  ('p7', 'SQLite'),
  ('p7', 'Provider'),
  ('p8', 'Docker'),
  ('p8', 'Kubernetes'),
  ('p8', 'GitHub Actions'),
  ('p9', 'ESP32'),
  ('p9', 'MQTT'),
  ('p9', 'InfluxDB'),
  ('p10', 'React'),
  ('p10', 'Vite'),
  ('p10', 'Firebase'),
  ('p11', 'Clap'),
  ('p11', 'SQLite'),
  ('p12', 'Vue.js'),
  ('p12', 'Leaflet'),
  ('p12', 'Node.js'),
  ('p13', 'Docker'),
  ('p13', 'Redis'),
  ('p13', 'JWT'),
  ('p14', 'Unity'),
  ('p14', 'Blender'),
  ('p15', 'Spring Boot'),
  ('p15', 'PostgreSQL'),
  ('p15', 'Android Studio'),
  ('p16', 'FastAPI'),
  ('p16', 'React'),
  ('p16', 'PostgreSQL'),
  ('p17', 'Flask'),
  ('p17', 'NLTK'),
  ('p17', 'scikit-learn'),
  ('p18', 'Spring Boot'),
  ('p18', 'Neo4j'),
  ('p18', 'GraphHopper'),
  ('p19', 'Three.js'),
  ('p19', 'WebGL'),
  ('p19', 'Vite'),
  ('p20', 'Laravel'),
  ('p20', 'MySQL'),
  ('p20', 'Blade'),
  ('p21', 'SwiftUI'),
  ('p21', 'CoreLocation'),
  ('p21', 'OpenWeather API'),
  ('p22', 'Apache Airflow'),
  ('p22', 'Apache Spark'),
  ('p22', 'PostgreSQL'),
  ('p23', 'SDL2'),
  ('p23', 'CMake'),
  ('p23', 'Aseprite'),
  ('p24', 'React'),
  ('p24', 'Axe'),
  ('p24', 'Storybook');
