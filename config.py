import os
from dotenv import load_dotenv
from pathlib import Path




# env_path = Path('.env')
env_path = Path('.') / '.env'
load_dotenv(dotenv_path=env_path)


class Settings:
    # PROJECT_NAME: str = "Login Api"
    PROJECT_VERSION:str = "1.0"
    # PIN temporal del historial, definido directamente como en el formulario de productos.
    PRODUCT_HISTORY_PIN = '1712'
    
    
    DATABASE_URL = os.getenv('DATABASE_URL')
    MONGODB_URI = os.getenv('MONGODB_URI')
    MONGODB_DATABASE = os.getenv('MONGODB_DATABASE', 'almacen')
    MONGODB_LIQUOR_DATABASE = os.getenv('MONGODB_LIQUOR_DATABASE', 'licoreria')
    CORS_ORIGINS = [origin.strip() for origin in os.getenv('CORS_ORIGINS', '*').split(',') if origin.strip()]
    JWT_SECRET = os.getenv('JWT_SECRET')
    JWT_ALGORITHM = os.getenv('JWT_ALGORITHM')
    JWT_TOKEN_EXPIRE_MINUTES: int = os.getenv('JWT_TOKEN_EXPIRE_MINUTES')          
    PROJECT_NAME = os.getenv('PROJECT_NAME')               
    APP_REVISION = os.getenv('APP_REVISION', 'development')

settings = Settings()
