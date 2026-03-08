from fastapi import APIRouter, HTTPException, Depends, status
from fastapi.security import OAuth2PasswordBearer
from datetime import datetime, timedelta, timezone
from jose import JWTError, jwt
from passlib.context import CryptContext
from bson import ObjectId

from database import get_database
from models.user import UserCreate, UserLogin, UserResponse, TokenResponse

router = APIRouter(prefix="/api/auth", tags=["auth"])

# ── JWT config ────────────────────────────────────────────────────────────────
_SECRET_KEY = "medicare_dass_project_jwt_secret_team18_2026"
_ALGORITHM = "HS256"
_TOKEN_EXPIRE_DAYS = 7

_pwd_ctx = CryptContext(schemes=["bcrypt"], deprecated="auto")
_oauth2 = OAuth2PasswordBearer(tokenUrl="/api/auth/login")


def _hash(password: str) -> str:
    return _pwd_ctx.hash(password)


def _verify(plain: str, hashed: str) -> bool:
    return _pwd_ctx.verify(plain, hashed)


def _create_token(user_id: str) -> str:
    expire = datetime.now(timezone.utc) + timedelta(days=_TOKEN_EXPIRE_DAYS)
    return jwt.encode({"sub": user_id, "exp": expire}, _SECRET_KEY, algorithm=_ALGORITHM)


async def get_current_user(token: str = Depends(_oauth2)):
    exc = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Could not validate credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        payload = jwt.decode(token, _SECRET_KEY, algorithms=[_ALGORITHM])
        user_id: str = payload.get("sub")
        if not user_id:
            raise exc
    except JWTError:
        raise exc
    db = get_database()
    user = await db.users.find_one({"_id": ObjectId(user_id)})
    if user is None:
        raise exc
    return user


# ── Endpoints ─────────────────────────────────────────────────────────────────

@router.post("/register", response_model=TokenResponse, status_code=201)
async def register(data: UserCreate):
    db = get_database()
    if await db.users.find_one({"email": data.email}):
        raise HTTPException(status_code=400, detail="Email already registered")
    now = datetime.now(timezone.utc)
    result = await db.users.insert_one({
        "name": data.name,
        "phone": data.phone,
        "email": data.email,
        "hashed_password": _hash(data.password),
        "created_at": now,
    })
    uid = str(result.inserted_id)
    return TokenResponse(
        access_token=_create_token(uid),
        user=UserResponse(id=uid, name=data.name, phone=data.phone, email=data.email, created_at=now),
    )


@router.post("/login", response_model=TokenResponse)
async def login(data: UserLogin):
    db = get_database()
    user = await db.users.find_one({"email": data.email})
    if not user or not _verify(data.password, user["hashed_password"]):
        raise HTTPException(status_code=401, detail="Invalid email or password")
    uid = str(user["_id"])
    return TokenResponse(
        access_token=_create_token(uid),
        user=UserResponse(
            id=uid,
            name=user["name"],
            phone=user["phone"],
            email=user["email"],
            created_at=user["created_at"],
        ),
    )


@router.get("/me", response_model=UserResponse)
async def get_me(current_user: dict = Depends(get_current_user)):
    return UserResponse(
        id=str(current_user["_id"]),
        name=current_user["name"],
        phone=current_user["phone"],
        email=current_user["email"],
        created_at=current_user["created_at"],
    )
