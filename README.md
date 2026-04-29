# localchat

> Local-first intranet RAG chatbot — no API key, no cloud. Admins curate a knowledge base from web pages and GitHub repos; the chat responds like a knowledgeable librarian and always cites its sources.

![CI](https://github.com/ejoliet/localchat/actions/workflows/ci.yml/badge.svg)
![Python](https://img.shields.io/badge/python-3.11+-blue)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

-----

## Purpose

**Problem**: Teams need a private, citable knowledge assistant over a curated corpus (e.g., all Roman Space Telescope documentation) — without sending queries or documents to a cloud provider.

**Solution**: A fully self-hosted RAG (Retrieval-Augmented Generation) chatbot. Admins submit web URLs or GitHub repos; an ingestion pipeline fetches, chunks, embeds, and indexes them into a local vector store. Chat queries retrieve relevant chunks, feed them to a local LLM, and the response always includes cited source references. Users may also submit source suggestions; admins approve, edit, or reject them before ingestion.

**Scope**: Intranet deployment. One Docker Compose stack. LLM runtime is pluggable (Ollama / llama.cpp / LM Studio). Vector store is SQLite + sqlite-vec (upgrade path to Chroma/Qdrant documented). Chat users are anonymous; one admin account manages everything.

-----

## Architecture

```
Intranet
┌────────────────────────────────────────────────────────────────────┐
│  Docker Compose Stack                                              │
│                                                                    │
│  ┌──────────┐   ┌──────────────────────────────────────────────┐  │
│  │  nginx   │──►│  backend (FastAPI)                           │  │
│  │  :80     │   │                                              │  │
│  └──────────┘   │  ┌─────────────┐   ┌──────────────────────┐ │  │
│                 │  │ routes/     │   │ ingestion/           │ │  │
│                 │  │  chat.py    │   │  fetcher.py  (HTTP)  │ │  │
│                 │  │  admin.py   │   │  github.py   (API)   │ │  │
│                 │  │  sources.py │   │  chunker.py          │ │  │
│                 │  └──────┬──────┘   │  embedder.py         │ │  │
│                 │         │          │  indexer.py          │ │  │
│                 │  ┌──────▼──────┐   └──────────┬───────────┘ │  │
│                 │  │  rag/       │              │             │  │
│                 │  │  retriever  │◄─────────────┘             │  │
│                 │  │  prompt     │                            │  │
│                 │  └──────┬──────┘                            │  │
│                 │         │                                   │  │
│                 │  ┌──────▼──────┐   ┌──────────────────────┐ │  │
│                 │  │ llm/        │   │ SQLite DB            │ │  │
│                 │  │  adapter    │──►│  + sqlite-vec        │ │  │
│                 │  │  registry   │   │  (chunks, embeddings,│ │  │
│                 │  └─────────────┘   │   sources, queue,    │ │  │
│                 │                   │   messages)          │ │  │
│                 └───────────────────┴──────────────────────┘  │  │
│                                                                    │
│  ┌─────────────────────────────────────────────┐                  │
│  │ frontend (static, served by nginx)          │                  │
│  │  /chat   — anonymous                        │                  │
│  │  /admin  — JWT-protected                    │                  │
│  └─────────────────────────────────────────────┘                  │
└────────────────────────────────────────────────────────────────────┘
                    │ HTTP/GitHub API
              ┌─────▼──────────────┐
              │  External sources  │
              │  (web, GitHub)     │
              └────────────────────┘
```

**Data flow — ingestion**:

```
Admin submits URL/repo
  → ingestion/fetcher.py or github.py   (fetch raw content)
  → ingestion/chunker.py                (split into chunks ~512 tokens)
  → ingestion/embedder.py               (local embedding model → float vectors)
  → ingestion/indexer.py                (upsert into sqlite-vec)
  → source marked "indexed" in DB
```

**Data flow — chat**:

```
User message
  → rag/retriever.py    (embed query → sqlite-vec ANN search → top-K chunks)
  → rag/prompt.py       (build system prompt: librarian persona + chunks + citations)
  → llm/adapter.py      (stream tokens from local LLM runtime)
  → SSE response with inline [Source N] markers + references block
```

**Data flow — user source submission**:

```
User submits URL/repo suggestion
  → stored in source_queue table (status: "pending")
  → admin reviews in /admin panel → approve / edit / reject
  → approved → ingestion pipeline runs
```

-----

## Repository Layout

```
localchat/
├── backend/
│   ├── main.py                    # FastAPI app, lifespan hooks
│   ├── config.py                  # All env vars (pydantic-settings)
│   ├── db.py                      # SQLAlchemy async + sqlite-vec setup
│   ├── models.py                  # SQLAlchemy ORM + Pydantic schemas
│   ├── auth.py                    # JWT, bcrypt, admin-only dependency
│   ├── ingestion/
│   │   ├── __init__.py
│   │   ├── fetcher.py             # HTTP fetch → raw text (web pages)
│   │   ├── github.py              # GitHub API → repo file tree + content
│   │   ├── chunker.py             # Text → overlapping chunks (~512 tokens)
│   │   ├── embedder.py            # Chunks → float vectors (local model)
│   │   └── indexer.py             # Upsert chunks+vectors into sqlite-vec
│   ├── rag/
│   │   ├── __init__.py
│   │   ├── retriever.py           # Query → ANN search → top-K chunks
│   │   └── prompt.py              # Librarian system prompt + citation builder
│   ├── llm/
│   │   ├── __init__.py
│   │   ├── adapter.py             # BaseLLMAdapter ABC
│   │   ├── registry.py            # load_adapter(runtime, base_url) factory
│   │   ├── ollama.py              # Ollama adapter
│   │   ├── llamacpp.py            # llama.cpp adapter
│   │   └── lmstudio.py            # LM Studio adapter
│   └── routes/
│       ├── chat.py                # POST /api/chat (SSE, RAG-powered)
│       ├── admin.py               # /api/admin/* (JWT-protected)
│       └── sources.py             # /api/sources/submit (anonymous submission)
├── frontend/
│   ├── chat/
│   │   └── index.html             # Chat UI: message thread + source references panel
│   └── admin/
│       └── index.html             # Admin panel: sources, queue, LLM settings
├── nginx/
│   └── default.conf
├── data/                          # Mounted volume: localchat.db + raw fetched files
├── tests/
│   ├── conftest.py
│   ├── test_ingestion.py          # fetcher, chunker, embedder, indexer
│   ├── test_rag.py                # retriever, prompt builder
│   ├── test_chat.py               # SSE endpoint, citation format
│   ├── test_admin.py              # auth, source CRUD, queue workflow
│   └── test_llm_adapter.py        # all 3 adapters (mocked HTTP)
├── docker-compose.yml
├── docker-compose.override.yml    # dev: hot reload, exposed ports
├── Dockerfile.backend
├── Makefile
├── pyproject.toml
├── .env.example
└── README.md
```

-----

## Prerequisites

|Requirement   |Version|Notes                                 |
|--------------|-------|--------------------------------------|
|Docker        |24+    |With Compose plugin                   |
|Docker Compose|v2.20+ |                                      |
|LLM runtime   |Any    |Ollama / llama.cpp / LM Studio on host|
|Host RAM      |≥ 8 GB |More for larger models                |
|Disk          |≥ 5 GB |Model weights + vector DB             |

**LLM runtimes (choose one)**:

|Runtime  |Install                               |Default port|
|---------|--------------------------------------|------------|
|Ollama   |https://ollama.com                    |`11434`     |
|llama.cpp|https://github.com/ggerganov/llama.cpp|`8080`      |
|LM Studio|https://lmstudio.ai                   |`1234`      |

**Embedding model** (runs inside the backend container — no separate service):

Default: `sentence-transformers/all-MiniLM-L6-v2` (90 MB, CPU-friendly).
Override with `EMBED_MODEL` env var — any `sentence-transformers` compatible model.

-----

## Quick Start

```bash
# 1. Clone
git clone https://github.com/ejoliet/localchat.git
cd localchat

# 2. Configure
cp .env.example .env
# Required: ADMIN_PASSWORD, JWT_SECRET, LLM_RUNTIME, LLM_BASE_URL, LLM_MODEL

# 3. Start LLM runtime (example: Ollama)
ollama pull mistral
ollama serve

# 4. Start the stack
make up
# nginx at http://localhost

# 5. Open browser
# Chat:  http://localhost/chat
# Admin: http://localhost/admin

# 6. Add your first knowledge source (admin panel)
# → Sources → Add → paste a URL or GitHub repo → Submit → Index
# → Try asking about it in /chat
```

-----

## Configuration Reference

|Variable            |Type   |Default                            |Required|Description                                      |
|--------------------|-------|-----------------------------------|--------|-------------------------------------------------|
|`ADMIN_USERNAME`    |`str`  |`admin`                            |        |Admin login username                             |
|`ADMIN_PASSWORD`    |`str`  |—                                  |✅       |Admin password (bcrypt-hashed at startup)        |
|`JWT_SECRET`        |`str`  |—                                  |✅       |JWT signing secret                               |
|`JWT_EXPIRE_MINUTES`|`int`  |`60`                               |        |Admin session duration                           |
|`LLM_RUNTIME`       |`str`  |`ollama`                           |✅       |`ollama` | `llamacpp` | `lmstudio`               |
|`LLM_BASE_URL`      |`str`  |`http://host.docker.internal:11434`|✅       |LLM runtime HTTP base URL                        |
|`LLM_MODEL`         |`str`  |`mistral`                          |✅       |Model name as known to runtime                   |
|`LLM_TIMEOUT`       |`int`  |`120`                              |        |Request timeout seconds                          |
|`EMBED_MODEL`       |`str`  |`all-MiniLM-L6-v2`                 |        |sentence-transformers model name                 |
|`EMBED_BATCH_SIZE`  |`int`  |`32`                               |        |Chunks per embedding batch                       |
|`CHUNK_SIZE`        |`int`  |`512`                              |        |Target chunk size in tokens                      |
|`CHUNK_OVERLAP`     |`int`  |`64`                               |        |Overlap between adjacent chunks                  |
|`RAG_TOP_K`         |`int`  |`5`                                |        |Chunks retrieved per query                       |
|`RAG_MIN_SCORE`     |`float`|`0.35`                             |        |Minimum cosine similarity threshold              |
|`GITHUB_TOKEN`      |`str`  |—                                  |        |GitHub PAT for private repos / higher rate limits|
|`DB_PATH`           |`str`  |`/data/localchat.db`               |        |SQLite file path inside container                |
|`MAX_FETCH_SIZE_MB` |`int`  |`10`                               |        |Max raw document size per fetch                  |
|`LOG_LEVEL`         |`str`  |`INFO`                             |        |DEBUG, INFO, WARNING, ERROR                      |

-----

## API / Interface Contract

### Chat (anonymous)

```
POST /api/chat
Content-Type: application/json

{
  "message":    "string",
  "session_id": "string (uuid)"
}

→ text/event-stream (SSE)
data: {"token": "According to the "}
data: {"token": "Roman WFI instrument guide [Source 1], "}
data: {"token": "the field of view is 0.28 deg²."}
data: {"type": "references", "sources": [
        {"n": 1, "title": "Roman WFI Instrument Guide",
         "url": "https://roman.gsfc.nasa.gov/...", "chunk_id": 42}
      ]}
data: [DONE]
```

> 💡 The `references` event is always the second-to-last event before `[DONE]`. The client renders it as a collapsible “Sources” panel below the response.

### User Source Submission (anonymous)

```
POST /api/sources/submit
{
  "type":        "url" | "github",
  "value":       "https://... or owner/repo",
  "description": "string (optional, shown to admin)"
}
→ { "id": 7, "status": "pending", "message": "Submitted for admin review." }
```

### Admin — Auth

```
POST /api/admin/login
{ "username": "string", "password": "string" }
→ { "access_token": "string", "token_type": "bearer" }

POST /api/admin/logout
Authorization: Bearer <token>
→ 204
```

### Admin — Source Management

```
GET    /api/admin/sources
→ [{ "id", "type", "value", "title", "status", "chunk_count", "created_at", "indexed_at" }]

POST   /api/admin/sources
Authorization: Bearer <token>
{ "type": "url"|"github", "value": "string", "description": "string" }
→ { "id": 3, "status": "fetching" }   # ingestion runs async

DELETE /api/admin/sources/{id}
→ 204   # also removes all chunks/vectors for this source

POST   /api/admin/sources/{id}/reindex
→ { "status": "reindexing" }
```

### Admin — Source Approval Queue

```
GET  /api/admin/queue
→ [{ "id", "type", "value", "description", "submitted_at", "status": "pending"|"approved"|"rejected" }]

POST /api/admin/queue/{id}/approve
{ "value": "string (optionally edited by admin)", "description": "string" }
→ { "source_id": 5, "status": "fetching" }   # triggers ingestion

POST /api/admin/queue/{id}/reject
{ "reason": "string (optional, shown to submitter in future)" }
→ 204
```

### Admin — LLM Settings

```
GET /api/admin/llm
→ { "runtime": "ollama", "model": "mistral", "base_url": "...", "status": "ok"|"unreachable" }

PUT /api/admin/llm
Authorization: Bearer <token>
{ "runtime": "string", "base_url": "string", "model": "string" }
→ { "runtime": "...", "status": "ok" }
```

### Admin — Stats

```
GET /api/admin/stats
→ {
    "sources":       { "total": 12, "indexed": 10, "pending": 2 },
    "chunks":        { "total": 4821 },
    "queue":         { "pending": 3, "approved": 41, "rejected": 2 },
    "llm":           { "runtime": "ollama", "model": "mistral", "status": "ok" }
  }
```

-----

## LLM Adapter Interface

```python
# backend/llm/adapter.py
from abc import ABC, abstractmethod
from typing import AsyncIterator

class BaseLLMAdapter(ABC):

    @abstractmethod
    async def stream(
        self,
        messages: list[dict],   # [{"role": "system"|"user"|"assistant", "content": str}]
        model: str,
    ) -> AsyncIterator[str]:
        """Yield tokens as they arrive."""
        ...

    @abstractmethod
    async def health(self) -> bool:
        """True if runtime reachable and model loaded."""
        ...
```

Adding a 4th runtime = one new file in `backend/llm/` + one line in `registry.py`. No other changes.

-----

## RAG Prompt Contract

The librarian system prompt is assembled by `rag/prompt.py` and must include:

```
You are a knowledgeable, professional librarian and custodian of information.
You answer questions clearly and accurately based only on the provided sources.
You always cite your sources inline using [Source N] notation.
You do not speculate beyond the provided context.
If the answer is not found in the sources, say so explicitly.
Tone: professional, precise, helpful.

--- Sources ---
[Source 1] <title> (<url>)
<chunk text>

[Source 2] <title> (<url>)
<chunk text>
...
```

The `references` SSE event maps source numbers to full metadata for client rendering.

-----

## Data Model

```python
# backend/models.py

class AdminUser(Base):
    __tablename__ = "admin_users"
    id            = Column(Integer, primary_key=True)
    username      = Column(String, unique=True, nullable=False)
    password_hash = Column(String, nullable=False)

class KnowledgeSource(Base):
    __tablename__ = "knowledge_sources"
    id          = Column(Integer, primary_key=True)
    type        = Column(String, nullable=False)   # "url" | "github"
    value       = Column(String, nullable=False)   # URL or "owner/repo"
    title       = Column(String)                   # fetched page/repo title
    description = Column(Text)
    status      = Column(String, default="pending")
    # "pending" | "fetching" | "indexed" | "failed"
    chunk_count = Column(Integer, default=0)
    created_at  = Column(DateTime, default=datetime.utcnow)
    indexed_at  = Column(DateTime, nullable=True)

class Chunk(Base):
    __tablename__ = "chunks"
    id        = Column(Integer, primary_key=True)
    source_id = Column(Integer, ForeignKey("knowledge_sources.id"), nullable=False)
    text      = Column(Text, nullable=False)
    token_count = Column(Integer)
    created_at  = Column(DateTime, default=datetime.utcnow)
    # embedding stored in sqlite-vec virtual table (see db.py)

class SourceQueue(Base):
    __tablename__ = "source_queue"
    id           = Column(Integer, primary_key=True)
    type         = Column(String, nullable=False)
    value        = Column(String, nullable=False)
    description  = Column(Text)
    status       = Column(String, default="pending")
    # "pending" | "approved" | "rejected"
    submitted_at = Column(DateTime, default=datetime.utcnow)
    reviewed_at  = Column(DateTime, nullable=True)
    reject_reason= Column(Text, nullable=True)

class ChatMessage(Base):
    __tablename__ = "chat_messages"
    id         = Column(Integer, primary_key=True)
    session_id = Column(String, nullable=False, index=True)
    role       = Column(String, nullable=False)   # "user" | "assistant"
    content    = Column(Text, nullable=False)
    created_at = Column(DateTime, default=datetime.utcnow)
```

**sqlite-vec virtual table** (created in `db.py` at startup):

```sql
CREATE VIRTUAL TABLE IF NOT EXISTS chunk_vectors
USING vec0(
    chunk_id INTEGER PRIMARY KEY,
    embedding FLOAT[384]   -- dimension matches EMBED_MODEL output
);
```

-----

## Ingestion Pipeline

### Web URL (`ingestion/fetcher.py`)

```python
async def fetch_url(url: str, max_mb: int) -> FetchResult:
    """
    GET url → extract text via trafilatura (main content only, strips nav/ads).
    Returns FetchResult(title, text, url, fetched_at).
    Raises FetchError on timeout, too-large, or non-text content-type.
    """
```

### GitHub Repo (`ingestion/github.py`)

```python
async def fetch_github_repo(
    owner_repo: str,          # "owner/repo" or full URL
    github_token: str | None,
    extensions: list[str] = [".md", ".rst", ".txt", ".py"],
    max_files: int = 200,
) -> list[FetchResult]:
    """
    Uses GitHub Contents API to walk repo tree.
    Fetches files matching extensions up to max_files.
    Returns one FetchResult per file (title = path, url = html_url).
    Raises GitHubError on 404, rate limit, or auth failure.
    """
```

### Chunker (`ingestion/chunker.py`)

```python
def chunk_text(
    text: str,
    chunk_size: int = 512,    # tokens
    overlap: int = 64,
) -> list[str]:
    """
    Split text into overlapping chunks.
    Prefer splitting at paragraph/sentence boundaries.
    """
```

### Embedder (`ingestion/embedder.py`)

```python
def embed_chunks(
    chunks: list[str],
    model_name: str,
    batch_size: int = 32,
) -> list[list[float]]:
    """
    Returns float vectors using sentence-transformers.
    Model loaded once at startup and cached in memory.
    """
```

-----

## Error Handling

|Error Class          |When                                  |HTTP   |Retry?              |
|---------------------|--------------------------------------|-------|--------------------|
|`ConfigError`        |Missing required env var at startup   |— crash|No                  |
|`LLMUnavailableError`|LLM runtime unreachable               |503    |Admin fix           |
|`FetchError`         |URL unreachable / too large / non-text|422    |Retry with fixed URL|
|`GitHubError`        |404 / rate limit / auth failure       |422    |Fix token or repo   |
|`EmbedError`         |Embedding model load failure          |500    |Container restart   |
|`AuthError`          |Bad credentials / expired JWT         |401    |No                  |
|`ValidationError`    |Invalid request body                  |422    |No                  |

All errors: `{"error": "message", "code": "ERROR_CLASS"}` + structured stdout log.

-----

## Testing

```bash
make test          # All
make test-unit     # No network, no LLM, no embedding
make test-int      # Requires running stack
make lint          # ruff + mypy
make coverage      # htmlcov/
```

|Suite                |Covers                                                   |Key fixtures                    |
|---------------------|---------------------------------------------------------|--------------------------------|
|`test_ingestion.py`  |fetch, chunk, embed, index (mocked HTTP + model)         |`mock_fetcher`, `tmp_db`        |
|`test_rag.py`        |retriever ANN search, prompt assembly, citation numbering|`populated_db`                  |
|`test_chat.py`       |SSE stream, citation SSE event, RAG_MIN_SCORE filtering  |`mock_adapter`, `mock_retriever`|
|`test_admin.py`      |login, source CRUD, queue approve/reject, LLM switch     |`admin_client`, `tmp_db`        |
|`test_llm_adapter.py`|all 3 adapters, health check, stream cancel              |`httpx` mock                    |


> ⚠️ Tests must not call real LLM runtimes, real URLs, or real GitHub API.
> Mock all HTTP. Use an in-memory SQLite for DB tests.

-----

## Deployment

### Local dev

```bash
make up       # docker compose up --build -d
make logs     # tail all logs
make down     # stop stack
```

### Production intranet

```bash
# Set ADMIN_PASSWORD, JWT_SECRET, LLM_BASE_URL, GITHUB_TOKEN in .env
make up-prod
```

### Scaling considerations

sqlite-vec is suitable for:

- Up to ~1M chunks (≈ millions of document pages)
- Up to ~50 concurrent chat users on modern hardware
- Single-writer ingestion pipeline

If you exceed these limits, see **Non-Goals** for the Chroma/Qdrant upgrade path.

> ⚠️ `./data` volume holds the SQLite DB + fetched files. Back up before updates.
> ⚠️ Do not expose port 80 to the public internet — no rate limiting, no TLS in v1.

-----

## Observability

|Signal      |Where                          |Watch for                                       |
|------------|-------------------------------|------------------------------------------------|
|App logs    |`docker compose logs backend`  |`LLMUnavailableError`, `FetchError`, slow RAG   |
|LLM health  |`GET /api/admin/llm` → `status`|`"unreachable"`                                 |
|Index stats |`GET /api/admin/stats`         |`chunks.total` growth, `sources.pending` backlog|
|Nginx access|`docker compose logs nginx`    |5xx rate                                        |

-----

## Non-Goals (v1)

- **TLS / HTTPS** — LAN only; add a reverse proxy with cert for internet exposure
- **Multiple admin users** — single admin account; RBAC deferred to v2
- **SSO / federated OAuth** — admin login is username+password; SSO interface designed in `auth.py` for v2 drop-in
- **Scheduled re-ingestion** — sources are re-indexed only on admin request; cron/webhook deferred to v2
- **PDF / DOCX ingestion** — plain text, Markdown, RST, and `.py` only in v1; binary formats deferred to v2
- **Vector store swap** — sqlite-vec is the only backend; Chroma/Qdrant adapter pattern documented for v2 (mirrors LLM adapter ABC)
- **GPU passthrough in Docker** — LLM runtime runs on host; container calls its HTTP API only
- **Chat history per user** — session-scoped only; no user identity in v1
- **Submitter notifications** — user gets no feedback on queue decision in v1

-----

## Open Questions

- [ ] **Q1**: GitHub ingestion — crawl entire default branch, or let admin specify a subdirectory / branch? — owner: ejoliet, due: before Phase 3
- [ ] **Q2**: Should rejected queue submissions be shown to the submitting browser session (requires session tracking), or silently dropped? — owner: ejoliet, due: before Phase 5
- [ ] **Q3**: Embedding dimension — confirm `all-MiniLM-L6-v2` output is 384 floats before creating the sqlite-vec virtual table schema. — owner: ejoliet, due: Phase 1

-----

## Agent Build Instructions

> This section is the authoritative build specification.
> Implement end-to-end using only this README. All unresolved decisions are in Open Questions.

### Build Order

|Phase|Deliverable                                                                                           |Done when                                                                   |
|-----|------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------------|
|0    |Scaffold: `pyproject.toml`, `Makefile`, `Dockerfile.backend`, `docker-compose.yml`, `.env.example`, CI|`make lint` passes; `docker compose build` succeeds                         |
|1    |`backend/models.py` + `backend/db.py` + sqlite-vec init + Alembic migrations                          |`test_admin.py` schema tests pass; `chunk_vectors` virtual table created    |
|2    |`backend/llm/` — ABC + all 3 adapters + registry                                                      |`test_llm_adapter.py` passes with mocked HTTP                               |
|3    |`backend/ingestion/` — fetcher + github + chunker + embedder + indexer                                |`test_ingestion.py` passes with mocked HTTP and model                       |
|4    |`backend/rag/` — retriever + prompt builder                                                           |`test_rag.py` passes; citations numbered correctly                          |
|5    |`backend/routes/chat.py` — SSE with RAG + references event                                            |`test_chat.py` passes; curl SSE shows `[Source N]` inline + references block|
|6    |`backend/auth.py` + `backend/routes/admin.py` + `backend/routes/sources.py`                           |`test_admin.py` passes; queue approve/reject workflow complete              |
|7    |`frontend/chat/index.html` — chat UI with sources panel                                               |Full chat + citation rendering in browser                                   |
|8    |`frontend/admin/index.html` — admin panel: sources, queue, LLM, stats                                 |All admin workflows functional in browser                                   |
|9    |`nginx/default.conf` + final Compose wiring                                                           |`http://localhost/chat` and `/admin` reachable; `/api/*` proxied            |

### File Map

|File                           |Purpose                    |Key symbols                                                                                                                                                        |
|-------------------------------|---------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------|
|`backend/main.py`              |FastAPI app + lifespan     |`app`, `lifespan` (loads adapter + embed model)                                                                                                                    |
|`backend/config.py`            |Env var settings           |`class Config(BaseSettings)`                                                                                                                                       |
|`backend/db.py`                |DB engine + sqlite-vec init|`async_session`, `get_db`, `init_vec_table()`                                                                                                                      |
|`backend/models.py`            |ORM + Pydantic             |`AdminUser`, `KnowledgeSource`, `Chunk`, `SourceQueue`, `ChatMessage`                                                                                              |
|`backend/auth.py`              |JWT + bcrypt               |`create_token()`, `verify_token()`, `hash_password()`, `require_admin`                                                                                             |
|`backend/llm/adapter.py`       |ABC                        |`BaseLLMAdapter`                                                                                                                                                   |
|`backend/llm/registry.py`      |Factory                    |`load_adapter(runtime, base_url) → BaseLLMAdapter`                                                                                                                 |
|`backend/llm/ollama.py`        |Ollama                     |`OllamaAdapter`                                                                                                                                                    |
|`backend/llm/llamacpp.py`      |llama.cpp                  |`LlamaCppAdapter`                                                                                                                                                  |
|`backend/llm/lmstudio.py`      |LM Studio                  |`LMStudioAdapter`                                                                                                                                                  |
|`backend/ingestion/fetcher.py` |HTTP fetch                 |`fetch_url(url, max_mb) → FetchResult`                                                                                                                             |
|`backend/ingestion/github.py`  |GitHub API                 |`fetch_github_repo(owner_repo, token, ...) → list[FetchResult]`                                                                                                    |
|`backend/ingestion/chunker.py` |Split text                 |`chunk_text(text, chunk_size, overlap) → list[str]`                                                                                                                |
|`backend/ingestion/embedder.py`|Embed                      |`embed_chunks(chunks, model, batch_size) → list[list[float]]`                                                                                                      |
|`backend/ingestion/indexer.py` |Upsert vec                 |`index_source(source_id, fetch_results, db) → int` (returns chunk count)                                                                                           |
|`backend/rag/retriever.py`     |ANN search                 |`retrieve(query_text, top_k, min_score, db) → list[ChunkResult]`                                                                                                   |
|`backend/rag/prompt.py`        |Prompt build               |`build_messages(user_message, chunks, history) → list[dict]`                                                                                                       |
|`backend/routes/chat.py`       |SSE chat                   |`POST /api/chat`                                                                                                                                                   |
|`backend/routes/admin.py`      |Admin CRUD                 |all `/api/admin/*`                                                                                                                                                 |
|`backend/routes/sources.py`    |User submission            |`POST /api/sources/submit`                                                                                                                                         |
|`frontend/chat/index.html`     |Chat UI                    |SSE `EventSource`, sources panel, `session_id` in localStorage                                                                                                     |
|`frontend/admin/index.html`    |Admin UI                   |JWT in memory (not localStorage), all admin endpoints                                                                                                              |
|`nginx/default.conf`           |Proxy                      |`/api` → `backend:8000`; `/chat`, `/admin` → static                                                                                                                |
|`tests/conftest.py`            |Fixtures                   |`client`, `admin_client`, `tmp_db`, `mock_adapter`, `mock_retriever`                                                                                               |
|`tests/test_ingestion.py`      |Pipeline                   |`test_fetch_url`, `test_fetch_github`, `test_chunk`, `test_embed`, `test_index`                                                                                    |
|`tests/test_rag.py`            |RAG                        |`test_retrieve_top_k`, `test_min_score_filter`, `test_prompt_citations`                                                                                            |
|`tests/test_chat.py`           |SSE                        |`test_stream_with_citations`, `test_references_event`, `test_no_results`                                                                                           |
|`tests/test_admin.py`          |Admin                      |`test_login`, `test_source_add`, `test_queue_approve`, `test_queue_reject`, `test_llm_switch`                                                                      |
|`tests/test_llm_adapter.py`    |Adapters                   |`test_ollama_stream`, `test_llamacpp_stream`, `test_lmstudio_stream`, `test_health_unreachable`                                                                    |
|`Makefile`                     |Commands                   |`up`, `down`, `up-prod`, `test`, `test-unit`, `test-int`, `lint`, `logs`, `coverage`                                                                               |
|`docker-compose.yml`           |Prod stack                 |`backend`, `nginx`; `data` volume mounted at `/data`                                                                                                               |
|`docker-compose.override.yml`  |Dev                        |hot reload (`--reload`), exposed `backend:8000`                                                                                                                    |
|`Dockerfile.backend`           |Image                      |multi-stage, `python:3.11-slim`, non-root user, `sentence-transformers` pre-installed                                                                              |
|`pyproject.toml`               |Deps                       |`fastapi`, `sqlalchemy[asyncio]`, `aiosqlite`, `sqlite-vec`, `sentence-transformers`, `trafilatura`, `httpx`, `python-jose`, `passlib[bcrypt]`, `pydantic-settings`|
|`.env.example`                 |Template                   |All vars from Configuration Reference                                                                                                                              |

### Constraints

- Python 3.11+; `mypy --strict` + `ruff` pass with zero warnings
- `BaseLLMAdapter` is the only interface LLM adapters may implement
- Embedding model loaded **once** at startup in `lifespan`; never reloaded per request
- sqlite-vec virtual table schema (`FLOAT[N]`) must match `EMBED_MODEL` output dimension exactly
- Admin JWT stored in memory on client (never `localStorage`); chat `session_id` may use `localStorage`
- All admin routes use `require_admin` dependency — no exceptions
- `ADMIN_PASSWORD` bcrypt-hashed at startup; never logged or stored in plaintext
- Ingestion runs async (background task); routes return immediately with `status: "fetching"`
- SSE stream must cancel cleanly on client disconnect
- Tests must not call real URLs, real GitHub API, or real LLM runtimes
- `./data` volume is the only persistent storage; container image is stateless

### Acceptance Criteria

- [ ] `make test` passes, backend coverage ≥ 80%
- [ ] `make lint` passes (ruff + mypy)
- [ ] `docker compose build` succeeds from clean clone
- [ ] Chat response contains `[Source N]` inline markers and a references SSE event with URL + title
- [ ] Chat response with no matching chunks replies: “I don’t have information on that in my current knowledge base.”
- [ ] Admin can add a URL source, see it transition `pending → fetching → indexed`, and chat immediately reflects new content
- [ ] Admin can approve a user-submitted URL from the queue → ingestion runs
- [ ] Admin can reject a submission with an optional reason
- [ ] Switching LLM runtime via admin panel takes effect without container restart
- [ ] 4th LLM runtime can be added by creating one file in `backend/llm/` + one registry entry
- [ ] All Open Questions resolved or explicitly moved to v2
- [ ] No `TODO` / `FIXME` / `pass` in production code paths

-----

## Next Steps

1. [ ] Resolve Open Questions (Q1 GitHub crawl scope, Q2 rejection visibility, Q3 embedding dim)
1. [ ] Agent: Phase 0 — scaffold, Dockerfile, Compose, CI
1. [ ] Agent: Phase 1 — data model + sqlite-vec init
1. [ ] Agent: Phase 2 — LLM adapter layer
1. [ ] Agent: Phase 3 — ingestion pipeline
1. [ ] Agent: Phase 4 — RAG retriever + prompt builder
1. [ ] Agent: Phase 5 — chat SSE endpoint
1. [ ] Agent: Phase 6 — admin auth + all admin/queue endpoints
1. [ ] Agent: Phase 7 — chat UI with source panel
1. [ ] Agent: Phase 8 — admin panel UI
1. [ ] Agent: Phase 9 — nginx wiring + final Compose
1. [ ] Human: smoke test — ingest Roman Space Telescope docs, verify citations
1. [ ] Human: load test — 50 concurrent chat users, measure p95 latency

-----

## References

- [sqlite-vec](https://github.com/asg017/sqlite-vec) — vector search extension for SQLite
- [sentence-transformers](https://www.sbert.net/) — local embedding models
- [trafilatura](https://trafilatura.readthedocs.io/) — web content extraction
- [GitHub Contents API](https://docs.github.com/en/rest/repos/contents)
- [FastAPI SSE / StreamingResponse](https://fastapi.tiangolo.com/advanced/custom-response/#streamingresponse)
- [Ollama API](https://github.com/ollama/ollama/blob/main/docs/api.md)
- [llama.cpp server](https://github.com/ggerganov/llama.cpp/blob/master/examples/server/README.md)
- [LM Studio local server](https://lmstudio.ai/docs/local-server)
