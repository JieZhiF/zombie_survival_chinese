"""Asynchronous Source RCON protocol client (stdlib only).

Implements the Valve Source RCON wire protocol used by Garry's Mod: packets
are ``int32 LE size, int32 LE request_id, int32 LE type, body, two null
bytes`` with ``size = 4 + 4 + len(body) + 2``.  All socket operations are
serialized through a single :class:`asyncio.Lock` and bounded by the client's
``timeout`` so the client can safely be shared by concurrent monitor and
command-handler tasks.
"""

from __future__ import annotations

import asyncio
import logging
import random
import struct

__all__ = [
    "RCONError",
    "RCONAuthError",
    "RCONTimeoutError",
    "RCONClient",
]

logger = logging.getLogger(__name__)

SERVERDATA_AUTH = 3
SERVERDATA_AUTH_RESPONSE = 2
SERVERDATA_EXECCOMMAND = 2
SERVERDATA_RESPONSE_VALUE = 0

_HEADER_SIZE = 4 + 4  # request_id + type
_TRAILER_SIZE = 2  # the two trailing null bytes
_MIN_PACKET_SIZE = _HEADER_SIZE + _TRAILER_SIZE  # 10: an empty-body packet
_MAX_PACKET_SIZE = 1024 * 1024  # 1 MiB upper bound to prevent OOM on malformed frames

# srcds 认证时先回一个 type0 + 匹配id + 空body 的"回声包"，再发真正的
# type2 判定包（匹配id=成功 / id=-1=失败）；认证尾包若不排空会污染下一次
# exec_command 的读取。_AUTH_DRAIN_TIMEOUT 内的等待属于正常认证开销。
_AUTH_DRAIN_TIMEOUT = 0.1

# 真实 GMOD 的 exec 响应没有终止包（多包大响应也是连续突发、无空包结尾）。
# 响应体后出现超过该时长的安静间隔即视为响应结束。
_RESPONSE_GAP_TIMEOUT = 0.2


class RCONError(Exception):
    """Base class for all RCON client failures."""


class RCONAuthError(RCONError):
    """Raised when a re-authentication triggered inside exec_command fails."""


class RCONTimeoutError(RCONError):
    """Raised when a socket operation exceeds the configured timeout."""


