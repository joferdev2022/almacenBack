from passlib.context import CryptContext
import jwt
from fastapi.security import OAuth2PasswordBearer
from datetime import datetime, timedelta, timezone

from app.db.mongo import auth_liquorDb
from app.models.auth_model import UserModel
from config import settings

SECRET_KEY = settings.JWT_SECRET
ALGORITHM = settings.JWT_ALGORITHM or "HS256"
if not SECRET_KEY:
    raise RuntimeError('Configura JWT_SECRET antes de iniciar el backend.')
ACCESS_TOKEN_EXPIRE_MINUTES = 30
pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")

oauth2_scheme = OAuth2PasswordBearer(tokenUrl="token")

def verify_password(plain_password: str, hashed_password: str) -> bool:
    return pwd_context.verify(plain_password, hashed_password)

def hash_password(password: str) -> str:
    return pwd_context.hash(password)


# def find_user_by_email(email: str):
#     user = authDb.find_one({"email": email})
#     return user
async def authenticate_user(username: str, password: str):
    user = auth_liquorDb.find_one({"username": username})
    if user and verify_password(password, user["password"]):
        user["_id"] = str(user["_id"])
        return UserModel(**user)
    return False

def create_access_token(data: dict, expires_delta: timedelta = None):
    to_encode = data.copy()
    if expires_delta:
        expire = datetime.now(timezone.utc) + expires_delta
    else:
        expire = datetime.now(timezone.utc) + timedelta(minutes=15)
    to_encode.update({"exp": expire})
    encoded_jwt = jwt.encode(to_encode, SECRET_KEY, algorithm=ALGORITHM)
    return encoded_jwt
