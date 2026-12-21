import logging
import os
import time
from collections import defaultdict, deque
from contextlib import asynccontextmanager
from threading import Lock

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

from app.auth_utils import validate_security_config
from app.routers import coach, user
from app.services.llm_service import warm_coach_cache

logging.basicConfig(
    level=os.environ.get("LOG_LEVEL", "INFO").upper(),
    format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
)
logger = logging.getLogger(__name__)


class _RateLimitMiddleware(BaseHTTPMiddleware):
    """Lightweight sliding-window per-IP rate limiter for auth and LLM endpoints."""

    def __init__(self, app):
        super().__init__(app)
        self._enabled = os.environ.get("RATE_LIMIT_ENABLED", "true").strip().lower() != "false"
        self._auth_limit = int(os.environ.get("RATE_LIMIT_AUTH_PER_MIN", "30"))
        self._coach_limit = int(os.environ.get("RATE_LIMIT_COACH_PER_MIN", "45"))
        self._default_limit = int(os.environ.get("RATE_LIMIT_DEFAULT_PER_MIN", "120"))
        self._buckets: dict[str, deque[float]] = defaultdict(deque)
        self._lock = Lock()

    def _bucket_and_limit(self, path: str) -> tuple[str, int]:
        if path.startswith("/user/"):
            return "auth", self._auth_limit
        if path.startswith("/coach/"):
            return "coach", self._coach_limit
        return "default", self._default_limit

    async def dispatch(self, request: Request, call_next):
        if not self._enabled or request.url.path == "/":
            return await call_next(request)

        forwarded = request.headers.get("x-forwarded-for", "").split(",")[0].strip()
        client_ip = forwarded or (request.client.host if request.client else "unknown")
        group, limit = self._bucket_and_limit(request.url.path)
        key = f"{client_ip}:{group}"
        now = time.monotonic()
        cutoff = now - 60.0

        with self._lock:
            q = self._buckets[key]
            while q and q[0] < cutoff:
                q.popleft()
            if len(q) >= limit:
                retry_after = max(1, int(60.0 - (now - q[0])))
                return JSONResponse(
                    status_code=429,
                    content={"detail": "Too many requests. Please slow down and try again."},
                    headers={"Retry-After": str(retry_after)},
                )
            q.append(now)

        return await call_next(request)


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Application startup/shutdown lifecycle."""
    validate_security_config()
    logger.info("FitCheck API starting up (Neon Lakebase Postgres + NullPool)")
    await warm_coach_cache()  # chat requests keep it fresh from here on
    yield
    logger.info("FitCheck API shutting down")


app = FastAPI(
    title="FitCheck API",
    description=(
        "Central backend for the FitCheck app. "
        "Handles authentication (local + Google OAuth), BMR/Nutrition calculations, "
        "workout plan generation, and LLM chat integration.\n\n"
        "**Architectural Boundary**: the Flutter frontend handles only "
        "UI, local camera/CV processing, and SQLite caching. "
        "All heavy logic lives here.\n\n"
        "**Database**: Neon Lakebase Postgres (psycopg2 + SQLAlchemy, NullPool).\n\n"
        "**Auth**: Local (email+password+bcrypt) and Google OAuth2, JWT (HS256)."
    ),
    version="0.3.0",
    lifespan=lifespan,
)

_raw_origins = os.environ.get("ALLOWED_ORIGINS", "*").strip()
_cors_origins = [o.strip() for o in _raw_origins.split(",") if o.strip()] if _raw_origins else ["*"]
_wildcard_cors = _cors_origins == ["*"]

app.add_middleware(
    CORSMiddleware,
    allow_origins=_cors_origins,
    # Credentials must stay False with wildcard origins per CORS specification.
    allow_credentials=not _wildcard_cors,
    allow_methods=["*"],
    allow_headers=["*"],
)
app.add_middleware(_RateLimitMiddleware)


@app.exception_handler(Exception)
async def _unhandled_exception_handler(request: Request, exc: Exception):
    logger.exception("Unhandled error on %s %s", request.method, request.url.path)
    return JSONResponse(
        status_code=500,
        content={"detail": "Internal server error."},
    )


# ── Routers ───────────────────────────────────────────────────────────────────
app.include_router(user.router, prefix="/user", tags=["Authentication"])
app.include_router(coach.router, prefix="/coach", tags=["AI Coach"])


@app.get("/", tags=["Health"])
def root():
    return {
        "status": "ok",
        "message": "FitCheck API is running.",
        "db": "Neon Lakebase Postgres",
        "auth": "local + google",
        "version": "0.3.0",
    }
