"""Local-only TLS and HTTP CONNECT tests. Requires Python 3, openssl and compiled test."""
import http.server
import os
from pathlib import Path
import select
import socket
import socketserver
import ssl
import subprocess
import sys
import tempfile
import threading

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        # The application must send the origin-form URI after CONNECT.
        assert self.path.startswith('/')
        body = self.headers.get('User-Agent', '').encode()
        self.send_response(503 if self.path == '/busy' else 200)
        if self.path == '/busy': self.send_header('Retry-After', '7')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *args): pass

class Proxy(socketserver.BaseRequestHandler):
    def handle(self):
        try:
            header = b''
            self.request.settimeout(6)
            while not header.endswith(b'\r\n\r\n') and len(header)<16384:
                chunk = self.request.recv(1)
                if not chunk: return
                header += chunk
            first = header.split(b'\r\n')[0].decode()
            method, destination, protocol = first.split(' ')
            host, port = destination.rsplit(':',1)
            if method != 'CONNECT' or host not in ('localhost','127.0.0.1') or int(port) != tls.server_port:
                self.request.sendall(b'HTTP/1.1 403 Forbidden\r\n\r\n'); return
            with socket.create_connection((host,int(port)),6) as upstream:
                self.request.sendall(b'HTTP/1.1 200 Connection established\r\n\r\n')
                while True:
                    ready, _, _ = select.select([self.request,upstream],[],[],6)
                    if not ready: return
                    for source in ready:
                        data = source.recv(65536)
                        if not data: return
                        (upstream if source is self.request else self.request).sendall(data)
        except (OSError, ValueError): return

with tempfile.TemporaryDirectory(prefix='mp3org-tls-') as folder:
    folder = Path(folder)
    subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1',
                    '-subj','/CN=localhost','-addext','subjectAltName=DNS:localhost',
                    '-keyout',str(folder/'key.pem'),'-out',str(folder/'cert.pem')],check=True,capture_output=True)
    tls = http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(folder/'cert.pem',folder/'key.pem')
    tls.socket = context.wrap_socket(tls.socket,server_side=True)
    subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1',
                    '-subj','/CN=localhost','-addext','subjectAltName=DNS:localhost',
                    '-keyout',str(folder/'other-key.pem'),'-out',str(folder/'other-cert.pem')],check=True,capture_output=True)
    untrusted = http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler)
    other_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    other_context.load_cert_chain(folder/'other-cert.pem',folder/'other-key.pem')
    untrusted.socket = other_context.wrap_socket(untrusted.socket,server_side=True)
    threading.Thread(target=untrusted.serve_forever,daemon=True).start()
    proxy = socketserver.ThreadingTCPServer(('127.0.0.1',0),Proxy)
    proxy.daemon_threads = True
    threading.Thread(target=tls.serve_forever,daemon=True).start()
    threading.Thread(target=proxy.serve_forever,daemon=True).start()
    try:
        binary = Path(sys.argv[1] if len(sys.argv)>1 else 'bin/https_integration_tests').resolve()
        subprocess.run([str(binary),str(tls.server_port),str(proxy.server_address[1]),str(untrusted.server_port)],
                       env={**os.environ,'SSL_CERT_FILE':str(folder/'cert.pem')},check=True,timeout=45)
    finally:
        proxy.shutdown(); proxy.server_close(); tls.shutdown(); tls.server_close(); untrusted.shutdown(); untrusted.server_close()
