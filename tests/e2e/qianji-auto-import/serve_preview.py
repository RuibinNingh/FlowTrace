"""Loopback host using the real small-import parser, without DB or account access."""
from email import policy
from email.parser import BytesParser
from functools import partial
import hashlib
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path

from flowtrace_server.imports.parsers import ImportFormatError
from flowtrace_server.imports.qianji_template import inspect_mapping_requirements


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cross-Origin-Opener-Policy', 'same-origin')
        self.send_header('Cross-Origin-Embedder-Policy', 'require-corp')
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()

    def do_POST(self):
        if self.path != '/preview-parse':
            self.send_error(404)
            return
        length = int(self.headers['Content-Length'])
        if not 0 < length < 6 * 1024 * 1024:
            self.send_error(413)
            return
        message = BytesParser(policy=policy.default).parsebytes(
            b'Content-Type: ' + self.headers['Content-Type'].encode() + b'\r\n\r\n' + self.rfile.read(length))
        parts = {part.get_param('name', header='content-disposition'): part.get_payload(decode=True)
                 for part in message.iter_parts()}
        source = parts['file']
        kind = parts['format'].decode()
        if kind not in ('qianji_xlsx', 'qianji_csv'):
            self.send_error(422)
            return
        errors = []
        try:
            inspect_mapping_requirements(source, kind)
        except ImportFormatError as error:
            errors.append({'row': error.row, 'field': error.field, 'code': error.code})
        result = {'format': kind, 'source_sha256': hashlib.sha256(source).hexdigest(),
                  'document': None, 'errors': errors, 'mapping_requirements': [], 'attachment_sources': []}
        encoded = json.dumps(result).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[3]
    directory = Path(
        os.environ.get(
            'FLOWTRACE_QIANJI_PREVIEW_DIR',
            str(root / 'work/flowtrace-dev/qianji-auto-import-preview'),
        )
    )
    ThreadingHTTPServer(('127.0.0.1', 18208), partial(Handler, directory=directory)).serve_forever()
