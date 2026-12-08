"""Firebase ID-token verification using Google's public signing certificates.

No service-account private key is required. This checks token validity, not
revocation/deleted-account status; valid issued tokens can last until expiry.
"""
import os
import math
import time
from functools import lru_cache


def auth_required():
    return os.getenv('EMOTRACK_REQUIRE_AUTH', '0') == '1'


def validate_configuration():
    if auth_required() and not os.getenv('FIREBASE_PROJECT_ID', '').strip():
        raise RuntimeError('FIREBASE_PROJECT_ID is required for authenticated serving')


@lru_cache(maxsize=1)
def _certificate_transport():
    import requests
    from cachecontrol import CacheControl
    from google.auth.transport.requests import Request
    return Request(session=CacheControl(requests.Session()))


def _fetch_certificates(url, **kwargs):
    # Cache only Google's public certificate responses according to Cache-Control.
    # No private credentials or bearer tokens are sent to the certificate URL.
    kwargs['timeout'] = 5
    return _certificate_transport()(url, **kwargs)


def verify_firebase_token(token, project):
    from google.auth import jwt
    from google.oauth2 import id_token
    if not token or len(token) > 8192:
        raise ValueError('Invalid token')
    header = jwt.decode_header(token)
    if header.get('alg') != 'RS256' or not isinstance(header.get('kid'), str) or not header['kid']:
        raise ValueError('Invalid signing header')
    claims = id_token.verify_firebase_token(token, _fetch_certificates, audience=project)
    # Google's verifier checks signature, audience, iat and expiry. Enforce the
    # remaining Firebase-specific contract explicitly, including the issuer.
    if claims.get('iss') != f'https://securetoken.google.com/{project}' or claims.get('aud') != project:
        raise ValueError('Invalid Firebase project')
    subject = claims.get('sub')
    if not isinstance(subject, str) or not 1 <= len(subject) <= 128:
        raise ValueError('Invalid subject')
    for name in ('auth_time', 'iat', 'exp'):
        value = claims.get(name)
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
            raise ValueError('Invalid timestamp')
    if claims['auth_time'] > time.time():
        raise ValueError('Future authentication time')
    return claims


def register_auth_guard(app):
    from flask import g, jsonify, request

    @app.before_request
    def require_login():
        if not auth_required() or request.method == 'OPTIONS':
            return None
        if request.path == '/health' and request.method in ('GET', 'HEAD'):
            return None
        project = os.getenv('FIREBASE_PROJECT_ID', '').strip()
        if not project:
            return jsonify(error='Authentication is not configured.'), 503
        parts = request.headers.get('Authorization', '').split()
        if len(parts) != 2 or parts[0].lower() != 'bearer':
            return jsonify(error='Sign in to use cloud analysis.'), 401
        try:
            claims = verify_firebase_token(parts[1], project)
        except (ValueError, TypeError, KeyError):
            return jsonify(error='Sign-in token is invalid or expired. Sign in again.'), 401
        except Exception:
            # Fail closed on certificate/network errors; never log token values.
            app.logger.warning('Firebase token verification unavailable')
            return jsonify(error='Sign-in verification temporarily unavailable. Please retry.'), 503
        g.firebase_uid = claims['sub']
        return None
