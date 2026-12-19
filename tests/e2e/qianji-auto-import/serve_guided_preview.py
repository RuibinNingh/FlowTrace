"""Loopback UI fixture: real file parsing, in-memory stage/job simulation, no DB."""
from functools import partial
from pathlib import Path
from urllib.parse import urlparse, parse_qs
from uuid import uuid4
from http.server import ThreadingHTTPServer
import hashlib
import json
import os

from serve_preview import Handler as SmallHandler
from flowtrace_server.imports.parsers import digest
from flowtrace_server.imports.staging_parsers import open_stage_source
from flowtrace_server.imports.staging_schemas import StageMapping

STAGES = {}
STAMP = '2026-11-15T00:00:00Z'


def parse(stage):
    with open_stage_source(stage['source'], stage['format'], StageMapping.model_validate(stage['mapping']), check_budget=lambda: None) as source:
        rows = list(source.rows)
    definitions = {row.defined_source_id for row in rows if row.defined_source_id}
    refs = {}
    for row in rows:
        for item in row.requirements:
            if item.source_kind == 'identifier' and item.source_key in definitions:
                continue
            refs.setdefault(item.identity, item)
    stage['requirements'] = [dict(position=i, kind=ref.kind, source_kind=ref.source_kind,
        source_key=ref.source_key, resource_type=ref.resource_type, first_line=ref.first_line,
        attachment_source=None) for i, ref in enumerate(refs.values(), 1)]
    stage['rows'] = [dict(position=row.position, source_line=row.source_line,
        source_id=row.row.source_id if row.row else None, row=row.row.model_dump(mode='json') if row.row else None,
        target_entity_id=None, status='invalid' if row.errors else 'parsed', warning=None, errors=list(row.errors)) for row in rows]
    stage['status'] = 'parsed'


def status(stage):
    return dict(stage_id=stage['stage_id'], batch_id=stage['batch_id'], stage_version=stage['version'],
        format=stage['format'], status=stage['status'], expected_bytes=stage['expected_bytes'],
        received_bytes=len(stage['source']), received_chunks=stage['chunks'], row_count=len(stage.get('rows', [])),
        error_count=sum(len(row['errors']) for row in stage.get('rows', [])), preview_hash=stage.get('preview_hash'),
        parse_job_id=stage.get('parse_job'), preview_job_id=stage.get('preview_job'), apply_job_id=stage.get('apply_job'), undo_job_id=None,
        created_at=STAMP, updated_at=STAMP, expires_at='2026-12-15T00:00:00Z', source_released=False, source_released_at=None,
        requirements_version=stage['version'] if 'requirements' in stage else None,
        requirements_hash=digest(stage['requirements']) if 'requirements' in stage else None,
        requirements_count=len(stage.get('requirements', [])), mapping_hash=digest(stage['mapping']))


class Handler(SmallHandler):
    def send_json(self, value, code=200):
        encoded = json.dumps(value, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def do_GET(self):
        if self.path.startswith('/preview-stage/'):
            self.stage_request('GET')
        else:
            super().do_GET()

    def do_POST(self):
        if self.path.startswith('/preview-stage/'):
            self.stage_request('POST')
        else:
            super().do_POST()

    def do_PUT(self):
        self.stage_request('PUT')

    def stage_request(self, method):
        uri = urlparse(self.path)
        parts = uri.path.split('/import-stages')[-1].strip('/').split('/')
        length = int(self.headers.get('Content-Length', '0'))
        if length > 51 * 1024 * 1024:
            self.send_error(413)
            return
        raw = self.rfile.read(length) if length else b''
        if not parts[0] and method == 'POST':
            body = json.loads(raw)
            stage = body | dict(version=1, batch_id=str(uuid4()), mapping=StageMapping.model_validate(body['mapping']).model_dump(mode='json'), source=b'', chunks=0, status='uploading')
            STAGES[body['stage_id']] = stage
            self.send_json(dict(stage_id=stage['stage_id'], batch_id=stage['batch_id'], stage_version=1,
                chunk_bytes=524288, expected_chunks=(stage['expected_bytes'] + 524287) // 524288, expires_at='2026-12-15T00:00:00Z'))
            return
        stage = STAGES.get(parts[0])
        if stage is None:
            self.send_json({'error': 'not_found'}, 404)
            return
        action = parts[1] if len(parts) > 1 else ''
        if method == 'GET' and action == '':
            if stage['status'] == 'uploaded':
                parse(stage)
            self.send_json(status(stage))
        elif method == 'PUT' and action == 'chunks':
            index = int(parts[2])
            stage['source'] += raw
            stage['chunks'] += 1
            self.send_json(dict(stage_id=stage['stage_id'], stage_version=stage['version'], chunk_index=index,
                chunk_sha256=hashlib.sha256(raw).hexdigest(), size_bytes=len(raw), next_chunk_index=index+1,
                received_bytes=len(stage['source']), expected_bytes=stage['expected_bytes'], replayed=False))
        elif method == 'POST' and action == 'seal':
            assert hashlib.sha256(stage['source']).hexdigest() == stage['source_sha256']
            stage['status'] = 'uploaded'
            stage['parse_job'] = str(uuid4())
            self.send_json(dict(stage_id=stage['stage_id'], stage_version=stage['version'], job_id=stage['parse_job'], status='uploaded'))
        elif method == 'GET' and action == 'jobs':
            self.send_json(dict(stage_id=stage['stage_id'], stage_version=stage['version'], jobs=[dict(action=action, job_id=stage[f'{action}_job'], stage_version=stage['version'], status='succeeded', attempt=1, error_code=None, available_at=STAMP, lease_until=None) for action in ('parse', 'preview', 'apply') if f'{action}_job' in stage]))
        elif method == 'GET' and action == 'requirements':
            self.send_json(dict(stage_id=stage['stage_id'], stage_version=stage['version'], requirements_hash=digest(stage['requirements']), items=stage['requirements'], has_more=False, next_cursor=None))
        elif method == 'PUT' and action == 'mapping':
            stage['mapping'] = StageMapping.model_validate(json.loads(raw)['mapping']).model_dump(mode='json')
            stage['version'] += 1
            parse(stage)
            self.send_json(status(stage))
        elif method == 'POST' and action in ('preview', 'apply'):
            stage[f'{action}_job'] = str(uuid4())
            if action == 'preview':
                stage['status'] = 'ready'
                stage['preview_hash'] = digest(stage['rows'])
                for row in stage['rows']:
                    if not row['errors']:
                        row['status'] = 'new'
            else:
                stage['status'] = 'applied'  # UI simulation; never writes any ledger.
            self.send_json(dict(stage_id=stage['stage_id'], stage_version=stage['version'], job_id=stage[f'{action}_job'], status='parsed' if action == 'preview' else 'applying'))
        elif method == 'GET' and action == 'rows':
            after = 100 if parse_qs(uri.query).get('cursor') else 0
            rows = stage['rows'][after:after+100]
            more = after + len(rows) < len(stage['rows'])
            self.send_json(dict(stage_id=stage['stage_id'], stage_version=stage['version'], rows=rows, has_more=more, next_cursor='next' if more else None))
        else:
            self.send_json({'error': 'preview_only'}, 422)


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[3]
    directory = Path(os.environ['FLOWTRACE_QIANJI_PREVIEW_DIR'])
    ThreadingHTTPServer(('127.0.0.1', 18208), partial(Handler, directory=directory)).serve_forever()
