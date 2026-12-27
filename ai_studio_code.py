#!/usr/bin/env python3
"""
TLSP v1.0 Relay Server (RFC 6455 WebSocket + TLSP Auth + xtaci/smux v1)
Drop-in replacement for /usr/local/bin/tlsp-server (pure Python 3 stdlib).
"""

import asyncio
import base64
import hashlib
import hmac
import logging
import os
import signal
import socket
import struct
import sys
from typing import Dict, List, Optional, Tuple
from urllib.parse import urlsplit

CONFIG_PATH = os.environ.get("TLSP_CONFIG_FILE", "/etc/eyadtech/tlsp/config.env")

WS_MAGIC_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
WS_OP_CONT = 0x0
WS_OP_TEXT = 0x1
WS_OP_BINARY = 0x2
WS_OP_CLOSE = 0x8
WS_OP_PING = 0x9
WS_OP_PONG = 0xA

TLSP_MAGIC = b"TLSP"
TLSP_VERSION = 0x01
AUTH_STATUS_OK = 0x00
AUTH_STATUS_INVALID_TOKEN = 0x01
AUTH_STATUS_MAX_CONNECTIONS = 0x02

SMUX_HEADER = struct.Struct("<BBHI")
SMUX_VER = 0x01
SMUX_CMD_SYN = 0x00
SMUX_CMD_FIN = 0x01
SMUX_CMD_PSH = 0x02
SMUX_CMD_NOP = 0x03

STREAM_PROTO_TCP = 0x01
SMUX_CHUNK_SIZE = 32768
MAX_WS_MESSAGE_SIZE = 2 * 1024 * 1024
MAX_PENDING_STREAM_BYTES = 2 * 1024 * 1024
AUTH_TIMEOUT_SEC = 15.0
DIAL_TIMEOUT_SEC = 15.0
HTTP_HEADER_TIMEOUT_SEC = 15.0

logging.basicConfig(
    level=os.environ.get("TLSP_LOG_LEVEL", "INFO").upper(),
    format="%(asctime)s [%(levelname)s] tlsp-server: %(message)s",
    stream=sys.stdout,
)
log = logging.getLogger("tlsp-server")


def load_config(path: str) -> Dict[str, str]:
    cfg: Dict[str, str] = {}
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8") as f:
            for raw_line in f:
                line = raw_line.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("export "):
                    line = line[7:].strip()
                if "=" not in line:
                    continue
                k, v = line.split("=", 1)
                k = k.strip()
                v = v.strip()
                if len(v) >= 2 and v[0] == v[-1] and v[0] in ("'", '"'):
                    v = v[1:-1]
                cfg[k] = v
    # Environment variables override config.env values if set
    for key in (
        "TLSP_LISTEN_ADDR",
        "TLSP_PORT",
        "TLSP_PATH",
        "TLSP_TOKEN",
        "TLSP_SSH_TARGET",
        "TLSP_XRAY_TARGET",
        "TLSP_MAX_CONNECTIONS",
    ):
        if key in os.environ and os.environ[key] != "":
            cfg[key] = os.environ[key]
    return cfg


def normalize_path(path: str) -> str:
    if not path:
        return "/tlsp"
    p = path.strip()
    if not p.startswith("/"):
        p = "/" + p
    if len(p) > 1 and p.endswith("/"):
        p = p.rstrip("/")
    return p


def parse_host_port(addr: str) -> Tuple[str, int]:
    addr = addr.strip()
    if addr.startswith("["):
        end = addr.find("]")
        if end == -1 or end + 2 > len(addr) or addr[end + 1] != ":":
            raise ValueError(f"Invalid IPv6 host:port: {addr!r}")
        host = addr[1:end]
        port = int(addr[end + 2 :])
    else:
        if ":" not in addr:
            raise ValueError(f"Missing port in target: {addr!r}")
        host, port_str = addr.rsplit(":", 1)
        port = int(port_str)
    if not host or not (1 <= port <= 65535):
        raise ValueError(f"Invalid host/port: {addr!r}")
    return host, port


