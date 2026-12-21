#!/usr/bin/env python3
"""#27 RES-10: real authenticated HTTP request, lost acknowledgement, and readback.
Only runs against the disposable CI stack after ci-local-draft-race.sh.
"""
import http.client
import json
import os
import re
import socket
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import urlsplit
from uuid import UUID


LAB = 'f2700000-0000-4000-8000-000000000001'
PROJECT = 'f2700000-0000-4000-8000-000000000010'
DEPT = 'f2700000-0000-4000-8000-000000000007'
CONFIG = 'f2700000-0000-4000-8000-000000000014'
SAMPLES = ('f2700000-0000-4000-8000-000000000018', 'f2700000-0000-4000-8000-000000000019')
RESULTS = ('f2700000-0000-4000-8000-000000000020', 'f2700000-0000-4000-8000-000000000021')
RPC = '/rest/v1/rpc/save_draft_results_for_actor'


def request(host, port, method, path, headers, payload=None):
    conn = http.client.HTTPConnection(host, port, timeout=30)
    try:
        body = None if payload is None else json.dumps(payload).encode()
        conn.request(method, path, body=body, headers=headers)
        response = conn.getresponse()
        return response.status, json.loads(response.read())
    finally:
        conn.close()


def dropped_request(host, port, headers, payload, forward):
    """The client gets a real disconnected TCP socket, not a mocked exception.
    In forward mode the upstream RPC must return success before we drop its reply.
    """
    events = []
    errors = []

    class DropReply(BaseHTTPRequestHandler):
        def log_message(self, *_args):
            pass

        def do_POST(self):
            try:
                assert self.path == RPC
                raw = self.rfile.read(int(self.headers['Content-Length']))
                assert json.loads(raw) == payload
                if forward:
                    forwarded = {key: self.headers[key] for key in headers}
                    events.append(request(host, port, 'POST', RPC, forwarded, json.loads(raw)))
                else:
                    events.append('not forwarded')
            except Exception as exc:
                errors.append(type(exc).__name__)
            finally:
                self.close_connection = True
                self.connection.shutdown(socket.SHUT_RDWR)

    with HTTPServer(('127.0.0.1', 0), DropReply) as server:
        server.timeout = 10
        thread = threading.Thread(target=server.handle_request, daemon=True)
        thread.start()
        try:
            request('127.0.0.1', server.server_port, 'POST', RPC, headers, payload)
        except http.client.RemoteDisconnected:
            pass
        else:
            raise AssertionError('Client unexpectedly received an acknowledgement')
        finally:
            thread.join(timeout=35)
        assert not thread.is_alive() and not errors and len(events) == 1, 'Fault injection failed'
    return events[0]


