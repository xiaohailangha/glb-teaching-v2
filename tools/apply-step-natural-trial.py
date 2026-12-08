"""Guarded on-host installer, invoked only by deploy-step-natural-trial.mjs --apply.

All installed trial source lives outside /opt/glb-teaching. Only the existing
trial static directory and isolated Nginx marker are switched. Formal services
are neither restarted nor edited. Rollback after cutover closes trial APIs.
"""
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tarfile
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed

FORMAL = pathlib.Path('/opt/glb-teaching')
SCENE = FORMAL / 'build/web/scene'
TRIAL = SCENE / 'step-trial'
INSTALL = pathlib.Path('/opt/snow-step-trial')
UNIT = pathlib.Path('/etc/systemd/system/snow-step-trial.service')
SERVICE = 'snow-step-trial.service'
NODE = '/opt/glb-runtime/node/bin/node'
MARKERS = ('# BEGIN isolated Step trial', '# END isolated Step trial')


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def digest(file):
    h = hashlib.sha256()
    with file.open('rb') as source:
        for block in iter(lambda: source.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def run(args, **kwargs):
    return subprocess.check_output(args, stderr=subprocess.STDOUT, text=True, **kwargs)


def tree(directory, excluded=()):
    rows, size = [], 0
    for file in sorted(directory.rglob('*')):
        rel = file.relative_to(directory).as_posix()
        if any(rel == x or rel.startswith(x + '/') for x in excluded):
            continue
        if file.is_symlink():
            rows.append([rel, 'symlink', os.readlink(file)])
        elif file.is_file():
            n = file.stat().st_size
            size += n
            rows.append([rel, n, digest(file)])
    value = json.dumps(rows, separators=(',', ':'), ensure_ascii=False).encode()
    return dict(files=len(rows), bytes=size, sha256=hashlib.sha256(value).hexdigest())


def processes(ports=(5296, 5297)):
    listening = run(['ss', '-ltnp'])
    result = {}
    for port in ports:
        line = next(line for line in listening.splitlines() if re.search(':' + str(port) + r'\s', line))
        pid = int(re.search(r'pid=(\d+)', line).group(1))
        stat = pathlib.Path('/proc/' + str(pid) + '/stat').read_text().rsplit(')', 1)[1].split()
        result[str(port)] = dict(pid=pid, startTicks=stat[19])
    return result


def models():
    result = {}
    for kind in ['scene', 'model']:
        try:
            data = json.loads(urllib.request.urlopen('http://127.0.0.1:5296/api/assets/' + kind + '-manifest', timeout=15).read())
        except urllib.error.HTTPError as error:
            result[kind] = dict(status=error.code)
            continue
        stable = {key: data[key] for key in ['version', 'revision', 'size', 'chunkSize'] if key in data}
        stable['parts'] = [{key: part[key] for key in ['size', 'sha256'] if key in part} for part in data.get('parts', [])]
        result[kind] = dict(revision=data.get('revision'), size=data.get('size'), parts=len(stable['parts']),
                            contentContractSha256=hashlib.sha256(json.dumps(stable, sort_keys=True).encode()).hexdigest())
    return result


def cors():
    script = """import fs from 'node:fs';import COS from 'cos-nodejs-sdk-v5';import {credentials} from './services/tencent-speech.mjs';const cfg=JSON.parse(fs.readFileSync('.secrets/cos-scene-assets.json'));const c=credentials(),cos=new COS({SecretId:c.secretId,SecretKey:c.secretKey});const r=await new Promise((ok,no)=>cos.getBucketCors({Bucket:cfg.bucket,Region:cfg.region},(e,r)=>e?no(Error(e.code||e.name)):ok(r)));console.log(JSON.stringify(r.CORSRules||[]));"""
    return json.loads(run([NODE, '--input-type=module', '-e', script], cwd=FORMAL))


def attrs(file):
    s = file.stat()
    return dict(path=str(file), inode=s.st_ino, size=s.st_size, mtimeNs=str(s.st_mtime_ns), mode=s.st_mode, sha256=digest(file))


def protect(base, snippet, expected_snippet, require_original_snippet=False):
    require(tree(SCENE, ['step-trial']) == base['formalTree'], 'Formal 2057-file static tree changed')
    for name, expected in base['backendFiles'].items():
        file = pathlib.Path(name)
        if name == str(snippet):
            require(file.read_text() == expected_snippet, 'Trial Nginx changed concurrently')
            if require_original_snippet:
                require(digest(file) == expected, 'Trial Nginx bytes changed concurrently')
        else:
            require(digest(file) == expected, 'Protected backend/configuration changed: ' + name)
    require(processes() == base['processes'], 'Formal API or admin restarted')
    require(models() == base['model'], 'Signed model content contract changed')
    require(cors() == base['modelCors'], 'Model CORS policy changed')
    require(tree(FORMAL / 'data') == base['dataTree'], 'Formal installed lesson data changed')
    require(tree(FORMAL / 'node_modules') == base['dependencies'], 'Shared dependency tree changed')
    for name, expected in base['certificates'].items():
        require(attrs(pathlib.Path(name)) == expected, 'TLS certificate/key changed')
    actual_links = {str(p): os.readlink(p) for p in pathlib.Path('/etc/nginx/sites-enabled').iterdir() if p.is_symlink()}
    require(actual_links == base['nginxLinks'], 'Nginx site links changed')


def extract(archive, target):
    target.mkdir(mode=0o755)
    with tarfile.open(archive) as source:
        for item in source.getmembers():
            require((target / item.name).resolve().is_relative_to(target.resolve()) and (item.isdir() or item.isfile()), 'Unsafe archive entry')
        source.extractall(target)


def validate_inventory(directory, inventory, extras=()):
    listed = set()
    for entry in inventory:
        file = directory / entry['path']
        require(file.resolve().is_relative_to(directory.resolve()) and entry['path'] not in listed, 'Unsafe candidate inventory')
        require(file.is_file() and file.stat().st_size == entry['bytes'] and digest(file) == entry['sha256'], 'Candidate integrity failure: ' + entry['path'])
        listed.add(entry['path'])
    actual = {p.relative_to(directory).as_posix() for p in directory.rglob('*') if p.is_file()}
    require(actual == listed | set(extras), 'Unlisted candidate files')


def retain(source, target):
    require(source.is_file() and not source.is_symlink(), 'Unsafe retained asset')
    if target.exists():
        require(digest(source) == digest(target), 'Immutable asset collision: ' + target.name)
    else:
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)


