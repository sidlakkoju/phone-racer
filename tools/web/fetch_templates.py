"""Extracts some of Godot's export templates without downloading all 1.3 GB.

    python3 fetch_templates.py <templates .tpz URL> <destination> <name prefix>

Reads the archive's directory with HTTP range requests, then fetches only the
templates whose names start with the prefix (and version.txt). The build scripts
take a file that exists as installed, so each one appears only when it is complete.
Runs on Python 3.9, the version Xcode includes.
"""
import io
import os
import sys
import urllib.request
import zipfile


class RangeFile(io.RawIOBase):
    def __init__(self, url):
        self.url = url
        self.pos = 0
        head = urllib.request.urlopen(urllib.request.Request(url, method="HEAD"))
        self.size = int(head.headers["Content-Length"])

    def readable(self):
        return True

    def seekable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, offset, whence=0):
        self.pos = [offset, self.pos + offset, self.size + offset][whence]
        return self.pos

    def readinto(self, buffer):
        if self.pos >= self.size or len(buffer) == 0:
            return 0
        end = min(self.size, self.pos + len(buffer)) - 1
        request = urllib.request.Request(self.url, headers={"Range": f"bytes={self.pos}-{end}"})
        data = urllib.request.urlopen(request).read()
        buffer[: len(data)] = data
        self.pos += len(data)
        return len(data)


def main():
    url, dest, prefix = sys.argv[1:4]
    os.makedirs(dest, exist_ok=True)
    archive = zipfile.ZipFile(io.BufferedReader(RangeFile(url), buffer_size=1 << 20))
    members = [(os.path.basename(info.filename), info) for info in archive.infolist()]
    if not any(name.startswith(prefix) for name, _ in members):
        sys.exit(f"No template in {url} starts with {prefix}")
    members.sort(key=lambda member: member[0] != "version.txt")  # first, so a template never lacks it
    for name, info in members:
        if name.startswith(prefix) or name == "version.txt":
            print(f"  {name} ({info.file_size // 1024} KB)")
            data = archive.read(info)  # checks the length and CRC
            part = os.path.join(dest, f".{name}.{os.getpid()}.part")
            try:
                with open(part, "wb") as out:
                    out.write(data)
                os.replace(part, os.path.join(dest, name))
            finally:
                if os.path.exists(part):
                    os.remove(part)


if __name__ == "__main__":
    main()