class RCONClient:
    """Async client for the Source RCON protocol.

    GMOD drops idle RCON connections after ~30s; exec_command and ping
    transparently reconnect and re-authenticate when needed.
    """

    def __init__(self, host: str, port: int, password: str, timeout: float = 5.0) -> None:
        self._host = host
        self._port = port
        self._password = password
        self._timeout = timeout
        self._reader: asyncio.StreamReader | None = None
        self._writer: asyncio.StreamWriter | None = None
        self._authed = False
        self._exec_request_id = 0
        self._lock = asyncio.Lock()

    @property
    def connected(self) -> bool:
        """True while a live TCP connection is held open."""
        return (
            self._writer is not None
            and self._reader is not None
            and not self._reader.at_eof()
        )

    async def connect(self) -> None:
        """Open the TCP connection; raise RCONError on failure."""
        async with self._lock:
            await self._connect_locked()

    async def authenticate(self) -> bool:
        """Authenticate with the password.

        Returns False for a wrong password; raises RCONError on transport or
        protocol failures.
        """
        async with self._lock:
            return await self._authenticate_locked()

    async def exec_command(self, command: str) -> str:
        """Run a command and return the full response text.

        Reconnects and re-authenticates first if the transport is missing or
        dead.  A failed re-authentication raises RCONAuthError.
        """
        async with self._lock:
            await self._ensure_ready_locked()
            return await self._exec_locked(command)

    async def ping(self) -> bool:
        """Silent liveness probe: re-authenticate on the existing connection.

        认证往返（type0 回声 + type2 判定）服务器控制台不产生任何输出，不会
        像执行 version/status 那样刷屏。但认证有真实网络 I/O：服务器停止后
        已建立的 TCP 连接在客户端侧仍显示 connected，纯状态检查（无 I/O）
        会永远返回 True 导致离线检测失效——强制重新认证能发现死连接。
        """
        async with self._lock:
            try:
                await self._ensure_ready_locked()
                if not await self._authenticate_locked():
                    return False
                return True
            except RCONError:
                return False

    async def close(self) -> None:
        """Close the underlying transport, if any."""
        async with self._lock:
            writer = self._writer
            self._reader = None
            self._writer = None
            self._authed = False
            if writer is not None:
                writer.close()
                try:
                    await asyncio.wait_for(writer.wait_closed(), self._timeout)
                except (asyncio.TimeoutError, OSError, ConnectionError, RuntimeError):
                    logger.debug("ignored error while closing RCON transport")

    async def __aenter__(self) -> "RCONClient":
        await self.connect()
        return self

    async def __aexit__(self, *exc: object) -> None:
        await self.close()

    # -- internals; all callers must hold self._lock -----------------------

    async def _connect_locked(self) -> None:
        if self.connected:
            return
        self._teardown_transport()
        try:
            reader, writer = await asyncio.wait_for(
                asyncio.open_connection(self._host, self._port), self._timeout
            )
        except asyncio.TimeoutError as exc:
            raise RCONTimeoutError(
                f"RCON connect to {self._host}:{self._port} timed out"
            ) from exc
        except OSError as exc:
            raise RCONError(
                f"RCON connect to {self._host}:{self._port} failed: {exc}"
            ) from exc
        self._reader = reader
        self._writer = writer
        self._authed = False
        logger.debug("connected to %s:%d", self._host, self._port)

    async def _authenticate_locked(self) -> bool:
        self._require_connected()
        self._authed = False
        request_id = random.randint(1, 0x7FFFFFFF)
        await self._write_packet(request_id, SERVERDATA_AUTH, self._password.encode("utf-8"))
        # 真实 srcds/GMOD：先回 type0 回声包（匹配id+空body），再发 type2 判定包
        # （匹配id=成功 / id=-1=失败）。文档协议则直接回 type2 判定包。
        for _ in range(4):  # 有界读取：回声包 + 判定包（+可能的额外包）
            resp_id, resp_type, _body = await self._read_packet()
            if resp_type == SERVERDATA_AUTH_RESPONSE:  # type 2 → 判定包
                self._authed = resp_id == request_id
                break
            if resp_id == -1:  # 显式拒绝
                self._authed = False
                break
            # 忽略 type0 回声包及其它非判定包，继续等待 type2 判定包
        else:
            # 未读到匹配 type2 判定包：按认证失败处理（fail-closed）
            self._authed = False
        if self._authed:
            logger.debug("RCON authentication successful")
            await self._drain_stale_packet()
        else:
            logger.debug("RCON auth rejected by server (wrong password)")
        return self._authed

    async def _ensure_ready_locked(self) -> None:
        if not self.connected or not self._authed:
            await self._connect_locked()
            if not await self._authenticate_locked():
                raise RCONAuthError("RCON authentication failed")

    async def _exec_locked(self, command: str) -> str:
        request_id = self._next_exec_id()
        await self._write_packet(
            request_id, SERVERDATA_EXECCOMMAND, command.encode("utf-8")
        )
        chunks: list[bytes] = []
        first = True
        while True:
            try:
                if first:
                    # 首个响应包用完整超时；服务器完全不响应时抛 RCONTimeoutError
                    _resp_id, _resp_type, body = await self._read_packet()
                else:
                    # 后续包用短间隔超时：真实 GMOD 无终止包，安静间隔=响应结束
                    _resp_id, _resp_type, body = await self._read_packet(
                        timeout=_RESPONSE_GAP_TIMEOUT, teardown_on_timeout=False
                    )
            except RCONTimeoutError:
                if first:
                    raise
                break  # 安静间隔 → 响应结束
            first = False
            if not body:
                break  # 空包：兼容文档协议的空终止包 / 空响应
            chunks.append(body)
        return b"".join(chunks).decode("utf-8", errors="replace")

    async def _drain_stale_packet(self) -> None:
        """排空认证尾包（最多 2 个），避免污染下一次 exec_command 读取。

        每次读取由短超时限定；这里的超时或连接断开都是良性情况（下一次
        exec_command 的懒重连会处理连接断开）。
        """
        for _ in range(2):
            try:
                _rid, _ptype, body = await asyncio.wait_for(
                    self._read_packet(), _AUTH_DRAIN_TIMEOUT
                )
            except (asyncio.TimeoutError, RCONTimeoutError):
                return
            except RCONError:
                logger.debug("connection dropped while draining stale auth packet")
                return
            if body:
                logger.debug("drained non-empty packet during auth drain")

    def _require_connected(self) -> None:
        if not self.connected:
            raise RCONError("RCON client is not connected")

    async def _read_packet(
        self, timeout: float | None = None, teardown_on_timeout: bool = True
    ) -> tuple[int, int, bytes]:
        reader = self._reader
        if reader is None:
            raise RCONError("RCON client is not connected")
        t = self._timeout if timeout is None else timeout
        try:
            header = await asyncio.wait_for(reader.readexactly(4), t)
        except asyncio.TimeoutError as exc:
            if teardown_on_timeout:
                self._teardown_transport()
            raise RCONTimeoutError("timed out reading RCON packet header") from exc
        except (asyncio.IncompleteReadError, ConnectionError, OSError) as exc:
            self._teardown_transport()
            raise RCONError(f"failed to read RCON packet header: {exc}") from exc
        (size,) = struct.unpack("<i", header)
        if size < _MIN_PACKET_SIZE or size > _MAX_PACKET_SIZE:
            self._teardown_transport()
            raise RCONError(f"invalid RCON packet size {size}")
        try:
            payload = await asyncio.wait_for(reader.readexactly(size), t)
        except asyncio.TimeoutError as exc:
            if teardown_on_timeout:
                self._teardown_transport()
            raise RCONTimeoutError("timed out reading RCON packet body") from exc
        except (asyncio.IncompleteReadError, ConnectionError, OSError) as exc:
            self._teardown_transport()
            raise RCONError(f"failed to read RCON packet body: {exc}") from exc
        request_id, packet_type = struct.unpack("<ii", payload[:_HEADER_SIZE])
        body = payload[_HEADER_SIZE : size - _TRAILER_SIZE]
        return request_id, packet_type, body

    async def _write_packet(self, request_id: int, packet_type: int, body: bytes) -> None:
        writer = self._writer
        if writer is None:
            raise RCONError("RCON client is not connected")
        packet = (
            struct.pack(
                "<iii", len(body) + _HEADER_SIZE + _TRAILER_SIZE, request_id, packet_type
            )
            + body
            + b"\x00\x00"
        )
        try:
            writer.write(packet)
            await asyncio.wait_for(writer.drain(), self._timeout)
        except asyncio.TimeoutError as exc:
            self._teardown_transport()
            raise RCONTimeoutError("timed out writing RCON packet") from exc
        except (ConnectionError, OSError) as exc:
            self._teardown_transport()
            raise RCONError(f"failed to write RCON packet: {exc}") from exc

    def _next_exec_id(self) -> int:
        self._exec_request_id += 1
        if self._exec_request_id == -1:  # pragma: no cover - unreachable in practice
            self._exec_request_id = 1
        return self._exec_request_id

    def _teardown_transport(self) -> None:
        writer = self._writer
        self._reader = None
        self._writer = None
        self._authed = False
        if writer is not None:
            writer.close()
