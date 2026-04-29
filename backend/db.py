"""Database setup and session management.

Phase 1 TODO:
- Initialize async SQLAlchemy engine with aiosqlite
- Create sqlite-vec virtual table
- Provide get_db() dependency for FastAPI
"""

from typing import AsyncGenerator

from sqlalchemy.ext.asyncio import AsyncSession, create_async_engine
from sqlalchemy.orm import sessionmaker


async def get_db() -> AsyncGenerator[AsyncSession, None]:
    """Get database session for FastAPI dependency.

    TODO: Phase 1 implementation.
    """
    yield
