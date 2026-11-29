"""Salud y configuración de despliegue sin conectarse a MongoDB."""
import importlib.util
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

import memory_db  # Instala el adaptador de persistencia en memoria antes de importar main.
from fastapi import HTTPException
import main
from config import settings


class DeploymentHealthTests(unittest.TestCase):
    def test_health_checks_database_and_reports_revision(self):
        ping = Mock()
        with patch.object(main, 'client', SimpleNamespace(admin=SimpleNamespace(command=ping))), \
                patch.object(settings, 'APP_REVISION', 'a' * 40):
            self.assertEqual(main.health(), {'status': 'ok', 'revision': 'a' * 40})
        ping.assert_called_once_with('ping')

    def test_database_failure_is_unhealthy_without_exposing_credentials(self):
        client = SimpleNamespace(admin=SimpleNamespace(command=Mock(side_effect=RuntimeError('private-uri'))))
        with patch.object(main, 'client', client), self.assertRaises(HTTPException) as error:
            main.health()
        self.assertEqual(error.exception.status_code, 503)
        self.assertNotIn('private-uri', error.exception.detail)

    def load_database_module(self):
        path = Path(__file__).resolve().parents[1] / 'app/db/mongo.py'
        spec = importlib.util.spec_from_file_location('deployment_database_fixture', path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_mongodb_uri_is_required_before_constructing_a_client(self):
        with patch.object(settings, 'MONGODB_URI', None), \
                patch('pymongo.mongo_client.MongoClient') as constructor, self.assertRaises(RuntimeError):
            self.load_database_module()
        constructor.assert_not_called()

    def test_mongodb_uses_environment_uri_and_bounded_timeouts(self):
        with patch.object(settings, 'MONGODB_URI', 'mongodb://example.invalid'), \
                patch('pymongo.mongo_client.MongoClient') as constructor:
            self.load_database_module()
        self.assertEqual(constructor.call_args.args, ('mongodb://example.invalid',))
        self.assertEqual(constructor.call_args.kwargs['serverSelectionTimeoutMS'], 5000)
        constructor.return_value.admin.command.assert_called_once_with('ping')