def unmask_payload(data: bytes, mask: bytes) -> bytes:
    n = len(data)
    if n == 0:
        return b""
    full_mask = (mask * ((n // 4) + 1))[:n]
    return (int.from_bytes(data, "big") ^ int.from_bytes(full_mask, "big")).to_bytes(n, "big")


def build_ws_frame(opcode: int, payload: bytes = b"") -> bytes:
    n = len(payload)
    first = 0x80 | (opcode & 0x0F)
    if n < 126:
        header = struct.pack("!BB", first, n)
    elif n <= 0xFFFF:
        header = struct.pack("!BBH", first, 126, n)
    else:
        header = struct.pack("!BBQ", first, 127, n)
    return header + payload


def set_socket_opts(writer: asyncio.StreamWriter) -> None:
    sock = writer.get_extra_info("socket")
    if sock is None:
        return
    try:
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
    except OSError:
        pass


class WebSocketConn:
    def __init__(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        self.reader = reader
        self.writer = writer
        self._write_lock = asyncio.Lock()
        self.closed = False

    async def send_frame(self, opcode: int, payload: bytes = b"") -> None:
        if self.closed:
            return
        frame = build_ws_frame(opcode, payload)
        async with self._write_lock:
            if self.closed:
                return
            self.writer.write(frame)
            await self.writer.drain()

    async def send_binary(self, payload: bytes) -> None:
        await self.send_frame(WS_OP_BINARY, payload)

    async def send_close(self, code: int = 1000, reason: str = "") -> None:
        if self.closed:
            return
        body = struct.pack("!H", code) + reason.encode("utf-8")[:120]
        try:
            await self.send_frame(WS_OP_CLOSE, body)
        except Exception:
            pass
        self.closed = True

    async def read_message(self) -> Optional[Tuple[int, bytes]]:
        """Reads a complete (possibly fragmented) RFC 6455 message. Handles PING/PONG/CLOSE."""
        msg_opcode: Optional[int] = None
        fragments: List[bytes] = []
        total_len = 0

        while True:
            hdr = await self.reader.readexactly(2)
            b1, b2 = hdr[0], hdr[1]
            fin = (b1 & 0x80) != 0
            opcode = b1 & 0x0F
            masked = (b2 & 0x80) != 0
            length = b2 & 0x7F

            if length == 126:
                length = struct.unpack("!H", await self.reader.readexactly(2))[0]
            elif length == 127:
                length = struct.unpack("!Q", await self.reader.readexactly(8))[0]

            if length > MAX_WS_MESSAGE_SIZE:
                raise ValueError(f"WebSocket frame too large: {length}")

            mask_key = await self.reader.readexactly(4) if masked else b""
            payload = await self.reader.readexactly(length) if length else b""
            if masked:
                payload = unmask_payload(payload, mask_key)

            # Control frames (may be interleaved between data fragments)
            if opcode == WS_OP_PING:
                await self.send_frame(WS_OP_PONG, payload[:125])
                continue
            if opcode == WS_OP_PONG:
                continue
            if opcode == WS_OP_CLOSE:
                await self.send_close(1000)
                return None

            if opcode != WS_OP_CONT:
                if msg_opcode is not None:
                    raise ValueError("Unexpected new data opcode mid-fragmentation")
                msg_opcode = opcode
            else:
                if msg_opcode is None:
                    raise ValueError("Unexpected continuation frame")

            total_len += len(payload)
            if total_len > MAX_WS_MESSAGE_SIZE:
                raise ValueError(f"WebSocket message too large: {total_len}")
            fragments.append(payload)

            if fin:
                data = fragments[0] if len(fragments) == 1 else b"".join(fragments)
                return (msg_opcode, data)


class SmuxStream:
    def __init__(self, session: "TlspSession", sid: int) -> None:
        self.session = session
        self.sid = sid
        self.header_buf = bytearray()
        self.header_parsed = False
        self.pending_data: List[bytes] = []
        self.pending_bytes = 0
        self.remote_reader: Optional[asyncio.StreamReader] = None
        self.remote_writer: Optional[asyncio.StreamWriter] = None
        self.closed = False
        self.fin_received = False
        self.connect_task: Optional[asyncio.Task] = None
        self.pump_task: Optional[asyncio.Task] = None
        self.target_desc = ""

    async def handle_psh(self, payload: bytes) -> None:
        if self.closed or not payload:
            return

        if not self.header_parsed:
            self.header_buf.extend(payload)
            if len(self.header_buf) < 2:
                return
            proto = self.header_buf[0]
            addr_len = self.header_buf[1]
            if proto != STREAM_PROTO_TCP or addr_len == 0:
                log.warning("[%s] sid=%d invalid stream open header (proto=0x%02x, len=%d)",
                            self.session.peer, self.sid, proto, addr_len)
                await self.close(send_fin=True)
                return
            needed = 2 + addr_len
            if len(self.header_buf) < needed:
                return

            try:
                raw_target = bytes(self.header_buf[2:needed]).decode("utf-8")
            except UnicodeDecodeError:
                await self.close(send_fin=True)
                return

            remainder = bytes(self.header_buf[needed:])
            self.header_buf.clear()
            self.header_parsed = True

            if remainder:
                self._queue_pending(remainder)

            self.connect_task = asyncio.create_task(self._dial_and_pump(raw_target))
            return

        if self.remote_writer is not None:
            try:
                self.remote_writer.write(payload)
                await self.remote_writer.drain()
            except Exception:
                await self.close(send_fin=True)
        else:
            if not self._queue_pending(payload):
                log.warning("[%s] sid=%d pending buffer overflow", self.session.peer, self.sid)
                await self.close(send_fin=True)

    def _queue_pending(self, data: bytes) -> bool:
        if self.pending_bytes + len(data) > MAX_PENDING_STREAM_BYTES:
            return False
        self.pending_data.append(data)
        self.pending_bytes += len(data)
        return True

    async def _dial_and_pump(self, raw_target: str) -> None:
        try:
            host, port = self.session.server.resolve_target(raw_target)
            self.target_desc = f"{host}:{port}"
            reader, writer = await asyncio.wait_for(
                asyncio.open_connection(host, port),
                timeout=DIAL_TIMEOUT_SEC,
            )
            set_socket_opts(writer)
        except Exception as exc:
            log.debug("[%s] sid=%d dial %s failed: %s", self.session.peer, self.sid, raw_target, exc)
            await self.close(send_fin=True)
            return

        if self.closed:
            writer.close()
            try:
                await writer.wait_closed()
            except Exception:
                pass
            return

        self.remote_reader = reader
        self.remote_writer = writer

        # Flush data that arrived while TCP connect was in flight
        if self.pending_data:
            try:
                for chunk in self.pending_data:
                    writer.write(chunk)
                self.pending_data.clear()
                self.pending_bytes = 0
                await writer.drain()
            except Exception:
                await self.close(send_fin=True)
                return

        if self.fin_received:
            try:
                if writer.can_write_eof():
                    writer.write_eof()
            except Exception:
                pass

        self.pump_task = asyncio.create_task(self._pump_remote_to_client())

    async def _pump_remote_to_client(self) -> None:
        assert self.remote_reader is not None
        try:
            while not self.closed:
                chunk = await self.remote_reader.read(SMUX_CHUNK_SIZE)
                if not chunk:
                    break
                await self.session.send_smux(SMUX_CMD_PSH, self.sid, chunk)
        except asyncio.CancelledError:
            raise
        except Exception:
            pass
        finally:
            await self.close(send_fin=True)

    async def handle_fin(self) -> None:
        self.fin_received = True
        await self.close(send_fin=False)

    async def close(self, send_fin: bool) -> None:
        if self.closed:
            return
        self.closed = True
        self.session.streams.pop(self.sid, None)

        current = asyncio.current_task()
        if self.connect_task and self.connect_task is not current and not self.connect_task.done():
            self.connect_task.cancel()
        if self.pump_task and self.pump_task is not current and not self.pump_task.done():
            self.pump_task.cancel()

        if self.remote_writer is not None:
            try:
                self.remote_writer.close()
                await self.remote_writer.wait_closed()
            except Exception:
                pass
            self.remote_writer = None

        if send_fin and not self.session.ws.closed:
            try:
                await self.session.send_smux(SMUX_CMD_FIN, self.sid, b"")
            except Exception:
                pass


class TlspSession:
    def __init__(self, server: "TlspServer", ws: WebSocketConn, peer: str) -> None:
        self.server = server
        self.ws = ws
        self.peer = peer
        self.smux_buf = bytearray()
        self.streams: Dict[int, SmuxStream] = {}
        self.authenticated = False

    async def send_smux(self, cmd: int, sid: int, payload: bytes = b"") -> None:
        if len(payload) <= SMUX_CHUNK_SIZE:
            frame = SMUX_HEADER.pack(SMUX_VER, cmd, len(payload), sid) + payload
            await self.ws.send_binary(frame)
            return
        view = memoryview(payload)
        for off in range(0, len(payload), SMUX_CHUNK_SIZE):
            chunk = bytes(view[off : off + SMUX_CHUNK_SIZE])
            frame = SMUX_HEADER.pack(SMUX_VER, cmd, len(chunk), sid) + chunk
            await self.ws.send_binary(frame)

    async def run(self) -> None:
        try:
            # Step 1: Receive and validate TLSP v1.0 binary auth frame
            msg = await asyncio.wait_for(self.ws.read_message(), timeout=AUTH_TIMEOUT_SEC)
            if msg is None:
                return
            opcode, data = msg
            if opcode != WS_OP_BINARY or len(data) < 6 or data[:4] != TLSP_MAGIC or data[4] != TLSP_VERSION:
                log.warning("[%s] Invalid TLSP handshake frame (opcode=%d, len=%d)", self.peer, opcode, len(data))
                await self.ws.send_binary(bytes([AUTH_STATUS_INVALID_TOKEN]))
                await self.ws.send_close(1002, "Invalid TLSP handshake")
                return

            token_len = data[5]
            if token_len == 0 or len(data) < 6 + token_len:
                log.warning("[%s] Truncated TLSP auth token (expected=%d, got=%d)", self.peer, token_len, len(data) - 6)
                await self.ws.send_binary(bytes([AUTH_STATUS_INVALID_TOKEN]))
                await self.ws.send_close(1002, "Malformed TLSP token")
                return

            try:
                client_token = data[6 : 6 + token_len].decode("utf-8")
            except UnicodeDecodeError:
                await self.ws.send_binary(bytes([AUTH_STATUS_INVALID_TOKEN]))
                await self.ws.send_close(1008, "Invalid UTF-8 token")
                return

            if not self.server.check_token(client_token):
                log.warning("[%s] Auth rejected: invalid token", self.peer)
                await self.ws.send_binary(bytes([AUTH_STATUS_INVALID_TOKEN]))
                await self.ws.send_close(1008, "Invalid token")
                return

            if self.server.max_connections > 0 and self.server.active_sessions >= self.server.max_connections:
                log.warning("[%s] Auth rejected: max connections reached (%d)", self.peer, self.server.max_connections)
                await self.ws.send_binary(bytes([AUTH_STATUS_MAX_CONNECTIONS]))
                await self.ws.send_close(1013, "Max connections")
                return

            self.authenticated = True
            self.server.active_sessions += 1
            await self.ws.send_binary(bytes([AUTH_STATUS_OK]))
            log.info("[%s] TLSP v1.0 authenticated (active=%d)", self.peer, self.server.active_sessions)

            # Process any trailing Smux bytes if coalesced into the auth frame
            trailing = data[6 + token_len :]
            if trailing:
                await self._feed_smux(trailing)

            # Step 2: Smux v1 message loop
            while True:
                msg = await self.ws.read_message()
                if msg is None:
                    break
                opcode, payload = msg
                if opcode == WS_OP_BINARY and payload:
                    await self._feed_smux(payload)
        except asyncio.TimeoutError:
            log.warning("[%s] Auth handshake timed out", self.peer)
        except (asyncio.IncompleteReadError, ConnectionResetError, BrokenPipeError):
            pass
        except Exception as exc:
            log.warning("[%s] Session error: %s", self.peer, exc)
        finally:
            await self.cleanup()

    async def _feed_smux(self, data: bytes) -> None:
        self.smux_buf.extend(data)
        while len(self.smux_buf) >= SMUX_HEADER.size:
            ver, cmd, length, sid = SMUX_HEADER.unpack_from(self.smux_buf, 0)
            if ver != SMUX_VER:
                raise ValueError(f"Unsupported Smux version: {ver}")
            total = SMUX_HEADER.size + length
            if len(self.smux_buf) < total:
                return
            payload = bytes(self.smux_buf[SMUX_HEADER.size : total])
            del self.smux_buf[:total]
            await self._dispatch_smux(cmd, sid, payload)

    async def _dispatch_smux(self, cmd: int, sid: int, payload: bytes) -> None:
        if cmd == SMUX_CMD_NOP:
            await self.send_smux(SMUX_CMD_NOP, 0, b"")
        elif cmd == SMUX_CMD_SYN:
            if sid in self.streams:
                await self.streams[sid].close(send_fin=False)
            self.streams[sid] = SmuxStream(self, sid)
        elif cmd == SMUX_CMD_PSH:
            stream = self.streams.get(sid)
            if stream is not None:
                await stream.handle_psh(payload)
            else:
                await self.send_smux(SMUX_CMD_FIN, sid, b"")
        elif cmd == SMUX_CMD_FIN:
            stream = self.streams.get(sid)
            if stream is not None:
                await stream.handle_fin()
        else:
            log.warning("[%s] Unknown Smux cmd=0x%02x sid=%d", self.peer, cmd, sid)

    async def cleanup(self) -> None:
        for stream in list(self.streams.values()):
            await stream.close(send_fin=False)
        self.streams.clear()
        if self.authenticated:
            self.server.active_sessions = max(0, self.server.active_sessions - 1)
            self.authenticated = False
            log.info("[%s] Session closed (active=%d)", self.peer, self.server.active_sessions)


class TlspServer:
    def __init__(self, cfg: Dict[str, str]) -> None:
        self.listen_addr = cfg.get("TLSP_LISTEN_ADDR", "0.0.0.0")
        self.port = int(cfg.get("TLSP_PORT", "8885"))
        self.ws_path = normalize_path(cfg.get("TLSP_PATH", "/tlsp"))
        raw_tokens = cfg.get("TLSP_TOKEN", "").strip()
        self.tokens = [t.strip() for t in raw_tokens.split(",") if t.strip()]
        self.ssh_target = cfg.get("TLSP_SSH_TARGET", "127.0.0.1:22").strip()
        self.xray_target = cfg.get("TLSP_XRAY_TARGET", "").strip()
        self.max_connections = int(cfg.get("TLSP_MAX_CONNECTIONS", "0") or "0")
        self.active_sessions = 0

    def check_token(self, token: str) -> bool:
        if not self.tokens:
            return True
        return any(hmac.compare_digest(token, allowed) for allowed in self.tokens)

    def resolve_target(self, raw_target: str) -> Tuple[str, int]:
        lower = raw_target.strip().lower()
        if lower in ("ssh", "tlsp-ssh", "ssh:22") and self.ssh_target:
            return parse_host_port(self.ssh_target)
        if lower in ("xray", "tlsp-xray", "xray:443") and self.xray_target:
            return parse_host_port(self.xray_target)
        return parse_host_port(raw_target)

    async def handle_client(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        peer_info = writer.get_extra_info("peername")
        peer = f"{peer_info[0]}:{peer_info[1]}" if peer_info else "unknown"
        set_socket_opts(writer)

        try:
            raw_head = await asyncio.wait_for(
                reader.readuntil(b"\r\n\r\n"),
                timeout=HTTP_HEADER_TIMEOUT_SEC,
            )
        except Exception:
            writer.close()
            return

        try:
            lines = raw_head.decode("iso-8859-1").split("\r\n")
            req_parts = lines[0].split(" ")
            if len(req_parts) < 3:
                await self._send_http(writer, 400, "Bad Request", "Bad Request")
                return
            method, raw_target, _ = req_parts[0], req_parts[1], req_parts[2]
            headers: Dict[str, str] = {}
            for line in lines[1:]:
                if ":" in line:
                    k, v = line.split(":", 1)
                    headers[k.strip().lower()] = v.strip()

            req_path = normalize_path(urlsplit(raw_target).path)

            if req_path == "/health":
                await self._send_http(writer, 200, "OK", "TLSP_RELAY_OK")
                return

            if method != "GET" or req_path != self.ws_path:
                await self._send_http(writer, 404, "Not Found", "Not Found")
                return

            upgrade = headers.get("upgrade", "").lower()
            ws_key = headers.get("sec-websocket-key", "")
            if upgrade != "websocket" or not ws_key:
                await self._send_http(writer, 426, "Upgrade Required", "WebSocket Upgrade Required")
                return

            accept = base64.b64encode(
                hashlib.sha1((ws_key + WS_MAGIC_GUID).encode("ascii")).digest()
            ).decode("ascii")
            resp = (
                "HTTP/1.1 101 Switching Protocols\r\n"
                "Upgrade: websocket\r\n"
                "Connection: Upgrade\r\n"
                f"Sec-WebSocket-Accept: {accept}\r\n"
                "\r\n"
            )
            writer.write(resp.encode("ascii"))
            await writer.drain()

            ws = WebSocketConn(reader, writer)
            session = TlspSession(self, ws, peer)
            await session.run()
        except Exception as exc:
            log.warning("[%s] Connection handler error: %s", peer, exc)
        finally:
            try:
                writer.close()
                await writer.wait_closed()
            except Exception:
                pass

    @staticmethod
    async def _send_http(writer: asyncio.StreamWriter, status: int, reason: str, body: str) -> None:
        payload = body.encode("utf-8")
        resp = (
            f"HTTP/1.1 {status} {reason}\r\n"
            "Content-Type: text/plain; charset=utf-8\r\n"
            f"Content-Length: {len(payload)}\r\n"
            "Connection: close\r\n"
            "\r\n"
        ).encode("ascii") + payload
        writer.write(resp)
        await writer.drain()


async def main() -> None:
    cfg = load_config(CONFIG_PATH)
    tlsp = TlspServer(cfg)
    server = await asyncio.start_server(
        tlsp.handle_client,
        host=tlsp.listen_addr,
        port=tlsp.port,
        reuse_address=True,
    )
    log.info(
        "Listening on %s:%d (ws_path=%s, health=/health, token_required=%s, ssh_target=%s, xray_target=%s)",
        tlsp.listen_addr,
        tlsp.port,
        tlsp.ws_path,
        bool(tlsp.tokens),
        tlsp.ssh_target or "-",
        tlsp.xray_target or "-",
    )

    stop_event = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        try:
            loop.add_signal_handler(sig, stop_event.set)
        except NotImplementedError:
            pass

    async with server:
        await stop_event.wait()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass