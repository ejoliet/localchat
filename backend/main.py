"""FastAPI application entry point."""

from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.responses import JSONResponse

from backend.config import Config


@asynccontextmanager
async def lifespan(app: FastAPI):  # type: ignore[no-untyped-def]
    """Application lifespan: startup and shutdown hooks.

    TODO: Phase 1 — Initialize DB and load embedding model
    TODO: Phase 2 — Load LLM adapter
    """
    # Startup
    config = Config()
    print(f"Starting LocalChat with config: {config}")

    yield

    # Shutdown
    print("Shutting down LocalChat")


app = FastAPI(
    title="LocalChat",
    description="Local-first intranet RAG chatbot",
    version="0.1.0",
    lifespan=lifespan,
)


@app.get("/health")
async def health() -> JSONResponse:
    """Health check endpoint."""
    return JSONResponse({"status": "ok"})


@app.get("/")
async def root() -> dict[str, str]:
    """Root endpoint redirects to /chat."""
    return {"message": "LocalChat — see /chat or /admin"}
