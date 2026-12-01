"""Quarantine only the verified, never-routed 20261201-v8 failed trial install.

Default is a read-only preflight. --apply requires the operator's explicit
recovery authorization. No file is recursively deleted, no formal/admin process
is stopped, and the live V6 trial directory and Nginx are never moved or edited.
"""
import importlib.util
import json
import os
import pathlib
import re
import subprocess
import sys

EXPECTED_BACKEND = 'b1ae4e2fb32cd48b95132f6f080c60ae5ab6465481273dec389851a1469a0d0a'
EXPECTED_MAIN = '3d4ae1921d212001662a9388260d06aa7c9f89e192d36d3acf8bcae6d34b6d8e'
EXPECTED_MEDIA = '4992a6a4e776c87adef0f35ef243f012055cb733bbce7900653dd68553938eda'
IDENTIFIER = 'step-trial-20261201-v8-b1ae4e2fb32c'


def main(upload, apply=False):
    if upload != pathlib.Path('/root/snow-step-natural-' + IDENTIFIER):
        raise RuntimeError('Recovery is restricted to the reviewed failed upload')
    spec = importlib.util.spec_from_file_location('trial_installer_for_guards', upload / 'apply.py')
    guards = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(guards)
    require, digest = guards.require, guards.digest
    manifest = json.loads((upload / 'manifest.json').read_text())
    require(manifest['backend']['contentSha256'] == EXPECTED_BACKEND, 'Wrong failed backend')
    require(manifest['release']['mainSha256'] == EXPECTED_MAIN, 'Wrong failed frontend')
    require(manifest['verification']['mediaManifestSha256'] == EXPECTED_MEDIA, 'Wrong frozen media')
    require(manifest['release']['revision'] == 'step-trial-20261201-v8', 'Wrong failed revision')
    base, backend = manifest['baseline'], manifest['backend']
    snippet = pathlib.Path(manifest['snippetPath'])
    guards.protect(base, snippet, manifest['nginxOriginal'])
    require(json.loads((guards.TRIAL / 'scene-release.json').read_text()) == base['trialRelease'], 'Live V6 trial changed')
    quarantine = guards.INSTALL / 'recovery' / IDENTIFIER
    require(guards.INSTALL.resolve() == guards.INSTALL and quarantine.parent.resolve() == quarantine.parent, 'Unsafe recovery parent')
    status = subprocess.run(['systemctl', 'show', guards.SERVICE, '-p', 'ActiveState', '-p', 'SubState'], capture_output=True, text=True)
    state = status.stdout
    no_unit_after_recovery = not guards.UNIT.exists() and (quarantine / 'recovery-plan.json').is_file()
    require(status.returncode == 0 or no_unit_after_recovery, 'Cannot establish trial service state')
    require('ActiveState=active' not in state and 'ActiveState=activating' not in state and 'SubState=running' not in state, 'Trial service is active')
    require((('ActiveState=inactive' in state or 'ActiveState=failed' in state) and 'SubState=running' not in state) or no_unit_after_recovery, 'Trial service is active')
    require(re.search(r':5298\s', guards.run(['ss', '-ltnp'])) is None, 'Trial port 5298 is occupied')
    destination = guards.INSTALL / 'releases' / IDENTIFIER
    staged = guards.FORMAL / ('.step-natural-web-' + IDENTIFIER)
    rollback = guards.INSTALL / 'rollback' / IDENTIFIER
    current = guards.INSTALL / 'current'
    require(not quarantine.is_symlink(), 'Unsafe recovery directory')
    moves = [(guards.UNIT, quarantine / 'unit.failed.conf', 'unit'),
             (destination, quarantine / 'backend', 'backend'),
             (staged, quarantine / 'web-staged', 'web'),
             (rollback, quarantine / 'rollback-prepared', 'rollback')]
    def present(source, target):
        require(not (source.exists() and target.exists()), 'Concurrent duplicate recovery source')
        require(source.exists() or target.exists(), 'Missing verified recovery source')
        return source if source.exists() else target
    selected = {kind: present(source, target) for source, target, kind in moves}
    require(not any(file.is_symlink() for file in selected.values()), 'Recovery source is an unexpected link')
    prepared = selected['rollback']
    require(prepared.resolve().is_relative_to(guards.INSTALL), 'Unsafe prepared rollback directory')
    require({p.name for p in prepared.iterdir()} == {'nginx.original.conf', 'nginx.closed.conf', 'unit.conf'} and
            not any(p.is_symlink() for p in prepared.iterdir()), 'Rollback contains live/previous frontend or unexpected data')
    require((prepared / 'nginx.original.conf').read_text() == manifest['nginxOriginal'], 'Original Nginx backup differs')
    require((prepared / 'nginx.closed.conf').read_text() == manifest['nginxClosed'], 'Rollback Nginx backup differs')
    old_unit = (prepared / 'unit.conf').read_text()
    require(selected['unit'].read_text() == old_unit and
            'ExecStart=' + guards.NODE + ' --no-warnings /opt/snow-step-trial/current/step-trial-server.mjs' in old_unit,
            'Trial unit does not match the exact failed unit')
    installed = selected['backend']
    require(json.loads((installed / 'backend-manifest.json').read_text())['contentSha256'] == EXPECTED_BACKEND, 'Installed backend manifest differs')
    for entry in backend['files']:
        file = installed / entry['path']
        require(not file.is_symlink() and file.stat().st_size == entry['bytes'] and digest(file) == entry['sha256'], 'Installed trial backend changed: ' + entry['path'])
    require((installed / 'node_modules').is_symlink() and (installed / 'node_modules').resolve() == guards.FORMAL / 'node_modules', 'Unexpected dependency link')
    credential = installed / '.secrets/tencent.json'
    require(credential.is_symlink() and credential.resolve() == guards.FORMAL / '.secrets/tencent.json', 'Unexpected credential link')
    allowed_backend = {entry['path'] for entry in backend['files']} | {'backend-manifest.json', '.secrets/tencent.json'}
    actual_backend = {p.relative_to(installed).as_posix() for p in installed.rglob('*') if p.is_file()}
    require(actual_backend == allowed_backend, 'Unexpected installed trial data')
    expected_web = {entry['path']: (entry['bytes'], entry['sha256']) for entry in manifest['webFiles']}
    def expected_retained(source, relative):
        require(source.is_file() and not source.is_symlink(), 'Unsafe retained V6 source')
        value = (source.stat().st_size, digest(source))
        require(relative not in expected_web or expected_web[relative] == value, 'Immutable retained-asset collision')
        expected_web[relative] = value
    for field in ['mainFile', 'bootstrapFile', 'indexFile']:
        for suffix in ['', '.gz']:
            name = base['trialRelease'][field] + suffix
            if (guards.TRIAL / name).exists():
                expected_retained(guards.TRIAL / name, name)
    neural = json.loads((guards.TRIAL / 'trial-runtime-assets.json').read_text())
    require(re.fullmatch('[a-f0-9]{16}', neural['key']) is not None, 'Unsafe live VAD key')
    for source in (guards.TRIAL / 'trial-vad' / neural['key']).iterdir():
        expected_retained(source, 'trial-vad/' + neural['key'] + '/' + source.name)
    for source in (guards.TRIAL / 'assets/step-trial/media').glob('*.mp3'):
        expected_retained(source, 'assets/step-trial/media/' + source.name)
    web = selected['web']
    require(not any(p.is_symlink() for p in web.rglob('*')), 'Staged frontend has unexpected links')
    actual_web = {p.relative_to(web).as_posix(): (p.stat().st_size, digest(p)) for p in web.rglob('*') if p.is_file()}
    require(actual_web == expected_web, 'Staged trial web differs from candidate plus retained immutable V6 assets')
    plan = dict(schema='snow-speaks.failed-trial-recovery/1', identifier=IDENTIFIER,
                backendContentSha256=EXPECTED_BACKEND, releaseMainSha256=EXPECTED_MAIN,
                moves=[dict(source=str(source), target=str(target), kind=kind) for source, target, kind in moves],
                currentLink=str(current), currentTarget=str(destination))
    plan_file = quarantine / 'recovery-plan.json'
    if current.is_symlink():
        require(os.readlink(current) == str(destination), 'Current link points at another release')
    else:
        require(not current.exists() and plan_file.is_file() and json.loads(plan_file.read_text()) == plan, 'Missing current link without an exact recovery plan')
    report = dict(passed=True, readOnly=not apply, candidateHash=EXPECTED_BACKEND, formalFiles=base['formalTree']['files'],
                  formalAndAdminProcesses=guards.processes(), formalNginxAndLiveV6Unchanged=True,
                  candidateBackendVerified=True, stagedWebVerified=True, quarantine=str(quarantine),
                  moves=plan['moves'], realAccountsAndCacheTouched=False, recoveryApplied=False)
    if not apply:
        print(json.dumps(report))
        return
    quarantine.mkdir(parents=True, exist_ok=True)
    if plan_file.exists():
        require(json.loads(plan_file.read_text()) == plan, 'Recovery plan changed')
    else:
        plan_file.write_text(json.dumps(plan, indent=2) + '\n')
    # Save links only; never traverse/delete the real dependency or credential
    # targets. Renaming the stopped trial's directory preserves all evidence.
    if current.is_symlink():
        current.unlink()
    for source, target, kind in moves:
        if target.exists():
            require(not source.exists(), 'Recovery target collision')
            continue
        require(source.exists() and source.parent.stat().st_dev == target.parent.stat().st_dev, 'Recovery move is not an atomic same-filesystem rename')
        os.rename(source, target)
    guards.run(['systemctl', 'daemon-reload'])
    guards.protect(base, snippet, manifest['nginxOriginal'])
    require(json.loads((guards.TRIAL / 'scene-release.json').read_text()) == base['trialRelease'], 'Live V6 changed during recovery')
    require(guards.processes() == base['processes'], 'Formal or admin process changed during recovery')
    report.update(readOnly=False, recoveryApplied=True, originalInstallerCanRetry=True)
    (quarantine / 'recovery-result.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report))


if __name__ == '__main__':
    main(pathlib.Path(sys.argv[1]).resolve(), '--apply' in sys.argv[2:])
