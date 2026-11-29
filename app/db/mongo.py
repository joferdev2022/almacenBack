from pymongo.mongo_client import MongoClient
from pymongo.server_api import ServerApi

from config import settings

if not settings.MONGODB_URI:
    raise RuntimeError('Configura MONGODB_URI antes de iniciar el backend.')

client = MongoClient(
    settings.MONGODB_URI,
    server_api=ServerApi('1'),
    serverSelectionTimeoutMS=5000,
    connectTimeoutMS=5000,
)

try:
    client.admin.command('ping')
    print("Pinged your deployment. You successfully connected to MongoDB!")
    db = client[settings.MONGODB_DATABASE]
    db_liquor = client[settings.MONGODB_LIQUOR_DATABASE]

    # Items = db["usuarios"]
    productsDb = db["products"]
    productImportsDb = db["importaciones_productos"]
    productHistoryDb = db["product_history"]
    salesDb = db["sales"]
    authDb = db["auth"]
    sellersDb = db["salenMan"]
    providersDb = db["providers"]
    expensesDb = db["expenses"]
    cashRegistersDb = db["cash_registers"]
    cashJournalsDb = db["cash_journals"]
    cashMovementsDb = db["cash_movements"]
    # categories = db["categories"]
    
    #licoreria bd
    auth_liquorDb = db_liquor["auth"]
    products_liquorDb = db_liquor["products"]
    sales_liquorDb = db_liquor["sales"]
    providers_liquorDb = db_liquor["providers"]
    expenses_liquorDb = db_liquor["expenses"]
    
    
except Exception:
    raise RuntimeError('No se pudo conectar a MongoDB. Revisa MONGODB_URI y la lista de IP de Atlas.') from None

