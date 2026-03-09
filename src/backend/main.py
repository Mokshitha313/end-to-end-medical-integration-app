"""
MediCare Backend — FastAPI Application  (updated)
Added sessions router.

Replace: src/backend/main.py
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
    version="1.1.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ── Routers ───────────────────────────────────────────────────────────────────
from routers.auth     import router as auth_router
from routers.devices  import router as devices_router
from routers.readings import router as readings_router
from routers.sessions import router as sessions_router   # ← NEW

app.include_router(auth_router)
app.include_router(devices_router)
app.include_router(readings_router)
app.include_router(sessions_router)                      # ← NEW


@app.get("/", tags=["health"])
async def root():
    return {"message": "MediCare API v1.1 — Running ✅", "status": "healthy"}


@app.get("/health", tags=["health"])
async def health():
    return {"status": "ok"}