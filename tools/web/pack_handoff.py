#!/usr/bin/env python3
"""Let MEMFS take the core pack's downloaded ArrayBuffer in the web export."""
from pathlib import Path
import sys


def handoff(loader):
    # Godot's URL preloader owns the result of Response.arrayBuffer(). Buffers
    # passed to preloadFile by the caller go through a separate queue entry.
    download = "path: destPath || pathOrBuffer,"
    copy = "me.rtenv['copyToFS'](file.path, file.buffer);"
    if loader.count(download) != 1 or loader.count(copy) != 1:
        sys.exit("pack_handoff: expected the Godot 4.8 URL preload and file copy in index.js")

    # Only the root-level main pack can skip copyToFS and its directory creation.
    # The queue is cleared immediately after this loop, before callMain.
    loader = loader.replace(download, "source: pathOrBuffer, " + download)
    write = """const fs = me.rtenv['FS'];
if (file.source && file.source === file.path && file.path === me.config.mainPack &&
		!file.path.includes('/') && typeof fs?.writeFile === 'function') {
	fs.writeFile(file.path, new Uint8Array(file.buffer), { canOwn: true });
} else {
	me.rtenv['copyToFS'](file.path, file.buffer);
}"""
    return loader.replace(copy, write.replace("\n", "\n" + "\t" * 7))


if __name__ == "__main__":
    path = Path(sys.argv[1])
    path.write_text(handoff(path.read_text()))
