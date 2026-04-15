from contextlib import asynccontextmanager
#hi ths is main
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from database import close_mongo_connection, connect_to_mongo
from routers import auth, devices, patients, readings, sessions


@asynccontextmanager
async def lifespan(_: FastAPI):
    await connect_to_mongo()
    try:
        yield
    finally:
        await close_mongo_connection()


app = FastAPI(title="Medical Backend API", version="1.0.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Mount static files for uploads
app.mount("/uploads", StaticFiles(directory="uploads"), name="uploads")

app.include_router(auth.router)
app.include_router(patients.router)
app.include_router(devices.router)
app.include_router(readings.router)
app.include_router(sessions.router)


@app.get("/")
async def health_check():
    return {"status": "ok", "service": "medical-backend"}
