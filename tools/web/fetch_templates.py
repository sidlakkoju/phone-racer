"""Extracts some of Godot's export templates without downloading all 1.3 GB.

    python3 fetch_templates.py <templates .tpz URL> <destination> <name prefix>

Reads the archive's directory with HTTP range requests, then fetches only the
templates whose names start with the prefix (and version.txt).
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
    for info in archive.infolist():
        name = os.path.basename(info.filename)
        if name.startswith(prefix) or name == "version.txt":
            print(f"  {name} ({info.file_size // 1024} KB)")
            with archive.open(info) as src, open(os.path.join(dest, name), "wb") as out:
                out.write(src.read())


if __name__ == "__main__":
    main()