def main():
    assert os.environ.get('CI') == 'true' and os.environ.get('GITHUB_ACTIONS') == 'true'
    status = json.loads(subprocess.check_output(['supabase', 'status', '-o', 'json'], stderr=subprocess.DEVNULL))
    url = urlsplit(status['API_URL'])
    assert url.scheme == 'http' and url.hostname in ('127.0.0.1', 'localhost') and url.port and not url.path.strip('/')
    key = status.get('ANON_KEY') or status['PUBLISHABLE_KEY']
    headers = {'apikey': key, 'Content-Type': 'application/json'}
    credentials = {'email': 'ci-draft-interruption@lablogic.test', 'password': os.environ['TEST_PASSWORD']}
    code, body = request(url.hostname, url.port, 'POST', '/auth/v1/signup', headers, credentials)
    assert code == 200, 'Synthetic signup failed'
    actor = str(UUID((body.get('user') or body)['id']))
    code, body = request(url.hostname, url.port, 'POST', '/auth/v1/token?grant_type=password', headers, credentials)
    assert code == 200 and body.get('access_token'), 'Synthetic analyst sign-in failed'
    headers['Authorization'] = 'Bearer ' + body['access_token']
    project_id = re.search(r'^project_id = "([a-zA-Z0-9_-]+)"$', Path('supabase/config.toml').read_text(), re.M).group(1)
    container = 'supabase_db_' + project_id
    assert subprocess.check_output(['docker', 'inspect', '--format', '{{.State.Running}}', container], text=True).strip() == 'true'
    cmd = ['docker', 'exec', '-i', container, 'sh', '-c', 'set -eu; export PGPASSWORD="${POSTGRES_PASSWORD:?}"; exec "$@"', 'sh',
           'psql', '-q', '-X', '-w', '-h', '/var/run/postgresql', '-U', 'supabase_admin', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-At']
    def sql(statement):
        return subprocess.run(cmd, input=statement, text=True, check=True, capture_output=True).stdout.strip()
    assert sql(f"SELECT count(*) FROM public.organizations WHERE id='{LAB}' AND slug='draft-race-lab';") == '1'
    assert sql("SELECT count(*) FROM public.organizations WHERE slug='ci-laboratory' AND name='CI Laboratory';") == '1'
    sql(f"""BEGIN;
UPDATE public.profiles SET organization_id='{LAB}' WHERE id='{actor}';
INSERT INTO public.user_roles(user_id,role,department_id,organization_id) VALUES ('{actor}','wet_chemistry_analyst','{DEPT}','{LAB}');
INSERT INTO public.samples(id,project_id,sample_id,matrix,collection_date,organization_id) VALUES
 ('{SAMPLES[0]}','{PROJECT}','WF-S3','water',current_date,'{LAB}'),
 ('{SAMPLES[1]}','{PROJECT}','WF-S4','water',current_date,'{LAB}');
INSERT INTO public.results(id,sample_id,parameter_config_id,entered_by,organization_id,status,updated_at) VALUES
 ('{RESULTS[0]}','{SAMPLES[0]}','{CONFIG}','{actor}','{LAB}','draft','2000-01-01T00:00:00Z'),
 ('{RESULTS[1]}','{SAMPLES[1]}','{CONFIG}','{actor}','{LAB}','draft','2000-01-01T00:00:00Z');
COMMIT;""")
    def readback():
        path = '/rest/v1/results?select=id,status,updated_at,entered_by,entered_value,canonical_value,entered_unit,canonical_unit,qualifier,is_below_mdl&id=in.(' + ','.join(RESULTS) + ')&order=id'
        code, rows = request(url.hostname, url.port, 'GET', path, headers)
        assert code == 200 and [row['id'] for row in rows] == list(RESULTS), 'Complete authorized readback required'
        return rows
    before = readback()
    assert all(row['entered_value'] is None and row['status'] == 'draft' and row['entered_by'] == actor for row in before)
    patches = [dict(entered_value=value, canonical_value=number, entered_unit='mg/L', canonical_unit='mg/L', qualifier=None, is_below_mdl=False)
               for value, number in [('21.00', 21), ('32.00', 32)]]
    payload = {'_expected_actor': actor, '_expected_lab': LAB, '_project_id': PROJECT,
               '_updates': [{'id': row['id'], 'expectedUpdatedAt': row['updated_at'], 'patch': patch} for row, patch in zip(before, patches)]}
    assert dropped_request(url.hostname, url.port, headers, payload, False) == 'not forwarded'
    assert readback() == before, 'Unforwarded batch changed stored records'
    assert dropped_request(url.hostname, url.port, headers, payload, True) == (200, 2), 'Upstream transaction did not acknowledge both writes'
    after = readback()
    for old, row, patch in zip(before, after, patches):
        assert row['updated_at'] != old['updated_at'] and row['entered_by'] == actor and row['status'] == 'draft'
        assert all(row[key] == value for key, value in patch.items()), 'Readback differs from proposed fields'
    code, body = request(url.hostname, url.port, 'POST', RPC, headers, payload)
    assert code == 409 and body.get('code') == 'PT409', 'Stale replay was not refused'
    assert readback() == after, 'Stale replay modified a committed batch'
    print('Interrupted draft HTTP request: unsent batch unchanged; committed batch fully recovered through authenticated readback; stale replay refused.')


if __name__ == '__main__':
    main()
