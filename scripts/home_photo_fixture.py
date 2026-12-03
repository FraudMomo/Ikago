"""A stand-in for the Commons API and its image host, for the Ikago Home photo checks (HomePhotoChecks).

/home-photo/api answers like the API (api.json, or api-2.json when a continuation is sent) with __BASE__ replaced by
this server's own address; /home-photo/limited answers 429 with Retry-After; /home-photo/lagged answers the API's
maxlag error; /home-photo/img/* are the photos. /home-photo/stats reports what was asked, /home-photo/reset forgets it."""
import json
import mimetypes
import pathlib
import urllib.parse


def respond(handler, path, query):
    if not path.startswith('/home-photo/'):
        return False
    stats = handler.server.__dict__.setdefault('home_photo_stats', {'api': 0, 'limited': 0, 'lagged': 0, 'images': 0})
    name = path[len('/home-photo/'):]
    folder = pathlib.Path(handler.directory) / 'home-photo'
    if name == 'stats':
        send(handler, 200, 'application/json', json.dumps(stats).encode())
    elif name == 'reset':
        stats.update(api=0, limited=0, lagged=0, images=0)
        stats.pop('userAgent', None)
        stats.pop('query', None)
        send(handler, 200, 'application/json', b'{}')
    elif name == 'api':
        stats['api'] += 1
        stats['userAgent'] = handler.headers.get('User-Agent', '')
        stats['query'] = query
        source = 'api-2.json' if 'gcmcontinue' in urllib.parse.parse_qs(query) else 'api.json'
        base = 'http://' + handler.headers.get('Host', '127.0.0.1') + '/home-photo'
        send(handler, 200, 'application/json', (folder / source).read_text().replace('__BASE__', base).encode())
    elif name == 'limited':
        stats['limited'] += 1
        send(handler, 429, 'text/plain', b'slow down', {'Retry-After': '7'})
    elif name == 'lagged':
        stats['lagged'] += 1
        send(handler, 200, 'application/json', b'{"error":{"code":"maxlag","info":"Waiting for a database server"}}', {'Retry-After': '3'})
    elif name == 'real-sample.json':
        send(handler, 200, 'application/json', (folder / name).read_bytes())
    elif name.startswith('img/') and '..' not in name and (folder / name).is_file():
        stats['images'] += 1
        kind = mimetypes.guess_type(name)[0] or 'application/octet-stream'
        send(handler, 200, kind, (folder / name).read_bytes())
    else:
        send(handler, 404, 'text/plain', b'not found')
    return True


def send(handler, status, kind, body, headers=None):
    handler.send_response(status)
    handler.send_header('Content-Type', kind)
    handler.send_header('Content-Length', str(len(body)))
    for key, value in (headers or {}).items():
        handler.send_header(key, value)
    handler.end_headers()
    handler.wfile.write(body)
