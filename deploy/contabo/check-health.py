"""Comprueba HTTP, MongoDB y que el contenedor ejecute el commit esperado."""
import json
import os
from urllib.request import urlopen


def check():
    with urlopen('http://127.0.0.1:8000/api/health', timeout=12) as response:
        body = json.load(response)
    if body.get('status') != 'ok':
        raise RuntimeError('El backend no esta disponible')
    if body.get('revision') != os.environ['APP_REVISION']:
        raise RuntimeError('La revision del backend no coincide')


if __name__ == '__main__':
    check()
