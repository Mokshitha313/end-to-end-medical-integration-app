"""
MediCare Backend — FastAPI Application
Team 18 | Anjani Innovations Network Private Limited

Run from the src/backend/ directory:
    uvicorn main:app --reload --host 0.0.0.0 --port 8000
"""
from contextlib import asynccontextmanager
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from database import connect_to_mongo, close_mongo_connection


@asynccontextmanager
async def lifespan(app: FastAPI):
    await connect_to_mongo()
    yield
    await close_mongo_connection()


app = FastAPI(
    title="MediCare API",
    description="Backend for End-to-End Medical Device Integration Platform — Team 18",
    version="1.0.0",
    lifespan=lifespan,
)

# Allow all origins (suitable for development; restrict in production)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ── Routers (imported after app to avoid circular imports) ────────────────────
from routers.auth import router as auth_router
from routers.devices import router as devices_router
from routers.readings import router as readings_router

app.include_router(auth_router)
app.include_router(devices_router)
app.include_router(readings_router)


# ── Health check ──────────────────────────────────────────────────────────────
@app.get("/", tags=["health"])
async def root():
    return {"message": "MediCare API v1.0 — Running ✅", "status": "healthy"}


@app.get("/health", tags=["health"])
async def health():
    return {"status": "ok"}
