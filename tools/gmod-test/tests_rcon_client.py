#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Offline unittest suite for tools/gmod-test/rcon_client.py (mock TCP server)."""

import asyncio
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from rcon_client import (  # noqa: E402
    RCONClient,
    RCONError,
    SERVERDATA_AUTH,
    SERVERDATA_AUTH_RESPONSE,
    SERVERDATA_EXECCOMMAND,
    SERVERDATA_RESPONSE_VALUE,
    _MAX_PACKET_SIZE,
)


def pack_packet(req_id: int, pkt_type: int, body: bytes = b"") -> bytes:
    size = 4 + 4 + len(body) + 2
    return struct.pack("<iii", size, req_id, pkt_type) + body + b"\x00\x00"


async def read_packet(reader: asyncio.StreamReader):
    header = await reader.readexactly(4)
    (size,) = struct.unpack("<i", header)
    payload = await reader.readexactly(size)
    req_id, pkt_type = struct.unpack("<ii", payload[:8])
    body = payload[8 : size - 2]
    return req_id, pkt_type, body


class MockRCONServer:
    def __init__(self, handler):
        self._handler = handler
        self._server = None
        self.port = 0

    async def __aenter__(self):
        self._server = await asyncio.start_server(self._handler, "127.0.0.1", 0)
        self.port = self._server.sockets[0].getsockname()[1]
        return self

    async def __aexit__(self, *exc):
        self._server.close()
        await self._server.wait_closed()


class TestRCONClientSecurity(unittest.IsolatedAsyncioTestCase):
    async def test_normal_auth_and_exec(self):
        async def handle(reader, writer):
            try:
                rid, ptype, body = await read_packet(reader)
                assert ptype == SERVERDATA_AUTH and body == b"secret"
                # Real SRCDS sends type0 echo first, then type2 auth response
                writer.write(pack_packet(rid, SERVERDATA_RESPONSE_VALUE, b""))
                writer.write(pack_packet(rid, SERVERDATA_AUTH_RESPONSE, b""))
                await writer.drain()

                rid2, ptype2, cmd = await read_packet(reader)
                assert ptype2 == SERVERDATA_EXECCOMMAND
                writer.write(pack_packet(rid2, SERVERDATA_RESPONSE_VALUE, b"echo:" + cmd))
                writer.write(pack_packet(rid2, SERVERDATA_RESPONSE_VALUE, b""))
                await writer.drain()
            finally:
                writer.close()

        async with MockRCONServer(handle) as srv:
            client = RCONClient("127.0.0.1", srv.port, "secret", timeout=2.0)
            await client.connect()
            self.assertTrue(await client.authenticate())
            out = await client.exec_command("status")
            self.assertEqual(out, "echo:status")
            await client.close()

    async def test_wrong_password_rejected(self):
        async def handle(reader, writer):
            try:
                rid, _ptype, _body = await read_packet(reader)
                writer.write(pack_packet(rid, SERVERDATA_RESPONSE_VALUE, b""))
                writer.write(pack_packet(-1, SERVERDATA_AUTH_RESPONSE, b""))
                await writer.drain()
            finally:
                writer.close()

        async with MockRCONServer(handle) as srv:
            client = RCONClient("127.0.0.1", srv.port, "wrong", timeout=2.0)
            await client.connect()
            self.assertFalse(await client.authenticate())
            await client.close()

    async def test_echo_only_without_type2_fails_closed(self):
        async def handle(reader, writer):
            try:
                rid, _ptype, _body = await read_packet(reader)
                # Send 4 matching type0 echo packets but NO SERVERDATA_AUTH_RESPONSE
                for _ in range(4):
                    writer.write(pack_packet(rid, SERVERDATA_RESPONSE_VALUE, b""))
                await writer.drain()
            finally:
                writer.close()

        async with MockRCONServer(handle) as srv:
            client = RCONClient("127.0.0.1", srv.port, "secret", timeout=2.0)
            await client.connect()
            self.assertFalse(await client.authenticate())
            await client.close()

    async def test_oversized_packet_rejected_without_oom(self):
        async def handle(reader, writer):
            try:
                await read_packet(reader)
                # Advertise packet slightly over _MAX_PACKET_SIZE without sending payload
                writer.write(struct.pack("<i", _MAX_PACKET_SIZE + 1))
                await writer.drain()
            finally:
                writer.close()

        async with MockRCONServer(handle) as srv:
            client = RCONClient("127.0.0.1", srv.port, "secret", timeout=2.0)
            await client.connect()
            with self.assertRaises(RCONError):
                await client.authenticate()
            await client.close()

    async def test_extreme_int32_packet_size_rejected(self):
        async def handle(reader, writer):
            try:
                await read_packet(reader)
                writer.write(struct.pack("<i", 0x7FFFFFFF))
                await writer.drain()
            finally:
                writer.close()

        async with MockRCONServer(handle) as srv:
            client = RCONClient("127.0.0.1", srv.port, "secret", timeout=2.0)
            await client.connect()
            with self.assertRaises(RCONError):
                await client.authenticate()
            await client.close()

    async def test_undersized_packet_rejected(self):
        async def handle(reader, writer):
            try:
                await read_packet(reader)
                writer.write(struct.pack("<i", 9))
                await writer.drain()
            finally:
                writer.close()

        async with MockRCONServer(handle) as srv:
            client = RCONClient("127.0.0.1", srv.port, "secret", timeout=2.0)
            await client.connect()
            with self.assertRaises(RCONError):
                await client.authenticate()
            await client.close()


if __name__ == "__main__":
    unittest.main()
