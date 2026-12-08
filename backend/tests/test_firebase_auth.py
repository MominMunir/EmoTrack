import json
import os
import time
import unittest
from types import SimpleNamespace
from unittest.mock import patch
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives import serialization
from google.auth import crypt, jwt
from google.auth.exceptions import TransportError
from backend import firebase_auth_guard as guard
from backend import app as api


class TokenTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        private = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                    serialization.NoEncryption())
        cls.signer = crypt.RSASigner.from_string(private)
        cls.public = key.public_key().public_bytes(serialization.Encoding.PEM,
                                                  serialization.PublicFormat.SubjectPublicKeyInfo).decode()

    def token(self, **updates):
        now = int(time.time())
        claims = dict(iss='https://securetoken.google.com/emotrack-fyp', aud='emotrack-fyp',
                      sub='test-user', auth_time=now - 60, iat=now - 30, exp=now + 600)
        claims.update(updates)
        return jwt.encode(self.signer, claims, key_id='test-key').decode()

    def verify(self, token):
        response = SimpleNamespace(status=200, data=json.dumps({'test-key': self.public}).encode())
        with patch.object(guard, '_fetch_certificates', return_value=response):
            return guard.verify_firebase_token(token, 'emotrack-fyp')

    def test_real_signature_and_firebase_claims(self):
        self.assertEqual(self.verify(self.token())['sub'], 'test-user')

    def test_invalid_claims_are_rejected(self):
        for values in ({'iss': 'https://accounts.google.com'}, {'aud': 'another-project'},
                       {'sub': ''}, {'sub': 'x' * 129}, {'auth_time': int(time.time()) + 300},
                       {'exp': int(time.time()) - 5}, {'iat': int(time.time()) + 300},
                       {'auth_time': None}):
            with self.subTest(values=values), self.assertRaises((ValueError, TypeError)):
                self.verify(self.token(**values))

    def test_tampered_signature_rejected(self):
        parts = self.token().split('.')
        parts[2] = ('A' if parts[2][0] != 'A' else 'B') + parts[2][1:]
        with self.assertRaises(ValueError):
            self.verify('.'.join(parts))


class GuardTests(unittest.TestCase):
    def setUp(self):
        self.environment = patch.dict(os.environ, EMOTRACK_REQUIRE_AUTH='1', FIREBASE_PROJECT_ID='emotrack-fyp')
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.client = api.app.test_client()

    def test_health_and_preflight_public_analysis_requires_login(self):
        self.assertEqual(self.client.get('/health').status_code, 200)
        self.assertEqual(self.client.options('/voice/emotion').status_code, 200)
        for path in ('/voice/emotion', '/explain', '/cbt/intervention'):
            self.assertEqual(self.client.post(path).status_code, 401)

    def test_valid_login_reaches_endpoint(self):
        with patch.object(guard, 'verify_firebase_token', return_value={'sub': 'test-user'}):
            response = self.client.post('/voice/emotion', headers={'Authorization': 'Bearer test'})
        self.assertEqual(response.status_code, 400)  # Auth passed; audio is missing.

    def test_invalid_and_unavailable_verification_fail_closed(self):
        for error, status in ((ValueError('invalid'), 401), (TransportError('unavailable'), 503)):
            with patch.object(guard, 'verify_firebase_token', side_effect=error):
                response = self.client.post('/voice/emotion', headers={'Authorization': 'Bearer test'})
            self.assertEqual(response.status_code, status)

    def test_missing_configuration_fails_closed_and_startup(self):
        with patch.dict(os.environ, FIREBASE_PROJECT_ID=''):
            self.assertEqual(self.client.post('/voice/emotion').status_code, 503)
            with self.assertRaises(RuntimeError):
                guard.validate_configuration()

    def test_certificate_transport_timeout(self):
        with patch.object(guard, '_certificate_transport') as transport:
            guard._fetch_certificates('https://example.test/certs', method='GET')
            self.assertEqual(transport.return_value.call_args.kwargs['timeout'], 5)