def atomic_text(file, text, mode=0o644):
    temporary = file.with_name('.snow-step-' + file.name)
    require(not temporary.exists(), 'Concurrent configuration edit')
    temporary.write_text(text)
    temporary.chmod(mode)
    os.replace(temporary, file)


def http(path, port=None, method='GET', body=None, headers=None, timeout=20):
    target = ('http://127.0.0.1:' + str(port) if port else 'https://www.pillrill.com') + path
    request_headers = {'Host': 'www.pillrill.com', 'Origin': 'https://www.pillrill.com', 'Cache-Control': 'no-cache', 'Sec-Fetch-Site': 'same-origin'}
    request_headers.update(headers or {})
    request = urllib.request.Request(target, data=body, method=method, headers=request_headers)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, response.read(), dict(response.headers)
    except urllib.error.HTTPError as error:
        return error.code, error.read(), dict(error.headers)


def verify_public_media(entries):
    def check(entry):
        status, body, _ = http('/scene/step-trial/assets/step-trial/' + entry['path'], timeout=8)
        require(status == 200 and len(body) == entry['bytes'] and hashlib.sha256(body).hexdigest() == entry['sha256'],
                'Public trial media differs: ' + entry['path'])

    with ThreadPoolExecutor(max_workers=8) as workers:
        pending = [workers.submit(check, entry) for entry in entries]
        try:
            for result in as_completed(pending):
                result.result()
        except BaseException:
            for result in pending:
                result.cancel()
            raise


