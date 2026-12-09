"""Run the service from the candidate tree with payload sizes in its HTTP log."""

import sys
from pathlib import Path
from urllib.parse import urlsplit

sys.path.insert(0, str(Path(sys.argv.pop(1)) / "service"))
import server


class EvidenceHandler(server.Handler):
    def log_request(self, code="-", size="-"):
        super().log_request(code, size)
        if self.command == "PATCH" and urlsplit(self.path).path == "/me":
            self.log_message("PATCH /me request-body-bytes=%s status=%s", self.headers.get("Content-Length"), code)


if __name__ == "__main__":
    server.Handler = EvidenceHandler
    server.main()
