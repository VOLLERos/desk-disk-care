"""Build a private, reproducible test home. Every invocation uses a new directory."""
import json
import os
import plistlib
import tempfile
import stat
import sys
import time
import uuid
from pathlib import Path

root = Path(__file__).resolve().parent / "runs"
root.mkdir(exist_ok=True)
home = Path(tempfile.mkdtemp(prefix="sample-", dir=root))
def write(name, content):
    file = home / name
    file.parent.mkdir(exist_ok=True, parents=True)
    file.write_bytes(content)
    return file

write(".diskcare-fixture", b"DiskCare integration fixture\n")
app = "Applications/HarborSample.app/Contents/"
bundle = "org.example.harborsample"
write(app+"Info.plist", plistlib.dumps(dict(CFBundleIdentifier=bundle, CFBundleName="HarborSample", CFBundlePackageType="APPL", CFBundleShortVersionString="1.2", CFBundleExecutable="HarborSample", CFBundleDevelopmentRegion="en")))
write(app+"MacOS/HarborSample", b"#!/bin/sh\nexit 0\n").chmod(0o755)
for language in ["en", "eo"]:
    write(app+"Resources/"+language+".lproj/Localizable.strings", b'"hello" = "hello";\n')
write("Library/Caches/"+bundle+"/index.cache", b"c"*131072)
write("Library/Logs/"+bundle+"/sample.log", b"l"*16384)
write("Library/Preferences/"+bundle+".plist", plistlib.dumps({"Demo":True}))
write("Library/Application Support/"+bundle+"/setting.json", b'{"demo":true}\n')
write("Library/Application Support/org.example.shared/data", b"shared")
write("Library/Caches/org.example.removed/cache", b"orphan")
write("Library/Caches/com.apple.DiskCareSample/cache", b"system cache"*3000)
write("Library/Caches/CloudKit/cache", b"provider cache")
write("Library/Logs/HarborSample/session.log", b"running sample log"*2000)
write("Documents/航线草稿.txt", "测试文稿".encode())
job = "org.example.diskcare.fixture"
write("Library/LaunchAgents/"+job+".plist", plistlib.dumps(dict(Label=job,ProgramArguments=["/usr/bin/true"])))
data = b"ocean current\n"*2000
write("Downloads/Harbor/reading.txt", data)
write("Downloads/Archive/copy.txt", data)
write("Downloads/East/same.txt", b"east!")
write("Downloads/West/same.txt", b"west!")
inode = write("Downloads/Harbor/linked-a", b"x"*9000)
os.link(inode, inode.with_name("linked-b"))
write("Downloads/.cloud.icloud", b"skip marker")
os.symlink("Harbor",home/"Downloads"/"folder-link")
old = write("Downloads/Archive/old.log", b"old")
os.utime(old, (time.time()-200*86400,)*2)
with write("Downloads/Archive/large.bin", b"head").open("r+b") as f:
    f.truncate(110*1024*1024)
if "--ui" in sys.argv:
    # Two old-format receipts in a private mock bin. Never empty the macOS Trash.
    def stamp(file):
        s = file.lstat()
        sec, nanos = divmod(s.st_mtime_ns, 10**9)
        return dict(device=s.st_dev, inode=s.st_ino, type=stat.S_IFMT(s.st_mode),
                    size=s.st_size, sec=sec, nanos=nanos)

    for filename, missing_parent in [("旧航线.txt", False), ("速记.txt", True)]:
        parent = home / ("旧项目" if missing_parent else "Documents")
        parent.mkdir(exist_ok=True)
        item = write("测试废纸篓/" + filename, b"sample")
        key = str(uuid.uuid4())
        receipt = dict(id=key, original=(parent / filename).as_uri(), identity=stamp(item),
                       parent=stamp(parent), bin=item.parent.as_uri(), time=0,
                       trashed=item.as_uri(), restored=False)
        write("Library/Application Support/磁盘管家/恢复记录/" + key + ".json", json.dumps(receipt).encode())
        if missing_parent:
            parent.rmdir()
        else:
            item.unlink()
print(home)
