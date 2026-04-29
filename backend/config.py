"""Configuration management using pydantic-settings."""

from pydantic_settings import BaseSettings


class Config(BaseSettings):
    """Application configuration from environment variables."""

    # FastAPI
    fast_api_host: str = "0.0.0.0"
    fast_api_port: int = 8000
    fast_api_reload: bool = False

    # Admin
    admin_username: str = "admin"
    admin_password: str
    jwt_secret: str
    jwt_expire_minutes: int = 60

    # LLM Runtime
    llm_runtime: str = "ollama"  # ollama, llamacpp, lmstudio
    llm_base_url: str = "http://host.docker.internal:11434"
    llm_model: str = "mistral"
    llm_timeout: int = 120

    # Embedding Model
    embed_model: str = "all-MiniLM-L6-v2"
    embed_batch_size: int = 32

    # Chunking
    chunk_size: int = 512
    chunk_overlap: int = 64

    # RAG
    rag_top_k: int = 5
    rag_min_score: float = 0.35

    # GitHub
    github_token: str = ""

    # Database
    db_path: str = "/data/localchat.db"

    # Fetch
    max_fetch_size_mb: int = 10

    # Logging
    log_level: str = "INFO"

    class Config:  # noqa: D106
        env_file = ".env"
        case_sensitive = False
