"""Validate the NEMESIS installer, package contents and APK signature."""
import configparser
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

def ini(data):
    conf = configparser.ConfigParser(interpolation=None)
    conf.read_string(data.decode('utf-8'))
    return conf

root = Path(sys.argv[1] if len(sys.argv) > 1 else 'out')
install = ini((root / 'NEMESIS.data').read_bytes())['nemesis']
assert install['type'] == 'install' and install['version'] == '1.0'
rel = install['path']
assert rel == 'network.socks5.zip'
assert {p.name for p in root.iterdir() if not p.name.startswith('.')} == {'NEMESIS.data', rel}

with ZipFile(root / rel) as z, TemporaryDirectory() as tmp:
    assert z.testzip() is None
    c = ini(z.read('NEMESIS.data'))
    assert set(c.sections()) == {'nemesis', 'app.0', 'service.0'}
    meta, app, svc = c['nemesis'], c['app.0'], c['service.0']
    assert meta['version'] == '1.2' and meta['os'] == '*S5W_M*'
    assert meta['id']=='network.socks5' and meta['type']=='application,service'
    assert re.fullmatch(r'\d+(\.\d+)*',meta['package-version'])
    assert len(meta['short-desc'].strip('"'))<=64 and len(meta['detailed-desc'].strip('"'))<=256
    assert app['kind'] == 'apk' and app['path'] == 'app/Proxy.apk'
    assert svc['name'] == 'proxy' and svc['path'] == 'svc/start.sh'
    assert svc['kind'] == 'sh' and svc['uid'] == 'root' and svc['mode'] == 'restart'
    assert meta['postinstall'] == 'svc/install.sh' and meta['preuninstall'] == 'svc/remove.sh'
    scripts=[svc['path'],meta['postinstall'],meta['preuninstall']]
    expected=['NEMESIS.data','NOTICE.txt',app['path'],'bin/proxy','bin/tunnel']+scripts
    assert sorted(z.namelist())==sorted(expected)
    for name in z.namelist():
        assert re.fullmatch('[A-Za-z0-9][A-Za-z0-9_./-]*',name) and '..' not in name
        info = z.getinfo(name)
        assert info.file_size > 0 and info.compress_type in (0, 8)
        if name in scripts or name=='NEMESIS.data':
            assert z.read(name)==(Path('package')/name).read_bytes()
        if name in scripts or name.startswith('bin/'):
            assert info.external_attr >> 16 & 0o111
        if name.startswith('bin/'):
            data=z.read(name)
            assert data[:6]==b'\x7fELF\x01\x01' and data[18:20]==b'\x28\x00'
    for name in scripts:
        script=z.read(name)
        assert script.startswith(b'#!/system/bin/sh\n') and b'\r' not in script
        assert b'/data/nemesis/apps/network.socks5' in script
        assert b'remount rw' not in script
        subprocess.run(['sh','-n'],input=script,check=True)
    assert b'exec ./bin/proxy cleanup' in z.read(meta['preuninstall'])
    apk=z.extract(app['path'], tmp)
    out=subprocess.check_output(['aapt','dump','badging',apk],text=True)
    assert "sdkVersion:'19'" in out and "targetSdkVersion:'19'" in out
    pkg,activity=app['component'].split('/')
    assert pkg==app['package'] and "package: name='"+pkg+"'" in out
    assert "launchable-activity: name='"+pkg+activity+"'" in out
    subprocess.run(['zipalign','-c','4',apk],check=True)
    subprocess.run(['apksigner','verify','--min-sdk-version','19',apk],check=True)
print("USB contents, package members, executable modes, ARM binaries, shell syntax, APK and launch component passed")
