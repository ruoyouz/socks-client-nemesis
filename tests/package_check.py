"""Check the built artifacts and the USB install layout against 05-Packages.md."""
import configparser
from pathlib import Path
import re
import subprocess
from zipfile import ZipFile

def ini(z):
    conf = configparser.ConfigParser()
    conf.read_string(z.read('NEMESIS.data').decode())
    return conf

root = Path('usb')
with ZipFile('network.socks5-usb.zip') as bundle:
    assert bundle.testzip() is None
    install = ini(bundle)['nemesis']
    assert install['type'] == 'install' and install['version'] == '1.0'
    rel = install['path']
    assert rel == 'packages/network.socks5.zip'
    assert sorted(bundle.namelist()) == ['NEMESIS.data',rel]
    for name in bundle.namelist():
        assert bundle.read(name) == (root / name).read_bytes()

with ZipFile(root / rel) as z:
    assert z.testzip() is None
    c = ini(z)
    meta, app, svc = c['nemesis'], c['app.0'], c['service.0']
    assert meta['id']=='network.socks5' and meta['type']=='application,service'
    assert re.fullmatch(r'\d+(\.\d+)*',meta['package-version'])
    assert len(meta['short-desc'].strip('"'))<=64 and len(meta['detailed-desc'].strip('"'))<=256
    assert svc['name']=='proxy'
    scripts=[svc['path'],meta['postinstall'],meta['preuninstall']]
    expected=['NEMESIS.data','NOTICE.txt',app['path'],'bin/proxy','bin/tunnel']+scripts
    assert sorted(z.namelist())==sorted(expected)
    for name in z.namelist():
        assert re.fullmatch('[A-Za-z0-9][A-Za-z0-9_./-]*',name) and '..' not in name
        assert z.read(name)==(Path('package')/name).read_bytes()
        if name in scripts or name.startswith('bin/'):
            assert z.getinfo(name).external_attr >> 16 & 0o111
        if name.startswith('bin/'):
            data=z.read(name)
            assert data[:6]==b'\x7fELF\x01\x01' and data[18:20]==b'\x28\x00'
    for name in scripts:
        script=z.read(name)
        assert script.startswith(b'#!/system/bin/sh\n') and b'\r' not in script
        assert b'/data/nemesis/apps/network.socks5' in script
        subprocess.run(['sh','-n'],input=script,check=True)
    assert b'exec ./bin/proxy cleanup' in z.read(meta['preuninstall'])
    apk=str(Path('package')/app['path'])
    out=subprocess.check_output(['aapt','dump','badging',apk],text=True)
    assert "sdkVersion:'19'" in out and "targetSdkVersion:'19'" in out
    pkg,activity=app['component'].split('/')
    assert pkg==app['package'] and "package: name='"+pkg+"'" in out
    assert "launchable-activity: name='"+pkg+activity+"'" in out
    subprocess.run(['zipalign','-c','4',apk],check=True)
    subprocess.run(['apksigner','verify','--min-sdk-version','19',apk],check=True)
print("USB contents, package members, executable modes, ARM binaries, shell syntax, APK and launch component passed")
