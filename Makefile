.PHONY: help install dev up down logs test test-unit test-int lint coverage clean

help:
	@echo "LocalChat — Local-first intranet RAG chatbot"
	@echo ""
	@echo "Setup:"
	@echo "  make install      Install dependencies in venv (macOS + venv)"
	@echo "  make dev          Install dev + pre-commit hooks"
	@echo ""
	@echo "Docker:"
	@echo "  make up           Start docker-compose (dev: hot reload)"
	@echo "  make up-prod      Start docker-compose (prod: no hot reload)"
	@echo "  make down         Stop docker-compose"
	@echo "  make logs         Tail logs"
	@echo ""
	@echo "Testing:"
	@echo "  make test         Run all tests (unit + integration)"
	@echo "  make test-unit    Run unit tests only (no network, no LLM)"
	@echo "  make test-int     Run integration tests (requires running stack)"
	@echo "  make coverage     Generate coverage report (htmlcov/)"
	@echo ""
	@echo "Linting:"
	@echo "  make lint         Run ruff + mypy"
	@echo "  make lint-fix     Auto-fix linting issues"
	@echo ""
	@echo "Cleanup:"
	@echo "  make clean        Remove venv, build artifacts, .pyc files"

install:
	@echo "Creating venv..."
	python3.12 -m venv venv
	. venv/bin/activate && pip install --upgrade pip setuptools wheel
	. venv/bin/activate && pip install -e .[dev]
	@echo ""
	@echo "✓ venv created at ./venv"
	@echo "✓ Dependencies installed"
	@echo ""
	@echo "To activate: source venv/bin/activate"

dev: install
	@echo "Installing pre-commit..."
	. venv/bin/activate && pip install pre-commit
	. venv/bin/activate && pre-commit install
	@echo "✓ pre-commit hooks installed"

up:
	docker compose -f docker-compose.yml -f docker-compose.override.yml up --build -d
	@echo ""
	@echo "✓ Stack started (dev mode with hot reload)"
	@echo "  Backend:  http://localhost:8000"
	@echo "  Docs:     http://localhost:8000/docs"
	@echo "  Chat:     http://localhost/chat"
	@echo "  Admin:    http://localhost/admin"

up-prod:
	docker compose -f docker-compose.yml up --build -d
	@echo ""
	@echo "✓ Stack started (prod mode)"
	@echo "  Chat:     http://localhost/chat"
	@echo "  Admin:    http://localhost/admin"

down:
	docker compose down
	@echo "✓ Stack stopped"

logs:
	docker compose logs -f --tail=100

test:
	. venv/bin/activate && python -m pytest tests/ -v

test-unit:
	. venv/bin/activate && python -m pytest tests/ -v -m unit

test-int:
	. venv/bin/activate && python -m pytest tests/ -v -m integration

coverage:
	. venv/bin/activate && python -m pytest tests/ --cov=backend --cov-report=html --cov-report=term-missing
	@echo ""
	@echo "✓ Coverage report generated at htmlcov/index.html"

lint:
	. venv/bin/activate && python -m ruff check backend tests
	. venv/bin/activate && python -m mypy backend
	@echo ""
	@echo "✓ Linting passed"

lint-fix:
	. venv/bin/activate && python -m ruff check --fix backend tests
	. venv/bin/activate && python -m ruff format backend tests

clean:
	rm -rf venv build dist *.egg-info htmlcov .pytest_cache .mypy_cache .ruff_cache
	find . -type d -name __pycache__ -exec rm -rf {} + 2>/dev/null || true
	find . -type f -name "*.pyc" -delete
	@echo "✓ Cleaned up"