class FormalContinuity:
    """Read-only public probes across the actual trial-only cutover."""
    def __init__(self):
        self.stop_event = threading.Event()
        self.samples = []
        self.worker = threading.Thread(target=self.loop, daemon=True)

    def probe(self):
        for route in ['/scene/', '/api/auth/status']:
            try:
                request = urllib.request.Request('https://www.pillrill.com' + route,
                                                headers={'Cache-Control': 'no-cache'})
                with urllib.request.urlopen(request, timeout=4) as response:
                    self.samples.append(dict(route=route, status=response.status))
            except (OSError, urllib.error.HTTPError):
                self.samples.append(dict(route=route, status=0))

    def loop(self):
        while not self.stop_event.wait(0.5):
            self.probe()

    def start(self):
        self.probe()
        require(len(self.samples) == 2 and all(x['status'] == 200 for x in self.samples), 'Formal public baseline unavailable')
        self.worker.start()

    def stop(self):
        self.stop_event.set()
        if self.worker.is_alive():
            self.worker.join(timeout=10)
        return dict(intervalMs=500, probes=len(self.samples),
                    routes=['/scene/', '/api/auth/status'],
                    failed=sum(x['status'] != 200 for x in self.samples))


def main(upload):
    require(upload.parent == pathlib.Path('/root') and upload.name.startswith('snow-step-natural-'), 'Unsafe upload directory')
    manifest = json.loads((upload / 'manifest.json').read_text())
    require(manifest['schema'] == 'snow-speaks.step-natural-publication/1', 'Wrong publication schema')
    require(not manifest['formalStaticAndBackendChangesAllowed'], 'Formal mutation is not authorized')
    base, release, backend = manifest['baseline'], manifest['release'], manifest['backend']
    revision = release['revision']
    cached_pilots = ('step-trial-20261201-v12', 'step-trial-20261201-v13', 'step-trial-20261201-v14', 'step-trial-20261201-v15')
    live_address_pilots = ('step-trial-20261201-v16', 'step-trial-20261201-v17', 'step-trial-20261201-v18')
    if revision in (*cached_pilots, *live_address_pilots):
        require(manifest.get('nicknameCacheOnly') is (revision in cached_pilots) and manifest.get('trialUpgrade'),
                'Unexpected scoped pilot nickname policy or upgrade baseline')
        expected_lessons = ['lessons/U01-01.json']
        if revision != 'step-trial-20261201-v15':
            expected_lessons.extend(['lessons/U02-01.json', 'lessons/U02-02.json'])
        require(sorted(entry['path'] for entry in manifest['media'] if entry['path'].startswith('lessons/')) ==
                expected_lessons, 'Unexpected formal pilot scope')
    else:
        require(not manifest.get('nicknameCacheOnly'), 'Unexpected trial nickname policy')
    snippet = pathlib.Path(manifest['snippetPath'])
    require(str(snippet) == '/etc/nginx/snippets/pillrill-glb-teaching.conf', 'Unexpected snippet path')
    old_parts = manifest['nginxOriginal'].split(MARKERS[0], 1)
    for key in ['nginxCandidate', 'nginxClosed']:
        parts = manifest[key].split(MARKERS[0], 1)
        require(parts[0] == old_parts[0] and parts[1].split(MARKERS[1], 1)[1] == old_parts[1].split(MARKERS[1], 1)[1], 'Non-trial Nginx mutation')
    protect(base, snippet, manifest['nginxOriginal'], require_original_snippet=True)
    require(json.loads((TRIAL / 'scene-release.json').read_text()) == base['trialRelease'], 'Current trial changed concurrently')
    upgrade = manifest.get('trialUpgrade')
    frontend_only = manifest.get('frontendOnly') is True
    require(not frontend_only or upgrade, 'Frontend-only staging requires an installed trial backend')
    weather_routing = manifest.get('weatherRouting') is True
    wake_routing = manifest.get('wakeRouting') is True
    routing_changed = weather_routing or wake_routing
    wake_route = '/api/auth/guided/trial-wake'
    wake_probe = dict(method='POST', body=b'', headers={
        'Content-Type': 'application/octet-stream', 'X-Forwarded-Proto': 'https'})
    if weather_routing:
        require(revision == 'step-trial-20261201-v27' and base['trialRelease']['revision'] == 'step-trial-20261201-v26'
                and upgrade and not frontend_only, 'Weather routing requires the isolated V26 to V27 upgrade')
        weather_location = """
  location = /api/auth/guided/trial-atmosphere {
    proxy_pass http://127.0.0.1:5298;
    proxy_set_header Host $http_host;
    proxy_set_header Origin $http_origin;
    proxy_set_header Sec-Fetch-Site $http_sec_fetch_site;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header Cookie $http_cookie;
    proxy_set_header Authorization "";
    client_max_body_size 64k;
    proxy_connect_timeout 3s;
    proxy_read_timeout 15s;
    add_header Cache-Control "private, no-store" always;
  }
"""
        require('/api/auth/guided/trial-atmosphere' not in manifest['nginxOriginal'] and manifest['nginxCandidate'] ==
                manifest['nginxOriginal'].replace(MARKERS[1], weather_location + MARKERS[1], 1),
                'Weather routing must only append the exact isolated trial location')
    if wake_routing:
        require(revision == 'step-trial-20261201-v43'
                and base['trialRelease']['revision'] in ('step-trial-20261201-v42', 'step-trial-20261201-v43')
                and upgrade and not frontend_only and not weather_routing
                and backend['contentSha256'] != upgrade['backendContentSha256']
                and any(item['path'] == 'services/trial-wake-http.mjs' for item in backend['files']),
                'Wake routing requires the isolated V43 backend upgrade')
        wake_location = """
  location = /api/auth/guided/trial-wake {
    proxy_pass http://127.0.0.1:5298;
    proxy_set_header Host $http_host;
    proxy_set_header Origin $http_origin;
    proxy_set_header Sec-Fetch-Site $http_sec_fetch_site;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header Cookie $http_cookie;
    proxy_set_header Authorization "";
    client_max_body_size 128000;
    client_body_buffer_size 128k;
    proxy_request_buffering off;
    proxy_connect_timeout 3s;
    proxy_read_timeout 15s;
    add_header Cache-Control "private, no-store" always;
  }
"""
        require(wake_route not in manifest['nginxOriginal'] and manifest['nginxCandidate'] ==
                manifest['nginxOriginal'].replace(MARKERS[1], wake_location + MARKERS[1], 1),
                'Wake routing must only append the exact isolated trial location')
    previous_current = None
    if upgrade:
        require(UNIT.is_file() and digest(UNIT) == upgrade['unitSha256'], 'Trial unit changed concurrently')
        require((INSTALL / 'current').is_symlink(), 'Expected existing trial link')
        previous_current = (INSTALL / 'current').resolve()
        require(str(previous_current) == upgrade['current'] and previous_current.parent == INSTALL / 'releases', 'Unexpected current trial')
        require(json.loads((previous_current / 'backend-manifest.json').read_text())['contentSha256'] == upgrade['backendContentSha256'], 'Previous trial backend differs')
        require(':5298 ' in run(['ss', '-ltnp']) and run(['systemctl', 'is-active', SERVICE]).strip() == 'active', 'Previous trial unavailable')
    else:
        require(not UNIT.exists(), 'Trial systemd unit already exists; require an explicit upgrade plan')
        require(':5298 ' not in run(['ss', '-ltnp']), 'Independent trial port is busy')
    require(digest(upload / 'web.tar.gz') == manifest['webArchiveSha256'], 'Web upload mismatch')
    old = base['trialRelease']
    same_revision = old['revision'] == release['revision']
    require(not same_revision or ((frontend_only or wake_routing) and old['mainSha256'] != release['mainSha256']),
            'Same-revision publication requires a new frontend and the same backend or the isolated V43 wake upgrade')
    identifier = release['revision'] + '-' + backend['contentSha256'][:12]
    if same_revision:
        identifier += '-' + release['mainSha256'][:12]
    destination = INSTALL / 'releases' / identifier
    trial_process = processes((5298,)) if upgrade else None
    if frontend_only:
        require(upgrade['backendContentSha256'] == backend['contentSha256'], 'Frontend-only cannot change the trial backend')
        destination = previous_current
        installed = json.loads((destination / 'backend-manifest.json').read_text())
        require(installed['files'] == backend['files'], 'Trial backend inventory differs')
        for entry in backend['files']:
            file = destination / entry['path']
            require(file.resolve().is_relative_to(destination) and file.is_file() and
                    digest(file) == entry['sha256'], 'Installed trial backend differs: ' + entry['path'])
        trial_process = processes((5298,))
    else:
        require(digest(upload / 'backend.tar.gz') == backend['archiveSha256'], 'Backend upload mismatch')
        require(not destination.exists() and (bool(upgrade) or not (INSTALL / 'current').exists()), 'Immutable candidate path already exists')
        destination.parent.mkdir(parents=True, exist_ok=True)
        extract(upload / 'backend.tar.gz', destination)
        validate_inventory(destination, backend['files'], ['backend-manifest.json'])
        require(json.loads((destination / 'backend-manifest.json').read_text())['contentSha256'] == backend['contentSha256'], 'Backend manifest differs')
    candidate = FORMAL / ('.step-natural-web-' + identifier)
    extract(upload / 'web.tar.gz', candidate)
    validate_inventory(candidate, manifest['webFiles'])
    require(json.loads((candidate / 'scene-release.json').read_text()) == release, 'Release manifest differs')
    for entry in manifest['media']:
        if entry['path'].startswith('lessons/'):
            require(digest(destination / 'registry' / pathlib.Path(entry['path']).name) == entry['sha256'], 'Frontend/backend lesson version differs')
    # Retain immutable V6 assets so an already-open client never loses its files.
    for field in ['mainFile', 'bootstrapFile', 'indexFile']:
        name = old[field]
        require(pathlib.Path(name).name == name, 'Unsafe previous fingerprint')
        for suffix in ['', '.gz']:
            if (TRIAL / (name + suffix)).exists():
                retain(TRIAL / (name + suffix), candidate / (name + suffix))
    if same_revision:
        for file in TRIAL.iterdir():
            if re.fullmatch(r'(?:main\.[a-f0-9]{16}\.dart\.js|flutter_bootstrap\.[a-f0-9]{16}\.js|index\.[a-f0-9]{16}\.html)(?:\.gz)?', file.name):
                retain(file, candidate / file.name)
    neural = json.loads((TRIAL / 'trial-runtime-assets.json').read_text())
    require(re.fullmatch('[a-f0-9]{16}', neural['key']) is not None, 'Unsafe prior VAD key')
    for file in (TRIAL / 'trial-vad' / neural['key']).iterdir():
        retain(file, candidate / 'trial-vad' / neural['key'] / file.name)
    for file in (TRIAL / 'assets/step-trial/media').glob('*.mp3'):
        retain(file, candidate / 'assets/step-trial/media' / file.name)
    for directory, _, files in os.walk(candidate):
        os.chmod(directory, 0o755)
        for name in files:
            os.chmod(pathlib.Path(directory) / name, 0o644)
    if not frontend_only:
        (destination / 'node_modules').symlink_to(FORMAL / 'node_modules', target_is_directory=True)
        (destination / '.secrets').mkdir(mode=0o700)
        (destination / '.secrets/tencent.json').symlink_to(FORMAL / '.secrets/tencent.json')
        cache = pathlib.Path('/var/cache/snow-speaks-step-trial')
        cache.mkdir(mode=0o700, exist_ok=True)
    rollback = INSTALL / 'rollback' / identifier
    rollback.mkdir(parents=True)
    if upgrade:
        shutil.copy2(UNIT, rollback / 'unit.previous.conf')
        (rollback / 'current.previous.txt').write_text(str(previous_current))
    (rollback / 'nginx.original.conf').write_text(manifest['nginxOriginal'])
    (rollback / 'nginx.closed.conf').write_text(manifest['nginxClosed'])
    if not frontend_only:
        nickname_policy = 'Environment=SNOW_STEP_TRIAL_ADDRESS_CACHE_ONLY=1\n' if manifest.get('nicknameCacheOnly') else ''
        unit = f'''[Unit]
Description=Snow Speaks independent Step Trial protocol 2
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
# Node resolves import.meta.url through symlinks. Use the immutable entry path
# so the CLI direct-execution guard matches process.argv[1].
WorkingDirectory={destination}
ExecStart={NODE} --no-warnings {destination}/step-trial-server.mjs
EnvironmentFile=/etc/snow-speaks/step-trial-judge.env
Environment=NODE_ENV=production AUTH_SECURE_COOKIE=1 SNOW_STEP_PILOT_ENABLED=1 SNOW_STEP_TRIAL_PORT=5298
Environment=SNOW_DATA_DIR=/var/lib/snow-speaks-app SNOW_CACHE_DIR={cache} SNOW_STEP_LESSONS_DIR={INSTALL}/current/registry
{nickname_policy}Restart=on-failure
RestartSec=2
TimeoutStopSec=10
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ProtectHome=true
ReadOnlyPaths={FORMAL} /var/lib/snow-speaks-app
LimitNOFILE=4096
MemoryMax=768M
TasksMax=128

[Install]
WantedBy=multi-user.target
'''
        (rollback / 'unit.conf').write_text(unit)
    routed, swapped = False, False
    service_switched = False
    continuity = FormalContinuity()
    try:
        continuity.start()
        if not frontend_only:
            service_switched = True
            if upgrade:
                run(['systemctl', 'stop', SERVICE])
            link = INSTALL / '.current-candidate'
            require(not link.exists() and not link.is_symlink(), 'Concurrent trial link switch')
            link.symlink_to(destination, target_is_directory=True)
            os.replace(link, INSTALL / 'current')
            atomic_text(UNIT, unit)
            run(['systemctl', 'daemon-reload'])
            run(['systemctl', 'start', SERVICE])
        for attempt in range(30):
            try:
                status, data, _ = http('/internal/step-trial-health', 5298)
                health = json.loads(data)
                if status == 200 and health['protocol'] == 2 and health['productionLearningWrites'] == 0:
                    break
            except (OSError, ValueError):
                pass
            time.sleep(0.2)
        else:
            raise RuntimeError('Independent trial did not become ready')
        require(health['address']['cacheOnly'] is bool(manifest.get('nicknameCacheOnly')),
                'Trial nickname synthesis policy differs from the candidate')
        # A syntactically valid unknown token exercises the SELECT under the
        # service's read-only mount without creating any real login session.
        status, _, _ = http('/api/auth/guided/step-oral', 5298, 'POST', b'{}', {'Content-Type': 'application/json', 'Cookie': 'scene_session=' + 'A' * 43})
        require(status == 401, 'Read-only shared login store is unavailable')
        require(http('/api/auth/learning/progress', 5298)[0] == 404, 'Trial process exposes formal learning route')
        require(processes() == base['processes'], 'Formal/admin process changed before cutover')
        if weather_routing:
            weather_route = '/api/auth/guided/trial-atmosphere'
            status, data, _ = http(weather_route, 5298)
            require(status == 401 and json.loads(data) == {'mode': 'none'}, 'Trial weather auth boundary is unavailable on 5298')
        if wake_routing:
            status, data, _ = http(wake_route, 5298, **wake_probe)
            require(status == 401 and json.loads(data) == {'egg': None}, 'Trial wake auth boundary is unavailable on 5298')
        if upgrade and not routing_changed:
            require(manifest['nginxCandidate'] == manifest['nginxOriginal'], 'Upgrade must preserve Nginx bytes')
        else:
            atomic_text(snippet, manifest['nginxCandidate'])
            try:
                run(['nginx', '-t'])
            except BaseException:
                atomic_text(snippet, manifest['nginxOriginal'])
                raise
            routed = True
            run(['systemctl', 'reload', 'nginx'])
        if routing_changed:
            # Nginx reload is asynchronous. Wait until a new TLS connection
            # reaches the ready exact location before switching the trial UI.
            probe_path, probe_args, probe_body = (wake_route, wake_probe, {'egg': None}) if wake_routing else (
                weather_route, {}, {'mode': 'none'})
            status = None
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline:
                try:
                    status, data, _ = http(probe_path, timeout=2, **probe_args)
                    if status == 401 and json.loads(data) == probe_body:
                        break
                except (OSError, ValueError):
                    pass
                time.sleep(0.25)
            else:
                raise RuntimeError(f'Public isolated route {probe_path} did not become ready (HTTP {status})')
        os.rename(TRIAL, rollback / 'web-v6')
        try:
            os.rename(candidate, TRIAL)
        except BaseException:
            os.rename(rollback / 'web-v6', TRIAL)
            raise
        swapped = True
        require(json.loads(http('/scene/step-trial/scene-release.json')[1]) == release, 'Public trial release differs')
        require(hashlib.sha256(http('/scene/step-trial/' + release['mainFile'])[1]).hexdigest() == release['mainSha256'], 'Public main differs')
        require(release['bootstrapFile'].encode() in http('/scene/step-trial/index.html')[1], 'Public bootstrap differs')
        require(http('/internal/step-trial-health')[0] == 404, 'Internal trial health leaked publicly')
        if routing_changed:
            status, data, _ = http(probe_path, **probe_args)
            require(status == 401 and json.loads(data) == probe_body,
                    f'Public trial auth boundary for {probe_path} is unavailable (HTTP {status})')
        for route in ['/api/auth/guided/step-oral', '/api/auth/guided/judge-open', '/api/auth/guided/lesson-review', '/api/auth/guided/address-prefetch']:
            require(http(route, method='POST', body=b'{}', headers={'Content-Type': 'application/json'})[0] == 401, 'Trial route auth boundary is unavailable: ' + route)
        ws = subprocess.run(['curl', '-sS', '--http1.1', '--max-time', '5', '-o', '/dev/null', '-w', '%{http_code}', '-H', 'Origin: https://www.pillrill.com', '-H', 'Connection: Upgrade', '-H', 'Upgrade: websocket', '-H', 'Sec-WebSocket-Version: 13', '-H', 'Sec-WebSocket-Key: MTIzNDU2Nzg5MDEyMzQ1Ng==', 'https://www.pillrill.com/api/auth/guided/live'], capture_output=True, text=True)
        require(ws.returncode == 0 and ws.stdout == '401', 'Public WebSocket authentication boundary unavailable')
        require(subprocess.run(['curl', '-ksS', '--max-time', '5', 'https://49.233.179.83/scene/'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode != 0, 'Retired IP unexpectedly serves the app')
        checks = []
        for entry in manifest['neural']['files']:
            name = entry['name']
            if not name.endswith(('.js', '.mjs', '.wasm', '.onnx')):
                continue
            status, _, headers = http('/scene/step-trial/trial-vad/' + manifest['neural']['key'] + '/' + name, method='HEAD', headers={'Accept-Encoding': 'gzip'})
            lowered = {k.lower(): v.lower() for k, v in headers.items()}
            expected = 'application/wasm' if name.endswith('.wasm') else 'application/octet-stream' if name.endswith('.onnx') else 'application/javascript'
            require(status == 200 and expected in lowered.get('content-type', '') and 'immutable' in lowered.get('cache-control', ''), 'VAD MIME/cache failure: ' + name)
            if entry['bytes'] >= 1024:
                require(lowered.get('content-encoding') == 'gzip', 'Missing VAD precompression: ' + name)
            checks.append(dict(name=name, mime=expected, gzip=lowered.get('content-encoding') == 'gzip'))
        lessons = [entry for entry in manifest['media'] if entry['path'].startswith('lessons/')]
        verify_public_media(manifest['media'])
        protect(base, snippet, manifest['nginxCandidate'], require_original_snippet=bool(upgrade) and not routing_changed)
        continuity_report = continuity.stop()
        require(continuity_report['failed'] == 0 and continuity_report['probes'] >= 2, 'Formal public availability interrupted')
        current_trial_process = processes((5298,))
        if upgrade and not frontend_only:
            require(current_trial_process != trial_process, 'Trial backend did not switch to the candidate')
        if frontend_only:
            require(current_trial_process == trial_process and digest(UNIT) == upgrade['unitSha256'] and
                    (INSTALL / 'current').resolve() == previous_current, 'Trial backend changed during frontend publication')
        else:
            run(['systemctl', 'enable', SERVICE])
        health = json.loads(http('/internal/step-trial-health', 5298)[1])
        require(health['productionLearningWrites'] == 0, 'Trial recorded a formal learning write')
        require(health['address']['cacheOnly'] is bool(manifest.get('nicknameCacheOnly')),
                'Trial nickname synthesis policy differs from the candidate')
        report = dict(published=True, release=release, backendContentSha256=backend['contentSha256'], trialPort=5298,
                      formalFilesProtected=base['formalTree']['files'], formalTree=base['formalTree'], formalBackendAndConfigHashesProtected=len(base['backendFiles']) - (0 if upgrade and not routing_changed else 1),
                      formalAndAdminProcesses=base['processes'], formalApiRestarts=0, formalAdminRestarts=0,
                      formalPublicContinuity=continuity_report,
                      modelContractUnchanged=True, modelCorsUnchanged=True, tlsUnchanged=True,
                      intentionalNginxChanges=[] if upgrade and not routing_changed else [str(snippet)], nonTrialNginxBytesUnchanged=True,
                      trialUpgrade=bool(upgrade), previousTrialRestorable=bool(upgrade),
                      frontendOnly=frontend_only, trialBackendRestarts=0 if frontend_only else 1 if upgrade else 0,
                      trialProcess=current_trial_process, previousTrialProcess=trial_process,
                      nicknameCacheIndependent=True, loginDatabaseReadOnly=True, productionLearningWrites=0,
                      previousClientAssetsRetained=True, registryVersions={pathlib.Path(e['path']).stem: e['sha256'] for e in lessons},
                      publicMediaFilesVerified=len(manifest['media']), neuralMimeChecks=checks,
                      rollbackDirectory=str(rollback), trialHealth=health)
        (rollback / 'published.json').write_text(json.dumps(report, indent=2) + '\n')
        print(json.dumps(report))
    except BaseException as original:
        continuity.stop()
        if routed:
            atomic_text(snippet, manifest['nginxOriginal'] if upgrade else manifest['nginxClosed'])
            run(['nginx', '-t'])
            run(['systemctl', 'reload', 'nginx'])
        if swapped:
            os.rename(TRIAL, rollback / 'failed-web')
            os.rename(rollback / 'web-v6', TRIAL)
        if service_switched:
            subprocess.run(['systemctl', 'stop', SERVICE], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if upgrade and service_switched:
            atomic_text(UNIT, (rollback / 'unit.previous.conf').read_text())
            link = INSTALL / '.current-rollback'
            require(not link.exists() and not link.is_symlink(), 'Concurrent trial rollback')
            link.symlink_to(previous_current, target_is_directory=True)
            os.replace(link, INSTALL / 'current')
            run(['systemctl', 'daemon-reload'])
            run(['systemctl', 'start', SERVICE])
        require(processes() == base['processes'], 'Formal process protection failed during rollback')
        # No raw provider error, token, env or recording bytes enter the report.
        raise RuntimeError('Publication failed; trial ' + ('routing restored' if upgrade and routed else 'APIs closed' if routed else 'routing unchanged') + '; formal/admin processes unchanged: ' + type(original).__name__ + ': ' + str(original)[:250]) from None


if __name__ == '__main__':
    main(pathlib.Path(sys.argv[1]).resolve())
